import 'dart:convert';
import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Layout come quello di Granaio: documenti JSON in `docs/` (modificabili), in
/// `log/` (mai riscritti) e `settings.json` nella radice.
final DataLayout layout = DataLayout(
  directories: ['', 'docs', 'log'],
  accepts: (rel) {
    final name = SyncNames.baseName(rel);
    if (!name.endsWith('.json')) return false;
    if (DataLayout.directoryOf(rel).isEmpty) {
      return name == 'settings.json' ||
          name.startsWith('settings${SyncNames.conflictMarker}');
    }
    return true;
  },
);

JsonConflictCodec makeCodec() => JsonConflictCodec(
      modifiedField: 'modificato',
      immutable: (rel) => rel.startsWith('log/'),
      describeDocument: (rel, doc) => 'Documento "${doc['nome']}"',
    );

ConflictResolver makeResolver([ConflictCodec? codec]) =>
    ConflictResolver(layout: layout, codec: codec ?? makeCodec());

const t9 = '2026-12-10T09:00:00.000Z';
const t10 = '2026-12-10T10:00:00.000Z';
const t11 = '2026-12-10T11:00:00.000Z';
const t12 = '2026-12-10T12:00:00.000Z';

/// Testo canonico di un documento.
String doc(String nome, String modificato, {String id = 'a'}) =>
    JsonConflictCodec.canonicalText({
      'schema': 1,
      'id': id,
      'nome': nome,
      'modificato': modificato,
    });

const copyA = 'docs/a.sync-conflict-20261210-120000-ABCDEFG.json';

String read(Directory d, String rel) =>
    File('${d.path}/$rel').readAsStringSync();

List<String> parkedFiles(Directory d) =>
    filesUnder(d).where((p) => p.endsWith('.risolto')).toList();

/// Un codec che esegue [hook] quando legge un testo che contiene [marker]:
/// serve a simulare qualcosa che accade mentre il resolver sta decidendo.
class HookCodec extends JsonConflictCodec {
  HookCodec({required this.marker, required this.hook})
      : super(modifiedField: 'modificato');

  final String marker;
  final void Function() hook;
  int parses = 0;
  bool _fired = false;

  @override
  ConflictDocument? parse(String relPath, String text) {
    parses++;
    final d = super.parse(relPath, text);
    if (!_fired && text.contains(marker)) {
      _fired = true;
      hook();
    }
    return d;
  }
}

/// Unisce le mappe `alias` delle impostazioni, come fa Granaio.
class AliasMergeCodec extends JsonConflictCodec {
  AliasMergeCodec() : super(modifiedField: 'modificato');

  bool returnGarbage = false;

  @override
  String? merge(
    String relPath,
    List<ConflictVersion> versions,
    ConflictVersion winner,
  ) {
    if (returnGarbage) return 'non è json';
    final alias = <String, Object?>{};
    for (final v in versions) {
      final a = (jsonOf(v.text))['alias'];
      if (a is Map) {
        for (final e in a.entries) {
          alias.putIfAbsent(e.key.toString(), () => e.value);
        }
      }
    }
    final merged = jsonOf(winner.text);
    final won = merged['alias'];
    if (won is Map) {
      for (final e in won.entries) {
        alias[e.key.toString()] = e.value;
      }
    }
    merged['alias'] = alias;
    return JsonConflictCodec.canonicalText(merged);
  }
}

Map<String, dynamic> jsonOf(String text) =>
    Map<String, dynamic>.from(jsonDecode(text) as Map);

