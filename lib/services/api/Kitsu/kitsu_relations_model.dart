import 'package:flutter/foundation.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

// The watch order of a Kitsu franchise: the titles Kitsu relates through `mediaRelationships`
// (GraphQL `Media.relationships`), sorted into a main story and its detours, one tab per media
// type (anime, then manga and novels). The ordering follows `relations_timeline_model.dart`,
// on Kitsu's data.
//
// Kitsu numbers anime and manga separately (anime 1 and manga 1 are two titles), so a title of
// the franchise is known by its [KitsuRelationEntry.id], a number made of its Kitsu id and its
// media type ([kitsuRelationUid]); [KitsuRelationEntry.mediaId] is the Kitsu id itself.

/// The media types of a franchise, in tab order: anime first.
enum KitsuRelationKind {
  anime,
  manga;

  /// `anime` | `manga`: the list category.
  String get category => name;

  /// Kitsu's media kind (the title page, the edit sheet).
  KitsuMediaKind get media => this == anime ? KitsuMediaKind.anime : KitsuMediaKind.manga;

  /// `Manga` (GraphQL `__typename`), `MANGA`, `manga`: [manga]; anything else [anime].
  static KitsuRelationKind of(Object? type) =>
      type == 'Manga' || type == 'MANGA' || type == 'manga' ? manga : anime;
}

/// The id of a franchise title in the graph and the ordering: its Kitsu id and its media type
/// in one number (anime even, manga odd). Null when [mediaId] is not a Kitsu id.
int? kitsuRelationUid(KitsuRelationKind kind, Object? mediaId) {
  final id = mediaId is int ? mediaId : int.tryParse('${mediaId ?? ''}');
  if (id == null || id <= 0) return null;
  return id * 2 + (kind == KitsuRelationKind.manga ? 1 : 0);
}

/// The media type of a [kitsuRelationUid].
KitsuRelationKind kitsuRelationKindOf(int uid) => uid.isEven ? KitsuRelationKind.anime : KitsuRelationKind.manga;

/// The Kitsu id of a [kitsuRelationUid].
int kitsuRelationIdOf(int uid) => uid ~/ 2;

/// Kitsu's `MediaRelationshipKindEnum` as the snake-case word of the generic graph and the
/// ordering: `SPINOFF` → `spin_off`, the others in lower case. Kitsu says
/// `ADAPTATION` both ways between an anime and its manga: from an anime ([from]) to a manga
/// ([to]) it is the anime's `source`.
String kitsuRelationWord(String? raw, {KitsuRelationKind? from, KitsuRelationKind? to}) {
  final w = (raw ?? '').trim().toUpperCase();
  return switch (w) {
    'PREQUEL' => 'prequel',
    'SEQUEL' => 'sequel',
    'PARENT_STORY' => 'parent_story',
    'FULL_STORY' => 'full_story',
    'SIDE_STORY' => 'side_story',
    'SPINOFF' || 'SPIN_OFF' => 'spin_off',
    'ALTERNATIVE_SETTING' => 'alternative_setting',
    'ALTERNATIVE_VERSION' => 'alternative_version',
    'SUMMARY' => 'summary',
    'ADAPTATION' =>
      from == KitsuRelationKind.anime && to == KitsuRelationKind.manga ? 'source' : 'adaptation',
    'CHARACTER' => 'character',
    _ => 'other',
  };
}

/// Fuzzy release date of a franchise title.
@immutable
class KitsuRelationDate implements Comparable<KitsuRelationDate> {
  final int? year;
  final int? month;
  final int? day;

  const KitsuRelationDate({this.year, this.month, this.day});

  /// `2013-04-06` (Kitsu's `startDate`), `2013`; [fallbackYear] when [iso] says nothing.
  factory KitsuRelationDate.parse(String? iso, {int? fallbackYear}) {
    final m = RegExp(r'^(\d{4})(?:-(\d{1,2}))?(?:-(\d{1,2}))?').firstMatch(iso?.trim() ?? '');
    if (m == null) return KitsuRelationDate(year: fallbackYear);
    return KitsuRelationDate(
      year: int.parse(m.group(1)!),
      month: m.group(2) == null ? null : int.parse(m.group(2)!),
      day: m.group(3) == null ? null : int.parse(m.group(3)!),
    );
  }

