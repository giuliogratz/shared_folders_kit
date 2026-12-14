# Playbook: dati in una cartella sincronizzata

Le regole che Stuff ha imparato (alcune a proprie spese) tenendo i dati in una
cartella di file sincronizzata da Syncthing, tra Android, Linux e Windows.
Valgono per qualsiasi app costruita così. Per ogni regola: **cosa**, **perché**,
**dove sta nel kit**. Da leggere prima di scrivere codice che tocca la cartella.

Le parti segnate *(non verificato)* sono cose che non ho potuto provare.

## 1. Il modello

- I dati **sono la cartella**: un file per entità, nome = id, formato leggibile
  da una persona (in Stuff: Markdown con frontmatter YAML). Niente database come
  fonte di verità. Un indice o una cache vanno bene, ma si devono poter
  cancellare e ricostruire dai file.
- Syncthing è un **altro programma che scrive e legge nella stessa cartella**,
  in qualsiasi momento, anche mentre l'app è aperta o chiusa. Ogni regola qui
  sotto discende da questo.
- Lo stato dell'app **per dispositivo** (quale cartella si usa, quali cartelle
  si sono già aperte, dove stanno i backup, le preferenze) sta **fuori** dalla
  cartella sincronizzata, nella cartella privata dell'app. Se ci finisse dentro,
  un dispositivo imporrebbe agli altri il proprio percorso.

## 2. Le regole

### R1. Scrivere sempre in modo atomico
File temporaneo nella stessa cartella, poi rinomina: `AtomicFile`. Chi legge nel
frattempo (Syncthing che sincronizza, l'osservatore, un altro dispositivo) vede
il file vecchio o quello nuovo, mai uno a metà. Il temporaneo ha un nome nascosto
(`.nota.md.tmp-1a2b3c`) e ogni lettura lo ignora.

Vale anche per il **ripristino** da backup: il primo ripristino di Stuff scriveva
`nota.md.restore-tmp` (non nascosto) e poteva farsi vedere da Syncthing. Ora
passa da `AtomicFile`.

Su Windows, rinominare sopra un file che un altro programma ha aperto (antivirus,
indicizzazione, Syncthing che lo sta leggendo) fallisce con «accesso negato» o
«violazione di condivisione», di solito per pochi istanti. `AtomicFile` ritenta
la rinomina **5 volte, aspettando 40 ms × n** (40, 80, 120, 160: meno di mezzo
secondo nel caso peggiore; si cambia con `AtomicFile.renameAttempts` e
`renameWait`, o per una sola chiamata con `attempts:` e `wait:`). Se alla fine
ancora non riesce lancia l'errore **originale**; il temporaneo si toglie in modo
che non possa mai nascondere quell'errore (se anche la cancellazione fallisce, il
temporaneo resta: è nascosto, e lo si può ignorare). L'app deve comunque gestire
l'errore di scrittura (messaggio e nuovo tentativo), non ignorarlo.

*(Non verificato)* I tentativi sono provati con una rinomina finta che fallisce
(Linux); **su Windows non ho potuto provare né l'errore vero né se 5 tentativi
bastano**. Se un salvataggio fallisce ancora a caso, alza `renameAttempts`.

