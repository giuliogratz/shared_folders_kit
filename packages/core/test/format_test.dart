import 'package:shared_folders_core/shared_folders_core.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 11, 26, 15, 30); // giovedì

  group('formatWhen', () {
    test('oggi, ieri, domani', () {
      expect(formatWhen(DateTime(2026, 11, 26, 9, 12), now), 'oggi alle 09:12');
      expect(
          formatWhen(DateTime(2026, 11, 25, 18, 40), now), 'ieri alle 18:40');
      expect(
          formatWhen(DateTime(2026, 11, 27, 7, 5), now), 'domani alle 07:05');
    });

    test('altri giorni: giorno della settimana, data, e anno se diverso', () {
      expect(formatWhen(DateTime(2026, 11, 23, 8, 5), now),
          'lun 23 nov alle 08:05');
      expect(
          formatWhen(DateTime(2026, 1, 1, 0, 0), now), 'gio 1 gen alle 00:00');
      expect(formatWhen(DateTime(2025, 12, 31, 23, 59), now),
          'mer 31 dic 2025 alle 23:59');
    });

    test(
        'il giorno conta, non le 24 ore: ieri sera è "ieri" anche a un\'ora di distanza',
        () {
      final morning = DateTime(2026, 11, 26, 0, 30);
      expect(formatWhen(DateTime(2026, 11, 25, 23, 50), morning),
          'ieri alle 23:50');
    });

    test('un istante UTC si mostra in ora locale', () {
      final utc = DateTime.utc(2026, 11, 26, 9, 12);
      final local = utc.toLocal();
      final expected = 'alle ${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}';
      expect(formatWhen(utc, utc.toLocal()), endsWith(expected));
    });
  });

  group('formatBytes', () {
    test('byte, kilobyte, megabyte', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(812), '812 B');
      expect(formatBytes(1024), '1 kB');
      expect(formatBytes(34 * 1024), '34 kB');
      expect(formatBytes(1024 * 1024), '1,0 MB');
      expect(formatBytes((1.4 * 1024 * 1024).round()), '1,4 MB');
    });
  });
}
