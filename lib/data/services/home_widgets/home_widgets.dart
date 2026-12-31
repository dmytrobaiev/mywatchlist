import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart' show Intl;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/current_season.dart';
import 'package:mywatchlist/data/services/notifications/notification_service.dart';
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/airing_schedule.dart';
import 'package:mywatchlist/ui/features/calendar/widgets/calendar_logic.dart' show CalendarFilter;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One row of the widgets' snapshot.
@immutable
class WidgetEpisode {
  final int malId;
  final String title;
  final String? cover;
  final int episode;
  final DateTime at;

  /// Shown by the calendar widget (it passes the chosen filter); the others are the list's
  /// episodes, kept for the anime widgets' badges.
  final bool show;

  const WidgetEpisode({
    required this.malId,
    required this.title,
    required this.episode,
    required this.at,
    this.cover,
    this.show = true,
  });

  Map<String, Object?> toJson() => {
        'id': malId,
        'title': title,
        'cover': cover ?? '',
        'episode': episode,
        'at': at.millisecondsSinceEpoch,
        'show': show,
      };
}

/// How the calendar widget shows the episodes: the next ones in a list, or one day at a time
/// (arrows move between today and the next six days).
enum CalendarWidgetView { list, day }

/// How an anime widget looks: the cover with the name under it, the cover alone, or a round
/// icon with the name (like an app).
enum AnimeWidgetStyle { card, cover, round }

/// The widgets' settings: the calendar's (settings > Anime/Manga page settings > Home screen)
/// and the last anime widget style picked (the next one starts from it). Kept in the shared
/// preferences: the background job reads them too.
@immutable
class HomeWidgetSettings {
  final CalendarWidgetView view;

  /// A [CalendarFilter] value: `all` (everything airing), `watching`, `plan_to_watch` or
  /// `watching_or_planned` (the default: the list's titles).
  final String filter;

  /// The style picked for the last anime widget (each pinned widget keeps its own).
  final AnimeWidgetStyle animeStyle;

  const HomeWidgetSettings({
    this.view = CalendarWidgetView.list,
    this.filter = CalendarFilter.watchingOrPlanned,
    this.animeStyle = AnimeWidgetStyle.card,
  });

  static const viewKey = 'home_widgets_calendar_view';
  static const filterKey = 'home_widgets_calendar_filter';
  static const styleKey = 'home_widgets_anime_style';

  static const _filters = {
    CalendarFilter.all,
    CalendarFilter.watching,
    CalendarFilter.planToWatch,
    CalendarFilter.watchingOrPlanned,
  };

  factory HomeWidgetSettings.read(SharedPreferences prefs) {
    T pick<T extends Enum>(List<T> values, String? name, T fallback) =>
        values.where((v) => v.name == name).firstOrNull ?? fallback;
    final filter = prefs.getString(filterKey);
    return HomeWidgetSettings(
      view: pick(CalendarWidgetView.values, prefs.getString(viewKey), CalendarWidgetView.list),
      filter: _filters.contains(filter) ? filter! : CalendarFilter.watchingOrPlanned,
      animeStyle: pick(AnimeWidgetStyle.values, prefs.getString(styleKey), AnimeWidgetStyle.card),
    );
  }

  Future<void> save(SharedPreferences prefs) async {
    await prefs.setString(viewKey, view.name);
    await prefs.setString(filterKey, filter);
    await prefs.setString(styleKey, animeStyle.name);
  }

  HomeWidgetSettings copyWith({CalendarWidgetView? view, String? filter, AnimeWidgetStyle? animeStyle}) =>
      HomeWidgetSettings(
        view: view ?? this.view,
        filter: filter ?? this.filter,
        animeStyle: animeStyle ?? this.animeStyle,
      );

  /// Whether the calendar widget shows a title of the list with [status] (null: not in the
  /// list).
  bool shows(String? status) => switch (filter) {
        CalendarFilter.all => true,
        CalendarFilter.watching => status == 'watching',
        CalendarFilter.planToWatch => status == 'plan_to_watch',
        _ => status != null,
      };

  @override
  bool operator ==(Object other) =>
      other is HomeWidgetSettings &&
      other.view == view &&
      other.filter == filter &&
      other.animeStyle == animeStyle;

  @override
  int get hashCode => Object.hash(view, filter, animeStyle);
}

/// The texts of the widgets (Android draws them, the app translates them).
Map<String, String> widgetTexts(String locale, {String filter = CalendarFilter.watchingOrPlanned}) {
  final s = S.current;
  return {
    'upcoming': s.Hsw_Upcoming,
    'empty': filter == CalendarFilter.all ? s.Hsw_Empty_All : s.Hsw_Empty,
    'emptyDay': s.Hsw_Empty_Day,
    'today': s.Today,
    'tomorrow': s.Scf_Tomorrow,
    'dayAfter': s.Hsw_Day_After,
    'previousDay': s.Hsw_Previous_Day,
    'nextDay': s.Hsw_Next_Day,
    // Android's String.format: "%d" is the episode.
    'episode': s.Hsw_Episode(-1).replaceFirst('-1', '%d'),
    'pickAnime': s.Hsw_Pick_Anime,
    'locale': locale,
  };
}

