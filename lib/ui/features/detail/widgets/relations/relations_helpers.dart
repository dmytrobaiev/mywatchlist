import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/relations/relations_timeline_model.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/features/home/widgets/mal/animegridcard.dart'
    show NodeStatusValue;
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';

/// Localized uppercase eyebrow label for a detour or cross-media relation type.
String detourRelationLabel(String? relationType) {
  final s = S.current;
  return switch (relationType?.toUpperCase()) {
    'PREQUEL' => s.Prequel,
    'SEQUEL' => s.Sequel,
    'SIDE_STORY' => s.Rel_Side_Story,
    'SPIN_OFF' => s.Rel_Spin_Off,
    'ALTERNATIVE' => s.Rel_Alternative,
    'SUMMARY' => s.Rel_Recap,
    'COMPILATION' => s.Rel_Compilation,
    'CHARACTER' => s.Rel_Character,
    'SOURCE' => s.Rel_Source_Label,
    'ADAPTATION' => s.Rel_Adaptation,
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

/// Localized season name (`Winter`, `Spring`, `Summer`, `Fall`) or null.
String? relationSeasonLabel(String? season) {
  final s = S.current;
  return switch (season?.toUpperCase()) {
    'WINTER' => s.Rel_Season_Winter,
    'SPRING' => s.Rel_Season_Spring,
    'SUMMER' => s.Rel_Season_Summer,
    'FALL' => s.Rel_Season_Fall,
    _ => null,
  };
}

/// Formats runtime in minutes as `1h 52m`, `2h`, or `24m`.
String? relationDurationLabel(int? minutes) {
  if (minutes == null || minutes <= 0) return null;
  final s = S.current;
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h > 0 && m > 0) return s.Rel_Duration_HM(h, m);
  if (h > 0) return s.Rel_Duration_H(h);
  return s.Rel_Duration_M(m);
}

String? _cachedMonthLocale;
List<String>? _cachedShortMonths;

List<String> _shortMonthsForCurrentLocale() {
  final locale = Intl.getCurrentLocale();
  final cached = _cachedShortMonths;
  if (cached != null && _cachedMonthLocale == locale) {
    return cached;
  }
  final fmt = DateFormat.MMM();
  final months = List<String>.generate(
    12,
    (index) => fmt.format(DateTime(2024, index + 1, 1)),
    growable: false,
  );
  _cachedMonthLocale = locale;
  _cachedShortMonths = months;
  return months;
}

/// Short month name (e.g. `Jan`, `Oct`) for a fuzzy [RelationDate], or null.
String? relationMonthLabel(RelationDate date) {
  final m = date.month;
  if (m == null || m < 1 || m > 12) return null;
  return _shortMonthsForCurrentLocale()[m - 1];
}

/// Resolves [entry]'s title according to the user's preferred title language.
String relationDisplayTitle(RelationEntry entry) {
  return entry.preferredTitle(Preferences.general.preferredTitle);
}

/// Resolves [timeline]'s franchise title in the user's preferred title language.
String relationFranchiseDisplayTitle(RelationsTimeline timeline) {
  return timeline.displayFranchiseTitle(Preferences.general.preferredTitle);
}

/// Formats year range for a franchise header (e.g. `2023 – 2027` or `2023`).
String? relationYearSpan(RelationsTimeline timeline) {
  final first = timeline.firstYear;
  final last = timeline.lastYear;
  if (first == null) return null;
  if (last == null || last == first) return '$first';
  return '\u2066$first – $last\u2069';
}

/// Formats metadata in strict order:
/// `[Detour/relation type · ] Media type · Release year · Episode count / duration`.
String relationMetaSubtitle(
  RelationEntry entry, {
  bool includeRelationType = false,
  bool includeYear = true,
  bool includeMonth = false,
  bool includeSeason = false,
  bool includeDuration = true,
  bool includeTba = false,
}) {
  final s = S.current;
  final parts = <String>[];

  if (includeRelationType && entry.relationType != null) {
    final kind = detourRelationSentenceLabel(entry.relationType);
    if (kind.isNotEmpty) {
      parts.add(kind);
    }
  }

  if (entry.displayFormat.isNotEmpty) {
    parts.add(entry.displayFormat);
  }

  if (includeYear) {
    if (entry.startDate.hasYear) {
      parts.add('${entry.startDate.year}');
    } else if (includeTba) {
      parts.add(s.Rel_Tba);
    }
  } else if (includeSeason) {
    final seasonText = relationSeasonLabel(entry.season);
    if (seasonText != null) {
      parts.add(seasonText);
    } else {
      final monthText = relationMonthLabel(entry.startDate);
      if (monthText != null) {
        parts.add(monthText);
      }
    }
  } else if (includeMonth) {
    final mon = relationMonthLabel(entry.startDate);
    if (mon != null) {
      parts.add(mon);
    } else if (entry.startDate.hasYear && entry.status == 'NOT_YET_RELEASED') {
      parts.add('${entry.startDate.year}');
    }
  }

  final units = entry.unitCount;
  final isMovieWithDuration = includeDuration &&
      entry.isAnime &&
      entry.format.toUpperCase() == 'MOVIE' &&
      (units == null || units <= 1) &&
      entry.duration != null &&
      entry.duration! > 0;
  if (isMovieWithDuration) {
    final dur = relationDurationLabel(entry.duration);
    if (dur != null) parts.add(dur);
  } else if (units != null && units > 0) {
    parts.add(entry.isAnime ? s.Rel_Ep_Short(units) : s.Rel_Ch_Short(units));
  } else if (!entry.isAnime && entry.volumes != null && entry.volumes! > 0) {
    parts.add(s.Srch_Volumes_Short(entry.volumes!));
  }

  return parts.join(' · ');
}

/// Resolves background and foreground colors matching Comfortable List's
/// circular `EntryStatusButton`.
({Color bg, Color fg}) relationStatusActionColors(
  BuildContext context,
  CachedListStatus? status,
) {
  final scheme = Theme.of(context).colorScheme;
  final role = relationStatusRole(context, status);
  if (status == null) {
    return (bg: scheme.surfaceContainerHighest, fg: scheme.onSurface);
  }
  if (status.repeating) {
    return (
      bg: role?.container ?? scheme.surfaceContainerHighest,
      fg: role?.onContainer ?? scheme.onSurface,
    );
  }
  return (
    bg: role?.color ?? scheme.surfaceContainerHighest,
    fg: role?.onColor ?? scheme.onSurface,
  );
}

/// Resolves the themed color for a cached list status, or null when unlisted.
Color? relationStatusColor(BuildContext context, CachedListStatus? status) {
  if (status == null) return null;
  if (status.repeating) {
    return AppColors.of(context).status(ListStatusTone.rewatching).color;
  }
  final nsv = NodeStatusValue.fromString(status.status);
  return nsv.role(context)?.color ?? nsv.color;
}

/// Resolves the neutral tick color for a detour item: highlighted in bright
/// neutral only when completed, muted neutral outline for all other states
/// (watching, planned, on-hold, dropped, unlisted).
Color relationDetourTickColor(
  BuildContext context,
  CachedListStatus? status,
) {
  final cs = Theme.of(context).colorScheme;
  final isCompleted = status != null &&
      status.status.toLowerCase() == 'completed' &&
      !status.repeating;
  if (isCompleted) {
    return cs.onSurface.withValues(alpha: 0.85);
  }
  return cs.outlineVariant.withValues(alpha: 0.72);
}

/// Resolves a representative neutral tick color for a collapsed detour group:
/// highlighted when any entry in the group is completed, muted otherwise.
Color relationDetourGroupTickColor(
  BuildContext context,
  DetourGroup group, {
  required CachedListStatus? Function(int malId) statusOf,
}) {
  for (final entry in group.entries) {
    final malId = entry.malId;
    if (malId == null || malId <= 0) continue;
    final status = statusOf(malId);
    if (status != null &&
        status.status.toLowerCase() == 'completed' &&
        !status.repeating) {
      return relationDetourTickColor(context, status);
    }
  }
  return relationDetourTickColor(context, null);
}

/// Resolves the themed role for a cached list status, or null when unlisted.
AppColorRole? relationStatusRole(
  BuildContext context,
  CachedListStatus? status,
) {
  if (status == null) return null;
  if (status.repeating) {
    return AppColors.of(context).status(ListStatusTone.rewatching);
  }
  return NodeStatusValue.fromString(status.status).role(context);
}

/// Icon representing a cached list status (or `+` when unlisted).
IconData relationStatusIcon(CachedListStatus? status) {
  if (status == null) return Icons.add_rounded;
  if (status.repeating) return Icons.replay_rounded;
  return switch (status.status.toLowerCase()) {
    'completed' => Icons.check_rounded,
    'watching' || 'reading' => Icons.play_arrow_rounded,
    'on_hold' => Icons.pause_rounded,
    'dropped' => Icons.close_rounded,
    'plan_to_watch' || 'plan_to_read' => Icons.bookmark_rounded,
    _ => Icons.edit_rounded,
  };
}

/// Resolves the localized full status label (e.g. "Completed"), or null.
String? relationStatusLabel(CachedListStatus? status, {bool isAnime = true}) {
  if (status == null) return null;
  if (status.repeating) {
    return isAnime ? S.current.Rewatching : S.current.Rereading;
  }
  return NodeStatusValue.fromString(status.status).fullLabel;
}

/// Concise user progress string for an entry row, e.g. `Watching · 5/12`,
/// `Rewatching · 5/28`, `Completed`, or `Plan to watch`.
String? relationStatusSummary(
  CachedListStatus? status,
  RelationEntry entry,
) {
  if (status == null) return null;
  final label = relationStatusLabel(status, isAnime: entry.isAnime);
  if (label == null) return null;
  final st = status.status.toLowerCase();
  if (!status.repeating &&
      (st == 'completed' || st == 'plan_to_watch' || st == 'plan_to_read')) {
    return label;
  }
  final total = entry.unitCount ?? 0;
  if (status.progress > 0 && total > 0) {
    return '$label · ${status.progress}/$total';
  }
  if (status.progress > 0) {
    return '$label · ${status.progress}';
  }
  return label;
}

/// Compact summary subtitle for a collapsed/expanded detour branch pill
/// (distinct relation kinds + watched progress when > 0).
String relationDetourSummary(
  DetourGroup group, {
  required String category,
  required CachedListStatus? Function(int malId) statusOf,
}) {
  final kinds = <String>[];
  final seen = <String>{};
  var done = 0;
  for (final e in group.entries) {
    final label = detourRelationSentenceLabel(e.relationType);
    if (label.isNotEmpty && seen.add(label) && kinds.length < 2) {
      kinds.add(label);
    }
    if (e.malId != null && statusOf(e.malId!)?.status == 'completed') {
      done++;
    }
  }
  final parts = <String>[...kinds];
  if (done > 0) {
    final s = S.current;
    parts.add(
      category == 'manga'
          ? s.Rel_Read_Of(done, group.entries.length)
          : s.Rel_Watched_Of(done, group.entries.length),
    );
  }
  return parts.join(' · ');
}

/// Lightweight [Anime] node for launching MyWatchList's Quick Edit modal sheet.
Anime relationEntryToAnime(RelationEntry entry) {
  return Anime(
    id: entry.malId ?? 0,
    title: relationDisplayTitle(entry),
    imageUrl: entry.coverUrl ?? '',
    score: (entry.averageScore ?? 0) / 10.0,
    members: 0,
    numEpisodes: entry.episodes,
    numVolumes: entry.volumes,
    mediaType: entry.displayFormat,
  );
}
