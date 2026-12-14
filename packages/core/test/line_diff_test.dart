import 'dart:math';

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

  group('fold', () {
    List<DiffLine> diff(List<String> a, List<String> b) =>
        LineDiff.compute(a.join('\n'), b.join('\n'));

    String shape(List<DiffBlock> blocks) => blocks
        .map((b) =>
            b.isSkipped ? 'omesse ${b.skipped}' : 'righe ${b.lines.length}')
        .join(' | ');

    final base = [for (var i = 0; i < 21; i++) 'riga $i'];

    test('niente di cambiato: tutto omesso', () {
      final blocks = LineDiff.fold(diff(base, base));
      expect(shape(blocks), 'omesse 21');
    });

    test('una modifica in mezzo: due righe di contesto per parte', () {
      final other = [...base]..[10] = 'cambiata';
      final blocks = LineDiff.fold(diff(base, other));
      // 10 uguali, 1 tolta, 1 aggiunta, 10 uguali: 8 omesse, 6 mostrate, 8 omesse
      expect(shape(blocks), 'omesse 8 | righe 6 | omesse 8');
      expect(blocks[1].lines.map((l) => l.text).toList(), [
        'riga 8',
        'riga 9',
        'riga 10',
        'cambiata',
        'riga 11',
        'riga 12',
      ]);
    });

    test(
        'modifica all\'inizio o alla fine: niente blocco omesso dal lato '
        'del bordo', () {
      final first = [...base]..[0] = 'x';
      expect(shape(LineDiff.fold(diff(base, first))), 'righe 4 | omesse 18');
      final last = [...base]..[20] = 'x';
      expect(shape(LineDiff.fold(diff(base, last))), 'omesse 18 | righe 4');
    });

    test('due modifiche vicine si uniscono; lontane restano separate', () {
      List<String> gap(int same) =>
          ['a', 'b', ...List.generate(same, (i) => 'm$i'), 'c', 'd'];
      List<String> changed(int same) => [
            'a',
            'B',
            ...List.generate(same, (i) => 'm$i'),
            'C',
            'd',
          ];
      // contesto 2: con 4 righe uguali in mezzo si mostrano tutte e quattro
      expect(shape(LineDiff.fold(diff(gap(4), changed(4)))), 'righe 10');
      // con 5 ne resterebbe una sola da omettere: si mostra anche quella
      expect(shape(LineDiff.fold(diff(gap(5), changed(5)))), 'righe 11');
      // con 6 se ne omettono due
      expect(
        shape(LineDiff.fold(diff(gap(6), changed(6)))),
        'righe 5 | omesse 2 | righe 5',
      );
    });

    test('contesto zero: solo le righe cambiate', () {
      final other = [...base]..[10] = 'cambiata';
      expect(
        shape(LineDiff.fold(diff(base, other), context: 0)),
        'omesse 10 | righe 2 | omesse 10',
      );
      expect(
        shape(LineDiff.fold(diff(base, other), context: -3)),
        'omesse 10 | righe 2 | omesse 10',
      );
    });

    test('una sola riga uguale fra due zone mostrate non si omette', () {
      final other = [...base]
        ..[0] = 'x'
        ..[6] = 'y';
      // fra le due modifiche restano 5 righe uguali: 2 di contesto per parte
      // e una in mezzo, che si mostra invece di scrivere "1 riga omessa"
      expect(shape(LineDiff.fold(diff(base, other))), 'righe 11 | omesse 12');
    });

    test(
        'proprietà: i blocchi coprono tutte le righe, nell\'ordine, e '
        'mostrano ogni riga cambiata', () {
      final rnd = Random(42);
      for (var round = 0; round < 200; round++) {
        final n = rnd.nextInt(40);
        final a = [for (var i = 0; i < n; i++) 'r${rnd.nextInt(6)}'];
        final b = [...a];
        for (var k = rnd.nextInt(4); k > 0 && b.isNotEmpty; k--) {
          b[rnd.nextInt(b.length)] = 'x${rnd.nextInt(3)}';
        }
        if (rnd.nextBool()) b.insert(rnd.nextInt(b.length + 1), 'nuova');
        final lines = diff(a, b);
        final context = rnd.nextInt(4);
        final blocks = LineDiff.fold(lines, context: context);

        var covered = 0;
        final shown = <DiffLine>[];
        for (final bl in blocks) {
          covered += bl.isSkipped ? bl.skipped : bl.lines.length;
          shown.addAll(bl.lines);
        }
        expect(covered, lines.length, reason: 'round $round');
        expect(
          shown.where((l) => l.op != DiffOp.same).length,
          LineDiff.changedCount(lines),
          reason: 'round $round: righe cambiate mancanti',
        );
        // le righe mostrate restano nell'ordine originale
        var at = 0;
        for (final l in shown) {
          at = lines.indexOf(l, at) + 1;
          expect(at > 0, isTrue, reason: 'round $round: ordine');
        }
        // due blocchi omessi non sono mai vicini
        for (var i = 1; i < blocks.length; i++) {
          expect(blocks[i].isSkipped && blocks[i - 1].isSkipped, isFalse);
        }
      }
    });
  });
}
