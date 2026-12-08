import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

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
  });
}
