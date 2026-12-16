# Cambiamenti

## 0.5.1 — il «conflitto sistemato» conta solo se c'è qualcosa da rivedere

Trovato provando la 0.5.0 su Android: una copia in conflitto **identica** al file normale
(succede spesso con Syncthing) veniva eliminata e contata come «conflitto sistemato: rivedilo»,
ma non restava nessuna versione da rivedere. L'avviso prometteva una cosa che la pagina non aveva.

- **`resolvedSinceSeen`** ora conta solo i documenti che hanno lasciato una versione messa da parte
  (`ConflictReport.toReview`, nuovo). `ConflictReport.resolved` non cambia: continua a contare ogni
  documento sistemato con una modifica sul disco.
- **`ConflictResolver.identicalRemoved`** (nuovo, non si azzera con `markSeen`) e
  **`ConflictReport.removedIdentical`**: quante copie identiche al file normale sono state eliminate.
  La copia che vince non conta (finisce al posto del file normale, non viene eliminata).
- **`ConflictsPage`** mostra, se ce ne sono, «Da quando l'app è aperta è stata eliminata 1 copia
  identica all'originale: non c'era niente da rivedere.» Così «nessuna versione messa da parte» non
  resta un mistero. Frase nuova `conflictsIdenticalRemoved(n)` in italiano e in inglese.
- 3 prove nuove nel nucleo (copia identica; copia che vince; contatori che non si sommano né si
  azzerano a sproposito), 4 mutazioni scoperte; 1 frase in più verificata nei testi.
- **Non cambia** niente nelle regole: chi vince, che cosa si mette da parte, che cosa si elimina.

## 0.5.0 — le schermate dei conflitti

`packages/flutter` guadagna le schermate per rivedere le versioni messe da parte dal
`ConflictResolver` della 0.4.0; `packages/core` due aggiunte piccole. Nessuna dipendenza nuova,
nessun membro nuovo in `FolderHost` (le schermate ricevono il resolver e la cartella dei dati).
Guida: [docs/CONFLITTI.md](docs/CONFLITTI.md).

- **`ConflictsTile`**: la riga per le impostazioni («Conflitti di sincronizzazione», con quante
  versioni sono messe da parte o «1 conflitto sistemato: rivedilo» in colore di avviso; aprendola si
  segnano come viste).
- **`ConflictsPage`**: l'elenco delle versioni messe da parte, con la spiegazione di che cosa sono
  (e che non entrano nei backup).
- **`ConflictDetailPage`**: le date di modifica delle due versioni, la differenza riga per riga
  (righe uguali omesse, «Mostra tutto il testo»), **Ripristina** (scambia con la versione in
  vigore) ed **Elimina**, ciascuno con la sua conferma. Una versione non valida si guarda ed elimina,
  non si ripristina. Ripristino ed eliminazione chiamano `onChanged` perché l'app rilegga i dati.
- **Testi** in italiano e in inglese (29 frasi nuove in `SharedFoldersStrings` e
  `SharedFoldersStringsEn`; la versione inglese *implementa* l'italiana, quindi non compila se ne
  manca una). Due icone nuove in `SharedFoldersIcons`: `conflict`, `delete`.
- **`LineDiff.fold`** (core): raggruppa il confronto in blocchi, le righe cambiate con un po' di
  contesto e il resto omesso («7 righe uguali»); un gruppo di una sola riga uguale non si omette.
  7 prove (una di proprietà su 200 casi casuali: i blocchi coprono tutte le righe, nell'ordine, e
  mostrano ogni riga cambiata) e 4 mutazioni scoperte (contesto di più o di meno, nessun taglio dei
  valori negativi, riga isolata omessa).
- **`ConflictResolver.currentDocument`** (core): la versione in vigore con la sua data di
  modifica (prima c'era solo `currentCanonical`, che ora la chiama).
- **`example/conflicts_demo.dart`**: un'app che crea da sola le copie in conflitto (due pulsanti:
  vince la copia / vince il file normale) per vedere le schermate senza Syncthing. Lo stesso
  scenario, in Dart puro, è stato eseguito: la copia più recente vince e il file normale si mette
  da parte; la copia più vecchia si mette da parte; il ripristino scambia.
