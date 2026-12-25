import 'package:flutter/foundation.dart';
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';

/// Fuzzy release date returned by AniList (`startDate { year month day }`).
@immutable
class RelationDate implements Comparable<RelationDate> {
  final int? year;
  final int? month;
  final int? day;

  const RelationDate({this.year, this.month, this.day});

  factory RelationDate.fromJson(Object? raw) {
    if (raw is! Map) return const RelationDate();
    return RelationDate(
      year: raw['year'] is int ? raw['year'] as int : null,
      month: raw['month'] is int ? raw['month'] as int : null,
      day: raw['day'] is int ? raw['day'] as int : null,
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

  /// Comparable integer key; unknown years sort last (`99999999`).
  int get sortKey {
    final y = year;
    if (y == null || y <= 0) return 99999999;
    final m = (month != null && month! > 0) ? month! : 13;
    final d = (day != null && day! > 0) ? day! : 32;
    return y * 10000 + m * 100 + d;
  }

  @override
  int compareTo(RelationDate other) => sortKey.compareTo(other.sortKey);

  @override
  bool operator ==(Object other) =>
      other is RelationDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);
}

/// One anime or manga entry in an AniList-sourced franchise relation graph.
@immutable
class RelationEntry {
  final int anilistId;
  final int? malId;

  /// `'anime'` or `'manga'`.
  final String category;
  final String title;

  /// AniList MediaFormat (`TV`, `MOVIE`, `OVA`, `ONA`, `SPECIAL`, `TV_SHORT`,
  /// `MUSIC`, `MANGA`, `NOVEL`, `ONE_SHOT`).
  final String format;
  final int? episodes;
  final int? chapters;
  final int? volumes;

  /// AniList MediaStatus (`FINISHED`, `RELEASING`, `NOT_YET_RELEASED`,
  /// `CANCELLED`, `HIATUS`).
  final String status;
  final RelationDate startDate;
  final String? coverUrl;

  /// Canonical relation type connecting this detour to the main story (null for
  /// main-story entries).
  final String? relationType;
  final bool isMainStory;

  const RelationEntry({
    required this.anilistId,
    this.malId,
    required this.category,
    required this.title,
    required this.format,
    this.episodes,
    this.chapters,
    this.volumes,
    required this.status,
    required this.startDate,
    this.coverUrl,
    this.relationType,
    this.isMainStory = false,
  });

  bool get isAnime => category == 'anime';

  int? get unitCount => isAnime ? episodes : chapters;

  bool isUpcoming(DateTime now) {
    if (status == 'NOT_YET_RELEASED') return true;
    if (startDate.hasYear) return startDate.isAfter(now);
    return status != 'FINISHED' && status != 'RELEASING';
  }

  String get displayFormat => switch (format.toUpperCase()) {
        'TV' => 'TV',
        'TV_SHORT' => 'TV Short',
        'MOVIE' => 'Movie',
        'OVA' => 'OVA',
        'ONA' => 'ONA',
        'SPECIAL' => 'Special',
        'MUSIC' => 'Music',
        'MANGA' => 'Manga',
        'NOVEL' => 'Novel',
        'ONE_SHOT' => 'One-shot',
        final other => other.isEmpty ? '' : other,
      };

  RelationEntry copyWith({
    int? malId,
    int? episodes,
    int? chapters,
    String? relationType,
    bool? isMainStory,
  }) =>
      RelationEntry(
        anilistId: anilistId,
        malId: malId ?? this.malId,
        category: category,
        title: title,
        format: format,
        episodes: episodes ?? this.episodes,
        chapters: chapters ?? this.chapters,
        volumes: volumes,
        status: status,
        startDate: startDate,
        coverUrl: coverUrl,
        relationType: relationType ?? this.relationType,
        isMainStory: isMainStory ?? this.isMainStory,
      );
}

/// Directed relation edge between two AniList media nodes.
@immutable
class RelationEdge {
  final int fromId;
  final int toId;
  final String relationType;

