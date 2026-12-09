import 'dart:async';
import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Raccoglie tutto ciò che il watcher emette.
final class Collector {
  Collector(FolderWatcher w) {
    _sub = w.changes.listen((batch) {
      batches.add(batch);
      all.addAll(batch);
    });
  }

  final List<Set<String>> batches = [];
  final Set<String> all = {};
  late final StreamSubscription<Set<String>> _sub;

  Future<void> waitFor(bool Function(Set<String>) done, {int ms = 4000}) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      if (done(all)) return;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  Future<void> cancel() => _sub.cancel();
}

Future<void> withWatcher(
  Future<void> Function(Directory dir, FolderWatcher w, Collector c) body, {
  Duration debounce = const Duration(milliseconds: 120),
}) async {
  final dir = await Directory.systemTemp.createTemp('sfk_watch_');
  final watcher = FolderWatcher(dir, sampleLayout, debounce: debounce);
  final collector = Collector(watcher);
  try {
    watcher.start();
    // il sistema registra l'osservazione in modo asincrono
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await body(dir, watcher, collector);
  } finally {
    await collector.cancel();
    await watcher.stop();
    await dir.delete(recursive: true);
  }
}

void main() {
  test(
    'una scrittura atomica emette il percorso relativo del file finale',
    () async {
      await withWatcher((dir, w, c) async {
        await AtomicFile.writeString(File('${dir.path}/notes/a.md'), 'x');
        await c.waitFor((all) => all.contains('notes/a.md'));
        expect(c.all, contains('notes/a.md'));
        // i file temporanei delle scritture atomiche non compaiono mai
        expect(c.all.any((p) => p.contains('.tmp-')), isFalse);
      });
    },
  );

  test('crea le cartelle del layout se mancano', () async {
    await withWatcher((dir, w, c) async {
      expect(Directory('${dir.path}/notes').existsSync(), isTrue);
      expect(Directory('${dir.path}/tags').existsSync(), isTrue);
    });
  });

  test('modifica e cancellazione da fuori', () async {
    await withWatcher((dir, w, c) async {
      File('${dir.path}/notes/manuale.md').writeAsStringSync('x');
      await c.waitFor((all) => all.contains('notes/manuale.md'));
      expect(c.all, contains('notes/manuale.md'));

      c.all.clear();
      File('${dir.path}/notes/manuale.md').deleteSync();
      await c.waitFor((all) => all.contains('notes/manuale.md'));
      expect(c.all, contains('notes/manuale.md'));
    });
  });

  test('più scritture ravvicinate vengono raggruppate', () async {
    await withWatcher((dir, w, c) async {
      for (var i = 0; i < 5; i++) {
        await AtomicFile.writeString(File('${dir.path}/notes/n$i.md'), 'x');
      }
      await c.waitFor((all) => all.length >= 5);
      expect(c.all, containsAll([for (var i = 0; i < 5; i++) 'notes/n$i.md']));
      // 5 file, ma pochi gruppi (non uno per evento)
      expect(
        c.batches.length < 5,
        isTrue,
        reason: '${c.batches.length} gruppi',
      );
    }, debounce: const Duration(milliseconds: 500));
  });

  test('cartelle diverse e file nella radice', () async {
    await withWatcher((dir, w, c) async {
      await AtomicFile.writeString(File('${dir.path}/config.json'), '{}');
      await AtomicFile.writeString(File('${dir.path}/tags/x.json'), '{}');
      await c.waitFor((all) => all.length >= 2);
      expect(c.all, containsAll(['config.json', 'tags/x.json']));
    });
  });

  test('nascosti, estranei e fuori dal layout vengono ignorati', () async {
    await withWatcher((dir, w, c) async {
      put(dir, 'notes/.nascosto.md', 'x');
      put(dir, 'notes/note.txt', 'x');
      put(dir, 'notes/backup.md~', 'x');
      put(dir, 'altro.md', 'x');
      put(dir, 'tags/x.md', 'estensione sbagliata per questa cartella');
      put(dir, 'cartella-strana/x.md', 'x');
      put(dir, 'notes/sotto/y.md', 'x');
      // un file valido, come "sentinella" per sapere quando abbiamo finito
      put(dir, 'notes/sentinella.md', 'x');
      await c.waitFor((all) => all.contains('notes/sentinella.md'));
      expect(c.all, {'notes/sentinella.md'});
    });
  });

  test('i file di conflitto di Syncthing vengono segnalati', () async {
    await withWatcher((dir, w, c) async {
      const name = 'notes/a.sync-conflict-20261116-101010-ABCDEFG.md';
      put(dir, name, 'x');
      await c.waitFor((all) => all.contains(name));
      expect(c.all, contains(name));
    });
  });

  test(
    'un conflitto con estensione non prevista si segnala lo stesso',
    () async {
      await withWatcher((dir, w, c) async {
        const name = 'notes/a.sync-conflict-20261116-101010-ABCDEFG.bak';
        put(dir, name, 'x');
        await c.waitFor((all) => all.contains(name));
        expect(c.all, contains(name));
      });
    },
  );

  test('stop chiude il flusso e non emette più nulla', () async {
    final dir = await Directory.systemTemp.createTemp('sfk_watch_');
    try {
      final w = FolderWatcher(
        dir,
        sampleLayout,
        debounce: const Duration(milliseconds: 50),
      );
      var done = false;
      final sub = w.changes.listen((_) {}, onDone: () => done = true);
      w.start();
      expect(w.isRunning, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await w.stop();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(w.isRunning, isFalse);
      expect(done, isTrue);
      await sub.cancel();
    } finally {
      await dir.delete(recursive: true);
    }
  });
  group('guasti', () {
    test('cartella cancellata mentre è osservata: il flusso dà un errore',
        () async {
      final dir = await Directory.systemTemp.createTemp('sfk_watch_');
      final w = FolderWatcher(
        dir,
        sampleLayout,
        debounce: const Duration(milliseconds: 50),
      );
      final errors = <Object>[];
      final sub = w.changes.listen((_) {}, onError: errors.add);
      try {
        w.start();
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(w.failed, isFalse);
        try {
          dir.deleteSync(recursive: true);
        } on FileSystemException {
          return; // Windows non cancella una cartella osservata
        }
        final end = DateTime.now().add(const Duration(seconds: 4));
        while (errors.isEmpty && DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        expect(w.failed, isTrue);
        expect(errors.length, 1, reason: 'un solo errore per guasto');
        expect(errors.first is FileSystemException, isTrue);
      } finally {
        await sub.cancel();
        await w.stop();
        if (dir.existsSync()) await dir.delete(recursive: true);
      }
    });

    test('start che fallisce a metà non lascia osservazioni attive', () async {
      final dir = await Directory.systemTemp.createTemp('sfk_watch_');
      try {
        final layout = DataLayout(
          directories: ['', 'notes', 'bloccata/sotto'],
          accepts: (_) => true,
        );
        // "bloccata" è un file: la sottocartella non si può creare
        put(dir, 'bloccata', 'sono un file');
        final w = FolderWatcher(dir, layout);
        var failed = false;
        try {
          w.start();
        } on FileSystemException {
          failed = true;
        }
        expect(failed, isTrue);
        expect(w.isRunning, isFalse);
        // tolto l'ostacolo si può riprovare
        File('${dir.path}/bloccata').deleteSync();
        w.start();
        expect(w.isRunning, isTrue);
        expect(w.failed, isFalse);
        await w.stop();
      } finally {
        await dir.delete(recursive: true);
      }
    });

    test('stop dopo un guasto non lancia', () async {
      final dir = await Directory.systemTemp.createTemp('sfk_watch_');
      try {
        final w = FolderWatcher(dir, sampleLayout);
        w.changes.listen((_) {}, onError: (Object _) {});
        w.start();
        await w.stop();
        await w.stop();
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });
}
