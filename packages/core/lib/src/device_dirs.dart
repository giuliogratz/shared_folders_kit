import 'dart:io';

/// Sistema operativo (ridotto a quello che serve per scegliere le cartelle).
enum DeviceOs {
  linux,
  windows,
  android,
  other;

  static DeviceOs get current {
    if (Platform.isAndroid) return android;
    if (Platform.isWindows) return windows;
    if (Platform.isLinux) return linux;
    return other;
  }
}

/// Cartelle del dispositivo che non dipendono dai dati: dove tenere i backup
/// e dove salvare le esportazioni.
final class DeviceDirs {
  /// [appName] è il nome "bello" (`Stuff`), usato in Windows e Android;
  /// [appSlug] quello per Linux (`stuff`). [environment], [os] e
  /// [directoryExists] si passano solo nei test.
  DeviceDirs({
    required this.appName,
    String? appSlug,
    Map<String, String>? environment,
    DeviceOs? os,
    Future<bool> Function(String path)? directoryExists,
  })  : appSlug = appSlug ?? appName.toLowerCase(),
        _env = environment ?? Platform.environment,
        _exists = directoryExists ?? ((p) => Directory(p).exists()),
        os = os ?? DeviceOs.current;

  final String appName;
  final String appSlug;
  final DeviceOs os;
  final Map<String, String> _env;
  final Future<bool> Function(String path) _exists;

  /// Radice della memoria del telefono quando non la si conosce.
  static const String defaultAndroidRoot = '/storage/emulated/0';

  String get _home => _env['HOME'] ?? _env['USERPROFILE'] ?? '.';

  /// Cartella predefinita dei backup. Sta **fuori** dalla cartella dei dati
  /// (che Syncthing sincronizza): ogni dispositivo tiene i propri.
  ///
  /// * Linux: `~/.local/share/<slug>/backup` (o `$XDG_DATA_HOME/…`)
  /// * Windows: `%LOCALAPPDATA%\<Nome>\backup`
  /// * Android: `<Nome>-backup` nella memoria del telefono ([androidRoot],
  ///   di norma `/storage/emulated/0`), accanto alla cartella dei dati: resta
  ///   anche se si disinstalla l'app e si vede da un gestore di file.
  String defaultBackupDir({String? androidRoot}) {
    switch (os) {
      case DeviceOs.android:
        return '${androidRoot ?? defaultAndroidRoot}/$appName-backup';
      case DeviceOs.windows:
        final base = _env['LOCALAPPDATA'] ?? _env['APPDATA'] ?? _home;
        return '$base\\$appName\\backup';
      case DeviceOs.linux:
      case DeviceOs.other:
        final base = _env['XDG_DATA_HOME'] ?? '$_home/.local/share';
        return '$base/$appSlug/backup';
    }
  }

  /// Il file delle preferenze di questo dispositivo (vedi `FolderPrefs`):
  ///
  /// * Linux: `$XDG_CONFIG_HOME/<slug>/prefs.json` (o `~/.config/…`)
  /// * Windows: `%APPDATA%\<Nome>\prefs.json`
  /// * Android: `prefs.json` nella cartella privata dell'app
  ///   ([androidFilesDir], dal ponte Android: il "home" di Android non è
  ///   scrivibile).
  String prefsFile({String? androidFilesDir}) {
    switch (os) {
      case DeviceOs.android:
        return '${androidFilesDir ?? Directory.systemTemp.path}/prefs.json';
      case DeviceOs.windows:
        final base = _env['APPDATA'] ?? _env['USERPROFILE'] ?? '.';
        return '$base\\$appName\\prefs.json';
      case DeviceOs.linux:
      case DeviceOs.other:
        final base = _env['XDG_CONFIG_HOME'] ?? '$_home/.config';
        return '$base/$appSlug/prefs.json';
    }
  }

  /// Cartella dei dati proposta al primo avvio: `<memoria>/<Nome>` su Android,
  /// `~/<Nome>` altrove (su Windows `%USERPROFILE%\<Nome>`).
  ///
  /// È una cartella **dentro il profilo**, non in "Documenti": su Windows,
  /// quando OneDrive sposta Documenti nel cloud (`~\OneDrive\Documenti`), un
  /// percorso sotto Documenti non sarebbe quello vero, e una cartella
  /// sincronizzata da OneDrive *e* da Syncthing darebbe conflitti. Il profilo
  /// non viene mai spostato da OneDrive. Chi vuole un altro posto lo scrive
  /// nel campo della cartella.
  String suggestedDataDir({String? androidRoot}) {
    if (os == DeviceOs.android) {
      return '${androidRoot ?? defaultAndroidRoot}/$appName';
    }
    final sep = os == DeviceOs.windows ? '\\' : '/';
    return '$_home$sep$appName';
  }

  /// Dove salvare le esportazioni: la cartella dei download.
  ///
  /// * Android: `Download` nella memoria del telefono.
  /// * Windows: `%USERPROFILE%\Downloads` **se esiste**, altrimenti il
  ///   profilo. Limite noto: l'utente può aver spostato "Download" altrove
  ///   (proprietà della cartella, o la funzione "backup cartelle" di OneDrive);
  ///   quel percorso sta nel registro, non nelle variabili d'ambiente, e qui
  ///   non lo si legge: l'esportazione finisce in `Downloads` del profilo.
  /// * Linux: quella di `user-dirs.dirs` (può avere un nome localizzato),
  ///   altrimenti `~/Downloads`, altrimenti la home.
  Future<String> exportDir({String? androidRoot}) async {
    switch (os) {
      case DeviceOs.android:
        return '${androidRoot ?? defaultAndroidRoot}/Download';
      case DeviceOs.windows:
        final downloads = '$_home\\Downloads';
        return await _exists(downloads) ? downloads : _home;
      case DeviceOs.linux:
      case DeviceOs.other:
        break;
    }
    // Linux: la cartella dei download può avere un nome localizzato
    // ("Scaricati"); è scritta in ~/.config/user-dirs.dirs
    final config = _env['XDG_CONFIG_HOME'] ?? '$_home/.config';
    try {
      final f = File('$config/user-dirs.dirs');
      if (await f.exists()) {
        final m = RegExp(
          r'^XDG_DOWNLOAD_DIR="(.+)"\s*$',
          multiLine: true,
        ).firstMatch(await f.readAsString());
        if (m != null) {
          final dir = m.group(1)!.replaceAll(r'$HOME', _home);
          if (await _exists(dir)) return dir;
        }
      }
    } on Object {
      // si usa il ripiego qui sotto
    }
    final downloads = '$_home/Downloads';
    return await _exists(downloads) ? downloads : _home;
  }
}
