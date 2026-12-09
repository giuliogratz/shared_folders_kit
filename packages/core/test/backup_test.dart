import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

class Env {
  Env(this.root)
      : data = Directory('${root.path}/dati'),
        backups = Directory('${root.path}/backup');

  final Directory root;
  final Directory data;
  final Directory backups;
}

Future<void> withEnv(Future<void> Function(Env env) body) async {
  await withTempDir((root) async {
    final env = Env(root);
    env.data.createSync();
    await body(env);
  }, prefix: 'sfk_bk_');
}

final BackupService service = BackupService(layout: sampleLayout);

DateTime at(int minute) => DateTime.utc(2026, 11, 20, 10, minute);

List<String> names(File zip) =>
    ZipReader(zip.readAsBytesSync()).entries.map((e) => e.name).toList();

Future<File> make(Env env, int minute, {BackupService? s}) => (s ?? service)
    .create(dataDir: env.data, backupsDir: env.backups, at: at(minute));

Uint8List patch(Uint8List bytes, String from, String to) {
  assert(from.length == to.length);
  final f = utf8.encode(from);
  final t = utf8.encode(to);
  final out = Uint8List.fromList(bytes);
  for (var i = 0; i <= out.length - f.length; i++) {
    var match = true;
    for (var j = 0; j < f.length; j++) {
      if (out[i + j] != f[j]) {
        match = false;
        break;
      }
    }
    if (match) out.setRange(i, i + f.length, t);
  }
  return out;
}