  const RelationEdge({
    required this.fromId,
    required this.toId,
    required this.relationType,
  });
}

/// Collapsible group of non-main entries (side stories, spin-offs, OVAs,
/// recaps, alternatives) occurring in one chronological interval of the timeline.
@immutable
class DetourGroup {
  final String id;
  final List<RelationEntry> entries;
  final bool upcoming;

  const DetourGroup({
    required this.id,
    required this.entries,
    this.upcoming = false,
  });
}

/// One ordered item on the vertical Relations Timeline: either a main-story
/// entry, a collapsible detour group, or the `Today · MMM yyyy` divider.
sealed class TimelineItem {
  const TimelineItem();
}

class TimelineMainItem extends TimelineItem {
  final RelationEntry entry;
  final int mainIndex; // 0-based index in mainStory
  final bool upcoming;

  const TimelineMainItem({
    required this.entry,
    required this.mainIndex,
    required this.upcoming,
  });
}

class TimelineDetourItem extends TimelineItem {
  final DetourGroup group;

  const TimelineDetourItem(this.group);
}

class TimelineTodayDivider extends TimelineItem {
  final DateTime now;

  const TimelineTodayDivider(this.now);
}

/// Complete sorted relations timeline for one franchise.
@immutable
class RelationsTimeline {
  final String category;
  final int rootAnilistId;
  final int? rootMalId;
  final String franchiseTitle;
  final List<RelationEntry> allEntries;
  final List<RelationEntry> mainStory;
  final List<TimelineItem> items;
  final int? firstYear;
  final int? lastYear;

  const RelationsTimeline({
    required this.category,
    required this.rootAnilistId,
    this.rootMalId,
    required this.franchiseTitle,
    required this.allEntries,
    required this.mainStory,
    required this.items,
    this.firstYear,
    this.lastYear,
  });

  int get totalCount => allEntries.length;

  /// Finds an entry by MAL id (or AniList id fallback).
  RelationEntry? entryForMalId(int malId) {
    for (final e in allEntries) {
      if (e.malId == malId) return e;
    }
    return null;
  }

  /// 0-based index of [malId] inside [mainStory], or -1 when it is a detour.
  int mainIndexOfMalId(int malId) {
    for (var i = 0; i < mainStory.length; i++) {
      if (mainStory[i].malId == malId) return i;
    }
    return -1;
  }

  /// First unwatched main-route entry in release/watch order (excluding
  /// [currentMalId] so the summary card never duplicates the "NOW" title).
  /// Returns `null` when every main-route entry is completed.
  RelationEntry? upNextMainFor(
    int currentMalId, {
    required CachedListStatus? Function(int malId) statusOf,
  }) {
    for (final entry in mainStory) {
      if (entry.malId == currentMalId) continue;
      final malId = entry.malId;
      final status = malId != null ? statusOf(malId) : null;
      if (status?.status != 'completed') {
        return entry;
      }
    }
    return null;
  }

