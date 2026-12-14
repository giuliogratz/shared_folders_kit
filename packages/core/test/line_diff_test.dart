import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

String show(List<DiffLine> lines) => lines.map((l) => l.toString()).join('|');

void main() {
  test('testi uguali: tutte righe uguali', () {
    final d = LineDiff.compute('a\nb\nc\n', 'a\nb\nc\n');
    expect(show(d), '  a|  b|  c');
    expect(LineDiff.changedCount(d), 0);
  });

  test('riga cambiata: tolta e aggiunta, il resto uguale', () {
    final d = LineDiff.compute('a\nb\nc\n', 'a\nB\nc\n');
    expect(show(d), '  a|- b|+ B|  c');
    expect(LineDiff.changedCount(d), 2);
  });

  test('righe aggiunte e tolte in punti diversi', () {
    final d = LineDiff.compute('a\nb\nc\nd\n', 'a\nx\nb\nd\ne\n');
    expect(show(d), '  a|+ x|  b|- c|  d|+ e');
  });

  test('inizio o fine vuoti', () {
    expect(show(LineDiff.compute('', 'a\nb\n')), '+ a|+ b');
    expect(show(LineDiff.compute('a\nb\n', '')), '- a|- b');
    expect(LineDiff.compute('', ''), isEmpty);
  });

  test('a capo finale e CRLF non contano', () {
    expect(LineDiff.changedCount(LineDiff.compute('a\r\nb\r\n', 'a\nb')), 0);
  });

  test('le righe uguali restano nell\'ordine dei due testi', () {
    final before = [for (var i = 0; i < 40; i++) 'riga $i'];
    final after = [...before]
      ..removeAt(10)
      ..insert(25, 'nuova')
      ..[30] = 'cambiata';
    final d = LineDiff.compute(before.join('\n'), after.join('\n'));
    expect(
      [
        for (final l in d)
          if (l.op != DiffOp.added) l.text
      ],
      before,
      reason: 'togliendo le aggiunte si ritrova il primo testo',
    );
    expect(
      [
        for (final l in d)
          if (l.op != DiffOp.removed) l.text
      ],
      after,
      reason: 'togliendo le tolte si ritrova il secondo testo',
    );
  });

  test(
      'oltre il limite di celle la parte centrale è tutta tolta e tutta '
      'aggiunta, ma inizio e fine uguali restano', () {
    final before = ['inizio', for (var i = 0; i < 50; i++) 'a$i', 'fine'];
    final after = ['inizio', for (var i = 0; i < 50; i++) 'b$i', 'fine'];
    final d = LineDiff.compute(
      before.join('\n'),
      after.join('\n'),
      maxCells: 100,
    );
    expect(d.first, const DiffLine(DiffOp.same, 'inizio'));
    expect(d.last, const DiffLine(DiffOp.same, 'fine'));
    expect(LineDiff.changedCount(d), 100);
    expect(d[1].op, DiffOp.removed);
    expect(d[50].op, DiffOp.removed);
    expect(d[51].op, DiffOp.added);
  });

  test('due file lunghi con una sola riga cambiata si confrontano subito', () {
    final lines = [for (var i = 0; i < 20000; i++) 'riga $i'];
    final other = [...lines]..[10000] = 'diversa';
    final sw = Stopwatch()..start();
    final d = LineDiff.compute(lines.join('\n'), other.join('\n'));
    expect(LineDiff.changedCount(d), 2);
    expect(sw.elapsedMilliseconds, lessThan(2000));
  });
}