void main() {
  group('nomi', () {
    test('stampOf e parseStamp: UTC, round trip', () {
      final t = DateTime.utc(2026, 1, 2, 3, 4, 5);
      expect(BackupService.stampOf(t), '20260102030405');
      expect(BackupService.parseStamp('20260102030405'), t);
      // un istante locale viene portato in UTC
      expect(
        BackupService.stampOf(DateTime.utc(2026, 12, 31, 23, 59, 59).toLocal()),
        '20261231235959',
      );
    });

    test('parseStamp rifiuta tutto ciò che non è un istante valido', () {
      for (final bad in [
        '',
        'abc',
        '2026010203040', // 13 cifre
        '202601020304050', // 15 cifre
        '20261301030405', // mese 13
        '20260230030405', // 30 febbraio
        '20260102250405', // ore 25
        '20260102036005', // minuti 60
        '2026-01-02 03:04',
      ]) {
        expect(BackupService.parseStamp(bad), isNull, reason: bad);
      }
    });
  });

  group('create', () {
    test('contiene i soli documenti; nome basato sull\'istante UTC', () async {
      await withEnv((env) async {
        seed(env.data);
        // file che NON devono finire nel backup
        put(env.data, 'notes/.nascosto.md', 'x');
        put(env.data, 'notes/.a.md.tmp-abc', 'x');
        put(env.data, 'notes/appunti.txt', 'x');
        put(env.data, 'index.db', 'x');
        put(env.data, 'altro/x.md', 'x');

        final f = await make(env, 5);
        expect(f.uri.pathSegments.last, 'backup-20261120100500.zip');
        expect(names(f), [
          'config.json',
          'notes/a.md',
          'notes/b.md',
          'tags/x.json',
        ]);
      });
    });

    test(
      'i file di conflitto di Syncthing sono inclusi (dati dell\'utente)',
      () async {
        await withEnv((env) async {
          seed(env.data);
          const name = 'notes/a.sync-conflict-20261116-101010-ABCDEFG.md';
          put(env.data, name, 'contenuto in conflitto');
          expect(names(await make(env, 1)), contains(name));
        });
      },
    );

    test(
      'prefisso ed estensione personalizzati; list ignora gli altri',
      () async {
        await withEnv((env) async {
          seed(env.data);
          final granaio = BackupService(
            layout: sampleLayout,
            prefix: 'granaio-',
            suffix: '.backup.zip',
          );
          final f = await make(env, 1, s: granaio);
          expect(f.uri.pathSegments.last, 'granaio-20261120100100.backup.zip');
          await make(env, 2); // backup con il prefisso predefinito
          expect(await granaio.list(env.backups), hasLength(1));
          expect(await service.list(env.backups), hasLength(1));
        });
      },
    );

    test('nessun file temporaneo resta nella cartella dei backup', () async {
      await withEnv((env) async {
        seed(env.data);
        await make(env, 1);
        expect(filesUnder(env.backups), ['backup-20261120100100.zip']);
      });
    });

    test(
      'cartella senza dati: NothingToBackupException, niente file',
      () async {
        await withEnv((env) async {
          var thrown = false;
          try {
            await make(env, 1);
          } on NothingToBackupException {
            thrown = true;
          }
          expect(thrown, isTrue);
          expect(env.backups.existsSync(), isFalse);

          // solo file non pertinenti: è come essere vuota
          put(env.data, 'index.db', 'x');
          put(env.data, 'notes/.a.md.tmp-1', 'x');
          thrown = false;
          try {
            await make(env, 1);
          } on NothingToBackupException {
            thrown = true;
          }
          expect(thrown, isTrue);
        });
      },
    );

    test('cartella dei dati inesistente: come vuota', () async {
      await withEnv((env) async {
        var thrown = false;
        try {
          await service.create(
            dataDir: Directory('${env.root.path}/non-esiste'),
            backupsDir: env.backups,
          );
        } on NothingToBackupException {
          thrown = true;
        }
        expect(thrown, isTrue);
      });
    });

    test('il backup si apre con un programma qualsiasi: stessi file', () async {
      await withEnv((env) async {
        seed(env.data);
        final zip = await make(env, 1);
        final r = ZipReader(zip.readAsBytesSync());
        final b = utf8.decode(r.read(r.find('notes/b.md')!));
        expect(b, File('${env.data.path}/notes/b.md').readAsStringSync());
        expect(b, startsWith('# B'));
      });
    });
  });

  group('createIfChanged', () {
    test(
      'salta se nulla è cambiato, crea se cambia, si aggiunge o si toglie',
      () async {
        await withEnv((env) async {
          seed(env.data);
          Future<File?> run(int m) => service.createIfChanged(
                dataDir: env.data,
                backupsDir: env.backups,
                at: at(m),
              );
          expect(await run(1), isNotNull);
          expect(await run(2), isNull);
          expect(await service.list(env.backups), hasLength(1));

          put(env.data, 'notes/b.md', 'modificata');
          expect(await run(3), isNotNull);

          put(env.data, 'notes/c.md', 'nuova');
          expect(await run(4), isNotNull);

          File('${env.data.path}/notes/c.md').deleteSync();
          expect(await run(5), isNotNull);
          expect(await service.list(env.backups), hasLength(4));
        });
      },
    );

    test('ultimo backup illeggibile: se ne fa uno nuovo', () async {
      await withEnv((env) async {
        seed(env.data);
        final first = await make(env, 1);
        await first.writeAsBytes(utf8.encode('non sono uno zip'));
        final next = await service.createIfChanged(
          dataDir: env.data,
          backupsDir: env.backups,
          at: at(2),
        );
        expect(next, isNotNull);
      });
    });

    test('cartella vuota: non fa nulla e i backup buoni restano', () async {
      await withEnv((env) async {
        seed(env.data);
        final small = BackupService(layout: sampleLayout, keep: 2);
        await make(env, 1, s: small);
        await make(env, 2, s: small);
        // i dati spariscono (guaio di sincronizzazione...)
        env.data.deleteSync(recursive: true);
        env.data.createSync();
        for (var m = 3; m < 8; m++) {
          final r = await small.createIfChanged(
            dataDir: env.data,
            backupsDir: env.backups,
            at: at(m),
          );
          expect(r, isNull);
        }
        expect((await small.list(env.backups)).length, 2);
      });
    });
  });

  group('rotazione', () {
    test('restano i più recenti', () async {
      await withEnv((env) async {
        seed(env.data);
        final s = BackupService(layout: sampleLayout, keep: 3);
        for (var m = 1; m <= 6; m++) {
          await make(env, m, s: s);
        }
        final list = await s.list(env.backups);
        expect(list.map((b) => BackupService.stampOf(b.createdAt)).toList(), [
          '20261120100600',
          '20261120100500',
          '20261120100400',
        ]);
      });
    });

    test('keep: 0 = nessuna rotazione', () async {
      await withEnv((env) async {
        seed(env.data);
        final s = BackupService(layout: sampleLayout, keep: 0);
        for (var m = 1; m <= 5; m++) {
          await make(env, m, s: s);
        }
        expect(await s.list(env.backups), hasLength(5));
      });
    });

    test('la rotazione non tocca i file che non sono backup', () async {
      await withEnv((env) async {
        seed(env.data);
        env.backups.createSync();
        put(env.backups, 'note-mie.txt', 'x');
        put(env.backups, 'altro.zip', 'x');
        final s = BackupService(layout: sampleLayout, keep: 1);
        for (var m = 1; m <= 3; m++) {
          await make(env, m, s: s);
        }
        expect(filesUnder(env.backups), [
          'altro.zip',
          'backup-20261120100300.zip',
          'note-mie.txt',
        ]);
      });
    });
  });

  group('list', () {
    test('dal più recente, ignora i file estranei e inesistenti', () async {
      await withEnv((env) async {
        seed(env.data);
        await make(env, 1);
        await make(env, 2);
        put(env.backups, 'altro.zip', 'x');
        put(env.backups, 'backup-nonunadata.zip', 'x');
        put(env.backups, 'backup-20261120100900.zip.tmp', 'x');
        put(env.backups, 'backup-.zip', 'x');
        final list = await service.list(env.backups);
        expect(list, hasLength(2));
        expect(list.first.createdAt, at(2));
        expect(list.first.createdAt.isUtc, isTrue);
        expect(list.first.size > 0, isTrue);
        expect(
          await service.list(Directory('${env.root.path}/non-esiste')),
          isEmpty,
        );
      });
    });
  });

  group('cartella dei backup', () {
    test('non può stare dentro quella dei dati', () async {
      await withEnv((env) async {
        seed(env.data);
        for (final inside in [
          Directory('${env.data.path}/backup'),
          Directory('${env.data.path}/notes'),
          env.data,
        ]) {
          var rejected = false;
          try {
            await service.create(dataDir: env.data, backupsDir: inside);
          } on ArgumentError {
            rejected = true;
          }
          expect(rejected, isTrue, reason: inside.path);
          rejected = false;
          try {
            await service.createIfChanged(
              dataDir: env.data,
              backupsDir: inside,
            );
          } on ArgumentError {
            rejected = true;
          }
          expect(rejected, isTrue, reason: inside.path);
        }
        // una cartella "sorella" con nome simile è ammessa
        final sibling = Directory('${env.root.path}/dati-backup');
        expect(
          await service.create(
            dataDir: env.data,
            backupsDir: sibling,
            at: at(1),
          ),
          isA<File>(),
        );
      });
    });
  });

  group('restore', () {
    test(
      'in una cartella vuota: dati identici, date di modifica comprese',
      () async {
        await withEnv((env) async {
          seed(env.data);
          final old = DateTime.utc(2026, 10, 3, 8, 30, 10);
          File('${env.data.path}/notes/a.md').setLastModifiedSync(old);
          final zip = await make(env, 1);

          final target = Directory('${env.root.path}/ripristinato');
          final result = await service.restore(zip, target);
          expect(result.skipped, isEmpty);
          expect(result.restored, hasLength(4));
          expect(filesUnder(target), filesUnder(env.data));
          for (final rel in result.restored) {
            expect(
              File('${target.path}/$rel').readAsBytesSync(),
              File('${env.data.path}/$rel').readAsBytesSync(),
              reason: rel,
            );
          }
          // la data si conserva (lo zip ha una risoluzione di 2 secondi)
          final restored = File('${target.path}/notes/a.md').lastModifiedSync();
          expect(restored.difference(old).inSeconds.abs() <= 2, isTrue);
        });
      },
    );

    test('sopra dati esistenti: sovrascrive ma non cancella', () async {
      await withEnv((env) async {
        seed(env.data);
        final zip = await make(env, 1);
        put(env.data, 'notes/b.md', 'Modificato dopo il backup');
        put(env.data, 'notes/nuovo.md', 'Creato dopo il backup');

        await service.restore(zip, env.data);
        expect(
          File('${env.data.path}/notes/b.md').readAsStringSync(),
          '# B\n\nSeconda nota\n',
        );
        expect(File('${env.data.path}/notes/nuovo.md').existsSync(), isTrue);
      });
    });

    test('nessun file temporaneo resta nella cartella ripristinata', () async {
      await withEnv((env) async {
        seed(env.data);
        final zip = await make(env, 1);
        final target = Directory('${env.root.path}/out');
        await service.restore(zip, target);
        expect(filesUnder(target).any((p) => p.contains('.tmp-')), isFalse);
      });
    });

    test('salta percorsi pericolosi e file non pertinenti', () async {
      await withEnv((env) async {
        final w = ZipWriter()
          ..add('notes/ok.md', utf8.encode('valido'))
          ..add('xx/evil.md', utf8.encode('fuori!')) // diventerà ../evil.md
          ..add('x/y.md', utf8.encode('cartella sconosciuta'))
          ..add('readme.txt', utf8.encode('non è un documento'))
          ..add('notes/.nascosto.md', utf8.encode('nascosto'))
          ..add('notes/nota.txt', utf8.encode('estensione sbagliata'))
          ..add('tags/x.md', utf8.encode('estensione sbagliata per tags'));
        final malicious = patch(w.finish(), 'xx/evil.md', '../evil.md');
        final zip = File('${env.root.path}/malevolo.zip')
          ..writeAsBytesSync(malicious);

        final target = Directory('${env.root.path}/ripristinato');
        final result = await service.restore(zip, target);
        expect(result.restored, ['notes/ok.md']);
        expect(result.skipped, hasLength(6));
        expect(result.skipped.any((s) => s.startsWith('../evil.md')), isTrue);
        expect(File('${env.root.path}/evil.md').existsSync(), isFalse);
        expect(filesUnder(target), ['notes/ok.md']);
      });
    });

    test('una voce danneggiata viene saltata, le altre no', () async {
      await withEnv((env) async {
        final w = ZipWriter()
          ..add('notes/uno.md', utf8.encode('contenuto uno, abbastanza'))
          ..add('notes/due.md', utf8.encode('contenuto due'));
        final bytes = Uint8List.fromList(w.finish());
        // danneggia un byte del contenuto di "uno" (subito dopo la sua
        // intestazione locale)
        final bd = ByteData.sublistView(bytes);
        const start = 30 + 12; // intestazione locale + nome "notes/uno.md"
        expect(bd.getUint32(0, Endian.little), 0x04034b50);
        bytes[start + 5] = bytes[start + 5] ^ 0xFF;
        final zip = File('${env.root.path}/rotto.zip')..writeAsBytesSync(bytes);

        final result = await service.restore(
          zip,
          Directory('${env.root.path}/out'),
        );
        expect(result.restored, ['notes/due.md']);
        expect(result.skipped.single, contains('notes/uno.md'));
      });
    });

    test('un file che non è uno zip: FormatException', () async {
      await withEnv((env) async {
        final zip = put(env.root, 'finto.zip', 'non sono uno zip');
        var thrown = false;
        try {
          await service.restore(zip, Directory('${env.root.path}/out'));
        } on FormatException {
          thrown = true;
        }
        expect(thrown, isTrue);
      });
    });

    test(
      'un backup fatto con un\'altra app non si ripristina (layout diverso)',
      () async {
        await withEnv((env) async {
          seed(env.data);
          final zip = await make(env, 1);
          final other = BackupService(
            layout: DataLayout(
              directories: ['ricette'],
              accepts: (p) => p.endsWith('.md'),
            ),
          );
          final result = await other.restore(
            zip,
            Directory('${env.root.path}/out'),
          );
          expect(result.restored, isEmpty);
          expect(result.skipped, hasLength(4));
        });
      },
    );
  });

  group('archivi qualunque (scelti dall\'utente)', () {
    test('BackupInfo.ofFile: dimensione e data di modifica del file', () async {
      await withEnv((env) async {
        final f = put(env.root, 'Documenti/vecchio-backup.zip', 'contenuto');
        final when = DateTime.utc(2026, 5, 6, 7, 8, 9);
        f.setLastModifiedSync(when);
        final info = await BackupInfo.ofFile(f);
        expect(info.file.path, f.path);
        expect(info.size, 'contenuto'.length);
        expect(info.createdAt, when);
        expect(info.createdAt.isUtc, isTrue);
      });
    });

    test('BackupInfo.ofFile: un file che non c\'è, o una cartella, lancia',
        () async {
      await withEnv((env) async {
        var failures = 0;
        for (final bad in [
          File('${env.root.path}/non-c-e.zip'),
          File(env.data.path), // una cartella
        ]) {
          try {
            await BackupInfo.ofFile(bad);
          } on FileSystemException {
            failures++;
          }
        }
        expect(failures, 2);
      });
    });

    test('countRestorable: conta solo i documenti dell\'app', () async {
      await withEnv((env) async {
        seed(env.data);
        final zip = await make(env, 1);
        expect(await service.countRestorable(zip), 4);

        final w = ZipWriter()
          ..add('notes/a.md', utf8.encode('x'))
          ..add('foto/gatto.jpg', [1, 2, 3])
          ..add('xx/evil.md', utf8.encode('x')) // diventerà ../evil.md
          ..add('notes/b.txt', utf8.encode('x'));
        final mixed = File('${env.root.path}/misto.zip')
          ..writeAsBytesSync(patch(w.finish(), 'xx/evil.md', '../evil.md'));
        expect(await service.countRestorable(mixed), 1);
      });
    });

    test('countRestorable: zero se è lo zip di un\'altra cosa', () async {
      await withEnv((env) async {
        final w = ZipWriter()..add('foto/gatto.jpg', [1, 2, 3]);
        final other = File('${env.root.path}/altro.zip')
          ..writeAsBytesSync(w.finish());
        expect(await service.countRestorable(other), 0);
      });
    });

    test('countRestorable: un file che non è uno zip lancia FormatException',
        () async {
      await withEnv((env) async {
        final f = put(env.root, 'testo.zip', 'non sono uno zip');
        var failed = false;
        try {
          await service.countRestorable(f);
        } on FormatException {
          failed = true;
        }
        expect(failed, isTrue);
      });
    });
  });
}
