/// Shared JSON parsing helpers for `jikan-edge` (`/v1`, camelCase, `{small, medium, large}` images,
/// `meta.pagination`) with backwards-compatible fallbacks for Jikan v4 / Tenrai (`snake_case`,
/// `images.jpg`, top-level `pagination`).
library;

import 'package:intl/intl.dart';

Map<String, dynamic>? jikanMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

int? jikanInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.replaceAll(',', '').trim());
  return null;
}

double? jikanDouble(Object? value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

String? jikanStr(Object? value) => value is String && value.isNotEmpty ? value : null;

/// Extracts the pagination map from `meta.pagination` (jikan-edge) or top-level `pagination`
/// (Jikan v4 / Tenrai). Returns `null` when the route is unpaginated.
Map<String, dynamic>? jikanPagination(Map<String, dynamic> json) {
  final meta = jikanMap(json['meta']);
  return jikanMap(meta?['pagination']) ?? jikanMap(json['pagination']);
}

bool? jikanHasNextPage(Map<String, dynamic>? pagination) {
  if (pagination == null) return null;
  final v = pagination['hasNextPage'] ?? pagination['has_next_page'];
  return v is bool ? v : null;
}

int? jikanLastVisiblePage(Map<String, dynamic>? pagination) {
  if (pagination == null) return null;
  return jikanInt(pagination['lastVisiblePage'] ?? pagination['last_visible_page']);
}

/// Extracts `(small, medium, large)` image URLs from an `images` object in either:
/// - jikan-edge shape: `{ small, medium, large }`
/// - Jikan v4 / Tenrai shape: `{ jpg: { small_image_url, image_url, large_image_url }, webp: ... }`
({String? small, String? medium, String? large}) jikanImageSizes(
  Object? images, {
  String? fallbackImageUrl,
}) {
  final map = jikanMap(images);
  if (map != null) {
    final jpg = jikanMap(map['jpg']);
    if (jpg != null) {
      return (
        small: jikanStr(jpg['small_image_url'] ?? jpg['smallImageUrl']),
        medium: jikanStr(jpg['image_url'] ?? jpg['imageUrl']) ?? jikanStr(fallbackImageUrl),
        large: jikanStr(jpg['large_image_url'] ?? jpg['largeImageUrl']),
      );
    }
    final small = jikanStr(map['small']);
    final medium = jikanStr(map['medium']) ?? jikanStr(fallbackImageUrl);
    final large = jikanStr(map['large']);
    if (small != null || medium != null || large != null) {
      return (small: small, medium: medium, large: large);
    }
    final direct = jikanStr(map['imageUrl'] ?? map['image_url']);
    final thumb = jikanStr(map['thumbnailUrl'] ?? map['thumbnail_url']);
    if (direct != null || thumb != null) {
      return (small: thumb, medium: direct ?? thumb, large: direct);
    }
  }
  final fallback = jikanStr(fallbackImageUrl);
  return (small: null, medium: fallback, large: null);
}

/// Best single image URL from an entity map (supports both jikan-edge and Jikan v4 / Tenrai).
String? jikanBestImage(Map<String, dynamic> json, {bool preferLarge = false}) {
  final fallback = jikanStr(json['imageUrl'] ?? json['image_url'] ?? json['avatarUrl']);
  final sizes = jikanImageSizes(json['images'], fallbackImageUrl: fallback);
  if (preferLarge) {
    return sizes.large ?? sizes.medium ?? sizes.small;
  }
  return sizes.medium ?? sizes.large ?? sizes.small;
}

final RegExp _ytEmbedRe = RegExp(
  r'(?:youtube(?:-nocookie)?\.com/(?:embed/|shorts/|watch\?(?:[^#]*&)?v=)|youtu\.be/)([A-Za-z0-9_-]{11})',
);

/// Extracts the 11-char YouTube video ID from a URL (e.g. jikan-edge's `videoUrl`).
String? jikanYoutubeId(String? url) {
  if (url == null || url.isEmpty) return null;
  return _ytEmbedRe.firstMatch(url)?.group(1);
}

const Map<String, int> _jikanMonths = {
  'jan': 1,
  'january': 1,
  'feb': 2,
  'february': 2,
  'mar': 3,
  'march': 3,
  'apr': 4,
  'april': 4,
  'may': 5,
  'jun': 6,
  'june': 6,
  'jul': 7,
  'july': 7,
  'aug': 8,
  'august': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'oct': 10,
  'october': 10,
  'nov': 11,
  'november': 11,
  'dec': 12,
  'december': 12,
};

/// Month number (1 to 12) of an English month name or its abbreviation
/// ("Feb", "february"), ignoring case; null for anything else.
int? englishMonth(String name) => _jikanMonths[name.toLowerCase()];

final RegExp _jikanFullDateRe = RegExp(
  r'^([A-Za-z]{3,9})\.?\s+(\d{1,2}),\s*(\d{4})(?:\b|$)',
);

final RegExp _jikanMonthDayRe = RegExp(
  r'^([A-Za-z]{3,9})\.?\s+(\d{1,2})(?:\s*,.*)?$',
);

/// Parses dates returned across `jikan-edge` (`"Sep 29, 2023"`), `Tenrai` (ISO-8601),
/// and `MAL HTML` (ISO-8601 or `"Sep 29, 2023"`). Returns `null` for yearless or
/// unparseable strings.
DateTime? parseJikanDate(String? raw) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty || trimmed == '?' || trimmed == 'N/A') return null;

  final iso = DateTime.tryParse(trimmed);
  if (iso != null) return iso.toLocal();

  final m = _jikanFullDateRe.firstMatch(trimmed);
  if (m != null) {
    final month = _jikanMonths[m.group(1)!.toLowerCase()];
    final day = int.tryParse(m.group(2)!);
    final year = int.tryParse(m.group(3)!);
    if (month != null && day != null && year != null && day >= 1 && day <= 31) {
      return DateTime(year, month, day);
    }
  }
  return null;
}

/// Formats dates consistently across `jikan-edge`, `Tenrai`, and `MAL HTML`:
/// - Full dates (ISO-8601 or `"Sep 29, 2023"`) → localized `yMMMd` (e.g. `Sep 29, 2023`).
/// - Yearless dates (`"Jun 30, 9:26 AM"`, `"Nov 27"`) → localized `MMMd` (e.g. `Jun 30`, `Nov 27`).
/// - Other human strings (e.g. `"Today, 10:00 AM"`) → returned trimmed.
String formatJikanDisplayDate(String? raw, [String? locale]) {
  if (raw == null) return '';
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '';

  final full = parseJikanDate(trimmed);
  if (full != null) {
    try {
      return DateFormat.yMMMd(locale).format(full);
    } catch (_) {
      return full.toIso8601String().substring(0, 10);
    }
  }

  final md = _jikanMonthDayRe.firstMatch(trimmed);
  if (md != null) {
    final month = _jikanMonths[md.group(1)!.toLowerCase()];
    final day = int.tryParse(md.group(2)!);
    if (month != null && day != null && day >= 1 && day <= 31) {
      try {
        return DateFormat.MMMd(locale).format(DateTime(2000, month, day));
      } catch (_) {
        return '${md.group(1)} $day';
      }
    }
  }

  return trimmed;
}
