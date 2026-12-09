import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('StIgnore.ensure', () {
    test('crea il file con lo schema dei temporanei e le righe dell\'app',
        () async {
      await withTempDir((dir) async {
        final created = await StIgnore.ensure(
          dir,
          header: 'Creato da Prova',
          extraLines: ['*.bak', '(?d)Thumbs.db'],
        );
        expect(created, isTrue);
        expect(
          File('${dir.path}/.stignore').readAsStringSync(),
          '// Creato da Prova\n.*.tmp-*\n*.bak\n(?d)Thumbs.db\n',
        );
      });
    });

    test('senza intestazione né righe: solo lo schema dei temporanei',
        () async {
      await withTempDir((dir) async {
        expect(await StIgnore.ensure(dir), isTrue);
        expect(File('${dir.path}/.stignore').readAsStringSync(), '.*.tmp-*\n');
      });
    });

    test('non sovrascrive mai un file che c\'è già', () async {
      await withTempDir((dir) async {
        put(dir, '.stignore', '// scritto a mano\n*.mia\n');
        final created = await StIgnore.ensure(dir, extraLines: ['*.bak']);
        expect(created, isFalse);
        expect(
          File('${dir.path}/.stignore').readAsStringSync(),
          '// scritto a mano\n*.mia\n',
        );
        // nemmeno se è vuoto
        put(dir, '.stignore', '');
        expect(await StIgnore.ensure(dir), isFalse);
        expect(File('${dir.path}/.stignore').readAsStringSync(), '');
      });
    });

    test('una seconda chiamata non cambia niente', () async {
      await withTempDir((dir) async {
        expect(await StIgnore.ensure(dir, extraLines: ['a']), isTrue);
        final first = File('${dir.path}/.stignore').readAsStringSync();
        expect(await StIgnore.ensure(dir, extraLines: ['b']), isFalse);
        expect(File('${dir.path}/.stignore').readAsStringSync(), first);
      });
    });

    test('non lancia se la cartella non esiste', () async {
      await withTempDir((dir) async {
        final missing = Directory('${dir.path}/non-c-e');
        expect(await StIgnore.ensure(missing), isFalse);
        expect(missing.existsSync(), isFalse, reason: 'e non la crea');
      });
    });

    test('non lancia se al posto della cartella c\'è un file', () async {
      await withTempDir((dir) async {
        final file = put(dir, 'sono-un-file', 'x');
        expect(await StIgnore.ensure(Directory(file.path)), isFalse);
      });
    });

    test('non lancia se .stignore è una cartella', () async {
      await withTempDir((dir) async {
        Directory('${dir.path}/.stignore').createSync();
        expect(await StIgnore.ensure(dir), isFalse);
        expect(
          FileSystemEntity.isDirectorySync('${dir.path}/.stignore'),
          isTrue,
        );
      });
    });

    test('non lancia se la cartella è di sola lettura', () async {
      if (Platform.isWindows) return; // i permessi si gestiscono altrimenti
      await withTempDir((dir) async {
        final ro = Directory('${dir.path}/ro')..createSync();
        await Process.run('chmod', ['555', ro.path]);
        try {
          // chi ha tutti i permessi (root) la scrive lo stesso: non c'è
          // niente da provare
          try {
            File('${ro.path}/prova').writeAsStringSync('x');
            File('${ro.path}/prova').deleteSync();
            return;
          } on FileSystemException {
            // è davvero in sola lettura
          }
          expect(await StIgnore.ensure(ro), isFalse);
          expect(File('${ro.path}/.stignore').existsSync(), isFalse);
        } finally {
          await Process.run('chmod', ['755', ro.path]);
        }
      });
    });
  });

  group('contentFor', () {
    test('righe vuote e doppioni dello schema si scartano', () {
      expect(
        StIgnore.contentFor(
          header: 'riga 1\n\n  riga 2  ',
          extraLines: ['', '  ', '.*.tmp-*', 'x\r\ny'],
        ),
        '// riga 1\n// riga 2\n.*.tmp-*\nx\ny\n',
      );
    });
  });

  group('lo schema corrisponde ai temporanei veri', () {
    test('ogni nome di AtomicFile.tempNameFor è nascosto e finisce per .tmp-…',
        () {
      // la regola di Syncthing `.*.tmp-*` equivale a: inizia per ".", contiene
      // ".tmp-" (non all'inizio) e non ha barre
      final re = RegExp(r'^\..*\.tmp-.*$');
      for (var i = 0; i < 200; i++) {
        final name = AtomicFile.tempNameFor('nota ${i}x.md');
        expect(re.hasMatch(name), isTrue, reason: name);
        expect(name.contains('/'), isFalse);
      }
    });
  });

  group('.stignore non è un dato dell\'app', () {
    test('FolderProbe: non è un segnaposto (una cartella persa resta persa)',
        () async {
      await withTempDir((dir) async {
        await StIgnore.ensure(dir);
        final r = await FolderProbe.check(
          dir.path,
          markers: ['.prova', 'notes'],
          seen: true,
        );
        expect(r.status, FolderStatus.lostData);
      });
    });

    test('FolderSignature e backup lo ignorano', () async {
      await withTempDir((dir) async {
        seed(dir);
        final before = await FolderSignature.of(dir, sampleLayout);
        await StIgnore.ensure(dir);
        expect(await FolderSignature.of(dir, sampleLayout), before);

        final backups = Directory('${dir.path}-backup')..createSync();
        try {
          final zip = await BackupService(layout: sampleLayout)
              .create(dataDir: dir, backupsDir: backups);
          final target = Directory('${dir.path}-ripristino')..createSync();
          try {
            final r =
                await BackupService(layout: sampleLayout).restore(zip, target);
            expect(r.restored.contains('.stignore'), isFalse);
            expect(File('${target.path}/.stignore').existsSync(), isFalse);
          } finally {
            await target.delete(recursive: true);
          }
        } finally {
          await backups.delete(recursive: true);
        }
      });
    });

    test('FolderWatcher: crearlo non emette niente', () async {
      final dir = await Directory.systemTemp.createTemp('sfk_ign_');
      final w = FolderWatcher(
        dir,
        sampleLayout,
        debounce: const Duration(milliseconds: 50),
      );
      final seen = <Set<String>>[];
      final sub = w.changes.listen(seen.add);
      try {
        w.start();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        await StIgnore.ensure(dir);
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(seen, <Set<String>>[]);
      } finally {
        await sub.cancel();
        await w.stop();
        await dir.delete(recursive: true);
      }
    });
  });
}
