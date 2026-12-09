import 'dart:async';
import 'dart:io';

import 'data_layout.dart';
import 'sync_names.dart';

/// Osserva la cartella dati e segnala quali file sono cambiati (da Syncthing,
/// da un editor, o dall'app stessa).
///
/// Le modifiche vengono raggruppate: dopo l'ultimo evento si aspetta
/// [debounce] e si emette **un solo insieme** di percorsi relativi
/// (`elementi/x.md`).
///
/// * File nascosti, temporanei (le scritture atomiche passano da un file
///   `.xxx.tmp-...`) e non pertinenti al [layout] vengono ignorati; i file di
///   conflitto di Syncthing vengono segnalati.
/// * Le scritture fatte dall'app stessa generano eventi anch'esse: ricaricare
///   un file già aggiornato è innocuo se si confrontano data e dimensione.
/// * L'osservazione di cartelle dipende dal sistema (inotify su Linux e
///   Android, ReadDirectoryChangesW su Windows) e può perdere eventi, per
///   esempio se il sistema sospende l'app. Conviene sempre fare un
///   aggiornamento completo all'avvio e quando l'app torna in primo piano,
///   e un controllo periodico con `FolderSignature`.
/// * Se il sistema smette di osservare (la cartella è stata cancellata o
///   spostata, risorse esaurite) lo si viene a sapere dal flusso [changes],
///   che emette un **errore**: chi ascolta deve gestirlo (`onError`), altrimenti
///   finisce fra le eccezioni non gestite. [failed] resta vero finché non si
///   riparte con un nuovo osservatore.
///
/// La classe è `base` perché i test possano sostituirla con una finta (vedi
/// `FolderSession.watcherFactory`).
base class FolderWatcher {
  FolderWatcher(
    this.root,
    this.layout, {
    this.debounce = const Duration(milliseconds: 400),
  });

  final Directory root;
  final DataLayout layout;
  final Duration debounce;

  final StreamController<Set<String>> _controller =
      StreamController<Set<String>>.broadcast();
  final Set<String> _pending = {};
  final List<StreamSubscription<FileSystemEvent>> _subscriptions = [];
  Timer? _timer;
  bool _failed = false;
  bool _stopped = false;

  /// Gruppi di percorsi relativi cambiati.
  Stream<Set<String>> get changes => _controller.stream;

  bool get isRunning => _subscriptions.isNotEmpty;

  /// Il sistema ha segnalato un errore o ha chiuso l'osservazione di una
  /// cartella: il flusso [changes] ha emesso un errore e non ci si può più
  /// fidare degli eventi. L'osservatore va sostituito con uno nuovo.
  bool get failed => _failed;

  /// Inizia a osservare la radice e ciascuna cartella del layout (le crea se
  /// mancano). Si osserva ogni cartella separatamente, senza l'opzione
  /// "ricorsiva" del sistema, che non è affidabile su tutte le piattaforme.
  ///
  /// Può lanciare `FileSystemException` (cartella che non si riesce a creare,
  /// limite di osservazioni del sistema): in quel caso **non resta niente di
  /// avviato** a metà, e si può riprovare.
  void start() {
    if (_subscriptions.isNotEmpty) return;
    _failed = false;
    final dirs = <Directory>[
      root,
      for (final d in layout.directories)
        if (d.isNotEmpty) Directory('${root.path}/$d'),
    ];
    try {
      for (final d in dirs) {
        d.createSync(recursive: true);
        _subscriptions.add(
          d.watch().listen(
                _onEvent,
                onError: _onError,
                onDone: () => _onDone(d),
              ),
        );
      }
    } on Object {
      for (final s in _subscriptions) {
        unawaited(s.cancel());
      }
      _subscriptions.clear();
      rethrow;
    }
  }

  /// Smette di osservare e chiude il flusso.
  Future<void> stop() async {
    _stopped = true;
    _timer?.cancel();
    _timer = null;
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _subscriptions.clear();
    _pending.clear();
    await _controller.close();
  }

  void _onError(Object error, [StackTrace? stackTrace]) {
    // un solo errore per guasto: cancellando una cartella tutte le
    // osservazioni sotto di essa terminano insieme
    final first = !_failed;
    _failed = true;
    if (first && !_controller.isClosed) _controller.addError(error, stackTrace);
  }

  /// Il sistema ha chiuso da sé l'osservazione di [dir] (su Linux succede
  /// quando la cartella viene cancellata o spostata, senza alcun errore).
  void _onDone(Directory dir) {
    if (_stopped) return;
    _onError(
      FileSystemException('Osservazione della cartella terminata', dir.path),
    );
  }

  void _onEvent(FileSystemEvent event) {
    final candidates = [
      event.path,
      if (event is FileSystemMoveEvent && event.destination != null)
        event.destination!,
    ];
    var added = false;
    for (final path in candidates) {
      final rel = _relative(path);
      if (rel == null || !layout.inLayout(rel)) continue;
      final name = SyncNames.baseName(rel);
      if (SyncNames.isIgnorable(name)) continue;
      if (!SyncNames.isConflict(name) && !layout.accepts(rel)) continue;
      _pending.add(rel);
      added = true;
    }
    if (!added) return;
    _timer?.cancel();
    _timer = Timer(debounce, _flush);
  }

  void _flush() {
    if (_pending.isEmpty || _controller.isClosed) return;
    final batch = Set<String>.of(_pending);
    _pending.clear();
    _controller.add(batch);
  }

  /// Percorso relativo alla cartella dati, con `/` come separatore.
  String? _relative(String absolute) {
    var base = root.path.replaceAll(r'\', '/');
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);
    final p = absolute.replaceAll(r'\', '/');
    if (!p.startsWith('$base/')) return null;
    return p.substring(base.length + 1);
  }
}
