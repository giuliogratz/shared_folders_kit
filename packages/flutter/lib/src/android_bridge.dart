import 'dart:io';

import 'package:flutter/services.dart';

/// Il ponte verso lo strato Android (`SharedFoldersPlugin.kt`, installato da
/// `tool/android_setup.py`). Su ogni altra piattaforma, e se lo strato non è
/// installato, ogni chiamata non fa nulla e risponde "non so".
///
/// Il nome del canale è `shared_folders/android` ed è lo stesso nel codice
/// Kotlin; un'app che ha già un proprio canale con gli stessi metodi (Stuff:
/// `stuff/android`) lo indica in [channelName].
final class SharedFoldersAndroid {
  const SharedFoldersAndroid({this.channelName = defaultChannel});

  static const String defaultChannel = 'shared_folders/android';

  final String channelName;

  /// Si è su Android.
  bool get available => Platform.isAndroid;

  Future<T?> _call<T>(String method) async {
    if (!available) return null;
    try {
      return await MethodChannel(channelName).invokeMethod<T>(method);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Cartella privata dell'app (qui sta il file delle preferenze).
  Future<String?> filesDir() => _call<String>('filesDir');

  /// Radice della memoria condivisa (di solito `/storage/emulated/0`).
  Future<String?> storageRoot() => _call<String>('storageRoot');

  /// L'app può leggere e scrivere file ovunque (necessario per la cartella
  /// dei dati, sincronizzata da Syncthing). `true` se non si è su Android.
  Future<bool> hasAllFilesAccess() async =>
      !available || (await _call<bool>('hasAllFilesAccess') ?? false);

  /// Apre le impostazioni di sistema (Android 11+) o chiede il permesso
  /// (Android 6-10). L'esito si legge con [hasAllFilesAccess] al ritorno
  /// nell'app.
  Future<void> requestAllFilesAccess() => _call<void>('requestAllFilesAccess');
}
