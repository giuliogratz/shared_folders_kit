import 'dart:async';
import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Un'"app" di prova: legge i file dati e ne tiene il numero.
class Fixture {
  Fixture._(this.root);

  final Directory root;
  late final FolderPrefs prefs;
  late final FolderSession session;

  /// Quante volte si è letto, e cosa risulta nell'"app".
  int reads = 0;
  int count = 0;
  int cleared = 0;
  int changes = 0;
  Duration clockOffset = Duration.zero;

  /// Se non `null`, ritarda la lettura n-esima (a partire da 1).
  Map<int, Duration> delays = {};
  Map<int, String> labels = {};
  String shown = '';

  Directory get data => Directory('${root.path}/dati');
  File get prefsFile => File('${root.path}/config/prefs.json');

  static Future<Fixture> create({
    bool chosen = false,
    bool seen = false,
    int keep = 30,
  }) async {
    final root = await Directory.systemTemp.createTemp('sfk_session_');
    final f = Fixture._(root);
    f.prefs = FolderPrefs(f.prefsFile);
    if (chosen) f.prefs.dataDir = f.data.path;
    if (seen) f.prefs.dataDirsSeen.add(f.data.path);
    f.session = FolderSession(
      prefs: f.prefs,
      layout: sampleLayout,
      backups:
          BackupService(layout: sampleLayout, prefix: 'prova-', keep: keep),
      dirs: DeviceDirs(
        appName: 'Prova',
        os: DeviceOs.linux,
        environment: {'HOME': root.path, 'XDG_DATA_HOME': '${root.path}/share'},
      ),
      markerFile: '.prova',
      markers: ['notes', 'config.json'],
      messages: const FolderMessages(appName: 'Prova'),
      pollInterval: const Duration(milliseconds: 80),
      clock: () => DateTime.now().add(f.clockOffset),
      hasData: () => f.count > 0,
      onCleared: () {
        f.cleared++;
        f.count = 0;
      },
      onChanged: () => f.changes++,
      read: (dir) async {
        final n = ++f.reads;
        final files = await sampleLayout.list(dir);
        final delay = f.delays[n];
        if (delay != null) await Future<void>.delayed(delay);
        return () {
          f.count = files.length;
          f.shown = f.labels[n] ?? '';
        };
      },
    );
    return f;
  }

  Future<void> close() async {
    await session.dispose();
    await root.delete(recursive: true);
  }

  Future<void> waitFor(bool Function() done, {int ms = 4000}) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }
}

Future<void> withFixture(
  Future<void> Function(Fixture f) body, {
  bool chosen = false,
  bool seen = false,
  int keep = 30,
}) async {
  final f = await Fixture.create(chosen: chosen, seen: seen, keep: keep);
  try {
    await body(f);
  } finally {
    await f.close();
  }
}

