// Un'app minima ("Appunti") che usa il kit: tiene le note come file .md in una
// cartella, la sceglie al primo avvio, mostra "cartella non raggiungibile" se
// sparisce e ha le impostazioni dei backup. Non è un'app da pubblicare: serve a
// vedere come si collegano le parti. Il codice è controllato dall'analisi
// statica; non è stato eseguito su un dispositivo.
//
// Per provarla serve un progetto Flutter che la usi come `lib/main.dart`
// (vedi docs/INTEGRAZIONE.md, §10).
import 'dart:async';

// Nelle versioni recenti di Flutter Material è deprecato in questo percorso
// (si sposta in `package:material_ui`): un'app lo importa da un solo file.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:shared_folders_flutter/shared_folders_flutter.dart';

/// Come è fatta la cartella dei dati: solo `notes/*.md`.
final layout = DataLayout(
  directories: ['', 'notes'],
  accepts: (rel) => rel.startsWith('notes/') && rel.endsWith('.md'),
);

/// Lo stato dell'app: le note lette dalla cartella.
final notes = ValueNotifier<List<String>>([]);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final folder = await SharedFolderController.create(
    appName: 'Appunti',
    layout: layout,
    backups: BackupService(layout: layout, prefix: 'appunti-backup-'),
    markerFile: '.appunti',
    markers: ['notes'],
    // una cartella senza note non si salva nei backup
    hasData: () => notes.value.isNotEmpty,
    // legge i file, poi (e solo poi) restituisce il modo di applicarli
    read: (dir) async {
      final files = await layout.list(dir);
      final texts = [for (final f in files) await f.file.readAsString()];
      return () => notes.value = texts;
    },
    // la cartella è sparita: l'app dimentica ciò che teneva in memoria
    onCleared: () => notes.value = [],
    // Facoltativo: crea `.stignore` (solo se manca) con la riga dei file
    // temporanei delle scritture atomiche più queste. Senza, non lo tocca.
    stignoreLines: const [],
    // Facoltativo: i testi della sessione in inglese (le schermate hanno la
    // loro lingua in SharedFoldersConfig: vanno scelte insieme).
    // language: KitLanguage.english,
  );
  await folder.start();
  runApp(NotesApp(folder));
}

class NotesApp extends StatelessWidget {
  const NotesApp(this.folder, {super.key});

  final SharedFolderController folder;

  @override
  Widget build(BuildContext context) {
    // SharedFolders va sopra MaterialApp, così lo vedono anche i dialoghi
    return SharedFolders(
      // Per le schermate in inglese: SharedFoldersConfig.english(appName: …).
      //
      // Per scegliere cartelle e file con il selettore del sistema (sempre
      // dall'app, con `file_selector`, che il kit non importa):
      //
      //   pickFolder: (context, {start}) =>
      //       getDirectoryPath(initialDirectory: start),
      //   pickBackupFile: (context, {start}) async {
      //     final f = await openFile(
      //       initialDirectory: start,
      //       acceptedTypeGroups: [XTypeGroup(label: 'zip', extensions: ['zip'])],
      //     );
      //     return f == null ? null : File(f.path);
      //   },
      config: const SharedFoldersConfig(
        strings: SharedFoldersStrings(appName: 'Appunti'),
      ),
      child: MaterialApp(
        title: 'Appunti',
        theme: ThemeData(colorSchemeSeed: Colors.brown),
        home: ListenableBuilder(
          listenable: folder,
          builder: (context, _) {
            if (folder.loading) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            // la cartella non c'è: mai trattarla come vuota (PLAYBOOK R3)
            if (folder.unreachable) return UnreachablePage(host: folder);
            if (!folder.hasDataDir) return FirstRunPage(folder);
            return NotesPage(folder);
          },
        ),
      ),
    );
  }
}

/// Primo avvio: si sceglie la cartella dei dati.
class FirstRunPage extends StatefulWidget {
  const FirstRunPage(this.folder, {super.key});

  final SharedFolderController folder;

  @override
  State<FirstRunPage> createState() => _FirstRunPageState();
}

class _FirstRunPageState extends State<FirstRunPage> {
  final _path = TextEditingController();

  @override
  void initState() {
    super.initState();
    unawaited(_suggest());
  }

  Future<void> _suggest() async {
    _path.text = await widget.folder.suggestedDataDir();
  }

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final android = SharedFolders.of(context).android;
    return Scaffold(
      appBar: AppBar(title: const Text('Dove tieni gli appunti?')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // su Android: spiega il permesso e porta alle impostazioni
          const StorageAccessCard(),
          TextField(
            controller: _path,
            decoration: InputDecoration(
              labelText: 'Cartella',
              suffixIcon: android.available
                  ? IconButton(
                      icon: const Icon(Icons.folder_open),
                      onPressed: () async {
                        final picked = await pickFolder(
                          context,
                          start: _path.text,
                        );
                        if (picked != null) _path.text = picked;
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          ListenableBuilder(
            listenable: widget.folder,
            builder: (context, _) => Text(
              widget.folder.error ?? '',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => widget.folder.chooseDataDir(_path.text),
            child: const Text('Usa questa cartella'),
          ),
        ],
      ),
    );
  }
}

class NotesPage extends StatelessWidget {
  const NotesPage(this.folder, {super.key});

  final SharedFolderController folder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Appunti'),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => SettingsPage(folder)),
            ),
          ),
        ],
      ),
      body: ValueListenableBuilder<List<String>>(
        valueListenable: notes,
        builder: (context, list, _) => ListView(
          children: [for (final n in list) ListTile(title: Text(n))],
        ),
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.folder, {super.key});

  final SharedFolderController folder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Impostazioni')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Cartella dei dati',
              style: Theme.of(context).textTheme.titleSmall),
          SelectableText(folder.dataDir ?? ''),
          TextButton(
            onPressed: () => showChangeFolderDialog(context, folder),
            child: const Text('Cambia cartella…'),
          ),
          const SizedBox(height: 16),
          // cartella dei backup, backup automatico, "fai un backup ora", ripristino
          BackupSettingsCard(host: folder),
        ],
      ),
    );
  }
}
