import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show displayTimeAgo;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/sections/section_states.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_animeuserupdate.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_api.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_client.dart';
import 'package:mywatchlist/services/api/Jikan/jikan_fallbacks.dart';
import 'package:mywatchlist/widgets/MAL/home/animecardbar.dart';
import 'package:mywatchlist/widgets/MAL/home/animegridcard.dart';
import 'package:mywatchlist/widgets/MAL/review/review_item.dart';
import 'package:mywatchlist/widgets/MAL/review/user_link.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/widgets/loading/skeletons.dart';

/// Latest list updates of other users for one title: a two-row horizontal grid of cards
/// (avatar, name, progress ring, score, age, status). A tap on a card opens the quick user
/// sheet of that user.
///
/// Sources ([JikanFallbacks.race]): Jikan `userupdates` while Jikan is the data source,
/// against the "Recently Updated By" table of MAL's stats page (`?m=all`, all members) read
/// on the phone without a session. Tenrai has no `userupdates`: while Jikan is muted the
/// Jikan leg fails at once and MAL's page is the only source. The skeleton always ends in
/// cards, an empty state or an error with Retry within about 12 s.
class UserUpdatesPage extends StatefulWidget {
  final int id;
  final VoidCallback? onPageChange;
  final String category;
  final double horizPadding;
  final int? totalEpisodes;
  final int? totalChapters;
  final int? totalVolumes;

  const UserUpdatesPage({
    super.key,
    required this.id,
    required this.category,
    this.onPageChange,
    required this.horizPadding,
    this.totalEpisodes,
    this.totalChapters,
    this.totalVolumes,
  });

  /// Head start given to direct MAL HTML before launching Jikan and backend
  /// `MwlApi.getContentUpdates` concurrently.
  @visibleForTesting
  static Duration malHeadStart = const Duration(milliseconds: 1500);

  /// Total budget for the multi-source user-updates race.
  @visibleForTesting
  static Duration raceBudget = const Duration(seconds: 10);

  /// Restores default timings (tests).
  @visibleForTesting
  static void resetTimings() {
    malHeadStart = const Duration(milliseconds: 1500);
    raceBudget = const Duration(seconds: 10);
  }

  @override
  State<UserUpdatesPage> createState() => _UserUpdatesPageState();
}

class _UserUpdatesPageState extends State<UserUpdatesPage> with AutomaticKeepAliveClientMixin {
  late Future<AnimeUserUpdatesResponse> _updates = _fetch();
  Timer? _headTimer;
  Timer? _budgetTimer;

  @override
  void dispose() {
    _headTimer?.cancel();
    _budgetTimer?.cancel();
    super.dispose();
  }

  Future<AnimeUserUpdatesResponse> _fetch({bool bypassCache = false}) async {
    if (!bypassCache) {
      final cached =
          JikanFallbacks.cachedUserUpdates(widget.id, widget.category, 1);
      if (cached != null) return cached;
    }

    final result = await _raceSources();
    if (result.data.isNotEmpty) {
      JikanFallbacks.cacheUserUpdates(widget.id, widget.category, 1, result);
    }
    return result;
  }

