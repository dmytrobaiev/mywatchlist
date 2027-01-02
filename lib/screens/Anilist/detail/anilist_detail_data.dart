import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/services/api/Anilist/meta/anilist_art_client.dart';

enum AnilistDetailLoadState { loading, loaded, failed, notFound }

/// The title languages of the page's switch (AniList's `title { romaji english native }`);
/// the page opens on the one the user's AniList `userPreferred` title is in.
enum AnilistTitleLang { romaji, english, native }

/// One episode of the Episodes section: AniList's official streaming episode (title,
/// thumbnail, site) and / or its airing date (`airingSchedule`, `nextAiringEpisode`).
@immutable
class AnilistEpisode {
  final int? number;

  /// The episode's own title ("Like a Fairy Tale"), without AniList's "Episode 7 - ".
  final String? title;
  final String? thumbnail;
  final String? url;
  final String? site;
  final DateTime? airingAt;

  const AnilistEpisode({this.number, this.title, this.thumbnail, this.url, this.site, this.airingAt});

  bool airedAt(DateTime now) => airingAt == null ? url != null || number != null : !airingAt!.isAfter(now);

  @override
  bool operator ==(Object other) =>
      other is AnilistEpisode &&
      other.number == number &&
      other.title == title &&
      other.url == url &&
      other.airingAt == airingAt;

  @override
  int get hashCode => Object.hash(number, title, url, airingAt);
}

final RegExp _episodePrefix = RegExp(r'^\s*(?:Episode|Ep\.?|#)\s*\d+\s*(?:[-:–.]\s*)?', caseSensitive: false);

/// "Episode 7 - Like a Fairy Tale" → "Like a Fairy Tale"; null when only the number is there.
String? anilistEpisodeName(String raw) {
  final name = raw.replaceFirst(_episodePrefix, '').trim();
  return name.isEmpty ? null : name;
}

final _episodes = Expando<List<AnilistEpisode>>();

/// The air date of each episode of [d]: AniList's schedule (aired, to come, next), plus the
/// premiere for the episodes the schedule leaves out. AniList keeps no schedule row for the
/// episodes of a multi-episode premiere (Frieren: episodes 1 to 4 aired together on
/// 2023-09-29, the schedule starts at 5) nor for old shows: episode 1 aired on the start
/// date, and so did the episodes before the first scheduled one when that one aired within
/// a week of the start (the next slot of a weekly show).
Map<int, DateTime> anilistEpisodeDates(AnilistMediaDetail d) {
  final dates = <int, DateTime>{
    for (final a in d.aired) a.episode: a.at,
    for (final u in d.upcoming) u.episode: u.at,
    if (d.nextEpisode != null && d.nextAiringAt != null) d.nextEpisode!: d.nextAiringAt!,
  };
  final start = _fullDate(d.startDate);
  if (start == null || dates.containsKey(1)) return dates;
  final scheduled = [
    for (final n in dates.keys)
      if (n > 1) n
  ]..sort();
  var premiere = 1;
  if (scheduled.isNotEmpty) {
    final first = scheduled.first;
    final gap = dates[first]!.difference(start);
    if (!gap.isNegative && gap <= const Duration(days: 8)) premiere = first - 1;
  }
  for (var n = 1; n <= premiere; n++) {
    dates.putIfAbsent(n, () => start);
  }
  return dates;
}

/// `2023-09-29` → that day at noon (a date without a time: shown as the day only).
DateTime? _fullDate(String? fuzzy) {
  final parts = fuzzy?.split('-');
  if (parts == null || parts.length != 3) return null;
  final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]), day = int.tryParse(parts[2]);
  if (y == null || m == null || day == null) return null;
  return DateTime(y, m, day, 12);
}

/// The episodes of [d] in order: the streaming episodes by number with the schedule's dates
/// (aired and to come) added, the episodes the schedule alone knows, then the streaming
/// episodes without a number. One per number (the first site listed).
List<AnilistEpisode> anilistEpisodes(AnilistMediaDetail d) => _episodes[d] ??= _buildEpisodes(d);

List<AnilistEpisode> _buildEpisodes(AnilistMediaDetail d) {
  if (!d.isAnime) return const [];
  final dates = anilistEpisodeDates(d);
  final byNumber = <int, AnilistEpisode>{};
  final loose = <AnilistEpisode>[];
  for (final e in d.streamingEpisodes) {
    final n = e.number;
    final item = AnilistEpisode(
      number: n,
      title: anilistEpisodeName(e.title) ?? (n == null ? e.title : null),
      thumbnail: e.thumbnail,
      url: e.url,
      site: e.site,
      airingAt: n == null ? null : dates[n],
    );
    if (n == null) {
      loose.add(item);
    } else {
      byNumber.putIfAbsent(n, () => item);
    }
  }
  for (final MapEntry(key: n, value: at) in dates.entries) {
    if (n <= 0) continue;
    byNumber.putIfAbsent(n, () => AnilistEpisode(number: n, airingAt: at));
  }
  final numbers = byNumber.keys.toList()..sort();
  return List.unmodifiable([for (final n in numbers) byNumber[n]!, ...loose]);
}

