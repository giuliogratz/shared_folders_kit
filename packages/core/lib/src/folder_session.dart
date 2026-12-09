import 'dart:async';
import 'dart:io';

import 'backup.dart';
import 'data_layout.dart';
import 'device_dirs.dart';
import 'folder_prefs.dart';
import 'folder_probe.dart';
import 'folder_signature.dart';
import 'folder_watcher.dart';
import 'messages.dart';
import 'path_tools.dart';
import 'stignore.dart';

/// Come l'app legge i suoi dati dalla cartella.
///
/// Si legge **e si restituisce una funzione che applica** il risultato: la
/// sessione la esegue solo se nel frattempo non è partita una lettura più
/// recente. Così una lettura lenta, iniziata prima di un salvataggio, non può
/// finire dopo quella che lo include e cancellarlo dalla vista.
///
/// ```dart
/// read: (dir) async {
///   final data = await store.loadAll();   // lento: nessuno stato toccato
///   return () => this.data = data;        // veloce: applica
/// },
/// ```
typedef FolderReader = Future<void Function()> Function(Directory dir);

/// Non si può fare un backup o un ripristino: la cartella non è disponibile.
final class FolderUnavailableException implements Exception {
  const FolderUnavailableException();

  @override
  String toString() => 'La cartella dei dati non è disponibile';
}

