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
    bool vanishable = false,
    FolderWatcher Function(Directory root, DataLayout layout)? watcherFactory,
    Future<void> Function(Directory root)? ensureLayout,
    List<String>? stignoreLines,
  }) async {
    watcherFactory ??= vanishable ? vanishableWatcher : null;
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
      watcherFactory: watcherFactory,
      ensureLayout: ensureLayout,
      stignoreLines: stignoreLines,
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
    // un backup automatico avviato da start() può essere ancora in scrittura
    // quando la sessione si chiude: si riprova a cancellare
    for (var attempt = 1;; attempt++) {
      try {
        await root.delete(recursive: true);
        return;
      } on FileSystemException {
        if (attempt >= 10) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  Future<void> waitFor(bool Function() done, {int ms = 4000}) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      if (done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }
}

/// Osservatore per i test che fanno "sparire" la cartella dati (rinominarla o
/// cancellarla mentre la sessione la osserva). Windows tiene aperta la cartella
/// osservata con `Directory.watch` e non permette né di rinominarla né di
/// cancellarla: lì si usa un osservatore finto (la sessione se ne accorge lo
/// stesso con il controllo periodico). L'osservatore vero è provato in
/// `folder_watcher_test.dart`. Con `SFK_FAKE_WATCHER=1` lo si usa anche sugli
/// altri sistemi, per provare da lì questa strada.
FolderWatcher Function(Directory root, DataLayout layout)?
    get vanishableWatcher =>
        Platform.isWindows || Platform.environment['SFK_FAKE_WATCHER'] == '1'
            ? (root, layout) => FakeWatcher(root, layout)
            : null;

/// Un osservatore finto, per simulare i guasti del sistema.
final class FakeWatcher extends FolderWatcher {
  FakeWatcher(super.root, super.layout, {this.startError});

  /// Se non `null`, [start] lancia questo errore.
  final Object? startError;

  final StreamController<Set<String>> _out =
      StreamController<Set<String>>.broadcast();
  bool _running = false;
  bool _broken = false;
  bool stopped = false;

  @override
  Stream<Set<String>> get changes => _out.stream;
  @override
  bool get isRunning => _running;
  @override
  bool get failed => _broken;

  @override
  void start() {
    final e = startError;
    if (e != null) throw e;
    _running = true;
  }

  /// Come se il sistema operativo desse un errore.
  void breakDown(Object error) {
    _broken = true;
    _out.addError(error);
  }

  @override
  Future<void> stop() async {
    stopped = true;
    _running = false;
    await _out.close();
  }
}

/// Esegue [body] e verifica che nessun errore sia sfuggito (eccezioni non
/// gestite in un timer o in un flusso: farebbero cadere l'app).
Future<void> noUncaughtErrors(Future<void> Function() body) async {
  final uncaught = <Object>[];
  await runZonedGuarded(body, (e, st) => uncaught.add(e));
  expect(uncaught, <Object>[], reason: 'eccezioni non gestite');
}

Future<void> withFixture(
  Future<void> Function(Fixture f) body, {
  bool chosen = false,
  bool seen = false,
  int keep = 30,
  bool vanishable = false,
  FolderWatcher Function(Directory root, DataLayout layout)? watcherFactory,
  Future<void> Function(Directory root)? ensureLayout,
  List<String>? stignoreLines,
}) async {
  final f = await Fixture.create(
    chosen: chosen,
    seen: seen,
    keep: keep,
    vanishable: vanishable,
    watcherFactory: watcherFactory,
    ensureLayout: ensureLayout,
    stignoreLines: stignoreLines,
  );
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
      }, chosen: true, seen: true, vanishable: true);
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
      }, chosen: true, seen: true, vanishable: true);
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
      }, vanishable: true);
    });

    test('restoreBackup: prima un backup di sicurezza, poi ripristina',
        () async {
      await withFixture((f) async {
        seed(f.data);
        // il backup automatico di start() gareggerebbe con quelli del test
        f.prefs.autoBackup = false;
        await f.session.start();
        final first = await f.session.backupNow();
        put(f.data, 'notes/b.md', 'modificata dopo il backup');
        put(f.data, 'notes/nuova.md', 'creata dopo il backup');
        await f.session.reloadNow();
        expect(f.count, 5);

        // il backup di sicurezza ha un nome diverso (istante diverso)
        await Future<void>.delayed(const Duration(milliseconds: 1100));
        final info = (await f.session.listBackups()).single;
        expect(info.file.uri, first.uri); // stesso file, anche con \ e /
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
        // il backup automatico di start() gareggerebbe con quelli del test
        f.prefs.autoBackup = false;
        await f.session.start();
        final zip = await f.session.backupNow();
        final info = (await f.session.listBackups()).single;
        expect(info.file.uri, zip.uri); // stesso file, anche con \ e /

        // i dati spariscono del tutto (anche la cartella)
        f.data.deleteSync(recursive: true);
        await f.waitFor(() => f.session.unreachable);
        expect(f.session.unreachable, isTrue);

        final r = await f.session.restoreIntoNewFolder(info);
        expect(r.restored, hasLength(4));
        expect(f.session.unreachable, isFalse);
        expect(f.session.loading, isFalse);
        expect(f.count, 4);
      }, chosen: true, seen: true, vanishable: true);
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

  group('guasti dell\'osservatore di cartelle', () {
    test(
        'cartella cancellata mentre è osservata: non raggiungibile, senza '
        'eccezioni non gestite', () async {
      await noUncaughtErrors(() async {
        await withFixture((f) async {
          seed(f.data);
          await f.session.start();
          expect(f.count, 4);
          expect(f.session.isWatching, isTrue);
          try {
            f.data.deleteSync(recursive: true);
          } on FileSystemException {
            return; // Windows non cancella una cartella osservata
          }
          await f.waitFor(() => f.session.unreachable);
          expect(f.session.unreachable, isTrue);
          expect(f.session.unreachableReason, 'La cartella non esiste.');
          expect(f.cleared, 1);
          expect(f.data.existsSync(), isFalse, reason: 'non viene ricreata');
          expect(f.session.isWatching, isFalse);
        }, chosen: true, seen: true);
      });
    });

    test(
        'l\'osservatore non parte (limiti del sistema): si va avanti con il '
        'controllo periodico', () async {
      var made = 0;
      await noUncaughtErrors(() async {
        await withFixture(
            (f) async {
              seed(f.data);
              await f.session.start();
              expect(f.session.unreachable, isFalse);
              expect(f.session.loading, isFalse);
              expect(f.session.isWatching, isFalse);
              expect(f.count, 4);
              // una modifica da fuori si vede lo stesso, grazie all'impronta
              put(f.data, 'notes/c.md', 'nuova');
              await f.waitFor(() => f.count == 5);
              expect(f.count, 5);
              // e a ogni giro si riprova ad avviare l'osservatore
              await f.waitFor(() => made >= 3);
              expect(made >= 3, isTrue);
            },
            chosen: true,
            seen: true,
            watcherFactory: (root, layout) {
              made++;
              return FakeWatcher(
                root,
                layout,
                startError: const FileSystemException('troppe osservazioni'),
              );
            });
      });
    });

    test(
        'l\'osservatore non parte perché la cartella è appena sparita: non '
        'raggiungibile', () async {
      await noUncaughtErrors(() async {
        late Fixture fx;
        final f = await Fixture.create(
          chosen: true,
          seen: true,
          watcherFactory: (root, layout) {
            // la cartella sparisce fra la lettura e l'avvio dell'osservatore
            fx.data.renameSync('${fx.root.path}/salvata');
            return FakeWatcher(
              root,
              layout,
              startError: const FileSystemException('non esiste'),
            );
          },
        );
        fx = f;
        try {
          seed(f.data);
          await f.session.start();
          expect(f.session.unreachable, isTrue);
          expect(f.session.unreachableReason, 'La cartella non esiste.');
          expect(f.session.loading, isFalse);
          expect(f.cleared, 1);
        } finally {
          await f.close();
        }
      });
    });

    test(
        'errore dal sistema durante l\'osservazione: nessuna eccezione, '
        'osservatore sostituito', () async {
      final made = <FakeWatcher>[];
      await noUncaughtErrors(() async {
        await withFixture(
            (f) async {
              seed(f.data);
              await f.session.start();
              expect(made.length, 1);
              expect(f.session.isWatching, isTrue);
              made.first.breakDown(
                const FileSystemException(
                    'Directory watcher closed unexpectedly'),
              );
              // lo butta e ne avvia subito un altro (la cartella c'è)
              await f.waitFor(() => made.length >= 2);
              expect(made.length >= 2, isTrue);
              expect(made.first.stopped, isTrue);
              await f.waitFor(() => f.session.isWatching);
              expect(f.session.isWatching, isTrue);
              expect(f.session.unreachable, isFalse);
              expect(f.session.error, isNull);
              // e le modifiche arrivano ancora
              put(f.data, 'notes/c.md', 'nuova');
              await f.waitFor(() => f.count == 5);
              expect(f.count, 5);
            },
            chosen: true,
            seen: true,
            watcherFactory: (root, layout) {
              final w = FakeWatcher(root, layout);
              made.add(w);
              return w;
            });
      });
    });

    test(
        'errore dal sistema e cartella sparita nel frattempo: non '
        'raggiungibile', () async {
      final made = <FakeWatcher>[];
      await noUncaughtErrors(() async {
        await withFixture(
            (f) async {
              seed(f.data);
              await f.session.start();
              f.data.renameSync('${f.root.path}/salvata');
              made.first.breakDown(const FileSystemException('sparita'));
              await f.waitFor(() => f.session.unreachable);
              expect(f.session.unreachable, isTrue);
              expect(f.session.unreachableReason, 'La cartella non esiste.');
              expect(made.length, 1,
                  reason: 'non si riavvia su una cartella che non c\'è');
            },
            chosen: true,
            seen: true,
            watcherFactory: (root, layout) {
              final w = FakeWatcher(root, layout);
              made.add(w);
              return w;
            });
      });
    });

    test('un errore di un osservatore già sostituito si ignora', () async {
      final made = <FakeWatcher>[];
      await noUncaughtErrors(() async {
        await withFixture(
            (f) async {
              seed(f.data);
              await f.session.start();
              final old = made.first;
              old.breakDown(const FileSystemException('uno'));
              await f.waitFor(() => made.length >= 2 && f.session.isWatching);
              final n = made.length;
              // il vecchio è stato chiuso: anche volendo non può più dire nulla
              await Future<void>.delayed(const Duration(milliseconds: 250));
              expect(made.length, n, reason: 'nessun riavvio a vuoto');
              expect(f.session.isWatching, isTrue);
            },
            chosen: true,
            seen: true,
            watcherFactory: (root, layout) {
              final w = FakeWatcher(root, layout);
              made.add(w);
              return w;
            });
      });
    });

    test('riapertura che fallisce a ogni giro: non riaccende l\'interfaccia',
        () async {
      var broken = false;
      await withFixture(
          (f) async {
            seed(f.data);
            await f.session.start();
            final saved = Directory('${f.root.path}/salvata');
            f.data.renameSync(saved.path);
            await f.waitFor(() => f.session.unreachable);
            // la cartella torna, ma non si riesce a rimettere a posto la struttura
            broken = true;
            saved.renameSync(f.data.path);
            await f.waitFor(
              () =>
                  f.session.unreachableReason
                      ?.startsWith('Impossibile usare') ??
                  false,
            );
            expect(f.session.unreachable, isTrue);
            expect(f.session.unreachableReason, contains('permessi negati'));
            final n = f.changes;
            await Future<void>.delayed(const Duration(milliseconds: 600));
            expect(f.changes - n <= 1, isTrue,
                reason:
                    '${f.changes - n} notifiche in 600 ms (sei-sette giri)');
            // quando il guasto passa, si riparte da soli
            broken = false;
            await f.waitFor(() => !f.session.unreachable && f.count == 4);
            expect(f.session.unreachable, isFalse);
            expect(f.count, 4);
          },
          chosen: true,
          seen: true,
          vanishable: true,
          ensureLayout: (root) async {
            if (broken) throw const FileSystemException('permessi negati');
            for (final d in sampleLayout.directories) {
              if (d.isNotEmpty)
                await Directory('${root.path}/$d').create(recursive: true);
            }
          });
    });
  });

  group('nomi di cartella non validi', () {
    test('chooseDataDir rifiuta un nome nuovo non valido, senza creare niente',
        () async {
      await withFixture((f) async {
        await f.session.start();
        final before = f.session.dataDir;
        for (final bad in ['Dati: nuovi', 'CON', 'Prova.', 'a?b']) {
          final path = '${f.root.path}/$bad';
          expect(await f.session.chooseDataDir(path), isFalse, reason: bad);
          expect(f.session.error, contains('"$bad"'));
          expect(f.session.error, contains('non è valido'));
          expect(
              FileSystemEntity.typeSync(path), FileSystemEntityType.notFound);
          expect(f.session.dataDir, before);
          expect(f.session.loading, isFalse);
        }
        // un nome valido passa
        expect(
            await f.session.chooseDataDir('${f.root.path}/Dati nuovi'), isTrue);
        expect(f.session.error, isNull);
      });
    });

    test('un nome già esistente non si giudica', () async {
      await withFixture((f) async {
        await f.session.start();
        final odd = Directory('${f.root.path}/gia: qui');
        try {
          odd.createSync();
        } on FileSystemException {
          return; // Windows non la permette
        }
        expect(await f.session.chooseDataDir(odd.path), isTrue);
      });
    });

    test('setBackupDir rifiuta un nome nuovo non valido', () async {
      await withFixture((f) async {
        await f.session.start();
        final err = await f.session.setBackupDir('${f.root.path}/bk/NUL');
        expect(err, contains('"NUL"'));
        expect(f.prefs.backupDir, isNull);
        expect(Directory('${f.root.path}/bk').existsSync(), isFalse);
        expect(await f.session.setBackupDir('${f.root.path}/bk/ok'), isNull);
        // vuoto = predefinita: non si valida
        expect(await f.session.setBackupDir(''), isNull);
      });
    });
  });

  group('.stignore', () {
    test('senza stignoreLines la sessione non tocca .stignore', () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        expect(File('${f.data.path}/.stignore').existsSync(), isFalse);
      }, chosen: true, seen: true);
    });

    test('con stignoreLines lo crea all\'apertura, con le righe dell\'app',
        () async {
      await withFixture((f) async {
        seed(f.data);
        await f.session.start();
        expect(
          File('${f.data.path}/.stignore').readAsStringSync(),
          '// Creato da Prova: i file temporanei delle scritture atomiche '
          'non vanno sincronizzati.\n.*.tmp-*\n*.bak\n',
        );
        expect(f.count, 4, reason: 'e non è un dato');
      }, chosen: true, seen: true, stignoreLines: ['*.bak']);
    });

    test('anche scegliendo una cartella nuova, e senza righe dell\'app',
        () async {
      await withFixture((f) async {
        await f.session.start();
        expect(await f.session.chooseDataDir(f.data.path), isTrue);
        expect(
          File('${f.data.path}/.stignore').readAsStringSync(),
          endsWith('.*.tmp-*\n'),
        );
      }, stignoreLines: const []);
    });

    test('un .stignore che c\'è già non si tocca, a ogni apertura', () async {
      await withFixture((f) async {
        seed(f.data);
        put(f.data, '.stignore', '// mio\n*.x\n');
        await f.session.start();
        expect(await f.session.retryOpen(), isTrue);
        expect(
          File('${f.data.path}/.stignore').readAsStringSync(),
          '// mio\n*.x\n',
        );
      }, chosen: true, seen: true, stignoreLines: ['*.bak']);
    });

    test(
        'se non si riesce a crearlo (è una cartella) la cartella si apre '
        'lo stesso', () async {
      await withFixture((f) async {
        seed(f.data);
        Directory('${f.data.path}/.stignore').createSync();
        await f.session.start();
        expect(f.session.unreachable, isFalse);
        expect(f.session.error, isNull);
        expect(f.count, 4);
      }, chosen: true, seen: true, stignoreLines: const []);
    });

    test('una cartella persa non riceve un .stignore', () async {
      await withFixture((f) async {
        f.data.createSync(recursive: true);
        await f.session.start();
        expect(f.session.unreachable, isTrue);
        expect(File('${f.data.path}/.stignore').existsSync(), isFalse);
      }, chosen: true, seen: true, stignoreLines: const []);
    });
  });

  group('ripristino da un file qualunque', () {
    /// Uno zip con i dati di prova, fuori dalla cartella dei backup.
    Future<File> outsideZip(Fixture f, {String name = 'miei-dati.zip'}) async {
      final src = Directory('${f.root.path}/sorgente')..createSync();
      seed(src);
      put(src, 'notes/solo-nel-file.md', 'dal file');
      final zip = await BackupService(layout: sampleLayout).create(
        dataDir: src,
        backupsDir: Directory('${f.root.path}/altrove'),
        at: DateTime.utc(2026, 1, 2, 3, 4, 5),
      );
      final out = File('${f.root.path}/$name');
      zip.copySync(out.path);
      return out;
    }

    test(
        'restoreBackup con BackupInfo.ofFile: backup di sicurezza, poi '
        'ripristina', () async {
      await withFixture((f) async {
        seed(f.data);
        f.prefs.autoBackup = false;
        await f.session.start();
        put(f.data, 'notes/b.md', 'modificata');
        await f.session.reloadNow();
        final file = await outsideZip(f);
        final r = await f.session.restoreBackup(await BackupInfo.ofFile(file));
        expect(r.restored, hasLength(5));
        expect(r.skipped, isEmpty);
        expect(File('${f.data.path}/notes/b.md').readAsStringSync(),
            '# B\n\nSeconda nota\n');
        expect(File('${f.data.path}/notes/solo-nel-file.md').readAsStringSync(),
            'dal file');
        // il backup di sicurezza dello stato di prima, e lo zip scelto resta
        // dov'è: non è entrato nella cartella dei backup
        final saved = await f.session.listBackups();
        expect(saved, hasLength(1));
        expect(saved.single.file.path == file.path, isFalse);
        expect(file.existsSync(), isTrue);
        expect(f.count, 5);
      }, chosen: true, seen: true);
    });

    test(
        'un file che non è uno zip: errore, niente backup di sicurezza, '
        'niente cambiato', () async {
      await withFixture((f) async {
        seed(f.data);
        f.prefs.autoBackup = false;
        await f.session.start();
        final bad = put(f.root, 'testo.zip', 'non sono uno zip');
        var failed = false;
        try {
          await f.session.restoreBackup(await BackupInfo.ofFile(bad));
        } on FormatException {
          failed = true;
        }
        expect(failed, isTrue);
        expect(await f.session.listBackups(), isEmpty);
        expect(
          filesUnder(f.data).where((p) => p.endsWith('.md')).toList(),
          ['notes/a.md', 'notes/b.md'],
        );
      }, chosen: true, seen: true);
    });

    test(
        'uno zip senza dati dell\'app: NothingToRestoreException, niente '
        'cambiato', () async {
      await withFixture((f) async {
        seed(f.data);
        f.prefs.autoBackup = false;
        await f.session.start();
        final w = ZipWriter()..add('foto/gatto.jpg', [1, 2, 3]);
        final other = File('${f.root.path}/altro.zip')
          ..writeAsBytesSync(w.finish());
        var failed = false;
        try {
          await f.session.restoreBackup(await BackupInfo.ofFile(other));
        } on NothingToRestoreException {
          failed = true;
        }
        expect(failed, isTrue);
        expect(await f.session.listBackups(), isEmpty);
      }, chosen: true, seen: true);
    });

    test(
        'restoreIntoNewFolder con un file qualunque; un file sbagliato non '
        'crea la cartella', () async {
      await withFixture((f) async {
        seed(f.data);
        f.prefs.autoBackup = false;
        await f.session.start();
        final file = await outsideZip(f);
        final saved = Directory('${f.root.path}/salvata');
        f.data.renameSync(saved.path);
        await f.waitFor(() => f.session.unreachable);
        saved.deleteSync(recursive: true);

        // file sbagliato: la cartella non viene ricreata
        final bad = put(f.root, 'testo.zip', 'no');
        var failed = false;
        try {
          await f.session.restoreIntoNewFolder(await BackupInfo.ofFile(bad));
        } on FormatException {
          failed = true;
        }
        expect(failed, isTrue);
        expect(f.data.existsSync(), isFalse);
        expect(f.session.unreachable, isTrue);

        // file buono: ricrea e riapre
        final r =
            await f.session.restoreIntoNewFolder(await BackupInfo.ofFile(file));
        expect(r.restored, hasLength(5));
        expect(f.session.unreachable, isFalse);
        expect(f.count, 5);
      }, chosen: true, seen: true, vanishable: true);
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
      await f.close();
    }
  });
}
