# Conflitti di Syncthing: sistemarli da soli, senza perdere niente

Dal kit 0.4.0 (`packages/core`, Dart puro). Nata dalla gestione dei conflitti di
Granaio, con alcune correzioni (vedi [Differenze da Granaio](#differenze-da-granaio)).

## Il problema

Se due dispositivi cambiano lo stesso file prima di sincronizzarsi, Syncthing
lascia **una** versione sul nome normale e salva l'altra accanto, come
`nota.sync-conflict-20261116-101010-ABCDEFG.md`. Quel nome è l'unico segnale. La
versione che resta sul nome normale è quella con la data di modifica più recente
del file; la copia in conflitto è l'altra. Senza un'app che se ne occupi,
l'utente deve trovare i due file, confrontarli e cancellarne uno a mano.

## Come funziona

`ConflictResolver` (uno per cartella dati, tenuto per tutta la vita dell'app):

1. **`find`** elenca i documenti con copie in conflitto ancora aperte.
2. **`resolve`** per ogni documento *legge tutto, sceglie e agisce in una sola
   chiamata*:
   - vince la versione con la **data di modifica più recente scritta dentro il
     documento** (non la data del file, che Syncthing può cambiare rinominando);
     a parità, il contenuto canonico "maggiore" (arbitrario, ma uguale su ogni
     dispositivo);
   - se vince la **copia**, la versione che era sul nome normale si mette da
     parte e il nome normale riceve il testo della copia;
   - se vince il **file normale**, non si tocca (potrebbe essere scritto a mano);
   - una copia con lo **stesso contenuto** di quella che vince si elimina; ogni
     altra versione si conserva, rinominata con il suffisso `.risolto`.
3. **`parked`**, **`restore`**, **`discard`**: l'utente rivede le versioni messe
   da parte, le ripristina o le elimina. `LineDiff` calcola la differenza riga
   per riga da mostrare.

### Regole che non si toccano

- **Non si perde niente.** Una versione diversa da quella che vince si conserva
  sempre, che arrivi da una copia o dal file normale sostituito.
- **Mai una scelta su dati vecchi.** Prima di scrivere si rilegge: se un file è
  cambiato (l'utente ha salvato, è arrivata un'altra sincronizzazione) il
  documento si salta (`ConflictOutcome.skippedChanged`) e si riprova alla
  chiamata dopo. La finestra non si chiude del tutto (fra l'ultima rilettura e
  la scrittura passano pochi millisecondi), ma una modifica dell'utente non viene
  più sovrascritta da una scelta calcolata prima.
- **Non lancia mai.** Un guasto su un documento lo lascia com'è
  (`ConflictOutcome.failed`) e non si riprova fino a `resetAttempts()`.
- **Idempotente**, e due dispositivi che sistemano lo stesso conflitto insieme
  ottengono gli stessi file con gli stessi nomi (Syncthing li vede identici).
- **Un file normale non valido non si tocca** (`ConflictOutcome.invalid`).
- **Senza file normale non si fa rivivere niente**: un documento cancellato da
  qualcuno non deve tornare. Le copie si mettono da parte e l'utente può
  ripristinarle.

### I nomi dei file

| File | Nome |
|---|---|
| Copia in conflitto (la crea Syncthing) | `nota.sync-conflict-20261116-101010-ABCDEFG.md` |
| Copia messa da parte | il nome della copia + `.risolto`: `nota.sync-conflict-20261116-101010-ABCDEFG.md.risolto` |
| Versione normale messa da parte | `nota.sync-conflict-<data di modifica scritta nel documento>-locale-<impronta>.md.risolto` |

Il nome della versione normale dipende **solo dal suo contenuto**: così due
dispositivi che la mettono da parte producono lo stesso file. Se il nome è già
occupato da un contenuto uguale non si scrive niente; se è occupato da un
contenuto diverso si aggiunge `-2`, `-3`… prima dell'estensione.
`SyncNames.conflictOriginal` risale dal nome (anche di una copia di una copia) al
documento; `SyncNames.isParked` e `isOpenConflict` distinguono le due cose.

I file `.risolto` **non sono documenti dell'app**: il loro nome non finisce con
l'estensione del layout, quindi `DataLayout.isData` li esclude e restano fuori da
backup, impronta della cartella e letture. Ma **contengono ancora**
`.sync-conflict-`, quindi `SyncNames.isConflict` li riconosce (è voluto: il
`FolderWatcher` li riferisce comunque). Un'app che controlla `isConflict` deve
guardare prima `isParked`.

## Come si usa

```dart
final conflicts = ConflictResolver(
  layout: MyLayout.layout,
  codec: JsonConflictCodec(                    // o un tuo ConflictCodec
    modifiedField: 'modificato',
    immutable: (rel) => rel.startsWith('movimenti/'),
    describeDocument: (rel, doc) => 'Categoria "${doc['nome']}"',
  ),
);

// dopo una lettura in cui si sono viste copie in conflitto:
final report = await conflicts.resolve(dataDir);
if (report.changed) await session.reloadNow();   // altrimenti no: si girerebbe in tondo

// la pagina di revisione (in un'app Flutter c'è già, vedi sotto):
final list = await conflicts.parked(dataDir);                // List<ParkedVersion>
final now = await conflicts.currentDocument(dataDir, list.first);
final diff = LineDiff.compute(now?.canonical ?? '', list.first.canonical);
final blocks = LineDiff.fold(diff);                          // con le righe uguali omesse
await conflicts.restore(dataDir, list.first);                // scambia con quella in vigore
await conflicts.discard(list.first);

// la riga delle impostazioni ("2 conflitti sistemati: rivedili"):
conflicts.resolvedSinceSeen;  conflicts.markSeen();          // all'apertura della pagina
conflicts.identicalRemoved;                                  // copie identiche eliminate (non si azzera)
```

`resolve` elenca le cartelle del layout a ogni chiamata: conviene chiamarlo solo
quando la lettura ha visto copie in conflitto (`find` dice se ce ne sono).

### Che cosa scrive l'app: `ConflictCodec`

| Metodo | A cosa serve |
|---|---|
| `parse(relPath, text)` | Interpreta un documento: forma **canonica** (due testi con gli stessi dati hanno la stessa) e data di modifica letta dal contenuto. `null` se non è valido. `relPath` è sempre quello del documento, mai della copia. |
| `restamp(relPath, text, at)` | Lo stesso documento con la data di modifica `at`: serve a ripristinare. |
| `describe(relPath, text)` | La frase per l'utente (`Elemento "Comprare il latte"`). Predefinito: il nome del file. |
| `isImmutable(relPath)` | I documenti di questo percorso non cambiano mai: vale sempre il file normale. |
| `merge(relPath, versions, winner)` | Facoltativo: unione di più versioni (per esempio le mappe delle impostazioni). Restituisce il testo unito o `null`. Tutte le versioni diverse dal risultato si conservano. |

Per i documenti JSON con un campo "data di modifica" c'è già `JsonConflictCodec`
(forma canonica: chiavi in ordine alfabetico, rientro di due spazi, a capo finale).
Per gli altri formati (Markdown con frontmatter, YAML…) si scrive il proprio:
`parse` deve produrre la forma canonica con lo stesso codificatore che l'app usa
per scrivere.

### Le schermate (Flutter): `shared_folders_flutter` ≥ 0.5.1

Tre widget, che ricevono il resolver e la cartella dei dati (non c'è niente da
aggiungere a `FolderHost`):

| Widget | Cosa fa |
|---|---|
| `ConflictsTile` | La riga per le impostazioni: «Conflitti di sincronizzazione», con «2 versioni messe da parte» oppure, in colore di avviso, «1 conflitto sistemato: rivedilo» (`resolvedSinceSeen`: conta solo i documenti che hanno lasciato una versione da rivedere; da 0.5.1). Aprendola chiama `markSeen`. |
| `ConflictsPage` | L'elenco delle versioni messe da parte, con il testo che spiega che cosa sono e che non entrano nei backup. Se da quando l'app è aperta sono state eliminate copie identiche al file normale (`identicalRemoved`, da 0.5.1) lo dice: «nessuna versione» non resta un mistero. |
| `ConflictDetailPage` | Una versione: data di modifica delle due versioni, **differenza riga per riga** (righe uguali omesse, pulsante «Mostra tutto il testo») e i pulsanti **Ripristina** e **Elimina**, ciascuno con la sua conferma. |

```dart
ConflictsTile(
  resolver: conflicts,
  dataDir: Directory(controller.dataDir!),
  onChanged: controller.reloadNow,   // dopo un ripristino l'app rilegge i dati
  refresh: controller,               // facoltativo: la riga si aggiorna da sola
)
```

Nella differenza `−` sono le righe che ci sono solo nella versione in vigore e
`+` quelle che ci sono solo in quella messa da parte, cioè ciò che il ripristino
porterebbe. Una versione non valida si può guardare ed eliminare, non
ripristinare. I testi (italiano e inglese) e le due icone (`conflict`,
`delete`) si cambiano dalla configurazione, come per le altre schermate.

`example/conflicts_demo.dart` (nel pacchetto Flutter) è un'app che crea da sola
le copie in conflitto, per vedere le schermate senza Syncthing.

## Differenze da Granaio

La logica di Granaio (la sua guida: «Gestione dei conflitti di Granaio») è
l'origine. I nomi dei file messi da parte sono compatibili (Granaio può passare
al kit senza migrare i dati), ma il comportamento cambia in questi punti:

1. **Legge, decide e scrive in una chiamata.** In Granaio `risolvi` riceve una
   scelta calcolata alla lettura: se l'utente salvava nel frattempo, la sua
   modifica più recente veniva sostituita dalla versione vecchia (conservata
   come `.risolto`, ma non più in vigore). Provato eseguendo il codice della
   guida. Nel kit il documento viene saltato e ripreso alla chiamata dopo.
2. **Nomi deterministici.** Granaio nomina la versione messa da parte con l'ora
   locale: due dispositivi che risolvono insieme producono due voci quasi uguali.
   Nel kit il nome dipende solo dal contenuto.
3. **Un file normale che vince non si riscrive.** Granaio lo riscrive in forma
   canonica se il testo differisce; nel kit si lascia com'è.
4. **Ripristinare scambia.** In Granaio il ripristino sovrascrive la versione in
   vigore senza conservarla; nel kit viene messa da parte, quindi si può
   annullare ripristinando a sua volta quella. La versione ripristinata ha una
   data di modifica più recente di quella in vigore anche se l'orologio del
   dispositivo è indietro.
5. **Senza file normale non si fa rivivere niente** (Granaio ricreava il file
   dalla copia più recente).
6. **Una copia non valida si conserva** (rinominata `.risolto`, ripristinabile
   no, rivedibile sì); un file normale non valido non si tocca. Granaio metteva
   i file illeggibili fra i "problemi" e li sostituiva.
7. **Errori e tentativi**: invece del set di copie già tentate e del flag
   "sto risolvendo" scritti nell'app, `ConflictResolver` li tiene da sé.

## Limiti e cose non verificate

- **Le schermate non sono mai state mostrate su uno schermo.** Sono controllate
  dall'analisi statica contro i sorgenti di Flutter; la differenza (`LineDiff`)
  e il resolver hanno i loro test, ma non c'è nessuna prova di widget (non ho
  potuto eseguirla). Il primo giro su un dispositivo vero va fatto con
  `example/conflicts_demo.dart`.
- **Mai provato con Syncthing reale, né su Android.** I test (Dart puro,
  cartelle temporanee) simulano le copie in conflitto: nome e formato sono
  quelli documentati, non confrontati con una copia generata davvero. I test dei
  conflitti sono passati anche su Windows, con `dart test`. Non è stato
  provato che due dispositivi che scrivono lo stesso contenuto non generino un
  nuovo conflitto: dalla discussione sul forum di Syncthing risulta che il
  conflitto si crea quando il contenuto è diverso, ma va verificato.
- **Orologi.** Vince la data scritta nel documento, che viene dall'orologio del
  dispositivo che ha scritto: un telefono con l'ora sbagliata può far vincere
  una modifica vecchia. Il kit non corregge gli orologi.
- **Documento intero.** Niente unione campo per campo (salvo `merge`): se due
  dispositivi cambiano campi diversi dello stesso documento ne sopravvive uno
  solo; l'altro si recupera dalla revisione. Per questo conviene mostrare la
  differenza (`LineDiff`).
- **Backup.** Le versioni `.risolto` restano fuori dai backup del kit. Per
  includerle l'app dovrebbe far accettare quei nomi a `accepts` (e filtrarli
  nelle sue letture): è una scelta per app, non fatta qui.