  /// Races direct on-device MAL HTML (`?m=all`) against Jikan and the backend
  /// `content/updates` route: MAL HTML gets a [UserUpdatesPage.malHeadStart]
  /// lead (~1.5 s), then both backups run concurrently (or immediately if MAL
  /// HTML errors or returns empty). The first non-empty response wins; an empty
  /// state is only returned when all participating sources succeed with no rows.
  Future<AnimeUserUpdatesResponse> _raceSources() {
    _headTimer?.cancel();
    _budgetTimer?.cancel();
    final completer = Completer<AnimeUserUpdatesResponse>();
    final skipJikan = JikanClient.instance.isUnreachable;
    var malDone = false;
    var backupsStarted = false;
    var pendingBackups = skipJikan ? 1 : 2;
    var errorCount = 0;
    Object? lastError;
    AnimeUserUpdatesResponse? emptyResponse;
    Timer? headTimer;
    Timer? budgetTimer;

    void finish(AnimeUserUpdatesResponse? result, [Object? error]) {
      if (completer.isCompleted) return;
      headTimer?.cancel();
      budgetTimer?.cancel();
      if (identical(_headTimer, headTimer)) _headTimer = null;
      if (identical(_budgetTimer, budgetTimer)) _budgetTimer = null;
      if (result != null) {
        completer.complete(result);
      } else {
        completer.completeError(
          error ?? StateError('All user update sources failed'),
        );
      }
    }

    void checkSettled() {
      if (!malDone || !backupsStarted || pendingBackups > 0) return;
      if (errorCount == 0 && emptyResponse != null) {
        finish(emptyResponse);
      } else {
        finish(null, lastError ?? StateError('All user update sources failed'));
      }
    }

    void runBackup(Future<AnimeUserUpdatesResponse> Function() loader) {
      Future<AnimeUserUpdatesResponse>.sync(loader).then(
        (res) {
          if (res.data.isNotEmpty) {
            finish(res);
            return;
          }
          emptyResponse ??= res;
          pendingBackups--;
          checkSettled();
        },
        onError: (Object e) {
          errorCount++;
          lastError = e;
          pendingBackups--;
          checkSettled();
        },
      );
    }

    void startBackups() {
      if (!mounted || backupsStarted || completer.isCompleted) return;
      backupsStarted = true;
      headTimer?.cancel();
      if (!skipJikan) {
        runBackup(() =>
            JikanApi.getAnimeUserUpdates(widget.id, category: widget.category));
      }
      runBackup(
          () => JikanFallbacks.mwlUserUpdates(widget.id, widget.category, 1));
    }

    budgetTimer = Timer(UserUpdatesPage.raceBudget, () {
      if (errorCount == 0 && emptyResponse != null) {
        finish(emptyResponse);
      } else {
        finish(null, TimeoutException('User updates race timed out'));
      }
    });
    headTimer = Timer(UserUpdatesPage.malHeadStart, startBackups);
    _budgetTimer = budgetTimer;
    _headTimer = headTimer;

    Future<AnimeUserUpdatesResponse>.sync(
      () => JikanFallbacks.userUpdates(widget.id, widget.category, 1),
    ).then(
      (res) {
        malDone = true;
        if (res.data.isNotEmpty) {
          finish(res);
          return;
        }
        emptyResponse ??= res;
        if (!backupsStarted) {
          startBackups();
        } else {
          checkSettled();
        }
      },
      onError: (Object e) {
        malDone = true;
        errorCount++;
        lastError = e;
        if (!backupsStarted) {
          startBackups();
        } else {
          checkSettled();
        }
      },
    );

    return completer.future;
  }

  void _retry() {
    setState(() {
      _updates = _fetch(bypassCache: true);
    });
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return FutureBuilder<AnimeUserUpdatesResponse>(
      future: _updates,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return SectionMessage.error(height: 200, message: S.current.Social_Updates_Failed, onRetry: _retry);
        }
        final data = snapshot.data;
        if (data == null) {
          return _grid(List<AnimeUserUpdate?>.generate(12, (_) => null));
        }
        if (data.data.isEmpty) {
          return SectionMessage(height: 200, icon: Icons.people_outline, message: S.current.Social_Updates_Empty);
        }
        return _grid(data.data);
      },
    );
  }

  Widget _grid(List<AnimeUserUpdate?> users) => UserUpdatesGrid(
        updates: users,
        category: widget.category,
        horizPadding: widget.horizPadding,
        totalEpisodes: widget.totalEpisodes,
        totalChapters: widget.totalChapters,
        totalVolumes: widget.totalVolumes,
      );
}

/// The two-row horizontal grid of update cards; `null` entries show a skeleton card.
/// Also used by the Friends tabs of the title page.
class UserUpdatesGrid extends StatelessWidget {
  final List<AnimeUserUpdate?> updates;
  final String category;
  final double horizPadding;
  final int? totalEpisodes;
  final int? totalChapters;
  final int? totalVolumes;

  const UserUpdatesGrid({
    super.key,
    required this.updates,
    required this.category,
    required this.horizPadding,
    this.totalEpisodes,
    this.totalChapters,
    this.totalVolumes,
  });

  @override
  Widget build(BuildContext context) {
    final users = updates;

    return SizedBox(
      height: 280,
      child: GridView.builder(
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          childAspectRatio: .5,
        ),
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: horizPadding + 10, vertical: 7),
        itemCount: users.length,
        itemBuilder: (context, index) {
          final update = users[index];
          return SizedBox(
            width: 120,
            child: Card(
              child: update == null
                  ? const _UpdateSkeletonCard()
                  : _UpdateCard(
                      update: update,
                      category: category,
                      totalEpisodes: totalEpisodes,
                      totalChapters: totalChapters,
                      totalVolumes: totalVolumes,
                    ),
            ),
          );
        },
      ),
    );
  }
}

class _UpdateSkeletonCard extends StatelessWidget {
  const _UpdateSkeletonCard();

