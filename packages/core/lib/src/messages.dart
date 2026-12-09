import 'folder_probe.dart';

/// La lingua dei testi del kit. L'italiano è quella predefinita.
enum KitLanguage { italian, english }

/// I testi (in italiano) che la sessione mostra o restituisce. Si può
/// estendere la classe per cambiarli; per l'inglese c'è [FolderMessagesEn].
class FolderMessages {
  const FolderMessages({this.appName = 'l\'app'});

  /// I testi nella [language] scelta. Con [appName] `null` vale il nome
  /// generico della lingua ("l'app", "the app").
  factory FolderMessages.forLanguage(
    KitLanguage language, {
    String? appName,
  }) =>
      switch (language) {
        KitLanguage.italian => appName == null
            ? const FolderMessages()
            : FolderMessages(appName: appName),
        KitLanguage.english => appName == null
            ? const FolderMessagesEn()
            : FolderMessagesEn(appName: appName),
      };

  /// Il nome dell'app nelle frasi ("…i dati di Stuff").
  final String appName;

  String get missing => 'La cartella non esiste.';
  String get lostData =>
      'La cartella esiste ma non contiene più i dati di $appName: è vuota.';
  String unreadable(String? detail) =>
      'Impossibile leggere la cartella (${detail ?? 'errore sconosciuto'}).';
  String notReachable(String problem) => 'Cartella non raggiungibile: $problem';
  String cannotUse(Object e) => 'Impossibile usare la cartella: $e';
  String cannotCreate(Object e) => 'Impossibile creare la cartella: $e';
  String cannotOpen(Object e) => 'Impossibile aprire la cartella: $e';
  String readError(Object e) => 'Errore nel leggere i dati: $e';
  String get backupDirInside =>
      'La cartella dei backup deve stare fuori da quella dei dati '
      '(altrimenti Syncthing copierebbe i backup su tutti i dispositivi).';
  String cannotUseBackupDir(Object e) => 'Non riesco a usare la cartella: $e';

  /// Il nome di una cartella da creare non è accettabile (vedi
  /// `PathTools.isValidFolderName`).
  String invalidFolderName(String name) =>
      'Il nome "$name" non è valido: non può contenere \\ / : * ? " < > |, '
      'finire con un punto o uno spazio, né essere un nome riservato di '
      'Windows (CON, NUL, COM1…). Con un nome così Syncthing non potrebbe '
      'sincronizzare la cartella con Windows.';
  String get markerText => 'Cartella dei dati di $appName.\n';

  /// Commento in cima a `.stignore` (vedi `FolderSession.stignoreLines`).
  String get stignoreHeader =>
      'Creato da $appName: i file temporanei delle scritture atomiche '
      'non vanno sincronizzati.';

  String describe(FolderProbe p) => switch (p.status) {
        FolderStatus.ok => '',
        FolderStatus.missing => missing,
        FolderStatus.lostData => lostData,
        FolderStatus.unreadable => unreadable(p.detail),
      };
}

/// [FolderMessages] in inglese. Le stesse frasi, con gli stessi nomi e le
/// stesse firme: la classe **implementa** `FolderMessages` (non la estende),
/// così il compilatore obbliga ad aggiungere qui ogni frase nuova che si
/// aggiunge in italiano, invece di lasciare passare quella italiana.
class FolderMessagesEn implements FolderMessages {
  const FolderMessagesEn({this.appName = 'the app'});

  @override
  final String appName;

  @override
  String get missing => 'The folder does not exist.';
  @override
  String get lostData =>
      'The folder exists but no longer contains the data of $appName: '
      'it is empty.';
  @override
  String unreadable(String? detail) =>
      'Cannot read the folder (${detail ?? 'unknown error'}).';
  @override
  String notReachable(String problem) => 'Folder not reachable: $problem';
  @override
  String cannotUse(Object e) => 'Cannot use the folder: $e';
  @override
  String cannotCreate(Object e) => 'Cannot create the folder: $e';
  @override
  String cannotOpen(Object e) => 'Cannot open the folder: $e';
  @override
  String readError(Object e) => 'Error reading the data: $e';
  @override
  String get backupDirInside =>
      'The backup folder must be outside the data folder '
      '(otherwise Syncthing would copy the backups to every device).';
  @override
  String cannotUseBackupDir(Object e) => 'Cannot use the folder: $e';
  @override
  String invalidFolderName(String name) =>
      'The name "$name" is not valid: it cannot contain \\ / : * ? " < > |, '
      'end with a dot or a space, or be a reserved Windows name '
      '(CON, NUL, COM1…). With such a name Syncthing could not sync the '
      'folder with Windows.';
  @override
  String get markerText => 'Data folder of $appName.\n';
  @override
  String get stignoreHeader =>
      'Created by $appName: the temporary files of atomic writes '
      'must not be synced.';

  @override
  String describe(FolderProbe p) => switch (p.status) {
        FolderStatus.ok => '',
        FolderStatus.missing => missing,
        FolderStatus.lostData => lostData,
        FolderStatus.unreadable => unreadable(p.detail),
      };
}
