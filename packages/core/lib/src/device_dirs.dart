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
  /// [appSlug] quello per Linux (`stuff`). [environment] e [os] si passano
  /// solo nei test.
  DeviceDirs({
    required this.appName,
    String? appSlug,
    Map<String, String>? environment,
    DeviceOs? os,
  })  : appSlug = appSlug ?? appName.toLowerCase(),
        _env = environment ?? Platform.environment,
        os = os ?? DeviceOs.current;

  final String appName;
  final String appSlug;
  final DeviceOs os;
  final Map<String, String> _env;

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
  /// `~/<Nome>` altrove.
  String suggestedDataDir({String? androidRoot}) {
    if (os == DeviceOs.android) {
      return '${androidRoot ?? defaultAndroidRoot}/$appName';
    }
    final sep = os == DeviceOs.windows ? '\\' : '/';
    return '$_home$sep$appName';
  }

  /// Dove salvare le esportazioni: la cartella dei download.
  Future<String> exportDir({String? androidRoot}) async {
    switch (os) {
      case DeviceOs.android:
        return '${androidRoot ?? defaultAndroidRoot}/Download';
      case DeviceOs.windows:
        return '$_home\\Downloads';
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
          if (await Directory(dir).exists()) return dir;
        }
      }
    } on Object {
      // si usa il ripiego qui sotto
    }
    final downloads = '$_home/Downloads';
    return await Directory(downloads).exists() ? downloads : _home;
  }
}
