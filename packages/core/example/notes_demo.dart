// Esempio completo, eseguibile:  dart run example/notes_demo.dart
//
// Una "app" minuscola di note: i dati sono file `notes/<id>.md` in una
// cartella che Syncthing sincronizzerebbe. Mostra, nell'ordine in cui servono
// in una vera app:
//   1. dire al kit com'è fatta la cartella (DataLayout);
//   2. controllare la cartella prima di aprirla (FolderProbe);
//   3. scrivere in modo atomico (AtomicFile);
//   4. accorgersi dei cambiamenti (FolderSignature, FolderWatcher);
//   5. fare un backup, perdere i dati, ripristinare (BackupService).
//
// In un'app Flutter, i passi 2, 4 e 5 vivono in un controller (come
// `AppController` di Stuff) che decide *quando* farli; il kit fa il *come*.
// ignore_for_file: avoid_print
import 'dart:async';
import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';

/// 1. Com'è fatta la cartella: `config.json` nella radice e documenti `.md`
/// in `notes/`.
final DataLayout layout = DataLayout(
  directories: ['', 'notes'],
  accepts: (relPath) {
    final name = SyncNames.baseName(relPath);
    return DataLayout.directoryOf(relPath) == ''
        ? name == 'config.json'
        : name.endsWith('.md');
  },
);

Future<void> main() async {
  final work = await Directory.systemTemp.createTemp('notes_demo_');
  final dataDir = Directory('${work.path}/dati'); // sincronizzata
  final backupsDir = Directory('${work.path}/backup'); // NON sincronizzata
  try {
    // 2. Prima di leggere: la cartella c'è ed è quella giusta? "Mai usata"
    // (seen: false) può essere vuota; una già usata che ora è vuota no.
    final probe = await FolderProbe.check(
      dataDir.path,
      markers: ['config.json', 'notes'],
      explicit: true, // l'utente l'ha appena scelta
    );
    print('1. controllo cartella nuova: ${probe.status.name}');
    await Directory('${dataDir.path}/notes').create(recursive: true);

    // 4a. Osservatore + impronta: l'osservatore dice *cosa* è cambiato, ma può
    // perdere eventi; l'impronta, confrontata ogni tanto, dice *se* è cambiato.
    final watcher = FolderWatcher(dataDir, layout)..start();
    final changed = <String>{};
    final sub = watcher.changes.listen(changed.addAll);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final before = await FolderSignature.of(dataDir, layout);

    // 3. Scrittura atomica: chi legge vede il file vecchio o quello nuovo.
    await AtomicFile.writeString(File('${dataDir.path}/config.json'), '{}');
    for (var i = 1; i <= 3; i++) {
      await AtomicFile.writeString(
        File('${dataDir.path}/notes/n$i.md'),
        '# Nota $i\n\nTesto della nota $i.\n',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 900));
    final after = await FolderSignature.of(dataDir, layout);
    print('2. impronta cambiata: ${before != after}');
    print('3. file segnalati dall\'osservatore: ${(changed.toList()..sort())}');
    await sub.cancel();
    await watcher.stop();

    // 5. Backup (fuori dalla cartella dati), poi "guaio di sincronizzazione".
    final backups = BackupService(layout: layout, prefix: 'notes-backup-');
    final zip = await backups.create(dataDir: dataDir, backupsDir: backupsDir);
    print('4. backup: ${zip.uri.pathSegments.last}');

    await dataDir.delete(recursive: true);
    await dataDir.create();
    final lost = await FolderProbe.check(
      dataDir.path,
      markers: ['config.json', 'notes'],
      seen: true, // l'app l'aveva già usata
    );
    print('5. dopo la perdita dei dati: ${lost.status.name}');

    // Una cartella vuota non si salva: i backup buoni restano.
    try {
      await backups.create(dataDir: dataDir, backupsDir: backupsDir);
    } on NothingToBackupException {
      print('6. backup rifiutato: la cartella è vuota');
    }

    // Ripristino (nel posto di prima, o in una cartella nuova).
    final result = await backups.restore(zip, dataDir);
    print('7. ripristinati ${result.restored.length} file, '
        'saltati ${result.skipped.length}');
  } finally {
    await work.delete(recursive: true);
  }
}
