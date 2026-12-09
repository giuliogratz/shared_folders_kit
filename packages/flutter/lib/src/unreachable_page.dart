import 'dart:async';

import 'package:shared_folders_core/shared_folders_core.dart';

import 'backup_ui.dart';
import 'config.dart';
import 'folder_host.dart';
import 'folder_picker.dart';
import 'material.dart';
import 'storage_access_card.dart';

/// Cambia la cartella dei dati: spiega che i dati attuali restano dove sono,
/// chiede il percorso (con "Sfoglia" su Android) e, se non è utilizzabile,
/// mostra il motivo in una barra di avviso.
Future<void> showChangeFolderDialog(
  BuildContext context,
  FolderHost host,
) async {
  final cfg = SharedFolders.of(context, listen: false);
  final s = cfg.strings;
  final path = TextEditingController(text: host.dataDir ?? '');
  final messenger = ScaffoldMessenger.of(context);
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.changeDataTitle),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.changeDataHelp,
              style: TextStyle(color: cfg.muted(ctx), height: 1.4),
            ),
            const SizedBox(height: 16),
            const StorageAccessCard(),
            TextField(
              controller: path,
              autofocus: !cfg.android.available,
              decoration: InputDecoration(
                labelText: s.newDataFolderLabel,
                suffixIcon: cfg.canBrowse
                    ? IconButton(
                        tooltip: s.browse,
                        icon: Icon(cfg.icons.folderOpen),
                        onPressed: () async {
                          final picked = await chooseFolder(
                            ctx,
                            start: path.text,
                          );
                          if (picked != null) path.text = picked;
                        },
                      )
                    : null,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(s.useThisFolder),
        ),
      ],
    ),
  );
  final text = path.text.trim();
  if (go != true || text.isEmpty) return;
  // un nome nuovo non valido si rifiuta qui, prima di arrivare all'app (che
  // potrebbe non controllarlo)
  final badName = await PathTools.firstInvalidNewSegment(
    PathTools.expand(text),
  );
  if (badName != null) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(s.invalidFolderName(badName))));
    return;
  }
  final ok = await host.chooseDataDir(text);
  if (!ok) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(host.error ?? s.invalidFolder)));
  }
}

/// La cartella dei dati non c'è (partizione non montata, disco scollegato,
/// cartella spostata o svuotata). Si mostra questa pagina invece di trattare
/// la cartella come vuota: altrimenti partirebbe la procedura iniziale e i
/// file finirebbero nel punto di mount, non sul disco.
///
/// Offre: riprovare, ripristinare da un backup, scegliere un'altra cartella,
/// usare questa come cartella nuova. Appena la cartella torna disponibile
/// l'app riparte da sola (lo fa `FolderSession`): l'app mostra questa pagina
/// finché `host.unreachable` è vero.
class UnreachablePage extends StatefulWidget {
  const UnreachablePage({super.key, required this.host});
  final FolderHost host;

  @override
  State<UnreachablePage> createState() => _UnreachablePageState();
}

class _UnreachablePageState extends State<UnreachablePage> {
  bool _busy = false;

  FolderHost get host => widget.host;

  Future<void> _retry() async {
    final s = SharedFolders.of(context, listen: false).strings;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final ok = await host.retryOpen();
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      messenger
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(s.stillUnreachable)));
    }
  }

  Future<void> _useAsNew() async {
    final s = SharedFolders.of(context, listen: false).strings;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.useAsNewTitle),
        content: SizedBox(
          width: 460,
          child: Text(
            s.useAsNewBody(host.dataDir),
            style: const TextStyle(height: 1.4),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(s.createNewFolder),
          ),
        ],
      ),
    );
    if (go == true) await host.useAsNewFolder();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = SharedFolders.of(context);
    final s = cfg.strings;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(24),
              shrinkWrap: true,
              children: [
                Icon(cfg.icons.folderOff, size: 40, color: cfg.warn(context)),
                const SizedBox(height: 16),
                Text(
                  s.unreachableTitle,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 12),
                SelectableText(
                  host.dataDir ?? '',
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
                const SizedBox(height: 12),
                Text(
                  s.unreachableBody(host.unreachableReason ?? ''),
                  style: TextStyle(color: cfg.muted(context), height: 1.4),
                ),
                const SizedBox(height: 24),
                // su Android la causa più comune è il permesso ai file tolto
                const StorageAccessCard(),
                RestoreCard(host: host, restore: host.restoreIntoNewFolder),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    FilledButton(
                      onPressed: _busy ? null : _retry,
                      child: Text(s.retry),
                    ),
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => showChangeFolderDialog(context, host),
                      child: Text(s.chooseAnotherFolder),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _useAsNew,
                      child: Text(s.useAsNew),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
