import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

/// Archivio creato da Python (`zipfile`) con voci deflate, non compresse,
/// una cartella e un nome con accenti: verifica che sappiamo leggere ZIP
/// prodotti da altri programmi.
const String pythonZip =
    'UEsDBBQAAAAAAABIcF0AAAAAAAAAAAAAAAAFAAAAYXJlZS9QSwMEFAAAAAgAxUtwXS4hfYAyAAAANgIAAAoAAABhcmVlL2ExLm1k09XV5cpMsVJINOTKS8xNtVJwLEpN5NIFiqakFicXZVZl5uelKuSU5qUnKoyKjIpARABQSwMEFAAAAAAAxUtwXROzgJEaAAAAGgAAAA0AAABzZXR0aW5ncy55YW1sd29ya19taW51dGVzX3Blcl9kYXk6IDI0MApQSwMEFAAACAgAxUtwXd/numAWAAAAEwAAABIAAABlbGVtZW50aS9jaXR0w6AubWRLTE5OzSvJVDi84PCKw2sObzq8kwsAUEsBAhQDFAAAAAAAAEhwXQAAAAAAAAAAAAAAAAUAAAAAAAAAAAAAAIABAAAAAGFyZWUvUEsBAhQDFAAAAAgAxUtwXS4hfYAyAAAANgIAAAoAAAAAAAAAAAAAAIABIwAAAGFyZWUvYTEubWRQSwECFAMUAAAAAADFS3BdE7OAkRoAAAAaAAAADQAAAAAAAAAAAAAAgAF9AAAAc2V0dGluZ3MueWFtbFBLAQIUAxQAAAgIAMVLcF3f57pgFgAAABMAAAASAAAAAAAAAAAAAACAAcIAAABlbGVtZW50aS9jaXR0w6AubWRQSwUGAAAAAAQABADmAAAACAEAAAAA';

Uint8List zipOf(Map<String, List<int>> files) {
  final w = ZipWriter();
  files.forEach((name, data) => w.add(name, data));
  return w.finish();
}

