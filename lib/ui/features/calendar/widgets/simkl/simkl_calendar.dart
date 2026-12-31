import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_discover_service.dart' hide SimklFormat;
import 'package:mywatchlist/data/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/data/services/api/SimKl/simkl_models.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/features/detail/widgets/simkl/simkl_media_format.dart';
import 'package:mywatchlist/ui/features/detail/widgets/simkl/simkl_media_widgets.dart' show openSimklMedia;
import 'package:mywatchlist/ui/features/detail/widgets/simkl/simkl_states.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/features/home/widgets/home_sections.dart';
import 'package:mywatchlist/ui/features/library/widgets/list/list_entry_view.dart';

/// One episode of Simkl's calendar, joined with the user's list entry of its title.
@immutable
class SimklAiring {
  final SimklMedia media;
  final ListEntryView? entry;

  const SimklAiring(this.media, [this.entry]);

  /// Episode 1: the title premieres.
  bool get premiere => media.episode == 1;

  /// Simkl's `finale_type` of the calendar file, else the last episode of the user's entry.
  bool get finale {
    if (media.finale) return true;
    final e = entry;
    final n = media.episode;
    return e != null && n != null && e.total > 0 && n == e.total && n > 1;
  }
}

/// The day of [utc] in the time zone setting.
DateTime simklZoneDay(DateTime utc, {TimezonePref? zone}) {
  final t = SimklFormat.inZone(utc, zone: zone);
  return DateTime(t.year, t.month, t.day);
}

/// The calendar episodes airing on [day] (in the time zone setting), by air time, joined with
/// [list] (Simkl id to entry). [mine] keeps only titles of the list; [mineFirst] puts them before
/// the others, keeping the time order inside each group.
List<SimklAiring> simklAiringOn(
  List<SimklMedia> calendar,
  DateTime day, {
  Map<int, ListEntryView> list = const {},
  bool mine = false,
  bool mineFirst = false,
  TimezonePref? zone,
}) {
  final target = DateTime(day.year, day.month, day.day);
  final out = <SimklAiring>[
    for (final m in calendar)
      if (m.airDate case final at? when simklZoneDay(at, zone: zone) == target)
        if (!mine || list.containsKey(m.simklId)) SimklAiring(m, list[m.simklId]),
  ]..sort((a, b) => a.media.airDate!.compareTo(b.media.airDate!));
  if (!mineFirst) return out;
  return [...out.where((a) => a.entry != null), ...out.where((a) => a.entry == null)];
}

/// The signed-in user's list by Simkl id, or empty (signed out, dead session, network).
///
/// Without [service], every list of the account (shows, anime and movies: Simkl ids are unique
/// across them); a list that fails is left out.
Future<Map<int, ListEntryView>> simklListById({SimklListService? service}) async {
  if (!simklSignedIn && service == null) return const {};
  final services = service != null ? [service] : [for (final k in SimklKind.values) SimklListService.of(k)];
  final lists = await Future.wait([
    for (final s in services) s.entries().catchError((Object _) => const <ListEntryView>[]),
  ]);
  return {
    for (final list in lists)
      for (final e in list) e.id: e,
  };
}

/// A small tonal badge (Premiere, Finale).
class SimklBadge extends StatelessWidget {
  final String label;
  final bool strong;

  const SimklBadge(this.label, {super.key, this.strong = false});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = strong ? scheme.tertiaryContainer : scheme.secondaryContainer;
    final fg = strong ? scheme.onTertiaryContainer : scheme.onSecondaryContainer;
    return DecoratedBox(
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Text(label, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: fg)),
      ),
    );
  }
}

/// A calendar row: exact time (time zone setting), poster, title, episode, Premiere / Finale
/// badges and a dot in the list status colour when the title is on the user's list.
class SimklAiringTile extends StatelessWidget {
  final SimklAiring airing;
  final VoidCallback onTap;

  /// Long press: mark the aired episode watched (only given for a listed, aired episode).
  final VoidCallback? onLongPress;
  final DateTime? now;