  @override
  Widget build(BuildContext context) {
    return ShimmerColor(
      Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          children: [
            const SkeletonCircle(size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const [
                  SkeletonLine(width: 110, height: 12),
                  SizedBox(height: 6),
                  SkeletonLine(width: 75, height: 10),
                  SizedBox(height: 6),
                  SkeletonPill(width: 60, height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UpdateCard extends StatelessWidget {
  final AnimeUserUpdate update;
  final String category;
  final int? totalEpisodes;
  final int? totalChapters;
  final int? totalVolumes;

  const _UpdateCard({
    required this.update,
    required this.category,
    this.totalEpisodes,
    this.totalChapters,
    this.totalVolumes,
  });

  static String? _formatUpdateTime(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final parsed = DateTime.tryParse(raw);
    if (parsed != null) return displayTimeAgo(parsed);
    // jikan-edge returns human relative strings ("31 seconds ago", "2 minutes ago", "1 hour ago").
    final trimmed = raw.trim();
    final m = RegExp(
      r'^(\d+)\s+(second|minute|hour|day|week|month|year)s?\s+ago$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (m != null) {
      final n = m.group(1)!;
      final unit = switch (m.group(2)!.toLowerCase()) {
        'second' => 's',
        'minute' => 'm',
        'hour' => 'h',
        'day' => 'd',
        'week' => 'w',
        'month' => 'mo',
        'year' => 'y',
        _ => '',
      };
      return '$n$unit ago';
    }
    return trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = update.status;
    final nsv = status == null ? null : NodeStatusValue.fromString(statusKey(status));
    final timeLabel = _formatUpdateTime(update.date);
    final username = update.user?.username;
    final linkable = isLinkableUser(username);

    return Semantics(
      button: linkable,
      label: linkable ? S.current.Social_Open_Profile(username!) : null,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: linkable ? () => openMalUser(context, username) : null,
        child: Padding(
          padding: const EdgeInsets.all(8.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        RoundAvatar(size: 40, url: update.user?.images?.jpg?.imageUrl),
                        const SizedBox(height: 8),
                        Text(
                          username ?? S.current.Social_Review_Anonymous,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  category == 'manga' ? _mangaProgress(context) : _episodeProgress(context),
                ],
              ),
              const SizedBox(height: 5),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ReviewScoreBadge(score: update.score, size: 14),
                  ),
                  if (timeLabel != null)
                    Flexible(
                      child: Text(
                        timeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(fontStyle: FontStyle.italic, fontSize: 12),
                      ),
                    ),
                  if (nsv?.status != null) ...[
                    const SizedBox(width: 4),
                    StatusBadge(nsv!, height: 25),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _ring(BuildContext context, {required double size, required String label, required double value, double fontSize = 9}) {
    return SizedBox(
      height: size,
      width: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CircularProgressIndicator(strokeWidth: 1.5, value: value),
          Text(label, style: TextStyle(fontSize: fontSize)),
        ],
      ),
    );
  }

  static double _ratio(int? done, int? total) =>
      (done == null || total == null || total == 0) ? 0.0 : (done / total).clamp(0.0, 1.0);

  Widget _episodeProgress(BuildContext context) {
    final total = (update.episodesTotal != null && update.episodesTotal! > 0)
        ? update.episodesTotal
        : (totalEpisodes != null && totalEpisodes! > 0 ? totalEpisodes : null);
    final seen = update.episodesSeen ?? (update.status != null || total != null ? 0 : null);
    return Column(
      children: [
        _ring(context, size: 45, label: '${seen ?? "-"}/${total ?? "-"}', value: _ratio(seen, total)),
        const SizedBox(height: 5),
        Text(S.current.Social_Updates_Episodes, style: const TextStyle(fontSize: 12)),
      ],
    );
  }

  Widget _mangaProgress(BuildContext context) {
    final total = (update.chaptersTotal != null && update.chaptersTotal! > 0)
        ? update.chaptersTotal
        : (totalChapters != null && totalChapters! > 0 ? totalChapters : null);
    final read = update.chaptersRead ?? (update.status != null || total != null ? 0 : null);
    final volTotal = (update.volumesTotal != null && update.volumesTotal! > 0)
        ? update.volumesTotal
        : (totalVolumes != null && totalVolumes! > 0 ? totalVolumes : null);
    final volRead = update.volumesRead ?? (update.status != null || volTotal != null ? 0 : null);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ring(context, size: 40, label: '${read ?? "-"}/${total ?? "-"}', value: _ratio(read, total), fontSize: 8),
        const SizedBox(height: 2),
        Text(S.current.Social_Updates_Chapters_Short, style: const TextStyle(fontSize: 10)),
        const SizedBox(height: 1),
        Text(
          S.current.Social_Updates_Volumes('${volRead ?? "-"}', '${volTotal ?? "-"}'),
          style: const TextStyle(fontSize: 9),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

/// The list status key (`on_hold`, `plan_to_watch`…) of a status as Jikan or MAL's page
/// print it (`On-Hold`, `Plan to Watch`).
@visibleForTesting
String statusKey(String status) =>
    status.trim().toLowerCase().replaceAll(RegExp(r'[\s-]+'), '_');
