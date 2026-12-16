import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';

import 'config.dart';
import 'material.dart';

// Le schermate per rivedere i conflitti di Syncthing messi da parte da
// `ConflictResolver` (vedi docs/CONFLITTI.md). Non sono collegate a
// `FolderHost`: ricevono il resolver e la cartella dei dati, così l'app non
// deve implementare niente di nuovo.

/// Elenco delle versioni messe da parte (`….risolto`): per ciascuna si apre il
/// dettaglio con la differenza rispetto alla versione in vigore, da cui si può
/// ripristinarla o eliminarla.
///
/// [onChanged] viene chiamata dopo un ripristino o un'eliminazione: l'app
/// rilegge i dati (un ripristino cambia il documento). [refresh] è facoltativo:
/// quando notifica, l'elenco si ricarica (di solito è il controller dell'app,
/// che notifica dopo ogni rilettura della cartella).
class ConflictsPage extends StatefulWidget {
  const ConflictsPage({
    super.key,
    required this.resolver,
    required this.dataDir,
    this.onChanged,
    this.refresh,
  });

  final ConflictResolver resolver;
  final Directory dataDir;
  final FutureOr<void> Function()? onChanged;
  final Listenable? refresh;

  @override
  State<ConflictsPage> createState() => _ConflictsPageState();
}

class _ConflictsPageState extends State<ConflictsPage> {
  List<ParkedVersion>? _items;
  Object? _error;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    widget.refresh?.addListener(_reload);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(ConflictsPage old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh) {
      old.refresh?.removeListener(_reload);
      widget.refresh?.addListener(_reload);
    }
    if (old.dataDir.path != widget.dataDir.path ||
        old.resolver != widget.resolver) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final gen = ++_gen;
    try {
      final items = await widget.resolver.parked(widget.dataDir);
      if (!mounted || gen != _gen) return;
      setState(() {
        _items = items;
        _error = null;
      });
    } on Object catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() => _error = e);
    }
  }

  Future<void> _open(ParkedVersion v) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) => ConflictDetailPage(
          resolver: widget.resolver,
          dataDir: widget.dataDir,
          version: v,
          onChanged: widget.onChanged,
        ),
      ),
    );
    if (changed == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = SharedFolders.of(context);
    final s = cfg.strings;
    final items = _items;
    final now = DateTime.now();
    final Widget body;
    if (items == null && _error == null) {
      body = const Center(child: CircularProgressIndicator());
    } else if (items == null) {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                s.conflictsLoadError(_error!),
                textAlign: TextAlign.center,
                style: TextStyle(color: cfg.warn(context)),
              ),
              const SizedBox(height: 12),
              TextButton(onPressed: _reload, child: Text(s.retry)),
            ],
          ),
        ),
      );
    } else {
      body = ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Text(
              s.conflictsIntro,
              style: TextStyle(color: cfg.muted(context), height: 1.4),
            ),
          ),
          if (widget.resolver.identicalRemoved > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                s.conflictsIdenticalRemoved(widget.resolver.identicalRemoved),
                style: TextStyle(color: cfg.muted(context), height: 1.4),
              ),
            ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(s.conflictsNone),
            ),
          for (final v in items)
            ListTile(
              leading: Icon(cfg.icons.conflict),
              title: Text(v.description),
              subtitle: Text(
                v.modified == null
                    ? s.conflictUnreadable
                    : s.conflictModified(s.when(v.modified!.toLocal(), now)),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(_open(v)),
            ),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: Text(s.conflictsTitle)),
      body: body,
    );
  }
}

/// Riga per le impostazioni: "Conflitti di sincronizzazione", con quante
/// versioni sono messe da parte oppure, se dall'ultima volta ne sono state
/// sistemate di nuove, "1 conflitto sistemato: rivedilo". Aprendola si
/// segnano come viste (`ConflictResolver.markSeen`).
class ConflictsTile extends StatefulWidget {
  const ConflictsTile({
    super.key,
    required this.resolver,
    required this.dataDir,
    this.onChanged,
    this.refresh,
  });

  final ConflictResolver resolver;
  final Directory dataDir;

  /// Vedi [ConflictsPage.onChanged].
  final FutureOr<void> Function()? onChanged;

  /// Quando notifica, la riga si aggiorna (vedi [ConflictsPage.refresh]).
  final Listenable? refresh;

