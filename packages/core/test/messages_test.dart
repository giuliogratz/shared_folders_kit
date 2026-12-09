import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

/// Tutte le frasi di [FolderMessages], con un valore di prova per gli
/// argomenti. Se si aggiunge una frase in italiano, `FolderMessagesEn` non
/// compila finché non ha la sua (implementa la classe), e questo elenco
/// va completato: il test sotto controlla che ogni frase sia tradotta davvero.
Map<String, String> phrases(FolderMessages m) => {
      'missing': m.missing,
      'lostData': m.lostData,
      'unreadable': m.unreadable('D0'),
      'unreadable(null)': m.unreadable(null),
      'notReachable': m.notReachable('M1'),
      'cannotUse': m.cannotUse('E1'),
      'cannotCreate': m.cannotCreate('E1'),
      'cannotOpen': m.cannotOpen('E1'),
      'readError': m.readError('E1'),
      'backupDirInside': m.backupDirInside,
      'cannotUseBackupDir': m.cannotUseBackupDir('E1'),
      'invalidFolderName': m.invalidFolderName('N1'),
      'markerText': m.markerText,
      'stignoreHeader': m.stignoreHeader,
      'describe(missing)': m.describe(const FolderProbe(FolderStatus.missing)),
      'describe(lostData)':
          m.describe(const FolderProbe(FolderStatus.lostData)),
      'describe(unreadable)':
          m.describe(const FolderProbe(FolderStatus.unreadable, 'D1')),
    };

void main() {
  const it = FolderMessages(appName: 'Fermento');
  const en = FolderMessagesEn(appName: 'Fermento');

  test(
      'ogni frase italiana ha la sua traduzione inglese, diversa dall\'originale',
      () {
    final a = phrases(it), b = phrases(en);
    expect(b.keys.toList(), a.keys.toList());
    for (final k in a.keys) {
      expect(a[k]!.isNotEmpty, isTrue, reason: 'it $k');
      expect(b[k]!.isNotEmpty, isTrue, reason: 'en $k');
      expect(b[k] == a[k], isFalse,
          reason: '$k è uguale in italiano e inglese');
    }
  });

  test('gli argomenti compaiono nella frase, in tutte e due le lingue', () {
    for (final m in [it, en]) {
      expect(m.lostData, contains('Fermento'));
      expect(m.markerText, contains('Fermento'));
      expect(m.stignoreHeader, contains('Fermento'));
      expect(m.notReachable('M1'), contains('M1'));
      expect(m.cannotUse('E1'), contains('E1'));
      expect(m.cannotCreate('E1'), contains('E1'));
      expect(m.cannotOpen('E1'), contains('E1'));
      expect(m.readError('E1'), contains('E1'));
      expect(m.cannotUseBackupDir('E1'), contains('E1'));
      expect(m.invalidFolderName('N1'), contains('"N1"'));
      expect(m.unreadable('D1'), contains('D1'));
      expect(
        m.describe(const FolderProbe(FolderStatus.unreadable, 'D1')),
        contains('D1'),
      );
      expect(m.describe(const FolderProbe(FolderStatus.ok)), '');
    }
  });

  test('i testi inglesi non contengono parole italiane tipiche', () {
    const italian = [
      'cartella',
      ' non ',
      ' che ',
      ' di ',
      'impossibile',
      'errore',
      'dati ',
    ];
    for (final e in phrases(en).entries) {
      final text = ' ${e.value.toLowerCase()} ';
      for (final w in italian) {
        // "dati" e " di " non sono parole inglesi; le altre nemmeno
        expect(text.contains(w), isFalse,
            reason: '${e.key}: "$w" in ${e.value}');
      }
    }
  });

  test('il nome predefinito dell\'app dipende dalla lingua', () {
    expect(const FolderMessages().appName, "l'app");
    expect(const FolderMessagesEn().appName, 'the app');
    expect(const FolderMessagesEn().lostData, contains('the app'));
  });

  test('forLanguage: italiano predefinito, inglese a richiesta', () {
    expect(
        FolderMessages.forLanguage(KitLanguage.italian), isA<FolderMessages>());
    expect(
      FolderMessages.forLanguage(KitLanguage.italian, appName: 'Stuff').missing,
      'La cartella non esiste.',
    );
    final e = FolderMessages.forLanguage(KitLanguage.english, appName: 'Stuff');
    expect(e is FolderMessagesEn, isTrue);
    expect(e.missing, 'The folder does not exist.');
    expect(e.appName, 'Stuff');
    expect(FolderMessages.forLanguage(KitLanguage.english).appName, 'the app');
  });

  test('un messaggio inglese arriva fino alla sessione', () async {
    final root = await Directory.systemTemp.createTemp('sfk_msg_');
    try {
      final prefs = FolderPrefs(File('${root.path}/prefs.json'));
      final session = FolderSession(
        prefs: prefs,
        layout: DataLayout(directories: [''], accepts: (_) => false),
        backups: BackupService(
          layout: DataLayout(directories: [''], accepts: (_) => false),
        ),
        dirs: DeviceDirs(
          appName: 'Prova',
          os: DeviceOs.linux,
          environment: {'HOME': root.path},
        ),
        read: (dir) async => () {},
        hasData: () => false,
        markerFile: '.prova',
        messages: const FolderMessagesEn(appName: 'Prova'),
      );
      try {
        expect(await session.chooseDataDir('${root.path}/CON'), isFalse);
        expect(session.error, startsWith('The name "CON" is not valid'));
      } finally {
        await session.dispose();
      }
    } finally {
      await root.delete(recursive: true);
    }
  });
}
