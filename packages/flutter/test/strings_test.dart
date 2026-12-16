// Prove dei testi (senza interfaccia): `strings.dart` non importa Flutter,
// quindi girano anche con `dart test`. Le schermate vere (pulsanti, dialoghi)
// si provano a mano o con `flutter test` su un widget.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:shared_folders_flutter/src/strings.dart';

/// Ogni frase di [SharedFoldersStrings], con un valore di prova per gli
/// argomenti. `SharedFoldersStringsEn` **implementa** la classe, quindi non
/// compila finché non ha una frase per ogni membro italiano; questo elenco
/// va completato quando se ne aggiunge una, e il test sotto controlla che
/// ogni frase inglese sia davvero tradotta (non una copia dell'italiano).
Map<String, String> phrases(SharedFoldersStrings s) => {
      'cancel': s.cancel,
      'browse': s.browse,
      'folder': s.folder,
      'useThisFolder': s.useThisFolder,
      'when': s.when(DateTime(2026, 11, 25, 18, 40), DateTime(2026, 11, 26)),
      'size': s.size(1024 * 1024),
      'internalStorage': s.internalStorage,
      'newFolder': s.newFolder,
      'newFolderName': s.newFolderName,
      'create': s.create,
      'parentFolder': s.parentFolder,
      'noSubfolders': s.noSubfolders,
      'useFolder': s.useFolder('N1'),
      'cannotReadFolder': s.cannotReadFolder('E1'),
      'cannotCreateFolder': s.cannotCreateFolder('E1'),
      'invalidFolderName': s.invalidFolderName('N1'),
      'storageTitle': s.storageTitle,
      'storageBody': s.storageBody,
      'storageButton': s.storageButton,
      'chooseBackupTitle': s.chooseBackupTitle,
      'restore': s.restore,
      'restoreConfirmTitle': s.restoreConfirmTitle('W1'),
      'restoreReplacing': s.restoreReplacing,
      'restoreIntoEmpty': s.restoreIntoEmpty('D1'),
      'restoreIntoEmpty(null)': s.restoreIntoEmpty(null),
      'mountWarning': s.mountWarning,
      'backupDirTitle': s.backupDirTitle,
      'backupDirHelp': s.backupDirHelp,
      'autoBackup': s.autoBackup,
      'autoBackupHint': s.autoBackupHint,
      'backupNow': s.backupNow,
      'restoreEllipsis': s.restoreEllipsis,
      'restoreFromFile': s.restoreFromFile,
      'restoreFileConfirmTitle': s.restoreFileConfirmTitle('F1.zip'),
      'changeFolderEllipsis': s.changeFolderEllipsis,
      'backupDone': s.backupDone,
      'backupFailed': s.backupFailed('E1'),
      'restoreFailed': s.restoreFailed('E1'),
      'restored': s.restored(3, 0),
      'restored(skipped)': s.restored(3, 2),
      'noBackupsYet': s.noBackupsYet,
      'backupSummary': s.backupSummary('W1', 4, 30),
      'backupNote': s.backupNote,
      'haveDataTitle': s.haveDataTitle,
      'haveDataHint': s.haveDataHint,
      'noBackupsFound': s.noBackupsFound,
      'lastBackupSummary': s.lastBackupSummary('W1', 4),
      'restoreFromBackup': s.restoreFromBackup,
      'changeBackupFolder': s.changeBackupFolder,
      'unreachableTitle': s.unreachableTitle,
      'unreachableBody': s.unreachableBody('R1'),
      'retry': s.retry,
      'stillUnreachable': s.stillUnreachable,
      'chooseAnotherFolder': s.chooseAnotherFolder,
      'useAsNew': s.useAsNew,
      'useAsNewTitle': s.useAsNewTitle,
      'useAsNewBody': s.useAsNewBody('D1'),
      'useAsNewBody(null)': s.useAsNewBody(null),
      'createNewFolder': s.createNewFolder,
      'changeDataTitle': s.changeDataTitle,
      'changeDataHelp': s.changeDataHelp,
      'newDataFolderLabel': s.newDataFolderLabel,
      'invalidFolder': s.invalidFolder,
      'conflictsTitle': s.conflictsTitle,
      'conflictsIntro': s.conflictsIntro,
      'conflictsNone': s.conflictsNone,
      'conflictsParked(1)': s.conflictsParked(1),
      'conflictsParked(3)': s.conflictsParked(3),
      'conflictsResolved(1)': s.conflictsResolved(1),
      'conflictsResolved(2)': s.conflictsResolved(2),
      'conflictsIdenticalRemoved(1)': s.conflictsIdenticalRemoved(1),
      'conflictsIdenticalRemoved(3)': s.conflictsIdenticalRemoved(3),
      'conflictsLoadError': s.conflictsLoadError('E1'),
      'conflictUnreadable': s.conflictUnreadable,
      'conflictModified': s.conflictModified('W1'),
      'conflictParkedVersion': s.conflictParkedVersion,
      'conflictCurrentVersion': s.conflictCurrentVersion,
      'conflictCurrentMissing': s.conflictCurrentMissing,
      'conflictNoDifferences': s.conflictNoDifferences,
      'conflictDiffLegend': s.conflictDiffLegend,
      'conflictSkipped(1)': s.conflictSkipped(1),
      'conflictSkipped(7)': s.conflictSkipped(7),
      'conflictShowAll': s.conflictShowAll,
      'conflictShowChanges': s.conflictShowChanges,
      'conflictInvalidNote': s.conflictInvalidNote,
      'conflictRestore': s.conflictRestore,
      'conflictDiscard': s.conflictDiscard,
      'conflictRestoreTitle': s.conflictRestoreTitle,
      'conflictRestoreBody': s.conflictRestoreBody('N1'),
      'conflictDiscardTitle': s.conflictDiscardTitle,
      'conflictDiscardBody': s.conflictDiscardBody,
      'conflictRestored': s.conflictRestored,
      'conflictDiscarded': s.conflictDiscarded,
      'conflictActionFailed': s.conflictActionFailed('E1'),
    };

