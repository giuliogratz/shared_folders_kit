import 'dart:convert';
import 'dart:io';

import 'atomic_file.dart';
import 'data_layout.dart';
import 'sync_names.dart';

// Conflitti di Syncthing: sistemarli da soli senza perdere niente.
//
// Quando due dispositivi cambiano lo stesso file prima di sincronizzarsi,
// Syncthing lascia una versione sul nome normale e salva l'altra accanto, come
// `nota.sync-conflict-20261116-101010-ABCDEFG.md`. Il [ConflictResolver] sceglie
// la versione che vale e mette da parte le altre, con il suffisso
// [SyncNames.parkedSuffix], dove l'utente può rivederle e ripristinarle.
//
// Le regole, in breve:
//  1. Un documento, un file. Il conflitto è per documento intero: niente unione
//     campo per campo (salvo ciò che un'app decide in [ConflictCodec.merge]).
//  2. Vince la versione con la data di modifica più recente. La data è quella
//     scritta DENTRO il documento, non la data del file: Syncthing può cambiare
//     quest'ultima rinominando. A parità, vale il contenuto canonico "maggiore":
//     arbitrario, ma uguale su ogni dispositivo.
//  3. Non si perde niente. Ogni versione diversa da quella che vince si conserva
//     (anche il file normale, se sta per essere sostituito). Si elimina solo una
//     copia con lo stesso contenuto della versione che vince.
//  4. Un file normale che vince non si tocca: potrebbe essere scritto a mano.
//  5. La risoluzione legge, decide e scrive in una sola chiamata: se un file
//     cambia nel frattempo (l'utente salva, arriva un'altra sincronizzazione) il
//     documento si salta e si riprova alla chiamata dopo. Mai sovrascrivere con
//     una scelta fatta su dati ormai vecchi.
//  6. Non lancia mai: un guasto su un documento lo lascia com'è.
//  7. È idempotente, e due dispositivi che sistemano lo stesso conflitto nello
//     stesso momento ottengono gli stessi file (stessi nomi, stesso contenuto).

/// Un documento interpretato da [ConflictCodec.parse].
final class ConflictDocument {
  const ConflictDocument({required this.canonical, this.modified});

  /// Contenuto in forma canonica: due testi con la stessa forma canonica sono
  /// lo stesso documento, anche se scritti in modo diverso (spazi, ordine delle
  /// chiavi). Serve a riconoscere i duplicati e a decidere a parità di data.
  final String canonical;

  /// Quando il documento è stato modificato l'ultima volta, letta dal suo
  /// contenuto. `null` se manca: vale come la più vecchia di tutte.
  final DateTime? modified;
}

/// Una versione di un documento, come la vede [ConflictCodec.merge].
final class ConflictVersion {
  const ConflictVersion({
    required this.text,
    required this.doc,
    required this.isOriginal,
  });

  final String text;
  final ConflictDocument doc;

  /// `true` per il file normale, `false` per una copia in conflitto.
  final bool isOriginal;
}

/// Ciò che il kit non può sapere del formato dei documenti di un'app. Se ne
/// scrive uno per app (per i file JSON c'è già `JsonConflictCodec`).
abstract class ConflictCodec {
  const ConflictCodec();

  /// Interpreta il testo di un documento. [relPath] è il percorso del
  /// DOCUMENTO (non della copia in conflitto), per sapere di che tipo è.
  /// Restituisce `null` se il testo non è un documento valido.
  ConflictDocument? parse(String relPath, String text);

  /// Lo stesso documento con la data di modifica [at] (serve a ripristinare una
  /// versione scartata: così diventa la più recente).
  String restamp(String relPath, String text, DateTime at);

  /// Una frase per l'utente che dice di che documento si tratta
  /// (per esempio `Elemento "Comprare il latte"`).
  String describe(String relPath, String text) => SyncNames.baseName(relPath);

  /// I documenti di questo percorso non cambiano mai dopo la scrittura: vale
  /// sempre il file normale e le copie non lo possono sostituire.
  bool isImmutable(String relPath) => false;

  /// Unione di più versioni, quando la regola "vince la più recente" non basta
  /// (per esempio le mappe delle impostazioni). Restituisce il testo del
  /// documento unito, oppure `null` per tenere [winner]. Il testo restituito
  /// deve poter essere letto da [parse].
  String? merge(
    String relPath,
    List<ConflictVersion> versions,
    ConflictVersion winner,
  ) =>
      null;
}