/// What the widgets show: the episodes of the last week and of the next eight days, the
/// earliest first. The calendar widget shows those that pass [settings]' filter (everything
/// airing for `all`, else the list's titles with that status); the list's titles are always in,
/// for the anime widgets' badges. Android filters by the time it draws, so the calendar moves
/// on and the badges show up without the app.
Map<String, Object?> buildSnapshot({
  required List<AiringCandidate> candidates,
  required List<AiringEpisode> schedule,
  required Map<int, String> covers,
  required Map<String, String> texts,
  required DateTime now,
  HomeWidgetSettings settings = const HomeWidgetSettings(),
  Map<int, String> titles = const {},
}) {
  final byId = {for (final c in candidates) c.malId: c};
  final week = now.subtract(const Duration(days: 7));
  final day = now.subtract(const Duration(days: 1));
  final until = now.add(const Duration(days: 8));
  final episodes = <WidgetEpisode>[];
  for (final e in schedule) {
    final c = byId[e.malId];
    final show = settings.shows(c?.status);
    final at = e.airingAt;
    if (!at.isBefore(until)) continue;
    // The list's titles go back a week (badges); the others only need today's.
    if (c != null ? !at.isAfter(week) : (!show || !at.isAfter(day))) continue;
    episodes.add(WidgetEpisode(
      malId: e.malId,
      title: c?.title ?? titles[e.malId] ?? e.title ?? '#${e.malId}',
      cover: covers[e.malId],
      episode: e.episode,
      at: at,
      show: show,
    ));
  }
  episodes.sort((a, b) => a.at.compareTo(b.at));
  return {
    'updatedAt': now.millisecondsSinceEpoch,
    'view': settings.view.name,
    'inList': [for (final c in candidates) c.malId],
    'episodes': [for (final e in episodes.take(400)) e.toJson()],
    'texts': texts,
  };
}

/// Titles and covers of the season's anime (`all` shows titles out of the list): MAL id to
/// (title, cover URL).
typedef SeasonPictures = Map<int, ({String title, String? image})>;

/// The Android side (`HomeWidgetsChannel.kt`); a fake in tests.
abstract class HomeWidgetsPlatform {
  bool get isSupported;
  Future<int> count();
  Future<void> refresh();
  Future<String> pinAnime(
      {required int malId, required String title, String? cover, AnimeWidgetStyle style});
  Future<bool> pinCalendar();
  Future<String?> takePayload();
  /// [onOpen]: a widget tap while the app runs; [onStale]: a widget was added.
  void listen({required void Function(String payload) onOpen, required VoidCallback onStale});
}

class ChannelHomeWidgets implements HomeWidgetsPlatform {
  static const _channel = MethodChannel('com.teen.mywatchlist/home_widgets');

  @override
  bool get isSupported => !kIsWeb && Platform.isAndroid;

  @override
  Future<int> count() async => await _channel.invokeMethod<int>('count') ?? 0;
  @override
  Future<void> refresh() => _channel.invokeMethod<void>('refresh');
  @override
  Future<String> pinAnime(
          {required int malId,
          required String title,
          String? cover,
          AnimeWidgetStyle style = AnimeWidgetStyle.card}) async =>
      await _channel.invokeMethod<String>(
          'pinAnime', {'malId': malId, 'title': title, 'cover': cover, 'style': style.name}) ??
      'unsupported';
  @override
  Future<bool> pinCalendar() async => await _channel.invokeMethod<bool>('pinCalendar') ?? false;
  @override
  Future<String?> takePayload() => _channel.invokeMethod<String>('takePayload');
  @override
  void listen({required void Function(String payload) onOpen, required VoidCallback onStale}) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open' && call.arguments is String) onOpen(call.arguments as String);
      if (call.method == 'stale') onStale();
    });
  }
}