/// Everything the AniList title page shows, as it arrives: AniList's page
/// ([AnilistMediaDetail], one batched read), the title logos of the metadata API and what the
/// user changed from the page (list statuses of the linked titles).
///
/// Immutable: the screen replaces it with [copyWith], the sections are pure functions of it.
@immutable
class AnilistDetailData {
  final int id;

  /// The tile that was tapped, shown while the page loads.
  final String? fallbackTitle;
  final String? fallbackCover;
  final String? heroTag;

  final AnilistMediaDetail? detail;
  final AnilistDetailLoadState state;
  final Object? error;
  final AnilistLogoArt? art;
  final bool artPending;
  final bool signedIn;

  /// List statuses the user set from this page on linked titles (id → `CURRENT`…, null =
  /// removed).
  final Map<int, String?> linkedStatus;

  const AnilistDetailData({
    required this.id,
    this.fallbackTitle,
    this.fallbackCover,
    this.heroTag,
    this.detail,
    this.state = AnilistDetailLoadState.loading,
    this.error,
    this.art,
    this.artPending = false,
    this.signedIn = false,
    this.linkedStatus = const {},
  });

  static const Object _keep = Object();

  AnilistDetailData copyWith({
    AnilistMediaDetail? detail,
    AnilistDetailLoadState? state,
    Object? error = _keep,
    Object? art = _keep,
    bool? artPending,
    Map<int, String?>? linkedStatus,
  }) =>
      AnilistDetailData(
        id: id,
        fallbackTitle: fallbackTitle,
        fallbackCover: fallbackCover,
        heroTag: heroTag,
        detail: detail ?? this.detail,
        state: state ?? this.state,
        error: identical(error, _keep) ? this.error : error,
        art: identical(art, _keep) ? this.art : art as AnilistLogoArt?,
        artPending: artPending ?? this.artPending,
        signedIn: signedIn,
        linkedStatus: linkedStatus ?? this.linkedStatus,
      );

  bool get hasContent => detail != null;
  bool get isAnime => detail?.isAnime ?? true;

  String get pageUrl => detail?.siteUrl ?? 'https://anilist.co/anime/$id';

  /// AniList's large cover, else the tapped tile's.
  String? get coverUrl => detail?.coverLargeUrl ?? detail?.coverUrl ?? fallbackCover;

  /// The cover at the size of a card.
  String? get coverCardUrl => detail?.coverUrl ?? detail?.coverLargeUrl ?? fallbackCover;

  /// AniList's banner (`bannerImage`); the header falls back to the cover.
  String? get bannerUrl => detail?.bannerUrl;

  /// The linked title's list status, as the user left it from this page.
  String? statusOf(AnilistTitleRef ref) => linkedStatus.containsKey(ref.id) ? linkedStatus[ref.id] : ref.listStatus;

  String? _titleOf(AnilistTitleLang lang) => switch (lang) {
        AnilistTitleLang.romaji => detail?.romaji,
        AnilistTitleLang.english => detail?.english,
        AnilistTitleLang.native => detail?.native,
      };

  /// The languages the switch offers: the ones the title has, without the same title twice.
  List<AnilistTitleLang> get titleLangs {
    if (detail == null) return const [];
    final seen = <String>{};
    final langs = [
      for (final l in AnilistTitleLang.values)
        if (_titleOf(l) case final t? when seen.add(t)) l,
    ];
    return langs.length < 2 ? const [] : langs;
  }

  /// The language of the user's preferred title (`userPreferred`), romaji when none matches.
  AnilistTitleLang? get initialLang {
    final d = detail;
    if (d == null) return null;
    for (final l in AnilistTitleLang.values) {
      if (_titleOf(l) == d.title) return l;
    }
    return d.romaji != null ? AnilistTitleLang.romaji : null;
  }

  /// The page's title in [lang]; the user's preferred one when [lang] is null or missing.
  String titleIn(AnilistTitleLang? lang) {
    final d = detail;
    if (d == null) return fallbackTitle ?? '';
    return (lang == null ? null : _titleOf(lang)) ?? d.title;
  }

  /// The logo for [lang]: English for romaji and English, the native title's language for the
  /// native one.
  String? logoFor(AnilistTitleLang? lang) {
    final a = art;
    if (a == null || a.isEmpty) return null;
    if (lang != AnilistTitleLang.native) return a.logoFor('en');
    final code = switch (detail?.country) { 'KR' => 'ko', 'CN' || 'TW' => 'zh', _ => 'ja' };
    return a.logoFor(code);
  }
}