void main() {
  const it = SharedFoldersStrings(appName: 'Fermento');
  const en = SharedFoldersStringsEn(appName: 'Fermento');

  test('ogni frase italiana ha una traduzione inglese diversa dall\'originale',
      () {
    final a = phrases(it), b = phrases(en);
    expect(b.keys.toList(), a.keys.toList());
    for (final k in a.keys) {
      expect(a[k]!.isNotEmpty, isTrue, reason: 'it $k');
      expect(b[k]!.isNotEmpty, isTrue, reason: 'en $k');
      expect(b[k] == a[k], isFalse, reason: '$k è uguale nelle due lingue');
    }
  });

  test('gli argomenti compaiono nelle frasi, in tutte e due le lingue', () {
    for (final s in [it, en]) {
      expect(s.storageBody, contains('Fermento'));
      expect(s.backupNote, contains('Fermento'));
      expect(s.unreachableBody('R1'), contains('R1'));
      expect(s.unreachableBody('R1'), contains('Fermento'));
      expect(s.useAsNewBody('D1'), contains('D1'));
      expect(s.useAsNewBody('D1'), contains('Fermento'));
      expect(s.changeDataHelp, contains('Fermento'));
      expect(s.useFolder('N1'), contains('"N1"'));
      expect(s.invalidFolderName('N1'), contains('"N1"'));
      expect(s.restoreConfirmTitle('W1'), contains('W1'));
      expect(s.restoreFileConfirmTitle('F1.zip'), contains('"F1.zip"'));
      expect(s.restoreIntoEmpty('D1'), contains('D1'));
      expect(s.restoreIntoEmpty(null), isNot(contains('null')));
      expect(s.useAsNewBody(null), isNot(contains('null')));
      final summary = s.backupSummary('W1', 4, 30);
      expect(summary, contains('W1'));
      expect(summary, contains('4'));
      expect(summary, contains('30'));
      expect(s.restored(3, 2), contains('3'));
      expect(s.restored(3, 2), contains('2'));
      expect(s.restored(3, 2), contains('Fermento'));
      expect(s.conflictsIntro, contains('Fermento'));
      expect(s.conflictsParked(3), contains('3'));
      expect(s.conflictsParked(1), isNot(contains('1 versioni')));
      expect(s.conflictsResolved(2), contains('2'));
      expect(s.conflictsResolved(1), isNot(contains('1 conflitti')));
      expect(s.conflictsIdenticalRemoved(3), contains('3'));
      expect(s.conflictsIdenticalRemoved(1), isNot(contains('1 copie')));
      expect(s.conflictsLoadError('E1'), contains('E1'));
      expect(s.conflictModified('W1'), contains('W1'));
      expect(s.conflictSkipped(7), contains('7'));
      expect(s.conflictRestoreBody('N1'), contains('"N1"'));
      expect(s.conflictActionFailed('E1'), contains('E1'));
    }
  });

  test('i testi inglesi non contengono parole italiane tipiche', () {
    const italian = [
      'cartella',
      'cartelle',
      ' non ',
      ' che ',
      ' di ',
      ' il ',
      ' la ',
      ' un ',
      'ripristin',
      'dati ',
      'errore',
    ];
    for (final e in phrases(en).entries) {
      final text = ' ${e.value.toLowerCase()} ';
      for (final w in italian) {
        expect(text.contains(w), isFalse,
            reason: '${e.key}: "$w" in ${e.value}');
      }
    }
  });

  test('date e dimensioni usano il formato della lingua', () {
    final at = DateTime(2026, 11, 25, 18, 40);
    final now = DateTime(2026, 11, 26, 10);
    expect(it.when(at, now), 'ieri alle 18:40');
    expect(en.when(at, now), 'yesterday at 18:40');
    expect(it.size((1.4 * 1024 * 1024).round()), '1,4 MB');
    expect(en.size((1.4 * 1024 * 1024).round()), '1.4 MB');
  });

  test('restored: singolare e plurale in inglese', () {
    expect(en.restored(1, 0), 'Restored 1 file');
    expect(en.restored(2, 0), 'Restored 2 files');
    expect(en.restored(5, 1), contains('1 entry skipped'));
    expect(en.restored(5, 2), contains('2 entries skipped'));
  });

  group('explain: gli errori del nucleo', () {
    test('in inglese si traducono', () {
      expect(
        en.explain(const NothingToBackupException()),
        'There is nothing to save yet',
      );
      expect(
        en.explain(const NothingToRestoreException()),
        'The archive contains no data to restore',
      );
      expect(
        en.explain(const FolderUnavailableException()),
        'The data folder is not available',
      );
      expect(
        en.explain(const FormatException('Non è un archivio ZIP')),
        contains('not a valid zip'),
      );
      expect(en.explain(StateError('boom')), contains('boom'));
      expect(
        en.restoreFailed(const NothingToRestoreException()),
        'Restore failed: The archive contains no data to restore',
      );
      expect(
        en.backupFailed(const NothingToBackupException()),
        'Backup failed: There is nothing to save yet',
      );
    });

    test('in italiano: il messaggio, senza "FormatException:"', () {
      expect(
        it.explain(const FormatException('Non è un archivio ZIP')),
        'Non è un archivio ZIP',
      );
      expect(
        it.restoreFailed(const FormatException('Non è un archivio ZIP')),
        'Ripristino non riuscito: Non è un archivio ZIP',
      );
      expect(
        it.explain(const NothingToBackupException()),
        "Non c'è ancora niente da salvare",
      );
      expect(it.explain(StateError('boom')), contains('boom'));
    });
  });

  test('forLanguage: italiano predefinito, inglese a richiesta', () {
    expect(
      SharedFoldersStrings.forLanguage(KitLanguage.italian).cancel,
      'Annulla',
    );
    expect(
      SharedFoldersStrings.forLanguage(KitLanguage.english).cancel,
      'Cancel',
    );
    expect(
      SharedFoldersStrings.forLanguage(KitLanguage.english, appName: 'Stuff')
          .appName,
      'Stuff',
    );
    expect(SharedFoldersStrings.forLanguage(KitLanguage.english).appName,
        'the app');
    expect(const SharedFoldersStrings().appName, "l'app");
  });

  test('un\'app può ridefinire una sola frase estendendo l\'italiano', () {
    const custom = _Custom();
    expect(custom.cancel, 'Basta');
    expect(custom.browse, 'Sfoglia');
  });
}

class _Custom extends SharedFoldersStrings {
  const _Custom();
  @override
  String get cancel => 'Basta';
}