/// Home screen widgets (#501): the release calendar, and anime widgets (cover, name, a badge
/// when a new episode of a title in the list airs), drawn by Android from a snapshot the app
/// writes in its shared preferences: when it starts, when the list or the account changes, and
/// in its background job ([runWidgetsWorker] in `main.dart`). The lists are the active account's
/// (each tracker shows its own).
class HomeWidgets {
  HomeWidgets({
    HomeWidgetsPlatform? platform,
    Future<List<AiringCandidate>> Function()? loadCandidates,
    Future<List<AiringEpisode>> Function(List<int> malIds)? loadSchedule,
    Future<String?> Function(String url, int malId)? fetchCover,
    Future<SeasonPictures> Function()? loadSeason,
    DateTime Function()? clock,
  })  : platform = platform ?? ChannelHomeWidgets(),
        _loadCandidates = loadCandidates ?? _activeCandidates,
        _loadSchedule = loadSchedule ?? _schedule,
        _loadSeason = loadSeason ?? _season,
        _fetchCover = fetchCover ?? downloadCover,
        _clock = clock ?? DateTime.now;

  static HomeWidgets instance = HomeWidgets();

  /// The snapshot Android reads (`WidgetStore.SNAPSHOT_KEY`, without shared_preferences'
  /// "flutter." prefix).
  static const String snapshotKey = 'home_widgets_snapshot_v1';

  /// True while widgets are on the home screen: the background job keeps them fresh.
  static const String activeKey = 'home_widgets_active_v1';

  final HomeWidgetsPlatform platform;
  final Future<List<AiringCandidate>> Function() _loadCandidates;
  final Future<List<AiringEpisode>> Function(List<int> malIds) _loadSchedule;
  final Future<String?> Function(String url, int malId) _fetchCover;
  final Future<SeasonPictures> Function() _loadSeason;
  final DateTime Function() _clock;

  /// The widgets' settings, read by [loadSettings] and changed by [updateSettings].
  final ValueNotifier<HomeWidgetSettings> settings = ValueNotifier(const HomeWidgetSettings());

  Future<HomeWidgetSettings> loadSettings() async {
    final read = HomeWidgetSettings.read(await SharedPreferences.getInstance());
    settings.value = read;
    return read;
  }

  /// Saves [next] and redraws the widgets on the home screen with it.
  Future<void> updateSettings(HomeWidgetSettings next) async {
    settings.value = next;
    await next.save(await SharedPreferences.getInstance());
    // A refresh already running read the old settings: wait for it, then run one with these.
    await _running;
    await refresh();
  }

  /// Widgets are on the home screen (known after the first [refresh]).
  bool get active => _active;
  bool _active = false;

  /// Called when [active] changes (the background job follows it).
  VoidCallback? onActiveChanged;

  Timer? _debounce;
  Future<void>? _running;

  /// How long an identical snapshot is not written again.
  static const Duration unchangedFor = Duration(minutes: 10);
  String? _written;
  DateTime _writtenAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Opens what a widget tap asks (`anime:<id>`, `calendar`), set by the app.
  void Function(String payload)? onOpen;

  String? _launch;

  /// Reads the widget tap that started the app (before `runApp`; never throws). The music
  /// player's engine can run this before the activity registered the channel: asked again for
  /// up to 2 seconds then.
  Future<void> loadLaunch({Duration retry = const Duration(milliseconds: 100)}) async {
    if (!platform.isSupported) return;
    for (var i = 0; i < 20; i++) {
      try {
        _launch = await platform.takePayload().timeout(const Duration(seconds: 1));
        return;
      } on MissingPluginException {
        await Future<void>.delayed(retry);
      } catch (_) {
        return;
      }
    }
  }

  /// The widget tap that started the app, once (the home shell opens it like a notification).
  String? takeLaunch() {
    final launch = _launch;
    _launch = null;
    return launch;
  }

  /// Called once by the app after its first frame: the widget taps while it runs, the widgets'
  /// refresh, and the refreshes when the list or the account changes.
  Future<void> start({Listenable? lists, Listenable? accounts}) async {
    if (!platform.isSupported) return;
    try {
      platform.listen(
          onOpen: (payload) => onOpen?.call(payload),
          // A widget Android just added has nothing drawn yet: always write and redraw.
          onStale: () {
            _written = null;
            _later();
          });
    } catch (e) {
      debugPrint('Home widgets: $e');
    }
    (lists ?? ListStatusCache.instance).addListener(_later);
    (accounts ?? UserManager.instance).addListener(_later);
    await loadSettings();
    unawaited(refresh());
  }

