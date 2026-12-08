# Integrare il kit in un'app

Passi per Fermento, Granaio o qualsiasi altra app Flutter. Ordine consigliato:
**dipendenza → layout → controllo e apertura → scrittura → cambiamenti → backup**.
Tieni accanto [PLAYBOOK.md](PLAYBOOK.md) (le regole e i perché) e
[`packages/core/example/notes_demo.dart`](../packages/core/example/notes_demo.dart)
(tutto insieme, eseguibile).

## 0. Prima di tutto: pubblicare il kit (una volta)

La dipendenza è un tag di git, quindi il kit deve essere su GitHub col tag:

```bash
cd shared_folders_kit
git init -b main && git add . && git commit -m "Tappa 1: nucleo in puro Dart"
git remote add origin https://github.com/giuliogratz/shared_folders_kit.git
git push -u origin main
git tag v0.1.0 && git push origin v0.1.0
```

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
      ref: v0.1.0
```

Se l'app è divisa in più pacchetti (come Stuff), ogni pacchetto che importa il
kit lo dichiara **con lo stesso `url`, `path` e `ref`**: se differiscono, pub
non riesce a risolvere. Cambiare versione = cambiare `ref:` in tutti.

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

Quando la modifica al kit è pronta: commit nel kit, tag nuovo (`v0.1.1`),
`ref:` aggiornato nell'app.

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
  così finisce nei backup. Distinguilo dagli altri con `SyncNames.isConflict`.

Nei pacchetti con più tipi di documento (come Stuff) conviene esporre il layout
come `static final` accanto al resto delle regole sui nomi (`Documents.layout`).

## 5. Controllare e aprire la cartella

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

Sempre `AtomicFile.writeString` / `writeBytes` (cartella già esistente). Gli id
usati come nome di file vanno validati (niente `/`, `..`, caratteri strani):
Stuff accetta `[A-Za-z0-9][A-Za-z0-9_-]*`.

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

## 9. Migrare da Hive o da JSON

Compito dell'app, non del kit. L'ordine che evita guai:

1. Prima di toccare qualcosa, **copia i vecchi dati** (Hive: la cartella del box;
   JSON: i file) in un posto sicuro.
2. Scrivi un importatore che legge i vecchi dati e scrive i **nuovi file nella
   cartella** con `AtomicFile`, **idempotente** (rilanciarlo non duplica).
3. Subito dopo: un backup (`create`) e una verifica a vista.
4. Tieni i vecchi dati finché l'utente non conferma; mai cancellarli in
   automatico.

## 10. Lista di controllo

- [ ] Ogni scrittura nella cartella passa da `AtomicFile`.
- [ ] `FolderProbe` prima di ogni apertura **e** di ogni rilettura; stato "non
      raggiungibile" che non legge, non scrive, non avvia l'osservatore.
- [ ] `seen` salvato **fuori** dalla cartella sincronizzata.
- [ ] Watcher **e** firma periodica **e** rilettura al ritorno in primo piano.
- [ ] Letture sovrapposte gestite (la più recente vince).
- [ ] Backup fuori dai dati, mai di una cartella vuota, rotazione, ripristino
      con backup di sicurezza prima.
- [ ] Ripristino raggiungibile da "cartella vuota" e "non raggiungibile".
- [ ] File di conflitto segnalati all'utente.
- [ ] Su Android: percorsi reali, permesso "tutti i file" gestito.
- [ ] `dart analyze` e test dell'app puliti **dopo** aver cambiato `ref:`.
