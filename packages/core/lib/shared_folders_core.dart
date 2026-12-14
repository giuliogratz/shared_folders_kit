/// Nucleo in puro Dart per app che tengono i dati in una cartella di file
/// sincronizzata con Syncthing (o simili).
///
/// Niente Flutter e niente pacchetti esterni: gira ovunque giri Dart, e si
/// prova con `dart test`.
library;

export 'src/atomic_file.dart';
export 'src/backup.dart';
export 'src/conflicts.dart';
export 'src/data_layout.dart';
export 'src/device_dirs.dart';
export 'src/folder_prefs.dart';
export 'src/folder_probe.dart';
export 'src/folder_session.dart';
export 'src/folder_signature.dart';
export 'src/folder_watcher.dart';
export 'src/format.dart';
export 'src/json_conflict_codec.dart';
export 'src/line_diff.dart';
export 'src/messages.dart';
export 'src/path_tools.dart';
export 'src/stignore.dart';
export 'src/sync_names.dart';
export 'src/zip.dart';
