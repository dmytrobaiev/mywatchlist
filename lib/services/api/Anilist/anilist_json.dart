/// Lenient readers of AniList's JSON answers, shared by the AniList services.
library;

/// [v] as an int, 0 when it is not a number.
int anilistInt(Object? v) => v is num ? v.toInt() : 0;

/// [v] as an int, null when it is not a number.
int? anilistIntOrNull(Object? v) => v is num ? v.toInt() : null;

/// [v] trimmed, null when it is not a string or is blank.
String? anilistText(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

/// `pageInfo.hasNextPage` of a page or connection object.
bool anilistHasNextPage(Object? connection) {
  final info = connection is Map ? connection['pageInfo'] : null;
  return info is Map && info['hasNextPage'] == true;
}
