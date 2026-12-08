import 'package:shared_folders_core/shared_folders_core.dart';

import 'android_bridge.dart';
import 'material.dart';

/// Tutti i testi delle schermate, in italiano. Per cambiare una frase (o la
/// lingua) si estende la classe e si ridefinisce il metodo.
class SharedFoldersStrings {
  const SharedFoldersStrings({this.appName = "l'app"});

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
  String get changeFolderEllipsis => 'Cambia cartella…';
  String get backupDone => 'Backup fatto';
  String backupFailed(Object e) => 'Backup non riuscito: $e';
  String restoreFailed(Object e) => 'Ripristino non riuscito: $e';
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
}

/// Le icone usate dalle schermate. Per default quelle di Material; un'app con
/// un proprio set (Stuff usa Fluent) passa le sue.
class SharedFoldersIcons {
  const SharedFoldersIcons({
    this.folder = Icons.folder_outlined,
    this.folderAdd = Icons.create_new_folder_outlined,
    this.folderOpen = Icons.folder_open_outlined,
    this.folderOff = Icons.folder_off_outlined,
    this.arrowUp = Icons.arrow_upward,
    this.warning = Icons.warning_amber_rounded,
    this.archive = Icons.archive_outlined,
    this.restore = Icons.restore,
  });

  final IconData folder;
  final IconData folderAdd;
  final IconData folderOpen;
  final IconData folderOff;
  final IconData arrowUp;
  final IconData warning;
  final IconData archive;
  final IconData restore;
}

/// Impostazioni delle schermate del kit. Tutte facoltative: senza niente si
/// ottengono i testi italiani, le icone Material e i colori del tema.
class SharedFoldersConfig {
  const SharedFoldersConfig({
    this.strings = const SharedFoldersStrings(),
    this.icons = const SharedFoldersIcons(),
    this.android = const SharedFoldersAndroid(),
    this.mutedColor,
    this.warnColor,
  });

  static const SharedFoldersConfig defaults = SharedFoldersConfig();

  final SharedFoldersStrings strings;
  final SharedFoldersIcons icons;
  final SharedFoldersAndroid android;

  /// Colore dei testi secondari; per default `onSurfaceVariant` del tema.
  final Color? mutedColor;

  /// Colore degli avvisi; per default `error` del tema.
  final Color? warnColor;

  Color muted(BuildContext context) =>
      mutedColor ?? Theme.of(context).colorScheme.onSurfaceVariant;
  Color warn(BuildContext context) =>
      warnColor ?? Theme.of(context).colorScheme.error;
}

/// Mette [config] a disposizione delle schermate sottostanti. Va messo sopra
/// `MaterialApp` (per esempio avvolgendolo), così lo vedono anche i dialoghi e
/// le pagine aperte con `Navigator`. Senza, valgono i default.
class SharedFolders extends InheritedWidget {
  const SharedFolders({super.key, required this.config, required super.child});

  final SharedFoldersConfig config;

  /// Con `listen: false` si può chiamare anche in `initState`.
  static SharedFoldersConfig of(BuildContext context, {bool listen = true}) {
    final scope = listen
        ? context.dependOnInheritedWidgetOfExactType<SharedFolders>()
        : context.getInheritedWidgetOfExactType<SharedFolders>();
    return scope?.config ?? SharedFoldersConfig.defaults;
  }

  @override
  bool updateShouldNotify(SharedFolders oldWidget) =>
      config != oldWidget.config;
}
