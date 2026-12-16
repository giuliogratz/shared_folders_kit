import 'package:shared_folders_core/shared_folders_core.dart';

// Questo file non importa Flutter: i testi si provano con `dart test`.

/// Tutti i testi delle schermate, in italiano. Per cambiare una frase si
/// estende la classe e si ridefinisce il metodo; per l'inglese c'è
/// [SharedFoldersStringsEn].
class SharedFoldersStrings {
  const SharedFoldersStrings({this.appName = "l'app"});

  /// I testi nella [language] scelta. Con [appName] `null` vale il nome
  /// generico della lingua ("l'app", "the app").
  factory SharedFoldersStrings.forLanguage(
    KitLanguage language, {
    String? appName,
  }) =>
      switch (language) {
        KitLanguage.italian => appName == null
            ? const SharedFoldersStrings()
            : SharedFoldersStrings(appName: appName),
        KitLanguage.english => appName == null
            ? const SharedFoldersStringsEn()
            : SharedFoldersStringsEn(appName: appName),
      };

  /// Il nome dell'app nelle frasi ("…a Stuff 'Accesso a tutti i file'").
  final String appName;

  // ---- comuni ---------------------------------------------------------------
  String get cancel => 'Annulla';
  String get browse => 'Sfoglia';
  String get folder => 'Cartella';
  String get useThisFolder => 'Usa questa cartella';

  /// "oggi alle 09:12", "ieri alle 18:40", "lun 23 nov alle 08:05".
  String when(DateTime at, DateTime now) => formatWhen(at, now);
  String size(int bytes) => formatBytes(bytes);

  // ---- selettore di cartelle -----------------------------------------------
  String get internalStorage => 'Memoria interna';
  String get newFolder => 'Nuova cartella';
  String get newFolderName => 'Nome';
  String get create => 'Crea';
  String get parentFolder => 'Cartella superiore';
  String get noSubfolders => 'Nessuna sottocartella.';
  String useFolder(String name) => 'Usa "$name"';
  String cannotReadFolder(Object e) =>
      'Non riesco a leggere questa cartella: $e';
  String cannotCreateFolder(Object e) => 'Non sono riuscito a crearla: $e';

  /// Il nome scelto per una cartella nuova (o scritto in un percorso) non va
  /// bene: vedi `PathTools.isValidFolderName`.
  String invalidFolderName(String name) =>
      'Il nome "$name" non è valido: non può contenere \\ / : * ? " < > |, '
      'finire con un punto o uno spazio, né essere un nome riservato di '
      'Windows (CON, NUL, COM1…). Con un nome così Syncthing non potrebbe '
      'sincronizzare la cartella con Windows.';

  // ---- accesso ai file (Android) ---------------------------------------------
  String get storageTitle => "Serve l'accesso ai file";
  String get storageBody =>
      'I tuoi dati sono file normali in una cartella, la stessa che '
      'sincronizzi con Syncthing. Per leggerli e scriverli Android chiede di '
      'concedere a $appName "Accesso a tutti i file". Nella schermata che si '
      "apre attiva l'interruttore e torna qui.";
  String get storageButton => 'Concedi accesso';

  // ---- backup ----------------------------------------------------------------
  String get chooseBackupTitle => 'Ripristina un backup';
  String get restore => 'Ripristina';
  String restoreConfirmTitle(String when) => 'Ripristinare il backup di $when?';
  String get restoreReplacing =>
      'I file del backup sostituiscono quelli attuali, e Syncthing porterà il '
      'cambiamento anche sugli altri dispositivi. Gli elementi creati dopo il '
      'backup restano.\n\n'
      'Prima del ripristino faccio un backup dello stato attuale, così puoi '
      'tornare indietro.';
  String restoreIntoEmpty(String? into) =>
      'I dati del backup vengono scritti nella cartella dei dati'
      '${into == null ? '' : ':\n\n$into'}\n\n'
      'e Syncthing li porterà anche sugli altri dispositivi.';
  String get mountWarning =>
      'Se la cartella è su un disco o una partizione non montata, monta '
      'prima il disco e premi "Riprova": altrimenti i file finirebbero nel '
      'punto di mount e non sul disco.';

