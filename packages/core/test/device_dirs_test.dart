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

  group('prefsFile e cartella dati proposta', () {
    test('Linux', () {
      final d = DeviceDirs(
        appName: 'Stuff',
        os: DeviceOs.linux,
        environment: const {'HOME': '/home/anna'},
      );
      expect(d.prefsFile(), '/home/anna/.config/stuff/prefs.json');
      expect(d.suggestedDataDir(), '/home/anna/Stuff');
      final x = DeviceDirs(
        appName: 'Stuff',
        os: DeviceOs.linux,
        environment: const {'HOME': '/h', 'XDG_CONFIG_HOME': '/cfg'},
      );
      expect(x.prefsFile(), '/cfg/stuff/prefs.json');
    });

    test('Windows', () {
      final d = DeviceDirs(
        appName: 'Granaio',
        os: DeviceOs.windows,
        environment: const {
          'APPDATA': r'C:\Users\anna\AppData\Roaming',
          'USERPROFILE': r'C:\Users\anna',
        },
      );
      expect(
          d.prefsFile(), r'C:\Users\anna\AppData\Roaming\Granaio\prefs.json');
      expect(d.suggestedDataDir(), r'C:\Users\anna\Granaio');
    });

    test('Windows: il profilo, non Documenti (che OneDrive può spostare)', () {
      final d = DeviceDirs(
        appName: 'Granaio',
        os: DeviceOs.windows,
        environment: const {
          'USERPROFILE': r'C:\Users\anna',
          'OneDrive': r'C:\Users\anna\OneDrive',
        },
      );
      expect(d.suggestedDataDir(), r'C:\Users\anna\Granaio');
      expect(d.suggestedDataDir().contains('OneDrive'), isFalse);
      expect(d.suggestedDataDir().contains('Documen'), isFalse);
    });

    test('Android: cartella privata dell\'app e memoria del telefono', () {
      final d = DeviceDirs(appName: 'Fermento', os: DeviceOs.android);
      expect(d.prefsFile(androidFilesDir: '/data/user/0/x/files'),
          '/data/user/0/x/files/prefs.json');
      expect(d.suggestedDataDir(), '/storage/emulated/0/Fermento');
      expect(d.suggestedDataDir(androidRoot: '/storage/1234-ABCD'),
          '/storage/1234-ABCD/Fermento');
    });
  });

  group('exportDir', () {
    test('Android', () async {
      final a = DeviceDirs(appName: 'Stuff', os: DeviceOs.android);
      expect(await a.exportDir(), '/storage/emulated/0/Download');
    });

    group('Windows', () {
      DeviceDirs win(Set<String> existing, [Map<String, String>? env]) =>
          DeviceDirs(
            appName: 'Stuff',
            os: DeviceOs.windows,
            environment: env ?? const {'USERPROFILE': r'C:\Users\anna'},
            directoryExists: (p) async => existing.contains(p),
          );

      test('Downloads del profilo, se esiste', () async {
        final w = win({r'C:\Users\anna\Downloads'});
        expect(await w.exportDir(), r'C:\Users\anna\Downloads');
      });

      test('se Downloads non esiste: il profilo', () async {
        final w = win({r'C:\Users\anna'});
        expect(await w.exportDir(), r'C:\Users\anna');
      });

      test('senza USERPROFILE: non inventa un percorso', () async {
        final w = win({}, const {});
        expect(await w.exportDir(), '.');
      });

      test('controlla davvero il disco (senza finte)', () async {
        // Su Linux un percorso "C:\…" non esiste: si ripiega sul profilo
        if (Platform.isWindows) return;
        final w = DeviceDirs(
          appName: 'Stuff',
          os: DeviceOs.windows,
          environment: const {'USERPROFILE': r'C:\Users\nessuno'},
        );
        expect(await w.exportDir(), r'C:\Users\nessuno');
      });
    });

    test(
        'Linux: il controllo di esistenza è lo stesso per la cartella '
        'localizzata e per Downloads', () async {
      final asked = <String>[];
      final d = DeviceDirs(
        appName: 'Stuff',
        os: DeviceOs.linux,
        environment: const {'HOME': '/home/anna'},
        directoryExists: (p) async {
          asked.add(p);
          return p == '/home/anna/Downloads';
        },
      );
      expect(await d.exportDir(), '/home/anna/Downloads');
      expect(asked, ['/home/anna/Downloads']);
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