  bool get hasYear => year != null && year! > 0;

  /// True when this date falls strictly after [now].
  bool isAfter(DateTime now) {
    final y = year;
    if (y == null || y <= 0) return false;
    if (y != now.year) return y > now.year;
    final m = month;
    if (m == null || m <= 0) return false;
    if (m != now.month) return m > now.month;
    final d = day;
    if (d == null || d <= 0) return false;
    return d > now.day;
  }

  /// Comparable key; an unknown year sorts last.
  int get sortKey {
    final y = year;
    if (y == null || y <= 0) return 99999999;
    final m = (month != null && month! > 0) ? month! : 13;
    final d = (day != null && day! > 0) ? day! : 32;
    return y * 10000 + m * 100 + d;
  }

  @override
  int compareTo(KitsuRelationDate other) => sortKey.compareTo(other.sortKey);

  @override
  bool operator ==(Object other) =>
      other is KitsuRelationDate && other.year == year && other.month == month && other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);
}

/// One title of a franchise.
@immutable
class KitsuRelationEntry {
  /// The franchise id ([kitsuRelationUid]): Kitsu id and media type.
  final int id;

  /// The Kitsu id (`anime/<id>`, `manga/<id>`).
  final String mediaId;
  final KitsuRelationKind kind;
  final String title;

  /// Kitsu's subtype: `TV`, `MOVIE`, `SPECIAL`, `OVA`, `ONA`, `MUSIC`; `MANGA`, `NOVEL`,
  /// `MANHUA`, `MANHWA`, `ONESHOT`, `DOUJIN`, `OEL`.
  final String format;

  /// Episodes (anime) or chapters (manga), when Kitsu knows them.
  final int? episodes;

  /// Minutes per episode (or of the movie).
  final int? runtime;

  /// Kitsu's `ReleaseStatusEnum`: `FINISHED`, `CURRENT`, `UPCOMING`, `UNRELEASED`, `TBA`, or
  /// '' (unknown).
  final String status;
  final KitsuRelationDate date;
  final String? posterUrl;

  /// Snake-case relation word to the main story (null for main entries).
  final String? relationType;
  final bool isMainStory;

  const KitsuRelationEntry({
    required this.id,
    required this.mediaId,
    required this.kind,
    required this.title,
    required this.format,
    this.episodes,
    this.runtime,
    this.status = '',
    this.date = const KitsuRelationDate(),
    this.posterUrl,
    this.relationType,
    this.isMainStory = false,
  });

  bool get isMovie => format == 'MOVIE';
  bool get isAnime => kind == KitsuRelationKind.anime;

  /// Episodes (chapters) a viewing has: 1 for a movie.
  int? get unitCount => isMovie ? 1 : episodes;

  bool isUpcoming(DateTime now) {
    if (status == 'UPCOMING' || status == 'UNRELEASED') return true;
    if (date.hasYear) return date.isAfter(now);
    return status != 'FINISHED' && status != 'CURRENT';
  }

  KitsuRelationEntry copyWith({String? relationType, bool? isMainStory}) => KitsuRelationEntry(
        id: id,
        mediaId: mediaId,
        kind: kind,
        title: title,
        format: format,
        episodes: episodes,
        runtime: runtime,
        status: status,
        date: date,
        posterUrl: posterUrl,
        relationType: relationType ?? this.relationType,
        isMainStory: isMainStory ?? this.isMainStory,
      );

  Map<String, Object?> toJson() => {
        'id': mediaId,
        'k': kind.name,
        't': title,
        'f': format,
        if (episodes != null) 'ep': episodes,
        if (runtime != null) 'rt': runtime,
        'st': status,
        if (date.year != null) 'y': date.year,
        if (date.month != null) 'm': date.month,
        if (date.day != null) 'd': date.day,
        if (posterUrl != null) 'img': posterUrl,
      };