  @override
  State<ConflictsTile> createState() => _ConflictsTileState();
}

class _ConflictsTileState extends State<ConflictsTile> {
  int? _parked;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    widget.refresh?.addListener(_reload);
    unawaited(_load());
  }

  @override
  void didUpdateWidget(ConflictsTile old) {
    super.didUpdateWidget(old);
    if (old.refresh != widget.refresh) {
      old.refresh?.removeListener(_reload);
      widget.refresh?.addListener(_reload);
    }
    if (old.dataDir.path != widget.dataDir.path ||
        old.resolver != widget.resolver) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_reload);
    super.dispose();
  }

  void _reload() => unawaited(_load());

  Future<void> _load() async {
    final gen = ++_gen;
    int? n;
    try {
      n = (await widget.resolver.parked(widget.dataDir)).length;
    } on Object {
      n = null;
    }
    if (!mounted || gen != _gen) return;
    setState(() => _parked = n);
  }

  Future<void> _open() async {
    widget.resolver.markSeen();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ConflictsPage(
          resolver: widget.resolver,
          dataDir: widget.dataDir,
          onChanged: widget.onChanged,
          refresh: widget.refresh,
        ),
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = SharedFolders.of(context);
    final s = cfg.strings;
    final fresh = widget.resolver.resolvedSinceSeen;
    final parked = _parked;
    Widget? subtitle;
    if (fresh > 0) {
      subtitle = Text(
        s.conflictsResolved(fresh),
        style: TextStyle(color: cfg.warn(context)),
      );
    } else if (parked != null) {
      subtitle = Text(
        parked == 0 ? s.conflictsNone : s.conflictsParked(parked),
      );
    }
    return ListTile(
      leading: Icon(cfg.icons.conflict),
      title: Text(s.conflictsTitle),
      subtitle: subtitle,
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(_open()),
    );
  }
}

/// Una versione messa da parte: che cosa la distingue da quella in vigore e
/// i due pulsanti per ripristinarla o eliminarla. Chiude con `true` se ha
/// cambiato qualcosa.
class ConflictDetailPage extends StatefulWidget {
  const ConflictDetailPage({
    super.key,
    required this.resolver,
    required this.dataDir,
    required this.version,
    this.onChanged,
  });

  final ConflictResolver resolver;
  final Directory dataDir;
  final ParkedVersion version;

  /// Vedi [ConflictsPage.onChanged].
  final FutureOr<void> Function()? onChanged;

  @override
  State<ConflictDetailPage> createState() => _ConflictDetailPageState();
}

/// Una riga da disegnare: una riga di testo del confronto oppure un gruppo di
/// righe uguali omesse.
sealed class _Row {
  const _Row();
}

final class _LineRow extends _Row {
  const _LineRow(this.line);
  final DiffLine line;
}

final class _SkipRow extends _Row {
  const _SkipRow(this.count);
  final int count;
}

class _ConflictDetailPageState extends State<ConflictDetailPage> {
  bool _loaded = false;
  ConflictDocument? _current;
  List<DiffLine> _diff = const [];
  bool _compared = false;
  bool _showAll = false;
  bool _busy = false;

