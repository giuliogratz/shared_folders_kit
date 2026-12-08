# Pubblicare un'app che usa il kit

Da "provo sul mio telefono" a un APK firmato, uno zip per Windows e un tar per
Linux su GitHub Releases, per Fermento, Granaio o qualsiasi altra app Flutter.
Gli script e i workflow sono quelli di Stuff, resi generici.

> **Cosa è verificato e cosa no.** Gli script Python (chiave, id e firma, icone,
> installazione) hanno prove su progetti finti; i workflow renderizzati sono
> YAML validi e coincidono con quelli di Stuff salvo i parametri. **Per le nuove
> app non sono mai partiti su GitHub**: se qualcosa non torna, l'errore è
> probabilmente lì. Stuff li usa già.

## 1. Installare gli strumenti nell'app (una volta)

Dal repository del **kit**:

```bash
python3 tool/scaffold_app.py /percorso/repo-dell-app --app-id io.github.giuliogratz.fermento
# app in una sottocartella del repository:  --app-dir apps/fermento
# prima un'anteprima:                       --dry-run
```

Scrive, nel repository dell'app:

| File | A cosa serve |
|---|---|
| `tool/*.py` (7 script) | chiave di firma, id e firma Android, icone, installazione Android del kit, override locale del kit |
| `.github/workflows/ci.yml` | `flutter analyze` e `flutter test` a ogni push |
| `.github/workflows/release.yml` | APK + Windows + Linux e release su ogni tag `v*` |
| `packaging/linux/install.sh` | voce di menu e icona per l'utente, dentro il tar di Linux |

Il nome dell'app (e dell'eseguibile) è il `name:` del suo `pubspec.yaml`.
**Non sovrascrive** i file già presenti (dice se sono uguali o diversi; `--force`
per sostituirli): se l'app ha già un `release.yml` suo, confrontalo con quello
generato e prendi ciò che serve.

Poi aggiungi a `.gitignore` le righe che lo script stampa (soprattutto
`**/key.properties`, `*.jks` e `**/github-secrets.txt`: **le chiavi di firma non
devono mai finire su Git**).

## 2. Le icone

Serve un PNG **quadrato**, meglio 1024×1024, col disegno intero
(`assets/icon/<nome>_master.png`).

```bash
pip install pillow                          # solo per rigenerare le icone
python3 tool/make_icons.py                  # --background "#RRGGBB" se il disegno è trasparente
python3 tool/shared_folders_android_setup.py   # copia le icone Android nel progetto (e fa il resto: vedi INTEGRAZIONE §10)
python3 tool/icons_install.py               # Windows
```

Produce `assets/icon/<nome>_<n>.png`, `<nome>.ico` e `android_overlay/res/`
(icone per ogni densità + icona adattiva: il disegno al 66% sopra una tinta
unita). **I file prodotti vanno nel repository**. Se non hai icone da
mettere, il workflow di release si ferma al passo di Linux/Windows: togli quei
passaggi o aggiungi un'icona.

## 3. L'identificativo (una volta, **prima** di usare l'app davvero)

L'`applicationId` è l'identità dell'app su Android; cambiarlo dopo equivale a
un'altra app (dati separati). Per le tue app: `io.github.giuliogratz.fermento`,
`io.github.giuliogratz.granaio`.

```bash
python3 tool/android_release.py --app-id io.github.giuliogratz.fermento
```

Se l'app è già installata con un altro id, quella con l'id nuovo ne è
un'altra: la vecchia resta finché non la disinstalli. Il `namespace` del codice
Kotlin non si tocca.

## 4. La chiave di firma

> ⚠️ **Se l'app è già pubblicata o installata con una chiave, NON crearne una
> nuova**: Android rifiuterebbe gli aggiornamenti (si dovrebbe disinstallare,
> perdendo i dati). Usa quella esistente: metti i suoi valori nei secrets
> (sotto) e il suo `.jks` accanto a `key.properties`.

Per un'app nuova:

```bash
python3 tool/android_keystore.py
```