/// Esito della sistemazione di un documento.
enum ConflictOutcome {
  /// Sistemato (o non c'era più niente da fare).
  resolved,

  /// Un file è cambiato mentre si decideva: non si è toccato niente, si
  /// riprova alla prossima chiamata.
  skippedChanged,

  /// Il file normale non è un documento valido: non si è toccato niente.
  invalid,

  /// Un errore di lettura o scrittura: non si riprova fino a [ConflictResolver.resetAttempts].
  failed,
}

/// Un documento con una o più copie in conflitto.
final class ConflictGroup {
  const ConflictGroup(this.relPath, this.copies);

  /// Percorso relativo del documento (il file normale, che può anche non esserci).
  final String relPath;

  /// Percorsi relativi delle copie in conflitto, in ordine alfabetico.
  final List<String> copies;
}

/// Che cosa si è fatto per un documento.
final class ConflictResult {
  const ConflictResult(
    this.relPath,
    this.outcome, {
    this.parked = const [],
    this.deleted = const [],
    this.wroteDocument = false,
    this.message,
  });

  final String relPath;
  final ConflictOutcome outcome;

  /// Versioni messe da parte (percorsi relativi, con `.risolto`).
  final List<String> parked;

  /// Copie eliminate perché identiche alla versione che vale.
  final List<String> deleted;

  /// Il file normale è stato sostituito con un'altra versione.
  final bool wroteDocument;

  final String? message;

  /// È cambiato qualcosa sul disco.
  bool get changed => wroteDocument || parked.isNotEmpty || deleted.isNotEmpty;
}

/// L'esito di una chiamata a [ConflictResolver.resolve].
final class ConflictReport {
  const ConflictReport(this.results);

  static const ConflictReport empty = ConflictReport([]);

  final List<ConflictResult> results;

  /// Qualcosa è cambiato sul disco: conviene rileggere la cartella.
  bool get changed => results.any((r) => r.changed);

  /// Documenti sistemati con almeno una modifica sul disco.
  int get resolved => results
      .where((r) => r.outcome == ConflictOutcome.resolved && r.changed)
      .length;

  /// Documenti sistemati che hanno lasciato una versione messa da parte, cioè
  /// qualcosa da rivedere. Un documento la cui copia era identica all'originale
  /// conta in [resolved] ma non qui: non c'è niente da guardare.
  int get toReview => results
      .where(
          (r) => r.outcome == ConflictOutcome.resolved && r.parked.isNotEmpty)
      .length;

  /// Copie eliminate perché identiche al file normale, che è rimasto com'era
  /// (non si è perso niente: il contenuto è ancora lì). Non conta la copia che
  /// ha vinto: quella è finita al posto del file normale, non è stata eliminata.
  int get removedIdentical => results
      .where((r) => r.outcome == ConflictOutcome.resolved && !r.wroteDocument)
      .fold(0, (n, r) => n + r.deleted.length);
}

/// Una versione messa da parte: il file `….risolto` e ciò che c'è scritto.
final class ParkedVersion {
  const ParkedVersion({
    required this.file,
    required this.relPath,
    required this.originalPath,
    required this.text,
    required this.doc,
    required this.description,
  });

  final File file;

  /// Percorso relativo del file messo da parte.
  final String relPath;

  /// Percorso relativo del documento a cui appartiene.
  final String originalPath;

  /// Il testo com'è sul disco.
  final String text;

  /// `null` se il testo non è un documento valido: si può rivedere ed
  /// eliminare, non ripristinare.
  final ConflictDocument? doc;

  /// Descrizione per l'utente ([ConflictCodec.describe]).
  final String description;

  /// Il contenuto in forma canonica (quello da confrontare con la versione in
  /// vigore), oppure il testo stesso se non è valido.
  String get canonical => doc?.canonical ?? text;

  DateTime? get modified => doc?.modified;
}

/// Sistema i conflitti di Syncthing e tiene le versioni scartate rivedibili.
///
/// Un'istanza per cartella dati, tenuta per tutta la vita dell'app: ricorda
/// quali documenti hanno già dato errore (per non riprovare in continuazione) e
/// quanti ne ha sistemati da quando l'utente ha guardato l'ultima volta.
final class ConflictResolver {
  ConflictResolver({required this.layout, required this.codec});

