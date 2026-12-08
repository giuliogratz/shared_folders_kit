import 'dart:io';

import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

import 'support.dart';

void main() {
  group('defaultBackupDir', () {
    test('Linux: XDG_DATA_HOME, altrimenti ~/.local/share', () {
      final a = DeviceDirs(
        appName: 'Stuff',
        os: DeviceOs.linux,
        environment: const {'HOME': '/home/anna', 'XDG_DATA_HOME': '/dati'},
      );
      expect(a.defaultBackupDir(), '/dati/stuff/backup');
      final b = DeviceDirs(
        appName: 'Stuff',
        os: DeviceOs.linux,
        environment: const {'HOME': '/home/anna'},
      );
      expect(b.defaultBackupDir(), '/home/anna/.local/share/stuff/backup');
    });

    test('il nome per Linux si può scegliere', () {
      final d = DeviceDirs(
        appName: 'Granaio',
        appSlug: 'il-granaio',
        os: DeviceOs.linux,
        environment: const {'HOME': '/h'},
      );
      expect(d.defaultBackupDir(), '/h/.local/share/il-granaio/backup');
    });

    test('Windows: %LOCALAPPDATA%\\Nome\\backup', () {
      final d = DeviceDirs(
        appName: 'Fermento',
        os: DeviceOs.windows,
        environment: const {
          'LOCALAPPDATA': r'C:\Users\anna\AppData\Local',
          'USERPROFILE': r'C:\Users\anna',
        },
      );
      expect(
        d.defaultBackupDir(),
        r'C:\Users\anna\AppData\Local\Fermento\backup',
      );
    });

    test(
      'Android: accanto alla cartella dei dati, nella memoria del telefono',
      () {
        final d = DeviceDirs(appName: 'Stuff', os: DeviceOs.android);
        expect(d.defaultBackupDir(), '/storage/emulated/0/Stuff-backup');
        expect(
          d.defaultBackupDir(androidRoot: '/storage/1234-ABCD'),
          '/storage/1234-ABCD/Stuff-backup',
        );
      },
    );
  });

  group('exportDir', () {
    test('Android e Windows', () async {
      final a = DeviceDirs(appName: 'Stuff', os: DeviceOs.android);
      expect(await a.exportDir(), '/storage/emulated/0/Download');
      final w = DeviceDirs(
        appName: 'Stuff',
        os: DeviceOs.windows,
        environment: const {'USERPROFILE': r'C:\Users\anna'},
      );
      expect(await w.exportDir(), r'C:\Users\anna\Downloads');
    });

    test('Linux: usa la cartella dei download localizzata', () async {
      await withTempDir((home) async {
        Directory('${home.path}/Scaricati').createSync();
        put(
          home,
          '.config/user-dirs.dirs',
          '# commento\nXDG_DOWNLOAD_DIR="\$HOME/Scaricati"\n',
        );
        final d = DeviceDirs(
          appName: 'Stuff',
          os: DeviceOs.linux,
          environment: {'HOME': home.path},
        );
        expect(await d.exportDir(), '${home.path}/Scaricati');
      });
    });

    test('Linux: ripiego su ~/Downloads, poi sulla home', () async {
      await withTempDir((home) async {
        final d = DeviceDirs(
          appName: 'Stuff',
          os: DeviceOs.linux,
          environment: {'HOME': home.path},
        );
        expect(await d.exportDir(), home.path);
        Directory('${home.path}/Downloads').createSync();
        expect(await d.exportDir(), '${home.path}/Downloads');
        // user-dirs.dirs che punta a una cartella inesistente: si ripiega
        put(
          home,
          '.config/user-dirs.dirs',
          'XDG_DOWNLOAD_DIR="\$HOME/Inesistente"\n',
        );
        expect(await d.exportDir(), '${home.path}/Downloads');
      });
    });
  });
}
