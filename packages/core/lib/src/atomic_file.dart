import 'dart:io';
import 'dart:math';

/// Rinomina un file (di norma il temporaneo) sul nome definitivo. Esiste solo
/// perché i test possano simulare i guasti: vedi il parametro `renameFile` di
/// [AtomicFile.writeBytes].
typedef AtomicRename = Future<void> Function(File from, String to);

/// Cancella un file temporaneo (parametro `deleteFile`, solo per i test).
typedef AtomicDelete = Future<void> Function(File file);

/// Scrittura atomica: si scrive un file temporaneo nella **stessa cartella**
/// e lo si rinomina. Chi legge nel frattempo (un altro dispositivo, Syncthing a
/// metà sincronizzazione, l'osservatore di cartelle) vede il file vecchio o
/// quello nuovo, mai uno scritto a metà.
///
/// Il nome temporaneo inizia per `.` (`.nota.md.tmp-1a2b3c`): le regole di
/// lettura lo ignorano (vedi `SyncNames.isIgnorable`).
///
/// **Windows.** Rinominare sopra un file che un altro programma tiene aperto
/// (l'antivirus, l'indicizzazione, Syncthing che lo sta leggendo) fallisce con
/// "accesso negato" o "violazione di condivisione", ma di solito per pochi
/// istanti. Per questo la rinomina viene ritentata: [renameAttempts] tentativi
/// in tutto, aspettando [renameWait] × n dopo l'n-esimo fallimento (40, 80,
/// 120, 160 ms con i valori predefiniti: meno di mezzo secondo nel caso
/// peggiore). Se alla fine ancora non riesce, si lancia l'errore **originale**
/// e il file temporaneo viene tolto.
abstract final class AtomicFile {
  static final Random _random = Random();

  /// Tentativi di rinomina (il primo compreso). Un valore minore di 1 vale 1.
  static int renameAttempts = 5;

  /// Attesa base fra un tentativo e il successivo: dopo l'n-esimo fallimento
  /// si aspetta `renameWait * n`.
  static Duration renameWait = const Duration(milliseconds: 40);

  /// Nome del file temporaneo per [name].
  static String tempNameFor(String name) =>
      '.$name.tmp-${_random.nextInt(1 << 32).toRadixString(16)}';

  /// Scrive [bytes] in [target] (la cartella deve esistere). Con [modified]
  /// imposta la data di modifica prima della rinomina, così il file non
  /// compare mai con una data diversa da quella voluta.
  ///
  /// [attempts] e [wait] cambiano per questa chiamata i valori predefiniti
  /// ([renameAttempts], [renameWait]). [renameFile] e [deleteFile] sostituiscono
  /// la rinomina e la cancellazione del temporaneo: servono solo ai test, per
  /// simulare un file bloccato.
  static Future<void> writeBytes(
    File target,
    List<int> bytes, {
    DateTime? modified,
    int? attempts,
    Duration? wait,
    AtomicRename? renameFile,
    AtomicDelete? deleteFile,
  }) {
    return _write(
      target,
      (tmp) async {
        await tmp.writeAsBytes(bytes, flush: true);
        if (modified != null) await tmp.setLastModified(modified);
      },
      attempts: attempts,
      wait: wait,
      renameFile: renameFile,
      deleteFile: deleteFile,
    );
  }

  /// Come [writeBytes], per un testo UTF-8.
  static Future<void> writeString(
    File target,
    String content, {
    int? attempts,
    Duration? wait,
    AtomicRename? renameFile,
    AtomicDelete? deleteFile,
  }) {
    return _write(
      target,
      (tmp) => tmp.writeAsString(content, flush: true),
      attempts: attempts,
      wait: wait,
      renameFile: renameFile,
      deleteFile: deleteFile,
    );
  }

  static Future<void> _write(
    File target,
    Future<void> Function(File tmp) fill, {
    int? attempts,
    Duration? wait,
    AtomicRename? renameFile,
    AtomicDelete? deleteFile,
  }) async {
    final name = target.uri.pathSegments.last;
    final tmp = File('${target.parent.path}/${tempNameFor(name)}');
    try {
      await fill(tmp);
      await _renameWithRetry(
        tmp,
        target.path,
        attempts ?? renameAttempts,
        wait ?? renameWait,
        renameFile ?? (from, to) => from.rename(to),
      );
    } on Object {
      await _discard(tmp, deleteFile ?? (f) => f.delete());
      rethrow; // sempre l'errore originale, mai quello della pulizia
    }
  }

  static Future<void> _renameWithRetry(
    File tmp,
    String to,
    int attempts,
    Duration wait,
    AtomicRename rename,
  ) async {
    final max = attempts < 1 ? 1 : attempts;
    for (var n = 1;; n++) {
      try {
        await rename(tmp, to);
        return;
      } on FileSystemException {
        if (n >= max) rethrow;
      }
      await Future<void>.delayed(wait * n);
    }
  }

  /// Toglie il temporaneo **senza mai lanciare**: se la cancellazione fallisce
  /// (file ancora bloccato, disco scollegato) non deve nascondere l'errore che
  /// ha causato la pulizia. Un temporaneo rimasto è innocuo: il suo nome lo fa
  /// ignorare, e `SyncNames` lo riconosce.
  static Future<void> _discard(File tmp, AtomicDelete delete) async {
    try {
      if (await tmp.exists()) await delete(tmp);
    } on Object {
      // best effort
    }
  }
}
