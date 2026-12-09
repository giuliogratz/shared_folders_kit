import 'dart:io';
import 'dart:typed_data';

import 'atomic_file.dart';
import 'data_layout.dart';
import 'path_tools.dart';
import 'zip.dart';

/// Un backup trovato nella cartella dei backup.
final class BackupInfo {
  const BackupInfo({
    required this.file,
    required this.createdAt,
    required this.size,
  });

  /// Un archivio qualunque (per esempio uno scelto dall'utente con un
  /// selettore di file, fuori dalla cartella dei backup). Non avendo un nome
  /// del kit da cui ricavare l'istante, [createdAt] è la data di modifica del
  /// file. Lancia `FileSystemException` se il file non esiste.
  static Future<BackupInfo> ofFile(File file) async {
    final stat = await file.stat();
    if (stat.type != FileSystemEntityType.file) {
      throw FileSystemException('Non è un file', file.path);
    }
    return BackupInfo(
      file: file,
      createdAt: stat.modified.toUtc(),
      size: stat.size,
    );
  }

  final File file;

  /// Istante di creazione (UTC), ricavato dal nome del file.
  final DateTime createdAt;
  final int size;

  @override
  String toString() => 'BackupInfo(${file.path}, $createdAt, $size B)';
}

/// Esito di un ripristino.
final class RestoreResult {
  const RestoreResult(this.restored, this.skipped);

  /// Percorsi relativi ripristinati.
  final List<String> restored;

  /// Voci dell'archivio non ripristinate (percorso non valido, non è un
  /// documento dell'app, voce danneggiata...), con il motivo.
  final List<String> skipped;
}

/// Si è provato a fare un backup di una cartella senza dati.
///
/// È un errore voluto: un backup vuoto, con la rotazione, spingerebbe fuori i
/// backup buoni. Capita proprio quando i dati spariscono per un guaio di
/// sincronizzazione, cioè quando i backup servono di più.
final class NothingToBackupException implements Exception {
  const NothingToBackupException();

  @override
  String toString() => 'Non c\'è ancora niente da salvare';
}

/// L'archivio non contiene nessun documento dell'app: non c'è niente da
/// ripristinare (è lo zip di un'altra cosa, o di un'altra app).
final class NothingToRestoreException implements Exception {
  const NothingToRestoreException();

  @override
  String toString() => 'L\'archivio non contiene dati da ripristinare';
}

/// Backup della cartella dati in archivi `.zip` a rotazione.
///
/// L'archivio contiene gli stessi file della cartella (con gli stessi percorsi
/// relativi), quindi si può anche aprire con un programma qualsiasi e
/// ripristinare a mano. Quali file sono "dati" lo decide il [layout].
///
/// La cartella dei backup deve stare **fuori** dalla cartella dei dati (e non
/// sincronizzata), altrimenti ogni dispositivo sincronizzerebbe e
/// moltiplicherebbe i backup degli altri.
///
/// Il nome del file è `<prefix><aaaammggHHMMSS><suffix>` con l'istante in UTC.
/// Due backup nello stesso secondo hanno lo stesso nome: l'ultimo sostituisce
/// il primo.
///
/// L'archivio si costruisce in memoria: va bene per cartelle di documenti di
/// testo, non per raccolte di foto o video.
final class BackupService {
  BackupService({
    required this.layout,
    this.prefix = 'backup-',
    this.suffix = '.zip',
    this.keep = 30,
  });

  final DataLayout layout;
  final String prefix;
  final String suffix;

  /// Quanti backup tenere (i più recenti) dopo ogni creazione. `0` o meno:
  /// nessuna rotazione.
  final int keep;

  /// Istante nel formato usato nei nomi: `aaaammggHHMMSS`, UTC.
  static String stampOf(DateTime t) {
    final u = t.toUtc();
    String p(int v, int n) => v.toString().padLeft(n, '0');
    return '${p(u.year, 4)}${p(u.month, 2)}${p(u.day, 2)}'
        '${p(u.hour, 2)}${p(u.minute, 2)}${p(u.second, 2)}';
  }

  /// Inverso di [stampOf]; `null` se [code] non è un istante valido.
  static DateTime? parseStamp(String code) {
    if (!RegExp(r'^\d{14}$').hasMatch(code)) return null;
    final y = int.parse(code.substring(0, 4));
    final mo = int.parse(code.substring(4, 6));
    final d = int.parse(code.substring(6, 8));
    final h = int.parse(code.substring(8, 10));
    final mi = int.parse(code.substring(10, 12));
    final s = int.parse(code.substring(12, 14));
    final t = DateTime.utc(y, mo, d, h, mi, s);
    // DateTime "normalizza" i valori fuori scala (mese 13...): non vanno bene
    if (t.year != y ||
        t.month != mo ||
        t.day != d ||
        t.hour != h ||
        t.minute != mi ||
        t.second != s) {
      return null;
    }
    return t;
  }