**`.stignore`.** I temporanei durano un istante, ma se Syncthing li vede in quel
momento li copia sugli altri dispositivi, e se l'app si interrompe prima della
rinomina restano per sempre. Con `FolderSession.stignoreLines` (o
`SharedFolderController.create(stignoreLines: …)`) la sessione crea, **solo se
manca**, il file `.stignore` nella cartella dei dati con la riga `.*.tmp-*` (più
quelle che l'app aggiunge). Non lo sovrascrive mai e non lancia mai: un
`.stignore` scritto a mano resta com'è, anche senza quella riga. `.stignore` non
viene mai sincronizzato, quindi va creato su ogni dispositivo: per questo lo fa
l'app a ogni apertura. Non è un dato dell'app (nascosto: né `FolderSignature` né i
backup né `FolderProbe` lo contano). Se l'utente lo cancella apposta, torna al
prossimo avvio.

### R2. Ignorare ciò che non è un tuo documento, segnalare i conflitti
`SyncNames` + `DataLayout.isData`:

- si ignorano in silenzio i file che iniziano per `.` (nascosti; i temporanei di
  Syncthing e delle scritture atomiche), per `~syncthing~` (i temporanei di
  Syncthing su Windows) e che finiscono per `~` (copie degli editor);
- i file `*.sync-conflict-*` sono **dati dell'utente**: si salvano nei backup, si
  **segnalano** all'utente, e non si caricano come se fossero un documento
  normale (sarebbe un id duplicato). Il kit li riconosce (`SyncNames.isConflict`)
  e il watcher li riferisce anche se l'estensione fosse imprevista. Dalla 0.4.0 il
  kit sa anche **sistemarli** (`ConflictResolver`: vince la versione più recente,
  le altre si conservano come `.risolto` e si rivedono): vedi
  [CONFLITTI.md](CONFLITTI.md). Il formato dei documenti e la descrizione per
  l'utente restano dell'app (`ConflictCodec`); le schermate per rivederli
  (dalla 0.5.0, in `shared_folders_flutter`) sono già pronte.

### R3. Una cartella sparita non è una cartella vuota
Disco NTFS non montato, scheda SD estratta, cartella spostata, Syncthing che ha
svuotato tutto: il punto di mount **vuoto** sembra una cartella nuova. Se l'app la
tratta come tale parte la procedura guidata, scrive file nel posto sbagliato e,
peggio, il backup automatico salva una cartella vuota.

`FolderProbe.check` decide, **prima di ogni apertura e di ogni rilettura**:

| Cartella | Mai usata (`seen: false`) | Già usata (`seen: true`) |
|---|---|---|
| non esiste | `missing` (ok solo se l'utente l'ha appena scelta: `explicit: true`) | `missing` |
| esiste, vuota | `ok` (cartella nuova) | `lostData` |
| esiste, con dati (un *marker*) | `ok` | `ok` |
| non si riesce a elencarla | `unreadable` | `unreadable` |

`seen` è l'elenco, **locale al dispositivo**, delle cartelle già aperte (in Stuff:
`data_dirs_seen` in `prefs.json`). I *marker* sono i percorsi la cui presenza
dimostra che la cartella è inizializzata (la sottocartella dei dati, il file
delle impostazioni, e un file segnaposto che l'app scrive per primo, in Stuff
`.stuff`).

Nello stato "non raggiungibile" l'app **non legge, non scrive e non avvia
l'osservatore** (altrimenti creerebbe le sottocartelle nel punto di mount), mostra
una pagina chiara con tre azioni — *Riprova*, *Scegli un'altra cartella*, *Usa
come cartella nuova* (con conferma) — e **ricontrolla da sola** ogni pochi
secondi: appena la cartella torna, riparte. Offri anche, qui, il **ripristino da
un backup** (vedi R5).

### R4. Vedere i cambiamenti: tre livelli, perché ognuno da solo sbaglia
1. **`FolderWatcher`** — veloce, dice *quali* file. Ma l'osservazione di cartelle
   dipende dal sistema e **può perdere eventi**; su Android in particolare può non
   vedere le modifiche che Syncthing fa dal suo processo.
