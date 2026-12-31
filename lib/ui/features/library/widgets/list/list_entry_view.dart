import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/airing_schedule.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';

/// Status of an entry in a user list, the same for every tracker.
///
/// [current] is "watching" for anime and "reading" for manga, [planned] is
/// "plan to watch" / "plan to read". Each tracker adapter maps its own values
/// (MAL `watching`, AniList `CURRENT`, Kitsu `current`, Simkl `watching`…).
enum ListEntryStatus {
  current,
  completed,
  onHold,
  dropped,
  planned;

  /// MAL list status of this value for [isAnime].
  String malValue({required bool isAnime}) => switch (this) {
        ListEntryStatus.current => isAnime ? 'watching' : 'reading',
        ListEntryStatus.completed => 'completed',
        ListEntryStatus.onHold => 'on_hold',
        ListEntryStatus.dropped => 'dropped',
        ListEntryStatus.planned => isAnime ? 'plan_to_watch' : 'plan_to_read',
      };

  /// The value of a MAL list status (`watching`, `plan_to_read`…), or null.
  static ListEntryStatus? fromMal(String? value) => switch (value) {
        'watching' || 'reading' => ListEntryStatus.current,
        'completed' => ListEntryStatus.completed,
        'on_hold' => ListEntryStatus.onHold,
        'dropped' => ListEntryStatus.dropped,
        'plan_to_watch' || 'plan_to_read' => ListEntryStatus.planned,
        _ => null,
      };

  /// Translated label ("Watching" / "Reading" for [current]).
  String label({required bool isAnime}) => switch (this) {
        ListEntryStatus.current =>
          isAnime ? S.current.Edit_Watching : S.current.Edit_Reading,
        ListEntryStatus.completed => S.current.Edit_Completed,
        ListEntryStatus.onHold => S.current.Edit_On_Hold,
        ListEntryStatus.dropped => S.current.Edit_Dropped,
        ListEntryStatus.planned =>
          isAnime ? S.current.Edit_Plan_To_Watch : S.current.Edit_Plan_To_Read,
      };

  /// Short code of the status chip of grid cards ("CW", "CMP"… / "EC", "FIN"…).
  String shortLabel({required bool isAnime}) => switch (this) {
        ListEntryStatus.current =>
          isAnime ? S.current.Card_Short_Watching : S.current.Card_Short_Reading,
        ListEntryStatus.completed => S.current.Card_Short_Completed,
        ListEntryStatus.onHold => S.current.Card_Short_On_Hold,
        ListEntryStatus.dropped => S.current.Card_Short_Dropped,
        ListEntryStatus.planned =>
          isAnime ? S.current.Card_Short_Plan_Watch : S.current.Card_Short_Plan_Read,
      };

  /// Colour token of the status (theme-colors `AppColors` list statuses).
  ListStatusTone get tone => switch (this) {
        ListEntryStatus.current => ListStatusTone.watching,
        ListEntryStatus.completed => ListStatusTone.completed,
        ListEntryStatus.onHold => ListStatusTone.onHold,
        ListEntryStatus.dropped => ListStatusTone.dropped,
        ListEntryStatus.planned => ListStatusTone.planned,
      };

  /// The colour role of the status in the current theme (readable in light, dark and black).
  AppColorRole colors(BuildContext context) => AppColors.of(context).status(tone);

  IconData get icon => switch (this) {
        ListEntryStatus.current => Icons.play_circle_outline_rounded,
        ListEntryStatus.completed => Icons.check_circle_outline_rounded,
        ListEntryStatus.onHold => Icons.pause_circle_outline_rounded,
        ListEntryStatus.dropped => Icons.cancel_outlined,
        ListEntryStatus.planned => Icons.schedule_rounded,
      };
}

/// Release state of the anime or manga itself.
enum ReleaseState {
  /// Airing (anime) or publishing (manga).
  releasing,
  finished,
  notYetReleased,
  onHiatus,
  unknown;

