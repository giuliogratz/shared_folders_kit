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

  /// Percorso con `/` come separatore, senza `/` finale. Toglie anche il
  /// prefisso "a percorso lungo" di Windows: `\\?\C:\Dati` diventa `C:/Dati` e
  /// `\\?\UNC\server\cond` diventa `//server/cond`, così due scritture dello
  /// stesso percorso si confrontano uguali.
  static String normalize(String path) {
    var s = path.replaceAll(r'\', '/');
    if (s.startsWith('//?/') || s.startsWith('//./')) {
      final rest = s.substring(4);
      s = rest.length >= 4 && rest.substring(0, 4).toUpperCase() == 'UNC/'
          ? '//${rest.substring(4)}'
          : rest;
    }
    while (s.length > 1 && s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  /// Vero se [inner] coincide con [outer] o sta dentro di essa. Su Windows
  /// le maiuscole non contano ([caseSensitive] permette di forzarlo).
  ///
  /// Si confrontano **due volte** i percorsi: come scritti (normalizzati) e,
  /// per quanto esistono, come sono davvero sul disco, cioè con i collegamenti
  /// simbolici (e le giunzioni di Windows) risolti. Basta che uno dei due
  /// confronti dica "dentro" perché lo sia: una cartella dei backup che è un
  /// collegamento verso la cartella dei dati sarebbe sincronizzata come ogni
  /// altra cosa, e non deve passare. Se il percorso non esiste ancora si
  /// risolve la parte che esiste e si accoda il resto; se non si riesce a
  /// risolvere niente (permessi, disco assente) vale il solo confronto sul
  /// testo, come prima.
  ///
  /// Su Windows il confronto sul disco evita anche di essere ingannati dai
  /// nomi corti 8.3 (`PROGRA~1`) e dal prefisso `\\?\`: non si è potuto
  /// provare qui, vedi il README.
  static bool isInside(String inner, String outer, {bool? caseSensitive}) {
    final sensitive = caseSensitive ?? !Platform.isWindows;
    String fold(String s) => sensitive ? s : s.toLowerCase();
    bool within(String a, String b) => a == b || a.startsWith('$b/');

    // il prefisso `\\?\` si toglie prima di rendere assoluto il percorso
    String text(String p) => normalize(Directory(normalize(p)).absolute.path);
    final a = fold(text(inner));
    final b = fold(text(outer));
    if (within(a, b)) return true;

    final ra = _realPath(inner), rb = _realPath(outer);
    if (ra == null || rb == null) return false;
    return within(fold(ra), fold(rb));
  }

  /// Il percorso con i collegamenti risolti, o `null` se non si può. Se il
  /// percorso (o la sua coda) non esiste, risolve il primo antenato che
  /// esiste e vi accoda i nomi restanti.
  static String? _realPath(String path) {
    try {
      var current = Directory(path).absolute;
      final tail = <String>[];
      while (true) {
        if (FileSystemEntity.typeSync(current.path) !=
            FileSystemEntityType.notFound) {
          final resolved = normalize(current.resolveSymbolicLinksSync());
          return tail.isEmpty
              ? resolved
              : '$resolved/${tail.reversed.join('/')}';
        }
        final parent = current.parent;
        if (parent.path == current.path) return null;
        final name = normalize(current.path).split('/').last;
        if (name != '.' && name != '..' && name.isNotEmpty) tail.add(name);
        current = parent;
      }
    } on Object {
      return null;
    }
  }

  // ---- nomi di cartella -------------------------------------------------------

  /// Nomi che Windows riserva ai dispositivi (anche con un'estensione:
  /// `NUL.txt`). I numeri in apice (`COM¹`) sono riservati dalle versioni
  /// recenti.
  static final RegExp _reserved = RegExp(
    r'^(CON|PRN|AUX|NUL|(COM|LPT)[1-9\u00B9\u00B2\u00B3])$',
    caseSensitive: false,
  );

  static final RegExp _forbidden = RegExp(r'[\\/:*?"<>|\u0000-\u001F\u007F]');

  /// Il nome di una cartella (un solo elemento, non un percorso) è
  /// accettabile **su tutte le piattaforme**?
  ///
  /// Le cartelle sincronizzate passano da Linux, Android e Windows: un nome
  /// valido su Linux ma non su Windows (`Dati: nuovi`, `Prova.`, `CON`)
  /// bloccherebbe la sincronizzazione sull'altro lato. Per questo le regole
  /// sono le più severe fra i sistemi e sono le stesse ovunque:
  ///
  /// * non vuoto (neanche dopo `trim`), e non `.` né `..`;
  /// * nessuno fra `\ / : * ? " < > |` e nessun carattere di controllo;
  /// * non finisce con `.` o con uno spazio (Windows li toglierebbe);
  /// * non è un nome riservato di Windows (`CON`, `PRN`, `AUX`, `NUL`,
  ///   `COM1`–`COM9`, `LPT1`–`LPT9`), con o senza estensione e in qualunque
  ///   combinazione di maiuscole.
  ///
  /// Il testo si valuta com'è: chi lo legge da un campo di testo lo passa
  /// prima da `trim()`.
  static bool isValidFolderName(String name) {
    if (name.trim().isEmpty) return false;
    if (name == '.' || name == '..') return false;
    if (_forbidden.hasMatch(name)) return false;
    if (name.endsWith('.') || name.endsWith(' ')) return false;
    // la parte prima del primo punto (e senza spazi finali: "CON .txt")
    final stem = name.split('.').first.trimRight();
    return !_reserved.hasMatch(stem);
  }

  /// Per un percorso scritto dall'utente: il primo elemento **che non esiste
  /// ancora** e il cui nome non è valido ([isValidFolderName]), oppure `null`
  /// se va tutto bene. Gli elementi che esistono già non si giudicano (la
  /// cartella degli utenti, un disco, un nome strano ma già creato); la
  /// radice (`/`, `C:\`, `\\server\condivisione`) e gli elementi `.` e `..`
  /// nemmeno.
  ///
  /// Serve a rifiutare `D:\Dati: nuovi` **prima** di crearlo, con un
  /// messaggio chiaro invece dell'errore del sistema (o, peggio, di un nome
  /// che sul disco di questo dispositivo funziona e su un altro no).
  static Future<String?> firstInvalidNewSegment(String path) async {
    final text = normalize(path);
    final segments = text.split('/');
    var root = 0;
    if (segments.length >= 2 && RegExp(r'^[A-Za-z]:$').hasMatch(segments[0])) {
      root = 1; // C:
    } else if (text.startsWith('//') && segments.length >= 4) {
      root = 4; // '', '', server, condivisione
    }
    while (root < segments.length && segments[root].isEmpty) {
      root++;
    }
    for (var i = root; i < segments.length; i++) {
      final name = segments[i];
      if (name == '.' || name == '..' || name.isEmpty) continue;
      final prefix = segments.sublist(0, i + 1).join('/');
      if (await FileSystemEntity.type(prefix) !=
          FileSystemEntityType.notFound) {
        continue; // esiste già
      }
      // da qui in poi sono tutti nuovi: si giudicano uno per uno
      for (var j = i; j < segments.length; j++) {
        final n = segments[j];
        if (n == '.' || n == '..' || n.isEmpty) continue;
        if (!isValidFolderName(n)) return n;
      }
      return null;
    }
    return null;
  }
}
