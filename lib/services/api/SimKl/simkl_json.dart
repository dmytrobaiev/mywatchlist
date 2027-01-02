// Lenient readers of the JSON sent by Simkl and the metadata API: a field of the wrong type
// reads as null (or empty), never as an error.

/// A number, or a numeric string.
int? simklInt(Object? v) => v is num ? v.toInt() : (v is String ? int.tryParse(v.trim()) : null);

/// A number, or a numeric string.
double? simklDouble(Object? v) => v is num ? v.toDouble() : (v is String ? double.tryParse(v.trim()) : null);

/// Trimmed text; null when empty.
String? simklText(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// An ISO 8601 date or date-time.
DateTime? simklDate(Object? v) {
  final t = simklText(v);
  return t == null ? null : DateTime.tryParse(t);
}

/// The maps of a list (other items are skipped).
List<Map<Object?, Object?>> simklMaps(Object? v) => v is List ? [for (final e in v) if (e is Map) e] : const [];

/// A map, else empty.
Map<Object?, Object?> simklMap(Object? v) => v is Map ? v : const {};

/// Text longer than this (in characters) is decoded off the UI isolate.
const int simklIsolateDecodeLength = 32 * 1024;