  /// From MAL's `status` field.
  static ReleaseState fromMal(String? value) => switch (value) {
        'currently_airing' || 'currently_publishing' => ReleaseState.releasing,
        'finished_airing' || 'finished' => ReleaseState.finished,
        'not_yet_aired' || 'not_yet_published' => ReleaseState.notYetReleased,
        'on_hiatus' || 'discontinued' => ReleaseState.onHiatus,
        _ => ReleaseState.unknown,
      };
}

/// Weekly broadcast slot in Japan time (MAL `broadcast`): [weekday] is
/// `DateTime.monday`…`DateTime.sunday`, [minutes] the minutes after midnight.
@immutable
class BroadcastSlot {
  final int weekday;
  final int minutes;

  const BroadcastSlot(this.weekday, this.minutes);

  /// From MAL's `day_of_the_week` (`monday`…) and `start_time` (`23:30`).
  static BroadcastSlot? fromMal(String? day, String? time) {
    const days = {
      'monday': DateTime.monday,
      'tuesday': DateTime.tuesday,
      'wednesday': DateTime.wednesday,
      'thursday': DateTime.thursday,
      'friday': DateTime.friday,
      'saturday': DateTime.saturday,
      'sunday': DateTime.sunday,
    };
    final weekday = days[day?.toLowerCase()];
    final parts = time?.split(':');
    if (weekday == null || parts == null || parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return BroadcastSlot(weekday, h * 60 + m);
  }

  /// Next airing moment after [now] (UTC), Japan being UTC+9 all year.
  DateTime nextAiring(DateTime now) {
    final utcNow = now.toUtc();
    // Broadcast time expressed in UTC: JST minus 9 hours, possibly the day before.
    var utcMinutes = minutes - 9 * 60;
    var utcWeekday = weekday;
    if (utcMinutes < 0) {
      utcMinutes += 24 * 60;
      utcWeekday = utcWeekday == DateTime.monday ? DateTime.sunday : utcWeekday - 1;
    }
    var day = DateTime.utc(utcNow.year, utcNow.month, utcNow.day);
    final shift = (utcWeekday - day.weekday) % 7;
    var candidate = day.add(Duration(days: shift, minutes: utcMinutes));
    if (!candidate.isAfter(utcNow)) {
      candidate = candidate.add(const Duration(days: 7));
    }
    return candidate;
  }

  Map<String, dynamic> toJson() => {'d': weekday, 'm': minutes};

  static BroadcastSlot? fromJson(Object? json) {
    if (json is! Map) return null;
    final d = json['d'];
    final m = json['m'];
    return d is int && m is int ? BroadcastSlot(d, m) : null;
  }

  @override
  bool operator ==(Object other) =>
      other is BroadcastSlot && other.weekday == weekday && other.minutes == minutes;

  @override
  int get hashCode => Object.hash(weekday, minutes);
}

/// One entry of a user list, ready to be drawn: what every list card needs,
/// whatever the tracker.
///
/// This is the shared shape of the list widgets (`lib/widgets/user/list/`):
/// the MAL adapter builds it from `users/@me/animelist`, the AniList, Kitsu and
/// Simkl units build it from their own list answers. Scores are on a 0-10
/// scale ([score] 0 = not scored), totals are 0 when unknown, [id] is the
/// tracker's own id and [malId] the MyAnimeList id when known (cards elsewhere
/// and the status cache use it).
@immutable
class ListEntryView {
  final int id;
  final int? malId;

  /// `anime` or `manga`.
  final String category;

  /// Title in the user's preferred language, and every known title (search).
  final String title;
  final List<String> otherTitles;
  final String? imageUrl;
  final String? largeImageUrl;

  /// Raw media type of the tracker (`tv`, `movie`, `manga`, `light_novel`…).
  final String? mediaType;
  final ReleaseState releaseState;

  /// Mean score of all users (0-10), number of members and of scorers, rank by popularity.
  final double? meanScore;
  final int? members;
  final int? scoringUsers;
  final int? popularity;

