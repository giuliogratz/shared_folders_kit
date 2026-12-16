# Fermento e Granaio: da dove cominciare

Promemoria per le chat di lavoro delle due app. Il kit mette in comune ciò che
è uguale (cartella sincronizzata, backup, Android, rilascio); **tutto il resto
resta all'app** (palette, formato dei documenti, conflitti, migrazione dei dati
vecchi). Prima di cominciare: [PLAYBOOK.md](PLAYBOOK.md), poi
[INTEGRAZIONE.md](INTEGRAZIONE.md).

| | Fermento | Granaio |
|---|---|---|
| `applicationId` | `io.github.giuliogratz.fermento` | `io.github.giuliogratz.granaio` |
| Nome nei backup | `fermento-backup-` | `granaio-backup-` |
| Segnaposto nella cartella | `.fermento` | `.granaio` |
| Palette e tema | **dell'app** | **dell'app** |

## Ordine consigliato (per ciascuna app)

1. **Il kit è pubblicato?** Il tag `v0.5.1` deve esistere su GitHub
   (INTEGRAZIONE §0). Repository privato: serve `KIT_TOKEN` (§2).
2. **Dipendenze**: `shared_folders_core` e `shared_folders_flutter` con lo
   stesso `ref` (INTEGRAZIONE §1). Dalla 0.3.0: rinomina ritentata su Windows,
   `.stignore`, nomi di cartella validi, ripristino da un file e inglese sono già
   nel kit (CHANGELOG).
3. **Il layout dei dati** (INTEGRAZIONE §4): quali sottocartelle e quali file
   sono dati *dell'app*. È la decisione più importante: scrivila con calma,
   perché da lei dipendono backup, impronta e osservatore.
4. **Scrittura atomica** (§6): ogni scrittura nella cartella passa da
   `AtomicFile`.
5. **Migrazione dai dati attuali** (§9, Hive o altro): **compito dell'app**.
   Copia di sicurezza prima, importatore idempotente, backup subito dopo, i
   vecchi dati restano finché l'utente non conferma.
6. **Controller e schermate** (§10): `SharedFolderController`, pagina di primo
   avvio, `UnreachablePage`, impostazioni dei backup, installazione dello strato
   Android.
7. **Conflitti**: il kit **riconosce** i file `.sync-conflict-` (`SyncNames`) e li
   include nei backup. Dalla 0.4.0 li può anche **sistemare** (`ConflictResolver`,
   vedi [CONFLITTI.md](CONFLITTI.md)): all'app resta il formato dei documenti
   (`ConflictCodec`). Dalla 0.5.0 c'è anche la pagina di revisione per Flutter
   (`ConflictsTile` nelle impostazioni, `ConflictsPage`, `ConflictDetailPage`).
8. **Rilascio** ([RILASCIO.md](RILASCIO.md)): `scaffold_app.py`, icone, chiave
   di firma (se l'app ne ha già una, **riusala**), secrets, tag.

## Prova su un telefono vero (non verificata da me)

Il codice Android e le schermate del pacchetto Flutter non sono mai stati
eseguiti. Prima di fidarsi: concedere il permesso «tutti i file»; scegliere una
cartella; **smontare e rimontare** la cartella (la pagina «non raggiungibile»
deve comparire e poi sparire da sola); svuotarla da fuori (deve dire che è
vuota, non ricominciare da zero); fare un backup e ripristinarlo; con Syncthing
attivo, modificare un file da un altro dispositivo e vedere l'app aggiornarsi.

## Se qualcosa del kit non va bene

Non ricopiare il codice nell'app: segnalalo (o correggilo) nel kit, nuova versione
con `tool/bump_version.py`, `ref:` aggiornato. Una regola che vale per una sola
app resta nell'app.