  static KitsuRelationEntry? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final mediaId = raw['id'];
    final title = raw['t'];
    final kind = KitsuRelationKind.of(raw['k']);
    final id = kitsuRelationUid(kind, mediaId);
    if (mediaId is! String || id == null || title is! String || title.isEmpty) return null;
    return KitsuRelationEntry(
      id: id,
      mediaId: mediaId,
      kind: kind,
      title: title,
      format: (raw['f'] as String?) ?? 'TV',
      episodes: raw['ep'] as int?,
      runtime: raw['rt'] as int?,
      status: (raw['st'] as String?) ?? '',
      date: KitsuRelationDate(year: raw['y'] as int?, month: raw['m'] as int?, day: raw['d'] as int?),
      posterUrl: raw['img'] as String?,
    );
  }
}

/// A directed relation: [toId] is the [relationType] (snake case) of [fromId].
@immutable
class KitsuRelationEdge {
  final int fromId;
  final int toId;
  final String relationType;

  const KitsuRelationEdge(this.fromId, this.toId, this.relationType);

  @override
  bool operator ==(Object other) =>
      other is KitsuRelationEdge && other.fromId == fromId && other.toId == toId && other.relationType == relationType;

  @override
  int get hashCode => Object.hash(fromId, toId, relationType);
}

/// Collapsible group of detours (side stories, spin-offs, recaps…) between two main entries.
@immutable
class KitsuDetourGroup {
  final String id;
  final List<KitsuRelationEntry> entries;
  final bool upcoming;

  const KitsuDetourGroup({required this.id, required this.entries, this.upcoming = false});
}

/// One row of the watch order: a main entry, a detour group or the "coming up" divider.
sealed class KitsuTimelineItem {
  const KitsuTimelineItem();
}

class KitsuTimelineMain extends KitsuTimelineItem {
  final KitsuRelationEntry entry;
  final int mainIndex;
  final bool upcoming;

  const KitsuTimelineMain({required this.entry, required this.mainIndex, required this.upcoming});
}

class KitsuTimelineDetour extends KitsuTimelineItem {
  final KitsuDetourGroup group;

  const KitsuTimelineDetour(this.group);
}

class KitsuTimelineToday extends KitsuTimelineItem {
  final DateTime now;

  const KitsuTimelineToday(this.now);
}

/// The sorted watch order of the titles of one kind of a franchise.
@immutable
class KitsuWatchOrder {
  final KitsuRelationKind kind;
  final int rootId;
  final List<KitsuRelationEntry> allEntries;
  final List<KitsuRelationEntry> mainStory;
  final List<KitsuTimelineItem> items;
  final int? firstYear;
  final int? lastYear;
  final DateTime referenceNow;

  /// The titles of the other media type, in release order (see [buildKitsuWatchOrder]).
  final bool adaptations;

  const KitsuWatchOrder({
    required this.kind,
    required this.rootId,
    required this.allEntries,
    required this.mainStory,
    required this.items,
    required this.referenceNow,
    this.firstYear,
    this.lastYear,
    this.adaptations = false,
  });

  int get totalCount => allEntries.length;

  List<KitsuDetourGroup> get detourGroups => [
        for (final it in items)
          if (it is KitsuTimelineDetour) it.group,
      ];

  List<KitsuRelationEntry> get detourEntries => [
        for (final it in items)
          if (it is KitsuTimelineDetour) ...it.group.entries,
      ];

  /// The franchise's name: its first main entry (else the opened title).
  String get franchiseTitle {
    if (mainStory.isNotEmpty) return mainStory.first.title;
    for (final e in allEntries) {
      if (e.id == rootId) return e.title;
    }
    return allEntries.isEmpty ? '' : allEntries.first.title;
  }
}

/// What the user's Kitsu library says of the titles of a watch order.
typedef KitsuStatusOf = ListEntryView? Function(KitsuRelationEntry entry);

bool kitsuIsCompleted(ListEntryView? e) => e?.status == ListEntryStatus.completed && !(e?.repeating ?? false);

bool kitsuIsWatching(ListEntryView? e) => e?.status == ListEntryStatus.current || (e?.repeating ?? false);

/// Progress across the main story and the detours (the progress card of the watch order).
@immutable
class KitsuWatchProgress {
  final int completedMain;
  final int releasedMain;
  final int totalMain;
  final int watchedUnits;
  final int totalUnits;
  final bool hasUnknownUnits;
  final KitsuRelationEntry? upNext;
  final bool upNextIsUpcoming;
  final bool upNextIsWatching;
  final int totalDetours;
  final int completedDetours;