  final DataLayout layout;
  final ConflictCodec codec;

  bool _running = false;
  final Set<String> _failed = {};
  int _resolvedSinceSeen = 0;
  int _identicalRemoved = 0;

  /// Documenti sistemati da quando si è chiamato [markSeen] l'ultima volta e
  /// che hanno lasciato una versione da rivedere: serve a mostrare "1 conflitto
  /// sistemato: rivedilo qui". Le copie identiche all'originale, eliminate
  /// senza lasciare niente, non contano (vedi [identicalRemoved]).
  int get resolvedSinceSeen => _resolvedSinceSeen;

  /// Copie identiche all'originale eliminate da quando esiste questo oggetto
  /// (di norma, da quando l'app è stata aperta). Non si azzera con [markSeen]:
  /// serve a spiegare perché un conflitto è sparito senza lasciare versioni.
  int get identicalRemoved => _identicalRemoved;

  /// L'utente ha visto l'elenco: azzera [resolvedSinceSeen].
  void markSeen() => _resolvedSinceSeen = 0;

  /// Dimentica i documenti che hanno dato errore: la prossima [resolve] li
  /// riprova.
  void resetAttempts() => _failed.clear();

  // ---- trovare ---------------------------------------------------------------

  /// I documenti con copie in conflitto ancora da sistemare, in ordine di
  /// percorso. Non legge i file e non scrive.
  Future<List<ConflictGroup>> find(Directory root) async {
    final byDoc = <String, List<String>>{};
    for (final dir in layout.directories) {
      final d = dir.isEmpty ? root : Directory('${root.path}/$dir');
      if (!await d.exists()) continue;
      await for (final e in d.list(followLinks: false)) {
        if (e is! File) continue;
        final name = e.uri.pathSegments.last;
        if (SyncNames.isIgnorable(name) || !SyncNames.isOpenConflict(name)) {
          continue;
        }
        final rel = dir.isEmpty ? name : '$dir/$name';
        if (!layout.isData(rel)) continue;
        final original = SyncNames.conflictOriginal(name);
        if (original == null) continue;
        final docRel = dir.isEmpty ? original : '$dir/$original';
        byDoc.putIfAbsent(docRel, () => []).add(rel);
      }
    }
    return [
      for (final k in byDoc.keys.toList()..sort())
        ConflictGroup(k, byDoc[k]!..sort()),
    ];
  }

  // ---- sistemare -------------------------------------------------------------

  /// Sistema tutti i conflitti trovati sotto [root]. Non lancia mai. Se è già
  /// in corso una chiamata restituisce subito un esito vuoto.
  ///
  /// Dopo una chiamata con [ConflictReport.changed] conviene rileggere la
  /// cartella; senza modifiche no (altrimenti si gira in tondo).
  Future<ConflictReport> resolve(Directory root) async {
    if (_running) return ConflictReport.empty;
    _running = true;
    try {
      final results = <ConflictResult>[];
      for (final g in await find(root)) {
        if (g.copies.every(_failed.contains)) continue;
        ConflictResult r;
        try {
          r = await _resolveGroup(root, g);
        } on Object catch (e) {
          r = ConflictResult(
            g.relPath,
            ConflictOutcome.failed,
            message: '$e',
          );
        }
        if (r.outcome == ConflictOutcome.failed) _failed.addAll(g.copies);
        results.add(r);
      }
      final report = ConflictReport(results);
      _resolvedSinceSeen += report.toReview;
      _identicalRemoved += report.removedIdentical;
      return report;
    } on Object {
      return ConflictReport.empty;
    } finally {
      _running = false;
    }
  }

