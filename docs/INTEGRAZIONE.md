# Integrare il kit in un'app

Passi per Fermento, Granaio o qualsiasi altra app Flutter. Ordine consigliato:
**dipendenza → layout → controllo e apertura → scrittura → cambiamenti → backup**.
Tieni accanto [PLAYBOOK.md](PLAYBOOK.md) (le regole e i perché) e
[`packages/core/example/notes_demo.dart`](../packages/core/example/notes_demo.dart)
(tutto insieme, eseguibile).

## 0. Prima di tutto: pubblicare il kit (una volta, e a ogni versione)

La dipendenza è un tag di git, quindi il kit deve essere su GitHub col tag:

```bash
cd shared_folders_kit
git init -b main && git add . && git commit -m "Kit condiviso"
git remote add origin https://github.com/giuliogratz/shared_folders_kit.git
git push -u origin main
git tag v0.5.0 && git push origin v0.5.0
```

A ogni versione nuova: `python3 tool/bump_version.py X.Y.Z` (cambia le versioni
e il `ref:` con cui il pacchetto Flutter chiama il nucleo), una voce in
`CHANGELOG.md`, commit, tag `vX.Y.Z`, push. **Il tag va creato dopo il commit
che cambia `ref:`**, e mai spostato.

Il repository può essere **pubblico** (consigliato: la CI delle app lo scarica
senza segreti) o **privato** (vedi §2).

## 1. La dipendenza

Nel `pubspec.yaml` dell'app (o del pacchetto Dart che la usa):

```yaml
dependencies:
  shared_folders_core:
    git:
      url: https://github.com/giuliogratz/shared_folders_kit.git
      path: packages/core
      ref: v0.5.0
  # solo dove c'è Flutter (l'app, non i pacchetti Dart puri):
  shared_folders_flutter:
    git:
      url: https://github.com/giuliogratz/shared_folders_kit.git
      path: packages/flutter
      ref: v0.5.0
```

Se l'app è divisa in più pacchetti (come Stuff), ogni pacchetto che importa il
kit lo dichiara **con lo stesso `url`, `path` e `ref`**: se differiscono, pub
non riesce a risolvere. Cambiare versione = cambiare `ref:` in tutti.

Il pacchetto Flutter dichiara a sua volta il nucleo con lo stesso `git:` (e il
`ref` della sua stessa versione): per questo i `ref` dell'app devono essere
**uguali fra i due pacchetti del kit**. Se non lo sono, pub risponde «…from git
at v0.2.0… and … at v0.3.0…, forbidden»: allinea i `ref`.

`pubspec.lock`: in un'app va nel repository (così Fedora, Windows e CI usano lo
stesso commit); nei pacchetti no.

## 2. Se il repository del kit è privato

`git` deve potersi autenticare, **in locale** e **nella CI**.

**In locale** (una volta per computer): `gh auth login` oppure Git Credential
Manager (di solito già presente con Git per Windows); su Fedora anche una chiave
SSH, usando l'URL `git@github.com:giuliogratz/shared_folders_kit.git` nel
`pubspec.yaml` (ma l'URL deve essere identico ovunque, CI compresa: meglio HTTPS
con token).

**Nella CI** di ciascuna app:

1. GitHub → Settings → Developer settings → Personal access tokens →
   **Fine-grained tokens** → Generate. *Resource owner*: il tuo utente.
   *Repository access*: **Only select repositories → shared_folders_kit**.
   *Permissions → Repository → Contents: Read-only* (basta). Scadenza: la più
   lunga consentita, e **segnati la data**.
2. Nel repository di **ogni app**: Settings → Secrets and variables → Actions →
   New repository secret, nome `KIT_TOKEN`, valore il token.
3. In ogni job dei workflow che fa `pub get` o `flutter pub get`, prima di quel
   passo:

   ```yaml
   jobs:
     build:
       runs-on: ubuntu-latest
       env:
         KIT_TOKEN: ${{ secrets.KIT_TOKEN }}
       steps:
         - uses: actions/checkout@v4
         - name: Accesso al kit condiviso (serve solo se il repository è privato)
           if: ${{ env.KIT_TOKEN != '' }}
           shell: bash
           run: |
             git config --global \
               url."https://x-access-token:${KIT_TOKEN}@github.com/giuliogratz/shared_folders_kit".insteadOf \
               "https://github.com/giuliogratz/shared_folders_kit"
   ```

   È il passo che usa Stuff (`.github/workflows/ci.yml` e `release.yml`): con il
   secret vuoto viene saltato, quindi lo stesso workflow va bene se un giorno il
   kit diventa pubblico.