void main() {
  group('find', () {
    test('trova i documenti con copie aperte, in ordine, e salta il resto',
        () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('A', t10));
        put(dir, copyA, doc('A2', t11));
        put(dir, 'docs/a.sync-conflict-20261210-130000-ZZZZZZZ.json', 'x');
        put(dir, 'docs/b.sync-conflict-20261210-120000-ABCDEFG.json', 'x');
        put(dir, 'settings.sync-conflict-20261210-120000-ABCDEFG.json', 'x');
        put(dir, 'log/m.sync-conflict-20261210-120000-ABCDEFG.json', 'x');
        // da non considerare
        put(dir, 'docs/c.sync-conflict-20261210-120000-ABCDEFG.json.risolto',
            'x');
        put(dir, 'docs/.d.sync-conflict-20261210-120000-ABCDEFG.json', 'x');
        put(dir, 'docs/e.sync-conflict-20261210-120000-ABCDEFG.json~', 'x');
        put(dir, 'docs/f.sync-conflict-20261210-120000-ABCDEFG.txt', 'x');
        put(dir, 'altro/g.sync-conflict-20261210-120000-ABCDEFG.json', 'x');
        put(dir, 'docs/normale.json', 'x');

        final groups = await makeResolver().find(dir);
        expect([
          for (final g in groups) g.relPath
        ], [
          'docs/a.json',
          'docs/b.json',
          'log/m.json',
          'settings.json',
        ]);
        expect(groups.first.copies, [
          copyA,
          'docs/a.sync-conflict-20261210-130000-ZZZZZZZ.json',
        ]);
      });
    });

    test('la copia di una copia risale allo stesso documento', () async {
      await withTempDir((dir) async {
        put(dir, copyA, 'x');
        put(
          dir,
          'docs/a.sync-conflict-20261210-120000-ABCDEFG.sync-conflict-'
              '20261211-090000-HIJKLMN.json',
          'x',
        );
        final groups = await makeResolver().find(dir);
        expect(groups, hasLength(1));
        expect(groups.single.relPath, 'docs/a.json');
        expect(groups.single.copies, hasLength(2));
      });
    });

    test('cartella vuota o senza le sottocartelle: niente', () async {
      await withTempDir((dir) async {
        expect(await makeResolver().find(dir), isEmpty);
        final r = await makeResolver().resolve(dir);
        expect(r.results, isEmpty);
        expect(r.changed, isFalse);
      });
    });
  });

  group('resolve: chi vince', () {
    test(
        'vince la copia: il file normale diventa la copia e la versione '
        'vecchia viene messa da parte (il difetto del primo Granaio)',
        () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('vecchia', t10));
        put(dir, copyA, doc('copia', t11));

        final r = await makeResolver().resolve(dir);

        expect(r.results.single.outcome, ConflictOutcome.resolved);
        expect(r.results.single.wroteDocument, isTrue);
        expect(read(dir, 'docs/a.json'), doc('copia', t11));
        expect(File('${dir.path}/$copyA').existsSync(), isFalse);
        final parked = parkedFiles(dir);
        expect(parked, hasLength(1));
        expect(
          parked.single,
          matches(RegExp(
            r'^docs/a\.sync-conflict-20261210-100000-locale-[0-9a-f]{8}'
            r'\.json\.risolto$',
          )),
        );
        expect(read(dir, parked.single), doc('vecchia', t10));
        expect(r.results.single.deleted, [copyA]);
      });
    });

    test('vince il file normale: non si tocca e la copia viene messa da parte',
        () async {
      await withTempDir((dir) async {
        final f = put(dir, 'docs/a.json', doc('nuova', t11));
        final mtime = f.lastModifiedSync();
        put(dir, copyA, doc('copia vecchia', t10));

        final r = await makeResolver().resolve(dir);

        expect(r.results.single.wroteDocument, isFalse);
        expect(read(dir, 'docs/a.json'), doc('nuova', t11));
        expect(f.lastModifiedSync(), mtime);
        expect(parkedFiles(dir), ['$copyA.risolto']);
        expect(read(dir, '$copyA.risolto'), doc('copia vecchia', t10));
        expect(File('${dir.path}/$copyA').existsSync(), isFalse);
      });
    });

    test(
        'copia con lo stesso contenuto ma scritta diversamente: si elimina, '
        'il file normale (magari scritto a mano) resta com\'è', () async {
      await withTempDir((dir) async {
        const manuale = '{"schema":1,"id":"a","nome":"N","modificato":"$t10"}';
        put(dir, 'docs/a.json', manuale);
        put(dir, copyA, doc('N', t10));

        final r = await makeResolver().resolve(dir);

        expect(read(dir, 'docs/a.json'), manuale);
        expect(parkedFiles(dir), isEmpty);
        expect(filesUnder(dir), ['docs/a.json']);
        expect(r.results.single.deleted, [copyA]);
        expect(r.results.single.wroteDocument, isFalse);
      });
    });

    test('tre versioni: vince la più recente, le altre due si conservano',
        () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('normale', t10));
        put(dir, copyA, doc('copia1', t12));
        put(dir, 'docs/a.sync-conflict-20261210-130000-ZZZZZZZ.json',
            doc('copia2', t11));

        await makeResolver().resolve(dir);

        expect(read(dir, 'docs/a.json'), doc('copia1', t12));
        final texts = {for (final p in parkedFiles(dir)) read(dir, p)};
        expect(texts, {doc('normale', t10), doc('copia2', t11)});
        expect(
          filesUnder(dir).where((p) => !p.endsWith('.risolto')).toList(),
          ['docs/a.json'],
        );
      });
    });

    test(
        'stessa data e contenuti diversi: vince sempre lo stesso, in qualsiasi '
        'file si trovi', () async {
      Future<String> winner(String inNormal, String inCopy) async {
        late String out;
        await withTempDir((dir) async {
          put(dir, 'docs/a.json', doc(inNormal, t10));
          put(dir, copyA, doc(inCopy, t10));
          await makeResolver().resolve(dir);
          out = read(dir, 'docs/a.json');
        });
        return out;
      }

      expect(await winner('uno', 'due'), await winner('due', 'uno'));
    });

    test(
        'documenti che non si modificano: vale il file normale anche se la '
        'copia è più recente', () async {
      await withTempDir((dir) async {
        put(dir, 'log/m.json', doc('normale', t10, id: 'm'));
        const copy = 'log/m.sync-conflict-20261210-120000-ABCDEFG.json';
        put(dir, copy, doc('copia', t12, id: 'm'));

        await makeResolver().resolve(dir);

        expect(read(dir, 'log/m.json'), doc('normale', t10, id: 'm'));
        expect(read(dir, '$copy.risolto'), doc('copia', t12, id: 'm'));
      });
    });

    test(
        'senza file normale non si fa rivivere un documento cancellato: le '
        'copie si mettono da parte', () async {
      await withTempDir((dir) async {
        put(dir, copyA, doc('copia', t11));
        final r = await makeResolver().resolve(dir);

        expect(File('${dir.path}/docs/a.json').existsSync(), isFalse);
        expect(parkedFiles(dir), ['$copyA.risolto']);
        expect(r.results.single.outcome, ConflictOutcome.resolved);
        expect(r.changed, isTrue);
      });
    });

    test(
        'una copia non valida si conserva e non impedisce di sistemare il '
        'resto', () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('normale', t10));
        put(dir, copyA, doc('buona', t11));
        const bad = 'docs/a.sync-conflict-20261210-130000-ZZZZZZZ.json';
        put(dir, bad, '{ non è json');
        File('${dir.path}/docs/a.sync-conflict-20261210-140000-QQQQQQQ.json')
            .writeAsBytesSync([0xff, 0xfe, 0x00, 0x41]);

        final r = await makeResolver().resolve(dir);

        expect(read(dir, 'docs/a.json'), doc('buona', t11));
        expect(r.results.single.outcome, ConflictOutcome.resolved);
        expect(read(dir, '$bad.risolto'), '{ non è json');
        expect(
            parkedFiles(dir), hasLength(3)); // normale vecchio + 2 non valide
      });
    });

    test('file normale non valido: non si tocca niente', () async {
      for (final bytes in [
        '{ non è json'.codeUnits,
        [0xff, 0xfe, 0x00, 0x41],
      ]) {
        await withTempDir((dir) async {
          Directory('${dir.path}/docs').createSync();
          File('${dir.path}/docs/a.json').writeAsBytesSync(bytes);
          put(dir, copyA, doc('copia', t11));
          final before = filesUnder(dir);

          final r = await makeResolver().resolve(dir);

          expect(r.results.single.outcome, ConflictOutcome.invalid);
          expect(r.changed, isFalse);
          expect(filesUnder(dir), before);
          expect(File('${dir.path}/docs/a.json').readAsBytesSync(), bytes);
        });
      }
    });

    test('più documenti nella stessa passata, anche in cartelle diverse',
        () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('A', t10));
        put(dir, copyA, doc('A2', t11));
        put(dir, 'docs/b.json', doc('B', t12, id: 'b'));
        put(dir, 'docs/b.sync-conflict-20261210-120000-ABCDEFG.json',
            doc('B2', t10, id: 'b'));
        put(dir, 'settings.json', doc('S', t10, id: 's'));
        put(dir, 'settings.sync-conflict-20261210-120000-ABCDEFG.json',
            doc('S2', t11, id: 's'));

        final r = await makeResolver().resolve(dir);

        expect(r.resolved, 3);
        expect(read(dir, 'docs/a.json'), doc('A2', t11));
        expect(read(dir, 'docs/b.json'), doc('B', t12, id: 'b'));
        expect(read(dir, 'settings.json'), doc('S2', t11, id: 's'));
      });
    });
  });

  group('resolve: sicurezza', () {
    test('è idempotente: la seconda chiamata non trova né cambia niente',
        () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('vecchia', t10));
        put(dir, copyA, doc('copia', t11));
        final resolver = makeResolver();
        await resolver.resolve(dir);
        final files = filesUnder(dir);
        final texts = {for (final p in files) p: read(dir, p)};

        final again = await resolver.resolve(dir);

        expect(again.results, isEmpty);
        expect(again.changed, isFalse);
        expect(filesUnder(dir), files);
        expect({for (final p in filesUnder(dir)) p: read(dir, p)}, texts);
      });
    });

    test(
        'l\'utente salva mentre si decide: non si sovrascrive la sua modifica '
        'con una scelta vecchia, e alla chiamata dopo vince lei', () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('v1', t10));
        put(dir, copyA, doc('v2-copia', t11));
        final user = doc('v3-utente', t12);
        final codec = HookCodec(
          marker: 'v2-copia',
          hook: () => put(dir, 'docs/a.json', user),
        );
        final resolver = makeResolver(codec);

        final first = await resolver.resolve(dir);

        expect(first.results.single.outcome, ConflictOutcome.skippedChanged);
        expect(first.changed, isFalse);
        expect(read(dir, 'docs/a.json'), user);
        expect(File('${dir.path}/$copyA').existsSync(), isTrue);
        expect(parkedFiles(dir), isEmpty);

        // un documento saltato non è un errore: alla chiamata dopo si riprova
        final second = await resolver.resolve(dir);

        expect(second.results.single.outcome, ConflictOutcome.resolved);
        expect(read(dir, 'docs/a.json'), user);
        expect(read(dir, '$copyA.risolto'), doc('v2-copia', t11));
      });
    });

    test(
        'se la copia sparisce mentre si decide (l\'ha sistemata un altro '
        'dispositivo) non si fa danni e si riprova', () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('v1', t10));
        put(dir, copyA, doc('v2', t11));
        final codec = HookCodec(
          marker: '"v2"',
          hook: () => File('${dir.path}/$copyA').deleteSync(),
        );

        final r = await makeResolver(codec).resolve(dir);

        expect(r.results.single.outcome, ConflictOutcome.skippedChanged);
        expect(read(dir, 'docs/a.json'), doc('v1', t10));
        expect(parkedFiles(dir), isEmpty);
      });
    });

    test(
        'due dispositivi che sistemano lo stesso conflitto ottengono gli '
        'stessi file, con gli stessi nomi', () async {
      await withTempDir((a) async {
        await withTempDir((b) async {
          for (final d in [a, b]) {
            put(d, 'docs/a.json', doc('vecchia', t10));
            put(d, copyA, doc('copia', t11));
            put(d, 'docs/b.json', doc('B', t12, id: 'b'));
            put(d, 'docs/b.sync-conflict-20261210-120000-ABCDEFG.json',
                doc('B2', t10, id: 'b'));
          }
          await makeResolver().resolve(a);
          await makeResolver().resolve(b);

          expect(filesUnder(a), filesUnder(b));
          for (final p in filesUnder(a)) {
            expect(read(a, p), read(b, p), reason: p);
          }
        });
      });
    });

    test(
        'se la versione vecchia era già stata messa da parte (guasto a '
        'metà, o l\'altro dispositivo ha fatto prima) non nasce un duplicato',
        () async {
      await withTempDir((a) async {
        await withTempDir((b) async {
          for (final d in [a, b]) {
            put(d, 'docs/a.json', doc('vecchia', t10));
            put(d, copyA, doc('copia', t11));
          }
          await makeResolver().resolve(a);
          final parked = parkedFiles(a).single;
          // b: la versione vecchia è già al sicuro, ma il resto no
          put(b, parked, read(a, parked));

          await makeResolver().resolve(b);

          expect(filesUnder(b), filesUnder(a));
          expect(parkedFiles(b), hasLength(1));
        });
      });
    });

    test('un nome già occupato da un contenuto diverso non si sovrascrive',
        () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('nuova', t11));
        put(dir, copyA, doc('copia vecchia', t10));
        // qualcuno ha già messo da parte un'altra cosa con il nome della copia
        put(dir, '$copyA.risolto', doc('altra', t9));

        await makeResolver().resolve(dir);

        expect(read(dir, '$copyA.risolto'), doc('altra', t9));
        final texts = {for (final p in parkedFiles(dir)) read(dir, p)};
        expect(texts, {doc('altra', t9), doc('copia vecchia', t10)});
        expect(File('${dir.path}/$copyA').existsSync(), isFalse);
      });
    });

    test(
        'se la copia era già stata messa da parte (stesso nome, stesso '
        'contenuto) basta eliminare quella aperta', () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('nuova', t11));
        put(dir, copyA, doc('copia vecchia', t10));
        put(dir, '$copyA.risolto', doc('copia vecchia', t10));

        await makeResolver().resolve(dir);

        expect(File('${dir.path}/$copyA').existsSync(), isFalse);
        expect(parkedFiles(dir), ['$copyA.risolto']);
      });
    });

    test(
        'un errore su un documento non ferma gli altri e non si ripete '
        'all\'infinito', () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('A', t10));
        put(dir, copyA, doc('A2', t11));
        put(dir, 'docs/b.json', doc('B', t10, id: 'b'));
        put(dir, 'docs/b.sync-conflict-20261210-120000-ABCDEFG.json',
            doc('B2', t11, id: 'b'));
        var explode = true;
        var attemptsOnA = 0;
        final codec = _ThrowingCodec((rel) {
          if (rel == 'docs/a.json') attemptsOnA++;
          return explode && rel == 'docs/a.json';
        });
        final resolver = makeResolver(codec);

        final first = await resolver.resolve(dir);
        expect(
          first.results.map((r) => '${r.relPath}:${r.outcome.name}').toList(),
          ['docs/a.json:failed', 'docs/b.json:resolved'],
        );
        expect(read(dir, 'docs/b.json'), doc('B2', t11, id: 'b'));
        expect(read(dir, 'docs/a.json'), doc('A', t10));
        final tried = attemptsOnA;

        await resolver.resolve(dir);
        expect(attemptsOnA, tried,
            reason: 'non si riprova nella stessa sessione');

        explode = false;
        resolver.resetAttempts();
        await resolver.resolve(dir);
        expect(read(dir, 'docs/a.json'), doc('A2', t11));
      });
    });

    test('due chiamate insieme: la seconda esce subito', () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('vecchia', t10));
        put(dir, copyA, doc('copia', t11));
        final resolver = makeResolver();
        final results = await Future.wait([
          resolver.resolve(dir),
          resolver.resolve(dir),
        ]);
        expect(results[0].results, hasLength(1));
        expect(results[1].results, isEmpty);
        expect(parkedFiles(dir), hasLength(1));
      });
    });

    test('il contatore dei sistemati sale e si azzera quando l\'utente guarda',
        () async {
      await withTempDir((dir) async {
        final resolver = makeResolver();
        put(dir, 'docs/a.json', doc('A', t10));
        put(dir, copyA, doc('A2', t11));
        await resolver.resolve(dir);
        expect(resolver.resolvedSinceSeen, 1);
        put(dir, 'docs/b.json', doc('B', t10, id: 'b'));
        put(dir, 'docs/b.sync-conflict-20261210-120000-ABCDEFG.json',
            doc('B2', t11, id: 'b'));
        await resolver.resolve(dir);
        expect(resolver.resolvedSinceSeen, 2);
        resolver.markSeen();
        expect(resolver.resolvedSinceSeen, 0);
        await resolver.resolve(dir); // niente di nuovo
        expect(resolver.resolvedSinceSeen, 0);
      });
    });

    test(
        'una copia identica si elimina: sistemata, ma niente da rivedere e '
        'niente contato come "da rivedere"', () async {
      await withTempDir((dir) async {
        final resolver = makeResolver();
        put(dir, 'docs/a.json', doc('A', t10));
        put(dir, copyA, doc('A', t10));

        final report = await resolver.resolve(dir);

        expect(report.changed, isTrue); // il file c'era e non c'è più
        expect(report.resolved, 1);
        expect(report.toReview, 0);
        expect(report.removedIdentical, 1);
        expect(resolver.resolvedSinceSeen, 0);
        expect(resolver.identicalRemoved, 1);
        expect(parkedFiles(dir), isEmpty);
        expect(File('${dir.path}/$copyA').existsSync(), isFalse);
        expect(read(dir, 'docs/a.json'), doc('A', t10));
      });
    });

    test('la copia che vince non conta fra quelle identiche eliminate',
        () async {
      await withTempDir((dir) async {
        final resolver = makeResolver();
        put(dir, 'docs/a.json', doc('A', t10));
        put(dir, copyA, doc('A2', t11));

        final report = await resolver.resolve(dir);

        expect(report.toReview, 1);
        expect(report.removedIdentical, 0);
        expect(resolver.resolvedSinceSeen, 1);
        expect(resolver.identicalRemoved, 0);
      });
    });

    test(
        'le copie identiche eliminate non si azzerano con markSeen, '
        'e non si sommano a quelle da rivedere', () async {
      await withTempDir((dir) async {
        final resolver = makeResolver();
        put(dir, 'docs/a.json', doc('A', t10));
        put(dir, copyA, doc('A', t10));
        put(dir, 'docs/b.json', doc('B', t10, id: 'b'));
        put(dir, 'docs/b.sync-conflict-20261210-120000-ABCDEFG.json',
            doc('B2', t11, id: 'b'));

        final report = await resolver.resolve(dir);

        expect(report.resolved, 2);
        expect(report.toReview, 1);
        expect(report.removedIdentical, 1);
        expect(resolver.resolvedSinceSeen, 1);
        expect(resolver.identicalRemoved, 1);
        resolver.markSeen();
        expect(resolver.resolvedSinceSeen, 0);
        expect(resolver.identicalRemoved, 1);
        await resolver.resolve(dir); // niente di nuovo: non si ricontano
        expect(resolver.identicalRemoved, 1);
      });
    });
  });

  group('resolve: unione (merge)', () {
    test(
        'il testo unito sostituisce il normale; le versioni diverse si '
        'conservano tutte', () async {
      await withTempDir((dir) async {
        String settings(String modificato, Map<String, Object?> alias) =>
            JsonConflictCodec.canonicalText({
              'schema': 1,
              'id': 'settings',
              'modificato': modificato,
              'alias': alias,
            });
        put(dir, 'settings.json', settings(t10, {'a': 1}));
        put(
          dir,
          'settings.sync-conflict-20261210-120000-ABCDEFG.json',
          settings(t11, {'b': 2}),
        );

        await makeResolver(AliasMergeCodec()).resolve(dir);

        expect(read(dir, 'settings.json'), settings(t11, {'a': 1, 'b': 2}));
        final texts = {for (final p in parkedFiles(dir)) read(dir, p)};
        expect(texts, {
          settings(t10, {'a': 1}),
          settings(t11, {'b': 2})
        });
      });
    });

    test(
        'un testo unito che non si legge si ignora: vale la versione '
        'più recente', () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('vecchia', t10));
        put(dir, copyA, doc('copia', t11));
        final codec = AliasMergeCodec()..returnGarbage = true;

        await makeResolver(codec).resolve(dir);

        expect(read(dir, 'docs/a.json'), doc('copia', t11));
      });
    });
  });

  group('versioni messe da parte', () {
    Future<void> scenario(Directory dir) async {
      put(dir, 'docs/a.json', doc('vecchia', t10));
      put(dir, copyA, doc('copia', t11));
      await makeResolver().resolve(dir);
    }

    test('si elencano con descrizione, documento e contenuto', () async {
      await withTempDir((dir) async {
        await scenario(dir);
        put(dir, 'docs/x.sync-conflict-20261210-120000-ABCDEFG.json.risolto',
            '{ rotto');
        // non fanno parte del layout o non sono versioni messe da parte
        put(dir, 'altro/y.sync-conflict-20261210-120000-ABCDEFG.json.risolto',
            'x');
        put(dir, 'docs/z.json.risolto', 'x');
        put(dir, copyA, doc('ancora aperta', t12));

        final list = await makeResolver().parked(dir);

        expect(
          list.map((v) => v.originalPath).toList(),
          ['docs/a.json', 'docs/x.json'],
        );
        final a = list.first;
        expect(a.description, 'Documento "vecchia"');
        expect(a.canonical, doc('vecchia', t10));
        expect(a.modified, DateTime.utc(2026, 12, 10, 10));
        final broken = list.last;
        expect(broken.doc, isNull);
        expect(broken.description, startsWith('x.sync-conflict-'));
        expect(broken.canonical, '{ rotto');
      });
    });

    test(
        'ripristinare scambia: la versione scartata diventa la più recente e '
        'quella in vigore si conserva (si può annullare)', () async {
      await withTempDir((dir) async {
        await scenario(dir);
        final resolver = makeResolver();
        final old = (await resolver.parked(dir)).single;

        await resolver.restore(dir, old, now: DateTime.utc(2026, 12, 11, 8));

        expect(
          read(dir, 'docs/a.json'),
          doc('vecchia', '2026-12-11T08:00:00.000Z'),
        );
        final now = await resolver.parked(dir);
        expect(now, hasLength(1));
        expect(now.single.canonical, doc('copia', t11));

        // e di nuovo: si torna indietro, senza perdere niente
        await resolver.restore(dir, now.single,
            now: DateTime.utc(2026, 12, 11, 9));
        expect(
          read(dir, 'docs/a.json'),
          doc('copia', '2026-12-11T09:00:00.000Z'),
        );
        expect(await resolver.parked(dir), hasLength(1));
      });
    });

    test(
        'ripristinare dopo una data nel futuro (orologio sbagliato) vince '
        'comunque', () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('attuale', '2030-01-01T00:00:00.000Z'));
        put(dir, copyA, doc('scartata', t10));
        final resolver = makeResolver();
        await resolver.resolve(dir); // vince il normale, la copia si conserva
        final v = (await resolver.parked(dir)).single;

        await resolver.restore(dir, v, now: DateTime.utc(2026, 12, 11));

        expect(
          read(dir, 'docs/a.json'),
          doc('scartata', '2030-01-01T00:00:00.001Z'),
        );
      });
    });

    test(
        'ripristinare una versione con lo stesso contenuto di quella in '
        'vigore non crea doppioni', () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('uguale', t10));
        put(dir, '$copyA.risolto', doc('uguale', t10));
        final resolver = makeResolver();
        final v = (await resolver.parked(dir)).single;

        await resolver.restore(dir, v, now: DateTime.utc(2026, 12, 11));

        expect(parkedFiles(dir), isEmpty);
        expect(read(dir, 'docs/a.json'),
            doc('uguale', '2026-12-11T00:00:00.000Z'));
      });
    });

    test('una versione non valida si può eliminare ma non ripristinare',
        () async {
      await withTempDir((dir) async {
        put(dir, 'docs/a.json', doc('attuale', t10));
        put(dir, '$copyA.risolto', '{ rotto');
        final resolver = makeResolver();
        final v = (await resolver.parked(dir)).single;

        await expectLater(
          resolver.restore(dir, v),
          throwsA(isA<FormatException>()),
        );
        expect(read(dir, 'docs/a.json'), doc('attuale', t10));
        expect(File('${dir.path}/$copyA.risolto').existsSync(), isTrue);

        await resolver.discard(v);
        expect(parkedFiles(dir), isEmpty);
        await resolver.discard(v); // già sparita: nessun errore
      });
    });

    test('eliminare toglie solo quella versione', () async {
      await withTempDir((dir) async {
        await scenario(dir);
        put(dir, '$copyA.risolto', doc('altra', t9));
        final resolver = makeResolver();
        final list = await resolver.parked(dir);
        expect(list, hasLength(2));

        await resolver.discard(list.first);

        expect(await resolver.parked(dir), hasLength(1));
        expect(read(dir, 'docs/a.json'), doc('copia', t11));
      });
    });

    test('la versione in vigore si legge in forma canonica per il confronto',
        () async {
      await withTempDir((dir) async {
        await scenario(dir);
        final resolver = makeResolver();
        final v = (await resolver.parked(dir)).single;
        expect(await resolver.currentCanonical(dir, v), doc('copia', t11));
        final current = await resolver.currentDocument(dir, v);
        expect(current!.canonical, doc('copia', t11));
        expect(current.modified, DateTime.utc(2026, 12, 10, 11));
        File('${dir.path}/docs/a.json').deleteSync();
        expect(await resolver.currentCanonical(dir, v), isNull);
        expect(await resolver.currentDocument(dir, v), isNull);
      });
    });
  });

  group('JsonConflictCodec', () {
    final codec = JsonConflictCodec(modifiedField: 'modificato');

    test(
        'forma canonica: chiavi in ordine, rientro di due spazi, a capo finale',
        () {
      expect(
        JsonConflictCodec.canonicalText({
          'z': 1,
          'a': {'y': 2, 'b': 3},
          'l': [
            {'q': 1, 'c': 2},
          ],
        }),
        '{\n  "a": {\n    "b": 3,\n    "y": 2\n  },\n  "l": [\n    {\n'
        '      "c": 2,\n      "q": 1\n    }\n  ],\n  "z": 1\n}\n',
      );
    });

    test('parse: forma canonica e data; non valido se non è un oggetto', () {
      final d =
          codec.parse('docs/a.json', '{"modificato":"$t10","b":1,"a":2}')!;
      expect(
          d.canonical, '{\n  "a": 2,\n  "b": 1,\n  "modificato": "$t10"\n}\n');
      expect(d.modified, DateTime.utc(2026, 12, 10, 10));
      expect(codec.parse('x', '[1,2]'), isNull);
      expect(codec.parse('x', 'non json'), isNull);
      expect(codec.parse('x', '{"a":1}')!.modified, isNull);
      expect(codec.parse('x', '{"modificato":5}')!.modified, isNull);
      expect(codec.parse('x', '{"modificato":"ieri"}')!.modified, isNull);
    });

    test('restamp cambia solo la data, e solo se il documento ce l\'ha', () {
      expect(
        codec.restamp('x', doc('N', t10), DateTime.utc(2026, 12, 11)),
        doc('N', '2026-12-11T00:00:00.000Z'),
      );
      expect(
        codec.restamp('x', '{"a":1}', DateTime.utc(2026, 12, 11)),
        JsonConflictCodec.canonicalText({'a': 1}),
      );
      expect(() => codec.restamp('x', '[1]', DateTime.utc(2026)),
          throwsFormatException);
    });

    test('describe e isImmutable: di base il nome del file, mai immutabile',
        () {
      final plain = JsonConflictCodec();
      expect(plain.describe('docs/a.json', '{}'), 'a.json');
      expect(plain.describe('docs/a.json', 'rotto'), 'a.json');
      expect(plain.isImmutable('log/x.json'), isFalse);
      expect(
          makeCodec().describe('docs/a.json', doc('N', t10)), 'Documento "N"');
      expect(makeCodec().isImmutable('log/x.json'), isTrue);
      expect(makeCodec().isImmutable('docs/x.json'), isFalse);
    });
  });
}

/// Un codec che lancia un'eccezione quando [shouldThrow] risponde `true`.
class _ThrowingCodec extends JsonConflictCodec {
  _ThrowingCodec(this.shouldThrow) : super(modifiedField: 'modificato');

  final bool Function(String relPath) shouldThrow;

  @override
  ConflictDocument? parse(String relPath, String text) {
    if (shouldThrow(relPath)) throw StateError('guasto simulato');
    return super.parse(relPath, text);
  }
}