  String get backupDirTitle => 'Cartella dei backup';
  String get backupDirHelp =>
      'Deve stare fuori dalla cartella dei dati. I backup già fatti restano '
      'dove sono. Lascia vuoto per usare la cartella predefinita.';

  String get autoBackup => 'Backup automatico';
  String get autoBackupHint => 'Uno al giorno, solo se i dati sono cambiati';
  String get backupNow => 'Fai un backup ora';
  String get restoreEllipsis => 'Ripristina…';

  /// Ripristino da un file zip scelto a mano (fuori dalla cartella dei
  /// backup): compare solo se l'app ha dato `pickBackupFile`.
  String get restoreFromFile => 'Ripristina da un file…';
  String restoreFileConfirmTitle(String fileName) =>
      'Ripristinare dal file "$fileName"?';
  String get changeFolderEllipsis => 'Cambia cartella…';
  String get backupDone => 'Backup fatto';
  String backupFailed(Object e) => 'Backup non riuscito: ${explain(e)}';
  String restoreFailed(Object e) => 'Ripristino non riuscito: ${explain(e)}';

  /// Il motivo di un errore, in una frase breve. Sostituisce
  /// "FormatException: …" con il solo messaggio.
  String explain(Object e) => switch (e) {
        FormatException(:final message) => message,
        _ => '$e',
      };
  String restored(int files, int skipped) {
    final extra = skipped == 0
        ? ''
        : ' ($skipped voci saltate perché non sono dati di $appName)';
    return 'Ripristinati $files file$extra';
  }

  String get noBackupsYet => 'Nessun backup ancora';
  String backupSummary(String lastWhen, int count, int kept) =>
      'Ultimo: $lastWhen · $count backup (si tengono gli ultimi $kept)';
  String get backupNote =>
      'I backup restano su questo dispositivo, fuori dalla cartella '
      'sincronizzata. Sono normali file .zip: si aprono anche senza $appName.';

  // ---- ripristino da cartella vuota o non raggiungibile ----------------------
  String get haveDataTitle => 'Hai già dei dati?';
  String get haveDataHint =>
      'Puoi ripristinarli da un backup invece di ricominciare.';
  String get noBackupsFound => 'Nessun backup trovato in questa cartella.';
  String lastBackupSummary(String lastWhen, int count) =>
      'Ultimo backup: $lastWhen · $count in tutto.';
  String get restoreFromBackup => 'Ripristina da un backup…';
  String get changeBackupFolder => 'Cambia cartella dei backup…';

  // ---- cartella non raggiungibile --------------------------------------------
  String get unreachableTitle => 'Cartella non raggiungibile';
  String unreachableBody(String reason) =>
      '$reason Se si trova su una partizione o un disco esterno, controlla '
      'che sia montato. Nessun dato è stato toccato; appena la cartella torna '
      'disponibile $appName riparte da solo.';
  String get retry => 'Riprova';
  String get stillUnreachable => 'La cartella non è ancora raggiungibile';
  String get chooseAnotherFolder => "Scegli un'altra cartella";
  String get useAsNew => 'Usa come cartella nuova';
  String get useAsNewTitle => 'Usare come cartella nuova?';
  String useAsNewBody(String? dir) =>
      'Verrà creata una struttura di $appName vuota in:\n\n${dir ?? ''}\n\n'
      'Se la cartella è su un disco o una partizione non montata, i file '
      'finirebbero nel punto di mount e non sul disco: in quel caso monta '
      'prima il disco e premi Riprova.';
  String get createNewFolder => 'Crea cartella nuova';

  // ---- cambio della cartella dei dati ----------------------------------------
  String get changeDataTitle => 'Cambia cartella dei dati';
  String get changeDataHelp =>
      'I dati attuali non vengono spostati né cancellati: restano dove sono. '
      'Se la nuova cartella contiene già dati di $appName, vengono usati.';
  String get newDataFolderLabel => 'Nuova cartella';
  String get invalidFolder => 'Cartella non valida';