Il sintomo di un token scaduto o mancante è `fatal: could not read Username for
'https://github.com'` durante `pub get`.

## 3. Provare una modifica al kit senza pubblicarla

Copia `templates/tool/use_local_kit.py` in `tool/` dell'app e assicurati che
`pubspec_overrides.yaml` sia nel `.gitignore`:

```bash
python3 tool/use_local_kit.py            # usa ../shared_folders_kit
dart pub get                             # (o flutter pub get)
# ... lavori su kit e app insieme ...
python3 tool/use_local_kit.py --off      # torna al tag di GitHub
```

Lo script scrive l'override del pacchetto Flutter **solo** nei pubspec che usano
Flutter (pub tratta ogni override come una dipendenza, e un pacchetto Dart puro
non saprebbe risolvere quello Flutter).

Quando la modifica al kit è pronta: commit nel kit, `tool/bump_version.py`, tag
nuovo (`v0.2.1`), `ref:` aggiornato nell'app.

## 4. Il layout

Il punto che adatta il kit alla tua app. Elenca le cartelle (`''` è la radice) e
dì, dato un percorso relativo, se è un documento:

```dart
final layout = DataLayout(
  directories: ['', 'ricette', 'impasti'],
  accepts: (rel) {
    final name = SyncNames.baseName(rel);
    return switch (DataLayout.directoryOf(rel)) {
      '' => name == 'settings.json',
      _ => name.endsWith('.json'),
    };
  },
);
```

- Struttura **piatta**: ogni cartella elencata contiene file, non
  sottocartelle da esplorare (se ne servono altre, si elencano per nome).
- Non serve escludere nascosti, temporanei e copie degli editor: `isData` lo fa già.
- Il file di conflitto di Syncthing mantiene l'estensione
  (`ricetta.sync-conflict-…json`), quindi `accepts` lo lascia passare: è giusto,
  così finisce nei backup. Distinguilo dagli altri con `SyncNames.isConflict`
  (e dalle versioni già messe da parte, `….risolto`, con `SyncNames.isParked`).
  Per sistemare i conflitti da soli, e per le schermate con cui l'utente li rivede
  (`ConflictsTile`, `ConflictsPage`), vedi [CONFLITTI.md](CONFLITTI.md).

Nei pacchetti con più tipi di documento (come Stuff) conviene esporre il layout
come `static final` accanto al resto delle regole sui nomi (`Documents.layout`).

## 5. Controllare e aprire la cartella

> **Dal kit 0.2.0 tutta la sequenza di questa pagina (§5–§8) è già scritta**
> in `FolderSession` (nucleo, puro Dart) e, con le schermate, in
> `SharedFolderController` (§10). Questi paragrafi restano come spiegazione dei
> pezzi e per chi vuole usarli a mano; chi parte da zero può saltare al §10.

Si segue la sequenza di [PLAYBOOK.md §R7](PLAYBOOK.md). Lo scheletro:

```dart
Future<void> openFolder(String path, {bool explicit = false}) async {
  final probe = await FolderProbe.check(
    path,
    markers: ['.miaapp', 'ricette', 'settings.json'],
    seen: prefs.foldersSeen.contains(path),   // locale al dispositivo!
    explicit: explicit,
  );
  if (!probe.isOk) {
    enterUnreachable(probe);   // niente letture, scritture, osservatore
    return;
  }
  await createSubfoldersAndMarker(path);
  prefs.foldersSeen.add(path);
  await prefs.save();
  final signature = await FolderSignature.of(Directory(path), layout);
  final data = await store.loadAll();     // il tuo codice
  startWatcher(path);
}
```

Con `FolderStatus`: `missing`, `lostData`, `unreadable` → messaggi diversi
(`probe.detail` ha il motivo del sistema per `unreadable`).

## 6. Scrivere

