import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/relations/relations_timeline_model.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart'
    show NodeStatusValue;

/// Localized uppercase eyebrow label for a detour's relation type.
String detourRelationLabel(String? relationType) {
  final s = S.current;
  return switch (relationType?.toUpperCase()) {
    'SIDE_STORY' => s.Rel_Side_Story,
    'SPIN_OFF' => s.Rel_Spin_Off,
    'ALTERNATIVE' => s.Rel_Alternative,
    'SUMMARY' => s.Rel_Recap,
    'COMPILATION' => s.Rel_Compilation,
    'CHARACTER' => s.Rel_Character,
    _ => s.Rel_Other,
  };
}

/// Sentence-case localized label for a detour's relation type (e.g. `Side story`,
/// `Spin-off`, `Alternative`, `Recap`), used inline inside metadata lines.
String detourRelationSentenceLabel(String? relationType) {
  final raw = detourRelationLabel(relationType).toLowerCase();
  if (raw.isEmpty) return raw;
  return '${raw[0].toUpperCase()}${raw.substring(1)}';
}

/// Short month name (e.g. `Jan`, `Oct`) for a fuzzy AniList date, or null.
String? relationMonthLabel(RelationDate date) {
  final m = date.month;
  if (m == null || m < 1 || m > 12) return null;
  final y = date.hasYear ? date.year! : 2024;
  return DateFormat.MMM().format(DateTime(y, m, 1));
}

/// Formats `Format · N eps · Year` (or `TBA` when year is unknown and
/// [includeTba] is true) so main-route items and detours share one consistent
/// metadata style.
String relationMetaSubtitle(
  RelationEntry entry, {
  bool includeYear = false,
  bool includeMonth = true,
  bool includeTba = false,
}) {
  final s = S.current;
  final parts = <String>[];
  if (entry.displayFormat.isNotEmpty) {
    parts.add(entry.displayFormat);
  }
  final units = entry.unitCount;
  if (units != null && units > 0) {
    parts.add(entry.isAnime ? s.Rel_Ep_Short(units) : s.Rel_Ch_Short(units));
  }
  if (includeYear) {
    if (entry.startDate.hasYear) {
      parts.add('${entry.startDate.year}');
    } else if (includeTba) {
      parts.add(s.Rel_Tba);
    }
  } else if (includeMonth) {
    final mon = relationMonthLabel(entry.startDate);
    if (mon != null) {
      parts.add(mon);
    } else if (entry.startDate.hasYear && entry.status == 'NOT_YET_RELEASED') {
      parts.add('${entry.startDate.year}');
    }
  }
  return parts.join(' · ');
}

/// Resolves the themed color for a cached list status, or null when unlisted.
Color? relationStatusColor(BuildContext context, CachedListStatus? status) {
  if (status == null) return null;
  final nsv = NodeStatusValue.fromString(status.status);
  return nsv.role(context)?.color ?? nsv.color;
}

/// Resolves the localized full status label (e.g. "Completed"), or null.
String? relationStatusLabel(CachedListStatus? status) {
  if (status == null) return null;
  return NodeStatusValue.fromString(status.status).fullLabel;
}
