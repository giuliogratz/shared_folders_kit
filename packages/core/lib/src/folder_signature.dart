import 'dart:io';

import 'data_layout.dart';

/// "Impronta" della cartella: una stringa che cambia se si aggiunge, si
/// toglie o si modifica un file dati (percorso, data di modifica e
/// dimensione). Serve a capire, con un controllo periodico a basso costo,
/// se qualcuno (Syncthing, un editor) ha cambiato la cartella mentre l'app
/// era aperta, senza leggere i file.
///
/// Si confronta con la precedente: se è diversa si rilegge tutto. È il
/// complemento dell'osservatore (`FolderWatcher`), che può perdere eventi.
abstract final class FolderSignature {
  static Future<String> of(Directory root, DataLayout layout) async {
    final files = await layout.list(root);
    return [for (final f in files) '${f.relPath}|${f.mtimeUs}|${f.size}']
        .join('\n');
  }
}
