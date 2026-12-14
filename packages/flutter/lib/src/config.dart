import 'dart:io';

import 'android_bridge.dart';
import 'material.dart';
import 'strings.dart';

/// Come si sceglie una cartella: l'app (di norma con `file_selector`) mostra
/// il selettore del sistema e restituisce il percorso, o `null` se l'utente
/// annulla. [start] è la cartella da cui partire, se la si conosce.
typedef PickFolder = Future<String?> Function(
  BuildContext context, {
  String? start,
});

/// Come si sceglie un file di backup (uno zip): l'app mostra il selettore del
/// sistema e restituisce il file, o `null` se l'utente annulla. [start] è la
/// cartella da cui partire (quella dei backup).
typedef PickBackupFile = Future<File?> Function(
  BuildContext context, {
  String? start,
});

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
    this.conflict = Icons.difference_outlined,
    this.delete = Icons.delete_outline,
  });

  final IconData folder;
  final IconData folderAdd;
  final IconData folderOpen;
  final IconData folderOff;
  final IconData arrowUp;
  final IconData warning;
  final IconData archive;
  final IconData restore;
  final IconData conflict;
  final IconData delete;
}

/// Impostazioni delle schermate del kit. Tutte facoltative: senza niente si
/// ottengono i testi italiani, le icone Material e i colori del tema, il
/// selettore di cartelle interno su Android e nessuna scelta di file.
class SharedFoldersConfig {
  const SharedFoldersConfig({
    this.strings = const SharedFoldersStrings(),
    this.icons = const SharedFoldersIcons(),
    this.android = const SharedFoldersAndroid(),
    this.mutedColor,
    this.warnColor,
    this.pickFolder,
    this.pickBackupFile,
  });

  /// Come [SharedFoldersConfig.new], con i testi in inglese ([appName] è il
  /// nome dell'app nelle frasi). Non è `const`: il nome si sceglie a runtime.
  factory SharedFoldersConfig.english({
    String appName = 'the app',
    SharedFoldersIcons icons = const SharedFoldersIcons(),
    SharedFoldersAndroid android = const SharedFoldersAndroid(),
    Color? mutedColor,
    Color? warnColor,
    PickFolder? pickFolder,
    PickBackupFile? pickBackupFile,
  }) =>
      SharedFoldersConfig(
        strings: SharedFoldersStringsEn(appName: appName),
        icons: icons,
        android: android,
        mutedColor: mutedColor,
        warnColor: warnColor,
        pickFolder: pickFolder,
        pickBackupFile: pickBackupFile,
      );

  static const SharedFoldersConfig defaults = SharedFoldersConfig();

  final SharedFoldersStrings strings;
  final SharedFoldersIcons icons;
  final SharedFoldersAndroid android;

  /// Colore dei testi secondari; per default `onSurfaceVariant` del tema.
  final Color? mutedColor;

  /// Colore degli avvisi; per default `error` del tema.
  final Color? warnColor;

  /// Il selettore di cartelle dell'app (di norma `file_selector`:
  /// `getDirectoryPath`). Se c'è, il pulsante "Sfoglia" compare **su tutte le
  /// piattaforme** e sostituisce il selettore interno (che resta, per Android,
  /// quando manca). Senza, "Sfoglia" compare solo su Android.
  final PickFolder? pickFolder;

  /// Il selettore di file dell'app (di norma `file_selector`: `openFile` con
  /// il tipo `zip`). Se c'è, le schede di backup offrono "Ripristina da un
  /// file…", per ripristinare uno zip che sta **fuori** dalla cartella dei
  /// backup (un backup di un'altra versione dell'app, copiato da un altro
  /// computer). Il ripristino è lo stesso di quello normale: stessa conferma,
  /// stesso backup di sicurezza, stessi controlli sullo zip. Senza, il
  /// pulsante non compare.
  final PickBackupFile? pickBackupFile;

  /// Il pulsante "Sfoglia" ha un selettore a cui dare il lavoro?
  bool get canBrowse => pickFolder != null || android.available;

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