  const KitsuWatchProgress({
    required this.completedMain,
    required this.releasedMain,
    required this.totalMain,
    required this.watchedUnits,
    required this.totalUnits,
    this.hasUnknownUnits = false,
    this.upNext,
    this.upNextIsUpcoming = false,
    this.upNextIsWatching = false,
    this.totalDetours = 0,
    this.completedDetours = 0,
  });

  bool get isFullyCompleted => totalMain > 0 && completedMain == totalMain;
}

KitsuWatchProgress computeKitsuProgress(KitsuWatchOrder order, {required KitsuStatusOf statusOf, DateTime? now}) {
  final clock = now ?? order.referenceNow;
  var completed = 0, released = 0, watched = 0, total = 0;
  var unknown = false;
  KitsuRelationEntry? upNext;
  var upNextUpcoming = false, upNextWatching = false;
  for (final entry in order.mainStory) {
    final upcoming = entry.isUpcoming(clock);
    if (!upcoming) released++;
    final units = entry.unitCount ?? 0;
    if (units <= 0) {
      unknown = true;
    } else {
      total += units;
    }
    final status = statusOf(entry);
    if (status?.status == ListEntryStatus.completed) {
      completed++;
      watched += units > 0 ? units : (status?.progress ?? 0);
    } else {
      if (status != null) watched += units > 0 ? status.progress.clamp(0, units) : status.progress;
      if (upNext == null) {
        upNext = entry;
        upNextUpcoming = upcoming;
        upNextWatching = kitsuIsWatching(status);
      }
    }
  }
  final detours = order.detourEntries;
  return KitsuWatchProgress(
    completedMain: completed,
    releasedMain: released,
    totalMain: order.mainStory.length,
    watchedUnits: watched,
    totalUnits: total,
    hasUnknownUnits: unknown,
    upNext: upNext,
    upNextIsUpcoming: upNextUpcoming,
    upNextIsWatching: upNextWatching,
    totalDetours: detours.length,
    completedDetours: detours.where((d) => statusOf(d)?.status == ListEntryStatus.completed).length,
  );
}

/// The formats of the main story: series, films and web series; manga (manhwa, manhua) and
/// novels for a manga franchise. OVAs, specials, one-shots, doujinshi and music videos are
/// detours.
const Set<String> _mainFormats = {'TV', 'MOVIE', 'ONA', 'MANGA', 'MANHWA', 'MANHUA', 'NOVEL', 'OEL'};

int _formatPriority(String format) => switch (format) {
      'TV' || 'MANGA' || 'MANHWA' || 'MANHUA' => 0,
      'NOVEL' || 'OEL' => 1,
      'MOVIE' => 2,
      'ONA' => 3,
      'OVA' => 4,
      'SPECIAL' || 'ONESHOT' => 5,
      'MUSIC' => 6,
      _ => 7,
    };

int _relationRank(String? type) => switch (type) {
      'prequel' => 0,
      'sequel' => 1,
      'parent_story' || 'full_story' => 2,
      'side_story' => 3,
      'alternative_setting' || 'alternative_version' => 4,
      'spin_off' => 5,
      'summary' => 6,
      'source' || 'adaptation' => 7,
      'character' => 8,
      _ => 10,
    };

/// The detour word a non-main entry is shown with.
String _detourRelation(String raw) => switch (raw) {
      'side_story' || 'spin_off' || 'summary' || 'character' || 'source' || 'adaptation' => raw,
      'alternative_setting' || 'alternative_version' => 'alternative',
      _ => 'other',
    };

/// Sorts [nodes] and [edges] into a [KitsuWatchOrder]: the sequel / prequel chain around
/// [rootId] (TV, movies, ONA; manga and novels; OVA only when there is nothing else) in release
/// order, every other title as a detour placed by its release date, and the "coming up" divider
/// before what has not aired yet: the ordering of `buildRelationsTimeline`, on Kitsu's words.
///
/// With [adaptations] (the titles of the other media type, never walked: the source manga of
/// an anime, the adaptations of a manga), every title is listed in release order with the
/// relation it has to the walked franchise (`source`, `adaptation`…).
KitsuWatchOrder buildKitsuWatchOrder({
  required Map<int, KitsuRelationEntry> nodes,
  required List<KitsuRelationEdge> edges,
  required int rootId,
  required KitsuRelationKind kind,
  bool adaptations = false,
  DateTime? now,
}) =>
    adaptations
        ? _flat(nodes: nodes, edges: edges, rootId: rootId, kind: kind, now: now ?? DateTime.now())
        : _build(nodes: nodes, edges: edges, rootId: rootId, kind: kind, now: now ?? DateTime.now());