void main() {
  group('avvio e scelta della cartella', () {
    test('senza cartella scelta: niente da aprire, non sta caricando',
        () async {
      await withFixture((f) async {
        await f.session.start();
        expect(f.session.hasDataDir, isFalse);
        expect(f.session.loading, isFalse);
        expect(f.session.unreachable, isFalse);
        expect(f.reads, 0);
      });
    });

    test('chooseDataDir su una cartella nuova: crea struttura e segnaposto',
        () async {
      await withFixture((f) async {
        await f.session.start();
        final ok = await f.session.chooseDataDir(f.data.path);
        expect(ok, isTrue);
        expect(f.session.loading, isFalse);
        expect(f.session.unreachable, isFalse);
        expect(f.session.error, isNull);
        expect(f.session.dataDir, f.data.path);
        expect(File('${f.data.path}/.prova').readAsStringSync(),
            'Cartella dei dati di Prova.\n');
        expect(Directory('${f.data.path}/notes').existsSync(), isTrue);
        expect(Directory('${f.data.path}/tags').existsSync(), isTrue);
        expect(f.reads, 1);
        // la scelta e la cartella "vista" sono salvate
        final saved = await FolderPrefs.load(f.prefsFile);
        expect(saved.dataDir, f.data.path);
        expect(saved.dataDirsSeen, {f.data.path});
      });
    });

    test('all\'avvio apre e legge la cartella già scelta', () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        expect(f.session.loading, isFalse);
        expect(f.count, 4);
        expect(f.session.hasDataDir, isTrue);
      }, chosen: true, seen: true);
    });

    test('una cartella già usata e ora vuota non è una cartella nuova',
        () async {
      await withFixture((f) async {
        f.data.createSync(recursive: true); // esiste ma è vuota
        await f.session.start();
        expect(f.session.unreachable, isTrue);
        expect(
          f.session.unreachableReason,
          'La cartella esiste ma non contiene più i dati di Prova: è vuota.',
        );
        expect(f.reads, 0, reason: 'non si legge una cartella da non fidarsi');
        expect(Directory('${f.data.path}/notes').existsSync(), isFalse,
            reason: 'e non si scrive niente');
        expect(File('${f.data.path}/.prova').existsSync(), isFalse);
      }, chosen: true, seen: true);
    });

    test(
        'scegliere una cartella già usata e svuotata: rifiutato, resta la precedente',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        expect(f.count, 4);
        final lost = Directory('${f.root.path}/persa')..createSync();
        f.prefs.dataDirsSeen.add(lost.path);

        final ok = await f.session.chooseDataDir(lost.path);
        expect(ok, isFalse);
        expect(f.session.error, startsWith('Cartella non raggiungibile: '));
        expect(f.session.dataDir, f.data.path);
        expect(f.session.unreachable, isFalse);
        expect(lost.listSync(), isEmpty,
            reason: 'non si scrive in una cartella persa');
      }, chosen: true, seen: true);
    });

    test('scegliere una cartella nuova che non esiste: la crea', () async {
      await withFixture((f) async {
        await f.session.start();
        final path = '${f.root.path}/a/b/nuova';
        expect(await f.session.chooseDataDir(path), isTrue);
        expect(Directory(path).existsSync(), isTrue);
        expect(f.session.dataDir, path);
      });
    });

    test('~ e percorsi relativi vengono espansi', () async {
      await withFixture((f) async {
        await f.session.start();
        expect(
            await f.session.chooseDataDir('  ${f.root.path}/x/../y  '), isTrue);
        expect(Directory(f.session.dataDir!).isAbsolute, isTrue);
      });
    });
  });

  group('cartella che sparisce e ritorna', () {
    test(
        'sparita: non raggiungibile, dati svuotati, niente ricreato; ritorna da sola',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        expect(f.count, 4);
        final before = f.reads;

        // il disco "si smonta"
        final saved = Directory('${f.root.path}/salvata');
        f.data.renameSync(saved.path);
        await f.waitFor(() => f.session.unreachable);
        expect(f.session.unreachable, isTrue);
        expect(f.session.unreachableReason, 'La cartella non esiste.');
        expect(f.cleared, 1);
        expect(f.count, 0, reason: 'l\'app ha ricevuto l\'ordine di svuotare');
        // nessuno ha ricreato la cartella nel punto di mount
        await Future<void>.delayed(const Duration(milliseconds: 400));
        expect(f.data.existsSync(), isFalse);
        expect(f.reads, before);

        // il disco "si rimonta": si riparte da soli
        saved.renameSync(f.data.path);
        await f.waitFor(() => !f.session.unreachable && f.count == 4);
        expect(f.session.unreachable, isFalse);
        expect(f.count, 4);
      }, chosen: true, seen: true);
    });

    test('svuotata (Syncthing): non raggiungibile con il motivo "vuota"',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        for (final e in f.data.listSync()) {
          e.deleteSync(recursive: true);
        }
        await f.waitFor(() => f.session.unreachable);
        expect(f.session.unreachableReason, contains('è vuota'));
      }, chosen: true, seen: true);
    });

    test('retryOpen: falso finché manca, vero quando torna', () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        final saved = Directory('${f.root.path}/salvata');
        f.data.renameSync(saved.path);
        await f.waitFor(() => f.session.unreachable);
        expect(await f.session.retryOpen(), isFalse);
        saved.renameSync(f.data.path);
        expect(await f.session.retryOpen(), isTrue);
        expect(f.count, 4);
      }, chosen: true, seen: true);
    });

    test('useAsNewFolder: dopo "svuotata", riparte da una cartella nuova',
        () async {
      await withFixture((f) async {
        f.data.createSync(recursive: true);
        await f.session.start();
        expect(f.session.unreachable, isTrue);
        await f.session.useAsNewFolder();
        expect(f.session.unreachable, isFalse);
        expect(f.session.loading, isFalse);
        expect(File('${f.data.path}/.prova').existsSync(), isTrue);
        expect(Directory('${f.data.path}/notes').existsSync(), isTrue);
        expect(
            f.count, 0); // l'app non ha dati: parte la sua procedura iniziale
      }, chosen: true, seen: true);
    });
  });

  group('cambiamenti da fuori', () {
    test('un file nuovo viene letto (osservatore o controllo periodico)',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        expect(f.count, 4);
        put(f.data, 'notes/nuova.md', 'arrivata da Syncthing');
        await f.waitFor(() => f.count == 5);
        expect(f.count, 5);
        File('${f.data.path}/notes/nuova.md').deleteSync();
        await f.waitFor(() => f.count == 4);
        expect(f.count, 4);
      }, chosen: true, seen: true);
    });

    test('il controllo periodico basta anche senza osservatore', () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        final reads = f.reads;
        // modifica che non cambia i nomi: solo data e dimensione
        File('${f.data.path}/notes/b.md')
            .writeAsStringSync('molto più lungo di prima');
        await f.waitFor(() => f.reads > reads);
        expect(f.reads > reads, isTrue);
      }, chosen: true, seen: true);
    });

    test('nessun cambiamento: nessuna rilettura', () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        final reads = f.reads;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(f.reads, reads);
      }, chosen: true, seen: true);
    });

    test('letture sovrapposte: vale la più recente, la vecchia non si applica',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start(); // lettura 1
        f.delays = {2: const Duration(milliseconds: 400)};
        f.labels = {2: 'vecchia', 3: 'recente'};
        final slow = f.session.reloadNow(); // lettura 2 (lenta)
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await f.session.reloadNow(); // lettura 3 (veloce): finisce prima
        expect(f.shown, 'recente');
        await slow;
        expect(f.shown, 'recente', reason: 'la lettura lenta non deve vincere');
      }, chosen: true, seen: true);
    });

    test('un errore di lettura si riporta in error e poi passa', () async {
      final root = await Directory.systemTemp.createTemp('sfk_session_err_');
      final data = Directory('${root.path}/dati');
      seed(data);
      var fail = true;
      final s = FolderSession(
        prefs: FolderPrefs(File('${root.path}/p.json'))
          ..dataDir = data.path
          ..dataDirsSeen.add(data.path),
        layout: sampleLayout,
        backups: BackupService(layout: sampleLayout),
        dirs: DeviceDirs(
          appName: 'P',
          os: DeviceOs.linux,
          environment: {'HOME': root.path},
        ),
        markerFile: '.p',
        markers: ['notes'],
        hasData: () => true,
        read: (dir) async {
          if (fail) throw const FormatException('file illeggibile');
          return () {};
        },
      );
      try {
        await s.start();
        expect(s.unreachable, isFalse);
        expect(s.error, contains('Errore nel leggere i dati'));
        expect(s.error, contains('file illeggibile'));
        fail = false;
        await s.reloadNow();
        expect(s.error, isNull);
      } finally {
        await s.dispose();
        await root.delete(recursive: true);
      }
    });
  });

  group('backup', () {
    test(
        'backupNow: rifiutato senza dati, con cartella non raggiungibile; poi riesce',
        () async {
      await withFixture((f) async {
        // cartella nuova e vuota
        await f.session.start();
        await f.session.chooseDataDir(f.data.path);
        Object? thrown;
        try {
          await f.session.backupNow();
        } on Object catch (e) {
          thrown = e;
        }
        expect(thrown, isA<NothingToBackupException>());

        // con dati
        seed(f.data);
        await f.session.reloadNow();
        final file = await f.session.backupNow();
        expect(file.existsSync(), isTrue);
        expect(
            file.path, startsWith('${f.root.path}/share/prova/backup/prova-'));

        // non raggiungibile
        final saved = Directory('${f.root.path}/salvata');
        f.data.renameSync(saved.path);
        await f.waitFor(() => f.session.unreachable);
        thrown = null;
        try {
          await f.session.backupNow();
        } on Object catch (e) {
          thrown = e;
        }
        expect(thrown, isA<FolderUnavailableException>());
      });
    });

    test('restoreBackup: prima un backup di sicurezza, poi ripristina',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        final first = await f.session.backupNow();
        put(f.data, 'notes/b.md', 'modificata dopo il backup');
        put(f.data, 'notes/nuova.md', 'creata dopo il backup');
        await f.session.reloadNow();
        expect(f.count, 5);

        // il backup di sicurezza ha un nome diverso (istante diverso)
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        final info = (await f.session.listBackups()).single;
        expect(info.file.path, first.path);
        final r = await f.session.restoreBackup(info);
        expect(r.skipped, isEmpty);
        expect(await f.session.listBackups(), hasLength(2),
            reason: 'backup di sicurezza dello stato prima del ripristino');
        expect(File('${f.data.path}/notes/b.md').readAsStringSync(),
            '# B\n\nSeconda nota\n');
        expect(File('${f.data.path}/notes/nuova.md').existsSync(), isTrue,
            reason: 'il ripristino non cancella');
      }, chosen: true, seen: true);
    });

    test('restoreIntoNewFolder: da cartella sparita, ricrea e riapre',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        final zip = await f.session.backupNow();
        final info = (await f.session.listBackups()).single;
        expect(info.file.path, zip.path);

        // i dati spariscono del tutto (anche la cartella)
        f.data.deleteSync(recursive: true);
        await f.waitFor(() => f.session.unreachable);
        expect(f.session.unreachable, isTrue);

        final r = await f.session.restoreIntoNewFolder(info);
        expect(r.restored, hasLength(4));
        expect(f.session.unreachable, isFalse);
        expect(f.session.loading, isFalse);
        expect(f.count, 4);
      }, chosen: true, seen: true);
    });

    test(
        'autoBackupIfDue: crea se il più recente ha più di 20 ore e i dati sono cambiati',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        // l'avvio ha già fatto il primo backup automatico (nessuno esisteva)
        await f.waitFor(
            () => File('${f.root.path}/share/prova/backup').existsSync());
        await Future<void>.delayed(const Duration(milliseconds: 200));
        var list = await f.session.listBackups();
        expect(list, hasLength(1));

        // un'ora dopo il controllo non si ripete; 21 ore dopo il backup è
        // recente? No: è vecchio, ma i dati sono uguali -> niente
        f.clockOffset = const Duration(hours: 21);
        await f.session.autoBackupIfDue();
        expect(await f.session.listBackups(), hasLength(1),
            reason: 'dati identici: nessun nuovo backup');

        // dati cambiati e backup vecchio -> nuovo backup
        put(f.data, 'notes/c.md', 'una nota in più');
        await f.session.reloadNow();
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        f.clockOffset = const Duration(hours: 43);
        await f.session.autoBackupIfDue();
        list = await f.session.listBackups();
        expect(list, hasLength(2));
      }, chosen: true, seen: true);
    });

    test(
        'autoBackupIfDue: non fa nulla se disattivato, senza dati o non raggiungibile',
        () async {
      await withFixture((f) async {
        await f.session.start();
        await f.session.chooseDataDir(f.data.path); // senza dati
        f.clockOffset = const Duration(hours: 48);
        await f.session.autoBackupIfDue();
        expect(await f.session.listBackups(), isEmpty);

        seed(f.data);
        await f.session.reloadNow();
        await f.session.setAutoBackup(false);
        f.clockOffset = const Duration(hours: 72);
        await f.session.autoBackupIfDue();
        expect(await f.session.listBackups(), isEmpty);
        expect((await FolderPrefs.load(f.prefsFile)).autoBackup, isFalse);
      });
    });

    test('autoBackupIfDue: un backup recente (meno di 20 ore) basta', () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        await f.session.backupNow();
        put(f.data, 'notes/c.md', 'cambiata');
        await f.session.reloadNow();
        f.clockOffset = const Duration(hours: 5);
        await f.session.autoBackupIfDue();
        expect(await f.session.listBackups(), hasLength(1));
      }, chosen: true, seen: true);
    });

    test(
        'setBackupDir: rifiuta dentro (e sopra) i dati, crea, salva; vuoto = predefinita',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        expect(f.session.backupDirIsDefault, isTrue);

        expect(await f.session.setBackupDir('${f.data.path}/backup'),
            startsWith('La cartella dei backup deve stare fuori'));
        expect(await f.session.setBackupDir(f.data.path), isNotNull);
        expect(await f.session.setBackupDir(f.root.path), isNotNull,
            reason: 'una cartella che contiene i dati');
        expect(f.session.backupDirIsDefault, isTrue);

        final mine = '${f.root.path}/miei-backup';
        expect(await f.session.setBackupDir(mine), isNull);
        expect(Directory(mine).existsSync(), isTrue);
        expect(await f.session.backupDir(), mine);
        expect(f.session.backupDirIsDefault, isFalse);
        expect((await FolderPrefs.load(f.prefsFile)).backupDir, mine);

        expect(await f.session.setBackupDir('  '), isNull);
        expect(f.session.backupDirIsDefault, isTrue);
        expect(
            await f.session.backupDir(), '${f.root.path}/share/prova/backup');
      }, chosen: true, seen: true);
    });
  });

  test('onChanged viene chiamato; dopo dispose non più', () async {
    final f = await Fixture.create(chosen: true, seen: true);
    try {
      seed(f.data);
      await f.session.start();
      expect(f.changes > 0, isTrue);
      await f.session.dispose();
      final n = f.changes;
      put(f.data, 'notes/z.md', 'x');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(f.changes, n);
    } finally {
      await f.root.delete(recursive: true);
    }
  });
}