/// La cartella dei dati di un'app, **con tutte le regole del PLAYBOOK**: la
/// apre solo dopo averla controllata, passa allo stato "non raggiungibile"
/// invece di trattare una cartella sparita come vuota, rilegge quando
/// qualcuno la modifica (osservatore + impronta ogni pochi secondi), fa i
/// backup automatici e i ripristini.
///
/// È puro Dart e non sa nulla dell'interfaccia: l'app (o `SharedFolderController`
/// nel pacchetto Flutter) ascolta [onChanged] e legge lo stato. Il codice
/// viene da `AppController` di Stuff, dov'è stato usato ogni giorno su Android,
/// Linux e Windows.
///
/// **Cosa decide l'app**: come leggere i dati ([read]), che cosa vuol dire
/// "ha dei dati" ([hasData]: una cartella senza dati non si salva mai nei
/// backup), la procedura iniziale e tutto ciò che è dominio.
class FolderSession {
  FolderSession({
    required this.prefs,
    required this.layout,
    required this.backups,
    required this.dirs,
    required this.read,
    required this.hasData,
    required this.markerFile,
    this.markers = const [],
    this.messages = const FolderMessages(),
    this.androidRoot,
    this.ensureLayout,
    this.stignoreLines,
    this.onChanged,
    this.onCleared,
    this.pollInterval = const Duration(seconds: 5),
    this.tickInterval = const Duration(minutes: 1),
    this.autoBackupMinAge = const Duration(hours: 20),
    this.autoBackupCheckEvery = const Duration(hours: 1),
    this.watcherFactory,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final FolderPrefs prefs;
  final DataLayout layout;
  final BackupService backups;
  final DeviceDirs dirs;
  final FolderReader read;

  /// L'app ha dati propri? (Dopo l'ultima lettura.) Con `false` non si fanno
  /// backup, perché un backup vuoto, con la rotazione, spingerebbe fuori i
  /// buoni.
  final bool Function() hasData;

  /// File segnaposto scritto per primo nella cartella (`.stuff`): dimostra,
  /// con i [markers], che la cartella è inizializzata.
  final String markerFile;

  /// Altri percorsi la cui presenza dimostra che la cartella è inizializzata
  /// (la sottocartella dei dati, il file delle impostazioni).
  final List<String> markers;
  final FolderMessages messages;

  /// Radice della memoria del telefono (dal ponte Android); `null` altrove.
  final Future<String?> Function()? androidRoot;

  /// Crea le sottocartelle all'apertura. Se manca, si creano tutte quelle del
  /// [layout].
  final Future<void> Function(Directory root)? ensureLayout;

  /// Righe da mettere in `.stignore` (oltre a quella dei file temporanei,
  /// che c'è sempre). Con `null`, il valore predefinito, la sessione **non
  /// tocca** `.stignore`; con una lista (anche vuota) lo crea all'apertura
  /// della cartella se non c'è, e non lo sovrascrive mai. Vedi `StIgnore`.
  final List<String>? stignoreLines;

  /// Chiamato a ogni cambiamento di stato.
  void Function()? onChanged;

  /// Chiamato quando la cartella diventa non raggiungibile: l'app svuota i
  /// dati che teneva in memoria.
  void Function()? onCleared;

  final Duration pollInterval;
  final Duration tickInterval;
  final Duration autoBackupMinAge;
  final Duration autoBackupCheckEvery;

  /// Crea l'osservatore di cartelle. Serve solo ai test, per simularne i
  /// guasti; di norma si lascia `null` (un `FolderWatcher` normale).
  final FolderWatcher Function(Directory root, DataLayout layout)?
      watcherFactory;
  final DateTime Function() _clock;

  // ---- stato --------------------------------------------------------------

  /// Si sta aprendo la cartella.
  bool loading = true;

  /// Ultimo errore (di lettura, o nello scegliere la cartella).
  String? error;

  /// Se non `null`, la cartella non è raggiungibile (partizione non montata,
  /// disco scollegato, cartella spostata, cartella svuotata): il testo dice
  /// perché. In questo stato non si legge, non si scrive e non si osserva
  /// niente.
  String? unreachableReason;
  bool get unreachable => unreachableReason != null;

  bool get hasDataDir => prefs.dataDir != null;
  String? get dataDir => prefs.dataDir;
  bool get autoBackup => prefs.autoBackup;

  /// La cartella dei backup è quella predefinita del dispositivo?
  bool get backupDirIsDefault => prefs.backupDir == null;

  /// Gli eventi del sistema arrivano (l'osservatore è attivo e in salute).
  /// Quando è `false` non si perde niente: il controllo periodico vede
  /// comunque ogni modifica, solo con qualche secondo di ritardo; e prova a
  /// riavviare l'osservatore a ogni giro.
  bool get isWatching => _watcher != null && !_watcher!.failed;

  Directory? _open; // la cartella aperta (null se chiusa o non raggiungibile)
  FolderWatcher? _watcher;
  StreamSubscription<Set<String>>? _sub;
  Timer? _tick;
  Timer? _poll;
  String _signature = '';
  bool _polling = false;
  bool _disposed = false;
  int _gen = 0;
  DateTime? _lastBackupCheck;
  bool _backingUp = false;

  void _notify() {
    if (!_disposed) onChanged?.call();
  }

  // ---- avvio e chiusura ---------------------------------------------------

  /// Apre la cartella scelta (se c'è) e avvia i controlli periodici.
  Future<void> start() async {
    if (hasDataDir) {
      try {
        await _openDir(prefs.dataDir!);
      } on Object catch (e) {
        // per esempio permessi negati nel creare la cartella
        await _close();
        _enterUnreachable(messages.cannotUse(e));
      }
    } else {
      loading = false;
    }
    _tick = Timer.periodic(tickInterval, (_) => unawaited(autoBackupIfDue()));
    unawaited(autoBackupIfDue());
    // Rete di sicurezza: l'osservatore di cartelle del sistema operativo non
    // vede le modifiche fatte da altri sistemi (partizioni condivise, FUSE,
    // cartelle di rete) né sempre quelle di Syncthing. Si confronta l'impronta
    // dei file (nome, data, dimensione).
    _poll = Timer.periodic(pollInterval, (_) => unawaited(_checkChanges()));
    _notify();
  }

  Future<void> dispose() async {
    _disposed = true;
    _tick?.cancel();
    _poll?.cancel();
    await _close();
  }

  Future<void> _close() async {
    await _sub?.cancel();
    await _watcher?.stop();
    _sub = null;
    _watcher = null;
  }

  // ---- scelta e controllo della cartella ---------------------------------

  /// Il motivo per cui la cartella non si può usare, o `null` se va bene
  /// (vedi `FolderProbe.check`).
  Future<String?> _probe(String path, {bool explicit = false}) async {
    final r = await FolderProbe.check(
      path,
      markers: [markerFile, ...markers],
      seen: prefs.dataDirsSeen.contains(path),
      explicit: explicit,
    );
    return r.isOk ? null : messages.describe(r);
  }

  /// Sceglie (e crea, se serve) la cartella dei dati. Restituisce `false` se
  /// non è utilizzabile: in quel caso resta in uso la cartella precedente e
  /// [error] dice perché.
  Future<bool> chooseDataDir(String input) async {
    final path = PathTools.expand(input);
    final badName = await PathTools.firstInvalidNewSegment(path);
    if (badName != null) {
      error = messages.invalidFolderName(badName);
      _notify();
      return false;
    }
    // una cartella già usata e ora sparita non va ricreata da zero
    final problem = await _probe(path, explicit: true);
    if (problem != null) {
      error = messages.notReachable(problem);
      _notify();
      return false;
    }
    final previous = prefs.dataDir;
    loading = true;
    error = null;
    _notify();
    try {
      await Directory(path).create(recursive: true);
      prefs.dataDir = path;
      await prefs.save();
      await _openDir(path);
      return true;
    } on Object catch (e) {
      error = messages.cannotUse(e);
      prefs.dataDir = previous;
      try {
        await prefs.save();
      } on Object {
        // resta l'errore sopra
      }
      await _close();
      _open = null;
      if (previous != null) {
        try {
          await _openDir(previous);
        } on Object {
          // resta l'errore sopra
        }
      }
      loading = false;
      _notify();
      return false;
    }
  }

  void _enterUnreachable(String reason) {
    _open = null;
    _signature = '';
    unreachableReason = reason;
    error = null;
    loading = false;
    onCleared?.call();
    _notify();
  }

  /// Verifica che la cartella sia ancora lì; altrimenti passa allo stato
  /// "non raggiungibile". Va chiamata prima di ogni lettura: una cartella
  /// sparita non deve mai sembrare una cartella vuota.
  Future<bool> _verifyReachable() async {
    final path = prefs.dataDir;
    if (path == null) return true;
    final problem = await _probe(path);
    if (problem == null) return true;
    await _close();
    _enterUnreachable(problem);
    return false;
  }

  /// Apre la cartella. Con [trust] la si considera valida anche se vuota
  /// (scelta esplicita dell'utente: "usa come cartella nuova").
  Future<void> _openDir(String path, {bool trust = false}) async {
    await _close();
    if (!trust) {
      final problem = await _probe(path);
      if (problem != null) {
        _enterUnreachable(problem);
        return;
      }
    }
    final dir = Directory(path);
    // se non si riesce a creare la struttura (permessi) si lancia, con lo
    // stato di prima intatto: chi chiama decide che cosa mostrare
    await _ensureLayout(dir);
    final ignoreLines = stignoreLines;
    if (ignoreLines != null) {
      await StIgnore.ensure(
        dir,
        header: messages.stignoreHeader,
        extraLines: ignoreLines,
      );
    }
    unreachableReason = null;
    _open = dir;
    try {
      final marker = File('$path/$markerFile');
      if (!await marker.exists()) {
        await marker.writeAsString(messages.markerText);
      }
    } on FileSystemException {
      // non essenziale
    }
    if (prefs.dataDirsSeen.add(path)) await prefs.save();
    await _reload();
    // la cartella può essere sparita durante la lettura: nessun osservatore
    if (unreachable) return;
    if (!_startWatcher(dir)) {
      // L'osservatore non parte: o la cartella è sparita proprio ora, o il
      // sistema non ha più risorse per osservare. Nel primo caso si passa a
      // "non raggiungibile"; nel secondo si va avanti con il solo controllo
      // periodico, che basta (vedi isWatching).
      final problem = await _probe(path);
      if (problem != null) {
        _enterUnreachable(problem);
        return;
      }
    }
    loading = false;
    _notify();
  }

  /// Avvia l'osservatore delle modifiche. **Non lancia mai**: restituisce
  /// `false` se non è partito (e allora non resta niente di avviato).
  bool _startWatcher(Directory dir) {
    final w = watcherFactory?.call(dir, layout) ?? FolderWatcher(dir, layout);
    try {
      w.start();
    } on Object {
      unawaited(w.stop());
      return false;
    }
    _watcher = w;
    _sub = w.changes.listen(
      (_) async {
        await _reload();
        _notify();
      },
      // senza questo, un errore del sistema sarebbe un'eccezione non gestita
      onError: (Object _) => _onWatcherFailed(w),
    );
    return true;
  }

  /// Il sistema ha interrotto l'osservazione (cartella cancellata o spostata,
  /// disco scollegato, risorse esaurite). Si butta l'osservatore e si guarda
  /// subito com'è la cartella: se non c'è più diventa "non raggiungibile"; se
  /// c'è, lo stesso controllo la rilegge se serve e riavvia l'osservatore.
  void _onWatcherFailed(FolderWatcher w) {
    if (_disposed || !identical(w, _watcher)) return;
    final sub = _sub;
    _sub = null;
    _watcher = null;
    unawaited(() async {
      await sub?.cancel();
      await w.stop();
    }());
    unawaited(_checkChanges());
  }

  Future<void> _ensureLayout(Directory root) async {
    final custom = ensureLayout;
    if (custom != null) return custom(root);
    for (final d in layout.directories) {
      if (d.isNotEmpty)
        await Directory('${root.path}/$d').create(recursive: true);
    }
  }

  /// Riprova ad aprire la cartella (dopo averla montata, per esempio).
  /// Restituisce `true` se ora è raggiungibile.
  Future<bool> retryOpen() async {
    final path = prefs.dataDir;
    if (path == null) return false;
    try {
      await _openDir(path);
    } on Object catch (e) {
      await _close();
      _enterUnreachable(messages.cannotUse(e));
    }
    return !unreachable;
  }

  /// Usa la cartella attuale come cartella nuova, anche se vuota (crea la
  /// struttura). L'app, vedendo che non ha dati, parte con la sua procedura
  /// iniziale.
  Future<void> useAsNewFolder() async {
    final path = prefs.dataDir;
    if (path == null) return;
    loading = true;
    _notify();
    try {
      await Directory(path).create(recursive: true);
      await _openDir(path, trust: true);
    } on Object catch (e) {
      _enterUnreachable(messages.cannotCreate(e));
    }
  }

  // ---- lettura e controllo periodico -------------------------------------

  /// Forza una nuova lettura della cartella.
  Future<void> reloadNow() async {
    await _reload();
    _notify();
  }

  /// Prima la firma, poi la lettura: se qualcosa cambia nel frattempo, il
  /// giro successivo se ne accorge. Se parte un'altra lettura mentre una è in
  /// corso (il controllo periodico mentre si salva), vale la più recente.
  Future<void> _reload() async {
    final dir = _open;
    if (dir == null) return;
    if (!await _verifyReachable()) return;
    final gen = ++_gen;
    try {
      final signature = await FolderSignature.of(dir, layout);
      final apply = await read(dir);
      if (gen != _gen) return;
      _signature = signature;
      apply();
      error = null;
    } on Object catch (e) {
      error = messages.readError(e);
    }
  }

  Future<void> _checkChanges() async {
    if (_polling || loading || _disposed) return;
    final path = prefs.dataDir;
    if (path == null) return;
    _polling = true;
    try {
      if (unreachable) {
        // appena la cartella torna (partizione montata) si riparte da soli
        if (await _probe(path) == null) {
          try {
            await _openDir(path);
          } on Object catch (e) {
            await _close();
            final reason = messages.cannotUse(e);
            // lo stesso guasto a ogni giro non deve riaccendere l'interfaccia
            if (unreachableReason != reason) _enterUnreachable(reason);
          }
        }
        return;
      }
      final dir = _open;
      if (dir == null) return;
      if (!await _verifyReachable()) return;
      // osservatore caduto o mai partito: si riprova, ma prima si è
      // controllato che la cartella ci sia (partire la creerebbe)
      if (_watcher == null) _startWatcher(dir);
      final sig = await FolderSignature.of(dir, layout);
      if (sig != _signature) {
        await _reload();
        _notify();
      }
    } on Object {
      // ignora: si riprova al prossimo giro
    } finally {
      _polling = false;
    }
  }

  // ---- backup -------------------------------------------------------------

  /// Cartella dei backup in uso.
  Future<String> backupDir() async =>
      prefs.backupDir ??
      dirs.defaultBackupDir(androidRoot: await androidRoot?.call());

  Future<void> setAutoBackup(bool on) async {
    prefs.autoBackup = on;
    await prefs.save();
    _notify();
    if (on) {
      _lastBackupCheck = null;
      unawaited(autoBackupIfDue());
    }
  }

  /// Cambia la cartella dei backup (vuoto = quella predefinita). Restituisce
  /// un messaggio d'errore, o `null` se va bene. I backup già fatti restano
  /// dove sono.
  Future<String?> setBackupDir(String input) async {
    final text = input.trim();
    final path = text.isEmpty ? null : PathTools.expand(text);
    final target =
        path ?? dirs.defaultBackupDir(androidRoot: await androidRoot?.call());
    if (path != null) {
      final badName = await PathTools.firstInvalidNewSegment(path);
      if (badName != null) return messages.invalidFolderName(badName);
    }
    final data = dataDir;
    if (data != null &&
        (PathTools.isInside(target, data) ||
            PathTools.isInside(data, target))) {
      return messages.backupDirInside;
    }
    try {
      await Directory(target).create(recursive: true);
    } on Object catch (e) {
      return messages.cannotUseBackupDir(e);
    }
    prefs.backupDir = path;
    await prefs.save();
    _notify();
    return null;
  }

  /// Backup presenti, dal più recente.
  Future<List<BackupInfo>> listBackups() async =>
      backups.list(Directory(await backupDir()));

  /// Fa subito un backup (anche se nulla è cambiato). Lancia
  /// [FolderUnavailableException] se la cartella non è disponibile e
  /// `NothingToBackupException` se l'app non ha ancora dati.
  Future<File> backupNow() async {
    final dir = _open;
    if (dir == null || unreachable) throw const FolderUnavailableException();
    if (!hasData()) throw const NothingToBackupException();
    _backingUp = true;
    try {
      return await backups.create(
        dataDir: dir,
        backupsDir: Directory(await backupDir()),
      );
    } finally {
      _backingUp = false;
    }
  }

  /// Ripristina [b] nella cartella dei dati. Prima fa un backup dello stato
  /// attuale (se c'è qualcosa), così anche il ripristino si può annullare. I
  /// file dell'archivio sostituiscono quelli attuali; quelli che l'archivio
  /// non contiene restano.
  Future<RestoreResult> restoreBackup(BackupInfo b) async {
    final dir = _open;
    if (dir == null || unreachable) throw const FolderUnavailableException();
    // un file sbagliato si scopre prima di toccare qualcosa
    await _checkRestorable(b);
    // in una cartella vuota non c'è nulla da proteggere
    if (hasData()) await backupNow();
    final result = await backups.restore(b.file, dir);
    await _reload();
    _notify();
    return result;
  }

  /// Lancia `FormatException` se [b] non è uno ZIP leggibile e
  /// [NothingToRestoreException] se non contiene documenti dell'app.
  Future<void> _checkRestorable(BackupInfo b) async {
    if (await backups.countRestorable(b.file) == 0) {
      throw const NothingToRestoreException();
    }
  }

  /// Dalla pagina "cartella non raggiungibile": crea la cartella (se non c'è)
  /// e ci ripristina un backup. Niente backup di sicurezza: non c'è nulla da
  /// proteggere.
  Future<RestoreResult> restoreIntoNewFolder(BackupInfo b) async {
    final path = prefs.dataDir;
    if (path == null) throw StateError('Nessuna cartella dei dati scelta');
    await _checkRestorable(b);
    await Directory(path).create(recursive: true);
    final result = await backups.restore(b.file, Directory(path));
    loading = true;
    _notify();
    try {
      await _openDir(path, trust: true);
    } on Object catch (e) {
      _enterUnreachable(messages.cannotOpen(e));
    }
    return result;
  }

  /// Backup automatico: al massimo uno ogni [autoBackupMinAge] (20 ore), e
  /// solo se i dati sono cambiati dall'ultimo. Si controlla all'avvio e poi
  /// ogni [autoBackupCheckEvery] (un'ora). Non lancia mai: un backup
  /// automatico non deve disturbare, si riprova al giro dopo.
  Future<void> autoBackupIfDue() async {
    if (!prefs.autoBackup || _backingUp || loading || _disposed) return;
    final dir = _open;
    if (dir == null || unreachable || !hasData()) return;
    final now = _clock();
    final last = _lastBackupCheck;
    if (last != null && now.difference(last) < autoBackupCheckEvery) return;
    _lastBackupCheck = now;
    _backingUp = true;
    try {
      final backupsDir = Directory(await backupDir());
      final all = await backups.list(backupsDir);
      if (all.isNotEmpty &&
          now.difference(all.first.createdAt) < autoBackupMinAge) {
        return;
      }
      await backups.createIfChanged(dataDir: dir, backupsDir: backupsDir);
    } on Object {
      // si riprova fra un'ora
    } finally {
      _backingUp = false;
    }
  }
}