Sempre `AtomicFile.writeString` / `writeBytes` (cartella già esistente; su Windows
la rinomina viene ritentata, PLAYBOOK §R1). Gli id usati come nome di file vanno
validati (niente `/`, `..`, caratteri strani): Stuff accetta
`[A-Za-z0-9][A-Za-z0-9_-]*`. Per il nome di una **cartella** scelta dall'utente
c'è `PathTools.isValidFolderName` (PLAYBOOK §R8).

## 7. Accorgersi dei cambiamenti

```dart
final watcher = FolderWatcher(Directory(path), layout)..start();
sub = watcher.changes.listen((paths) => reload());          // paths = percorsi relativi

Timer.periodic(const Duration(seconds: 5), (_) async {      // rete di sicurezza
  final now = await FolderSignature.of(Directory(path), layout);
  if (now != lastSignature) reload();
});
```

E una rilettura completa all'avvio e al ritorno in primo piano. Per le trappole
di ricarica (letture sovrapposte, testo in digitazione) leggi
[PLAYBOOK.md §R4](PLAYBOOK.md).

## 8. Backup

```dart
BackupService backups(int keep) => BackupService(
      layout: layout,
      prefix: 'fermento-backup-',   // un prefisso per app: i backup non si confondono
      keep: keep,
    );

final dir = Directory(prefs.backupDir ?? DeviceDirs(appName: 'Fermento')
    .defaultBackupDir(androidRoot: androidRoot));   // fuori dalla cartella dati
await backups(30).createIfChanged(dataDir: Directory(path), backupsDir: dir);
final list = await backups(30).list(dir);           // dal più recente
final result = await backups(30).restore(list.first.file, Directory(path));
```

- Controlla **tu** il concetto di "vuoto" dell'app prima di fare un backup o un
  ripristino (vedi PLAYBOOK §R5); il kit rifiuta solo le cartelle senza file dati.
- Rifiuta, nelle impostazioni, una cartella dei backup dentro i dati **e** una
  cartella dati dentro i backup: `PathTools.isInside` in entrambe le direzioni.
- `DeviceDirs(appName:, appSlug:)`: il nome per Linux (`appSlug`) è la cartella
  sotto `~/.local/share`.
- Prefissi consigliati: `stuff-backup-`, `fermento-backup-`, `granaio-backup-`.
- Un backup che sta **fuori** dalla cartella dei backup (o con un nome vecchio):
  `await BackupInfo.ofFile(file)` e poi `restoreBackup(info)` (sessione) o
  `restore(info.file, dir)` (servizio). `countRestorable(file)` dice quanti
  documenti dell'app contiene, senza scrivere niente.

## 9. Migrare da Hive o da JSON

Compito dell'app, non del kit. L'ordine che evita guai:

1. Prima di toccare qualcosa, **copia i vecchi dati** (Hive: la cartella del box;
   JSON: i file) in un posto sicuro.
2. Scrivi un importatore che legge i vecchi dati e scrive i **nuovi file nella
   cartella** con `AtomicFile`, **idempotente** (rilanciarlo non duplica).
3. Subito dopo: un backup (`create`) e una verifica a vista.
4. Tieni i vecchi dati finché l'utente non conferma; mai cancellarli in
   automatico.

## 10. Il pacchetto Flutter (schermate e Android)

Dopo i passi 1–8 (che valgono anche senza Flutter): la parte che l'utente vede.
Esempio completo e controllato: [`packages/flutter/example/main.dart`](../packages/flutter/example/main.dart).
Guida del pacchetto: [`packages/flutter/README.md`](../packages/flutter/README.md).

1. **Dipendenza** `shared_folders_flutter` (§1), con lo stesso `ref` del nucleo.
2. **Lanciatore**: copia `templates/tool/shared_folders_android_setup.py` in
   `tool/`; `flutter pub get`; `python3 tool/shared_folders_android_setup.py`
   (`--check` per verificare). Va rilanciato dopo aver rigenerato `android/` e
   dopo ogni cambio di versione del kit. Se `MainActivity` è già
   personalizzato lo script prova ad aggiungere una riga; se non ci riesce (o
   è in Java) dice cosa scrivere a mano e esce con codice 2.
3. **Il controller**: `SharedFolderController.create(...)` con il tuo layout,
   `BackupService`, il file segnaposto (`markerFile`) e i `markers` (percorsi che
   dimostrano che la cartella è inizializzata: **una cartella già vista e senza
   nessuno di questi viene giudicata svuotata**), `read` (legge i file e
   restituisce il modo di applicarli: la sessione scarta le letture
   superate), `hasData` e `onCleared`. Poi `await folder.start()`.
