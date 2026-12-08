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
| 1 | `packages/core` — Dart puro, nessuna dipendenza, nessun Flutter | ✅ pronta: 88 test, analisi e formato puliti |
| 2 | `packages/flutter` — ponte Android (Kotlin), scelta della cartella, permesso "tutti i file", pagine "cartella vuota / non raggiungibile / ripristina da backup", impostazioni dei backup | ⬜ da fare |
| 3 | modelli per workflow di release, firma Android, icone; guide per ogni app | ⬜ da fare |

## Cosa c'è in `packages/core`

| Classe | A cosa serve |
|---|---|
| `DataLayout` | **Il punto in cui un'app dice com'è fatta la sua cartella**: quali sottocartelle e quali file sono dati. Tutto il resto lo usa. |
| `AtomicFile` | Scrittura atomica (file temporaneo nascosto + rinomina): chi legge, anche Syncthing, non vede mai un file a metà. |
| `SyncNames` | Regole sui nomi: file nascosti, temporanei (anche quelli di Syncthing, su Linux e su Windows) e copie degli editor da ignorare; riconoscere i file `.sync-conflict-`. |
| `FolderProbe` | "Posso fidarmi di questa cartella?" Distingue **mai usata** (vuota va bene) da **sparita o svuotata** (non va bene: disco non montato, guaio di sincronizzazione). |
| `FolderSignature` | Un'impronta della cartella (percorso, data, dimensione di ogni file dati): se cambia, qualcuno ha toccato i dati. Per il controllo periodico. |
| `FolderWatcher` | Osserva le cartelle e dice **quali file** sono cambiati, raggruppando gli eventi. Può perdere eventi: va sempre affiancato alla firma. |
| `BackupService` | Backup zip a rotazione, fuori dalla cartella dati; non salva mai una cartella vuota; ripristino che salta voci pericolose o rotte. |
| `ZipReader` / `ZipWriter` / `Crc32` | Lo zip, scritto a mano (nessuna dipendenza), verificato con `unzip` e Python `zipfile`. |
| `PathTools` | Espandere `~`, percorsi assoluti, "è dentro a?" (Windows non distingue le maiuscole). |
| `DeviceDirs` | Dove tenere i backup e dove salvare le esportazioni su Linux, Windows e Android. |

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
repository privato e della CI, è in **[docs/INTEGRAZIONE.md](docs/INTEGRAZIONE.md)**.
Le regole e i perché — da leggere prima di scrivere codice che tocca la
cartella — sono in **[docs/PLAYBOOK.md](docs/PLAYBOOK.md)**.

```yaml
dependencies:
  shared_folders_core:
    git:
      url: https://github.com/giuliogratz/shared_folders_kit.git
      path: packages/core
      ref: v0.1.0
```

## Sviluppo

```bash
bash tool/check.sh          # Linux / macOS: formato, analisi, test
.\tool\check.ps1            # Windows (PowerShell)
cd packages/core && dart run example/notes_demo.dart
```

Il codice è puro Dart: i test girano con `dart test`, senza Flutter né
emulatori. La CI li esegue su Linux e su Windows.

**Versioni**: tag `vX.Y.Z` (vedi [CHANGELOG.md](CHANGELOG.md)). Finché siamo
sotto la 1.0, una versione "minore" (0.2) può cambiare le API: ogni app decide
quando passare al tag nuovo cambiando `ref:`. Mai riscrivere un tag già usato.

**Regola per le modifiche**: se una regola vale per una sola app, resta nell'app.
Qui entra solo ciò che due app su tre hanno già dovuto scrivere (o sbagliare).

## Licenza

MIT (vedi [LICENSE](LICENSE)).