Crea in `android/`: `<nome>-release.jks`, `key.properties` e
`github-secrets.txt`. **Conserva una copia della chiave e delle password** (un
gestore di password): senza la stessa chiave non si può più aggiornare l'app.
Da qui `flutter build apk --release` firma con la tua chiave; senza
`key.properties` firma con quella di debug.

## 5. GitHub

1. Settings → Secrets and variables → Actions → *New repository secret*, tre
   secrets con i valori di `android/github-secrets.txt`: `ANDROID_KEYSTORE_BASE64`,
   `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`. Poi cancella
   `github-secrets.txt`.
2. Controlla in `.github/workflows/*.yml` che `FLUTTER_VERSION` sia la tua
   (`flutter --version`).
3. Pubblica:

   ```bash
   git tag v0.1.0 && git push origin v0.1.0
   ```

   In *Releases* compaiono `<nome>-v0.1.0-android.apk`, `-windows-x64.zip` e
   `-linux-x64.tar.gz`. Per provare senza pubblicare: Actions → Release → *Run
   workflow* (i file restano negli «artifacts»).

La versione che Android vede viene da `version:` in `pubspec.yaml`: aggiornala
prima di ogni tag (la parte dopo `+` è il *version code* e **deve crescere** a
ogni APK che vuoi installare sopra il precedente).

## 6. Il kit nel repository dell'app

L'app dipende dal kit con una dipendenza `git:` a un tag (vedi
[INTEGRAZIONE.md §1](INTEGRAZIONE.md)). Quindi:

- il tag **deve esistere** nel repository del kit prima che CI e release lo
  scarichino;
- se il repository del kit è **pubblico** non serve altro;
- se è **privato**, aggiungi il secret `KIT_TOKEN`: un token fine-grained
  (GitHub → Settings → Developer settings → Personal access tokens →
  Fine-grained tokens) con accesso **solo al repository del kit** e permesso
  *Contents: Read-only*. I workflow lo usano da soli se c'è; scade, quindi
  segnati la data (quando la CI dice `could not read Username`, è quasi sempre
  lui). Con il secret vuoto saltano il passaggio;
- per cambiare versione: `ref:` identico in tutti i `pubspec.yaml` dell'app che
  nominano il kit, poi `flutter pub get`;
- per provare una modifica al kit senza pubblicarla: `python3
  tool/use_local_kit.py` (poi `--off`).

## 7. Installare

* **Android:** scarica l'APK sul telefono e aprilo (permetti «Installa app
  sconosciute» al browser o al gestore file). L'app chiede «Accesso a tutti i
  file», che Google Play non ammette per un'app così: va bene per installazioni
  dirette, non per il Play Store.
* **Windows:** decomprimi lo zip dove vuoi e avvia `<nome>.exe`. Non è firmato:
  SmartScreen può avvisare («Ulteriori informazioni» → «Esegui comunque»).
* **Linux:** `tar xzf <nome>-vX-linux-x64.tar.gz`, sposta la cartella dove vuoi
  tenerla (per esempio `~/.local/opt/`), poi `./<nome>-linux-x64/install.sh`:
  aggiunge l'app al menu con la sua icona.

## Limiti noti

- Nessun installer (`.msi`, `.rpm`, Flatpak): uno zip e un tar bastano per un'app
  personale.
- Il workflow usa `subosito/flutter-action`, un'azione di terze parti molto
  diffusa (le altre sono di GitHub). Se vuoi zero terze parti, scarica Flutter a
  mano nel workflow.
- La voce di menu di Linux non imposta `StartupWMClass` (raggruppa l'icona nel
  dock): dipende dall'ID dell'applicazione GTK e non l'ho potuto verificare; se
  il raggruppamento non va, aggiungila a `install.sh` con il valore che
  `xprop WM_CLASS` mostra sulla finestra aperta.
- Gli aggiornamenti non sono automatici: si installa la nuova versione sopra.
- `android_release.py` funziona con `build.gradle.kts` (il default di Flutter
  da anni), non con il vecchio `build.gradle` Groovy: in quel caso si ferma e lo
  dice (rigenera `android/` con `flutter create --platforms=android .`).