  /// Total episodes (anime) or chapters (manga); [totalVolumes] for manga.
  final int total;
  final int totalVolumes;
  final List<String> genres;

  /// Release dates of the content as the tracker gives them (`2024-04-06`, `2024`).
  final String? releaseStart;
  final String? releaseEnd;
  final BroadcastSlot? broadcast;

  /// The next episode to air and its exact moment (UTC), when the tracker gives them (AniList
  /// `nextAiringEpisode`). Exact during a broadcast break, unlike the weekly [broadcast] slot.
  final int? nextEpisode;
  final DateTime? nextAiringAt;

  /// The user's list fields.
  final ListEntryStatus? status;
  final int score;
  final int progress;
  final int progressVolumes;
  final bool repeating;

  /// 0 low, 1 medium, 2 high (MAL priority).
  final int priority;
  final DateTime? updatedAt;
  final String? listStartDate;
  final String? listFinishDate;
  final List<String> tags;

  /// How many times the user rewatched (reread) it, rewatch/reread value (0–5),
  /// and list comments (pre-cached for instant Quick Edit opening).
  final int timesRewatched;
  final int repeatValue;
  final String comments;

  /// Average length of one episode in seconds (0 = unknown, always 0 for manga).
  final int episodeSeconds;

  /// First season of the anime (`winter`…`fall`) and its year, from MAL `start_season`.
  final String? startSeason;
  final int? startSeasonYear;

  /// MAL age rating (`g`, `pg`, `pg_13`, `r`, `r+`, `rx`) and original material (`manga`…).
  final String? ageRating;
  final String? source;

  /// Studio names (anime) and author names (manga).
  final List<String> studios;
  final List<String> authors;

  const ListEntryView({
    required this.id,
    this.malId,
    required this.category,
    required this.title,
    this.otherTitles = const [],
    this.imageUrl,
    this.largeImageUrl,
    this.mediaType,
    this.releaseState = ReleaseState.unknown,
    this.meanScore,
    this.members,
    this.scoringUsers,
    this.popularity,
    this.total = 0,
    this.totalVolumes = 0,
    this.genres = const [],
    this.releaseStart,
    this.releaseEnd,
    this.broadcast,
    this.nextEpisode,
    this.nextAiringAt,
    this.status,
    this.score = 0,
    this.progress = 0,
    this.progressVolumes = 0,
    this.repeating = false,
    this.priority = 0,
    this.updatedAt,
    this.listStartDate,
    this.listFinishDate,
    this.tags = const [],
    this.timesRewatched = 0,
    this.repeatValue = 0,
    this.comments = '',
    this.episodeSeconds = 0,
    this.startSeason,
    this.startSeasonYear,
    this.ageRating,
    this.source,
    this.studios = const [],
    this.authors = const [],
  });

  /// Watched in episodes, not read: anime, and Simkl's shows and movies.
  bool get isAnime => category != 'manga';

  /// Effective tab bucket in My List: a Completed entry being rewatched/reread
  /// is surfaced exclusively in the Watching/Reading (`current`) tab.
  ListEntryStatus? get effectiveTabStatus =>
      repeating && status == ListEntryStatus.completed
          ? ListEntryStatus.current
          : status;

  /// Effective status color role: `#BDF164` Rewatching role when [repeating],
  /// otherwise the underlying [status] role.
  AppColorRole? effectiveStatusColors(BuildContext context) =>
      repeating ? AppColors.of(context).rewatching : status?.colors(context);

  /// Episodes (or chapters) released so far, or null when unknown:
  /// 1. airing anime: the real schedule ([AiringSchedule.nextEpisode] of
  ///    [malId]: LiveChart, then AniList; next episode − 1). Never a weekly
  ///    estimate from the premiere: a break would make it announce episodes
  ///    that did not air;
  /// 2. finished anime or manga: [total] when known.
  int? releasedCount(DateTime now) {
    if (releaseState == ReleaseState.finished) return total > 0 ? total : null;
    if (!isAnime || releaseState != ReleaseState.releasing) return null;
    final next = AiringSchedule.instance.nextEpisode(malId, now: now);
    if (next != null) {
      final aired = next.episode - 1;
      return aired < 0 ? 0 : aired;
    }
    return null;
  }

