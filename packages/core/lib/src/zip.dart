import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// CRC-32 (IEEE 802.3), quello usato dal formato ZIP.
abstract final class Crc32 {
  static final List<int> _table = () {
    final t = List<int>.filled(256, 0);
    for (var n = 0; n < 256; n++) {
      var c = n;
      for (var k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
      t[n] = c;
    }
    return t;
  }();

  static int of(List<int> bytes, [int crc = 0]) {
    var c = crc ^ 0xFFFFFFFF;
    for (final b in bytes) {
      c = _table[(c ^ b) & 0xFF] ^ (c >> 8);
    }
    return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
  }
}

/// Un nome di voce è accettabile solo se relativo e senza risalite
/// (protezione da "zip slip": `../../fuori`).
bool isSafeZipName(String name) {
  if (name.isEmpty || name.startsWith('/') || name.contains(r'\')) {
    return false;
  }
  if (name.contains(':') || name.contains('\u0000')) return false;
  for (final part in name.split('/')) {
    if (part == '..' || part == '.') return false;
  }
  return true;
}

class _Central {
  _Central({
    required this.name,
    required this.method,
    required this.dosTime,
    required this.dosDate,
    required this.crc,
    required this.compressedSize,
    required this.size,
    required this.offset,
  });

  final String name;
  final int method;
  final int dosTime;
  final int dosDate;
  final int crc;
  final int compressedSize;
  final int size;
  final int offset;
}

/// Scrive un archivio ZIP in memoria (compressione deflate quando conviene).
/// Nomi in UTF-8, nessun ZIP64: massimo 65 535 voci e 4 GiB.
final class ZipWriter {
  final BytesBuilder _out = BytesBuilder(copy: false);
  final List<_Central> _central = [];

  void add(String name, List<int> data, {DateTime? modified}) {
    if (!isSafeZipName(name)) {
      throw ArgumentError.value(name, 'name', 'Nome di voce non valido');
    }
    if (_central.length >= 0xFFFF) {
      throw StateError('Troppe voci per un archivio ZIP semplice');
    }
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    final crc = Crc32.of(bytes);

    var method = 0;
    var payload = bytes;
    if (bytes.length > 64) {
      final deflated = Uint8List.fromList(
        ZLibCodec(raw: true, level: 6).encode(bytes),
      );
      if (deflated.length < bytes.length) {
        method = 8;
        payload = deflated;
      }
    }

    final when = (modified ?? DateTime.now()).toUtc();
    final year = when.year < 1980 ? 1980 : when.year;
    final dosTime = (when.hour << 11) | (when.minute << 5) | (when.second ~/ 2);
    final dosDate = ((year - 1980) << 9) | (when.month << 5) | when.day;
    final nameBytes = utf8.encode(name);
    final offset = _out.length;

    final h = ByteData(30);
    h.setUint32(0, 0x04034b50, Endian.little);
    h.setUint16(4, 20, Endian.little); // versione necessaria
    h.setUint16(6, 0x0800, Endian.little); // nomi UTF-8
    h.setUint16(8, method, Endian.little);
    h.setUint16(10, dosTime, Endian.little);
    h.setUint16(12, dosDate, Endian.little);
    h.setUint32(14, crc, Endian.little);
    h.setUint32(18, payload.length, Endian.little);
    h.setUint32(22, bytes.length, Endian.little);
    h.setUint16(26, nameBytes.length, Endian.little);
    h.setUint16(28, 0, Endian.little);
    _out
      ..add(h.buffer.asUint8List())
      ..add(nameBytes)
      ..add(payload);

    _central.add(
      _Central(
        name: name,
        method: method,
        dosTime: dosTime,
        dosDate: dosDate,
        crc: crc,
        compressedSize: payload.length,
        size: bytes.length,
        offset: offset,
      ),
    );
  }

  /// Completa l'archivio e restituisce i byte.
  Uint8List finish() {
    final cdStart = _out.length;
    for (final c in _central) {
      final nameBytes = utf8.encode(c.name);
      final h = ByteData(46);
      h.setUint32(0, 0x02014b50, Endian.little);
      h.setUint16(4, (3 << 8) | 20, Endian.little); // creato da Unix, v2.0
      h.setUint16(6, 20, Endian.little);
      h.setUint16(8, 0x0800, Endian.little);
      h.setUint16(10, c.method, Endian.little);
      h.setUint16(12, c.dosTime, Endian.little);
      h.setUint16(14, c.dosDate, Endian.little);
      h.setUint32(16, c.crc, Endian.little);
      h.setUint32(20, c.compressedSize, Endian.little);
      h.setUint32(24, c.size, Endian.little);
      h.setUint16(28, nameBytes.length, Endian.little);
      h.setUint16(30, 0, Endian.little); // extra
      h.setUint16(32, 0, Endian.little); // commento
      h.setUint16(34, 0, Endian.little); // disco
      h.setUint16(36, 0, Endian.little); // attributi interni
      h.setUint32(38, 0x81A40000, Endian.little); // file normale, 0644
      h.setUint32(42, c.offset, Endian.little);
      _out
        ..add(h.buffer.asUint8List())
        ..add(nameBytes);
    }
    final cdSize = _out.length - cdStart;

    final e = ByteData(22);
    e.setUint32(0, 0x06054b50, Endian.little);
    e.setUint16(4, 0, Endian.little);
    e.setUint16(6, 0, Endian.little);
    e.setUint16(8, _central.length, Endian.little);
    e.setUint16(10, _central.length, Endian.little);
    e.setUint32(12, cdSize, Endian.little);
    e.setUint32(16, cdStart, Endian.little);
    e.setUint16(20, 0, Endian.little);
    _out.add(e.buffer.asUint8List());
    return _out.toBytes();
  }
}

/// Una voce di un archivio ZIP.
final class ZipEntryInfo {
  const ZipEntryInfo._({
    required this.name,
    required this.crc,
    required this.size,
    required this.modified,
    required this.method,
    required this.compressedSize,
    required this.offset,
  });

  final String name;

  /// CRC-32 dei dati non compressi.
  final int crc;

  /// Dimensione dei dati non compressi.
  final int size;

  /// Data di modifica (UTC, risoluzione 2 secondi).
  final DateTime modified;

  final int method;
  final int compressedSize;
  final int offset;

  bool get isDirectory => name.endsWith('/');
}

/// Legge un archivio ZIP in memoria. Supporta voci non compresse e deflate;
/// rifiuta archivi cifrati e ZIP64. Verifica il CRC di ogni voce letta.
final class ZipReader {
  ZipReader(Uint8List bytes) : _bytes = bytes {
    _entries = _parse();
  }

  final Uint8List _bytes;
  late final List<ZipEntryInfo> _entries;

  List<ZipEntryInfo> get entries => _entries;

  ZipEntryInfo? find(String name) {
    for (final e in _entries) {
      if (e.name == name) return e;
    }
    return null;
  }

  /// Legge e decomprime una voce, verificandone il CRC.
  Uint8List read(ZipEntryInfo e) {
    final bd = ByteData.sublistView(_bytes);
    final base = e.offset;
    if (base + 30 > _bytes.length ||
        bd.getUint32(base, Endian.little) != 0x04034b50) {
      throw const FormatException('Intestazione locale ZIP non valida');
    }
    final nameLen = bd.getUint16(base + 26, Endian.little);
    final extraLen = bd.getUint16(base + 28, Endian.little);
    final start = base + 30 + nameLen + extraLen;
    final end = start + e.compressedSize;
    if (end > _bytes.length) {
      throw const FormatException('Archivio ZIP troncato');
    }
    final raw = Uint8List.sublistView(_bytes, start, end);
    final Uint8List data;
    switch (e.method) {
      case 0:
        data = raw;
      case 8:
        try {
          data = Uint8List.fromList(ZLibCodec(raw: true).decode(raw));
        } on FormatException {
          throw FormatException('Dati compressi non validi: ${e.name}');
        }
      default:
        throw FormatException(
          'Metodo di compressione non supportato (${e.method})',
        );
    }
    if (data.length != e.size || Crc32.of(data) != e.crc) {
      throw FormatException('CRC non valido: ${e.name} (archivio danneggiato)');
    }
    return data;
  }

  List<ZipEntryInfo> _parse() {
    final bd = ByteData.sublistView(_bytes);
    // cerca la "end of central directory" negli ultimi 64 KiB
    var eocd = -1;
    final lowest = _bytes.length - 22 - 0xFFFF;
    for (var i = _bytes.length - 22; i >= 0 && i >= lowest; i--) {
      if (bd.getUint32(i, Endian.little) == 0x06054b50) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) throw const FormatException('Non è un archivio ZIP');

    final count = bd.getUint16(eocd + 10, Endian.little);
    final cdSize = bd.getUint32(eocd + 12, Endian.little);
    final cdOffset = bd.getUint32(eocd + 16, Endian.little);
    if (count == 0xFFFF || cdSize == 0xFFFFFFFF || cdOffset == 0xFFFFFFFF) {
      throw const FormatException('ZIP64 non supportato');
    }
    if (cdOffset + cdSize > _bytes.length) {
      throw const FormatException('Archivio ZIP troncato');
    }

    final out = <ZipEntryInfo>[];
    var p = cdOffset;
    for (var i = 0; i < count; i++) {
      if (p + 46 > _bytes.length ||
          bd.getUint32(p, Endian.little) != 0x02014b50) {
        throw const FormatException('Elenco centrale ZIP non valido');
      }
      final flags = bd.getUint16(p + 8, Endian.little);
      if (flags & 1 != 0) {
        throw const FormatException('Archivi ZIP cifrati non supportati');
      }
      final method = bd.getUint16(p + 10, Endian.little);
      final time = bd.getUint16(p + 12, Endian.little);
      final date = bd.getUint16(p + 14, Endian.little);
      final crc = bd.getUint32(p + 16, Endian.little);
      final csize = bd.getUint32(p + 20, Endian.little);
      final size = bd.getUint32(p + 24, Endian.little);
      final nameLen = bd.getUint16(p + 28, Endian.little);
      final extraLen = bd.getUint16(p + 30, Endian.little);
      final commentLen = bd.getUint16(p + 32, Endian.little);
      final offset = bd.getUint32(p + 42, Endian.little);
      final nameBytes = Uint8List.sublistView(_bytes, p + 46, p + 46 + nameLen);
      final name = (flags & 0x0800) != 0
          ? utf8.decode(nameBytes, allowMalformed: true)
          : latin1.decode(nameBytes);
      out.add(
        ZipEntryInfo._(
          name: name,
          crc: crc,
          size: size,
          modified: _fromDos(date, time),
          method: method,
          compressedSize: csize,
          offset: offset,
        ),
      );
      p += 46 + nameLen + extraLen + commentLen;
    }
    return out;
  }

  static DateTime _fromDos(int date, int time) {
    final year = 1980 + (date >> 9);
    final month = (date >> 5) & 0xF;
    final day = date & 0x1F;
    return DateTime.utc(
      year,
      month == 0 ? 1 : month,
      day == 0 ? 1 : day,
      time >> 11,
      (time >> 5) & 0x3F,
      (time & 0x1F) * 2,
    );
  }
}
