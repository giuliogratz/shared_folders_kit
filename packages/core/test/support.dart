import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';

/// Layout d'esempio, come quello di una piccola app:
///
/// ```
/// config.json        impostazioni (nella radice)
/// notes/<id>.md      documenti
/// tags/<id>.json     documenti di un altro tipo
/// ```
final DataLayout sampleLayout = DataLayout(
  directories: ['', 'notes', 'tags'],
  accepts: (rel) {
    final name = SyncNames.baseName(rel);
    switch (DataLayout.directoryOf(rel)) {
      case '':
        return name == 'config.json';
      case 'notes':
        return name.endsWith('.md');
      case 'tags':
        return name.endsWith('.json');
      default:
        return false;
    }
  },
);

/// Esegue [body] con una cartella temporanea, che poi cancella.
Future<void> withTempDir(
  Future<void> Function(Directory dir) body, {
  String prefix = 'sfk_',
}) async {
  final dir = await Directory.systemTemp.createTemp(prefix);
  try {
    await body(dir);
  } finally {
    await dir.delete(recursive: true);
  }
}

/// Scrive un file (creando le cartelle) e lo restituisce.
File put(Directory root, String relPath, String content) {
  final f = File('${root.path}/$relPath');
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(content);
  return f;
}

/// Contenuto di esempio: tre note, un tag, la configurazione.
void seed(Directory data) {
  put(data, 'config.json', '{"lingua": "it"}');
  put(data, 'notes/a.md', '# A\n\nPrima nota\n' * 20);
  put(data, 'notes/b.md', '# B\n\nSeconda nota\n');
  put(data, 'tags/x.json', '{"nome": "x"}');
}

/// Percorsi (non cartelle) sotto [dir], relativi e ordinati.
List<String> filesUnder(Directory dir) {
  final base = dir.path.replaceAll(r'\', '/');
  return [
    for (final e in dir.listSync(recursive: true, followLinks: false))
      if (e is File) e.path.replaceAll(r'\', '/').substring(base.length + 1),
  ]..sort();
}