  /// Next entry in watch order after [malId] (prefers the next main story entry
  /// when viewing a main entry, or the next chronological timeline entry).
  RelationEntry? nextAfterMalId(int malId) {
    final mainIdx = mainIndexOfMalId(malId);
    if (mainIdx >= 0) {
      // Check if there is an immediate detour group right after this main entry
      // or jump to the next main story entry.
      if (mainIdx + 1 < mainStory.length) {
        return mainStory[mainIdx + 1];
      }
      // After the last main entry, surface the first trailing detour if any.
      final itemIdx = items.indexWhere(
        (it) => it is TimelineMainItem && it.mainIndex == mainIdx,
      );
      if (itemIdx >= 0) {
        for (var j = itemIdx + 1; j < items.length; j++) {
          final it = items[j];
          if (it is TimelineDetourItem && it.group.entries.isNotEmpty) {
            return it.group.entries.first;
          }
        }
      }
      return null;
    }
    // Viewing a detour: suggest the first main story entry that comes after it.
    var seenCurrent = false;
    for (final it in items) {
      if (it is TimelineDetourItem) {
        for (var i = 0; i < it.group.entries.length; i++) {
          if (it.group.entries[i].malId == malId) {
            seenCurrent = true;
            if (i + 1 < it.group.entries.length) {
              return it.group.entries[i + 1];
            }
          }
        }
      } else if (seenCurrent && it is TimelineMainItem) {
        return it.entry;
      }
    }
    return mainStory.isNotEmpty ? mainStory.first : null;
  }
}

/// Progress snapshot across a franchise's main-story entries for the top card.
@immutable
class RelationsProgress {
  final int completedMain;
  final int totalMain;
  final int watchedUnits;
  final int totalUnits;
  final RelationEntry? upNext;

