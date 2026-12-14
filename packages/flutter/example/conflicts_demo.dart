// Prova delle schermate dei conflitti SENZA Syncthing: crea una cartella
// temporanea con un documento JSON e, a richiesta, scrive nella cartella le
// copie in conflitto che Syncthing creerebbe, poi lascia lavorare
// `ConflictResolver`. Da qui si vede la riga "Conflitti di sincronizzazione",
// l'elenco, il dettaglio con la differenza e il ripristino.
//
// Come `main.dart`: non è un'app da pubblicare e va provata come `lib/main.dart`
// di un progetto Flutter che dipende dal kit (docs/INTEGRAZIONE.md, §10). Il
// codice è controllato dall'analisi statica; non è stato eseguito su un
// dispositivo.
import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:shared_folders_flutter/shared_folders_flutter.dart';

final layout = DataLayout(
  directories: ['', 'docs'],
  accepts: (rel) => rel.startsWith('docs/') && rel.endsWith('.json'),
);

/// I documenti sono JSON con un campo `modified`: il codec di serie basta.
final resolver = ConflictResolver(
  layout: layout,
  codec: JsonConflictCodec(
    describeDocument: (rel, doc) => '${doc['title'] ?? rel}',
  ),
);

late final Directory dataDir;
final refresh = ValueNotifier<int>(0);
var _counter = 0;

String _two(int n) => n.toString().padLeft(2, '0');

/// `20261214-093005`: la data e l'ora nel nome di una copia in conflitto.
String _stamp(DateTime t) {
  final u = t.toUtc();
  return '${u.year}${_two(u.month)}${_two(u.day)}-'
      '${_two(u.hour)}${_two(u.minute)}${_two(u.second)}';
}

File _doc() => File('${dataDir.path}/docs/lista.json');

Future<void> _write(File f, String title, List<String> items, DateTime at) =>
    AtomicFile.writeString(
      f,
      JsonConflictCodec.canonicalText({
        'title': title,
        'items': items,
        'modified': at.toUtc().toIso8601String(),
      }),
    );

/// Scrive una copia in conflitto di `lista.json` con una riga in più e la data
/// di modifica [age] prima di adesso (il documento normale è di 1 ora fa).
Future<void> makeConflict({required Duration age}) async {
  final now = DateTime.now();
  _counter++;
  final copy = File(
    '${dataDir.path}/docs/lista.sync-conflict-${_stamp(now)}-DEMO$_counter'
    '.json',
  );
  await _write(
      copy,
      'Lista della spesa',
      [
        'pane',
        'latte',
        'uova',
        'articolo aggiunto dall\'altro dispositivo n. $_counter',
      ],
      now.subtract(age));
  await resolver.resolve(dataDir);
  refresh.value++;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  dataDir = await Directory.systemTemp.createTemp('conflicts_demo_');
  await Directory('${dataDir.path}/docs').create();
  await _write(
    _doc(),
    'Lista della spesa',
    ['pane', 'latte', 'uova'],
    DateTime.now().subtract(const Duration(hours: 1)),
  );
  runApp(const DemoApp());
}

class DemoApp extends StatelessWidget {
  const DemoApp({super.key});

  @override
  Widget build(BuildContext context) {
    return SharedFolders(
      // Per l'inglese: SharedFoldersConfig.english(appName: 'the demo').
      config: const SharedFoldersConfig(
        strings: SharedFoldersStrings(appName: 'la prova'),
      ),
      child: MaterialApp(
        title: 'Prova dei conflitti',
        theme: ThemeData(colorSchemeSeed: Colors.indigo),
        home: const DemoPage(),
      ),
    );
  }
}

class DemoPage extends StatelessWidget {
  const DemoPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Prova dei conflitti')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Text(
              'Premi uno dei due pulsanti: viene scritta nella cartella una '
              'copia in conflitto di "lista.json", e il kit la sistema. Poi '
              'apri la riga qui sotto per rivedere la versione messa da parte.',
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  // la copia è più recente: vince lei, il file normale
                  // viene messo da parte
                  onPressed: () => unawaited(
                    makeConflict(age: const Duration(minutes: 5)),
                  ),
                  child: const Text('Conflitto: vince la copia'),
                ),
                FilledButton.tonal(
                  // la copia è più vecchia: resta il file normale e la copia
                  // viene messa da parte
                  onPressed: () => unawaited(
                    makeConflict(age: const Duration(hours: 3)),
                  ),
                  child: const Text('Conflitto: vince il file normale'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          // la riga da mettere nelle impostazioni dell'app
          ConflictsTile(
            resolver: resolver,
            dataDir: dataDir,
            refresh: refresh,
            // dopo un ripristino l'app rilegge i dati; qui basta aggiornare
            onChanged: () => refresh.value++,
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text('Documento in vigore:'),
          ),
          ValueListenableBuilder<int>(
            valueListenable: refresh,
            builder: (context, _, __) => FutureBuilder<String>(
              future: _doc().readAsString(),
              builder: (context, snap) => Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SelectableText(
                  snap.data ?? snap.error?.toString() ?? '…',
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