  const SimklAiringTile({super.key, required this.airing, required this.onTap, this.onLongPress, this.now});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = airing.media;
    final at = m.airDate;
    final entry = airing.entry;
    final status = entry?.status;
    final aired = at != null && !at.isAfter(now ?? DateTime.now());
    final timeStyle = theme.textTheme.titleSmall?.copyWith(
      color: aired ? scheme.onSurfaceVariant : scheme.primary,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
        child: Row(
          children: [
            SizedBox(width: 52, child: Text(at == null ? '' : SimklFormat.clock(at), style: timeStyle)),
            AppImage(
              url: m.posterUrl,
              width: 44,
              height: 64,
              borderRadius: BorderRadius.circular(8),
              placeholderColor: scheme.surfaceContainerHighest,
              semanticLabel: m.title,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (status != null)
                        Icon(Icons.circle, size: 9, color: status.colors(context).color),
                      if (m.episode != null)
                        Text(
                          m.season != null ? 'S${m.season}E${m.episode}' : S.current.Sk_Episode_Short(m.episode!),
                          style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      if (airing.premiere) SimklBadge(S.current.Skr_Premiere),
                      if (airing.finale) SimklBadge(S.current.Skr_Finale, strong: true),
                      if (m.watchers != null && m.watchers! > 0)
                        Text(
                          S.current.Skr_Watchers(SimklFormat.compact(m.watchers!)),
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "My shows / All anime" switch (shown only with a Simkl account).
class SimklMineSwitch extends StatelessWidget {
  final bool mine;
  final ValueChanged<bool> onChanged;

  /// The catalogue listed: "All anime", "All shows" or "All movies".
  final SimklKind kind;

  const SimklMineSwitch({super.key, required this.mine, required this.onChanged, this.kind = SimklKind.anime});

  @override
  Widget build(BuildContext context) => SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: [
          ButtonSegment(
            value: true,
            label: Text(kind == SimklKind.movie ? S.current.Skm_My_Movies : S.current.Skr_My_Shows),
          ),
          ButtonSegment(
            value: false,
            label: Text(switch (kind) {
              SimklKind.tv => S.current.Skm_All_Shows,
              SimklKind.anime => S.current.Skr_All_Anime,
              SimklKind.movie => S.current.Skm_All_Movies,
            }),
          ),
        ],
        selected: {mine},
        onSelectionChanged: (v) => onChanged(v.first),
      );
}

/// Simkl's anime calendar: a day strip from yesterday over the next two weeks (Simkl's file
/// covers yesterday and 33 days), My shows / All anime (My shows first when signed in), the
/// day's episodes by exact time in the time zone setting, with Premiere and Finale badges. A
/// tap opens the native Simkl page.
class SimklCalendarPage extends StatefulWidget {
  final SimklDiscoverService? service;
  final SimklListService? listService;
  final DateTime Function()? now;

  /// The calendar of shows, anime or movie releases.
  final SimklKind kind;

  /// False inside the Simkl app's calendar tab, which has its own app bar.
  final bool showAppBar;

  const SimklCalendarPage({
    super.key,
    this.service,
    this.listService,
    this.now,
    this.kind = SimklKind.anime,
    this.showAppBar = true,
  });

  @override
  State<SimklCalendarPage> createState() => _SimklCalendarPageState();
}

class _SimklCalendarPageState extends State<SimklCalendarPage> {
  static const int _days = 16;

  late final DateTime _today = simklZoneDay((widget.now ?? DateTime.now)().toUtc());
  late DateTime _day = _today;
  late bool _mine = simklSignedIn || widget.listService != null;
  late Future<(List<SimklMedia>, Map<int, ListEntryView>)> _future = _load();

  SimklDiscoverService get _service => widget.service ?? SimklDiscoverService.instance;
  bool get _hasList => simklSignedIn || widget.listService != null;

  Future<(List<SimklMedia>, Map<int, ListEntryView>)> _load() async {
    final list = simklListById(service: widget.listService);
    final calendar = await _service.calendar(kind: widget.kind);
    return (calendar, await list);
  }

  Future<void> _refresh() async {
    _service.cdn.invalidate();
    final next = _load();
    setState(() => _future = next);
    try {
      await next;
    } catch (_) {}
  }

  SimklListService get _list => widget.listService ?? SimklListService.of(widget.kind);

  /// A listed title that came out and is not watched yet: an aired episode past the viewer's
  /// progress (a show's is checked once its place in the watch order is known), a released
  /// movie not completed.
  bool _canMark(SimklAiring a) {
    final e = a.entry;
    final at = a.media.airDate;
    if (e == null || e.status == null || at == null) return false;
    if (at.isAfter((widget.now ?? DateTime.now)())) return false;
    if (widget.kind == SimklKind.movie) return e.status != ListEntryStatus.completed;
    final n = a.media.episode;
    if (n == null) return false;
    return widget.kind == SimklKind.tv || n > e.progress;
  }

  /// What the sheet offers: "Mark S2E5 watched", "Mark Ep. 5 watched", "Mark as watched".
  String _markLabel(SimklAiring a) {
    final m = a.media;
    if (widget.kind == SimklKind.movie) return S.current.Skm_Mark_Movie_Watched;
    if (widget.kind == SimklKind.tv && m.season != null) {
      return S.current.Skm_Mark_Episode_Watched('S${m.season}E${m.episode}');
    }
    return S.current.Skr_Mark_Watched(m.episode!);
  }

  /// Long press: asks, then marks the episode (and those before it) or the movie watched
  /// through the list service. Only on the viewer's confirmation.
  Future<void> _markWatched(SimklAiring a) async {
    final entry = a.entry;
    if (entry == null) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListTile(
          leading: const Icon(Icons.check_rounded),
          title: Text(_markLabel(a)),
          subtitle: Text(a.media.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          onTap: () => Navigator.of(context).pop(true),
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final int target;
      switch (widget.kind) {
        case SimklKind.movie:
          target = 1;
        case SimklKind.tv:
          final season = a.media.season ?? 1;
          final order = await _list.watchOrderOf(entry, season, a.media.episode!);
          // Already watched (or not on the show's list): nothing is taken off the history.
          if (order == null || order <= entry.progress) {
            messenger?.showSnackBar(SnackBar(content: Text(S.current.Skr_Watched)));
            return;
          }
          target = order;
        case SimklKind.anime:
          target = a.media.episode!;
      }
      final saved = await _list.setProgress(entry, target);
      final next = _future.then((d) => (d.$1, {...d.$2, saved.id: saved}));
      if (mounted) setState(() {
        _future = next;
      });
      messenger?.showSnackBar(SnackBar(
          content: Text(widget.kind == SimklKind.anime
              ? S.current.Sdp_Marked_Watched(target)
              : S.current.Skr_Watched)));
    } catch (_) {
      messenger?.showSnackBar(SnackBar(content: Text(S.current.Sk_Edit_Failed)));
    }
  }

  String _dayLabel(DateTime d) {
    final diff = d.difference(_today).inDays;
    if (diff == 0) return S.current.Scf_Window_Today;
    if (diff == 1) return S.current.Scf_Tomorrow;
    if (diff == -1) return S.current.Skr_Yesterday;
    return DateFormat.MMMEd().format(d);
  }

  @override
  Widget build(BuildContext context) {
    final days = [for (var i = -1; i < _days - 1; i++) DateTime(_today.year, _today.month, _today.day + i)];
    return Scaffold(
      backgroundColor: widget.showAppBar ? null : Colors.transparent,
      appBar: widget.showAppBar
          ? AppBar(title: Text(S.current.Skr_Calendar), actions: const [SizedBox.shrink()])
          : null,
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: 52,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  itemCount: days.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => Center(
                    child: ChoiceChip(
                      label: Text(_dayLabel(days[i])),
                      selected: days[i] == _day,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _day = days[i]),
                    ),
                  ),
                ),
              ),
            ),
            if (_hasList)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(15, 4, 15, 8),
                  child: SimklMineSwitch(kind: widget.kind, mine: _mine, onChanged: (v) => setState(() => _mine = v)),
                ),
              ),
            FutureBuilder<(List<SimklMedia>, Map<int, ListEntryView>)>(
              future: _future,
              builder: (context, snap) {
                if (snap.hasError) {
                  return SliverToBoxAdapter(
                    child: HomeMessage(
                      icon: Icons.cloud_off_outlined,
                      text: S.current.Sk_Load_Failed,
                      actionLabel: S.current.Hw_Retry,
                      onAction: _refresh,
                    ),
                  );
                }
                final data = snap.data;
                if (data == null) {
                  return const SliverToBoxAdapter(
                    child: Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())),
                  );
                }
                final items = simklAiringOn(data.$1, _day, list: data.$2, mine: _mine && _hasList);
                if (items.isEmpty) {
                  return SliverToBoxAdapter(
                    child: HomeMessage(icon: Icons.event_busy_outlined, text: S.current.Sk_Feed_Empty),
                  );
                }
                return SliverList.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) => SimklAiringTile(
                    airing: items[i],
                    now: widget.now?.call(),
                    onTap: () => openSimklMedia(context, items[i].media),
                    onLongPress: _canMark(items[i]) ? () => _markWatched(items[i]) : null,
                  ),
                );
              },
            ),
            SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      ),
    );
  }
}
