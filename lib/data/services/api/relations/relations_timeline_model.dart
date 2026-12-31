import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show TitleLang;
import 'package:mywatchlist/data/cache/list_cache/list_status_cache.dart';

/// Fuzzy release date (`year`, `month`, `day`) for a relation timeline entry.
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

/// One anime or manga entry in a franchise relation graph (populated by `MalRelationsService`).
@immutable
class RelationEntry {
  final int anilistId;
  final int? malId;

  /// `'anime'` or `'manga'`.
  final String category;
  final String title;
  final String? titleEnglish;
  final String? titleNative;

  /// Normalized media format (`TV`, `MOVIE`, `OVA`, `ONA`, `SPECIAL`, `TV_SHORT`,
  /// `MUSIC`, `MANGA`, `NOVEL`, `ONE_SHOT`).
  final String format;
  final int? episodes;
  final int? chapters;
  final int? volumes;

  /// Episode or movie runtime in minutes, when available.
  final int? duration;

  /// Release season (`WINTER`, `SPRING`, `SUMMER`, `FALL`), when available.
  final String? season;

  /// Community average score on a 0–100 scale, when available.
  final int? averageScore;

  /// Next scheduled episode number for currently airing anime.
  final int? nextAiringEpisode;

  /// Normalized release status (`FINISHED`, `RELEASING`, `NOT_YET_RELEASED`,
  /// `CANCELLED`, `HIATUS`).
  final String status;
  final RelationDate startDate;
  final String? coverUrl;

  /// Canonical relation type connecting this detour (or cross-media link) to
  /// the main story (null for main-story entries).
  final String? relationType;
  final bool isMainStory;

  const RelationEntry({
    required this.anilistId,
    this.malId,
    required this.category,
    required this.title,
    this.titleEnglish,
    this.titleNative,
    required this.format,
    this.episodes,
    this.chapters,
    this.volumes,
    this.duration,
    this.season,
    this.averageScore,
    this.nextAiringEpisode,
    required this.status,
    required this.startDate,
    this.coverUrl,
    this.relationType,
    this.isMainStory = false,
  });

  bool get isAnime => category == 'anime';

  bool get isReleasing => status.toUpperCase() == 'RELEASING';

  int? get unitCount => isAnime ? episodes : chapters;

  /// Resolves the best title for the user's preferred [TitleLang].
  String preferredTitle(TitleLang lang) {
    return switch (lang) {
      TitleLang.en =>
        (titleEnglish != null && titleEnglish!.trim().isNotEmpty)
            ? titleEnglish!.trim()
            : title,
      TitleLang.ja =>
        (titleNative != null && titleNative!.trim().isNotEmpty)
            ? titleNative!.trim()
            : title,
      TitleLang.ro => title,
    };
  }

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
    int? duration,
    String? relationType,
    bool? isMainStory,
  }) =>
      RelationEntry(
        anilistId: anilistId,
        malId: malId ?? this.malId,
        category: category,
        title: title,
        titleEnglish: titleEnglish,
        titleNative: titleNative,
        format: format,
        episodes: episodes ?? this.episodes,
        chapters: chapters ?? this.chapters,
        volumes: volumes,
        duration: duration ?? this.duration,
        season: season,
        averageScore: averageScore,
        nextAiringEpisode: nextAiringEpisode,
        status: status,
        startDate: startDate,
        coverUrl: coverUrl,
        relationType: relationType ?? this.relationType,
        isMainStory: isMainStory ?? this.isMainStory,
      );
}

