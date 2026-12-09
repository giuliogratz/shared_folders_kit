import 'dart:convert';
import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test(
    'writeString crea e poi sostituisce, senza lasciare temporanei',
    () async {
      await withTempDir((dir) async {
        final f = File('${dir.path}/nota.md');
        await AtomicFile.writeString(f, 'uno');
        expect(f.readAsStringSync(), 'uno');
        await AtomicFile.writeString(f, 'due àè');
        expect(f.readAsStringSync(), 'due àè');
        expect(filesUnder(dir), ['nota.md']);
      });
    },
  );

  test('writeBytes: contenuto binario e data di modifica voluta', () async {
    await withTempDir((dir) async {
      final f = File('${dir.path}/dati.bin');
      final when = DateTime.utc(2026, 11, 10, 8, 30, 10);
      await AtomicFile.writeBytes(f, [0, 1, 2, 255, 254], modified: when);
      expect(f.readAsBytesSync(), [0, 1, 2, 255, 254]);
      expect(f.lastModifiedSync().toUtc(), when);
      expect(filesUnder(dir), ['dati.bin']);
    });
  });

  test('se la rinomina fallisce, il temporaneo viene tolto', () async {
    await withTempDir((dir) async {
      // il bersaglio è una cartella: la rinomina di un file sopra di essa fallisce
      Directory('${dir.path}/x').createSync();
      var failed = false;
      try {
        await AtomicFile.writeString(File('${dir.path}/x'), 'ciao');
      } on FileSystemException {
        failed = true;
      }
      expect(failed, isTrue);
      expect(
        dir
            .listSync()
            .map((e) => e.uri.pathSegments.where((s) => s.isNotEmpty).last)
            .toList(),
        ['x'],
      );
    });
  });

  group('rinomina ritentata (file bloccato, tipico di Windows)', () {
    /// Una rinomina che fallisce le prime [failures] volte (poi funziona) e
    /// conta le chiamate.
    ({AtomicRename rename, int Function() calls}) flaky(int failures) {
      var calls = 0;
      return (
        rename: (File from, String to) async {
          calls++;
          if (calls <= failures) {
            throw FileSystemException('accesso negato (prova $calls)', to);
          }
          await from.rename(to);
        },
        calls: () => calls,
      );
    }

    test('riesce al terzo tentativo: il file c\'è, niente temporanei',
        () async {
      await withTempDir((dir) async {
        final f = File('${dir.path}/nota.md');
        f.writeAsStringSync('vecchio');
        final r = flaky(2);
        await AtomicFile.writeString(
          f,
          'nuovo',
          wait: const Duration(milliseconds: 5),
          renameFile: r.rename,
        );
        expect(r.calls(), 3);
        expect(f.readAsStringSync(), 'nuovo');
        expect(filesUnder(dir), ['nota.md']);
      });
    });

    test('lo stesso per writeBytes, con la data di modifica', () async {
      await withTempDir((dir) async {
        final f = File('${dir.path}/d.bin');
        final when = DateTime.utc(2026, 3, 4, 5, 6, 7);
        final r = flaky(4); // l'ultimo tentativo utile (5 in tutto)
        await AtomicFile.writeBytes(
          f,
          [9, 8, 7],
          modified: when,
          wait: Duration.zero,
          renameFile: r.rename,
        );
        expect(r.calls(), 5);
        expect(f.readAsBytesSync(), [9, 8, 7]);
        expect(f.lastModifiedSync().toUtc(), when);
        expect(filesUnder(dir), ['d.bin']);
      });
    });

    test('se fallisce sempre: 5 tentativi, errore originale, niente temporanei',
        () async {
      await withTempDir((dir) async {
        final f = File('${dir.path}/nota.md');
        f.writeAsStringSync('vecchio');
        final original = FileSystemException('bloccato', f.path);
        var calls = 0;
        Object? caught;
        try {
          await AtomicFile.writeString(
            f,
            'nuovo',
            wait: Duration.zero,
            renameFile: (from, to) async {
              calls++;
              throw original;
            },
          );
        } on Object catch (e) {
          caught = e;
        }
        expect(calls, 5);
        expect(identical(caught, original), isTrue);
        // il file vecchio è intatto e il temporaneo è stato tolto
        expect(f.readAsStringSync(), 'vecchio');
        expect(filesUnder(dir), ['nota.md']);
      });
    });

    test('le attese crescono: 40 ms × n (qui 10 ms × n)', () async {
      await withTempDir((dir) async {
        final f = File('${dir.path}/nota.md');
        final times = <int>[];
        final sw = Stopwatch()..start();
        try {
          await AtomicFile.writeString(
            f,
            'x',
            wait: const Duration(milliseconds: 10),
            renameFile: (from, to) async {
              times.add(sw.elapsedMilliseconds);
              throw FileSystemException('bloccato', to);
            },
          );
        } on FileSystemException {
          // atteso
        }
        expect(times.length, 5);
        // i timer non scattano mai in anticipo (tolleranza di 2 ms per la
        // granularità dell'orologio)
        for (var i = 1; i < times.length; i++) {
          expect(times[i] - times[i - 1] >= 10 * i - 2, isTrue,
              reason: 'attesa $i: ${times[i] - times[i - 1]} ms');
        }
      });
    });

    test('una cancellazione che fallisce non nasconde l\'errore vero',
        () async {
      await withTempDir((dir) async {
        final f = File('${dir.path}/nota.md');
        final original = FileSystemException('bloccato', f.path);
        Object? caught;
        var deleteCalls = 0;
        try {
          await AtomicFile.writeString(
            f,
            'nuovo',
            wait: Duration.zero,
            renameFile: (from, to) async => throw original,
            deleteFile: (file) async {
              deleteCalls++;
              throw const FileSystemException('anche questo è bloccato');
            },
          );
        } on Object catch (e) {
          caught = e;
        }
        expect(deleteCalls, 1);
        expect(identical(caught, original), isTrue);
      });
    });

    test('anche un errore nello scrivere il temporaneo resta l\'originale',
        () async {
      await withTempDir((dir) async {
        // la cartella di destinazione non esiste: la scrittura del
        // temporaneo fallisce, e la pulizia (nessun file) non deve lanciare
        final f = File('${dir.path}/non-c-e/nota.md');
        var failed = false;
        try {
          await AtomicFile.writeString(f, 'x', wait: Duration.zero);
        } on FileSystemException {
          failed = true;
        }
        expect(failed, isTrue);
        expect(filesUnder(dir), <String>[]);
      });
    });

    test('un errore che non è del file system non si ritenta', () async {
      await withTempDir((dir) async {
        var calls = 0;
        Object? caught;
        try {
          await AtomicFile.writeString(
            File('${dir.path}/a.md'),
            'x',
            wait: Duration.zero,
            renameFile: (from, to) async {
              calls++;
              throw StateError('altro');
            },
          );
        } on Object catch (e) {
          caught = e;
        }
        expect(calls, 1);
        expect(caught is StateError, isTrue);
        expect(filesUnder(dir), <String>[]);
      });
    });

    test('attempts per chiamata e valori predefiniti modificabili', () async {
      await withTempDir((dir) async {
        Future<int> run({int? attempts}) async {
          var calls = 0;
          try {
            await AtomicFile.writeString(
              File('${dir.path}/a.md'),
              'x',
              attempts: attempts,
              wait: Duration.zero,
              renameFile: (from, to) async {
                calls++;
                throw FileSystemException('bloccato', to);
              },
            );
          } on FileSystemException {
            // atteso
          }
          return calls;
        }

        expect(await run(attempts: 1), 1);
        expect(await run(attempts: 0), 1); // meno di uno vale uno
        expect(await run(attempts: 3), 3);
        final saved = AtomicFile.renameAttempts;
        try {
          AtomicFile.renameAttempts = 2;
          expect(await run(), 2);
        } finally {
          AtomicFile.renameAttempts = saved;
        }
        expect(await run(), 5);
        expect(AtomicFile.renameWait, const Duration(milliseconds: 40));
      });
    });
  });

  test('il nome temporaneo è nascosto e cambia a ogni scrittura', () {
    final a = AtomicFile.tempNameFor('nota.md');
    final b = AtomicFile.tempNameFor('nota.md');
    expect(a.startsWith('.nota.md.tmp-'), isTrue);
    expect(SyncNames.isIgnorable(a), isTrue);
    expect(a == b, isFalse);
  });

  test(
    'un lettore concorrente vede sempre un file intero, mai a metà',
    () async {
      // su Windows rinominare sopra un file aperto da un altro lettore può
      // fallire (vedi docs/PLAYBOOK.md): non è questo ciò che si verifica qui
      if (Platform.isWindows) return;
      await withTempDir((dir) async {
        final f = File('${dir.path}/grande.txt');
        String body(String ch) => ch * 40000;
        await AtomicFile.writeString(f, body('a'));
        var writing = true;
        var torn = 0;
        var reads = 0;
        final reader = () async {
          while (writing) {
            final s = utf8.decode(await f.readAsBytes());
            reads++;
            if (s.length != 40000 || s.codeUnits.toSet().length != 1) torn++;
          }
        }();
        for (var i = 0; i < 60; i++) {
          await AtomicFile.writeString(f, body(i.isEven ? 'b' : 'c'));
        }
        writing = false;
        await reader;
        expect(reads > 0, isTrue);
        expect(torn, 0);
      });
    },
  );
}
