import 'dart:io';

/// Stato di una cartella dati.
enum FolderStatus {
  /// Utilizzabile (esistente e con dati, oppure nuova).
  ok,

  /// Non esiste.
  missing,

  /// Esiste ma non contiene più i dati: era già stata usata, ora è vuota.
  lostData,

  /// Non si riesce a leggerla (permessi, disco non pronto...).
  unreadable,
}

/// Esito di [FolderProbe.check].
final class FolderProbe {
  const FolderProbe(this.status, [this.detail]);

  final FolderStatus status;

  /// Per [FolderStatus.unreadable]: il motivo, come lo riferisce il sistema.
  final String? detail;

  bool get isOk => status == FolderStatus.ok;

  /// Controlla la cartella [path] **prima di leggerla**.
  ///
  /// La regola esiste perché una cartella sparita non deve mai sembrare una
  /// cartella vuota: se un disco non è montato o Syncthing ha svuotato la
  /// cartella, ripartire da zero scrive file nel posto sbagliato e poi i
  /// backup buoni vengono ruotati via da backup vuoti.
  ///
  /// * Una cartella nuova (mai usata, [seen] falso) è valida anche vuota.
  /// * Una già usata ([seen] vero) che ora è assente o vuota **no**.
  /// * Con [explicit] (l'utente ha appena scelto il percorso) una cartella che
  ///   non esiste è una cartella da creare; senza (avvio, controlli periodici)
  ///   il percorso era già stato scelto, quindi se non c'è più è sparita.
  ///
  /// [markers] sono percorsi relativi (file o cartelle) la cui presenza
  /// dimostra che la cartella è inizializzata: la sottocartella dei dati, il
  /// file delle impostazioni, un file segnaposto che l'app scrive per prima.
  static Future<FolderProbe> check(
    String path, {
    required Iterable<String> markers,
    bool seen = false,
    bool explicit = false,
  }) async {
    try {
      if (!await Directory(path).exists()) {
        return explicit && !seen
            ? const FolderProbe(FolderStatus.ok)
            : const FolderProbe(FolderStatus.missing);
      }
      // un elenco (anche solo del primo elemento) fallisce se non si hanno i
      // permessi: meglio scoprirlo qui che credere la cartella vuota
      await Directory(path).list().isEmpty;
      for (final m in markers) {
        final type = await FileSystemEntity.type('$path/$m');
        if (type != FileSystemEntityType.notFound) {
          return const FolderProbe(FolderStatus.ok);
        }
      }
      return seen
          ? const FolderProbe(FolderStatus.lostData)
          : const FolderProbe(FolderStatus.ok);
    } on FileSystemException catch (e) {
      return FolderProbe(
        FolderStatus.unreadable,
        e.osError?.message ?? e.message,
      );
    }
  }
}