- **Non verificato**: le schermate non sono mai state mostrate su uno schermo né toccate (nessuna
  prova di widget: non si può eseguire qui, e una prova scritta senza eseguirla darebbe falsa
  sicurezza). Analisi statica pulita contro i sorgenti di Flutter; i 9 test dei testi passano.

## 0.4.0 — conflitti di Syncthing sistemati dal kit

Solo `packages/core` (Dart puro, nessuna dipendenza nuova); `packages/flutter` ha la stessa
versione e cambia solo il `ref:`. La pagina di revisione per Flutter è nella 0.5.0. Guida:
[docs/CONFLITTI.md](docs/CONFLITTI.md).

- **`ConflictResolver`**: trova le copie `.sync-conflict-`, sceglie la versione con la data di
  modifica più recente (letta dal documento, non dal file; a parità, il contenuto canonico
  maggiore), mette da parte le altre come `….risolto` ed elimina solo le copie identiche a quella
  che vale. Legge, decide e scrive in una chiamata: se un file cambia nel frattempo si salta il
  documento e si riprova (l'utente che salva mentre si risolve non viene sovrascritto). Non
  lancia mai; non riprova all'infinito (`resetAttempts`); due chiamate insieme non si
  sovrappongono; due dispositivi ottengono gli stessi file con gli stessi nomi. Un file normale
  che vince non si riscrive; senza file normale non si fa rivivere un documento cancellato; un
  file normale non valido non si tocca.
- **Revisione**: `parked`, `restore` (scambia con la versione in vigore, quindi si può annullare;
  la versione ripristinata è sempre la più recente, anche con l'orologio indietro), `discard`,
  `currentCanonical`, contatore `resolvedSinceSeen`/`markSeen`.
- **`ConflictCodec`** (parse, restamp, describe, isImmutable, merge): ciò che l'app sa dei suoi
  documenti. **`JsonConflictCodec`** per i documenti JSON con un campo data di modifica.
- **`LineDiff`**: differenza riga per riga fra due testi.
- **`SyncNames`**: `parkedSuffix`, `isParked`, `isOpenConflict`, `conflictOriginal` (dal nome di
  una copia o di una versione messa da parte al documento, anche per copie di copie).
  `isConflict` non cambia: riconosce ancora anche i `.risolto`.
- **Differenze da Granaio** (che ha fatto da modello): legge-decide-scrive in una chiamata
  (provato che nel codice di Granaio una modifica dell'utente fra lettura e sistemazione veniva
  sostituita dalla versione vecchia), nomi deterministici delle versioni messe da parte, ripristino
  che scambia, niente file riscritto quando vince il normale, niente documenti che rivivono. I nomi
  dei `.risolto` sono compatibili. Vedi la guida.
- Prove: 46 nuove in `packages/core/test` (`conflicts_test.dart` 36, `line_diff_test.dart` 8, 2 in
  `sync_names_test.dart`); 15 mutazioni del codice (togliere una regola) fanno fallire il test
  che la copre. **Non verificato**: Syncthing reale, Android.
- **Prima prova dei test del nucleo su Windows** (`dart test`, SDK reale): 296 su 303 verdi, fra
  cui tutti i nuovi. I 7 rossi erano in `folder_session_test.dart` e dipendevano dai test, non dal
  codice: Windows non permette di rinominare né cancellare una cartella osservata con
  `Directory.watch` (5 test che fanno «sparire» la cartella; ora usano un osservatore finto su
  Windows, `vanishable: true`, e l'osservatore vero resta provato in `folder_watcher_test.dart`) e
  `BackupService.list` restituisce il percorso con `\` davanti al nome del file mentre `create` usa
  `/` (2 confronti di testo, ora fra `Uri`). Sistemati: poi **tutti i test del nucleo passano su Windows** (riprovato dall'autore del progetto).

## 0.3.4 — `key.properties` scritto da Android Studio

Solo `templates/tool/android_keystore.py` (come la 0.3.3: copia il file in `tool/` o
`scaffold_app.py ... --force`); i pacchetti Dart sono identici.

- **`--secrets` non trovava la chiave.** `key.properties` creato da Android Studio ha i
  percorsi Windows nel formato dei file `.properties`: `storeFile=C\:\\Users\\nome\\chiave.jks`
  vuol dire `C:\Users\nome\chiave.jks`. Lo script lo leggeva alla lettera e cercava
  un percorso inesistente dentro `android/`. Ora `key.properties` si legge come fa
  Gradle (`java.util.Properties`): `=`, `:` o spazio come separatore, commenti `#`/`!`,
  righe continuate con `\`, `\:`, `\=`, `\\` e `\uXXXX`. Un percorso assoluto si usa com'è.
  Confrontato con `java.util.Properties` vero su un campione di righe difficili
  (identico). Se il file non c'è, il messaggio mostra il percorso già interpretato.
- L'errore di `keytool` (password o alias sbagliati) non mostra più le righe
  «Picked up JAVA_TOOL_OPTIONS…» della JVM al posto del vero messaggio. Provato con un
  `keytool` vero: password giusta (con `=` e `:`) e password sbagliata.
- Prove: 3 nuove in `templates/tool/test_release_tools.py`.

## 0.3.3 — chiave di firma già creata, secrets mai messi

Solo strumenti di rilascio (`templates/tool/android_keystore.py`): i pacchetti Dart
sono identici alla 0.3.2. Per averlo in un'app già integrata, copia il file in
`tool/` o rilancia `scaffold_app.py ... --force`.

- **Una release Android firmata con la chiave di debug.** Con la chiave già creata ma
  i secrets mai messi su GitHub, la CI firma con la chiave di debug del runner (nuova
  a ogni esecuzione) e l'app non si aggiorna più: «App non installata». Prima non
  c'era modo di rifare `github-secrets.txt` senza creare una chiave nuova, e il
  kit rifiuta (giustamente) di sovrascriverne una. Ora `android_keystore.py
  --secrets` rilegge `key.properties` e la `.jks`, controlla (se trova `keytool`) che
  password e alias aprano la chiave, rifà `github-secrets.txt` e non tocca la chiave. Si
  ferma con un messaggio chiaro se manca `key.properties`, se il `.jks` indicato non
  c'è o se la password della chiave è diversa da quella dell'archivio (il workflow ne
  usa una sola). Il messaggio «esiste già una chiave» indica ora `--secrets`.
- docs/RILASCIO.md: nuova voce in «Se la release fallisce» per «App non installata»
  (come riconoscere una firma di debug con `keytool -printcert`).
- Prove: 6 nuove in `templates/tool/test_release_tools.py`. **Non provato:** `keytool`
  vero (nelle prove è finto) e una vera release su GitHub.

## 0.3.2 — «Duplicate resources» nella release Android di Granaio

Cambia lo script Android del pacchetto `shared_folders_flutter`
(`tool/android_setup.py`, lanciato da `tool/shared_folders_android_setup.py`): per
averlo l'app deve portare **entrambi** i `ref` del kit a `v0.3.2`
(`shared_folders_core` è identico alla 0.3.1).

- **`color/ic_launcher_background` definito due volte.** La release Android di
  Granaio si fermava in Gradle (`:app:packageReleaseResources`, dopo sei minuti)
  perché `android/app/src/main/res/values/colors.xml` aveva già quel colore e il
  kit aggiungeva `values/ic_launcher_background.xml`. Ora, copiando
  `android_overlay/res/`, lo script toglie le definizioni dello stesso colore
  dagli altri file della stessa cartella `values/` (anche nella forma `<item
  name="…" type="color">`) e le copie della stessa icona con un'altra estensione
  (`ic_launcher.webp` accanto a `ic_launcher.png`). Ogni cosa tolta è stampata
  («tolto …»); altri colori, altre risorse e le cartelle con qualificatore
  (`values-night`) non si toccano; rilanciato non cambia più niente.
- Prove: 3 nuove in `packages/flutter/tool/test_android_setup.py`; tolta a turno
  ciascuna delle due correzioni, la prova corrispondente fallisce.
  **Non provato:** una vera build Gradle (qui non c'è Android).

## 0.3.1 — la prima release di Granaio ha rotto tre cose negli strumenti di rilascio

Nessun cambiamento nei pacchetti Dart (`shared_folders_core`/`_flutter` sono
identici alla 0.3.0: un'app che li usa non deve cambiare `ref`). Cambiano i
modelli e gli script che `tool/scaffold_app.py` installa nelle app: per
portarli in un'app già integrata, `scaffold_app.py ... --force` e `git diff`
(docs/RILASCIO.md, «Se la release fallisce»).

- **Windows, `unzip: command not found`.** Dall'immagine `windows-latest` del
  7 dicembre 2026 Git Bash non ha più `unzip` e `subosito/flutter-action` lo
  usa per decomprimere Flutter: il job Windows si fermava prima di compilare.
  Non è un errore dell'integrazione né del kit: colpisce qualunque app (anche
  Stuff). Il job Windows ha ora il passo «unzip per Git Bash», che se `unzip`
  manca ne installa nel PATH un sostituto minimo (`7z`, poi Python, poi
  PowerShell) e lo prova prima del download di Flutter; se `unzip` c'è non fa
  niente.
- **`android_release.py` troppo rigido.** Pretendeva la riga esatta
  `signingConfig = signingConfigs.getByName("debug")`: con un `android/` già nel
  repository e già modificato falliva. Ora sostituisce la riga `signingConfig`
  del blocco `release` qualunque cosa contenga (anche su più righe), la aggiunge
  se manca (o aggiunge `release { }`), toglie un blocco `signingConfigs` scritto
  a mano che definisce già «release», stampa «nota: ...» per ogni cosa non
  ovvia che ha cambiato, controlla il risultato prima di scrivere e, se non
  capisce il file, lo lascia com'era e mostra il blocco `buildTypes`.
- **Icone mancanti, scoperte tardi.** `icons_install.py --check` (nuovo) verifica
  `assets/icon/<nome>.ico` e le sei PNG, elenca cosa c'è e segnala le
  maiuscole sbagliate; i job Windows e Linux lo eseguono per primi, prima di
  scaricare Flutter. Prima il Linux moriva con `cp: cannot stat` dopo dieci
  minuti di compilazione.
- **`scaffold_app.py`** rifiuta un `name:` del pubspec che non sia un nome di
  pacchetto Dart (minuscole, cifre, `_`): con `Granaio` la CI avrebbe cercato
  `Granaio_*.png` e `flutter create --project-name Granaio` sarebbe fallito.
- Prove: `tool/test_workflows.py` (nuovo: struttura dei workflow e logica del
  passo `unzip` eseguita con bash su Linux), 12 prove nuove in
  `templates/tool/test_release_tools.py` (9 sulla firma, 3 sulle icone), 1 in `tool/test_scaffold_app.py`.
  **Non provato:** un runner Windows vero (Git Bash, `cygpath`, `7z.exe`) e
  l'esecuzione dei workflow su GitHub.

## 0.3.0 — correzioni e aggiunte dalle prove di Fermento

Solo aggiunte e correzioni compatibili: le app ferme a `v0.2.0` (o `v0.1.0`)
continuano a funzionare senza toccare niente. `FolderHost` non ha membri nuovi
(un'app che lo dichiara con `implements` compila come prima).

**Correzioni (`shared_folders_core`)**

- `AtomicFile`: la rinomina viene **ritentata** (5 tentativi, attesa 40 ms × n;
  `renameAttempts`/`renameWait`, o `attempts:`/`wait:` per chiamata): su Windows un
  file aperto da antivirus o Syncthing fa fallire la rinomina per pochi istanti.
  La pulizia del temporaneo non lancia mai e **non nasconde** l'errore originale
  (prima, una `delete` fallita lo sostituiva). Vale per `writeBytes` e
  `writeString`. I guasti si simulano con i parametri `renameFile`/`deleteFile`
  (solo per i test).
- `FolderSession`: l'osservatore delle cartelle dava un errore non gestito
  (`onError` mancante: eccezione non gestita che fa cadere l'app). Ora si butta
  l'osservatore, si guarda subito la cartella (sparita → «non raggiungibile») e un
  nuovo osservatore parte al giro successivo. Se l'osservatore non parte
  (`FileSystemException`, limiti del sistema) si va avanti con la sola impronta
  (`isWatching`); se non parte perché la cartella è appena sparita, «non
  raggiungibile». Una riapertura che fallisce a ogni giro non riaccende più
  l'interfaccia ogni 5 secondi.
- `FolderWatcher`: su Linux cancellare una cartella osservata chiudeva il flusso
  in silenzio: ora emette un errore (uno solo per guasto) e `failed` diventa
  vero. `start()` o riesce del tutto o non lascia osservazioni a metà. La classe è
  ora `base` (i test la sostituiscono con una finta).
- `FolderSession.restoreBackup` e `restoreIntoNewFolder` controllano lo zip
  **prima** di toccare qualcosa: non è uno zip → `FormatException`; non contiene
  documenti dell'app → `NothingToRestoreException`; in entrambi i casi niente
  backup di sicurezza e niente cartella creata.
- `PathTools.isInside` confronta anche i percorsi reali (collegamenti simbolici,
  giunzioni; se il percorso non esiste si risolve la parte che esiste) e il
  prefisso `\\?\` di Windows; basta uno dei due confronti per dire «dentro».
- `DeviceDirs.exportDir` su Windows usa `%USERPROFILE%\Downloads` solo se esiste,
  altrimenti il profilo (come già su Linux). Limiti documentati: Download
  spostato (registro) e Documenti di OneDrive (`suggestedDataDir` non usa
  Documenti).

**Aggiunte (`shared_folders_core`)**

- `PathTools.isValidFolderName` (regole di Windows su tutti i sistemi: caratteri
  vietati e di controllo, `.`/spazio finale, `CON`/`NUL`/`COM1`… anche con
  estensione) e `PathTools.firstInvalidNewSegment` (per i percorsi scritti a
  mano: giudica solo gli elementi che non esistono ancora). Usate da
  `chooseDataDir` e `setBackupDir` (`FolderMessages.invalidFolderName`).
- `StIgnore.ensure`: crea `.stignore` **solo se manca**, con `.*.tmp-*` e le righe
  dell'app; non sovrascrive mai, non lancia mai. `FolderSession(stignoreLines:)`
  lo fa a ogni apertura (con `null`, il predefinito, non tocca niente).
- `BackupInfo.ofFile` e `BackupService.countRestorable`: ripristino da uno zip
  qualunque (fuori dalla cartella dei backup).
- Inglese: `FolderMessagesEn` (implementa `FolderMessages`: non compila se manca
  una frase), `KitLanguage` e `FolderMessages.forLanguage`, `formatWhenEn`,
  `formatBytesEn`. L'italiano resta la lingua predefinita.
- `FolderSession(watcherFactory:)` (solo per i test).

**`shared_folders_flutter`**

- `SharedFoldersConfig.pickFolder`: «Sfoglia» su tutte le piattaforme, al posto
  del selettore interno (`chooseFolder` fa la scelta). `pickBackupFile`:
  «Ripristina da un file…» in `BackupSettingsCard` e `RestoreCard` (stessa
  conferma, stesso backup di sicurezza, stessi controlli del ripristino normale).
  Il kit non importa `file_selector`: lo passa l'app. Senza i ganci non cambia
  niente.
- «Nuova cartella» del selettore e i dialoghi dei percorsi rifiutano i nomi non
  validi (`SharedFoldersStrings.invalidFolderName`).
- `SharedFoldersStringsEn` e `SharedFoldersConfig.english(...)`;
  `SharedFolderController.create(language:, stignoreLines:)`. I testi sono in
  `strings.dart`, senza Flutter. Gli errori del nucleo si traducono in
  `SharedFoldersStrings.explain` (in italiano non si vede più
  «FormatException:»).
- Prove dei testi: `test/strings_test.dart` (9).

**Non verificato**: Windows (rinomina ritentata, errori dell'osservatore, nomi
corti 8.3 e `\\?\`, Download/OneDrive) e le schermate Flutter (mai mostrate né
toccate: solo analisi statica).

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
