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
}