  /// Next air time after [now] (UTC) of an airing anime, or null: the real
  /// schedule first ([AiringSchedule]: LiveChart, then AniList), then the
  /// tracker's own [nextAiringAt]. Never MAL's weekly [broadcast] slot: a
  /// series on hiatus keeps it.
  DateTime? upcomingAiring(DateTime now) {
    if (!isAnime || releaseState != ReleaseState.releasing) return null;
    final scheduled = AiringSchedule.instance.nextEpisode(malId, now: now);
    if (scheduled != null) return scheduled.airingAt;
    final exact = nextAiringAt;
    if (exact != null && exact.isAfter(now.toUtc())) return exact;
    return null;
  }

  /// Released episodes (chapters) the user has not watched yet (0 when none or unknown).
  int unseenCount(DateTime now) {
    final released = releasedCount(now);
    if (released == null || status == null) return 0;
    final unseen = released - progress;
    return unseen > 0 ? unseen : 0;
  }

  /// Time still to watch: the episodes after [progress] at the average length, or null
  /// when the entry is not on the "to watch" side of the list (completed, dropped, no
  /// status) or its length or episode total is unknown.
  Duration? get timeLeft {
    if (!isAnime || episodeSeconds <= 0 || total <= 0) return null;
    if (repeating) {
      return Duration(seconds: (total - progress).clamp(0, total) * episodeSeconds);
    }
    return switch (status) {
      ListEntryStatus.current ||
      ListEntryStatus.onHold ||
      ListEntryStatus.planned =>
        Duration(seconds: (total - progress).clamp(0, total) * episodeSeconds),
      _ => null,
    };
  }

  /// True for an entry on the "to watch" side whose episode total is still unknown (an airing
  /// show with `num_episodes` = 0): its time left cannot be counted, so a time line that leaves
  /// it out is only a lower bound.
  bool get hasUnknownTimeLeft =>
      isAnime &&
      episodeSeconds > 0 &&
      total <= 0 &&
      (repeating ||
          status == ListEntryStatus.current ||
          status == ListEntryStatus.onHold ||
          status == ListEntryStatus.planned);

  /// Time already watched: [progress] episodes at the average length, or null when unknown.
  Duration? get timeWatched {
    if (!isAnime || episodeSeconds <= 0 || status == null) return null;
    return Duration(seconds: progress * episodeSeconds);
  }

