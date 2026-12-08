import 'dart:io';
import 'dart:math';

/// Scrittura atomica: si scrive un file temporaneo nella **stessa cartella**
/// e lo si rinomina. Chi legge nel frattempo (un altro dispositivo, Syncthing a
/// metà sincronizzazione, l'osservatore di cartelle) vede il file vecchio o
/// quello nuovo, mai uno scritto a metà.
///
/// Il nome temporaneo inizia per `.` (`.nota.md.tmp-1a2b3c`): le regole di
/// lettura lo ignorano (vedi `SyncNames.isIgnorable`).
abstract final class AtomicFile {
  static final Random _random = Random();

  /// Nome del file temporaneo per [name].
  static String tempNameFor(String name) =>
      '.$name.tmp-${_random.nextInt(1 << 32).toRadixString(16)}';

  /// Scrive [bytes] in [target] (la cartella deve esistere). Con [modified]
  /// imposta la data di modifica prima della rinomina, così il file non
  /// compare mai con una data diversa da quella voluta.
  static Future<void> writeBytes(
    File target,
    List<int> bytes, {
    DateTime? modified,
  }) async {
    final name = target.uri.pathSegments.last;
    final tmp = File('${target.parent.path}/${tempNameFor(name)}');
    try {
      await tmp.writeAsBytes(bytes, flush: true);
      if (modified != null) await tmp.setLastModified(modified);
      await tmp.rename(target.path);
    } on Object {
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
  }

  /// Come [writeBytes], per un testo UTF-8.
  static Future<void> writeString(File target, String content) async {
    final name = target.uri.pathSegments.last;
    final tmp = File('${target.parent.path}/${tempNameFor(name)}');
    try {
      await tmp.writeAsString(content, flush: true);
      await tmp.rename(target.path);
    } on Object {
      if (await tmp.exists()) await tmp.delete();
      rethrow;
    }
  }
}
