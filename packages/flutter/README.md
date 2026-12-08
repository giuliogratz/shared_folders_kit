# shared_folders_flutter

La parte Flutter del kit: ciò che un'app con i dati in una cartella
sincronizzata (Syncthing) mostra all'utente e chiede ad Android. Si appoggia a
[`shared_folders_core`](../core) (le regole) e **non usa nessun pacchetto di
terzi**.

> **Stato**: l'analisi statica è pulita contro i sorgenti di Flutter e lo
> script di installazione Android ha 22 prove Python. **Non è mai stato
> eseguito su un dispositivo** né compilato con Gradle: il codice delle
> schermate viene da Stuff (dove gira ogni giorno), ma l'adattamento no. Vedi
> [«Cosa non è verificato»](#cosa-non-è-verificato).

## Cosa contiene

| Parte | Cosa fa |
|---|---|
| `SharedFolderController` | Una `FolderSession` (core) resa osservabile (`ChangeNotifier`). `create(...)` prepara cartelle del dispositivo, preferenze e sessione in un colpo. |
| `FolderHost` | L'interfaccia che le schermate chiedono all'app. `SharedFolderController` la realizza; un'app con un proprio controller la dichiara con `implements`. |
| `UnreachablePage` | La pagina "cartella non raggiungibile": riprova, ripristina da backup, scegli un'altra cartella, usa come nuova. |
| `showChangeFolderDialog` | Cambio della cartella dei dati (con "Sfoglia" su Android). |
| `pickFolder` / `FolderPickerPage` | Selettore di cartelle che lavora su **percorsi veri** (Android non ne offre uno). |
| `StorageAccessCard` | Su Android: spiega il permesso "Accesso a tutti i file" e porta alle impostazioni; sparisce da sola. |
| `BackupSettingsCard` | Impostazioni → Backup: cartella, backup automatico, "fai un backup ora", ripristino. |
| `RestoreCard` | "Hai già dei dati?": ripristino da backup nelle pagine di cartella vuota o non raggiungibile. |
| `chooseBackup`, `confirmRestore`, `changeBackupDirDialog` | I dialoghi, se serve usarli a parte. |
| `SharedFolders` + `SharedFoldersConfig` | Testi (italiano), icone (Material) e colori **che l'app può cambiare**; senza niente valgono i default. |
| `SharedFoldersAndroid` | Il ponte verso Android: `filesDir`, `storageRoot`, `hasAllFilesAccess`, `requestAllFilesAccess`. |
| `android/SharedFoldersPlugin.kt.tmpl` | Il lato Kotlin del ponte. |
| `tool/android_setup.py` | Lo installa nell'app: Kotlin, registrazione in `MainActivity`, permessi nel manifest. |

L'app **non** ha palette del kit: le schermate usano il tema di chi le mostra
(`Theme.of(context)`), e i due colori che servono (testi secondari, avvisi) si
possono indicare in `SharedFoldersConfig`.

## Usarlo in un'app

1. **Dipendenze** (con `url`, `path` e `ref` **identici** in `pubspec.yaml` e in
   ogni pacchetto che li usa; vedi [INTEGRAZIONE.md §1](../../docs/INTEGRAZIONE.md)):

   ```yaml
   dependencies:
     shared_folders_core:
       git: {url: https://github.com/giuliogratz/shared_folders_kit.git, path: packages/core, ref: v0.2.0}
     shared_folders_flutter:
       git: {url: https://github.com/giuliogratz/shared_folders_kit.git, path: packages/flutter, ref: v0.2.0}
   ```

2. **Strato Android** (una volta per app, e dopo aver rigenerato `android/`):

   ```bash
   cp ../shared_folders_kit/templates/tool/shared_folders_android_setup.py tool/
   flutter pub get
   python3 tool/shared_folders_android_setup.py            # --check per sola verifica
   ```

   Se si dimentica, `SharedFolderController.create` su Android lancia un errore
   che dice di farlo (invece di funzionare a metà).

3. **Collegamento**: l'esempio completo e controllato è in
   [`example/main.dart`](example/main.dart). In sintesi: creare il
   `SharedFolderController` (layout, backup, come leggere i dati, "ha dati?"),
   `await folder.start()`, avvolgere `MaterialApp` in `SharedFolders`, e decidere
   la pagina da mostrare: `unreachable` → `UnreachablePage`, nessuna cartella →
   la tua pagina di primo avvio, altrimenti l'app.

## Cosa fa lo script Android

`tool/android_setup.py` (lanciato dal lanciatore nell'app) lavora in modo
**idempotente** su `android/`, che non sta nel repository perché la genera
`flutter create`:

- scrive `SharedFoldersPlugin.kt` nel package dell'app (il `namespace` del
  `build.gradle`);
- registra il plugin in `MainActivity`: se è quello generato lo riscrive; se è
  già personalizzato aggiunge una riga in `configureFlutterEngine` (o il
  metodo, se manca); se è in Java o ha una forma strana **non lo tocca e dice
  cosa aggiungere a mano** (esce con codice 2);
- aggiunge al manifest `MANAGE_EXTERNAL_STORAGE`, `READ/WRITE_EXTERNAL_STORAGE`
  (fino ad Android 10) e `requestLegacyExternalStorage`, fra commenti
  `shared-folders:begin/end`; un permesso già dichiarato non si duplica.

## Cosa non è verificato

Dichiarato, perché non ho potuto eseguirlo:

- **Il codice Kotlin** non è stato compilato. Segue la stessa logica di
  `MainActivity.kt` di Stuff (che funziona), ma è un `FlutterPlugin` +
  `ActivityAware` registrato con `flutterEngine.plugins.add(...)`. Se Gradle si
  lamenta, l'errore sarà in quel file: è breve.
- **Le schermate** non sono state mostrate su uno schermo né provate con un
  tocco. Sono ricavate da quelle di Stuff; le differenze sono i testi e le
  icone presi dalla configurazione, il tema al posto delle estensioni di Stuff e
  l'ora passata come `DateTime`.
- Il permesso "tutti i file" e il selettore di cartelle dipendono dalla
  versione di Android: vanno provati su un telefono vero.
- Su **Windows e Linux** il pacchetto non ha parti native: vale ciò che si
  è provato nel nucleo.
- La CI del kit esegue `flutter analyze` sul pacchetto, ma non ci sono prove
  di widget (non ho potuto eseguirle, e un test scritto senza poterlo
  eseguire dà falsa sicurezza).

## Se serve cambiare lingua o testi

```dart
class Inglese extends SharedFoldersStrings {
  const Inglese({super.appName});
  @override
  String get cancel => 'Cancel';
  // … gli altri getter e metodi
}

SharedFolders(
  config: SharedFoldersConfig(strings: const Inglese(appName: 'Notes')),
  child: MaterialApp(...),
)
```