  // ---- conflitti di sincronizzazione ---------------------------------------
  String get conflictsTitle => 'Conflitti di sincronizzazione';
  String get conflictsIntro =>
      'Quando due dispositivi modificano lo stesso elemento prima di '
      'sincronizzarsi, Syncthing crea una copia in conflitto. Resta in vigore '
      'la versione modificata più di recente; $appName mette da parte le '
      'altre e le trovi qui, finché non decidi tu. Non entrano nei backup.';
  String get conflictsNone => 'Nessuna versione messa da parte';
  String conflictsParked(int n) =>
      n == 1 ? '1 versione messa da parte' : '$n versioni messe da parte';
  String conflictsResolved(int n) => n == 1
      ? '1 conflitto sistemato: rivedilo'
      : '$n conflitti sistemati: rivedili';
  String conflictsIdenticalRemoved(int n) => n == 1
      ? 'Da quando l\'app è aperta è stata eliminata 1 copia identica '
          'all\'originale: non c\'era niente da rivedere.'
      : 'Da quando l\'app è aperta sono state eliminate $n copie identiche '
          'all\'originale: non c\'era niente da rivedere.';
  String conflictsLoadError(Object e) =>
      'Non riesco a leggere le versioni messe da parte: $e';
  String get conflictUnreadable => 'Versione non leggibile';
  String conflictModified(String when) => 'Modificata $when';
  String get conflictParkedVersion => 'Versione messa da parte';
  String get conflictCurrentVersion => 'Versione in vigore';
  String get conflictCurrentMissing =>
      'Il documento non c\'è più o non si può leggere.';
  String get conflictNoDifferences =>
      'Le due versioni hanno lo stesso contenuto.';
  String get conflictDiffLegend =>
      '− solo nella versione in vigore   + solo in quella messa da parte';
  String conflictSkipped(int n) => n == 1 ? '1 riga uguale' : '$n righe uguali';
  String get conflictShowAll => 'Mostra tutto il testo';
  String get conflictShowChanges => 'Mostra solo le differenze';
  String get conflictInvalidNote =>
      'Questo file non è un documento valido: si può guardare ed eliminare, '
      'non ripristinare.';
  String get conflictRestore => 'Ripristina';
  String get conflictDiscard => 'Elimina';
  String get conflictRestoreTitle => 'Ripristinare questa versione?';
  String conflictRestoreBody(String name) =>
      'La versione messa da parte di "$name" diventa quella in vigore. '
      'Quella attuale viene messa da parte a sua volta: potrai ripristinare '
      'anche quella.';
  String get conflictDiscardTitle => 'Eliminare questa versione?';
  String get conflictDiscardBody =>
      'Il file viene cancellato e non si potrà recuperare.';
  String get conflictRestored => 'Versione ripristinata';
  String get conflictDiscarded => 'Versione eliminata';
  String conflictActionFailed(Object e) => 'Non è andata a buon fine: $e';
}

/// [SharedFoldersStrings] in inglese. Le stesse frasi, con gli stessi nomi e le
/// stesse firme: la classe **implementa** `SharedFoldersStrings` (non la
/// estende), così il compilatore obbliga ad aggiungere qui ogni frase nuova
/// che si aggiunge in italiano, invece di lasciare passare quella italiana.
class SharedFoldersStringsEn implements SharedFoldersStrings {
  const SharedFoldersStringsEn({this.appName = 'the app'});

  @override
  final String appName;

  // ---- common ---------------------------------------------------------------
  @override
  String get cancel => 'Cancel';
  @override
  String get browse => 'Browse';
  @override
  String get folder => 'Folder';
  @override
  String get useThisFolder => 'Use this folder';

  @override
  String when(DateTime at, DateTime now) => formatWhenEn(at, now);
  @override
  String size(int bytes) => formatBytesEn(bytes);

  // ---- folder picker ----------------------------------------------------------
  @override
  String get internalStorage => 'Internal storage';
  @override
  String get newFolder => 'New folder';
  @override
  String get newFolderName => 'Name';
  @override
  String get create => 'Create';
  @override
  String get parentFolder => 'Parent folder';
  @override
  String get noSubfolders => 'No subfolders.';
  @override
  String useFolder(String name) => 'Use "$name"';
  @override
  String cannotReadFolder(Object e) => 'Cannot read this folder: $e';
  @override
  String cannotCreateFolder(Object e) => 'Could not create it: $e';
  @override
  String invalidFolderName(String name) =>
      'The name "$name" is not valid: it cannot contain \\ / : * ? " < > |, '
      'end with a dot or a space, or be a reserved Windows name '
      '(CON, NUL, COM1…). With such a name Syncthing could not sync the '
      'folder with Windows.';