  const RelationsProgress({
    required this.completedMain,
    required this.totalMain,
    required this.watchedUnits,
    required this.totalUnits,
    this.upNext,
  });
}

/// Computes user progress across [timeline.mainStory] using [statusOf].
RelationsProgress computeRelationsProgress(
  RelationsTimeline timeline, {
  required CachedListStatus? Function(int malId) statusOf,
}) {
  var completedMain = 0;
  var watchedUnits = 0;
  var totalUnits = 0;
  RelationEntry? upNext;

  for (final entry in timeline.mainStory) {
    final units = entry.unitCount ?? 0;
    totalUnits += units;
    final malId = entry.malId;
    final status = malId != null ? statusOf(malId) : null;
    final isCompleted = status?.status == 'completed';
    if (isCompleted) {
      completedMain++;
      watchedUnits += units > 0 ? units : (status?.progress ?? 0);
    } else {
      if (status != null) {
        watchedUnits += units > 0
            ? status.progress.clamp(0, units)
            : status.progress;
      }
      upNext ??= entry;
    }
  }

  return RelationsProgress(
    completedMain: completedMain,
    totalMain: timeline.mainStory.length,
    watchedUnits: watchedUnits,
    totalUnits: totalUnits,
    upNext: upNext,
  );
}

const Set<String> _animeMainFormats = {'TV', 'MOVIE', 'ONA', 'TV_SHORT', 'SPECIAL'};
const Set<String> _mangaMainFormats = {'MANGA', 'NOVEL', 'ONE_SHOT'};

int _formatPriority(String format, {required bool isAnime}) {
  final f = format.toUpperCase();
  if (isAnime) {
    return switch (f) {
      'TV' => 0,
      'MOVIE' => 1,
      'ONA' => 2,
      'TV_SHORT' => 3,
      'OVA' => 4,
      'SPECIAL' => 5,
      'MUSIC' => 6,
      _ => 7,
    };
  }
  return switch (f) {
    'MANGA' => 0,
    'NOVEL' => 1,
    'ONE_SHOT' => 2,
    _ => 3,
  };
}

int _relationSortRank(String? type) => switch (type?.toUpperCase()) {
      'PREQUEL' => 0,
      'SEQUEL' => 1,
      'PARENT' => 2,
      'SIDE_STORY' => 3,
      'ALTERNATIVE' => 4,
      'SPIN_OFF' => 5,
      'SUMMARY' => 6,
      'COMPILATION' => 7,
      'CHARACTER' => 8,
      'CONTAINS' => 9,
      _ => 10,
    };

/// Sorts [nodes] and [edges] into a structured [RelationsTimeline] with a
/// chronological main-story spine, collapsible inter-season detour groups, and
/// a `Today` divider before upcoming releases.
RelationsTimeline buildRelationsTimeline({
  required Map<int, RelationEntry> nodes,
  required List<RelationEdge> edges,
  required int rootAnilistId,
  required String category,
  DateTime? now,
}) {
  final clockNow = now ?? DateTime.now();
  final isAnime = category == 'anime';
  final mainFormats = isAnime ? _animeMainFormats : _mangaMainFormats;

  if (nodes.isEmpty) {
    return RelationsTimeline(
      category: category,
      rootAnilistId: rootAnilistId,
      franchiseTitle: '',
      allEntries: const [],
      mainStory: const [],
      items: const [],
    );
  }

  // Exclude MUSIC entries from the watch-order timeline (unless the root itself
  // is the only node).
  final filteredNodes = <int, RelationEntry>{
    for (final e in nodes.entries)
      if (e.value.format.toUpperCase() != 'MUSIC' || nodes.length == 1)
        e.key: e.value,
  };
  final baseNodes = filteredNodes.isNotEmpty ? filteredNodes : nodes;

  // 0. Merge AniList-split parts that correspond to a single MAL entry (e.g.
  //    AoT Final Season Kanketsu-hen Zenpen [malId: 51535, 1 ep] + Kouhen
  //    [malId: null, 1 ep] -> one 2-ep entry linked to MAL 51535) as well as
  //    duplicate non-null malIds so progress counts and tap targets match MAL.
  final merged = _mergeAniListSplits(
    nodes: baseNodes,
    edges: edges,
    rootAnilistId: rootAnilistId,
  );
  final activeNodes = merged.nodes;
  final activeEdges = merged.edges;
  final effectiveRootId = merged.rootAnilistId;

  // 1. Build directed PREQUEL -> SEQUEL adjacency (and undirected chain map).
  final sequelNext = <int, Set<int>>{};
  final sequelUndirected = <int, Set<int>>{};
  final parentOf = <int, Set<int>>{};
  final allEdgesFrom = <int, List<RelationEdge>>{};

  for (final e in activeEdges) {
    if (!activeNodes.containsKey(e.fromId) || !activeNodes.containsKey(e.toId)) {
      continue;
    }
    allEdgesFrom.putIfAbsent(e.fromId, () => []).add(e);
    final t = e.relationType.toUpperCase();
    if (t == 'SEQUEL') {
      sequelNext.putIfAbsent(e.fromId, () => {}).add(e.toId);
      sequelUndirected.putIfAbsent(e.fromId, () => {}).add(e.toId);
      sequelUndirected.putIfAbsent(e.toId, () => {}).add(e.fromId);
    } else if (t == 'PREQUEL') {
      sequelNext.putIfAbsent(e.toId, () => {}).add(e.fromId);
      sequelUndirected.putIfAbsent(e.fromId, () => {}).add(e.toId);
      sequelUndirected.putIfAbsent(e.toId, () => {}).add(e.fromId);
    } else if (t == 'PARENT') {
      parentOf.putIfAbsent(e.fromId, () => {}).add(e.toId);
    }
  }

  // 2. Pick the anchor for the main story spine.
  int anchor = activeNodes.containsKey(effectiveRootId)
      ? effectiveRootId
      : activeNodes.keys.first;
  if ((sequelUndirected[anchor]?.isEmpty ?? true) &&
      (parentOf[anchor]?.isNotEmpty ?? false)) {
    // Current title is a side story/spin-off pointing at a parent main title.
    final candidates = parentOf[anchor]!.toList()
      ..sort((a, b) =>
          activeNodes[a]!.startDate.compareTo(activeNodes[b]!.startDate));
    anchor = candidates.first;
  }

  // Collect connected component of PREQUEL/SEQUEL around anchor. Keep only
  // main broadcast/theatrical formats (excludes OVA prequels like Kuinaki
  // Sentaku when the franchise has a TV/Movie/ONA spine).
  final mainIdSet = <int>{};
  void collectSequelComponent(int start) {
    final queue = <int>[start];
    final visited = <int>{start};
    while (queue.isNotEmpty) {
      final cur = queue.removeAt(0);
      final node = activeNodes[cur]!;
      final fmt = node.format.toUpperCase();
      if (mainFormats.contains(fmt)) {
        mainIdSet.add(cur);
      }
      for (final nb in sequelUndirected[cur] ?? const <int>{}) {
        if (visited.add(nb)) {
          queue.add(nb);
        }
      }
    }
    // Fallback for OVA-only franchises with no TV/Movie/ONA entries.
    if (mainIdSet.isEmpty) {
      mainIdSet.addAll(visited);
    }
  }

  collectSequelComponent(anchor);

  // If the anchor itself was a non-main format with no sequels, still keep the
  // earliest main-format node(s) connected via PREQUEL/SEQUEL if any exist.
  if (mainIdSet.length <= 1) {
    final mainNodes = activeNodes.values
        .where((n) => mainFormats.contains(n.format.toUpperCase()))
        .toList()
      ..sort((a, b) {
        final dc = a.startDate.compareTo(b.startDate);
        if (dc != 0) return dc;
        return _formatPriority(a.format, isAnime: isAnime)
            .compareTo(_formatPriority(b.format, isAnime: isAnime));
      });
    if (mainNodes.isNotEmpty &&
        (sequelUndirected[mainNodes.first.anilistId]?.isNotEmpty ?? false)) {
      mainIdSet.clear();
      collectSequelComponent(mainNodes.first.anilistId);
    }
  }

  // 3. Topologically + chronologically sort main story entries.
  final mainStory = _sortMainStory(
    mainIds: mainIdSet,
    nodes: activeNodes,
    sequelNext: sequelNext,
    isAnime: isAnime,
  );
  final mainIndexById = <int, int>{
    for (var i = 0; i < mainStory.length; i++) mainStory[i].anilistId: i,
  };

  // 4. Classify every non-main entry as a detour with its relation label &
  //    parent anchor via BFS from mainStory.
  final detourRelation = <int, String>{};
  final detourParentMainIdx = <int, int>{};
  final bfsQueue = <int>[...mainStory.map((e) => e.anilistId)];
  final bfsVisited = <int>{...mainIdSet};

  while (bfsQueue.isNotEmpty) {
    final cur = bfsQueue.removeAt(0);
    final curMainIdx = mainIndexById[cur] ?? detourParentMainIdx[cur] ?? 0;
    for (final edge in allEdgesFrom[cur] ?? const <RelationEdge>[]) {
      final target = edge.toId;
      if (bfsVisited.contains(target)) continue;
      bfsVisited.add(target);
      detourRelation[target] = _normalizeDetourRelation(edge.relationType);
      detourParentMainIdx[target] = curMainIdx;
      bfsQueue.add(target);
    }
  }

  // Fallback for any node reachable only by reverse edge direction.
  for (final id in activeNodes.keys) {
    if (mainIdSet.contains(id) || detourRelation.containsKey(id)) continue;
    detourRelation[id] = 'OTHER';
    detourParentMainIdx[id] = mainStory.isEmpty ? 0 : mainStory.length - 1;
  }

  // 5. Assign each detour to an inter-season slot (0..mainStory.length),
  //    split into released vs upcoming buckets so the `Today` divider is exact.
  final releasedDetoursBySlot = <int, List<RelationEntry>>{};
  final upcomingDetoursBySlot = <int, List<RelationEntry>>{};

  int chronologicalSlotFor(RelationEntry detour, int fallbackParentIdx) {
    if (mainStory.isEmpty) return 0;
    if (!detour.startDate.hasYear) {
      return detour.isUpcoming(clockNow)
          ? mainStory.length
          : (fallbackParentIdx + 1).clamp(0, mainStory.length);
    }
    for (var i = 0; i < mainStory.length; i++) {
      final m = mainStory[i];
      if (!m.startDate.hasYear) return i;
      if (detour.startDate.compareTo(m.startDate) < 0) {
        return i;
      }
    }
    return mainStory.length;
  }

  for (final entry in activeNodes.values) {
    if (mainIdSet.contains(entry.anilistId)) continue;
    final rel = detourRelation[entry.anilistId] ?? 'OTHER';
    final tagged = entry.copyWith(relationType: rel, isMainStory: false);
    final slot = chronologicalSlotFor(
      tagged,
      detourParentMainIdx[entry.anilistId] ?? 0,
    );
    if (tagged.isUpcoming(clockNow)) {
      upcomingDetoursBySlot.putIfAbsent(slot, () => []).add(tagged);
    } else {
      releasedDetoursBySlot.putIfAbsent(slot, () => []).add(tagged);
    }
  }

  int compareDetours(RelationEntry a, RelationEntry b) {
    final dc = a.startDate.compareTo(b.startDate);
    if (dc != 0) return dc;
    final rc = _relationSortRank(a.relationType)
        .compareTo(_relationSortRank(b.relationType));
    if (rc != 0) return rc;
    return a.anilistId.compareTo(b.anilistId);
  }

  // 6. Interleave main entries, collapsible detour groups, and the `Today` divider.
  final releasedItems = <TimelineItem>[];
  final upcomingItems = <TimelineItem>[];

  void addDetours(
    int slot,
    Map<int, List<RelationEntry>> source,
    List<TimelineItem> dest, {
    required bool upcoming,
  }) {
    final list = source[slot];
    if (list == null || list.isEmpty) return;
    list.sort(compareDetours);
    dest.add(
      TimelineDetourItem(
        DetourGroup(
          id: 'detour-${upcoming ? 'up' : 'rel'}-$slot',
          entries: List<RelationEntry>.unmodifiable(list),
          upcoming: upcoming,
        ),
      ),
    );
  }

  for (var i = 0; i <= mainStory.length; i++) {
    addDetours(i, releasedDetoursBySlot, releasedItems, upcoming: false);
    addDetours(i, upcomingDetoursBySlot, upcomingItems, upcoming: true);
    if (i < mainStory.length) {
      final entry = mainStory[i];
      final up = entry.isUpcoming(clockNow);
      final item = TimelineMainItem(entry: entry, mainIndex: i, upcoming: up);
      if (up) {
        upcomingItems.add(item);
      } else {
        releasedItems.add(item);
      }
    }
  }

  final items = <TimelineItem>[
    ...releasedItems,
    if (upcomingItems.isNotEmpty) TimelineTodayDivider(clockNow),
    ...upcomingItems,
  ];

  final allOrdered = <RelationEntry>[
    for (final it in items)
      if (it is TimelineMainItem)
        it.entry
      else if (it is TimelineDetourItem)
        ...it.group.entries,
  ];

  int? firstYear;
  int? lastYear;
  for (final e in allOrdered) {
    final y = e.startDate.year;
    if (y == null || y <= 0) continue;
    if (firstYear == null || y < firstYear) firstYear = y;
    if (lastYear == null || y > lastYear) lastYear = y;
  }

  final rootNode = activeNodes[effectiveRootId];
  final franchiseTitle = mainStory.isNotEmpty
      ? mainStory.first.title
      : (rootNode?.title ?? allOrdered.first.title);

  return RelationsTimeline(
    category: category,
    rootAnilistId: effectiveRootId,
    rootMalId: rootNode?.malId,
    franchiseTitle: franchiseTitle,
    allEntries: List<RelationEntry>.unmodifiable(allOrdered),
    mainStory: List<RelationEntry>.unmodifiable(mainStory),
    items: List<TimelineItem>.unmodifiable(items),
    firstYear: firstYear,
    lastYear: lastYear,
  );
}

String _normalizeDetourRelation(String raw) {
  final upper = raw.toUpperCase();
  return switch (upper) {
    'SIDE_STORY' => 'SIDE_STORY',
    'SPIN_OFF' => 'SPIN_OFF',
    'ALTERNATIVE' => 'ALTERNATIVE',
    'SUMMARY' => 'SUMMARY',
    'COMPILATION' => 'COMPILATION',
    'CHARACTER' => 'CHARACTER',
    _ => 'OTHER',
  };
}

List<RelationEntry> _sortMainStory({
  required Set<int> mainIds,
  required Map<int, RelationEntry> nodes,
  required Map<int, Set<int>> sequelNext,
  required bool isAnime,
}) {
  final inDegree = <int, int>{for (final id in mainIds) id: 0};
  final adj = <int, Set<int>>{for (final id in mainIds) id: <int>{}};

  for (final u in mainIds) {
    final nu = nodes[u]!;
    for (final v in sequelNext[u] ?? const <int>{}) {
      if (!mainIds.contains(v) || u == v) continue;
      final nv = nodes[v]!;
      // Only enforce topological order when it agrees with release order (or
      // when either entry has an unknown date like TBA). In-universe prequels
      // released later (e.g. Fate/Zero 2011 -> Fate/stay night 2006) stay in
      // chronological release order instead of jumping years backwards.
      final respectsReleaseOrder = !nu.startDate.hasYear ||
          !nv.startDate.hasYear ||
          nu.startDate.compareTo(nv.startDate) <= 0;
      if (respectsReleaseOrder && adj[u]!.add(v)) {
        inDegree[v] = (inDegree[v] ?? 0) + 1;
      }
    }
  }

  int compareIds(int a, int b) {
    final na = nodes[a]!;
    final nb = nodes[b]!;
    final dc = na.startDate.compareTo(nb.startDate);
    if (dc != 0) return dc;
    final fc = _formatPriority(na.format, isAnime: isAnime)
        .compareTo(_formatPriority(nb.format, isAnime: isAnime));
    if (fc != 0) return fc;
    return a.compareTo(b);
  }

  final ready = [
    for (final entry in inDegree.entries)
      if (entry.value == 0) entry.key,
  ]..sort(compareIds);

  final orderedIds = <int>[];
  final placed = <int>{};

  while (orderedIds.length < mainIds.length) {
    if (ready.isEmpty) {
      // Break any cycle deterministically by earliest start date.
      final remaining = mainIds.where((id) => !placed.contains(id)).toList()
        ..sort(compareIds);
      ready.add(remaining.first);
    }
    final cur = ready.removeAt(0);
    if (!placed.add(cur)) continue;
    orderedIds.add(cur);
    for (final next in adj[cur] ?? const <int>{}) {
      if (placed.contains(next)) continue;
      inDegree[next] = (inDegree[next] ?? 1) - 1;
      if (inDegree[next]! <= 0) {
        ready.add(next);
        ready.sort(compareIds);
      }
    }
  }

  return [
    for (final id in orderedIds)
      nodes[id]!.copyWith(isMainStory: true),
  ];
}

String _normalizeTitleForStem(String title) => title
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// True when two titles clearly belong to parts of the same split MAL entry
/// (e.g. `Shingeki no Kyojin: The Final Season - Kanketsu-hen` and
/// `Shingeki no Kyojin: The Final Season - Kanketsu-hen (Kouhen)`).
bool _sharesTitleStem(String a, String b) {
  final na = _normalizeTitleForStem(a);
  final nb = _normalizeTitleForStem(b);
  if (na.isEmpty || nb.isEmpty) return false;
  if (na == nb) return true;
  final shorter = na.length <= nb.length ? na : nb;
  final longer = na.length <= nb.length ? nb : na;
  if (shorter.length >= 12 && longer.startsWith(shorter.substring(0, 12))) {
    return true;
  }
  final wordsA = na.split(' ');
  final wordsB = nb.split(' ');
  var common = 0;
  for (var i = 0; i < wordsA.length && i < wordsB.length; i++) {
    if (wordsA[i] == wordsB[i]) {
      common++;
    } else {
      break;
    }
  }
  return common >= 2 && common >= (wordsA.length <= wordsB.length ? wordsA.length : wordsB.length) - 2;
}

({
  Map<int, RelationEntry> nodes,
  List<RelationEdge> edges,
  int rootAnilistId,
}) _mergeAniListSplits({
  required Map<int, RelationEntry> nodes,
  required List<RelationEdge> edges,
  required int rootAnilistId,
}) {
  final working = Map<int, RelationEntry>.from(nodes);
  final alias = <int, int>{};

  int resolve(int id) {
    var cur = id;
    final seen = <int>{};
    while (alias.containsKey(cur) && seen.add(cur)) {
      cur = alias[cur]!;
    }
    return cur;
  }

  void mergeInto(int keepId, int dropId) {
    keepId = resolve(keepId);
    dropId = resolve(dropId);
    if (keepId == dropId) return;
    final keep = working[keepId];
    final drop = working[dropId];
    if (keep == null || drop == null) return;

    final mergedEps = (keep.episodes != null && drop.episodes != null)
        ? keep.episodes! + drop.episodes!
        : (keep.episodes ?? drop.episodes);
    final mergedCh = (keep.chapters != null && drop.chapters != null)
        ? keep.chapters! + drop.chapters!
        : (keep.chapters ?? drop.chapters);

    working[keepId] = keep.copyWith(
      malId: keep.malId ?? drop.malId,
      episodes: mergedEps,
      chapters: mergedCh,
    );
    working.remove(dropId);
    alias[dropId] = keepId;
  }

  // Pass 1: Merge duplicate identical non-null MAL ids (keep earliest release).
  final byMalId = <int, List<int>>{};
  for (final entry in working.values) {
    final m = entry.malId;
    if (m != null && m > 0) {
      byMalId.putIfAbsent(m, () => []).add(entry.anilistId);
    }
  }
  for (final ids in byMalId.values) {
    if (ids.length <= 1) continue;
    ids.sort((a, b) => working[a]!.startDate.compareTo(working[b]!.startDate));
    final keep = ids.first;
    for (var i = 1; i < ids.length; i++) {
      mergeInto(keep, ids[i]);
    }
  }

  // Pass 2: Merge AniList-split sequel parts whose malId is null into their
  // direct prequel (same format + shared title stem).
  var changed = true;
  while (changed) {
    changed = false;
    for (final e in edges) {
      final t = e.relationType.toUpperCase();
      if (t != 'SEQUEL' && t != 'PREQUEL') continue;
      final prevId = resolve(t == 'SEQUEL' ? e.fromId : e.toId);
      final nextId = resolve(t == 'SEQUEL' ? e.toId : e.fromId);
      if (prevId == nextId) continue;
      final prev = working[prevId];
      final next = working[nextId];
      if (prev == null || next == null) continue;
      if (prev.malId == null || next.malId != null) continue;
      if (prev.format.toUpperCase() != next.format.toUpperCase()) continue;
      if (!_sharesTitleStem(prev.title, next.title)) continue;
      mergeInto(prevId, nextId);
      changed = true;
      break;
    }
  }

  if (alias.isEmpty) {
    return (nodes: nodes, edges: edges, rootAnilistId: rootAnilistId);
  }

  final remappedEdges = <RelationEdge>[];
  final seenEdgeKeys = <String>{};
  for (final e in edges) {
    final f = resolve(e.fromId);
    final t = resolve(e.toId);
    if (f == t || !working.containsKey(f) || !working.containsKey(t)) continue;
    final key = '$f:$t:${e.relationType}';
    if (seenEdgeKeys.add(key)) {
      remappedEdges.add(RelationEdge(
        fromId: f,
        toId: t,
        relationType: e.relationType,
      ));
    }
  }

  return (
    nodes: working,
    edges: remappedEdges,
    rootAnilistId: resolve(rootAnilistId),
  );
}