  ParkedVersion get _v => widget.version;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    ConflictDocument? current;
    try {
      current = await widget.resolver.currentDocument(
        widget.dataDir,
        _v,
      );
    } on Object {
      current = null;
    }
    if (!mounted) return;
    final compared = current != null && _v.doc != null;
    setState(() {
      _current = current;
      _compared = compared;
      _diff = compared
          ? LineDiff.compute(current!.canonical, _v.canonical)
          : [
              for (final l in const LineSplitter().convert(_v.canonical))
                DiffLine(DiffOp.same, l),
            ];
      _loaded = true;
    });
  }

  List<_Row> _rows() {
    if (!_compared || _showAll) {
      return [for (final l in _diff) _LineRow(l)];
    }
    return [
      for (final b in LineDiff.fold(_diff))
        if (b.isSkipped)
          _SkipRow(b.skipped)
        else
          for (final l in b.lines) _LineRow(l),
    ];
  }

  Future<bool> _confirm(String title, String body, String yes) async {
    final s = SharedFolders.of(context, listen: false).strings;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(yes),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _run({
    required String title,
    required String body,
    required String yes,
    required Future<void> Function() action,
    required String done,
  }) async {
    final s = SharedFolders.of(context, listen: false).strings;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    if (!await _confirm(title, body, yes)) return;
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await action();
    } on Object catch (e) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(s.conflictActionFailed(e))));
      if (mounted) setState(() => _busy = false);
      return;
    }
    try {
      await widget.onChanged?.call();
    } on Object {
      // la modifica c'è stata: gli errori della rilettura li mostra l'app
    }
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(done)));
    if (mounted) navigator.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final cfg = SharedFolders.of(context);
    final s = cfg.strings;
    final scheme = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final v = _v;
    final muted = TextStyle(color: cfg.muted(context), height: 1.4);

    String when(DateTime? at) =>
        at == null ? s.conflictUnreadable : s.when(at.toLocal(), now);

    final rows = _rows();
    final header = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.conflictParkedVersion,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text(s.conflictModified(when(v.modified)), style: muted),
            if (_loaded && _compared) ...[
              const SizedBox(height: 8),
              Text(
                s.conflictCurrentVersion,
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                s.conflictModified(when(_current?.modified)),
                style: muted,
              ),
            ],
          ],
        ),
      ),
      if (_loaded && v.doc == null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            s.conflictInvalidNote,
            style: TextStyle(color: cfg.warn(context), height: 1.4),
          ),
        ),
      if (_loaded && v.doc != null && _current == null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(
            s.conflictCurrentMissing,
            style: TextStyle(color: cfg.warn(context), height: 1.4),
          ),
        ),
      if (_loaded && _compared && LineDiff.changedCount(_diff) == 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Text(s.conflictNoDifferences),
        ),
      if (_loaded && _compared && LineDiff.changedCount(_diff) > 0) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(s.conflictDiffLegend, style: muted),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TextButton(
              onPressed: () => setState(() => _showAll = !_showAll),
              child: Text(
                _showAll ? s.conflictShowChanges : s.conflictShowAll,
              ),
            ),
          ),
        ),
      ],
      const Divider(height: 1),
    ];

    Widget lineRow(DiffLine l) {
      final (Color? bg, Color? fg, String mark) = switch (l.op) {
        DiffOp.removed => (scheme.errorContainer, scheme.onErrorContainer, '−'),
        DiffOp.added => (
            scheme.tertiaryContainer,
            scheme.onTertiaryContainer,
            '+',
          ),
        DiffOp.same => (null, null, ' '),
      };
      final style = TextStyle(
        fontFamily: 'monospace',
        fontSize: 13,
        height: 1.35,
        color: fg,
      );
      return Container(
        color: bg,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 16, child: Text(mark, style: style)),
            Expanded(child: Text(l.text.isEmpty ? ' ' : l.text, style: style)),
          ],
        ),
      );
    }

    Widget skipRow(int n) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Text(
            '⋯ ${s.conflictSkipped(n)}',
            style: muted.copyWith(fontSize: 12),
          ),
        );

    return PopScope<void>(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(v.description)),
        body: !_loaded
            ? const Center(child: CircularProgressIndicator())
            : ListView.builder(
                itemCount: header.length + rows.length,
                itemBuilder: (_, i) {
                  if (i < header.length) return header[i];
                  return switch (rows[i - header.length]) {
                    _LineRow(:final line) => lineRow(line),
                    _SkipRow(:final count) => skipRow(count),
                  };
                },
              ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: Icon(cfg.icons.delete),
                    label: Text(s.conflictDiscard),
                    onPressed: _busy
                        ? null
                        : () => unawaited(
                              _run(
                                title: s.conflictDiscardTitle,
                                body: s.conflictDiscardBody,
                                yes: s.conflictDiscard,
                                action: () => widget.resolver.discard(v),
                                done: s.conflictDiscarded,
                              ),
                            ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    icon: Icon(cfg.icons.restore),
                    label: Text(s.conflictRestore),
                    onPressed: _busy || v.doc == null
                        ? null
                        : () => unawaited(
                              _run(
                                title: s.conflictRestoreTitle,
                                body: s.conflictRestoreBody(v.description),
                                yes: s.conflictRestore,
                                action: () => widget.resolver.restore(
                                  widget.dataDir,
                                  v,
                                ),
                                done: s.conflictRestored,
                              ),
                            ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
