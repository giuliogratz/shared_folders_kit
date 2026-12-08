import 'dart:async';

import 'config.dart';
import 'material.dart';

/// Su Android: se l'app non può ancora leggere e scrivere file ovunque,
/// spiega perché serve e porta alle impostazioni. Scompare da solo appena il
/// permesso c'è (si ricontrolla ogni volta che si torna nell'app).
/// Altrove non mostra nulla.
class StorageAccessCard extends StatefulWidget {
  const StorageAccessCard({super.key, this.onChanged});

  /// Chiamato col permesso attuale all'apertura e a ogni cambiamento.
  final ValueChanged<bool>? onChanged;

  @override
  State<StorageAccessCard> createState() => _StorageAccessCardState();
}

class _StorageAccessCardState extends State<StorageAccessCard>
    with WidgetsBindingObserver {
  bool _granted = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  Future<void> _check() async {
    final ok = await SharedFolders.of(
      context,
      listen: false,
    ).android.hasAllFilesAccess();
    if (!mounted) return;
    setState(() => _granted = ok);
    widget.onChanged?.call(ok);
  }

  @override
  Widget build(BuildContext context) {
    if (_granted) return const SizedBox.shrink();
    final cfg = SharedFolders.of(context);
    final s = cfg.strings;
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(cfg.icons.warning, size: 20, color: cfg.warn(context)),
                const SizedBox(width: 8),
                Text(
                  s.storageTitle,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              s.storageBody,
              style: TextStyle(color: cfg.muted(context), height: 1.4),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: cfg.android.requestAllFilesAccess,
              child: Text(s.storageButton),
            ),
          ],
        ),
      ),
    );
  }
}
