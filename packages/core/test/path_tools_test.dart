import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

/// Il nome con i caratteri di controllo resi visibili (`\n`, `\u0000`...).
String _show(String name) => name.isEmpty
    ? '(vuoto)'
    : name.runes
        .map(
          (c) => c < 0x20 || c == 0x7f
              ? '\\u${c.toRadixString(16).padLeft(4, '0')}'
              : String.fromCharCode(c),
        )
        .join();

void main() {
  group('expand', () {
    const env = {'HOME': '/home/anna'};
    // i percorsi di questi test sono "alla Linux": su Windows `absolute`
    // aggiunge la lettera del disco
    final skip = Platform.isWindows;

    test('espande ~ e ~/…', () {
      if (skip) return;
      expect(PathTools.expand('~', environment: env), '/home/anna');
      expect(
        PathTools.expand('~/Documenti/x', environment: env),
        '/home/anna/Documenti/x',
      );
      expect(PathTools.expand('  ~/x  ', environment: env), '/home/anna/x');
    });

    test('USERPROFILE (Windows) e ~\\…', () {
      if (skip) return;
      final p = PathTools.expand(
        r'~\dati',
        environment: const {'USERPROFILE': '/home/win'},
      );
      expect(p, r'/home/win\dati');
    });

    test('un percorso relativo diventa assoluto', () {
      if (skip) return;
      final p = PathTools.expand('dati', environment: env);
      expect(
        p,
        '${Directory.current.absolute.path}/dati'.replaceAll('//', '/'),
      );
      expect(Directory(p).isAbsolute, isTrue);
    });

    test('un percorso assoluto resta com\'è', () {
      if (skip) return;
      expect(PathTools.expand('/mnt/dati', environment: env), '/mnt/dati');
    });

    test('~utente non è espanso (non è la home di questo utente)', () {
      if (skip) return;
      final p = PathTools.expand('~altro/x', environment: env);
      expect(p.contains('/home/anna'), isFalse);
    });
  });

  test('normalize: separatori e / finale', () {
    expect(PathTools.normalize(r'C:\Dati\Stuff\\'), 'C:/Dati/Stuff');
    expect(PathTools.normalize('/'), '/');
    expect(PathTools.normalize('/a/b/'), '/a/b');
  });

  test('normalize: toglie il prefisso a percorso lungo di Windows', () {
    expect(PathTools.normalize(r'\\?\C:\Dati\Stuff'), 'C:/Dati/Stuff');
    expect(PathTools.normalize(r'\\?\UNC\server\cond\x'), '//server/cond/x');
    expect(PathTools.normalize(r'\\?\unc\server\cond'), '//server/cond');
    expect(PathTools.normalize('//?/C:/Dati/'), 'C:/Dati');
    // un percorso comune non cambia
    expect(PathTools.normalize(r'\\server\cond'), '//server/cond');
  });

  group('isInside', () {
    test('coincide o sta dentro', () {
      expect(PathTools.isInside('/a/dati', '/a/dati'), isTrue);
      expect(PathTools.isInside('/a/dati/backup', '/a/dati'), isTrue);
      expect(PathTools.isInside('/a/dati/x/y', '/a/dati/'), isTrue);
    });

    test('una cartella "sorella" con nome simile non è dentro', () {
      expect(PathTools.isInside('/a/dati-backup', '/a/dati'), isFalse);
      expect(PathTools.isInside('/a', '/a/dati'), isFalse);
    });

    test('maiuscole: contano su Linux, non su Windows', () {
      expect(
        PathTools.isInside('/a/Dati/x', '/a/dati', caseSensitive: true),
        isFalse,
      );
      expect(
        PathTools.isInside('/a/Dati/x', '/a/dati', caseSensitive: false),
        isTrue,
      );
    });

    test('separatori di Windows', () {
      expect(
        PathTools.isInside(r'C:\Dati\backup', r'c:\dati', caseSensitive: false),
        isTrue,
      );
    });

    test('prefisso \\\\?\\ di Windows: stesso percorso, stessa risposta', () {
      expect(
        PathTools.isInside(
          r'\\?\C:\Dati\backup',
          r'C:\Dati',
          caseSensitive: false,
        ),
        isTrue,
      );
      expect(
        PathTools.isInside(
          r'C:\Dati\backup',
          r'\\?\c:\dati',
          caseSensitive: false,
        ),
        isTrue,
      );
      expect(
        PathTools.isInside(
          r'\\?\C:\Dati-backup',
          r'C:\Dati',
          caseSensitive: false,
        ),
        isFalse,
      );
    });

    group('percorsi reali (collegamenti simbolici)', () {
      /// Crea un collegamento; se il sistema non lo permette (Windows senza
      /// privilegi) il test non ha niente da dire e termina.
      Future<bool> link(String at, String to) async {
        try {
          await Link(at).create(to);
          return true;
        } on FileSystemException {
          return false;
        }
      }

      test('un collegamento che punta dentro la cartella dei dati', () async {
        await withTempDir((root) async {
          final data = Directory('${root.path}/dati')..createSync();
          if (!await link('${root.path}/scorciatoia', data.path)) return;
          // a parole sembra fuori, ma scrive dentro i dati
          expect(
            PathTools.isInside('${root.path}/scorciatoia', data.path),
            isTrue,
          );
          expect(
            PathTools.isInside('${root.path}/scorciatoia/backup', data.path),
            isTrue,
            reason: 'anche se "backup" non esiste ancora',
          );
          // e al contrario: i dati sono "dentro" la cartella a cui punta il
          // collegamento
          expect(
            PathTools.isInside(data.path, '${root.path}/scorciatoia'),
            isTrue,
          );
        });
      });

      test('un collegamento verso un\'altra parte non rende "dentro"',
          () async {
        await withTempDir((root) async {
          final data = Directory('${root.path}/dati')..createSync();
          final other = Directory('${root.path}/altro')..createSync();
          if (!await link('${root.path}/scorciatoia', other.path)) return;
          expect(
            PathTools.isInside('${root.path}/scorciatoia/backup', data.path),
            isFalse,
          );
          expect(PathTools.isInside(data.path, other.path), isFalse);
        });
      });

      test('un collegamento dentro i dati che esce: per prudenza è "dentro"',
          () async {
        await withTempDir((root) async {
          final data = Directory('${root.path}/dati')..createSync();
          final other = Directory('${root.path}/altro')..createSync();
          if (!await link('${data.path}/uscita', other.path)) return;
          // sul testo sta nei dati: si rifiuta, anche se i file andrebbero
          // altrove (meglio un no di troppo che un backup sincronizzato)
          expect(PathTools.isInside('${data.path}/uscita', data.path), isTrue);
        });
      });

      test('percorsi che non esistono: vale il confronto sul testo', () {
        expect(
          PathTools.isInside('/non/esiste/dati/backup', '/non/esiste/dati'),
          isTrue,
        );
        expect(
            PathTools.isInside('/non/esiste/b', '/non/esiste/dati'), isFalse);
      });
    });
  });

  group('isValidFolderName', () {
    // (nome, valido?) — le stesse regole su tutte le piattaforme
    const table = <(String, bool)>[
      // validi
      ('Dati', true),
      ('Ricette di nonna', true),
      ('dati.2026', true),
      ('.stuff', true),
      ('è à ü 日本', true),
      ('a-b_c (1)', true),
      ('CONTO', true), // inizia come CON, ma non lo è
      ('COM10', true),
      ('COM0', true),
      ('LPT', true),
      ('console.txt', true),
      ('a..b', true),
      ('nul-e', true),
      // vuoti
      ('', false),
      ('   ', false),
      ('\t', false),
      // . e ..
      ('.', false),
      ('..', false),
      // caratteri vietati
      (r'a\b', false),
      ('a/b', false),
      ('a:b', false),
      ('a*b', false),
      ('a?b', false),
      ('a"b', false),
      ('a<b', false),
      ('a>b', false),
      ('a|b', false),
      ('C:', false),
      // caratteri di controllo
      ('a\u0000b', false),
      ('a\nb', false),
      ('a\tb', false),
      ('a\u001fb', false),
      ('a\u007fb', false),
      // finali
      ('Dati.', false),
      ('Dati ', false),
      ('Dati...', false),
      ('Dati. ', false),
      // riservati di Windows
      ('CON', false),
      ('con', false),
      ('Con', false),
      ('PRN', false),
      ('AUX', false),
      ('NUL', false),
      ('nul', false),
      ('COM1', false),
      ('com9', false),
      ('LPT1', false),
      ('lpt9', false),
      ('CON.txt', false),
      ('nul.tar.gz', false),
      ('Aux.md', false),
      ('com3.backup', false),
      ('CON .txt', false),
      ('COM\u00B9', false),
    ];

    for (final (name, ok) in table) {
      test('${ok ? "valido" : "NON valido"}: ${_show(name)}', () {
        expect(PathTools.isValidFolderName(name), ok);
      });
    }

    test('lo stesso risultato su ogni piattaforma (non dipende dal sistema)',
        () {
      // la funzione non legge Platform: qui si controlla solo che i casi
      // tipici di Windows siano rifiutati anche dove (come qui) non
      // servirebbero
      expect(PathTools.isValidFolderName('Dati: nuovi'), isFalse);
      expect(PathTools.isValidFolderName('Prova.'), isFalse);
    });
  });

  group('firstInvalidNewSegment', () {
    test('percorsi tutti esistenti o con nomi validi: nessun problema',
        () async {
      await withTempDir((root) async {
        expect(await PathTools.firstInvalidNewSegment(root.path), isNull);
        expect(
          await PathTools.firstInvalidNewSegment(
              '${root.path}/Dati nuovi/2026'),
          isNull,
        );
        expect(await PathTools.firstInvalidNewSegment('/'), isNull);
        expect(await PathTools.firstInvalidNewSegment(''), isNull);
      });
    });

    test('un nome nuovo non valido viene indicato', () async {
      await withTempDir((root) async {
        expect(
          await PathTools.firstInvalidNewSegment('${root.path}/Dati: nuovi'),
          'Dati: nuovi',
        );
        expect(
          await PathTools.firstInvalidNewSegment('${root.path}/ok/CON/x'),
          'CON',
        );
        expect(
          await PathTools.firstInvalidNewSegment('${root.path}/Prova./x'),
          'Prova.',
        );
      });
    });

    test('un elemento che esiste già non si giudica', () async {
      await withTempDir((root) async {
        // su Linux un nome così si può creare: già esiste, quindi passa
        final odd = Directory('${root.path}/gia: qui');
        try {
          odd.createSync();
        } on FileSystemException {
          return; // su Windows non si può creare: niente da provare
        }
        expect(
          await PathTools.firstInvalidNewSegment('${odd.path}/figlia'),
          isNull,
        );
        expect(
          await PathTools.firstInvalidNewSegment('${odd.path}/figlia:'),
          'figlia:',
        );
      });
    });

    test('. e .. non sono nomi', () async {
      await withTempDir((root) async {
        expect(
          await PathTools.firstInvalidNewSegment('${root.path}/./nuovo/../x'),
          isNull,
        );
      });
    });

    test('radici di Windows: la lettera del disco e la condivisione di rete',
        () async {
      // non esistono su questa macchina: non devono essere giudicate "nomi"
      expect(await PathTools.firstInvalidNewSegment(r'Z:\Dati\Stuff'), isNull);
      expect(await PathTools.firstInvalidNewSegment('Z:/Dati/Stuff'), isNull);
      expect(
        await PathTools.firstInvalidNewSegment(r'\\server\cond\Stuff'),
        isNull,
      );
      expect(
        await PathTools.firstInvalidNewSegment(r'Z:\Dati?\Stuff'),
        'Dati?',
      );
      expect(
        await PathTools.firstInvalidNewSegment(r'\\server\cond\a:b'),
        'a:b',
      );
    });
  });
}