2. **`FolderSignature` confrontata ogni ~5 secondi** — economica (solo `stat`),
   dice *se* è cambiato qualcosa. È quella che garantisce che prima o poi ci si
   accorga di tutto.

   Se l'osservatore del sistema si ferma (cartella cancellata o spostata,
   risorse esaurite) il flusso `FolderWatcher.changes` emette un **errore**:
   `FolderSession` lo gestisce (senza, sarebbe un'eccezione non gestita che fa
   cadere l'app), butta l'osservatore, guarda subito la cartella (sparita →
   «non raggiungibile»; presente → rilettura se serve) e **ne riavvia uno nuovo
   al giro successivo**. Se l'osservatore non parte (limite di inotify…) si va
   avanti con la sola firma, con qualche secondo di ritardo (`isWatching` dice se
   gli eventi arrivano). Su Linux cancellare una cartella osservata chiude il
   flusso senza un errore: il kit lo trasforma in un errore. *(Non verificato su
   Windows: lì il sistema può rifiutarsi di cancellare una cartella osservata, e
   «Directory watcher closed unexpectedly» è l'errore atteso; il comportamento è
   lo stesso.)*
3. **Rilettura completa all'avvio e quando l'app torna in primo piano.**

Due trappole di ricarica, entrambe capitate in Stuff:

- **Letture sovrapposte.** Una rilettura partita *prima* di un salvataggio può
  finire *dopo* quella che lo include e cancellarlo dalla vista fino al giro
  successivo. Rimedio: un contatore di generazione; vale solo l'ultima lettura
  avviata (`_reloadGen` nel controller di Stuff). E si calcola la firma **prima**
  della lettura: se qualcosa cambia nel frattempo, il giro dopo se ne accorge.
- **Il polling ricarica mentre l'utente scrive.** Il testo che si sta digitando
  (un commento, un campo) non deve dipendere dai dati ricaricati, né perdersi se
  l'utente chiude la pagina senza inviare.

### R5. Backup
`BackupService`. Le regole, tutte pagate:

- **Fuori dalla cartella dati e non sincronizzati**, ognuno sul proprio
  dispositivo: altrimenti ogni dispositivo sincronizza e moltiplica i backup
  degli altri. Il kit rifiuta una cartella dei backup dentro i dati (e, nell'app,
  conviene rifiutare anche il contrario).
- **Uno zip con gli stessi file della cartella**, quindi apribile con qualsiasi
  programma e ripristinabile a mano.
- **Mai un backup di una cartella senza dati** (`NothingToBackupException`): con
  la rotazione, un backup vuoto spinge fuori i buoni, e succede proprio quando i
  dati spariscono per un guaio di sincronizzazione, cioè quando i backup servono
  di più. Anche l'app dovrebbe controllare il *suo* concetto di "vuoto" (in Stuff:
  nessuna area e nessun elemento caricati, anche se `settings.yaml` c'è).
- **Rotazione** (`keep`, 30 in Stuff) e **automatico**: al massimo uno ogni ~20
  ore, controllo ogni ora, solo se i dati sono cambiati (`createIfChanged`);
  mai per disturbare l'utente (gli errori si ignorano e si riprova dopo).
- **Il ripristino non cancella**: sovrascrive i file con lo stesso nome e lascia
  gli altri (per un ripristino pulito, una cartella vuota). Un'app che vuole una
  cartella *identica* al backup deve cancellare lei i file in più: non è nel kit. Salta e segnala le
  voci con percorsi pericolosi (`../`), non pertinenti al layout o con CRC
  sbagliato, senza fermarsi.
- **Prima di ripristinare sopra dati esistenti, fai un backup dello stato
  attuale** (così anche il ripristino si annulla). Con la cartella vuota non c'è
  nulla da proteggere.
- **Ripristino da un file qualunque.** Un backup può stare fuori dalla cartella dei
  backup (copiato da un altro computer, o fatto da una versione precedente
  dell'app con un nome diverso). Si apre con un selettore di file dell'app
  (`SharedFoldersConfig.pickBackupFile`) e si trasforma con `BackupInfo.ofFile`;
  poi è un ripristino normale (`restoreBackup`: stessa conferma, stesso backup di
  sicurezza, stessi controlli: solo i documenti del layout). Prima di toccare
  qualcosa la sessione controlla lo zip (`BackupService.countRestorable`): se non
  è uno zip lancia `FormatException`, se non contiene documenti dell'app
  `NothingToRestoreException`, **senza** backup di sicurezza né modifiche. Il kit
  **non** elenca i vecchi nomi (`FermentoRecipes_*.zip`): `list` riconosce solo
  `<prefisso><aaaammggHHMMSS>.zip`. Se servono, o si rinominano, o li apre
  l'utente con «Ripristina da un file…».
- **Il ripristino deve essere raggiungibile proprio dove serve**: nella schermata
  "cartella vuota" e in quella "cartella non raggiungibile". Senza, l'utente con i
  dati spariti deve cambiare cartella e arrangiarsi (è la richiesta da cui è nata
  `RestoreCard` in Stuff).
- Cartella predefinita (`DeviceDirs.defaultBackupDir`): Linux
  `~/.local/share/<app>/backup`; Windows `%LOCALAPPDATA%\<App>\backup`; Android
  `<memoria>/<App>-backup`, accanto ai dati: sopravvive alla disinstallazione e si
  vede da un gestore di file.
- Limiti: l'archivio si costruisce in memoria (documenti di testo sì, foto o video
  no), niente ZIP64 (65 535 voci) né cifratura. Due backup nello stesso secondo
  hanno lo stesso nome.

### R6. Android
- Si usano **percorsi reali** (`/storage/emulated/0/...`), non l'accesso ai
  documenti di sistema (SAF, `content://`): Syncthing e l'app vedono lo stesso
  file system e la libreria standard di Dart funziona senza ponti.
- Serve il permesso **"Accesso a tutti i file"** (`MANAGE_EXTERNAL_STORAGE`, da
  Android 11) e quelli classici fino ad Android 10. Google Play lo concede solo
  ad app che ne hanno davvero bisogno: va bene per un'app installata a mano. Senza
  il permesso l'app non può leggere la cartella: l'app deve dirlo chiaramente e
  offrire il pulsante che apre le impostazioni (in Stuff, la scheda di accesso ai
  file della scelta cartella).
- Nell'app **niente plugin di terzi**: un piccolo strato Kotlin scritto a mano
  (un `MethodChannel`), copiato nel progetto da uno script, perché la cartella
  `android/` si genera con `flutter create` e non è nel repository. Per le app
  del kit è `shared_folders_flutter` (`SharedFoldersPlugin.kt` +
  `tool/android_setup.py`, parametrizzato dal `namespace` dell'app); Stuff ha
  ancora il suo, con più funzioni (promemoria, condivisione).
- *(Non verificato da me)* Android non è mai stato compilato né provato nel mio
  ambiente: ogni cosa su Android è stata provata solo dall'autore su un telefono.

### R7. La sequenza all'apertura
1. `FolderProbe.check(...)`. Se non è `ok`: stato "non raggiungibile" (R3), **stop**.
2. Crea le sottocartelle e il file segnaposto; aggiungi il percorso a `seen`
   (e salvalo).
3. Prima la **firma**, poi la **lettura**.
4. Avvia il **watcher** (e il controllo periodico della firma).
5. Con i dati vuoti e senza `seen` precedente: procedura guidata, **con** il
   ripristino da backup.

Alla chiusura o al cambio di cartella: ferma il watcher *prima* di aprire il nuovo
percorso, e non fare backup mentre una lettura o un ripristino sono in corso.

### R8. Nomi di cartella e percorsi, su tutti i sistemi
- **`PathTools.isValidFolderName(nome)`**: le regole più severe fra Linux, Android
  e Windows, uguali ovunque (la cartella finisce sincronizzata anche su Windows):
  non vuoto, né `.` né `..`; nessuno fra `\ / : * ? " < > |` e nessun carattere di
  controllo; non finisce con `.` o spazio; non è `CON`, `PRN`, `AUX`, `NUL`,
  `COM1`–`COM9`, `LPT1`–`LPT9` (con o senza estensione, in ogni combinazione di
  maiuscole). Lo usano il selettore interno («Nuova cartella») e, per i percorsi
  scritti a mano, `PathTools.firstInvalidNewSegment`: giudica solo gli elementi
  **che non esistono ancora** (le radici e le cartelle già create no), ed è
  chiamata da `chooseDataDir`, `setBackupDir` e dai due dialoghi.
- **`PathTools.isInside`** confronta i percorsi **due volte**: come scritti e come
  sono davvero sul disco (collegamenti simbolici e giunzioni risolti; se il
  percorso non esiste ancora si risolve la parte che esiste). Basta uno dei due
  «dentro» per rifiutare: una cartella dei backup che è un collegamento verso i
  dati verrebbe sincronizzata. Il prefisso `\\?\` di Windows si toglie
  (`PathTools.normalize`). *(Non verificato su Windows: i nomi corti 8.3
  (`PROGRA~1`) dovrebbero essere espansi da `resolveSymbolicLinksSync`, ma non
  l'ho potuto provare.)*
- **Cartelle di Windows** (`DeviceDirs`): `exportDir` usa `%USERPROFILE%\Downloads`
  **se esiste**, altrimenti il profilo. Limite noto: se l'utente ha spostato
  «Download» (proprietà della cartella, o il «backup cartelle» di OneDrive) il
  percorso vero sta nel registro e il kit non lo legge: si esporta comunque in
  `Downloads` del profilo. `suggestedDataDir` propone `%USERPROFILE%\<Nome>`,
  **non** «Documenti» (che OneDrive può spostare nel cloud): una cartella
  sincronizzata da OneDrive *e* da Syncthing darebbe conflitti.

## 3. Cosa decide l'app, non il kit
- Il **formato** dei documenti e le sue migrazioni.
- La **risoluzione dei conflitti** (il kit li riconosce e li salva, non li fonde).
- *Quando* fare i backup e *che cosa* conta come "ha dati".
- L'interfaccia, i testi, la palette, le icone.
- L'import da altri formati (Hive, JSON…): si importa **una volta** nella cartella,
  si fa subito un backup, e si tengono i vecchi dati finché l'utente non conferma.

## 4. Come si prova senza telefono
Tutto il nucleo è Dart puro: `dart test` basta. Il vecchio errore tipico era
scoprire sul telefono che una regola mancava. Conviene scrivere nel kit un test
per ogni nuova regola **prima** di usarla in un'app.