  ListEntryView copyWith({
    ListEntryStatus? status,
    bool clearStatus = false,
    int? score,
    int? progress,
    int? progressVolumes,
    bool? repeating,
    int? priority,
    DateTime? updatedAt,
    String? listStartDate,
    bool clearListStartDate = false,
    String? listFinishDate,
    bool clearListFinishDate = false,
    List<String>? tags,
    int? timesRewatched,
    int? repeatValue,
    String? comments,
  }) =>
      ListEntryView(
        id: id,
        malId: malId,
        category: category,
        title: title,
        otherTitles: otherTitles,
        imageUrl: imageUrl,
        largeImageUrl: largeImageUrl,
        mediaType: mediaType,
        releaseState: releaseState,
        meanScore: meanScore,
        members: members,
        scoringUsers: scoringUsers,
        popularity: popularity,
        total: total,
        totalVolumes: totalVolumes,
        genres: genres,
        releaseStart: releaseStart,
        releaseEnd: releaseEnd,
        broadcast: broadcast,
        nextEpisode: nextEpisode,
        nextAiringAt: nextAiringAt,
        status: clearStatus ? null : (status ?? this.status),
        score: score ?? this.score,
        progress: progress ?? this.progress,
        progressVolumes: progressVolumes ?? this.progressVolumes,
        repeating: repeating ?? this.repeating,
        priority: priority ?? this.priority,
        updatedAt: updatedAt ?? this.updatedAt,
        listStartDate: clearListStartDate ? null : (listStartDate ?? this.listStartDate),
        listFinishDate: clearListFinishDate ? null : (listFinishDate ?? this.listFinishDate),
        tags: tags ?? this.tags,
        timesRewatched: timesRewatched ?? this.timesRewatched,
        repeatValue: repeatValue ?? this.repeatValue,
        comments: comments ?? this.comments,
        episodeSeconds: episodeSeconds,
        startSeason: startSeason,
        startSeasonYear: startSeasonYear,
        ageRating: ageRating,
        source: source,
        studios: studios,
        authors: authors,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        if (malId != null) 'malId': malId,
        'cat': category,
        't': title,
        if (otherTitles.isNotEmpty) 'ot': otherTitles,
        if (imageUrl != null) 'img': imageUrl,
        if (largeImageUrl != null) 'limg': largeImageUrl,
        if (mediaType != null) 'mt': mediaType,
        if (releaseState != ReleaseState.unknown) 'rs': releaseState.name,
        if (meanScore != null) 'ms': meanScore,
        if (members != null) 'mem': members,
        if (scoringUsers != null) 'su': scoringUsers,
        if (popularity != null) 'pop': popularity,
        if (total != 0) 'tot': total,
        if (totalVolumes != 0) 'tvol': totalVolumes,
        if (genres.isNotEmpty) 'gen': genres,
        if (releaseStart != null) 'rstart': releaseStart,
        if (releaseEnd != null) 'rend': releaseEnd,
        if (broadcast != null) 'bc': broadcast!.toJson(),
        if (nextEpisode != null) 'nep': nextEpisode,
        if (nextAiringAt != null) 'nat': nextAiringAt!.toUtc().millisecondsSinceEpoch,
        if (status != null) 'st': status!.name,
        if (score != 0) 'sc': score,
        if (progress != 0) 'pr': progress,
        if (progressVolumes != 0) 'pvol': progressVolumes,
        if (repeating) 'rep': true,
        if (priority != 0) 'pri': priority,
        if (updatedAt != null) 'uat': updatedAt!.toUtc().millisecondsSinceEpoch,
        if (listStartDate != null) 'lsd': listStartDate,
        if (listFinishDate != null) 'lfd': listFinishDate,
        if (tags.isNotEmpty) 'tags': tags,
        if (timesRewatched != 0) 'trw': timesRewatched,
        if (repeatValue != 0) 'rv': repeatValue,
        if (comments.isNotEmpty) 'com': comments,
        if (episodeSeconds != 0) 'esec': episodeSeconds,
        if (startSeason != null) 'ss': startSeason,
        if (startSeasonYear != null) 'ssy': startSeasonYear,
        if (ageRating != null) 'ar': ageRating,
        if (source != null) 'src': source,
        if (studios.isNotEmpty) 'stu': studios,
        if (authors.isNotEmpty) 'aut': authors,
      };

  static List<String> _strList(Object? raw) =>
      raw is List ? <String>[for (final e in raw) if (e is String) e] : const <String>[];

