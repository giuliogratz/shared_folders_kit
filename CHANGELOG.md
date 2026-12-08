# Cambiamenti

## 0.2.0 — tappa 2: logica della cartella e pacchetto Flutter

Solo aggiunte: le app ferme a `v0.1.0` continuano a funzionare (Stuff è ancora lì).

**`shared_folders_core`**

- `FolderSession`: la logica di `AppController` di Stuff senza l'interfaccia
  (apertura dopo il controllo, stato "non raggiungibile" con ripresa
  automatica, osservatore + impronta + letture sovrapposte, backup automatico e
  manuale, ripristino con backup di sicurezza, cambio cartella con rifiuto delle
  cartelle già usate e svuotate). 24 prove, con cartelle vere, scollegate e
  ricollegate nel test.
- `FolderPrefs`: preferenze del dispositivo in JSON (mai un'eccezione in
  lettura; conserva le chiavi sconosciute; scrittura atomica).
- `DeviceDirs.prefsFile` e `DeviceDirs.suggestedDataDir`.
- `formatWhen` e `formatBytes` (testi italiani per le schermate dei backup).

**`shared_folders_flutter`** (nuovo)

- `SharedFolderController` (la sessione come `ChangeNotifier`) e `FolderHost`.
- Schermate: `UnreachablePage`, `showChangeFolderDialog`, `pickFolder`,
  `StorageAccessCard`, `BackupSettingsCard`, `RestoreCard`, dialoghi di scelta e
  conferma del backup. Testi, icone e colori configurabili (`SharedFolders`).
- Ponte Android: `SharedFoldersAndroid` (Dart), `SharedFoldersPlugin.kt.tmpl`
  (Kotlin), `tool/android_setup.py` (installazione idempotente: Kotlin,
  `MainActivity`, manifest) e il lanciatore `templates/tool/shared_folders_android_setup.py`.
- **Non eseguito su un dispositivo né compilato con Gradle.**

**Rilascio (tappa 3)**

- `templates/`: `ci.yml` e `release.yml` (da quelli di Stuff, con nome, id e
  versione di Flutter come parametri), `install.sh` per Linux e gli script
  `android_keystore.py`, `android_release.py`, `make_icons.py` (da un solo PNG
  quadrato: icone Windows, Linux e Android adattive), `icons_install.py`,
  `app_paths.py`.
- `tool/scaffold_app.py`: li installa in un'app (non sovrascrive; `--force`,
  `--dry-run`; stampa le righe mancanti di `.gitignore`).
- `docs/RILASCIO.md` e `docs/FERMENTO_GRANAIO.md`.
- `android_setup.py` copia anche `android_overlay/res` (le icone).

**Strumenti**

- `tool/bump_version.py` (versioni e `ref:` in un colpo), `check.sh` /
  `check.ps1` che gestiscono il pacchetto Flutter e le prove Python, un job
  `flutter` nella CI.
- `use_local_kit.py` conosce il pacchetto Flutter (e non lo scrive nei pacchetti
  Dart puri: pub tratta gli override come dipendenze).

## 0.1.0 — tappa 1: nucleo in puro Dart

Estratto da Stuff (dove era `packages/exchange` e `packages/storage_files`) e
reso indipendente dai suoi tipi di documento.

- `ZipReader`, `ZipWriter`, `Crc32` (invariati).
- `AtomicFile`: scrittura atomica, con data di modifica opzionale. Il
  ripristino da backup ora scrive anch'esso in modo atomico (prima usava un
  file `.restore-tmp` visibile).
- `SyncNames`: riconosce anche i file temporanei di Syncthing su Windows
  (`~syncthing~…`).
- `DataLayout`: quali file sono dati dell'app (sostituisce `Documents.kindOfPath`
  e compagnia nelle parti che non sono specifiche di Stuff).
- `FolderSignature`: l'impronta della cartella. **Comprende i file di
  conflitto**, che l'impronta di Stuff ignorava: ora un conflitto nuovo fa
  rileggere i dati.
- `FolderProbe`: il controllo "sparita / svuotata / illeggibile". Prova anche a
  elencare la cartella: una cartella senza permessi ora risulta `unreadable`
  invece di sembrare vuota.
- `FolderWatcher` (era `DataWatcher`): parametrizzato da `DataLayout`.
- `BackupService`: ora è un'**istanza** (layout, prefisso, quanti tenere),
  l'istante è un `DateTime` UTC, **rifiuta le cartelle senza dati**
  (`NothingToBackupException`; `createIfChanged` restituisce `null`) e il
  controllo "backup dentro la cartella dati" ignora le maiuscole su Windows.
- `PathTools`, `DeviceDirs` (da `AppController.expandPath` e `LocalDirs`).