  Future<ConflictResult> _resolveGroup(Directory root, ConflictGroup g) async {
    final docFile = _file(root, g.relPath);
    final normal = await _read(docFile);

    // 1. leggere tutto, una volta
    final copies = <_Copy>[];
    for (final rel in g.copies) {
      final f = _file(root, rel);
      final r = await _read(f);
      if (r.missing) continue; // l'ha già sistemata un altro dispositivo
      copies.add(_Copy(rel, f, r));
    }
    if (copies.isEmpty) {
      return ConflictResult(g.relPath, ConflictOutcome.resolved);
    }

    // niente file normale: non si fa rivivere un documento che qualcuno ha
    // cancellato; le copie si mettono da parte e l'utente può ripristinarle
    if (normal.missing) {
      if (await docFile.exists()) {
        return ConflictResult(g.relPath, ConflictOutcome.skippedChanged);
      }
      final parked = <String>[];
      for (final c in copies) {
        parked.add(await _parkCopy(root, c));
      }
      return ConflictResult(g.relPath, ConflictOutcome.resolved,
          parked: parked);
    }

    // 2. interpretare
    final normalDoc =
        normal.text == null ? null : codec.parse(g.relPath, normal.text!);
    if (normalDoc == null) {
      return ConflictResult(
        g.relPath,
        ConflictOutcome.invalid,
        message: 'il file normale non è un documento valido',
      );
    }
    final docs = <_Copy, ConflictDocument>{};
    for (final c in copies) {
      final t = c.read.text;
      final d = t == null ? null : codec.parse(g.relPath, t);
      if (d != null) docs[c] = d;
    }

    // 3. scegliere
    var winnerText = normal.text!;
    var winnerDoc = normalDoc;
    if (!codec.isImmutable(g.relPath)) {
      var bestIsOriginal = true;
      for (final c in copies) {
        final d = docs[c];
        if (d != null && _beats(d, winnerDoc)) {
          winnerText = c.read.text!;
          winnerDoc = d;
          bestIsOriginal = false;
        }
      }
      final merged = codec.merge(
        g.relPath,
        [
          ConflictVersion(text: normal.text!, doc: normalDoc, isOriginal: true),
          for (final c in copies)
            if (docs[c] != null)
              ConflictVersion(
                text: c.read.text!,
                doc: docs[c]!,
                isOriginal: false,
              ),
        ],
        ConflictVersion(
          text: winnerText,
          doc: winnerDoc,
          isOriginal: bestIsOriginal,
        ),
      );
      if (merged != null) {
        final md = codec.parse(g.relPath, merged);
        if (md != null) {
          winnerText = merged;
          winnerDoc = md;
        }
      }
    }
    final replaceNormal = normalDoc.canonical != winnerDoc.canonical;

    // 4. nessun file deve essere cambiato da quando li ho letti
    if (!await _unchanged(docFile, normal)) {
      return ConflictResult(g.relPath, ConflictOutcome.skippedChanged);
    }
    for (final c in copies) {
      if (!await _unchanged(c.file, c.read)) {
        return ConflictResult(g.relPath, ConflictOutcome.skippedChanged);
      }
    }

    // 5. agire: prima si mette al sicuro, poi si sostituisce
    final parked = <String>[];
    final deleted = <String>[];
    if (replaceNormal) {
      parked.add(await _parkText(root, g.relPath, normal.text!, normalDoc));
      await AtomicFile.writeString(docFile, winnerText);
    }
    for (final c in copies) {
      try {
        final d = docs[c];
        if (d != null && d.canonical == winnerDoc.canonical) {
          await c.file.delete();
          deleted.add(c.rel);
        } else {
          parked.add(await _parkCopy(root, c));
        }
      } on FileSystemException {
        // sparita nel frattempo: l'ha sistemata un altro dispositivo
      }
    }
    return ConflictResult(
      g.relPath,
      ConflictOutcome.resolved,
      parked: parked,
      deleted: deleted,
      wroteDocument: replaceNormal,
    );
  }

  /// [a] vince su [b]? Data più recente; a parità il contenuto maggiore.
  static bool _beats(ConflictDocument a, ConflictDocument b) {
    final c = _when(a).compareTo(_when(b));
    if (c != 0) return c > 0;
    return a.canonical.compareTo(b.canonical) > 0;
  }

  static DateTime _when(ConflictDocument d) =>
      d.modified?.toUtc() ??
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  // ---- versioni messe da parte -----------------------------------------------

