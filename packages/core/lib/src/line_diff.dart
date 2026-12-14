import 'dart:convert';
import 'dart:typed_data';

/// Che cosa è successo a una riga passando dal testo "prima" a quello "dopo".
enum DiffOp {
  /// La riga è uguale nei due testi.
  same,

  /// La riga c'è solo nel testo "prima".
  removed,

  /// La riga c'è solo nel testo "dopo".
  added,
}

/// Una riga del confronto.
final class DiffLine {
  const DiffLine(this.op, this.text);

  final DiffOp op;
  final String text;

  @override
  String toString() => switch (op) {
        DiffOp.same => '  $text',
        DiffOp.removed => '- $text',
        DiffOp.added => '+ $text',
      };

  @override
  bool operator ==(Object other) =>
      other is DiffLine && other.op == op && other.text == text;

  @override
  int get hashCode => Object.hash(op, text);
}

/// Un pezzo del confronto da mostrare: alcune righe, oppure un gruppo di righe
/// uguali che si omettono ([LineDiff.fold]).
final class DiffBlock {
  const DiffBlock.lines(this.lines) : skipped = 0;
  const DiffBlock.skipped(this.skipped) : lines = const [];

  /// Le righe da mostrare (vuoto per un blocco omesso).
  final List<DiffLine> lines;

  /// Quante righe uguali sono omesse (0 per un blocco di righe).
  final int skipped;

  bool get isSkipped => skipped > 0;
}

/// Confronto riga per riga fra due testi, per mostrare a un utente che cosa
/// cambia fra due versioni di un documento. Niente pacchetti esterni.
abstract final class LineDiff {
  /// Oltre questo numero di celle (righe diverse del primo testo × righe
  /// diverse del secondo, dopo aver tolto l'inizio e la fine uguali) il
  /// confronto fine non si fa più: la parte centrale è mostrata tutta come
  /// tolta e poi tutta come aggiunta. Evita di impiegare memoria e tempo per
  /// due file enormi e completamente diversi.
  static const int defaultMaxCells = 1500000;

  /// Le righe di [before] e [after] affiancate: uguali, tolte o aggiunte, nello
  /// stesso ordine dei testi. Gli a capo finali e la differenza fra `\n` e
  /// `\r\n` non contano.
  static List<DiffLine> compute(
    String before,
    String after, {
    int maxCells = defaultMaxCells,
  }) {
    final a = const LineSplitter().convert(before);
    final b = const LineSplitter().convert(after);

    var start = 0;
    while (start < a.length && start < b.length && a[start] == b[start]) {
      start++;
    }
    var endA = a.length;
    var endB = b.length;
    while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
      endA--;
      endB--;
    }

    final out = <DiffLine>[
      for (var i = 0; i < start; i++) DiffLine(DiffOp.same, a[i]),
    ];
    final midA = a.sublist(start, endA);
    final midB = b.sublist(start, endB);
    out.addAll(_middle(midA, midB, maxCells));
    for (var i = endA; i < a.length; i++) {
      out.add(DiffLine(DiffOp.same, a[i]));
    }
    return out;
  }

  /// Quante righe sono cambiate (tolte o aggiunte).
  static int changedCount(List<DiffLine> lines) =>
      lines.where((l) => l.op != DiffOp.same).length;

  /// Raggruppa [lines] in blocchi per mostrarle: le righe cambiate con
  /// [context] righe uguali prima e dopo, e il resto omesso. Un gruppo di una
  /// sola riga uguale non si omette (non vale "1 riga omessa"). I blocchi, messi
  /// in fila, coprono tutte le righe: la somma delle righe mostrate e di quelle
  /// omesse è `lines.length`.
  static List<DiffBlock> fold(List<DiffLine> lines, {int context = 2}) {
    final n = lines.length;
    final c = context < 0 ? 0 : context;
    final keep = List<bool>.filled(n, false);
    for (var i = 0; i < n; i++) {
      if (lines[i].op == DiffOp.same) continue;
      final from = i - c < 0 ? 0 : i - c;
      final to = i + c >= n ? n - 1 : i + c;
      for (var k = from; k <= to; k++) {
        keep[k] = true;
      }
    }
    var i = 0;
    while (i < n) {
      if (keep[i]) {
        i++;
        continue;
      }
      var j = i;
      while (j < n && !keep[j]) {
        j++;
      }
      if (j - i == 1) keep[i] = true;
      i = j;
    }
    final out = <DiffBlock>[];
    i = 0;
    while (i < n) {
      final shown = keep[i];
      var j = i;
      while (j < n && keep[j] == shown) {
        j++;
      }
      out.add(
        shown ? DiffBlock.lines(lines.sublist(i, j)) : DiffBlock.skipped(j - i),
      );
      i = j;
    }
    return out;
  }

  static List<DiffLine> _middle(List<String> a, List<String> b, int maxCells) {
    if (a.isEmpty) return [for (final t in b) DiffLine(DiffOp.added, t)];
    if (b.isEmpty) return [for (final t in a) DiffLine(DiffOp.removed, t)];
    if ((a.length + 1) * (b.length + 1) > maxCells) {
      return [
        for (final t in a) DiffLine(DiffOp.removed, t),
        for (final t in b) DiffLine(DiffOp.added, t),
      ];
    }

    // lunghezza della sottosequenza comune più lunga, da destra a sinistra
    final w = b.length + 1;
    final table = Uint32List((a.length + 1) * w);
    for (var i = a.length - 1; i >= 0; i--) {
      for (var j = b.length - 1; j >= 0; j--) {
        table[i * w + j] = a[i] == b[j]
            ? table[(i + 1) * w + j + 1] + 1
            : (table[(i + 1) * w + j] >= table[i * w + j + 1]
                ? table[(i + 1) * w + j]
                : table[i * w + j + 1]);
      }
    }

    final out = <DiffLine>[];
    var i = 0;
    var j = 0;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        out.add(DiffLine(DiffOp.same, a[i]));
        i++;
        j++;
      } else if (table[(i + 1) * w + j] >= table[i * w + j + 1]) {
        out.add(DiffLine(DiffOp.removed, a[i]));
        i++;
      } else {
        out.add(DiffLine(DiffOp.added, b[j]));
        j++;
      }
    }
    for (; i < a.length; i++) {
      out.add(DiffLine(DiffOp.removed, a[i]));
    }
    for (; j < b.length; j++) {
      out.add(DiffLine(DiffOp.added, b[j]));
    }
    return out;
  }
}