  void _later() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), () => unawaited(refresh()));
  }

  /// Writes a new snapshot and redraws the widgets; nothing when none is on the home screen.
  /// Never throws.
  Future<void> refresh({bool background = false}) =>
      _running ??= _refresh(background).whenComplete(() => _running = null);

  Future<void> _refresh(bool background) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!background) {
        final count = await platform.count();
        debugPrint('Home widgets: $count on the home screen');
        await prefs.setBool(activeKey, count > 0);
        if (_active != count > 0) {
          _active = count > 0;
          onActiveChanged?.call();
        }
        if (count == 0) return;
      } else if (prefs.getBool(activeKey) != true) {
        return;
      }
      final settings = HomeWidgetSettings.read(prefs);
      this.settings.value = settings;
      final all = settings.filter == CalendarFilter.all;
      final candidates = await _loadCandidates();
      final schedule = await _loadSchedule([for (final c in candidates) c.malId]);
      // Everything airing: the season gives the titles and covers out of the list.
      SeasonPictures season = const {};
      if (all) {
        try {
          season = await _loadSeason();
        } catch (e) {
          debugPrint('Home widgets: season unavailable ($e)');
        }
      }
      final now = _clock();
      final draft = buildSnapshot(
        candidates: candidates,
        schedule: schedule,
        covers: const {},
        texts: const {},
        now: now,
        settings: settings,
      );
      // Covers of the titles in the snapshot, four downloads at a time (a missing one is asked
      // again on the next refresh).
      final images = {
        for (final e in season.entries)
          if (e.value.image != null) e.key: e.value.image!,
        for (final c in candidates)
          if (c.imageUrl != null) c.malId: c.imageUrl!,
      };
      final queue = <int>{
        for (final e in draft['episodes']! as List)
          if (images.containsKey((e as Map)['id'])) e['id'] as int,
      }.toList();
      final covers = <int, String>{};
      Future<void> worker() async {
        while (queue.isNotEmpty) {
          final id = queue.removeLast();
          final path = await _fetchCover(images[id]!, id);
          if (path != null) covers[id] = path;
        }
      }

      await Future.wait([for (var i = 0; i < 4; i++) worker()]);
      final snapshot = buildSnapshot(
        candidates: candidates,
        schedule: schedule,
        covers: covers,
        texts: widgetTexts(Intl.getCurrentLocale(), filter: settings.filter),
        now: now,
        settings: settings,
        titles: {for (final e in season.entries) e.key: e.value.title},
      );
      // A list or account change that changed nothing on the widgets: no new write, no redraw.
      final content = jsonEncode({...snapshot, 'updatedAt': null});
      if (content == _written && now.difference(_writtenAt) < unchangedFor) return;
      await prefs.setString(snapshotKey, jsonEncode(snapshot));
      _written = content;
      _writtenAt = now;
      if (!background) await platform.refresh();
    } catch (e) {
      debugPrint('Home widgets: not refreshed ($e)');
    }
  }

  /// "Add to home screen" of an anime page: an anime widget in [style] (remembered for the
  /// next one), else a plain shortcut.
  Future<void> pinAnime(BuildContext context,
      {required int malId,
      required String title,
      String? coverUrl,
      AnimeWidgetStyle? style}) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    String result;
    try {
      final cover =
          coverUrl == null || coverUrl.isEmpty ? null : await _fetchCover(coverUrl, malId);
      final current = await loadSettings();
      final picked = style ?? current.animeStyle;
      if (picked != current.animeStyle) {
        settings.value = current.copyWith(animeStyle: picked);
        await settings.value.save(await SharedPreferences.getInstance());
      }
      result = await platform.pinAnime(malId: malId, title: title, cover: cover, style: picked);
    } catch (e) {
      result = 'unsupported';
    }
    // Otherwise the launcher asks the user, and Android says when it added the widget
    // (`stale`): the app refreshes then.
    if (result == 'unsupported') {
      messenger?.showSnackBar(SnackBar(content: Text(S.current.Hsw_Unsupported)));
    }
  }

  /// "Calendar widget" of the settings.
  Future<void> pinCalendar(BuildContext context) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    var ok = false;
    try {
      ok = await platform.pinCalendar();
    } catch (_) {}
    if (!ok) messenger?.showSnackBar(SnackBar(content: Text(S.current.Hsw_Unsupported)));
  }

  static Future<List<AiringCandidate>> _activeCandidates() {
    final tracker = NotificationService.candidateTracker(
        UserManager.instance.currentTracker, UserManager.instance.isAuthenticated);
    if (!UserManager.instance.isAuthenticated(tracker)) return Future.value(const []);
    return NotificationService.listCandidates(tracker);
  }

  static Future<SeasonPictures> _season() async {
    final season = await CurrentSeason.load();
    return {
      for (final a in season.values)
        a.id: (title: a.title, image: a.imageUrl.isEmpty ? null : a.imageUrl),
    };
  }

  static Future<List<AiringEpisode>> _schedule(List<int> malIds) async {
    await AiringSchedule.instance.cover(malIds);
    return AiringSchedule.instance.allEpisodes;
  }

  /// The cover file of [malId], kept in the app's files (Android may empty the cache folder).
  static Future<String?> downloadCover(String url, int malId) async {
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/widget_covers');
      await dir.create(recursive: true);
      final file = File('${dir.path}/$malId.jpg');
      if (await file.exists() && await file.length() > 0) return file.path;
      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
      await file.writeAsBytes(response.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
    }
  }
}
