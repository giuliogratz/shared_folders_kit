import 'dart:convert';

import 'conflicts.dart';
import 'sync_names.dart';

/// [ConflictCodec] per documenti JSON che sono un oggetto con un campo
/// "data di modifica" (un istante ISO 8601). Chi ha un altro formato scrive il
/// proprio codec.
///
/// La forma canonica è quella che le app scrivono sul disco: chiavi in ordine
/// alfabetico, rientro di due spazi, a capo finale. Due testi con gli stessi
/// dati hanno la stessa forma canonica.
class JsonConflictCodec extends ConflictCodec {
  JsonConflictCodec({
    this.modifiedField = 'modified',
    bool Function(String relPath)? immutable,
    String Function(String relPath, Map<String, dynamic> doc)? describeDocument,
  })  : _immutable = immutable,
        _describe = describeDocument;

  /// Nome del campo con la data di modifica.
  final String modifiedField;

  final bool Function(String relPath)? _immutable;
  final String Function(String relPath, Map<String, dynamic> doc)? _describe;

  /// Il testo con cui un'app scrive [value]: chiavi in ordine, rientro di due
  /// spazi, a capo finale.
  static String canonicalText(Object? value) =>
      '${const JsonEncoder.withIndent('  ').convert(_sorted(value))}\n';

  static Object? _sorted(Object? v) {
    if (v is Map) {
      final keys = v.keys.map((k) => k.toString()).toList()..sort();
      return {for (final k in keys) k: _sorted(v[k])};
    }
    if (v is List) return [for (final e in v) _sorted(e)];
    return v;
  }

  Map<String, dynamic>? _decode(String text) {
    try {
      final data = jsonDecode(text);
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } on FormatException {
      return null;
    }
  }

  @override
  ConflictDocument? parse(String relPath, String text) {
    final map = _decode(text);
    if (map == null) return null;
    final m = map[modifiedField];
    return ConflictDocument(
      canonical: canonicalText(map),
      modified: m is String ? DateTime.tryParse(m)?.toUtc() : null,
    );
  }

  @override
  String restamp(String relPath, String text, DateTime at) {
    final map = _decode(text);
    if (map == null) {
      throw const FormatException('Non è un documento JSON');
    }
    if (map.containsKey(modifiedField)) {
      map[modifiedField] = at.toUtc().toIso8601String();
    }
    return canonicalText(map);
  }

  @override
  String describe(String relPath, String text) {
    final map = _decode(text);
    if (map == null) return SyncNames.baseName(relPath);
    return _describe?.call(relPath, map) ?? SyncNames.baseName(relPath);
  }

  @override
  bool isImmutable(String relPath) => _immutable?.call(relPath) ?? false;
}
