/// Readers of the loose values in Kitsu's JSON answers (GraphQL and JSON:API): each one gives
/// null for a value of the wrong type instead of throwing.
library;

Map<String, dynamic>? kitsuMap(Object? v) => v is Map<String, dynamic> ? v : null;

/// The value as trimmed text, null when empty.
String? kitsuStr(Object? v) {
  if (v == null) return null;
  final s = v.toString().trim();
  return s.isEmpty ? null : s;
}

int? kitsuInt(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v) : null);

double? kitsuDouble(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) : null);

/// The first text of a locale map (`{"en": "..."}`), English first.
String? kitsuLocalized(Object? v) {
  final m = kitsuMap(v);
  if (m == null) return null;
  final en = kitsuStr(m['en']);
  if (en != null) return en;
  for (final value in m.values) {
    final s = kitsuStr(value);
    if (s != null) return s;
  }
  return null;
}
