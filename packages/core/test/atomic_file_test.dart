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
