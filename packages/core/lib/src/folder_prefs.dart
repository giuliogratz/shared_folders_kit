import 'dart:convert';
import 'dart:io';

import 'atomic_file.dart';

/// Le preferenze sulla cartella dei dati, **locali al dispositivo**: stanno in
/// un file nella cartella privata dell'app (mai nella cartella sincronizzata:
/// ogni dispositivo ha la sua cartella, i suoi backup, la sua storia).
///
/// File JSON con le chiavi di Stuff (`data_dir`, `data_dirs_seen`,
/// `backup_dir`, `auto_backup`). Le altre chiavi del file (le preferenze
/// dell'app: tema, viste...) si leggono in [extra] e si **riscrivono
/// intatte**: così il kit e l'app possono condividere lo stesso file.
final class FolderPrefs {
  FolderPrefs(
    this.file, {
    this.dataDir,
    Set<String>? dataDirsSeen,
    this.backupDir,
    this.autoBackup = true,
    Map<String, Object?>? extra,
  })  : dataDirsSeen = dataDirsSeen ?? <String>{},
        extra = extra ?? <String, Object?>{};

  /// Dove si salva (vedi `DeviceDirs.prefsFile`).
  final File file;

  /// La cartella dei dati scelta su questo dispositivo.
  String? dataDir;

  /// Cartelle dei dati già aperte con successo su questo dispositivo. Serve a
  /// distinguere una cartella nuova (vuota, da inizializzare) da una già usata
  /// che è sparita (vedi `FolderProbe`).
  final Set<String> dataDirsSeen;

  /// Cartella dei backup scelta a mano; `null` = quella predefinita.
  String? backupDir;

  /// Backup automatico.
  bool autoBackup;

  /// Le altre chiavi del file, da conservare.
  final Map<String, Object?> extra;

  static const _known = {
    'data_dir',
    'data_dirs_seen',
    'backup_dir',
    'auto_backup',
  };

  /// Legge [file]. Se manca o è illeggibile restituisce le preferenze di
  /// partenza: non lancia mai.
  static Future<FolderPrefs> load(File file) async {
    try {
      if (!await file.exists()) return FolderPrefs(file);
      final m = jsonDecode(await file.readAsString());
      if (m is! Map) return FolderPrefs(file);
      final seen = m['data_dirs_seen'];
      return FolderPrefs(
        file,
        dataDir: m['data_dir'] is String ? m['data_dir'] as String : null,
        dataDirsSeen: seen is List ? {...seen.whereType<String>()} : null,
        backupDir: m['backup_dir'] is String ? m['backup_dir'] as String : null,
        autoBackup: m['auto_backup'] is bool ? m['auto_backup'] as bool : true,
        extra: {
          for (final e in m.entries)
            if (e.key is String && !_known.contains(e.key))
              e.key as String: e.value as Object?,
        },
      );
    } on Object {
      return FolderPrefs(file);
    }
  }

  /// Scrive il file (in modo atomico).
  Future<void> save() async {
    await file.parent.create(recursive: true);
    await AtomicFile.writeString(
      file,
      jsonEncode({
        ...extra,
        'data_dir': dataDir,
        'data_dirs_seen': dataDirsSeen.toList()..sort(),
        'backup_dir': backupDir,
        'auto_backup': autoBackup,
      }),
    );
  }
}