  // ---- file access (Android) ----------------------------------------------------
  @override
  String get storageTitle => 'File access needed';
  @override
  String get storageBody =>
      'Your data are plain files in a folder, the same one you sync with '
      'Syncthing. To read and write them Android asks you to grant $appName '
      '"All files access". In the screen that opens, turn the switch on and '
      'come back here.';
  @override
  String get storageButton => 'Grant access';

  // ---- backups ------------------------------------------------------------------
  @override
  String get chooseBackupTitle => 'Restore a backup';
  @override
  String get restore => 'Restore';
  @override
  String restoreConfirmTitle(String when) => 'Restore the backup from $when?';
  @override
  String get restoreReplacing =>
      'The files in the backup replace the current ones, and Syncthing will '
      'carry the change to your other devices. Items created after the backup '
      'stay.\n\n'
      'Before restoring I make a backup of the current state, so you can go '
      'back.';
  @override
  String restoreIntoEmpty(String? into) =>
      'The backup data is written to the data folder'
      '${into == null ? '' : ':\n\n$into'}\n\n'
      'and Syncthing will carry it to your other devices.';
  @override
  String get mountWarning =>
      'If the folder is on a disk or partition that is not mounted, mount the '
      'disk first and press "Retry": otherwise the files would end up in the '
      'mount point and not on the disk.';

  @override
  String get backupDirTitle => 'Backup folder';
  @override
  String get backupDirHelp =>
      'It must be outside the data folder. Backups already made stay where '
      'they are. Leave empty to use the default folder.';

  @override
  String get autoBackup => 'Automatic backup';
  @override
  String get autoBackupHint => 'One a day, only if the data changed';
  @override
  String get backupNow => 'Back up now';
  @override
  String get restoreEllipsis => 'Restore…';
  @override
  String get restoreFromFile => 'Restore from a file…';
  @override
  String restoreFileConfirmTitle(String fileName) =>
      'Restore from the file "$fileName"?';
  @override
  String get changeFolderEllipsis => 'Change folder…';
  @override
  String get backupDone => 'Backup done';
  @override
  String backupFailed(Object e) => 'Backup failed: ${explain(e)}';
  @override
  String restoreFailed(Object e) => 'Restore failed: ${explain(e)}';

  /// Le eccezioni del nucleo hanno il testo in italiano: qui si traducono.
  @override
  String explain(Object e) => switch (e) {
        NothingToBackupException() => 'There is nothing to save yet',
        NothingToRestoreException() =>
          'The archive contains no data to restore',
        FolderUnavailableException() => 'The data folder is not available',
        FormatException() => 'The file is not a valid zip archive, or it is '
            'damaged',
        _ => '$e',
      };

  @override
  String restored(int files, int skipped) {
    final extra = skipped == 0
        ? ''
        : ' ($skipped ${skipped == 1 ? 'entry' : 'entries'} skipped because '
            'they are not $appName data)';
    return 'Restored $files ${files == 1 ? 'file' : 'files'}$extra';
  }

  @override
  String get noBackupsYet => 'No backups yet';
  @override
  String backupSummary(String lastWhen, int count, int kept) =>
      'Latest: $lastWhen · $count ${count == 1 ? 'backup' : 'backups'} '
      '(the latest $kept are kept)';
  @override
  String get backupNote =>
      'Backups stay on this device, outside the synced folder. They are plain '
      '.zip files: you can open them without $appName.';

  // ---- restore from an empty or unreachable folder ----------------------------------
  @override
  String get haveDataTitle => 'Already have data?';
  @override
  String get haveDataHint =>
      'You can restore it from a backup instead of starting over.';
  @override
  String get noBackupsFound => 'No backups found in this folder.';
  @override
  String lastBackupSummary(String lastWhen, int count) =>
      'Latest backup: $lastWhen · $count in total.';
  @override
  String get restoreFromBackup => 'Restore from a backup…';
  @override
  String get changeBackupFolder => 'Change backup folder…';

