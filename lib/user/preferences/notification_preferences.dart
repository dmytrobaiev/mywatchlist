import 'package:equatable/equatable.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/user/preferences/json_read.dart';

/// Airing notification preferences (DAL `NotifPref`), extended with per-tracker airing switches.
class NotificationPreferences extends Equatable {
  /// When the user turned airing notifications on; null = off.
  final DateTime? subscribedAt;

  /// Notify the episodes airing today (DAL `onDailyAnimeReleases`). Stored for parity but
  /// read by nothing and without a settings tile, as in DailyAL.
  final bool dailyReleases;

  /// Notify new episodes of the anime in the watching list (DAL `onWatchingListUpdated`).
  final bool watchingList;

  /// Notify when an anime of the plan-to-watch list starts airing (DAL `onPTWGoesToWatching`).
  final bool planToWatchList;

  /// Big picture style with the cover (DAL `preferLargeImage`).
  final bool largeImage;

  /// Explicit per-tracker airing toggles (`AccountType -> bool`). When a tracker is absent,
  /// [airingFor] falls back to [enabled] so existing users migrating from the global switch
  /// keep their airing reminders on for every connected tracker.
  final Map<AccountType, bool> airingByTracker;

  static const List<AccountType> _trackers = [
    AccountType.myanimelist,
    AccountType.anilist,
    AccountType.kitsu,
    AccountType.simkl,
  ];

  const NotificationPreferences({
    this.subscribedAt,
    this.dailyReleases = true,
    this.watchingList = true,
    this.planToWatchList = true,
    this.largeImage = true,
    this.airingByTracker = const {},
  });

  bool get enabled => subscribedAt != null;

  /// Whether airing reminders are turned on for [tracker].
  bool airingFor(AccountType tracker) {
    if (tracker == AccountType.none) return false;
    return airingByTracker[tracker] ?? enabled;
  }

  /// True when at least one tracker has airing reminders enabled.
  bool get anyAiringEnabled => _trackers.any(airingFor);

  /// Updates the airing reminder switch for [tracker] alone, without changing other trackers.
  NotificationPreferences withAiringFor(AccountType tracker, bool on) {
    if (tracker == AccountType.none) return this;
    final next = Map<AccountType, bool>.of(airingByTracker)..[tracker] = on;
    return copyWith(airingByTracker: Map.unmodifiable(next));
  }

  /// [subscribedAt] cannot be cleared through a null argument: use [unsubscribed].
  NotificationPreferences copyWith({
    DateTime? subscribedAt,
    bool? dailyReleases,
    bool? watchingList,
    bool? planToWatchList,
    bool? largeImage,
    Map<AccountType, bool>? airingByTracker,
  }) =>
      NotificationPreferences(
        subscribedAt: subscribedAt ?? this.subscribedAt,
        dailyReleases: dailyReleases ?? this.dailyReleases,
        watchingList: watchingList ?? this.watchingList,
        planToWatchList: planToWatchList ?? this.planToWatchList,
        largeImage: largeImage ?? this.largeImage,
        airingByTracker: airingByTracker ?? this.airingByTracker,
      );

  /// Same lists, airing reminders off (clears legacy master and per-tracker airing overrides).
  NotificationPreferences unsubscribed() => NotificationPreferences(
        dailyReleases: dailyReleases,
        watchingList: watchingList,
        planToWatchList: planToWatchList,
        largeImage: largeImage,
      );

  Map<String, dynamic> toJson() => {
        'subscribedAt': subscribedAt?.toIso8601String(),
        'dailyReleases': dailyReleases,
        'watchingList': watchingList,
        'planToWatchList': planToWatchList,
        'largeImage': largeImage,
        if (airingByTracker.isNotEmpty)
          'airingByTracker': {
            for (final e in airingByTracker.entries)
              if (e.key != AccountType.none) e.key.name: e.value,
          },
      };

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    const d = NotificationPreferences();
    final subscribed = json['subscribedAt'];
    final rawByTracker = json['airingByTracker'];
    final byTracker = <AccountType, bool>{};
    if (rawByTracker is Map) {
      for (final t in _trackers) {
        final v = rawByTracker[t.name];
        if (v is bool) byTracker[t] = v;
      }
    }
    return NotificationPreferences(
      subscribedAt: subscribed is String ? DateTime.tryParse(subscribed) : null,
      dailyReleases: readBool(json, 'dailyReleases', d.dailyReleases),
      watchingList: readBool(json, 'watchingList', d.watchingList),
      planToWatchList: readBool(json, 'planToWatchList', d.planToWatchList),
      largeImage: readBool(json, 'largeImage', d.largeImage),
      airingByTracker: byTracker.isEmpty ? const {} : Map.unmodifiable(byTracker),
    );
  }

  @override
  List<Object?> get props => [
        subscribedAt,
        dailyReleases,
        watchingList,
        planToWatchList,
        largeImage,
        airingByTracker,
      ];
}
