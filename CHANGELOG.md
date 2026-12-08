# Cambiamenti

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