  /// Le versioni messe da parte sotto [root], per documento e poi per nome.
  Future<List<ParkedVersion>> parked(Directory root) async {
    final out = <ParkedVersion>[];
    for (final dir in layout.directories) {
      final d = dir.isEmpty ? root : Directory('${root.path}/$dir');
      if (!await d.exists()) continue;
      await for (final e in d.list(followLinks: false)) {
        if (e is! File) continue;
        final name = e.uri.pathSegments.last;
        if (SyncNames.isIgnorable(name) || !SyncNames.isParked(name)) continue;
        final original = SyncNames.conflictOriginal(name);
        if (original == null) continue;
        final docRel = dir.isEmpty ? original : '$dir/$original';
        if (!layout.isData(docRel)) continue;
        final rel = dir.isEmpty ? name : '$dir/$name';
        final r = await _read(e);
        if (r.missing) continue;
        final text = r.text ?? '';
        ConflictDocument? doc;
        var description = name;
        if (r.text != null) {
          try {
            doc = codec.parse(docRel, text);
            if (doc != null) description = codec.describe(docRel, text);
          } on Object {
            doc = null;
          }
        }
        out.add(
          ParkedVersion(
            file: e,
            relPath: rel,
            originalPath: docRel,
            text: text,
            doc: doc,
            description: description,
          ),
        );
      }
    }
    out.sort((a, b) {
      final c = a.originalPath.compareTo(b.originalPath);
      return c != 0 ? c : a.relPath.compareTo(b.relPath);
    });
    return out;
  }

  /// La versione in vigore del documento di [v] (contenuto canonico e data di
  /// modifica), oppure `null` se il file non c'è o non è valido.
  Future<ConflictDocument?> currentDocument(
    Directory root,
    ParkedVersion v,
  ) async {
    final r = await _read(_file(root, v.originalPath));
    if (r.text == null) return null;
    return codec.parse(v.originalPath, r.text!);
  }

  /// Il contenuto in forma canonica della versione in vigore, oppure `null`.
  /// Per confrontarlo con [ParkedVersion.canonical] (vedi `LineDiff`).
  Future<String?> currentCanonical(Directory root, ParkedVersion v) async =>
      (await currentDocument(root, v))?.canonical;

  /// Rimette in vigore [v]: diventa la versione più recente del documento.
  /// Quella in vigore, se è diversa, si mette da parte: ripristinare si può
  /// annullare ripristinando a sua volta quella. Lancia se non riesce.
  Future<void> restore(
    Directory root,
    ParkedVersion v, {
    DateTime? now,
  }) async {
    final parkedRead = await _read(v.file);
    final text = parkedRead.text;
    final doc = text == null ? null : codec.parse(v.originalPath, text);
    if (text == null || doc == null) {
      throw const FormatException(
        'La versione messa da parte non è un documento valido',
      );
    }
    final docFile = _file(root, v.originalPath);
    final current = await _read(docFile);
    if (current.exists && current.text == null) {
      throw FileSystemException(
        'Il file attuale non si può leggere come testo',
        docFile.path,
      );
    }
    var at = (now ?? DateTime.now()).toUtc();
    if (current.text != null) {
      final curDoc = codec.parse(v.originalPath, current.text!);
      if (curDoc == null || curDoc.canonical != doc.canonical) {
        await _parkText(root, v.originalPath, current.text!, curDoc);
      }
      final curTime = curDoc?.modified?.toUtc();
      if (curTime != null && !at.isAfter(curTime)) {
        at = curTime.add(const Duration(milliseconds: 1));
      }
    }
    await AtomicFile.writeString(
      docFile,
      codec.restamp(v.originalPath, text, at),
    );
    try {
      await v.file.delete();
    } on FileSystemException {
      // già sparita
    }
  }

  /// Elimina per sempre [v]. Non lancia se il file non c'è più.
  Future<void> discard(ParkedVersion v) async {
    try {
      await v.file.delete();
    } on FileSystemException {
      // già sparita
    }
  }

  // ---- mettere da parte ------------------------------------------------------

  /// Rinomina una copia in conflitto aggiungendo `.risolto`. Se esiste già una
  /// versione messa da parte con quel nome: se è uguale, basta eliminare la
  /// copia; se è diversa, si aggiunge un numero.
  Future<String> _parkCopy(Directory root, _Copy c) async {
    final dir = DataLayout.directoryOf(c.rel);
    final name = SyncNames.baseName(c.rel);
    var k = 1;
    while (true) {
      final candidate =
          '${k == 1 ? name : _withNumber(name, k)}${SyncNames.parkedSuffix}';
      final target = File('${c.file.parent.path}/$candidate');
      if (!await target.exists()) {
        await c.file.rename(target.path);
        return dir.isEmpty ? candidate : '$dir/$candidate';
      }
      final existing = await _read(target);
      if (existing.text != null && existing.text == c.read.text) {
        await c.file.delete();
        return dir.isEmpty ? candidate : '$dir/$candidate';
      }
      k++;
    }
  }

