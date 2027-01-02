import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_list_write.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_look.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// How AniList writes scores and list labels on its list screens (Score display rules of
/// `docs/tracker-ui-references.md`): the user's own score in the account's `scoreFormat`, the
/// community score as a percentage and AniList's marks of an entry.

/// AniList's value of a shared list status (`CURRENT`, `PAUSED`…), REPEATING when [repeating].
String anilistStatusValueOfShared(ListEntryStatus status, {bool repeating = false}) =>
    switch (status) {
      ListEntryStatus.current => repeating ? 'REPEATING' : 'CURRENT',
      ListEntryStatus.completed => 'COMPLETED',
      ListEntryStatus.onHold => 'PAUSED',
      ListEntryStatus.dropped => 'DROPPED',
      ListEntryStatus.planned => 'PLANNING',
    };

/// The face of a POINT_3 score (1 sad, 2 neutral, 3 happy), AniList's three smileys.
IconData anilistFaceIcon(int face) => face <= 1
    ? Icons.sentiment_dissatisfied_rounded
    : face == 2
        ? Icons.sentiment_neutral_rounded
        : Icons.sentiment_satisfied_alt_rounded;

/// [raw] (AniList's 0-100) in [format] for the shared cards: `85`, `8.5`, `8`, `4` with a star,
/// or a face alone; null when not scored.
ListScoreText? anilistUserScoreText(int raw, AnilistScoreFormat format) {
  if (raw <= 0) return null;
  final s = S.current;
  final value = format.fromRaw(raw);
  switch (format) {
    case AnilistScoreFormat.point5:
      final stars = value.round();
      return ListScoreText('$stars', icon: Icons.star_rounded, spoken: s.Ald_Score_Stars(stars));
    case AnilistScoreFormat.point3:
      final face = value.round();
      return ListScoreText('',
          icon: anilistFaceIcon(face),
          spoken: switch (face) {
            1 => s.Ald_Score_Face_Sad,
            2 => s.Ald_Score_Face_Neutral,
            _ => s.Ald_Score_Face_Happy,
          });
    case AnilistScoreFormat.point10Decimal:
      final text = NumberFormat('0.#', Intl.getCurrentLocale()).format(value);
      return ListScoreText(text, spoken: s.Ald_My_Score(text));
    case AnilistScoreFormat.point100:
    case AnilistScoreFormat.point10:
      final text = '${value.round()}';
      return ListScoreText(text, spoken: s.Ald_My_Score(text));
  }
}

/// AniList's community score (0-100) of a list row whose shared mean is on 0-10; null when
/// AniList has none.
int? anilistPercentOf(ListEntryView entry) {
  final mean = entry.meanScore;
  if (mean == null || mean <= 0) return null;
  return (mean * 10).round().clamp(1, 100);
}

/// The face anilist.co draws next to a percentage: happy from 75, neutral from 50, else sad.
IconData anilistPercentIcon(int percent) => anilistFaceIcon(percent >= 75
    ? 3
    : percent >= 50
        ? 2
        : 1);

/// The community score as AniList writes it: `82%` (`82 %` in French) with its face.
ListScoreText? anilistPercentText(ListEntryView entry) {
  final percent = anilistPercentOf(entry);
  if (percent == null) return null;
  final text = AnilistMediaFormat.percent(percent);
  return ListScoreText(text,
      icon: anilistPercentIcon(percent), spoken: S.current.Ald_Average_Score(text));
}

/// AniList's marks of a list entry: notes, private, priority (the rewatch count has its pill).
List<ListCardBadge> anilistBadgesOf(AnilistListEntry? detail) {
  if (detail == null) return const [];
  final s = S.current;
  final notes = detail.notes.trim();
  return [
    if (notes.isNotEmpty)
      ListCardBadge(icon: Icons.sticky_note_2_outlined, label: s.Ald_Notes, detail: notes),
    if (detail.private)
      ListCardBadge(icon: Icons.lock_outline_rounded, label: s.Ald_Private, detail: s.Ald_Private),
    if (detail.priority > 0)
      ListCardBadge(
        icon: Icons.flag_outlined,
        label: '${detail.priority}',
        detail: s.Ald_Priority(detail.priority),
      ),
  ];
}

/// The next episode of an airing anime row: its number when known and when it airs (UTC).
/// AniList's own `nextAiringEpisode` (episode and exact moment, carried by the row) wins while
/// it is still ahead, so a broadcast break shows the real date. Nothing otherwise: a weekly
/// slot would show an episode every week for a series on hiatus.
({int? episode, DateTime at})? anilistNextAiring(ListEntryView e, DateTime now) {
  if (!e.isAnime || e.releaseState != ReleaseState.releasing) return null;
  final exact = e.nextAiringAt;
  if (exact != null && exact.isAfter(now)) {
    final n = e.nextEpisode;
    return (episode: n != null && n > 0 && (e.total <= 0 || n <= e.total) ? n : null, at: exact);
  }
  return null;
}
