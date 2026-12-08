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
final class FolderWatcher {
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

  /// Gruppi di percorsi relativi cambiati.
  Stream<Set<String>> get changes => _controller.stream;

  bool get isRunning => _subscriptions.isNotEmpty;

  /// Inizia a osservare la radice e ciascuna cartella del layout (le crea se
  /// mancano). Si osserva ogni cartella separatamente, senza l'opzione
  /// "ricorsiva" del sistema, che non è affidabile su tutte le piattaforme.
  void start() {
    if (_subscriptions.isNotEmpty) return;
    final dirs = <Directory>[
      root,
      for (final d in layout.directories)
        if (d.isNotEmpty) Directory('${root.path}/$d'),
    ];
    for (final d in dirs) {
      d.createSync(recursive: true);
      _subscriptions.add(
        d.watch().listen(
          _onEvent,
          onError: (Object error) {
            if (!_controller.isClosed) _controller.addError(error);
          },
        ),
      );
    }
  }

  /// Smette di osservare e chiude il flusso.
  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    for (final s in _subscriptions) {
      await s.cancel();
    }
    _subscriptions.clear();
    _pending.clear();
    await _controller.close();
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
