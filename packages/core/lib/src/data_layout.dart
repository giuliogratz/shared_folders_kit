import 'dart:io';

import 'sync_names.dart';

/// Un file dati trovato nella cartella.
final class DataFile {
  const DataFile({
    required this.relPath,
    required this.file,
    required this.size,
    required this.modified,
  });

  /// Percorso relativo alla radice, con `/` come separatore.
  final String relPath;
  final File file;
  final int size;
  final DateTime modified;

  /// Data di modifica in microsecondi dall'epoca (UTC).
  int get mtimeUs => modified.toUtc().microsecondsSinceEpoch;

  @override
  String toString() => 'DataFile($relPath, $size B)';
}

/// Descrive **quali file** della cartella sono dati dell'app. È l'unico punto
/// in cui un'app dice com'è fatta la sua cartella: backup, osservazione delle
/// modifiche e firma della cartella lo usano tutti.
///
/// La struttura è piatta: ogni cartella di [directories] contiene file, non
/// sottocartelle da esplorare (se ne servono altre, si elencano). È una scelta
/// voluta: l'osservazione ricorsiva delle cartelle non è affidabile su tutte
/// le piattaforme, e una struttura fissa è più facile da sincronizzare.
final class DataLayout {
  /// [directories]: cartelle da considerare, relative alla radice (`''` è la
  /// radice stessa). [accepts] decide, dato il percorso relativo
  /// (`elementi/x.md`), se è un documento dell'app; non serve escludere i
  /// file nascosti e temporanei, lo si fa già qui.
  DataLayout({required Iterable<String> directories, required this.accepts})
      : directories = List.unmodifiable([
          for (final d in directories) _cleanDir(d),
        ]);

  final List<String> directories;
  final bool Function(String relPath) accepts;

  static String _cleanDir(String d) {
    var s = d.replaceAll(r'\', '/');
    while (s.startsWith('/')) {
      s = s.substring(1);
    }
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  /// Cartella (relativa) che contiene [relPath].
  static String directoryOf(String relPath) {
    final i = relPath.lastIndexOf('/');
    return i < 0 ? '' : relPath.substring(0, i);
  }

  /// Il percorso sta in una delle cartelle del layout?
  bool inLayout(String relPath) => directories.contains(directoryOf(relPath));

  /// Il percorso è un documento dell'app? Esclude nascosti e temporanei.
  /// I file di conflitto di Syncthing sono documenti come gli altri (hanno
  /// l'estensione originale): sono dati dell'utente e vanno salvati.
  bool isData(String relPath) =>
      inLayout(relPath) &&
      !SyncNames.isIgnorable(SyncNames.baseName(relPath)) &&
      accepts(relPath);

  /// Elenca i file dati sotto [root] (senza leggerli), ordinati per percorso.
  /// Le cartelle mancanti si saltano; un file sparito durante l'elenco
  /// pure.
  Future<List<DataFile>> list(Directory root) async {
    final out = <DataFile>[];
    for (final dir in directories) {
      final d = dir.isEmpty ? root : Directory('${root.path}/$dir');
      if (!await d.exists()) continue;
      await for (final e in d.list(followLinks: false)) {
        if (e is! File) continue;
        final name = e.uri.pathSegments.last;
        final rel = dir.isEmpty ? name : '$dir/$name';
        if (!isData(rel)) continue;
        try {
          final st = await e.stat();
          out.add(
            DataFile(
              relPath: rel,
              file: e,
              size: st.size,
              modified: st.modified,
            ),
          );
        } on FileSystemException {
          // sparito nel frattempo: ci pensa la prossima scansione
        }
      }
    }
    out.sort((a, b) => a.relPath.compareTo(b.relPath));
    return out;
  }
}
