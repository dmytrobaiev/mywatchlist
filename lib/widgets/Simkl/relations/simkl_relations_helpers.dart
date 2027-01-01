import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_relations_model.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

// Labels and status colours of the Simkl watch order (MAL's `relations_helpers.dart` on the
// Simkl list's entries).

/// Upper-case label of a detour's relation (`SIDE STORY`, `RECAP`…).
String simklDetourLabel(String? relationType) {
  final s = S.current;
  return switch (relationType) {
    'prequel' => s.Prequel,
    'sequel' => s.Sequel,
    'side_story' => s.Rel_Side_Story,
    'spin_off' => s.Rel_Spin_Off,
    'alternative' || 'alternative_setting' || 'alternative_version' => s.Rel_Alternative,
    'summary' => s.Rel_Recap,
    'character' => s.Rel_Character,
    _ => s.Rel_Other,
  };
}

/// Sentence-case form of [simklDetourLabel] (`Side story`), inside a metadata line.
String simklDetourSentence(String? relationType) {
  final raw = simklDetourLabel(relationType).toLowerCase();
  return raw.isEmpty ? raw : '${raw[0].toUpperCase()}${raw.substring(1)}';
}

/// `Movie`, `TV`, `OVA`… of a franchise title.
String simklFormatLabel(String format) => switch (format) {
      'MOVIE' => S.current.Rg_Type_Movie,
      'SPECIAL' => S.current.Rg_Type_Special,
      'MUSIC' => S.current.Rg_Type_Music,
      final f => f,
    };

/// Tab label of a kind of the franchise.
String simklKindLabel(SimklKind kind) => switch (kind) {
      SimklKind.tv => S.current.Skpe_Shows,
      SimklKind.anime => S.current.Anime_Caps,
      SimklKind.movie => S.current.Skpe_Movies,
    };

/// `1h 52m`, `2h`, `24m`.
String? simklDurationLabel(int? minutes) {
  if (minutes == null || minutes <= 0) return null;
  final s = S.current;
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h > 0 && m > 0) return s.Rel_Duration_HM(h, m);
  if (h > 0) return s.Rel_Duration_H(h);
  return s.Rel_Duration_M(m);
}

/// `2013 – 2024` (or one year) of the watch order's header.
String? simklYearSpan(SimklWatchOrder order) {
  final first = order.firstYear;
  final last = order.lastYear;
  if (first == null) return null;
  if (last == null || last == first) return '$first';
  return '\u2066$first – $last\u2069';
}

/// `[Relation · ] Format · Year · Episodes or runtime`.
String simklMetaSubtitle(SimklRelationEntry entry, {bool includeRelationType = false}) {
  final s = S.current;
  final parts = <String>[
    if (includeRelationType && entry.relationType != null) simklDetourSentence(entry.relationType),
    simklFormatLabel(entry.format),
    entry.date.hasYear ? '${entry.date.year}' : s.Rel_Tba,
  ];
  final units = entry.episodes;
  if (entry.isMovie) {
    if (simklDurationLabel(entry.runtime) case final d?) parts.add(d);
  } else if (units != null && units > 0) {
    parts.add(s.Rel_Ep_Short(units));
  }
  return parts.where((p) => p.isNotEmpty).join(' · ');
}

/// Colour role of a list entry (rewatching has its own), null when not on the list.
AppColorRole? simklStatusRole(BuildContext context, ListEntryView? entry) {
  if (entry == null || entry.status == null) return null;
  return entry.effectiveStatusColors(context);
}

Color? simklStatusColor(BuildContext context, ListEntryView? entry) => simklStatusRole(context, entry)?.color;

/// Background and icon colours of the round status button (the Comfortable list's).
({Color bg, Color fg}) simklStatusActionColors(BuildContext context, ListEntryView? entry) {
  final scheme = Theme.of(context).colorScheme;
  final role = simklStatusRole(context, entry);
  if (role == null) return (bg: scheme.surfaceContainerHighest, fg: scheme.onSurface);
  if (entry!.repeating) return (bg: role.container, fg: role.onContainer);
  return (bg: role.color, fg: role.onColor);
}

IconData simklStatusIcon(ListEntryView? entry) {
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
Color simklDetourTickColor(BuildContext context, ListEntryView? entry) {
  final cs = Theme.of(context).colorScheme;
  return simklIsCompleted(entry) ? cs.onSurface.withValues(alpha: 0.85) : cs.outlineVariant.withValues(alpha: 0.72);
}

/// Tick of a collapsed detour group: bright when one of its titles is completed.
Color simklDetourGroupTickColor(BuildContext context, SimklDetourGroup group, SimklStatusOf statusOf) {
  final done = group.entries.any((e) => simklIsCompleted(statusOf(e)));
  final cs = Theme.of(context).colorScheme;
  return done ? cs.onSurface.withValues(alpha: 0.85) : cs.outlineVariant.withValues(alpha: 0.72);
}

/// The line under a collapsed detour group: its relations and how many are watched.
String simklDetourSummary(SimklDetourGroup group, SimklStatusOf statusOf) {
  final kinds = <String>[];
  final seen = <String>{};
  var done = 0;
  for (final e in group.entries) {
    final label = simklDetourSentence(e.relationType);
    if (label.isNotEmpty && seen.add(label) && kinds.length < 2) kinds.add(label);
    if (statusOf(e)?.status == ListEntryStatus.completed) done++;
  }
  return [
    ...kinds,
    if (done > 0) S.current.Rel_Watched_Of(done, group.entries.length),
  ].join(' · ');
}
