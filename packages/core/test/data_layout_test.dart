import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('isData', () {
    test('documenti validi per cartella ed estensione', () {
      for (final p in [
        'config.json',
        'notes/a.md',
        'tags/x.json',
        'notes/a.sync-conflict-20261116-101010-ABCDEFG.md',
      ]) {
        expect(sampleLayout.isData(p), isTrue, reason: p);
      }
    });

    test('esclusi: nascosti, temporanei, altre estensioni, altre cartelle', () {
      for (final p in [
        'notes/.a.md.tmp-1a2b',
        'notes/.nascosto.md',
        'notes/a.md~',
        'notes/a.txt',
        'tags/x.md',
        'altro.json',
        'config.yaml',
        'cartella/x.md',
        'notes/sotto/a.md', // le sottocartelle non fanno parte del layout
      ]) {
        expect(sampleLayout.isData(p), isFalse, reason: p);
      }
    });
  });

  test('directories: normalizzate, la radice è la stringa vuota', () {
    final l = DataLayout(
      directories: ['', '/notes/', r'tags\', 'a/b'],
      accepts: (_) => true,
    );
    expect(l.directories, ['', 'notes', 'tags', 'a/b']);
    expect(l.inLayout('a/b/x.md'), isTrue);
    expect(l.inLayout('a/x.md'), isFalse);
    expect(DataLayout.directoryOf('notes/x.md'), 'notes');
    expect(DataLayout.directoryOf('x.md'), '');
    expect(DataLayout.directoryOf('a/b/x.md'), 'a/b');
  });

  test('list: solo i file dati, ordinati, con dimensione e data', () async {
    await withTempDir((dir) async {
      seed(dir);
      put(dir, 'notes/.nascosto.md', 'x');
      put(dir, 'notes/.b.md.tmp-ab12', 'x');
      put(dir, 'notes/appunti.txt', 'x');
      put(dir, 'index.db', 'x');
      put(dir, 'altro/x.md', 'x');
      put(dir, 'notes/sotto/c.md', 'x');
      put(dir, 'notes/b.sync-conflict-20261116-101010-ABCDEFG.md', 'conflitto');
      Directory('${dir.path}/notes/cartella.md').createSync();

      final files = await sampleLayout.list(dir);
      expect(files.map((f) => f.relPath).toList(), [
        'config.json',
        'notes/a.md',
        'notes/b.md',
        'notes/b.sync-conflict-20261116-101010-ABCDEFG.md',
        'tags/x.json',
      ]);
      final b = files.firstWhere((f) => f.relPath == 'notes/b.md');
      expect(b.size, File('${dir.path}/notes/b.md').lengthSync());
      expect(b.mtimeUs, b.modified.toUtc().microsecondsSinceEpoch);
    });
  });

  test(
    'list: cartelle mancanti o cartella radice vuota → elenco vuoto',
    () async {
      await withTempDir((dir) async {
        expect(await sampleLayout.list(dir), isEmpty);
        put(dir, 'notes/a.md', 'x');
        expect((await sampleLayout.list(dir)).single.relPath, 'notes/a.md');
      });
      expect(
        await sampleLayout.list(Directory('/non/esiste/proprio')),
        isEmpty,
      );
    },
  );

  test('list: i collegamenti simbolici non si seguono', () async {
    if (Platform.isWindows) return;
    await withTempDir((dir) async {
      put(dir, 'notes/vero.md', 'x');
      final outside = put(dir, 'fuori.md', 'x');
      Link('${dir.path}/notes/link.md').createSync(outside.path);
      final files = await sampleLayout.list(dir);
      expect(files.map((f) => f.relPath).toList(), ['notes/vero.md']);
    });
  });
}
