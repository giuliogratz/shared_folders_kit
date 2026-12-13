# Pubblicare un'app che usa il kit

Da "provo sul mio telefono" a un APK firmato, uno zip per Windows e un tar per
Linux su GitHub Releases, per Fermento, Granaio o qualsiasi altra app Flutter.
Gli script e i workflow sono quelli di Stuff, resi generici.

> **Cosa è verificato e cosa no.** Gli script Python (chiave, id e firma, icone,
> installazione) hanno prove su progetti finti; i workflow renderizzati sono
> YAML validi e coincidono con quelli di Stuff salvo i parametri. **Per le nuove
> app non sono mai partiti su GitHub da qui**: le prime release di Granaio hanno
> mostrato tre errori, ora corretti e descritti in «Se la release fallisce». Il
> passo `unzip` del job Windows è provato solo su Linux (la logica), non su un
> runner Windows vero.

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
unita). **I file prodotti vanno nel repository** (la CI non li genera: li legge
da `assets/icon/`; controlla che `.gitignore` non li escluda). I nomi usano il
`name:` del pubspec, **in minuscolo** (`granaio_512.png`, non `Granaio_512.png`:
su Linux la differenza conta). Il workflow lo controlla all'inizio dei job
Windows e Linux (`python3 tool/icons_install.py --check`) e, se manca qualcosa,
dice cosa e dove, prima di scaricare Flutter. Se non hai icone da mettere,
aggiungi almeno un PNG master e lancia `make_icons.py`.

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

La chiave c'è già, ma non hai mai messo i secrets su GitHub (o hai cancellato
`github-secrets.txt`)? `python3 tool/android_keystore.py --secrets` non crea né
tocca niente: rilegge `key.properties` e la `.jks` e rifà solo
`github-secrets.txt` (dalla 0.3.3; se ti servisse prima, i tre valori sono la
password, l'alias e il `.jks` in base64).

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

## Se la release fallisce

Gli errori visti finora, con la causa e il rimedio. Per portare in un'app **già
integrata** le correzioni del kit: dal repository del kit,
`python3 tool/scaffold_app.py /percorso/app --app-id <id> --force` (sostituisce
workflow e script con le versioni nuove: guarda poi `git diff`; se avevi
modificato a mano i workflow, riporta le tue modifiche).

**Windows: `setup.sh: line 54: unzip: command not found`** (nel passo
«Run setup script» di `subosito/flutter-action`, codice 127)
Non dipende dall'app né dall'integrazione: dall'immagine Windows di GitHub del
7 dicembre 2026 (versione 20261207.335.1) `unzip` non è più nel PATH di Git Bash,
e `flutter-action` lo usa per decomprimere Flutter. Vale per qualunque
workflow che lo usa; fissare `windows-2022` non basta (anche quell'immagine è
colpita, secondo la segnalazione a GitHub). Dalla 0.3.1 il job Windows ha un passo
«unzip per Git Bash» prima di `flutter-action`: se `unzip` c'è non fa niente,
altrimenti mette nel PATH un sostituto minimo (usa `7z`, poi Python, poi
PowerShell) e lo prova subito. Quando GitHub rimette `unzip` il passo resta
innocuo; puoi toglierlo.

**Android: `non trovo \`signingConfig = signingConfigs.getByName("debug")\``**
`android_release.py` (fino alla 0.3.0) cercava quella riga esatta nel blocco
`release` di `android/app/build.gradle.kts`. Se `android/` è già nel repository
e il file è stato toccato (a mano, da un assistente, dalla guida di Flutter sulla
firma), la riga non c'è più. Dalla 0.3.1 lo script sostituisce la riga
`signingConfig = ...` del blocco `release` qualunque cosa contenga, la aggiunge
se manca, toglie un blocco `signingConfigs` scritto a mano che definisce già
«release» (e lo dice con «nota:»), e se proprio non capisce il file lo lascia
com'è e mostra il blocco `buildTypes`.

**Android: `Duplicate resources` per `color/ic_launcher_background`**
(`values/colors.xml` e `values/ic_launcher_background.xml`, task
`:app:packageReleaseResources`, dopo qualche minuto di Gradle)
Il kit scrive il colore dello sfondo dell'icona adattiva in
`values/ic_launcher_background.xml`; se l'app ha già lo stesso colore in un altro
file di `values/` (Android Studio lo mette in `colors.xml` quando si crea
un'icona con *Image Asset*) Gradle rifiuta le due definizioni. Dalla 0.3.2
`shared_folders_android_setup.py` toglie la definizione in più dagli altri file
e stampa «tolto …»; fa lo stesso per la stessa icona con un'altra estensione
(`ic_launcher.webp` accanto a `ic_launcher.png`). Serve il `ref` del kit alla
0.3.2 nell'app (lo script viene dal pacchetto, non da `tool/`). Rimedio
immediato senza aggiornare: cancella da `colors.xml` la riga `<color
name="ic_launcher_background">…</color>` e fai commit.

**Android: «App non installata» aggiornando da una release precedente**
La firma dell'APK è diversa da quella dell'app installata (o la versione è più
bassa). Il kit firma con la chiave di rilascio solo se nei secrets ci sono
`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD` e `ANDROID_KEY_ALIAS`;
altrimenti il job stampa l'avviso «Nessuna chiave di firma nei secrets» e firma
con la chiave di debug **del runner, nuova a ogni esecuzione**: nessun
aggiornamento potrà mai funzionare. Controllo: `keytool -printcert -jarfile
app.apk`: con `Owner: CN=Android Debug` è firmato con una chiave di debug.
Rimedio: metti i secrets (con la chiave che c'è già: `android_keystore.py
--secrets`), rilascia di nuovo e, **una volta sola**, disinstalla dal telefono la
versione firmata con l'altra chiave (prima fai un backup dall'app).

**Linux: `cp: cannot stat 'assets/icon/<nome>_*.png'`**
Le icone non sono nel repository, o si chiamano in un altro modo: il workflow
cerca `assets/icon/<name del pubspec>_<n>.png`. Dalla 0.3.1 `icons_install.py
--check` lo scopre all'inizio del job e dice cosa manca, cosa c'è e se è solo una
questione di maiuscole. Rimedio: `python3 tool/make_icons.py`, poi `git add
assets/icon` (e `.gitignore` permettendo).

**`flutter create --project-name Granaio` non parte / nomi con la maiuscola**
Il `name:` del pubspec è il nome del pacchetto Dart: minuscole, cifre e `_`.
`scaffold_app.py` dalla 0.3.1 rifiuta un nome diverso. Il nome mostrato
(«Granaio») si imposta a parte, con `--name`.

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