void main() {
  group('Crc32', () {
    test('valore di riferimento standard', () {
      expect(Crc32.of(utf8.encode('123456789')), 0xCBF43926);
      expect(Crc32.of(const []), 0);
    });

    test('calcolo incrementale', () {
      final a = utf8.encode('1234');
      final b = utf8.encode('56789');
      expect(Crc32.of(b, Crc32.of(a)), 0xCBF43926);
    });
  });

  group('scrittura e lettura', () {
    test('andata e ritorno: contenuti, nomi con accenti, voce vuota', () {
      final files = <String, List<int>>{
        'elementi/uno.md': utf8.encode('---\nid: uno\n---\ntesto'),
        'elementi/città-è.md': utf8.encode('accenti àèìòù 🚀'),
        'vuoto.md': const [],
        'settings.yaml': utf8.encode('work_minutes_per_day: 240\n'),
      };
      final r = ZipReader(zipOf(files));
      expect(r.entries.map((e) => e.name).toList(), files.keys.toList());
      for (final e in r.entries) {
        expect(r.read(e), files[e.name]);
      }
    });

    test('il testo ripetitivo viene compresso, i dati casuali no', () {
      final text = utf8.encode('riga ripetuta\n' * 500);
      final rnd = Random(42);
      final noise = Uint8List.fromList(
        List.generate(2000, (_) => rnd.nextInt(256)),
      );
      final r = ZipReader(zipOf({'testo.md': text, 'rumore.bin': noise}));
      final t = r.find('testo.md')!;
      final n = r.find('rumore.bin')!;
      expect(t.method, 8);
      expect(t.compressedSize < t.size ~/ 10, isTrue);
      expect(n.method, 0);
      expect(r.read(t), text);
      expect(r.read(n), noise);
    });

    test('data di modifica conservata (risoluzione 2 secondi)', () {
      final w = ZipWriter()
        ..add(
          'a.md',
          utf8.encode('x'),
          modified: DateTime.utc(2026, 11, 16, 9, 30, 11),
        );
      final e = ZipReader(w.finish()).entries.single;
      expect(e.modified, DateTime.utc(2026, 11, 16, 9, 30, 10));
    });

    test('molte voci', () {
      final files = {
        for (var i = 0; i < 500; i++)
          'elementi/item-$i.md': utf8.encode('contenuto $i'),
      };
      final r = ZipReader(zipOf(files));
      expect(r.entries, hasLength(500));
      expect(
        utf8.decode(r.read(r.find('elementi/item-321.md')!)),
        'contenuto 321',
      );
    });

    test('archivio vuoto', () {
      final r = ZipReader(ZipWriter().finish());
      expect(r.entries, isEmpty);
    });
  });

  group('compatibilità con altri programmi', () {
    test('legge uno ZIP prodotto da Python', () {
      final r = ZipReader(base64Decode(pythonZip));
      expect(r.entries.map((e) => e.name).toList(), [
        'aree/',
        'aree/a1.md',
        'settings.yaml',
        'elementi/città.md',
      ]);
      expect(r.entries.first.isDirectory, isTrue);
      expect(
        utf8.decode(r.read(r.find('settings.yaml')!)),
        'work_minutes_per_day: 240\n',
      );
      expect(
        utf8.decode(r.read(r.find('elementi/città.md')!)),
        'accenti àèìòù\n',
      );
      final a1 = r.find('aree/a1.md')!;
      expect(a1.method, 8);
      expect(
        utf8.decode(r.read(a1)),
        startsWith('---\nid: a1\nname: Area\n---\n'),
      );
      expect(a1.modified, DateTime.utc(2026, 11, 16, 9, 30, 10));
    });
  });

  group('archivi non validi', () {
    test('non è uno ZIP / troncato', () {
      expect(
        () => ZipReader(Uint8List.fromList(utf8.encode('ciao'))),
        throwsFormatException,
      );
      expect(() => ZipReader(Uint8List(0)), throwsFormatException);
      final good = zipOf({'a.md': utf8.encode('x' * 200)});
      final cut = Uint8List.sublistView(good, 0, good.length - 10);
      expect(() => ZipReader(cut), throwsFormatException);
    });

    test('dati danneggiati: il CRC lo rileva', () {
      final bytes = zipOf({'a.md': utf8.encode('contenuto da non toccare')});
      // il contenuto (non compresso, è breve) inizia dopo l intestazione locale
      final damaged = Uint8List.fromList(bytes);
      const at =
          30 + 4 + 3; // intestazione + nome (a.md) + 3 byte nel contenuto
      damaged[at] = damaged[at] ^ 0xFF;
      final r = ZipReader(damaged);
      expect(() => r.read(r.entries.single), throwsFormatException);
    });

    test('cifrati: rifiutati', () {
      final bytes = Uint8List.fromList(zipOf({'a.md': utf8.encode('x')}));
      // bit 0 dei flag nell'elenco centrale
      final cd = ByteData.sublistView(bytes);
      var p = -1;
      for (var i = bytes.length - 22; i >= 0; i--) {
        if (cd.getUint32(i, Endian.little) == 0x02014b50) {
          p = i;
          break;
        }
      }
      cd.setUint16(
        p + 8,
        cd.getUint16(p + 8, Endian.little) | 1,
        Endian.little,
      );
      expect(() => ZipReader(bytes), throwsFormatException);
    });
  });

  group('sicurezza dei nomi', () {
    test('isSafeZipName', () {
      for (final ok in ['a.md', 'elementi/a.md', 'città/è.md', 'a/b/c.md']) {
        expect(isSafeZipName(ok), isTrue, reason: ok);
      }
      for (final bad in [
        '',
        '/etc/passwd',
        '../fuori.md',
        'a/../../fuori.md',
        './a.md',
        'a/./b.md',
        r'a\b.md',
        'C:/x.md',
        'a\u0000b',
      ]) {
        expect(isSafeZipName(bad), isFalse, reason: bad);
      }
    });

    test('il writer rifiuta nomi pericolosi', () {
      final w = ZipWriter();
      for (final bad in ['../x.md', '/x.md', r'a\b.md', '']) {
        expect(() => w.add(bad, const []), throwsArgumentError, reason: bad);
      }
    });
  });
}
