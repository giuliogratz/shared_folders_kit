import 'dart:io';

/// Utilità sui percorsi inseriti dall'utente.
abstract final class PathTools {
  /// Percorso assoluto: espande `~` e rende assoluti i percorsi relativi (che
  /// altrimenti finirebbero nella cartella da cui è stata avviata l'app).
  static String expand(String input, {Map<String, String>? environment}) {
    var p = input.trim();
    final env = environment ?? Platform.environment;
    final home = env['HOME'] ?? env['USERPROFILE'];
    if (home != null &&
        (p == '~' || p.startsWith('~/') || p.startsWith(r'~\'))) {
      p = home + p.substring(1);
    }
    return Directory(p).absolute.path;
  }

  /// Percorso con `/` come separatore, senza `/` finale.
  static String normalize(String path) {
    var s = path.replaceAll(r'\', '/');
    while (s.length > 1 && s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  /// Vero se [inner] coincide con [outer] o sta dentro di essa. Su Windows
  /// le maiuscole non contano ([caseSensitive] permette di forzarlo).
  static bool isInside(String inner, String outer, {bool? caseSensitive}) {
    final sensitive = caseSensitive ?? !Platform.isWindows;
    String norm(String p) {
      final s = normalize(Directory(p).absolute.path);
      return sensitive ? s : s.toLowerCase();
    }

    final a = norm(inner), b = norm(outer);
    return a == b || a.startsWith('$b/');
  }
}