/// The titles of the other media type, in release order, each with the relation it has to a
/// walked title.
KitsuWatchOrder _flat({
  required Map<int, KitsuRelationEntry> nodes,
  required List<KitsuRelationEdge> edges,
  required int rootId,
  required KitsuRelationKind kind,
  required DateTime now,
}) {
  final relation = <int, String>{};
  for (final e in edges) {
    if (!nodes.containsKey(e.toId) || nodes.containsKey(e.fromId)) continue;
    final current = relation[e.toId];
    if (current == null || _relationRank(e.relationType) < _relationRank(current)) {
      relation[e.toId] = e.relationType;
    }
  }
  final sorted = nodes.values.toList()
    ..sort((a, b) {
      final dc = a.date.compareTo(b.date);
      if (dc != 0) return dc;
      final fc = _formatPriority(a.format).compareTo(_formatPriority(b.format));
      return fc != 0 ? fc : a.id.compareTo(b.id);
    });
  final main = [
    for (final n in sorted) n.copyWith(relationType: relation[n.id] ?? 'other', isMainStory: true),
  ];
  final released = <KitsuTimelineItem>[];
  final upcoming = <KitsuTimelineItem>[];
  int? first, last;
  for (var i = 0; i < main.length; i++) {
    final up = main[i].isUpcoming(now);
    (up ? upcoming : released).add(KitsuTimelineMain(entry: main[i], mainIndex: i, upcoming: up));
    final y = main[i].date.year;
    if (y != null && y > 0) {
      if (first == null || y < first) first = y;
      if (last == null || y > last) last = y;
    }
  }
  return KitsuWatchOrder(
    kind: kind,
    rootId: rootId,
    allEntries: List.unmodifiable(main),
    mainStory: List.unmodifiable(main),
    items: List.unmodifiable([
      ...released,
      if (upcoming.isNotEmpty) KitsuTimelineToday(now),
      ...upcoming,
    ]),
    firstYear: first,
    lastYear: last,
    referenceNow: now,
    adaptations: true,
  );
}