  factory ListEntryView.fromJson(Map<String, dynamic> json) {
    final rsName = json['rs'] as String?;
    final stName = json['st'] as String?;
    final natMs = (json['nat'] as num?)?.toInt();
    final uatMs = (json['uat'] as num?)?.toInt();
    return ListEntryView(
      id: (json['id'] as num?)?.toInt() ?? 0,
      malId: (json['malId'] as num?)?.toInt(),
      category: (json['cat'] as String?) ?? 'anime',
      title: (json['t'] as String?) ?? '',
      otherTitles: _strList(json['ot']),
      imageUrl: json['img'] as String?,
      largeImageUrl: json['limg'] as String?,
      mediaType: json['mt'] as String?,
      releaseState: rsName == null
          ? ReleaseState.unknown
          : ReleaseState.values.where((v) => v.name == rsName).firstOrNull ??
              ReleaseState.unknown,
      meanScore: (json['ms'] as num?)?.toDouble(),
      members: (json['mem'] as num?)?.toInt(),
      scoringUsers: (json['su'] as num?)?.toInt(),
      popularity: (json['pop'] as num?)?.toInt(),
      total: (json['tot'] as num?)?.toInt() ?? 0,
      totalVolumes: (json['tvol'] as num?)?.toInt() ?? 0,
      genres: _strList(json['gen']),
      releaseStart: json['rstart'] as String?,
      releaseEnd: json['rend'] as String?,
      broadcast: BroadcastSlot.fromJson(json['bc']),
      nextEpisode: (json['nep'] as num?)?.toInt(),
      nextAiringAt:
          natMs != null ? DateTime.fromMillisecondsSinceEpoch(natMs, isUtc: true) : null,
      status: stName == null
          ? null
          : ListEntryStatus.values.where((v) => v.name == stName).firstOrNull,
      score: (json['sc'] as num?)?.toInt() ?? 0,
      progress: (json['pr'] as num?)?.toInt() ?? 0,
      progressVolumes: (json['pvol'] as num?)?.toInt() ?? 0,
      repeating: json['rep'] == true,
      priority: (json['pri'] as num?)?.toInt() ?? 0,
      updatedAt:
          uatMs != null ? DateTime.fromMillisecondsSinceEpoch(uatMs, isUtc: true) : null,
      listStartDate: json['lsd'] as String?,
      listFinishDate: json['lfd'] as String?,
      tags: _strList(json['tags']),
      timesRewatched: (json['trw'] as num?)?.toInt() ?? 0,
      repeatValue: (json['rv'] as num?)?.toInt() ?? 0,
      comments: (json['com'] as String?) ?? '',
      episodeSeconds: (json['esec'] as num?)?.toInt() ?? 0,
      startSeason: json['ss'] as String?,
      startSeasonYear: (json['ssy'] as num?)?.toInt(),
      ageRating: json['ar'] as String?,
      source: json['src'] as String?,
      studios: _strList(json['stu']),
      authors: _strList(json['aut']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ListEntryView &&
      other.id == id &&
      other.category == category &&
      other.status == status &&
      other.score == score &&
      other.progress == progress &&
      other.progressVolumes == progressVolumes &&
      other.repeating == repeating &&
      other.priority == priority &&
      other.updatedAt == updatedAt &&
      other.timesRewatched == timesRewatched &&
      other.title == title &&
      other.imageUrl == imageUrl;

  @override
  int get hashCode => Object.hash(id, category, status, score, progress,
      progressVolumes, repeating, priority, updatedAt, timesRewatched, title, imageUrl);
}

/// Which time a list header shows: what is left to watch, or what was watched.
enum ListTimeKind { left, watched }

/// The time line of a list tab ("Plan to watch: 41 days").
@immutable
class ListTimeSummary {
  final ListTimeKind kind;
  final Duration total;

  /// True when more entries are still to load, so [total] can only grow.
  final bool partial;

  const ListTimeSummary(this.kind, this.total, {this.partial = false});

  /// The translated line ("Time left: 41 d 3 h").
  String label() {
    final time = formatListDuration(total) + (partial ? '+' : '');
    return kind == ListTimeKind.left
        ? S.current.ListTime_Left(time)
        : S.current.ListTime_Watched(time);
  }
}

/// "41 d 3 h", "5 h 20 min" or "12 min": the two largest units of [d].
String formatListDuration(Duration d) {
  final days = d.inDays;
  final hours = d.inHours % 24;
  final minutes = d.inMinutes % 60;
  if (days > 0) return S.current.ListTime_Days_Hours(days, hours);
  if (d.inHours > 0) return S.current.ListTime_Hours_Minutes(d.inHours, minutes);
  return S.current.ListTime_Minutes(d.inMinutes < 1 ? 1 : d.inMinutes);
}