  // ---- unreachable folder ----------------------------------------------------------
  @override
  String get unreachableTitle => 'Folder not reachable';
  @override
  String unreachableBody(String reason) =>
      '$reason If it is on a partition or an external disk, check that it is '
      'mounted. No data has been touched; as soon as the folder is available '
      'again $appName restarts by itself.';
  @override
  String get retry => 'Retry';
  @override
  String get stillUnreachable => 'The folder is still not reachable';
  @override
  String get chooseAnotherFolder => 'Choose another folder';
  @override
  String get useAsNew => 'Use as a new folder';
  @override
  String get useAsNewTitle => 'Use as a new folder?';
  @override
  String useAsNewBody(String? dir) =>
      'An empty $appName structure will be created in:\n\n${dir ?? ''}\n\n'
      'If the folder is on a disk or partition that is not mounted, the files '
      'would end up in the mount point and not on the disk: in that case '
      'mount the disk first and press Retry.';
  @override
  String get createNewFolder => 'Create new folder';

  // ---- changing the data folder ------------------------------------------------------
  @override
  String get changeDataTitle => 'Change data folder';
  @override
  String get changeDataHelp =>
      'The current data is not moved or deleted: it stays where it is. If the '
      'new folder already contains $appName data, it is used.';
  @override
  String get newDataFolderLabel => 'New folder';
  @override
  String get invalidFolder => 'Invalid folder';

  // ---- sync conflicts -------------------------------------------------------
  @override
  String get conflictsTitle => 'Sync conflicts';
  @override
  String get conflictsIntro =>
      'When two devices change the same item before they sync, Syncthing '
      'creates a conflicting copy. The most recently modified version stays '
      'in effect; $appName sets the others aside, and you find them here '
      'until you decide. They are not included in backups.';
  @override
  String get conflictsNone => 'No versions set aside';
  @override
  String conflictsParked(int n) =>
      n == 1 ? '1 version set aside' : '$n versions set aside';
  @override
  String conflictsResolved(int n) => n == 1
      ? '1 conflict resolved: review it'
      : '$n conflicts resolved: review them';
  @override
  String conflictsIdenticalRemoved(int n) => n == 1
      ? 'Since the app was opened, 1 copy identical to the original was '
          'deleted: there was nothing to review.'
      : 'Since the app was opened, $n copies identical to the original were '
          'deleted: there was nothing to review.';
  @override
  String conflictsLoadError(Object e) =>
      'Cannot read the versions set aside: $e';
  @override
  String get conflictUnreadable => 'Unreadable version';
  @override
  String conflictModified(String when) => 'Modified $when';
  @override
  String get conflictParkedVersion => 'Version set aside';
  @override
  String get conflictCurrentVersion => 'Current version';
  @override
  String get conflictCurrentMissing =>
      'The document no longer exists or cannot be read.';
  @override
  String get conflictNoDifferences => 'The two versions have the same content.';
  @override
  String get conflictDiffLegend =>
      '− only in the current version   + only in the one set aside';
  @override
  String conflictSkipped(int n) =>
      n == 1 ? '1 unchanged line' : '$n unchanged lines';
  @override
  String get conflictShowAll => 'Show the whole text';
  @override
  String get conflictShowChanges => 'Show only the differences';
  @override
  String get conflictInvalidNote =>
      'This file is not a valid document: it can be viewed and deleted, but '
      'not restored.';
  @override
  String get conflictRestore => 'Restore';
  @override
  String get conflictDiscard => 'Delete';
  @override
  String get conflictRestoreTitle => 'Restore this version?';
  @override
  String conflictRestoreBody(String name) =>
      'The version of "$name" that was set aside becomes the current one. The '
      'current version is set aside in turn: you will be able to restore '
      'that one too.';
  @override
  String get conflictDiscardTitle => 'Delete this version?';
  @override
  String get conflictDiscardBody =>
      'The file is deleted and cannot be recovered.';
  @override
  String get conflictRestored => 'Version restored';
  @override
  String get conflictDiscarded => 'Version deleted';
  @override
  String conflictActionFailed(Object e) => 'It did not work: $e';
}
