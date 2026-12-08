import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

const markers = ['.miaapp', 'notes', 'config.json'];

Future<FolderStatus> status(
  String path, {
  bool seen = false,
  bool explicit = false,
}) async =>
    (await FolderProbe.check(
      path,
      markers: markers,
      seen: seen,
      explicit: explicit,
    ))
        .status;

void main() {
  test(
    'cartella inesistente: mancante, salvo scelta esplicita di una nuova',
    () async {
      await withTempDir((dir) async {
        final p = '${dir.path}/nuova';
        // avvio / controllo periodico: il percorso era già stato scelto
        expect(await status(p), FolderStatus.missing);
        expect(await status(p, seen: true), FolderStatus.missing);
        // l'utente l'ha appena scelta: è da creare
        expect(await status(p, explicit: true), FolderStatus.ok);
        // ...ma se era già stata usata, no: probabilmente un disco non montato
        expect(
          await status(p, explicit: true, seen: true),
          FolderStatus.missing,
        );
      });
    },
  );

  test('cartella vuota: valida se nuova, dati persi se già usata', () async {
    await withTempDir((dir) async {
      expect(await status(dir.path), FolderStatus.ok);
      expect(await status(dir.path, explicit: true), FolderStatus.ok);
      expect(await status(dir.path, seen: true), FolderStatus.lostData);
      expect(
        await status(dir.path, seen: true, explicit: true),
        FolderStatus.lostData,
      );
    });
  });

  test('un solo segnaposto basta: file o cartella', () async {
    for (final make in <void Function(Directory)>[
      (d) => put(d, '.miaapp', 'x'),
      (d) => Directory('${d.path}/notes').createSync(),
      (d) => put(d, 'config.json', '{}'),
    ]) {
      await withTempDir((dir) async {
        make(dir);
        expect(await status(dir.path, seen: true), FolderStatus.ok);
        expect(await status(dir.path), FolderStatus.ok);
      });
    }
  });

  test('segnaposto non in elenco: non conta', () async {
    await withTempDir((dir) async {
      put(dir, 'altro.txt', 'x');
      expect(await status(dir.path, seen: true), FolderStatus.lostData);
    });
  });

  test('isOk e detail', () async {
    await withTempDir((dir) async {
      final ok = await FolderProbe.check(dir.path, markers: markers);
      expect(ok.isOk, isTrue);
      expect(ok.detail, isNull);
      final miss = await FolderProbe.check('${dir.path}/no', markers: markers);
      expect(miss.isOk, isFalse);
    });
  });

  test('cartella illeggibile: unreadable con il motivo', () async {
    if (Platform.isWindows) return; // i permessi funzionano diversamente
    final uid = await Process.run('id', ['-u']);
    if ((uid.stdout as String).trim() == '0') return; // root legge tutto
    await withTempDir((dir) async {
      final locked = Directory('${dir.path}/chiusa')..createSync();
      await Process.run('chmod', ['000', locked.path]);
      try {
        final r = await FolderProbe.check(locked.path, markers: markers);
        expect(r.status, FolderStatus.unreadable);
        expect(r.detail, isNotNull);
      } finally {
        await Process.run('chmod', ['755', locked.path]);
      }
    });
  });
}
