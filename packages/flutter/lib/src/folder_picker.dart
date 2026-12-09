import 'dart:async';
import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';

import 'config.dart';
import 'material.dart';

/// Sceglie una cartella: con il selettore dell'app
/// (`SharedFoldersConfig.pickFolder`, di norma quello del sistema) se c'è,
/// altrimenti con quello interno ([pickFolder], solo Android).
///
/// Restituisce il percorso scelto, o `null` se si annulla.
Future<String?> chooseFolder(BuildContext context, {String? start}) {
  final hook = SharedFolders.of(context, listen: false).pickFolder;
  return hook != null
      ? hook(context, start: start)
      : pickFolder(context, start: start);
}

/// Sceglie una cartella sfogliando la memoria del telefono. Android non offre
/// un selettore che dia un percorso vero (quello di sistema restituisce
/// indirizzi `content://`, che Syncthing e le app del kit non usano), quindi
/// se ne usa uno dell'app, che lavora sui file normali.
///
/// Restituisce il percorso scelto, o `null` se si annulla.
Future<String?> pickFolder(BuildContext context, {String? start}) async {
  final cfg = SharedFolders.of(context, listen: false);
  final root = await cfg.android.storageRoot() ?? DeviceDirs.defaultAndroidRoot;
  if (!context.mounted) return null;
  var from = (start ?? '').trim();
  // si parte dalla cartella già scritta, o dal primo livello esistente sopra
  while (from.length > root.length && !Directory(from).existsSync()) {
    from = Directory(from).parent.path;
  }
  if (!from.startsWith(root)) from = root;
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => FolderPickerPage(root: root, start: from),
    ),
  );
}

class FolderPickerPage extends StatefulWidget {
  const FolderPickerPage({super.key, required this.root, required this.start});

  /// Da qui non si risale.
  final String root;
  final String start;

  @override
  State<FolderPickerPage> createState() => _FolderPickerPageState();
}

class _FolderPickerPageState extends State<FolderPickerPage> {
  late String _dir = widget.start;
  List<Directory> _subs = const [];
  String? _problem;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  SharedFoldersConfig get _cfg => SharedFolders.of(context, listen: false);

  Future<void> _load() async {
    try {
      final subs = <Directory>[];
      await for (final e in Directory(_dir).list(followLinks: false)) {
        if (e is Directory && !_name(e.path).startsWith('.')) subs.add(e);
      }
      subs.sort(
        (a, b) =>
            _name(a.path).toLowerCase().compareTo(_name(b.path).toLowerCase()),
      );
      if (!mounted) return;
      setState(() {
        _subs = subs;
        _problem = null;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _subs = const [];
        _problem = _cfg.strings.cannotReadFolder(e);
      });
    }
  }

  String _name(String path) => path.split('/').where((s) => s.isNotEmpty).last;

  bool get _atRoot => _dir == widget.root || _dir.length <= widget.root.length;

  void _go(String path) {
    setState(() => _dir = path);
    unawaited(_load());
  }

  Future<void> _newFolder() async {
    final s = _cfg.strings;
    final name = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.newFolder),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: InputDecoration(labelText: s.newFolderName),
          onSubmitted: (_) => Navigator.of(ctx).pop(true),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.create),
          ),
        ],
      ),
    );
    final text = name.text.trim();
    // il campo si libera dopo il dialogo, non mentre si sta ancora chiudendo
    name.dispose();
    if (ok != true || text.isEmpty || !mounted) return;
    // le cartelle si sincronizzano anche con Windows: stesse regole ovunque
    if (!PathTools.isValidFolderName(text)) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(s.invalidFolderName(text))));
      return;
    }
    try {
      await Directory('$_dir/$text').create();
      _go('$_dir/$text');
    } on Object catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(s.cannotCreateFolder(e))));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cfg = SharedFolders.of(context);
    final s = cfg.strings;
    final shown = _atRoot ? s.internalStorage : _name(_dir);
    return PopScope(
      canPop: _atRoot,
      onPopInvokedWithResult: (didPop, _) {
        // "indietro" sale di una cartella finché non si è alla radice
        if (!didPop && !_atRoot) _go(Directory(_dir).parent.path);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(shown),
          actions: [
            IconButton(
              tooltip: s.newFolder,
              icon: Icon(cfg.icons.folderAdd),
              onPressed: _newFolder,
            ),
          ],
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  _dir,
                  style: TextStyle(
                    color: cfg.muted(context),
                    fontSize: 12,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                children: [
                  if (!_atRoot)
                    ListTile(
                      leading: Icon(cfg.icons.arrowUp),
                      title: Text(s.parentFolder),
                      onTap: () => _go(Directory(_dir).parent.path),
                    ),
                  if (_problem != null)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        _problem!,
                        style: TextStyle(color: cfg.warn(context)),
                      ),
                    )
                  else if (_subs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        s.noSubfolders,
                        style: TextStyle(color: cfg.muted(context)),
                      ),
                    ),
                  for (final d in _subs)
                    ListTile(
                      leading: Icon(cfg.icons.folder),
                      title: Text(_name(d.path)),
                      onTap: () => _go(d.path),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(_dir),
                    child: Text(s.useFolder(shown)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
