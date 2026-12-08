/// Testi brevi, in italiano, per mostrare date e dimensioni nelle schermate
/// dei backup ("oggi alle 09:12", "1,4 MB"). Puro Dart: si prova senza
/// interfaccia, e le app che vogliono un'altra lingua usano le proprie
/// funzioni.
library;

const _giorni = ['lun', 'mar', 'mer', 'gio', 'ven', 'sab', 'dom'];
const _mesi = [
  'gen', 'feb', 'mar', 'apr', 'mag', 'giu', //
  'lug', 'ago', 'set', 'ott', 'nov', 'dic',
];

/// "oggi alle 09:12", "ieri alle 18:40", "lun 23 nov alle 08:05" (con
/// l'anno se non è quello di [now]). Gli istanti si mostrano in ora locale.
String formatWhen(DateTime at, DateTime now) {
  final a = at.toLocal();
  final n = now.toLocal();
  final days = DateTime.utc(a.year, a.month, a.day)
      .difference(DateTime.utc(n.year, n.month, n.day))
      .inDays;
  final String day;
  if (days == 0) {
    day = 'oggi';
  } else if (days == -1) {
    day = 'ieri';
  } else if (days == 1) {
    day = 'domani';
  } else {
    final year = a.year == n.year ? '' : ' ${a.year}';
    day = '${_giorni[a.weekday - 1]} ${a.day} ${_mesi[a.month - 1]}$year';
  }
  final hh = a.hour.toString().padLeft(2, '0');
  final mm = a.minute.toString().padLeft(2, '0');
  return '$day alle $hh:$mm';
}

/// "812 B", "34 kB", "1,4 MB".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} kB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
}
