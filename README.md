# shared_folders_kit

Ciò che le mie app Flutter (Stuff, Fermento, Granaio) hanno in comune quando
tengono i dati **in una cartella di file sincronizzata con Syncthing**: scrivere
senza rovinare niente, accorgersi che la cartella è sparita, vedere i
cambiamenti fatti da fuori, fare i backup e ripristinarli.

Nasce da Stuff, dove queste regole sono state provate ogni giorno su Android,
Linux e Windows; qui sono tolte dall'app e rese parametri, così ogni app le
usa senza ricopiarle (e senza ripetere gli stessi errori).

> **Ogni app tiene per sé**: palette e tema, formato dei documenti, politica di
> risoluzione dei conflitti, migrazioni, tutto ciò che è del suo dominio. Il
> kit non sa che cos'è una ricetta o un task.

## Stato

| Tappa | Contenuto | Stato |
|---|---|---|
| 1 | `packages/core` — Dart puro, nessuna dipendenza, nessun Flutter | ✅ 125 test (con la tappa 2), analisi e formato puliti |
| 2 | `packages/flutter` — ponte Android (Kotlin), scelta della cartella, permesso "tutti i file", pagina "cartella non raggiungibile", ripristino da backup, impostazioni dei backup; in `core`: `FolderSession` (tutta la logica della cartella) | ⚠️ scritta e analizzata, **mai eseguita su un telefono** (vedi [README](packages/flutter/README.md)); 22 prove Python sullo script Android |
| 3 | modelli per workflow di release, firma Android, icone, pacchetto Linux (`tool/scaffold_app.py` li installa in un'app); guide di rilascio e promemoria per Fermento e Granaio | ⚠️ script provati su progetti finti; **i workflow non sono mai partiti su GitHub per le nuove app** |
| 0.3.0 | correzioni e aggiunte dalle prove di Fermento: rinomina ritentata, errori dell'osservatore, nomi di cartella validi, `.stignore`, ripristino da un file, inglese, `isInside` con percorsi reali (vedi [CHANGELOG](CHANGELOG.md)) | ✅ nucleo: 257 test; ⚠️ **Windows e le schermate Flutter non provati** |
| 0.3.1 | solo strumenti di rilascio (nessun cambiamento nei pacchetti Dart): `unzip` mancante sui runner Windows, `android_release.py` che accetta `build.gradle.kts` già modificati, controllo delle icone prima di compilare (vedi [CHANGELOG](CHANGELOG.md)) | ✅ 82 prove Python in tutto; ⚠️ **i workflow non sono mai partiti su GitHub da qui** |
| 0.3.2 | lo script Android toglie i doppioni di risorse delle icone (`ic_launcher_background` già in `colors.xml`, `.webp` accanto a `.png`) che facevano fallire Gradle con «Duplicate resources» | ✅ 3 prove nuove; ⚠️ **mai eseguito su un vero progetto Android/Gradle** |
| 0.3.3 | `android_keystore.py --secrets`: rifà i valori per i secrets di GitHub dalla chiave già presente (senza toccarla) | ✅ 6 prove nuove |
| 0.3.4 | `key.properties` letto come lo legge Gradle (percorsi Windows scritti da Android Studio: `C\:\\Users\\...`) | ✅ confrontato con `java.util.Properties` vero su un campione |
| 0.4.0 | `ConflictResolver`: sistema da solo i conflitti di Syncthing (vince la versione più recente, le altre si conservano come `.risolto` e si rivedono, si ripristinano e si confrontano riga per riga); la pagina di revisione è nella 0.5.0 (vedi [CONFLITTI.md](docs/CONFLITTI.md)) | ✅ nucleo: 303 test (46 nuovi), regole verificate togliendole dal codice; **tutti verdi anche su Windows** (`dart test`, dopo aver sistemato 7 test vecchi che fallivano per colpa dei test); ⚠️ **mai provato con Syncthing reale né su Android** |
| 0.5.0 | le schermate dei conflitti per Flutter: `ConflictsTile` (riga per le impostazioni), `ConflictsPage` (elenco), `ConflictDetailPage` (differenza riga per riga, Ripristina / Elimina); `LineDiff.fold`, `ConflictResolver.currentDocument`; `example/conflicts_demo.dart` per provarle senza Syncthing | ✅ nucleo: 310 test (7 nuovi), 4 mutazioni scoperte; testi italiano/inglese provati; ⚠️ **le schermate sono solo analizzate: mai mostrate né toccate** |
| 0.5.1 | il «conflitto sistemato: rivedilo» compare solo se c'è una versione da rivedere; la pagina dice quante copie identiche all'originale sono state eliminate (`identicalRemoved`) | ✅ nucleo: 313 test (3 nuovi), 4 mutazioni scoperte; ⚠️ **la pagina è solo analizzata: mai mostrata** |

## Cosa c'è in `packages/core`

| Classe | A cosa serve |
|---|---|
| `DataLayout` | **Il punto in cui un'app dice com'è fatta la sua cartella**: quali sottocartelle e quali file sono dati. Tutto il resto lo usa. |
| `AtomicFile` | Scrittura atomica (file temporaneo nascosto + rinomina, ritentata se il file è bloccato): chi legge, anche Syncthing, non vede mai un file a metà. |
| `StIgnore` | Crea `.stignore` (solo se manca) con la riga dei file temporanei delle scritture atomiche. |
| `SyncNames` | Regole sui nomi: file nascosti, temporanei (anche quelli di Syncthing, su Linux e su Windows) e copie degli editor da ignorare; riconoscere i file `.sync-conflict-`. |
| `ConflictResolver` / `ConflictCodec` / `JsonConflictCodec` | **Sistemare i conflitti di Syncthing**: sceglie la versione più recente (la data è quella scritta nel documento), conserva le altre come `.risolto`, le fa rivedere e ripristinare (scambiando con quella in vigore). Legge, decide e scrive in una chiamata, non lancia mai, due dispositivi ottengono gli stessi file. L'app dice solo com'è fatto un documento (`ConflictCodec`); per i JSON c'è già il codec. Vedi [docs/CONFLITTI.md](docs/CONFLITTI.md). |
| `LineDiff` | Differenza riga per riga fra due testi (uguali, tolte, aggiunte), per mostrare che cosa cambia fra due versioni; `fold` raggruppa il risultato in blocchi con le righe uguali omesse. |
| `FolderProbe` | "Posso fidarmi di questa cartella?" Distingue **mai usata** (vuota va bene) da **sparita o svuotata** (non va bene: disco non montato, guaio di sincronizzazione). |
| `FolderSignature` | Un'impronta della cartella (percorso, data, dimensione di ogni file dati): se cambia, qualcuno ha toccato i dati. Per il controllo periodico. |
| `FolderWatcher` | Osserva le cartelle e dice **quali file** sono cambiati, raggruppando gli eventi. Può perdere eventi: va sempre affiancato alla firma. |
| `BackupService` | Backup zip a rotazione, fuori dalla cartella dati; non salva mai una cartella vuota; ripristino che salta voci pericolose o rotte. |
| `ZipReader` / `ZipWriter` / `Crc32` | Lo zip, scritto a mano (nessuna dipendenza), verificato con `unzip` e Python `zipfile`. |
| `PathTools` | Espandere `~`, percorsi assoluti, "è dentro a?" (anche con i collegamenti risolti; Windows non distingue le maiuscole), nomi di cartella validi su tutti i sistemi (`isValidFolderName`). |
| `DeviceDirs` | Dove tenere i backup, le esportazioni, le preferenze e la cartella dati proposta su Linux, Windows e Android. |
| `FolderPrefs` | Le preferenze di questo dispositivo (cartella scelta, cartelle già viste, cartella e uso dei backup) in un file JSON **fuori** dalla cartella sincronizzata; conserva le chiavi che non conosce. |
| `FolderSession` | **Tutta la logica della cartella dei dati**, senza interfaccia: apre dopo il controllo, passa a "non raggiungibile" (e ci resta senza toccare niente) invece di trattare una cartella sparita come vuota, rilegge su cambiamento (osservatore + impronta + letture sovrapposte), backup automatico e a mano, ripristino con backup di sicurezza. L'app le passa solo *come leggere i dati*. |
| `formatWhen`, `formatBytes` (e `…En`) | "ieri alle 18:40", "1,4 MB" ("yesterday at 18:40", "1.4 MB"). |
| `FolderMessages` / `FolderMessagesEn` | I testi della sessione, in italiano (predefinito) e in inglese. |

## Cosa c'è in `packages/flutter`

Le schermate e il ponte Android (dettagli e avvertenze nel
[README del pacchetto](packages/flutter/README.md)): `SharedFolderController`
(la sessione, osservabile), `UnreachablePage`, selettore di cartelle,
`StorageAccessCard`, `BackupSettingsCard`, `RestoreCard`, testi/icone/colori
configurabili con `SharedFolders`; `SharedFoldersPlugin.kt` e lo script
`tool/android_setup.py` che lo installa nel progetto Android dell'app.
Esempio completo: [`packages/flutter/example/main.dart`](packages/flutter/example/main.dart).

## In dieci righe

```dart
import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';

final layout = DataLayout(
  directories: ['', 'notes'],                       // '' = la radice
  accepts: (rel) => rel == 'config.json' || rel.startsWith('notes/') && rel.endsWith('.md'),
);

await AtomicFile.writeString(File('$dir/notes/a.md'), '# A');
final backups = BackupService(layout: layout, prefix: 'miaapp-backup-');
await backups.createIfChanged(dataDir: Directory(dir), backupsDir: Directory(backupDir));
```

Un esempio completo e eseguibile (controllo della cartella, scrittura,
osservatore, impronta, backup, perdita dei dati, ripristino) è in
[`packages/core/example/notes_demo.dart`](packages/core/example/notes_demo.dart):
`cd packages/core && dart run example/notes_demo.dart`.

## Come si usa in un'app

Una dipendenza `git:` fissata a un tag. La guida passo passo, con il caso del
repository privato e della CI, è in **[docs/INTEGRAZIONE.md](docs/INTEGRAZIONE.md)**;
il rilascio (workflow, chiave di firma, icone) in **[docs/RILASCIO.md](docs/RILASCIO.md)**;
da dove cominciare per Fermento e Granaio in **[docs/FERMENTO_GRANAIO.md](docs/FERMENTO_GRANAIO.md)**.
Le regole e i perché — da leggere prima di scrivere codice che tocca la
cartella — sono in **[docs/PLAYBOOK.md](docs/PLAYBOOK.md)**.

```yaml
dependencies:
  shared_folders_core:
    git:
      url: https://github.com/giuliogratz/shared_folders_kit.git
      path: packages/core
      ref: v0.5.1
  shared_folders_flutter:   # solo dove c'è Flutter; stesso ref del nucleo
    git:
      url: https://github.com/giuliogratz/shared_folders_kit.git
      path: packages/flutter
      ref: v0.5.1
```

## Sviluppo

```bash
bash tool/check.sh          # Linux / macOS: formato, analisi, test (+ prove Python)
.\tool\check.ps1            # Windows (PowerShell)
cd packages/core && dart run example/notes_demo.dart
python3 tool/bump_version.py 0.5.1   # cambia versione e ref in un colpo
python3 tool/scaffold_app.py ../fermento --app-id io.github.giuliogratz.fermento   # strumenti di rilascio in un'app
```

Il nucleo è puro Dart: i test girano con `dart test`, senza Flutter né
emulatori. La CI li esegue su Linux e su Windows; il pacchetto Flutter si
analizza con `flutter analyze` in un job a parte (finora informativo: non è
mai stato eseguito da chi l'ha scritto). `check.sh` salta il pacchetto Flutter
se `flutter` non è nel PATH e lo dice.

**Versioni**: tag `vX.Y.Z` (vedi [CHANGELOG.md](CHANGELOG.md)). Finché siamo
sotto la 1.0, una versione "minore" (0.3) può cambiare le API: ogni app decide
quando passare al tag nuovo cambiando `ref:`. Mai riscrivere un tag già usato.

**Regola per le modifiche**: se una regola vale per una sola app, resta nell'app.
Qui entra solo ciò che due app su tre hanno già dovuto scrivere (o sbagliare).

## Licenza

MIT (vedi [LICENSE](LICENSE)).