KitsuWatchOrder _build({
  required Map<int, KitsuRelationEntry> nodes,
  required List<KitsuRelationEdge> edges,
  required int rootId,
  required KitsuRelationKind kind,
  required DateTime now,
}) {
  if (nodes.isEmpty) {
    return KitsuWatchOrder(kind: kind, rootId: rootId, allEntries: const [], mainStory: const [], items: const [], referenceNow: now);
  }

  // 1. Sequel adjacency (directed and undirected) and parents.
  final sequelNext = <int, Set<int>>{};
  final chain = <int, Set<int>>{};
  final parentOf = <int, Set<int>>{};
  final edgesFrom = <int, List<KitsuRelationEdge>>{};
  for (final e in edges) {
    if (!nodes.containsKey(e.fromId) || !nodes.containsKey(e.toId) || e.fromId == e.toId) continue;
    edgesFrom.putIfAbsent(e.fromId, () => []).add(e);
    switch (e.relationType) {
      case 'sequel':
        sequelNext.putIfAbsent(e.fromId, () => {}).add(e.toId);
        chain.putIfAbsent(e.fromId, () => {}).add(e.toId);
        chain.putIfAbsent(e.toId, () => {}).add(e.fromId);
      case 'prequel':
        sequelNext.putIfAbsent(e.toId, () => {}).add(e.fromId);
        chain.putIfAbsent(e.fromId, () => {}).add(e.toId);
        chain.putIfAbsent(e.toId, () => {}).add(e.fromId);
      case 'parent_story' || 'full_story':
        parentOf.putIfAbsent(e.fromId, () => {}).add(e.toId);
    }
  }

  int compareByDate(KitsuRelationEntry a, KitsuRelationEntry b) {
    final dc = a.date.compareTo(b.date);
    if (dc != 0) return dc;
    final fc = _formatPriority(a.format).compareTo(_formatPriority(b.format));
    return fc != 0 ? fc : a.id.compareTo(b.id);
  }

  // 2. Anchor: the opened title, or its parent when it is a side story outside any chain.
  var anchor = nodes.containsKey(rootId) ? rootId : nodes.keys.first;
  if ((chain[anchor]?.isEmpty ?? true) && (parentOf[anchor]?.isNotEmpty ?? false)) {
    final parents = parentOf[anchor]!.toList()..sort((a, b) => compareByDate(nodes[a]!, nodes[b]!));
    anchor = parents.first;
  }

  final mainIds = <int>{};
  void collect(int start) {
    final queue = [start];
    final seen = {start};
    for (var head = 0; head < queue.length; head++) {
      final cur = queue[head];
      if (_mainFormats.contains(nodes[cur]!.format)) mainIds.add(cur);
      for (final nb in chain[cur] ?? const <int>{}) {
        if (seen.add(nb)) queue.add(nb);
      }
    }
    if (mainIds.isEmpty) mainIds.addAll(seen); // an OVA-only franchise
  }

  collect(anchor);
  if (mainIds.length <= 1) {
    final mains = nodes.values.where((n) => _mainFormats.contains(n.format)).toList()..sort(compareByDate);
    if (mains.isNotEmpty && (chain[mains.first.id]?.isNotEmpty ?? false)) {
      mainIds.clear();
      collect(mains.first.id);
    }
  }

  // 3. Main story: topological where it agrees with release order, else release order.
  final mainStory = _sortMain(mainIds, nodes, sequelNext, compareByDate);
  final mainIndex = {for (var i = 0; i < mainStory.length; i++) mainStory[i].id: i};

  // 4. Detours: relation word and parent from a BFS out of the main story.
  final detourRelation = <int, String>{};
  final detourParent = <int, int>{};
  final queue = [for (final e in mainStory) e.id];
  final visited = {...mainIds};
  for (var head = 0; head < queue.length; head++) {
    final cur = queue[head];
    final curIdx = mainIndex[cur] ?? detourParent[cur] ?? 0;
    for (final edge in edgesFrom[cur] ?? const <KitsuRelationEdge>[]) {
      if (visited.add(edge.toId)) {
        detourRelation[edge.toId] = _detourRelation(edge.relationType);
        detourParent[edge.toId] = curIdx;
        queue.add(edge.toId);
      }
    }
  }
  for (final id in nodes.keys) {
    if (mainIds.contains(id) || detourRelation.containsKey(id)) continue;
    // Only reached through an edge pointing at the main story: read it backwards.
    final back = edges.where((e) => e.toId != id && e.fromId == id && nodes.containsKey(e.toId)).firstOrNull;
    detourRelation[id] = _detourRelation(switch (back?.relationType) {
      'parent_story' => 'side_story',
      'full_story' => 'summary',
      final r? => r,
      null => 'other',
    });
    detourParent[id] = mainStory.isEmpty ? 0 : mainStory.length - 1;
  }

  // 5. Slot of each detour between the main entries, by release date.
  final keys = <int>[];
  var firstUndated = mainStory.length;
  for (var i = 0; i < mainStory.length; i++) {
    if (!mainStory[i].date.hasYear) {
      firstUndated = i;
      break;
    }
    keys.add(mainStory[i].date.sortKey);
  }
  int slotFor(KitsuRelationEntry d, int parentIdx, {required bool upcoming}) {
    if (mainStory.isEmpty) return 0;
    if (!d.date.hasYear) return upcoming ? mainStory.length : (parentIdx + 1).clamp(0, mainStory.length);
    final key = d.date.sortKey;
    var lo = 0, hi = firstUndated;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (key < keys[mid]) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  final released = <int, List<KitsuRelationEntry>>{};
  final upcomingBySlot = <int, List<KitsuRelationEntry>>{};
  for (final entry in nodes.values) {
    if (mainIds.contains(entry.id)) continue;
    final tagged = entry.copyWith(relationType: detourRelation[entry.id] ?? 'other', isMainStory: false);
    final up = tagged.isUpcoming(now);
    final slot = slotFor(tagged, detourParent[entry.id] ?? 0, upcoming: up);
    (up ? upcomingBySlot : released).putIfAbsent(slot, () => []).add(tagged);
  }

  int compareDetours(KitsuRelationEntry a, KitsuRelationEntry b) {
    final dc = a.date.compareTo(b.date);
    if (dc != 0) return dc;
    final rc = _relationRank(a.relationType).compareTo(_relationRank(b.relationType));
    return rc != 0 ? rc : a.id.compareTo(b.id);
  }

  // 6. Main entries, detour groups and the divider.
  final releasedItems = <KitsuTimelineItem>[];
  final upcomingItems = <KitsuTimelineItem>[];
  void addGroup(int slot, Map<int, List<KitsuRelationEntry>> from, List<KitsuTimelineItem> to, bool up) {
    final list = from[slot];
    if (list == null || list.isEmpty) return;
    list.sort(compareDetours);
    to.add(KitsuTimelineDetour(KitsuDetourGroup(
      id: 'detour-${up ? 'up' : 'rel'}-$slot',
      entries: List.unmodifiable(list),
      upcoming: up,
    )));
  }

  for (var i = 0; i <= mainStory.length; i++) {
    addGroup(i, released, releasedItems, false);
    addGroup(i, upcomingBySlot, upcomingItems, true);
    if (i < mainStory.length) {
      final up = mainStory[i].isUpcoming(now);
      (up ? upcomingItems : releasedItems).add(KitsuTimelineMain(entry: mainStory[i], mainIndex: i, upcoming: up));
    }
  }
  final items = <KitsuTimelineItem>[
    ...releasedItems,
    if (upcomingItems.isNotEmpty) KitsuTimelineToday(now),
    ...upcomingItems,
  ];

  final all = <KitsuRelationEntry>[];
  int? first, last;
  void record(KitsuRelationEntry e) {
    all.add(e);
    final y = e.date.year;
    if (y != null && y > 0) {
      if (first == null || y < first!) first = y;
      if (last == null || y > last!) last = y;
    }
  }

  for (final it in items) {
    if (it is KitsuTimelineMain) record(it.entry);
    if (it is KitsuTimelineDetour) it.group.entries.forEach(record);
  }

  return KitsuWatchOrder(
    kind: kind,
    rootId: rootId,
    allEntries: List.unmodifiable(all),
    mainStory: List.unmodifiable(mainStory),
    items: List.unmodifiable(items),
    firstYear: first,
    lastYear: last,
    referenceNow: now,
  );
}

List<KitsuRelationEntry> _sortMain(
  Set<int> ids,
  Map<int, KitsuRelationEntry> nodes,
  Map<int, Set<int>> sequelNext,
  int Function(KitsuRelationEntry, KitsuRelationEntry) compare,
) {
  final inDegree = {for (final id in ids) id: 0};
  final adj = {for (final id in ids) id: <int>{}};
  for (final u in ids) {
    for (final v in sequelNext[u] ?? const <int>{}) {
      if (!ids.contains(v) || u == v) continue;
      final a = nodes[u]!.date, b = nodes[v]!.date;
      // An in-universe prequel released later keeps its release place.
      final agrees = !a.hasYear || !b.hasYear || a.compareTo(b) <= 0;
      if (agrees && adj[u]!.add(v)) inDegree[v] = inDegree[v]! + 1;
    }
  }
  final ready = <int>[for (final e in inDegree.entries) if (e.value == 0) e.key];
  final placed = <int>{};
  final out = <int>[];
  int cmp(int a, int b) => compare(nodes[a]!, nodes[b]!);
  while (out.length < ids.length) {
    if (ready.isEmpty) {
      // A cycle: break it at the earliest title left.
      final rest = ids.where((id) => !placed.contains(id)).toList()..sort(cmp);
      if (rest.isEmpty) break;
      ready.add(rest.first);
    }
    ready.sort(cmp);
    final cur = ready.removeAt(0);
    if (!placed.add(cur)) continue;
    out.add(cur);
    for (final next in adj[cur]!) {
      if (placed.contains(next)) continue;
      final left = inDegree[next]! - 1;
      inDegree[next] = left;
      if (left <= 0) ready.add(next);
    }
  }
  return [for (final id in out) nodes[id]!.copyWith(isMainStory: true)];
}
