import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  Future<String> sig(Directory d) => FolderSignature.of(d, sampleLayout);

  test('stessa cartella, stessa impronta', () async {
    await withTempDir((dir) async {
      seed(dir);
      expect(await sig(dir), await sig(dir));
      expect((await sig(dir)).isNotEmpty, isTrue);
    });
  });

  test('cambia se si aggiunge, modifica o toglie un file dati', () async {
    await withTempDir((dir) async {
      seed(dir);
      final s0 = await sig(dir);

      put(dir, 'notes/c.md', 'nuova');
      final s1 = await sig(dir);
      expect(s1 == s0, isFalse);

      // stessa dimensione, data diversa
      final b = File('${dir.path}/notes/b.md');
      b.setLastModifiedSync(DateTime.utc(2020, 1, 1));
      final s2 = await sig(dir);
      expect(s2 == s1, isFalse);

      // data uguale, dimensione diversa
      final t = b.lastModifiedSync();
      b.writeAsStringSync('molto più lungo di prima');
      b.setLastModifiedSync(t);
      final s3 = await sig(dir);
      expect(s3 == s2, isFalse);

      File('${dir.path}/notes/c.md').deleteSync();
      expect(await sig(dir) == s3, isFalse);
    });
  });

  test('non cambia per file nascosti, temporanei o estranei', () async {
    await withTempDir((dir) async {
      seed(dir);
      final s0 = await sig(dir);
      put(dir, 'notes/.a.md.tmp-1a2b', 'x');
      put(dir, 'notes/.nascosto.md', 'x');
      put(dir, 'notes/a.md~', 'x');
      put(dir, 'index.db', 'x');
      put(dir, 'altro/x.md', 'x');
      expect(await sig(dir), s0);
    });
  });

  test(
    'un file di conflitto cambia l\'impronta (così l\'app si accorge)',
    () async {
      await withTempDir((dir) async {
        seed(dir);
        final s0 = await sig(dir);
        put(dir, 'notes/a.sync-conflict-20261116-101010-ABCDEFG.md', 'x');
        expect(await sig(dir) == s0, isFalse);
      });
    },
  );

  test('cartella vuota o mancante: impronta vuota', () async {
    await withTempDir((dir) async {
      expect(await sig(dir), '');
    });
    expect(
      await FolderSignature.of(Directory('/non/esiste/x'), sampleLayout),
      '',
    );
  });
}
