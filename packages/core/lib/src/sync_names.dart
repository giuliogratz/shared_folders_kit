/// Regole sui nomi di file in una cartella sincronizzata.
abstract final class SyncNames {
  /// Syncthing, davanti a un conflitto, rinomina la copia perdente in
  /// `<nome>.sync-conflict-<data>-<ora>-<id>.<estensione>`.
  static const String conflictMarker = '.sync-conflict-';

  /// Ultimo elemento di un percorso relativo (con `/` o `\`).
  static String baseName(String relPath) {
    final i = relPath.lastIndexOf(RegExp(r'[/\\]'));
    return i < 0 ? relPath : relPath.substring(i + 1);
  }

  /// File da ignorare in silenzio: nascosti e temporanei (i file temporanei
  /// di Syncthing e delle scritture atomiche iniziano per `.`; su Windows
  /// Syncthing usa il prefisso `~syncthing~`) e copie di backup degli
  /// editor (`~` finale).
  static bool isIgnorable(String name) =>
      name.startsWith('.') ||
      name.startsWith('~syncthing~') ||
      name.endsWith('~');

  /// Copia in conflitto creata da Syncthing.
  static bool isConflict(String name) => name.contains(conflictMarker);
}