4. **`SharedFolders`** sopra `MaterialApp` (testi, icone, colori): serve perché
   i dialoghi vedano la stessa configurazione.
5. **La pagina giusta**: `folder.unreachable` → `UnreachablePage(host: folder)`;
   nessuna cartella scelta → la tua pagina di primo avvio (`StorageAccessCard` +
   `suggestedDataDir()` + `chooseDataDir`); altrimenti l'app. Una cartella *vuota
   ma raggiungibile* è un'app nuova: la tua procedura iniziale, con `RestoreCard`
   per chi ha già un backup.
6. **Impostazioni**: `BackupSettingsCard(host: folder)` e
   `showChangeFolderDialog(context, folder)`.
7. **Selettori del sistema (facoltativo)**. Il kit non importa nessun selettore
   di file: se l'app usa `file_selector` lo passa in `SharedFoldersConfig`.
   Con `pickFolder` il pulsante «Sfoglia» compare su **tutte** le piattaforme e
   sostituisce il selettore interno; con `pickBackupFile` le schede di backup
   offrono «Ripristina da un file…» (stesso ripristino, stessa conferma, stesso
   backup di sicurezza):

   ```dart
   import 'package:file_selector/file_selector.dart';

   SharedFoldersConfig(
     strings: const SharedFoldersStrings(appName: 'Fermento'),
     pickFolder: (context, {start}) =>
         getDirectoryPath(initialDirectory: start),
     pickBackupFile: (context, {start}) async {
       final f = await openFile(
         initialDirectory: start,
         acceptedTypeGroups: [
           const XTypeGroup(label: 'zip', extensions: ['zip']),
         ],
       );
       return f == null ? null : File(f.path);
     },
   )
   ```
8. **`.stignore` (facoltativo)**: `stignoreLines: const []` in
   `SharedFolderController.create` crea `.stignore` con la riga dei temporanei
   (PLAYBOOK §R1); un elenco di righe aggiunge le proprie.
9. **Lingua (facoltativo)**: l'italiano è quella predefinita. Per l'inglese
   `SharedFolderController.create(language: KitLanguage.english, …)` (testi
   della sessione) **e** `SharedFoldersConfig.english(appName: …)` (schermate:
   date e dimensioni comprese). Le eccezioni del nucleo hanno il testo in
   italiano, ma le schermate le traducono (`SharedFoldersStrings.explain`); i
   messaggi degli sviluppatori (`ArgumentError`, `StateError`) restano in italiano.
10. **Provalo su un telefono vero** (permesso "tutti i file", scegli cartella,
   scollega e ricollega la cartella, backup e ripristino): è la parte che non
   ho potuto verificare (vedi il README del pacchetto).

Un'app che ha già un proprio controller (come Stuff) non deve passare dalla
`FolderSession`: basta che dichiari `implements FolderHost` con i suoi membri.

## 11. Lista di controllo

- [ ] Ogni scrittura nella cartella passa da `AtomicFile`.
- [ ] `.stignore` creato (`stignoreLines`) e nomi di cartella scritti a mano
      validati (`isValidFolderName` / `firstInvalidNewSegment`).
- [ ] `FolderProbe` prima di ogni apertura **e** di ogni rilettura; stato "non
      raggiungibile" che non legge, non scrive, non avvia l'osservatore.
- [ ] `seen` salvato **fuori** dalla cartella sincronizzata.
- [ ] Watcher **e** firma periodica **e** rilettura al ritorno in primo piano.
- [ ] Letture sovrapposte gestite (la più recente vince).
- [ ] Backup fuori dai dati, mai di una cartella vuota, rotazione, ripristino
      con backup di sicurezza prima.
- [ ] Ripristino raggiungibile da "cartella vuota" e "non raggiungibile".
- [ ] File di conflitto segnalati all'utente.
- [ ] Su Android: percorsi reali, permesso "tutti i file" gestito (`StorageAccessCard`, script di installazione eseguito: `--check` dice "installato").
- [ ] `dart analyze` e test dell'app puliti **dopo** aver cambiato `ref:`.