- **Finestra residua.** Fra l'ultimo controllo e la scrittura passano pochi
  millisecondi in cui un salvataggio dell'utente può ancora essere sostituito
  (la sua versione resta comunque conservata e rivedibile).
- **File non testo.** Un file che non è UTF-8 valido si considera non valido.

## Prove

`packages/core/test/conflicts_test.dart` (36), `sync_names_test.dart`,
`line_diff_test.dart`. Coprono: chi vince (copia più recente, file normale più
recente, tre versioni, stessa data, documenti immutabili, senza file normale,
copie e file normale non validi), la sicurezza (idempotenza, l'utente che salva
mentre si decide, la copia che sparisce, due dispositivi con lo stesso risultato,
guasto a metà, nome occupato, errori e tentativi, chiamate sovrapposte, contatore),
l'unione, la revisione (elenco, ripristino con scambio e annullamento, orologio
nel futuro, versione non valida, eliminazione) e `JsonConflictCodec`. Le regole principali (conservare la versione
sostituita, non riscrivere il file normale che vince, il controllo prima di scrivere, i nomi
deterministici, il ripristino con scambio, non far rivivere, non toccare un file normale
non valido, non riprovare all'infinito, le chiamate sovrapposte) sono state verificate
togliendole dal codice: il test relativo fallisce.
