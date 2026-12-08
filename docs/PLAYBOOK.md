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

*(Non verificato)* Su Windows, rinominare sopra un file che un altro programma ha
aperto in lettura può fallire (violazione di condivisione). Nell'uso quotidiano
di Stuff non è mai emerso, ma è la prima cosa da sospettare se un salvataggio
fallisce a caso su Windows: l'app deve gestire l'errore di scrittura (messaggio
e nuovo tentativo), non ignorarlo.

### R2. Ignorare ciò che non è un tuo documento, segnalare i conflitti
`SyncNames` + `DataLayout.isData`:

- si ignorano in silenzio i file che iniziano per `.` (nascosti; i temporanei di
  Syncthing e delle scritture atomiche), per `~syncthing~` (i temporanei di
  Syncthing su Windows) e che finiscono per `~` (copie degli editor);
- i file `*.sync-conflict-*` sono **dati dell'utente**: si salvano nei backup, si
  **segnalano** all'utente, e non si caricano come se fossero un documento
  normale (sarebbe un id duplicato). Il kit li riconosce (`SyncNames.isConflict`)
  e il watcher li riferisce anche se l'estensione fosse imprevista; **come
  risolverli lo decide l'app** (in Stuff: si segnalano e l'utente confronta e
  cancella).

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
  gli altri (per un ripristino pulito, una cartella vuota). Salta e segnala le
  voci con percorsi pericolosi (`../`), non pertinenti al layout o con CRC
  sbagliato, senza fermarsi.
- **Prima di ripristinare sopra dati esistenti, fai un backup dello stato
  attuale** (così anche il ripristino si annulla). Con la cartella vuota non c'è
  nulla da proteggere.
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
