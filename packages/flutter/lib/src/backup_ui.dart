import 'dart:async';

import 'package:shared_folders_core/shared_folders_core.dart';

import 'config.dart';
import 'folder_host.dart';
import 'folder_picker.dart';
import 'material.dart';

/// Sceglie un backup da un elenco (il più recente per primo). `null` se si
/// annulla.
Future<BackupInfo?> chooseBackup(
  BuildContext context,
  List<BackupInfo> list,
  DateTime now,
) {
  final cfg = SharedFolders.of(context, listen: false);
  final s = cfg.strings;
  return showDialog<BackupInfo>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.chooseBackupTitle),
      contentPadding: const EdgeInsets.fromLTRB(0, 16, 0, 0),
      content: SizedBox(
        width: 420,
        height: 360,
        child: ListView(
          children: [
            for (final b in list)
              ListTile(
                leading: Icon(cfg.icons.archive),
                title: Text(s.when(b.createdAt, now)),
                subtitle: Text(s.size(b.size)),
                onTap: () => Navigator.of(ctx).pop(b),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(s.cancel),
        ),
      ],
    ),
  );
}

/// Chiede conferma del ripristino. [replacing] = vero se nella cartella ci
/// sono dati che il backup sostituisce; falso se è vuota (o non c'è): [into]
/// è la cartella in cui si scrive, [mountWarning] aggiunge l'avviso sul disco
/// non montato.
Future<bool> confirmRestore(
  BuildContext context,
  BackupInfo b,
  DateTime now, {
  required bool replacing,
  String? into,
  bool mountWarning = false,
}) async {
  final s = SharedFolders.of(context, listen: false).strings;
  final text = replacing
      ? s.restoreReplacing
      : s.restoreIntoEmpty(into) +
          (mountWarning ? '\n\n${s.mountWarning}' : '');
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.restoreConfirmTitle(s.when(b.createdAt, now))),
      content: SizedBox(width: 420, child: Text(text)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: Text(s.restore),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Scelta della cartella dei backup. Vero se è cambiata; gli errori si
/// mostrano in una barra di avviso.
Future<bool> changeBackupDirDialog(
  BuildContext context,
  FolderHost host, {
  String? current,
}) async {
  final cfg = SharedFolders.of(context, listen: false);
  final s = cfg.strings;
  final messenger = ScaffoldMessenger.of(context);
  final fallback = current ?? await host.backupDir();
  final path = TextEditingController(
    text: host.backupDirIsDefault ? '' : fallback,
  );
  if (!context.mounted) return false;
  final go = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(s.backupDirTitle),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.backupDirHelp,
              style: TextStyle(color: cfg.muted(ctx), height: 1.4),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: path,
              autofocus: !cfg.android.available,
              decoration: InputDecoration(
                labelText: s.folder,
                hintText: host.backupDirIsDefault ? fallback : null,
                suffixIcon: cfg.android.available
                    ? IconButton(
                        tooltip: s.browse,
                        icon: Icon(cfg.icons.folderOpen),
                        onPressed: () async {
                          final picked = await pickFolder(
                            ctx,
                            start: path.text.isEmpty ? fallback : path.text,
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
  final text = path.text;
  if (go != true) return false;
  final err = await host.setBackupDir(text);
  if (err != null) {
    messenger
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(err)));
    return false;
  }
  return true;
}

/// Quel che serve alle due schede: cartella dei backup ed elenco.
mixin _BackupListState<T extends StatefulWidget> on State<T> {
  FolderHost get host;

  String? dir;
  List<BackupInfo>? list;
  bool busy = false;

  Future<void> refresh() async {
    final d = await host.backupDir();
    List<BackupInfo> l;
    try {
      l = await host.listBackups();
    } on Object {
      l = const [];
    }
    if (!mounted) return;
    setState(() {
      dir = d;
      list = l;
    });
  }

  Future<void> changeDir() async {
    if (await changeBackupDirDialog(context, host, current: dir) && mounted) {
      await refresh();
    }
  }
}

/// Impostazioni → Backup: cartella, backup automatico, backup a mano e
/// ripristino.
class BackupSettingsCard extends StatefulWidget {
  const BackupSettingsCard({super.key, required this.host});
  final FolderHost host;

  @override
  State<BackupSettingsCard> createState() => _BackupSettingsCardState();
}

class _BackupSettingsCardState extends State<BackupSettingsCard>
    with _BackupListState<BackupSettingsCard> {
  @override
  FolderHost get host => widget.host;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _backupNow() async {
    final s = SharedFolders.of(context, listen: false).strings;
    setState(() => busy = true);
    try {
      await host.backupNow();
      _say(s.backupDone);
    } on Object catch (e) {
      _say(s.backupFailed(e));
    }
    if (!mounted) return;
    setState(() => busy = false);
    await refresh();
  }

  Future<void> _restore() async {
    final s = SharedFolders.of(context, listen: false).strings;
    final now = host.now;
    final chosen = await chooseBackup(context, list ?? const [], now);
    if (chosen == null || !mounted) return;
    final ok = await confirmRestore(context, chosen, now, replacing: true);
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      final r = await host.restoreBackup(chosen);
      _say(s.restored(r.restored.length, r.skipped.length));
    } on Object catch (e) {
      _say(s.restoreFailed(e));
    }
    if (!mounted) return;
    setState(() => busy = false);
    await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = SharedFolders.of(context);
    final s = cfg.strings;
    final muted = cfg.muted(context);
    final l = list;
    final summary = l == null
        ? '…'
        : l.isEmpty
            ? s.noBackupsYet
            : s.backupSummary(
                s.when(l.first.createdAt, host.now),
                l.length,
                host.backupsKept,
              );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.backupDirTitle,
              style: TextStyle(color: muted, fontSize: 12),
            ),
            const SizedBox(height: 2),
            SelectableText(dir ?? '…'),
            const SizedBox(height: 6),
            Text(summary, style: TextStyle(color: muted)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.autoBackup),
              subtitle: Text(s.autoBackupHint),
              value: host.autoBackup,
              onChanged: (v) async {
                await host.setAutoBackup(v);
                if (mounted) setState(() {});
              },
            ),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                FilledButton.tonalIcon(
                  onPressed: busy ? null : _backupNow,
                  icon: Icon(cfg.icons.archive, size: 18),
                  label: Text(s.backupNow),
                ),
                TextButton.icon(
                  onPressed: busy || (l?.isEmpty ?? true) ? null : _restore,
                  icon: Icon(cfg.icons.restore, size: 18),
                  label: Text(s.restoreEllipsis),
                ),
                TextButton.icon(
                  onPressed: busy ? null : changeDir,
                  icon: Icon(cfg.icons.folderOpen, size: 18),
                  label: Text(s.changeFolderEllipsis),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(s.backupNote, style: TextStyle(color: muted, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

/// "Hai già dei dati?": ripristino da un backup nelle pagine che compaiono
/// quando la cartella dei dati è vuota o non c'è (per esempio dopo un guaio
/// con Syncthing), così non serve cambiare cartella per arrivarci.
class RestoreCard extends StatefulWidget {
  const RestoreCard({super.key, required this.host, required this.restore});
  final FolderHost host;

  /// Come ripristinare il backup scelto nella cartella dei dati
  /// (di norma `host.restoreIntoNewFolder`).
  final Future<RestoreResult> Function(BackupInfo) restore;

  @override
  State<RestoreCard> createState() => _RestoreCardState();
}

class _RestoreCardState extends State<RestoreCard>
    with _BackupListState<RestoreCard> {
  @override
  FolderHost get host => widget.host;

  @override
  void initState() {
    super.initState();
    unawaited(refresh());
  }

  void _say(ScaffoldMessengerState m, String text) => m
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _restore() async {
    final s = SharedFolders.of(context, listen: false).strings;
    final messenger = ScaffoldMessenger.of(context);
    final now = host.now;
    final chosen = await chooseBackup(context, list ?? const [], now);
    if (chosen == null || !mounted) return;
    final ok = await confirmRestore(
      context,
      chosen,
      now,
      replacing: false,
      into: host.dataDir,
      mountWarning: host.unreachable,
    );
    if (!ok || !mounted) return;
    setState(() => busy = true);
    try {
      final r = await widget.restore(chosen);
      _say(messenger, s.restored(r.restored.length, r.skipped.length));
    } on Object catch (e) {
      _say(messenger, s.restoreFailed(e));
    }
    // di solito la pagina è già stata sostituita da quella con i dati
    if (!mounted) return;
    setState(() => busy = false);
    await refresh();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = SharedFolders.of(context);
    final s = cfg.strings;
    final muted = cfg.muted(context);
    final l = list;
    final summary = l == null
        ? '…'
        : l.isEmpty
            ? s.noBackupsFound
            : s.lastBackupSummary(
                s.when(l.first.createdAt, host.now), l.length);
    return Card(
      margin: const EdgeInsets.only(bottom: 20),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              s.haveDataTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(s.haveDataHint, style: TextStyle(color: muted, height: 1.4)),
            const SizedBox(height: 10),
            Text(
              s.backupDirTitle,
              style: TextStyle(color: muted, fontSize: 12),
            ),
            SelectableText(dir ?? '…'),
            const SizedBox(height: 4),
            Text(summary, style: TextStyle(color: muted)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: busy || (l?.isEmpty ?? true) ? null : _restore,
                  child: Text(s.restoreFromBackup),
                ),
                TextButton(
                  onPressed: busy ? null : changeDir,
                  child: Text(s.changeBackupFolder),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
