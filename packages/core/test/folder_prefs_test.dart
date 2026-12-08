import 'dart:convert';
import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  test('file mancante: preferenze di partenza', () async {
    await withTempDir((dir) async {
      final p = await FolderPrefs.load(File('${dir.path}/no/prefs.json'));
      expect(p.dataDir, isNull);
      expect(p.dataDirsSeen, isEmpty);
      expect(p.backupDir, isNull);
      expect(p.autoBackup, isTrue);
      expect(p.extra, isEmpty);
    });
  });

  test('salva e rilegge; crea le cartelle mancanti', () async {
    await withTempDir((dir) async {
      final f = File('${dir.path}/config/app/prefs.json');
      final p = await FolderPrefs.load(f);
      p.dataDir = '/dati/app';
      p.dataDirsSeen.addAll(['/dati/b', '/dati/a']);
      p.backupDir = '/backup';
      p.autoBackup = false;
      await p.save();
      expect(filesUnder(dir), ['config/app/prefs.json']); // nessun temporaneo

      final q = await FolderPrefs.load(f);
      expect(q.dataDir, '/dati/app');
      expect(q.dataDirsSeen, {'/dati/a', '/dati/b'});
      expect(q.backupDir, '/backup');
      expect(q.autoBackup, isFalse);
    });
  });

  test('le altre chiavi del file si conservano', () async {
    await withTempDir((dir) async {
      final f = put(
        dir,
        'prefs.json',
        jsonEncode({
          'data_dir': '/x',
          'palette': 'argilla',
          'area_filter': ['a', 'b'],
          'project_view': 'list',
        }),
      );
      final p = await FolderPrefs.load(f);
      expect(p.extra, {
        'palette': 'argilla',
        'area_filter': ['a', 'b'],
        'project_view': 'list',
      });
      p.backupDir = '/b';
      await p.save();
      final raw = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      expect(raw['palette'], 'argilla');
      expect(raw['area_filter'], ['a', 'b']);
      expect(raw['project_view'], 'list');
      expect(raw['data_dir'], '/x');
      expect(raw['backup_dir'], '/b');
    });
  });

  test('file illeggibile o con tipi sbagliati: non lancia', () async {
    await withTempDir((dir) async {
      final broken = put(dir, 'rotto.json', '{non è json');
      expect((await FolderPrefs.load(broken)).dataDir, isNull);
      final list = put(dir, 'lista.json', '[1, 2]');
      expect((await FolderPrefs.load(list)).dataDir, isNull);
      final wrong = put(
        dir,
        'tipi.json',
        jsonEncode({
          'data_dir': 5,
          'data_dirs_seen': 'no',
          'backup_dir': true,
          'auto_backup': 'sì',
        }),
      );
      final p = await FolderPrefs.load(wrong);
      expect(p.dataDir, isNull);
      expect(p.dataDirsSeen, isEmpty);
      expect(p.backupDir, isNull);
      expect(p.autoBackup, isTrue);
    });
  });

  test('un elenco con voci non testuali: si tengono solo le stringhe',
      () async {
    await withTempDir((dir) async {
      final f = put(
        dir,
        'p.json',
        jsonEncode({
          'data_dirs_seen': ['/a', 3, null, '/b'],
        }),
      );
      expect((await FolderPrefs.load(f)).dataDirsSeen, {'/a', '/b'});
    });
  });
}