  /// Salva [text] (la versione che sta per essere sostituita) accanto al
  /// documento. Il nome dipende solo dal contenuto (la data di modifica scritta
  /// nel documento e un'impronta): due dispositivi che salvano la stessa
  /// versione ottengono lo stesso file, non due.
  Future<String> _parkText(
    Directory root,
    String docRel,
    String text,
    ConflictDocument? doc,
  ) async {
    final dir = DataLayout.directoryOf(docRel);
    final name = SyncNames.baseName(docRel);
    final dot = name.lastIndexOf('.');
    final stem = dot <= 0 ? name : name.substring(0, dot);
    final ext = dot <= 0 ? '' : name.substring(dot);
    final canonical = doc?.canonical ?? text;
    final base = '$stem${SyncNames.conflictMarker}${_stamp(doc?.modified)}'
        '-locale-${_fingerprint(canonical)}';
    var k = 1;
    while (true) {
      final candidate =
          '$base${k == 1 ? '' : '-$k'}$ext${SyncNames.parkedSuffix}';
      final rel = dir.isEmpty ? candidate : '$dir/$candidate';
      final target = _file(root, rel);
      if (!await target.exists()) {
        await AtomicFile.writeString(target, text);
        return rel;
      }
      final existing = await _read(target);
      final et = existing.text;
      if (et != null) {
        if (et == text) return rel;
        if (doc != null && codec.parse(docRel, et)?.canonical == canonical) {
          return rel;
        }
      }
      k++;
    }
  }

  /// `nome.sync-conflict-…-ID.md` → `nome.sync-conflict-…-ID-2.md`.
  static String _withNumber(String name, int k) {
    final i = name.indexOf(SyncNames.conflictMarker);
    final rest = name.substring(i + SyncNames.conflictMarker.length);
    final dot = rest.lastIndexOf('.');
    var cut = name.length;
    if (dot >= 0 && !rest.substring(dot).startsWith(SyncNames.conflictMarker)) {
      cut = name.length - (rest.length - dot);
    }
    return '${name.substring(0, cut)}-$k${name.substring(cut)}';
  }

  /// `20261210-113000` (UTC); senza data, quella dell'epoca.
  static String _stamp(DateTime? t) {
    final u = t?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year.toString().padLeft(4, '0')}${two(u.month)}${two(u.day)}-'
        '${two(u.hour)}${two(u.minute)}${two(u.second)}';
  }

  /// Impronta FNV-1a a 32 bit del testo, in esadecimale: serve solo a dare un
  /// nome stabile, non a proteggere niente (le collisioni si controllano).
  static String _fingerprint(String text) {
    var h = 0x811c9dc5;
    for (final b in utf8.encode(text)) {
      h ^= b;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16).padLeft(8, '0');
  }

  // ---- lettura ---------------------------------------------------------------

  static File _file(Directory root, String rel) => File('${root.path}/$rel');

  static Future<_Read> _read(File f) async {
    final List<int> bytes;
    try {
      bytes = await f.readAsBytes();
    } on PathNotFoundException {
      return const _Read.missing();
    }
    try {
      return _Read.text(utf8.decode(bytes));
    } on FormatException {
      return const _Read.undecodable();
    }
  }

  /// Il file è ancora com'era quando lo si è letto?
  static Future<bool> _unchanged(File f, _Read before) async {
    final now = await _read(f);
    return now.missing == before.missing && now.text == before.text;
  }
}

/// Esito della lettura di un file: manca, non è testo valido, oppure il testo.
final class _Read {
  const _Read.missing()
      : missing = true,
        text = null;
  const _Read.undecodable()
      : missing = false,
        text = null;
  const _Read.text(String this.text) : missing = false;

  final bool missing;
  final String? text;

  bool get exists => !missing;
}

final class _Copy {
  _Copy(this.rel, this.file, this.read);

  final String rel;
  final File file;
  final _Read read;
}