/// Directed relation edge between two franchise media nodes.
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

  /// Direct cross-media links (e.g. source manga / light novels for an anime
  /// franchise, or anime adaptations for a manga franchise).
  final List<RelationEntry> crossMedia;
  final int? firstYear;
  final int? lastYear;

  /// Clock reference used when classifying upcoming releases.
  final DateTime? referenceNow;

  final Map<int, RelationEntry>? _entryByMalId;
  final Map<int, int>? _mainIndexByMalId;
  final List<DetourGroup>? _detourGroups;
  final List<RelationEntry>? _detourEntries;

  const RelationsTimeline({
    required this.category,
    required this.rootAnilistId,
    this.rootMalId,
    required this.franchiseTitle,
    required this.allEntries,
    required this.mainStory,
    required this.items,
    this.crossMedia = const [],
    this.firstYear,
    this.lastYear,
    this.referenceNow,
  })  : _entryByMalId = null,
        _mainIndexByMalId = null,
        _detourGroups = null,
        _detourEntries = null;

  const RelationsTimeline._indexed({
    required this.category,
    required this.rootAnilistId,
    this.rootMalId,
    required this.franchiseTitle,
    required this.allEntries,
    required this.mainStory,
    required this.items,
    this.crossMedia = const [],
    this.firstYear,
    this.lastYear,
    this.referenceNow,
    required Map<int, RelationEntry> entryByMalId,
    required Map<int, int> mainIndexByMalId,
    required List<DetourGroup> detourGroups,
    required List<RelationEntry> detourEntries,
  })  : _entryByMalId = entryByMalId,
        _mainIndexByMalId = mainIndexByMalId,
        _detourGroups = detourGroups,
        _detourEntries = detourEntries;

  int get totalCount => allEntries.length;

  int get detourCount => allEntries.length - mainStory.length;

  /// All collapsible detour groups in timeline order.
  List<DetourGroup> get detourGroups =>
      _detourGroups ??
      [
        for (final it in items)
          if (it is TimelineDetourItem) it.group,
      ];

  /// Flat list of all detour entries in chronological timeline order.
  List<RelationEntry> get detourEntries =>
      _detourEntries ??
      [
        for (final it in items)
          if (it is TimelineDetourItem) ...it.group.entries,
      ];

  /// True when at least one entry in the timeline is upcoming.
  bool get hasUpcoming => items.any(
        (it) =>
            it is TimelineTodayDivider ||
            (it is TimelineMainItem && it.upcoming) ||
            (it is TimelineDetourItem && it.group.upcoming),
      );

  /// Franchise title formatted in the user's preferred [TitleLang].
  String displayFranchiseTitle(TitleLang lang) {
    if (mainStory.isNotEmpty) return mainStory.first.preferredTitle(lang);
    for (final e in allEntries) {
      if (e.anilistId == rootAnilistId) return e.preferredTitle(lang);
    }
    if (allEntries.isNotEmpty) return allEntries.first.preferredTitle(lang);
    return franchiseTitle;
  }

  /// Finds an entry by MAL id (or AniList id fallback).
  RelationEntry? entryForMalId(int malId) {
    final map = _entryByMalId;
    if (map != null) return map[malId];
    for (final e in allEntries) {
      if (e.malId == malId) return e;
    }
    return null;
  }

  /// 0-based index of [malId] inside [mainStory], or -1 when it is a detour.
  int mainIndexOfMalId(int malId) {
    final map = _mainIndexByMalId;
    if (map != null) return map[malId] ?? -1;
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

/// Progress snapshot across a franchise's main-story and detour entries for the
/// Watch Order progress card.
@immutable
class RelationsProgress {
  final int completedMain;
  final int releasedMain;
  final int totalMain;
  final int watchedUnits;
  final int totalUnits;
  final bool hasUnknownUnits;
  final RelationEntry? upNext;
  final int upNextMainIndex;
  final bool upNextIsUpcoming;
  final bool upNextIsWatching;
  final int upNextProgress;
  final int totalDetours;
  final int completedDetours;
  final RelationEntry? nextUnwatchedDetour;

  const RelationsProgress({
    required this.completedMain,
    this.releasedMain = 0,
    required this.totalMain,
    required this.watchedUnits,
    required this.totalUnits,
    this.hasUnknownUnits = false,
    this.upNext,
    this.upNextMainIndex = -1,
    this.upNextIsUpcoming = false,
    this.upNextIsWatching = false,
    this.upNextProgress = 0,
    this.totalDetours = 0,
    this.completedDetours = 0,
    this.nextUnwatchedDetour,
  });

  /// True when every released main-story entry is completed, and only upcoming
  /// main-story entries remain.
  bool get isCaughtUp =>
      releasedMain > 0 && completedMain >= releasedMain && completedMain < totalMain;

  /// True when every main-story entry (including any listed) is completed.
  bool get isFullyCompleted => totalMain > 0 && completedMain == totalMain;

  int get remainingDetours =>
      (totalDetours - completedDetours).clamp(0, totalDetours);
}

/// Computes user progress across [timeline.mainStory] and detours using
/// [statusOf].
RelationsProgress computeRelationsProgress(
  RelationsTimeline timeline, {
  required CachedListStatus? Function(int malId) statusOf,
  DateTime? now,
}) {
  final clockNow = now ?? timeline.referenceNow ?? DateTime.now();
  var completedMain = 0;
  var releasedMain = 0;
  var watchedUnits = 0;
  var totalUnits = 0;
  var hasUnknownUnits = false;
  RelationEntry? upNext;
  var upNextMainIndex = -1;
  var upNextIsUpcoming = false;
  var upNextIsWatching = false;
  var upNextProgress = 0;

  for (var i = 0; i < timeline.mainStory.length; i++) {
    final entry = timeline.mainStory[i];
    final upcoming = entry.isUpcoming(clockNow);
    if (!upcoming) releasedMain++;

    final units = entry.unitCount ?? 0;
    if (units <= 0) {
      hasUnknownUnits = true;
    } else {
      totalUnits += units;
    }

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
      if (upNext == null) {
        upNext = entry;
        upNextMainIndex = i;
        upNextIsUpcoming = upcoming;
        final st = status?.status;
        upNextIsWatching = st == 'watching' ||
            st == 'reading' ||
            (status?.repeating ?? false);
        upNextProgress = status?.progress ?? 0;
      }
    }
  }

  final detours = timeline.detourEntries;
  var completedDetours = 0;
  RelationEntry? nextUnwatchedDetour;
  for (final d in detours) {
    final status = d.malId != null ? statusOf(d.malId!) : null;
    if (status?.status == 'completed') {
      completedDetours++;
    } else if (nextUnwatchedDetour == null && !d.isUpcoming(clockNow)) {
      nextUnwatchedDetour = d;
    }
  }

  return RelationsProgress(
    completedMain: completedMain,
    releasedMain: releasedMain,
    totalMain: timeline.mainStory.length,
    watchedUnits: watchedUnits,
    totalUnits: totalUnits,
    hasUnknownUnits: hasUnknownUnits,
    upNext: upNext,
    upNextMainIndex: upNextMainIndex,
    upNextIsUpcoming: upNextIsUpcoming,
    upNextIsWatching: upNextIsWatching,
    upNextProgress: upNextProgress,
    totalDetours: detours.length,
    completedDetours: completedDetours,
    nextUnwatchedDetour: nextUnwatchedDetour,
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
  List<RelationEntry> crossMedia = const [],
  DateTime? now,
}) {
  final clockNow = now ?? DateTime.now();
  final isAnime = category == 'anime';
  final mainFormats = isAnime ? _animeMainFormats : _mangaMainFormats;

  if (nodes.isEmpty) {
    return RelationsTimeline._indexed(
      category: category,
      rootAnilistId: rootAnilistId,
      franchiseTitle: '',
      allEntries: const [],
      mainStory: const [],
      items: const [],
      entryByMalId: const {},
      mainIndexByMalId: const {},
      detourGroups: const [],
      detourEntries: const [],
    );
  }

  // Exclude promotional CM/PV entries from the watch-order timeline (unless
  // the root itself is the only node), while keeping Music entries as detours.
  bool isPromoFormat(RelationEntry e) {
    final f = e.format.toUpperCase();
    return f == 'CM' || f == 'PV';
  }

  late final Map<int, RelationEntry> baseNodes;
  if (nodes.length <= 1 || !nodes.values.any(isPromoFormat)) {
    baseNodes = nodes;
  } else {
    final filteredNodes = <int, RelationEntry>{
      for (final e in nodes.entries)
        if (!isPromoFormat(e.value)) e.key: e.value,
    };
    baseNodes = filteredNodes.isNotEmpty ? filteredNodes : nodes;
  }

  // 0. Merge split parts that share a single MAL entry (e.g. duplicate
  //    non-null malIds or split parts with null malId) so progress counts
  //    and tap targets align with MAL entries.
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
    var head = 0;
    while (head < queue.length) {
      final cur = queue[head++];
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
  final mainIndexById = <int, int>{};
  final mainIndexByMalId = <int, int>{};
  for (var i = 0; i < mainStory.length; i++) {
    final entry = mainStory[i];
    mainIndexById[entry.anilistId] = i;
    final m = entry.malId;
    if (m != null) {
      mainIndexByMalId.putIfAbsent(m, () => i);
    }
  }

  // 4. Classify every non-main entry as a detour with its relation label &
  //    parent anchor via BFS from mainStory.
  final detourRelation = <int, String>{};
  final detourParentMainIdx = <int, int>{};
  final bfsQueue = <int>[for (final e in mainStory) e.anilistId];
  final bfsVisited = <int>{...mainIdSet};
  var bfsHead = 0;

  while (bfsHead < bfsQueue.length) {
    final cur = bfsQueue[bfsHead++];
    final curMainIdx = mainIndexById[cur] ?? detourParentMainIdx[cur] ?? 0;
    for (final edge in allEdgesFrom[cur] ?? const <RelationEdge>[]) {
      final target = edge.toId;
      if (bfsVisited.add(target)) {
        detourRelation[target] = _normalizeDetourRelation(edge.relationType);
        detourParentMainIdx[target] = curMainIdx;
        bfsQueue.add(target);
      }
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

  // mainStory[0 .. firstNoYearIdx) is provably monotonically non-decreasing in
  // startDate.sortKey (every dated topological edge enforces u.startDate <=
  // v.startDate), enabling O(log M) upper-bound binary search per detour.
  var firstNoYearIdx = mainStory.length;
  final mainSortKeys = <int>[];
  for (var i = 0; i < mainStory.length; i++) {
    final sd = mainStory[i].startDate;
    if (!sd.hasYear) {
      firstNoYearIdx = i;
      break;
    }
    mainSortKeys.add(sd.sortKey);
  }

  int chronologicalSlotFor(
    RelationEntry detour,
    int fallbackParentIdx, {
    required bool upcoming,
  }) {
    if (mainStory.isEmpty) return 0;
    if (!detour.startDate.hasYear) {
      return upcoming
          ? mainStory.length
          : (fallbackParentIdx + 1).clamp(0, mainStory.length);
    }
    final key = detour.startDate.sortKey;
    var lo = 0;
    var hi = firstNoYearIdx;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (key < mainSortKeys[mid]) {
        hi = mid;
      } else {
        lo = mid + 1;
      }
    }
    return lo;
  }

  for (final entry in activeNodes.values) {
    if (mainIdSet.contains(entry.anilistId)) continue;
    final rel = detourRelation[entry.anilistId] ?? 'OTHER';
    final tagged = entry.copyWith(relationType: rel, isMainStory: false);
    final upcoming = tagged.isUpcoming(clockNow);
    final slot = chronologicalSlotFor(
      tagged,
      detourParentMainIdx[entry.anilistId] ?? 0,
      upcoming: upcoming,
    );
    if (upcoming) {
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

  // Single pass over items to collect allOrdered, detourGroups, detourEntries,
  // entryByMalId (first-match semantics), and firstYear/lastYear.
  final allOrdered = <RelationEntry>[];
  final detourGroups = <DetourGroup>[];
  final detourEntries = <RelationEntry>[];
  final entryByMalId = <int, RelationEntry>{};
  int? firstYear;
  int? lastYear;

  void recordEntry(RelationEntry e) {
    allOrdered.add(e);
    final m = e.malId;
    if (m != null) {
      entryByMalId.putIfAbsent(m, () => e);
    }
    final y = e.startDate.year;
    if (y != null && y > 0) {
      if (firstYear == null || y < firstYear!) firstYear = y;
      if (lastYear == null || y > lastYear!) lastYear = y;
    }
  }

  for (final it in items) {
    if (it is TimelineMainItem) {
      recordEntry(it.entry);
    } else if (it is TimelineDetourItem) {
      detourGroups.add(it.group);
      for (final e in it.group.entries) {
        detourEntries.add(e);
        recordEntry(e);
      }
    }
  }

  final rootNode = activeNodes[effectiveRootId];
  final franchiseTitle = mainStory.isNotEmpty
      ? mainStory.first.title
      : (rootNode?.title ?? allOrdered.first.title);

  final sortedCross = <RelationEntry>[];
  final seenCrossIds = <int>{};
  final seenCrossMal = <int>{};
  for (final cm in crossMedia) {
    if (!seenCrossIds.add(cm.anilistId)) continue;
    if (cm.malId != null && cm.malId! > 0 && !seenCrossMal.add(cm.malId!)) {
      continue;
    }
    sortedCross.add(cm);
  }
  sortedCross.sort((a, b) {
    final ra = a.relationType?.toUpperCase() == 'SOURCE' ? 0 : 1;
    final rb = b.relationType?.toUpperCase() == 'SOURCE' ? 0 : 1;
    if (ra != rb) return ra.compareTo(rb);
    final dc = a.startDate.compareTo(b.startDate);
    if (dc != 0) return dc;
    return _formatPriority(a.format, isAnime: a.isAnime)
        .compareTo(_formatPriority(b.format, isAnime: b.isAnime));
  });

  return RelationsTimeline._indexed(
    category: category,
    rootAnilistId: effectiveRootId,
    rootMalId: rootNode?.malId,
    franchiseTitle: franchiseTitle,
    allEntries: List<RelationEntry>.unmodifiable(allOrdered),
    mainStory: List<RelationEntry>.unmodifiable(mainStory),
    items: List<TimelineItem>.unmodifiable(items),
    crossMedia: List<RelationEntry>.unmodifiable(sortedCross),
    firstYear: firstYear,
    lastYear: lastYear,
    referenceNow: clockNow,
    entryByMalId: entryByMalId,
    mainIndexByMalId: mainIndexByMalId,
    detourGroups: List<DetourGroup>.unmodifiable(detourGroups),
    detourEntries: List<RelationEntry>.unmodifiable(detourEntries),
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

  // Inline binary min-heap keyed by compareIds (strict total order on unique
  // node IDs -> bit-for-bit identical order in O((M + E) log M)).
  final heap = <int>[];

  void heapPush(int value) {
    heap.add(value);
    var i = heap.length - 1;
    while (i > 0) {
      final parent = (i - 1) >> 1;
      if (compareIds(heap[i], heap[parent]) >= 0) break;
      final tmp = heap[parent];
      heap[parent] = heap[i];
      heap[i] = tmp;
      i = parent;
    }
  }

  int heapPop() {
    final min = heap[0];
    final last = heap.removeLast();
    if (heap.isNotEmpty) {
      heap[0] = last;
      var i = 0;
      final n = heap.length;
      while (true) {
        final left = (i << 1) + 1;
        if (left >= n) break;
        final right = left + 1;
        var smallest = left;
        if (right < n && compareIds(heap[right], heap[left]) < 0) {
          smallest = right;
        }
        if (compareIds(heap[i], heap[smallest]) <= 0) break;
        final tmp = heap[i];
        heap[i] = heap[smallest];
        heap[smallest] = tmp;
        i = smallest;
      }
    }
    return min;
  }

  for (final entry in inDegree.entries) {
    if (entry.value == 0) heapPush(entry.key);
  }

  final orderedIds = <int>[];
  final placed = <int>{};

  while (orderedIds.length < mainIds.length) {
    if (heap.isEmpty) {
      // Break any cycle deterministically by earliest start date in O(M).
      int? best;
      for (final id in mainIds) {
        if (placed.contains(id)) continue;
        if (best == null || compareIds(id, best) < 0) {
          best = id;
        }
      }
      if (best == null) break;
      heapPush(best);
    }
    final cur = heapPop();
    if (!placed.add(cur)) continue;
    orderedIds.add(cur);
    for (final next in adj[cur] ?? const <int>{}) {
      if (placed.contains(next)) continue;
      final remaining = (inDegree[next] ?? 1) - 1;
      inDegree[next] = remaining;
      if (remaining <= 0) {
        heapPush(next);
      }
    }
  }

  return [
    for (final id in orderedIds)
      nodes[id]!.copyWith(isMainStory: true),
  ];
}

final RegExp _nonAlnumSpaceRe = RegExp(r'[^a-z0-9\s]');
final RegExp _multiSpaceRe = RegExp(r'\s+');
final RegExp _seasonNumRe = RegExp(
  r'(?:\bseason\s*(\d+)\b|\b(\d+)(?:st|nd|rd|th)\s+season\b|\bs(\d+)\b)',
  caseSensitive: false,
);

String _normalizeTitleForStem(String title) => title
    .toLowerCase()
    .replaceAll(_nonAlnumSpaceRe, ' ')
    .replaceAll(_multiSpaceRe, ' ')
    .trim();

int? _extractSeasonNumber(String normalized) {
  final match = _seasonNumRe.firstMatch(normalized);
  if (match == null) return null;
  final raw = match.group(1) ?? match.group(2) ?? match.group(3);
  return raw != null ? int.tryParse(raw) : null;
}

/// True when two normalized title stems clearly belong to parts of the same
/// split MAL entry (e.g. `Shingeki no Kyojin: The Final Season - Kanketsu-hen`
/// and `Shingeki no Kyojin: The Final Season - Kanketsu-hen (Kouhen)`).
bool _normalizedSharesTitleStem(String na, String nb) {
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
  return common >= 2 &&
      common >=
          (wordsA.length <= wordsB.length ? wordsA.length : wordsB.length) - 2;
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
  // Fast check directly on nodes before copying: most franchises have neither
  // duplicate MAL IDs nor null-malId split entries.
  Map<int, List<int>>? duplicateMalGroups;
  final firstIdByMal = <int, int>{};
  var hasNullMal = false;
  for (final entry in nodes.values) {
    final m = entry.malId;
    if (m == null) {
      hasNullMal = true;
    } else if (m > 0) {
      final prevId = firstIdByMal[m];
      if (prevId == null) {
        firstIdByMal[m] = entry.anilistId;
      } else {
        (duplicateMalGroups ??= {})
            .putIfAbsent(m, () => [prevId])
            .add(entry.anilistId);
      }
    }
  }

  if (duplicateMalGroups == null && !hasNullMal) {
    return (nodes: nodes, edges: edges, rootAnilistId: rootAnilistId);
  }

  Map<int, RelationEntry>? working;
  final alias = <int, int>{};

  int resolve(int id) {
    final next = alias[id];
    if (next == null) return id;
    var cur = next;
    final second = alias[cur];
    if (second == null) return cur;
    // Path compression for multi-hop alias chains.
    cur = second;
    while (true) {
      final hop = alias[cur];
      if (hop == null) break;
      cur = hop;
    }
    var p = id;
    while (p != cur) {
      final hop = alias[p]!;
      alias[p] = cur;
      p = hop;
    }
    return cur;
  }

  void mergeInto(int keepId, int dropId) {
    keepId = resolve(keepId);
    dropId = resolve(dropId);
    if (keepId == dropId) return;
    final map = working ??= Map<int, RelationEntry>.from(nodes);
    final keep = map[keepId];
    final drop = map[dropId];
    if (keep == null || drop == null) return;

    final mergedEps = (keep.episodes != null && drop.episodes != null)
        ? keep.episodes! + drop.episodes!
        : (keep.episodes ?? drop.episodes);
    final mergedCh = (keep.chapters != null && drop.chapters != null)
        ? keep.chapters! + drop.chapters!
        : (keep.chapters ?? drop.chapters);

    map[keepId] = keep.copyWith(
      malId: keep.malId ?? drop.malId,
      episodes: mergedEps,
      chapters: mergedCh,
    );
    map.remove(dropId);
    alias[dropId] = keepId;
  }

  // Pass 1: Merge duplicate identical non-null MAL ids (keep earliest release).
  if (duplicateMalGroups != null) {
    for (final ids in duplicateMalGroups.values) {
      ids.sort((a, b) => nodes[a]!.startDate.compareTo(nodes[b]!.startDate));
      final keep = ids.first;
      for (var i = 1; i < ids.length; i++) {
        mergeInto(keep, ids[i]);
      }
    }
  }

  // Pass 2: Merge split sequel parts whose malId is null into their
  // direct prequel (same format + shared title stem).
  if (hasNullMal) {
    final currentNodes = working ?? nodes;
    final candidatePairs = <(int, int)>[];
    for (final e in edges) {
      final t = e.relationType.toUpperCase();
      if (t != 'SEQUEL' && t != 'PREQUEL') continue;
      final prevId = resolve(t == 'SEQUEL' ? e.fromId : e.toId);
      final nextId = resolve(t == 'SEQUEL' ? e.toId : e.fromId);
      if (prevId == nextId) continue;
      final prev = currentNodes[prevId];
      final next = currentNodes[nextId];
      if (prev == null || next == null) continue;
      // Non-null malIds never become null in Pass 2 and formats stay identical
      // across Pass 2 merges, so pre-filtering preserves exact semantics.
      if (next.malId != null) continue;
      if (prev.format.toUpperCase() != next.format.toUpperCase()) continue;
      // Newly announced sequels may have a null `malId` before linkage. Never
      // swallow an upcoming `NOT_YET_RELEASED` entry into a released prequel
      // or entries released more than a year apart.
      if (next.status.toUpperCase() == 'NOT_YET_RELEASED' &&
          prev.status.toUpperCase() != 'NOT_YET_RELEASED') {
        continue;
      }
      if (prev.startDate.hasYear &&
          next.startDate.hasYear &&
          (next.startDate.year! - prev.startDate.year!).abs() > 1) {
        continue;
      }
      candidatePairs.add((prevId, nextId));
    }

    if (candidatePairs.isNotEmpty) {
      final stemCache = <int, String>{};
      String stemOf(int id, RelationEntry entry) =>
          stemCache[id] ??= _normalizeTitleForStem(entry.title);

      var changed = true;
      while (changed) {
        changed = false;
        for (final pair in candidatePairs) {
          final prevId = resolve(pair.$1);
          final nextId = resolve(pair.$2);
          if (prevId == nextId) continue;
          final map = working ?? nodes;
          final prev = map[prevId];
          final next = map[nextId];
          if (prev == null || next == null) continue;
          if (prev.malId == null || next.malId != null) continue;
          final prevStem = stemOf(prevId, prev);
          final nextStem = stemOf(nextId, next);
          if (_extractSeasonNumber(prevStem) != _extractSeasonNumber(nextStem)) {
            continue;
          }
          if (!_normalizedSharesTitleStem(prevStem, nextStem)) {
            continue;
          }
          mergeInto(prevId, nextId);
          changed = true;
          break;
        }
      }
    }
  }

  if (alias.isEmpty) {
    return (nodes: nodes, edges: edges, rootAnilistId: rootAnilistId);
  }

  final finalNodes = working!;
  final remappedEdges = <RelationEdge>[];
  final seenEdgeKeys = <String>{};
  for (final e in edges) {
    final f = resolve(e.fromId);
    final t = resolve(e.toId);
    if (f == t || !finalNodes.containsKey(f) || !finalNodes.containsKey(t)) {
      continue;
    }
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
    nodes: finalNodes,
    edges: remappedEdges,
    rootAnilistId: resolve(rootAnilistId),
  );
}