  /// Crea un backup e ne elimina i più vecchi oltre i [keep] più recenti.
  ///
  /// Lancia [NothingToBackupException] se la cartella non contiene dati, e
  /// [ArgumentError] se [backupsDir] sta dentro [dataDir].
  Future<File> create({
    required Directory dataDir,
    required Directory backupsDir,
    DateTime? at,
  }) async {
    _checkOutside(dataDir, backupsDir);
    final files = await layout.list(dataDir);
    if (files.isEmpty) throw const NothingToBackupException();

    final writer = ZipWriter();
    for (final f in files) {
      writer.add(f.relPath, await f.file.readAsBytes(), modified: f.modified);
    }
    final bytes = writer.finish();

    await backupsDir.create(recursive: true);
    final name = '$prefix${stampOf(at ?? DateTime.now())}$suffix';
    final target = File('${backupsDir.path}/$name');
    await AtomicFile.writeBytes(target, bytes);
    await _rotate(backupsDir);
    return target;
  }

  /// Come [create], ma non fa nulla (restituisce `null`) se i dati sono
  /// identici all'ultimo backup, o se non ce ne sono. Pensato per il backup
  /// automatico.
  Future<File?> createIfChanged({
    required Directory dataDir,
    required Directory backupsDir,
    DateTime? at,
  }) async {
    _checkOutside(dataDir, backupsDir);
    final files = await layout.list(dataDir);
    if (files.isEmpty) return null;

    final all = await list(backupsDir);
    if (all.isNotEmpty) {
      try {
        final last = ZipReader(await all.first.file.readAsBytes());
        final inBackup = {
          for (final e in last.entries)
            if (!e.isDirectory) e.name: (e.crc, e.size),
        };
        final current = <String, (int, int)>{};
        for (final f in files) {
          final data = await f.file.readAsBytes();
          current[f.relPath] = (Crc32.of(data), data.length);
        }
        if (_sameFingerprint(inBackup, current)) return null;
      } on FormatException {
        // l'ultimo backup è illeggibile: se ne fa uno nuovo
      }
    }
    return create(dataDir: dataDir, backupsDir: backupsDir, at: at);
  }

  /// Backup presenti, dal più recente al più vecchio. Ignora i file che non
  /// hanno il nome di un backup (e i temporanei).
  Future<List<BackupInfo>> list(Directory backupsDir) async {
    if (!await backupsDir.exists()) return const [];
    final out = <BackupInfo>[];
    await for (final e in backupsDir.list(followLinks: false)) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last;
      if (!name.startsWith(prefix) || !name.endsWith(suffix)) continue;
      if (name.length < prefix.length + suffix.length) continue;
      final code = name.substring(prefix.length, name.length - suffix.length);
      final at = parseStamp(code);
      if (at == null) continue;
      out.add(BackupInfo(file: e, createdAt: at, size: await e.length()));
    }
    out.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return out;
  }

  /// Quanti documenti dell'app contiene [zip] (le voci che [restore]
  /// ripristinerebbe). Lancia `FormatException` se non è un archivio ZIP
  /// leggibile. Non scrive niente: serve a rifiutare un file sbagliato
  /// **prima** di fare il backup di sicurezza e il ripristino.
  Future<int> countRestorable(File zip) async {
    final reader = ZipReader(await zip.readAsBytes());
    var n = 0;
    for (final e in reader.entries) {
      if (e.isDirectory || !isSafeZipName(e.name) || !layout.isData(e.name)) {
        continue;
      }
      n++;
    }
    return n;
  }

  /// Ripristina un backup in [target]. Sovrascrive i file con lo stesso nome,
  /// ma **non cancella** quelli che l'archivio non contiene: per un ripristino
  /// pulito usare una cartella vuota.
  ///
  /// Le voci che non sono documenti dell'app, o con percorsi pericolosi
  /// (`../`), o danneggiate (CRC errato) vengono saltate e riportate in
  /// [RestoreResult.skipped]; le altre si ripristinano comunque.
  ///
  /// Ogni file è scritto in modo atomico e riceve la data di modifica che
  /// aveva nell'archivio.
  Future<RestoreResult> restore(File zip, Directory target) async {
    final reader = ZipReader(await zip.readAsBytes());
    final restored = <String>[];
    final skipped = <String>[];
    for (final e in reader.entries) {
      if (e.isDirectory) continue;
      if (!isSafeZipName(e.name)) {
        skipped.add('${e.name}: percorso non valido');
        continue;
      }
      if (!layout.isData(e.name)) {
        skipped.add('${e.name}: non è un documento dell\'app');
        continue;
      }
      final Uint8List data;
      try {
        data = reader.read(e);
      } on FormatException catch (err) {
        skipped.add('${e.name}: ${err.message}');
        continue;
      }
      final file = File('${target.path}/${e.name}');
      await file.parent.create(recursive: true);
      await AtomicFile.writeBytes(file, data, modified: e.modified);
      restored.add(e.name);
    }
    return RestoreResult(restored, skipped);
  }

  // ---- interni ------------------------------------------------------------

  static bool _sameFingerprint(
    Map<String, (int, int)> a,
    Map<String, (int, int)> b,
  ) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (b[e.key] != e.value) return false;
    }
    return true;
  }

  static void _checkOutside(Directory dataDir, Directory backupsDir) {
    if (PathTools.isInside(backupsDir.path, dataDir.path)) {
      throw ArgumentError.value(
        backupsDir.path,
        'backupsDir',
        'La cartella dei backup deve stare fuori da quella dei dati',
      );
    }
  }

  Future<void> _rotate(Directory backupsDir) async {
    if (keep < 1) return;
    final all = await list(backupsDir);
    for (final old in all.skip(keep)) {
      await old.file.delete();
    }
  }
}
