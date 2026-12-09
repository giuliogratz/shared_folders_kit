import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_folders_core/shared_folders_core.dart';

import 'android_bridge.dart';

/// Ciò che le schermate del kit chiedono all'app. `SharedFolderController`
/// lo realizza sopra una `FolderSession`; un'app che ha già un proprio
/// controller (con questi stessi nomi) lo dichiara con `implements`.
abstract interface class FolderHost implements Listenable {
  /// La cartella dei dati scelta (`null` finché non se ne sceglie una).
  String? get dataDir;

  /// Ultimo errore (di lettura, o nello scegliere la cartella).
  String? get error;

  /// La cartella non c'è, o non è più quella di prima: il motivo è in
  /// [unreachableReason].
  bool get unreachable;
  String? get unreachableReason;

  bool get autoBackup;
  bool get backupDirIsDefault;

  /// Quanti backup si tengono (per mostrarlo).
  int get backupsKept;

  /// L'ora attuale (si ridefinisce nei test).
  DateTime get now;

  Future<String> backupDir();
  Future<List<BackupInfo>> listBackups();
  Future<File> backupNow();
  Future<RestoreResult> restoreBackup(BackupInfo b);
  Future<RestoreResult> restoreIntoNewFolder(BackupInfo b);
  Future<void> setAutoBackup(bool on);

  /// `null` se va bene, altrimenti il motivo del rifiuto.
  Future<String?> setBackupDir(String input);

  Future<bool> chooseDataDir(String input);
  Future<bool> retryOpen();
  Future<void> useAsNewFolder();
}

/// `FolderSession` (puro Dart) resa osservabile dall'interfaccia: ogni
/// cambiamento di stato diventa un `notifyListeners`.
///
/// Prende il posto di `onChanged` della sessione: l'app ascolta il
/// controller (`addListener`, `ListenableBuilder`), non la sessione.
class SharedFolderController extends ChangeNotifier implements FolderHost {
  SharedFolderController(this.session) {
    session.onChanged = _changed;
  }

  /// Prepara tutto in un colpo: cartelle del dispositivo, file delle
  /// preferenze (nella cartella privata su Android), sessione. Poi si chiama
  /// [start]. Su Android, se lo strato nativo non è installato lancia uno
  /// `StateError` che dice come installarlo.
  ///
  /// [language] sceglie i testi della sessione (italiano di default; con
  /// [messages] si passano quelli propri, e [language] non conta). Le schermate
  /// hanno la loro lingua in `SharedFoldersConfig`: vanno scelte insieme.
  /// [stignoreLines] attiva la creazione di `.stignore` (vedi
  /// `FolderSession.stignoreLines`).
  static Future<SharedFolderController> create({
    required String appName,
    String? appSlug,
    required DataLayout layout,
    required BackupService backups,
    required FolderReader read,
    required bool Function() hasData,
    required String markerFile,
    List<String> markers = const [],
    KitLanguage language = KitLanguage.italian,
    FolderMessages? messages,
    SharedFoldersAndroid android = const SharedFoldersAndroid(),
    Future<void> Function(Directory root)? ensureLayout,
    List<String>? stignoreLines,
    void Function()? onCleared,
  }) async {
    final dirs = DeviceDirs(appName: appName, appSlug: appSlug);
    final filesDir = await android.filesDir();
    if (android.available && filesDir == null) {
      // Senza lo strato Android le preferenze finirebbero in una cartella
      // temporanea e il permesso ai file non si potrebbe nemmeno chiedere:
      // meglio fermarsi subito che funzionare a metà.
      throw StateError(
        'Lo strato Android del kit non risponde (canale '
        '"${android.channelName}"). Lancia '
        '`python3 tool/shared_folders_android_setup.py` nell\'app e ricompila.',
      );
    }
    final prefs = await FolderPrefs.load(
      File(dirs.prefsFile(androidFilesDir: filesDir)),
    );
    return SharedFolderController(
      FolderSession(
        prefs: prefs,
        layout: layout,
        backups: backups,
        dirs: dirs,
        read: read,
        hasData: hasData,
        markerFile: markerFile,
        markers: markers,
        messages:
            messages ?? FolderMessages.forLanguage(language, appName: appName),
        androidRoot: android.storageRoot,
        ensureLayout: ensureLayout,
        stignoreLines: stignoreLines,
        onCleared: onCleared,
      ),
    );
  }

  final FolderSession session;
  bool _disposed = false;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Apre la cartella scelta (se c'è) e avvia i controlli periodici.
  Future<void> start() => session.start();

  /// La cartella da proporre al primo avvio (`<memoria>/Nome` su Android,
  /// `~/Nome` altrove).
  Future<String> suggestedDataDir() async => session.dirs.suggestedDataDir(
        androidRoot: await session.androidRoot?.call(),
      );

  bool get loading => session.loading;
  bool get hasDataDir => session.hasDataDir;

  @override
  void dispose() {
    _disposed = true;
    session.onChanged = null;
    unawaited(session.dispose());
    super.dispose();
  }

  @override
  String? get dataDir => session.dataDir;
  @override
  String? get error => session.error;
  @override
  bool get unreachable => session.unreachable;
  @override
  String? get unreachableReason => session.unreachableReason;
  @override
  bool get autoBackup => session.autoBackup;
  @override
  bool get backupDirIsDefault => session.backupDirIsDefault;
  @override
  int get backupsKept => session.backups.keep;
  @override
  DateTime get now => DateTime.now();

  @override
  Future<String> backupDir() => session.backupDir();
  @override
  Future<List<BackupInfo>> listBackups() => session.listBackups();
  @override
  Future<File> backupNow() => session.backupNow();
  @override
  Future<RestoreResult> restoreBackup(BackupInfo b) => session.restoreBackup(b);
  @override
  Future<RestoreResult> restoreIntoNewFolder(BackupInfo b) =>
      session.restoreIntoNewFolder(b);
  @override
  Future<void> setAutoBackup(bool on) => session.setAutoBackup(on);
  @override
  Future<String?> setBackupDir(String input) => session.setBackupDir(input);
  @override
  Future<bool> chooseDataDir(String input) => session.chooseDataDir(input);
  @override
  Future<bool> retryOpen() => session.retryOpen();
  @override
  Future<void> useAsNewFolder() => session.useAsNewFolder();
}
