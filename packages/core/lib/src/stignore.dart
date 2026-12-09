import 'dart:io';

/// Il file `.stignore` di Syncthing, nella radice della cartella dei dati.
///
/// Le scritture atomiche ([AtomicFile]) passano da un file temporaneo
/// `.<nome>.tmp-<esadecimale>` accanto a quello definitivo. Dura un istante,
/// ma se Syncthing lo vede in quel momento lo copia sugli altri dispositivi, e
/// se l'app si interrompe prima di rinominarlo resta lì per sempre. Con una
/// riga in `.stignore` Syncthing non se ne occupa.
///
/// Il file `.stignore` **non viene mai sincronizzato**: va creato su ogni
/// dispositivo, e per questo lo fa l'app a ogni apertura della cartella.
abstract final class StIgnore {
  static const String fileName = '.stignore';

  /// Lo schema dei file temporanei delle scritture atomiche (vedi
  /// `AtomicFile.tempNameFor`). Senza barra iniziale vale a qualunque
  /// profondità; l'asterisco non attraversa le cartelle.
  static const String tempPattern = '.*.tmp-*';

  /// Il contenuto del file: un commento ([header], se non vuoto), lo schema
  /// dei temporanei e le righe [extraLines] dell'app. Le righe di commento
  /// iniziano per `//`.
  static String contentFor({
    String header = '',
    Iterable<String> extraLines = const [],
  }) {
    final lines = <String>[
      for (final h in header.split('\n'))
        if (h.trim().isNotEmpty) '// ${h.trim()}',
      tempPattern,
      for (final raw in extraLines)
        for (final line in raw.split(RegExp(r'\r?\n')))
          if (line.trim().isNotEmpty && line.trim() != tempPattern) line,
    ];
    return '${lines.join('\n')}\n';
  }

  /// Crea `.stignore` in [dir] **solo se manca**: un file che c'è già (magari
  /// scritto a mano, con altre regole) non si tocca mai. Non lancia mai:
  /// una cartella di sola lettura, un disco che sparisce, un permesso negato
  /// non devono impedire di aprire i dati. Restituisce `true` se il file è
  /// stato creato adesso.
  ///
  /// La creazione è "esclusiva": se nel frattempo qualcun altro crea il file
  /// (un altro avvio dell'app, l'utente), vince lui.
  static Future<bool> ensure(
    Directory dir, {
    String header = '',
    Iterable<String> extraLines = const [],
  }) async {
    try {
      final file = File('${dir.path}/$fileName');
      await file.create(exclusive: true);
      await file.writeAsString(
        contentFor(header: header, extraLines: extraLines),
        flush: true,
      );
      return true;
    } on Object {
      return false;
    }
  }
}
