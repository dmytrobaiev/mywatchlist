import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_relations_model.dart';
import 'package:mywatchlist/widgets/graph/graph_labels.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

// Labels and status colours of the Kitsu watch order (MAL's `relations_helpers.dart` on the
// Kitsu library's entries).

/// Upper-case label of a detour's relation (`SIDE STORY`, `RECAP`…).
String kitsuDetourLabel(String? relationType) {
  final s = S.current;
  return switch (relationType) {
    'prequel' => s.Prequel,
    'sequel' => s.Sequel,
    'side_story' => s.Rel_Side_Story,
    'spin_off' => s.Rel_Spin_Off,
    'alternative' || 'alternative_setting' || 'alternative_version' => s.Rel_Alternative,
    'summary' => s.Rel_Recap,
    'character' => s.Rel_Character,
    'source' => s.Kre_Source,
    'adaptation' => s.Kre_Adaptation,
    _ => s.Rel_Other,
  };
}

/// Sentence-case form of [kitsuDetourLabel] (`Side story`), inside a metadata line.
String kitsuDetourSentence(String? relationType) {
  final raw = kitsuDetourLabel(relationType).toLowerCase();
  return raw.isEmpty ? raw : '${raw[0].toUpperCase()}${raw.substring(1)}';
}

/// Kitsu's subtype of a franchise title as the generic graph's media type word (`tv`,
/// `movie`, `light_novel`…): Kitsu's `NOVEL` is a light novel.
String? kitsuRelationMediaType(String? format) => switch (format) {
      'NOVEL' => 'light_novel',
      'ONESHOT' => 'one_shot',
      'DOUJIN' => 'doujinshi',
      _ => format?.toLowerCase(),
    };

/// `Movie`, `TV`, `Manga`, `Light novel`… of a franchise title.
String kitsuFormatLabel(String format) => GraphLabels.mediaType(kitsuRelationMediaType(format));

/// Tab label of a media type of the franchise.
String kitsuKindLabel(KitsuRelationKind kind) => switch (kind) {
      KitsuRelationKind.anime => S.current.Anime_Caps,
      KitsuRelationKind.manga => S.current.Manga_Caps,
    };

/// `1h 52m`, `2h`, `24m`.
String? kitsuDurationLabel(int? minutes) {
  if (minutes == null || minutes <= 0) return null;
  final s = S.current;
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h > 0 && m > 0) return s.Rel_Duration_HM(h, m);
  if (h > 0) return s.Rel_Duration_H(h);
  return s.Rel_Duration_M(m);
}

/// `2013 – 2024` (or one year) of the watch order's header.
String? kitsuYearSpan(KitsuWatchOrder order) {
  final first = order.firstYear;
  final last = order.lastYear;
  if (first == null) return null;
  if (last == null || last == first) return '$first';
  return '\u2066$first – $last\u2069';
}

/// `[Relation · ] Format · Year · Episodes or runtime`.
String kitsuMetaSubtitle(KitsuRelationEntry entry, {bool includeRelationType = false}) {
  final s = S.current;
  final parts = <String>[
    if (includeRelationType && entry.relationType != null) kitsuDetourSentence(entry.relationType),
    kitsuFormatLabel(entry.format),
    entry.date.hasYear ? '${entry.date.year}' : s.Rel_Tba,
  ];
  final units = entry.episodes;
  if (entry.isMovie) {
    if (kitsuDurationLabel(entry.runtime) case final d?) parts.add(d);
  } else if (units != null && units > 0) {
    parts.add(entry.isAnime ? s.Rel_Ep_Short(units) : s.Kre_Chapters_Short(units));
  }
  return parts.where((p) => p.isNotEmpty).join(' · ');
}

/// Colour role of a list entry (rewatching has its own), null when not on the list.
AppColorRole? kitsuStatusRole(BuildContext context, ListEntryView? entry) {
  if (entry == null || entry.status == null) return null;
  return entry.effectiveStatusColors(context);
}

Color? kitsuStatusColor(BuildContext context, ListEntryView? entry) => kitsuStatusRole(context, entry)?.color;

/// Background and icon colours of the round status button (the Comfortable list's).
({Color bg, Color fg}) kitsuStatusActionColors(BuildContext context, ListEntryView? entry) {
  final scheme = Theme.of(context).colorScheme;
  final role = kitsuStatusRole(context, entry);
  if (role == null) return (bg: scheme.surfaceContainerHighest, fg: scheme.onSurface);
  if (entry!.repeating) return (bg: role.container, fg: role.onContainer);
  return (bg: role.color, fg: role.onColor);
}

IconData kitsuStatusIcon(ListEntryView? entry) {
  if (entry == null || entry.status == null) return Icons.add_rounded;
  if (entry.repeating) return Icons.replay_rounded;
  return switch (entry.status!) {
    ListEntryStatus.completed => Icons.check_rounded,
    ListEntryStatus.current => Icons.play_arrow_rounded,
    ListEntryStatus.onHold => Icons.pause_rounded,
    ListEntryStatus.dropped => Icons.close_rounded,
    ListEntryStatus.planned => Icons.bookmark_rounded,
  };
}

/// Tick of a detour on the spine: bright when completed, muted otherwise.
Color kitsuDetourTickColor(BuildContext context, ListEntryView? entry) {
  final cs = Theme.of(context).colorScheme;
  return kitsuIsCompleted(entry) ? cs.onSurface.withValues(alpha: 0.85) : cs.outlineVariant.withValues(alpha: 0.72);
}

/// Tick of a collapsed detour group: bright when one of its titles is completed.
Color kitsuDetourGroupTickColor(BuildContext context, KitsuDetourGroup group, KitsuStatusOf statusOf) {
  final done = group.entries.any((e) => kitsuIsCompleted(statusOf(e)));
  final cs = Theme.of(context).colorScheme;
  return done ? cs.onSurface.withValues(alpha: 0.85) : cs.outlineVariant.withValues(alpha: 0.72);
}

/// The line under a collapsed detour group: its relations and how many are watched.
String kitsuDetourSummary(KitsuDetourGroup group, KitsuStatusOf statusOf) {
  final kinds = <String>[];
  final seen = <String>{};
  var done = 0;
  for (final e in group.entries) {
    final label = kitsuDetourSentence(e.relationType);
    if (label.isNotEmpty && seen.add(label) && kinds.length < 2) kinds.add(label);
    if (statusOf(e)?.status == ListEntryStatus.completed) done++;
  }
  return [
    ...kinds,
    if (done > 0)
      group.entries.first.kind == KitsuRelationKind.manga
          ? S.current.Kre_Read_Of(done, group.entries.length)
          : S.current.Rel_Watched_Of(done, group.entries.length),
  ].join(' · ');
}
