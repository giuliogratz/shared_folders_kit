import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'isIgnorable: nascosti, temporanei di Syncthing e copie degli editor',
    () {
      for (final n in [
        '.nascosto.md',
        '.syncthing.nota.md.tmp',
        '.nota.md.tmp-1a2b3c', // scrittura atomica
        '~syncthing~nota.md.tmp', // Syncthing su Windows
        'nota.md~',
        '.stfolder',
      ]) {
        expect(SyncNames.isIgnorable(n), isTrue, reason: n);
      }
      for (final n in [
        'nota.md',
        'config.json',
        'nota.sync-conflict-20261116-101010-ABCDEFG.md',
        'a~b.md',
      ]) {
        expect(SyncNames.isIgnorable(n), isFalse, reason: n);
      }
    },
  );

  test('isConflict riconosce le copie in conflitto di Syncthing', () {
    expect(
      SyncNames.isConflict('nota.sync-conflict-20261116-101010-ABCDEFG.md'),
      isTrue,
    );
    expect(SyncNames.isConflict('nota.md'), isFalse);
    expect(SyncNames.isConflict('sync-conflict.md'), isFalse);
  });

  test('baseName: ultimo elemento con / o \\', () {
    expect(SyncNames.baseName('notes/a.md'), 'a.md');
    expect(SyncNames.baseName('a.md'), 'a.md');
    expect(SyncNames.baseName(r'notes\a.md'), 'a.md');
    expect(SyncNames.baseName('x/y/z.md'), 'z.md');
  });

  test('versioni messe da parte: isParked, isOpenConflict', () {
    const open = 'nota.sync-conflict-20261116-101010-ABCDEFG.md';
    expect(SyncNames.isParked('$open.risolto'), isTrue);
    expect(SyncNames.isParked(open), isFalse);
    expect(SyncNames.isParked('nota.md.risolto'), isTrue);
    expect(SyncNames.isOpenConflict(open), isTrue);
    expect(SyncNames.isOpenConflict('$open.risolto'), isFalse);
    expect(SyncNames.isOpenConflict('nota.md'), isFalse);
    // isConflict non cambia: riconosce anche quelle messe da parte
    expect(SyncNames.isConflict('$open.risolto'), isTrue);
  });

  test('conflictOriginal: dal nome della copia al nome del documento', () {
    const m = '.sync-conflict-20261116-101010-ABCDEFG';
    for (final (name, original) in [
      ('nota$m.md', 'nota.md'),
      ('nota$m.md.risolto', 'nota.md'),
      ('a.tar$m.gz', 'a.tar.gz'), // Syncthing tiene solo l'ultima estensione
      ('Makefile$m', 'Makefile'),
      ('settings$m.json', 'settings.json'),
      (
        'x.sync-conflict-20261116-101010.md',
        'x.md'
      ), // senza id del dispositivo
      // una copia di una copia risale al documento di partenza
      ('a$m.sync-conflict-20261117-090000-HIJKLMN.json', 'a.json'),
      ('a$m.sync-conflict-20261117-090000-HIJKLMN', 'a'),
      ('nota$m-locale-1a2b3c4d.md.risolto', 'nota.md'),
    ]) {
      expect(SyncNames.conflictOriginal(name), original, reason: name);
    }
    for (final name in [
      'nota.md',
      'nota.md.risolto',
      '.sync-conflict-20261116-101010-ABCDEFG.md', // niente prima del marcatore
      'nota.sync-conflict-', // niente dopo
      'sync-conflict.md',
    ]) {
      expect(SyncNames.conflictOriginal(name), isNull, reason: name);
    }
  });
}
