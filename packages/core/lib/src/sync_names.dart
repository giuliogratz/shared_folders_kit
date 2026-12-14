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
  ///
  /// Vale anche per una versione già messa da parte (`….risolto`, vedi
  /// [isParked]): il nome contiene ancora il pezzo `.sync-conflict-`. Per le
  /// copie ancora da sistemare usa [isOpenConflict].
  static bool isConflict(String name) => name.contains(conflictMarker);

  /// Suffisso che il kit aggiunge a una versione di un documento messa da parte
  /// dopo la risoluzione di un conflitto (`ConflictResolver`):
  /// `nota.sync-conflict-20261116-101010-ABCDEFG.md.risolto`.
  static const String parkedSuffix = '.risolto';

  /// Versione messa da parte (vedi [parkedSuffix]).
  static bool isParked(String name) => name.endsWith(parkedSuffix);

  /// Copia in conflitto ancora da sistemare: [isConflict] ma non [isParked].
  static bool isOpenConflict(String name) =>
      isConflict(name) && !isParked(name);

  /// Nome del documento a cui appartiene una copia in conflitto o una versione
  /// messa da parte, oppure `null` se [name] non è né l'una né l'altra.
  ///
  /// `nota.sync-conflict-20261116-101010-ABCDEFG.md` → `nota.md`;
  /// `a.tar.sync-conflict-…-ABCDEFG.gz.risolto` → `a.tar.gz`. Una copia di una
  /// copia (Syncthing può farne) risale al documento di partenza.
  static String? conflictOriginal(String name) {
    var n = name;
    if (n.endsWith(parkedSuffix)) {
      n = n.substring(0, n.length - parkedSuffix.length);
    }
    final i = n.indexOf(conflictMarker);
    if (i <= 0) return null;
    final rest = n.substring(i + conflictMarker.length);
    if (rest.isEmpty) return null;
    final dot = rest.lastIndexOf('.');
    var ext = dot < 0 ? '' : rest.substring(dot);
    // senza estensione, l'ultimo "punto" può essere quello di un'altra copia
    if (ext.startsWith(conflictMarker)) ext = '';
    return n.substring(0, i) + ext;
  }
}
