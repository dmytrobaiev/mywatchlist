import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/domain/models/constants.dart' show gotoPage;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/episode_cards.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/section_states.dart';
import 'package:mywatchlist/ui/features/social/views/forum/forum_posts_screen.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_episode.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_anime_videos.dart';
import 'package:mywatchlist/data/services/api/MAL/models/forum/forum_models.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/episodes_page.dart';
import 'package:mywatchlist/data/services/api/Tenrai/tenrai_api.dart';
import 'package:mywatchlist/data/services/api/meta/meta_api.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';
import 'package:mywatchlist/ui/core/widgets/common/draggable_reading_sheet.dart';
import 'package:mywatchlist/ui/core/widgets/common/media_cards.dart';

/// Full episode list of an anime, 100 episodes per page (chips switch pages).
class EpisodesScreen extends StatefulWidget {
  final int animeId;
  final String title;

  /// Jikan's videos of the anime: their episode stills stand in for missing pictures.
  final AnimeVideos? videos;

  /// The anime's cover, shown for episodes without a picture.
  final String? coverUrl;

  const EpisodesScreen(
      {super.key, required this.animeId, required this.title, this.videos, this.coverUrl});

  @override
  State<EpisodesScreen> createState() => _EpisodesScreenState();
}

class _EpisodesScreenState extends State<EpisodesScreen> {
  int _offset = 0;
  late Future<EpisodesPage> _future = _load();
  late final Future<Map<int, MetaEpisode>> _meta = MetaApi.malEpisodes(widget.animeId);

  Future<EpisodesPage> _load() =>
      MalEpisodesPage.load(widget.animeId, offset: _offset);

  void _go(int offset) => setState(() {
        _offset = offset;
        _future = _load();
      });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: FutureBuilder<EpisodesPage>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return SectionMessage.error(
                message: s.Ep_Failed, onRetry: () => _go(_offset), height: 300);
          }
          final page = snap.data;
          if (page == null) return const Center(child: CircularProgressIndicator());
          if (page.episodes.isEmpty) {
            return SectionMessage(
                icon: Icons.movie_outlined, message: s.Ep_Empty, height: 300);
          }
          return Column(
            children: [
              if (page.offsets.length > 1)
                SizedBox(
                  height: 52,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    itemCount: page.offsets.length,
                    separatorBuilder: (a, b) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final o = page.offsets[i];
                      final end = page.total != null && i == page.offsets.length - 1
                          ? page.total!
                          : o + MalEpisodesPage.pageSize;
                      return ChoiceChip(
                        label: Text(s.Ep_Range(o + 1, end)),
                        selected: o == page.offset,
                        onSelected: (_) => _go(o),
                      );
                    },
                  ),
                ),
              Expanded(
                child: Builder(builder: (context) {
                  final cachedMeta = MetaApi.peekMalEpisodes(widget.animeId);
                  return FutureBuilder<Map<int, MetaEpisode>>(
                    future: _meta,
                    initialData: cachedMeta,
                    builder: (context, meta) {
                      final pending =
                          cachedMeta == null && meta.connectionState != ConnectionState.done;
                      final extras = EpisodeExtras.of(
                        meta.data ?? const {},
                        widget.videos,
                        cover: widget.coverUrl,
                        pendingMeta: pending,
                      );
                      return ListView.builder(
                        itemCount: page.episodes.length,
                        itemBuilder: (_, i) => EpisodeTile(
                          animeId: widget.animeId,
                          episode: page.episodes[i],
                          extras: extras,
                          episodes: page.episodes,
                        ),
                      );
                    },
                  );
                }),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One row of the episode list; tap opens [showEpisodeSheet]. With [extras] that have
/// pictures, the row starts with the episode's picture instead of its number.
class EpisodeTile extends StatelessWidget {
  final int animeId;
  final EpisodeEntry episode;
  final EpisodeExtras extras;
  final List<EpisodeEntry>? episodes;

  const EpisodeTile({
    super.key,
    required this.animeId,
    required this.episode,
    this.extras = EpisodeExtras.empty,
    this.episodes,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final e = episode;
    final date = episodeDate(context, e);
    final metaStyle = theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant);
    final number = Text('${e.number}',
        textAlign: TextAlign.center,
        style: theme.textTheme.titleMedium?.copyWith(color: scheme.primary));
    return ListTile(
      onTap: () => showEpisodeSheet(
        context,
        animeId,
        e,
        meta: extras.meta[e.number],
        thumbnail: extras.thumbnail(e.number),
        episodes: episodes,
        extras: extras,
      ),
      leading: extras.hasPictures
          ? EpisodePicture(
              url: extras.thumbnail(e.number),
              fallbackUrl: extras.cover,
              number: e.number,
              width: 96,
              height: 54,
              loading: extras.pendingMeta,
            )
          : SizedBox(width: 36, child: number),
      title: Text(extras.hasPictures ? '${e.number}. ${extras.title(e)}' : extras.title(e),
          maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (date.isNotEmpty) Text(date, style: metaStyle),
          if (e.filler) _Tag(S.of(context).Ep_Filler, colors.warning),
          if (e.recap) _Tag(S.of(context).Ep_Recap, colors.warning),
        ],
      ),
      trailing: e.score == null
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.star_rounded, size: 16, color: colors.score.color),
              const SizedBox(width: 2),
              Text(e.score!.toStringAsFixed(1), style: theme.textTheme.labelLarge),
            ]),
    );
  }
}

class _Tag extends StatelessWidget {
  final String label;
  final AppColorRole role;
  const _Tag(this.label, this.role);

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
            color: role.container, borderRadius: BorderRadius.circular(6)),
        child: Text(label,
            style: Theme.of(context)
                .textTheme
                .labelSmall
                ?.copyWith(color: role.onContainer, fontWeight: FontWeight.bold)),
      );
}

/// Air date formatted as `Oct 4, 2026`, else MAL's raw text, else empty.
String episodeDate(BuildContext context, EpisodeEntry e) {
  final date = e.aired;
  if (date == null) return e.airedText;
  return DateFormat('MMM d, y', Localizations.localeOf(context).toString()).format(date);
}

/// Session cache for `GET https://api.tenrai.org/v1/anime/{id}/episodes?page=P`,
/// keyed by `'$animeId:$page'` so stepping between episodes in the sheet is instant.
abstract final class TenraiEpisodesStore {
  static final Map<String, Future<Map<int, AnimeEpisode>>> _pages = {};
  static final Map<String, Map<int, AnimeEpisode>> _resolved = {};

  /// Replaceable in tests to avoid live network calls.
  @visibleForTesting
  static Future<Map<int, AnimeEpisode>> Function(int animeId, int page)? loader;

  /// Synchronously returns the cached page when already loaded this session.
  static Map<int, AnimeEpisode>? peekPage(int animeId, int episodeNumber) {
    final page = ((episodeNumber - 1) ~/ 100) + 1;
    return _resolved['$animeId:$page'];
  }

  /// Populates the session cache from an already-fetched Tenrai/Jikan episodes
  /// page (e.g. from `MalEpisodesPage.load`) so opening the episode sheet makes
  /// zero duplicate network requests.
  static void seedPage(int animeId, int page, List<AnimeEpisode> episodes) {
    if (episodes.isEmpty) return;
    final map = <int, AnimeEpisode>{
      for (final ep in episodes)
        if (ep.malId != null) ep.malId!: ep,
    };
    if (map.isEmpty) return;
    final key = '$animeId:$page';
    _resolved[key] = map;
    _pages[key] = Future<Map<int, AnimeEpisode>>.value(map);
  }

  static Future<Map<int, AnimeEpisode>> pageOf(int animeId, int episodeNumber) {
    final page = ((episodeNumber - 1) ~/ 100) + 1;
    final key = '$animeId:$page';
    final cached = _pages[key];
    if (cached != null) return cached;
    final future = _fetchPage(animeId, page);
    _pages[key] = future;
    future.then((map) {
      if (map.isEmpty) {
        _pages.remove(key);
      } else {
        _resolved[key] = map;
      }
    });
    return future;
  }

  static Future<Map<int, AnimeEpisode>> _fetchPage(int animeId, int page) async {
    try {
      if (loader != null) return await loader!(animeId, page);
      final res = await TenraiApi().getAnimeEpisodes(animeId, page: page);
      return {
        for (final ep in res.data)
          if (ep.malId != null) ep.malId!: ep,
      };
    } catch (_) {
      return const {};
    }
  }

  @visibleForTesting
  static void clearCache() {
    _pages.clear();
    _resolved.clear();
  }
}

/// Redesigned episode detail modal sheet: top close button + prev/next episode
/// pill switcher, full-width 16:9 thumbnail, title, romaji subtitle, metadata
/// line (`date · duration · ★ score`), and synopsis sourced from Tenrai
/// (`api.tenrai.org/v1/anime/{id}/episodes`) with graceful fallbacks.
Future<void> showEpisodeSheet(
  BuildContext context,
  int animeId,
  EpisodeEntry e, {
  MetaEpisode? meta,
  String? thumbnail,
  List<EpisodeEntry>? episodes,
  EpisodeExtras? extras,
}) {
  return showDraggableReadingSheet<void>(
    context: context,
    heightFraction: 0.86,
    fitContent: true,
    builder: (_, controls) => _EpisodeSheet(
      animeId: animeId,
      episode: e,
      meta: meta,
      thumbnail: thumbnail,
      episodes: episodes,
      extras: extras,
      controls: controls,
    ),
  );
}

class _EpisodeSheet extends StatefulWidget {
  final int animeId;
  final EpisodeEntry episode;
  final MetaEpisode? meta;
  final String? thumbnail;
  final List<EpisodeEntry>? episodes;
  final EpisodeExtras? extras;
  final ReadingSheetControls controls;

  const _EpisodeSheet({
    required this.animeId,
    required this.episode,
    required this.controls,
    this.meta,
    this.thumbnail,
    this.episodes,
    this.extras,
  });

  @override
  State<_EpisodeSheet> createState() => _EpisodeSheetState();
}

class _EpisodeSheetState extends State<_EpisodeSheet> {
  late final List<EpisodeEntry> _episodes;
  late int _index;
  final ScrollController _scrollController = ScrollController();
  final Map<int, Future<Map<int, AnimeEpisode>>> _pageFutures = {};

  EpisodeEntry get _current => _episodes[_index];

  @override
  void initState() {
    super.initState();
    final list = widget.episodes;
    if (list != null && list.isNotEmpty) {
      _episodes = list;
      final found = list.indexWhere((x) => x.number == widget.episode.number);
      _index = found >= 0 ? found : 0;
    } else {
      _episodes = [widget.episode];
      _index = 0;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  MetaEpisode? _metaFor(EpisodeEntry ep) =>
      widget.extras?.meta[ep.number] ?? (ep.number == widget.episode.number ? widget.meta : null);

  Future<Map<int, AnimeEpisode>> _pageFutureFor(EpisodeEntry ep) {
    final page = ((ep.number - 1) ~/ 100) + 1;
    return _pageFutures.putIfAbsent(
      page,
      () => TenraiEpisodesStore.pageOf(widget.animeId, ep.number),
    );
  }

  void _stepEpisode(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= _episodes.length) return;
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
    setState(() => _index = next);
  }

  String? _resolveSynopsis(EpisodeEntry ep, AnimeEpisode? tenrai) {
    final tenraiSynopsis = tenrai?.synopsis?.trim();
    if (tenraiSynopsis != null && tenraiSynopsis.isNotEmpty) return tenraiSynopsis;
    final metaOverview = _metaFor(ep)?.overview?.trim();
    if (metaOverview != null && metaOverview.isNotEmpty) return metaOverview;
    return null;
  }

  String _formatFullDate(BuildContext context, EpisodeEntry ep, AnimeEpisode? tenrai) {
    final locale = Localizations.localeOf(context).toString();
    final parsed =
        (tenrai?.aired != null ? DateTime.tryParse(tenrai!.aired!) : null) ?? ep.aired;
    if (parsed != null) {
      return DateFormat('MMM d, y', locale).format(parsed);
    }
    return ep.airedText;
  }

  int? _resolveTopicId(EpisodeEntry ep, AnimeEpisode? tenrai) {
    if (ep.topicId != null) return ep.topicId;
    final url = tenrai?.forumUrl;
    if (url == null || url.isEmpty) return null;
    final match = RegExp(r'topicid=(\d+)').firstMatch(url);
    return match == null ? null : int.tryParse(match.group(1)!);
  }

  bool _hideForums(BuildContext context) {
    try {
      return context.select((PreferencesBloc b) => b.state.content.hideForums);
    } on ProviderNotFoundException {
      return Preferences.content.hideForums;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hideForums = _hideForums(context);
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final ep = _current;
    final canPrev = _index > 0;
    final canNext = _index < _episodes.length - 1;
    final pillColor = isDark ? scheme.surfaceContainerHigh : scheme.surfaceContainerLowest;
    final syncPage = TenraiEpisodesStore.peekPage(widget.animeId, ep.number);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReadingSheetDragHeader(
          controls: widget.controls,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                child: Row(
                  children: [
                    Material(
                      color: pillColor,
                      elevation: isDark ? 0 : 1.5,
                      shadowColor: Colors.black26,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: widget.controls.dismiss,
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                    ),
                    const Spacer(),
                    if (_episodes.length > 1)
                      Material(
                        color: pillColor,
                        elevation: isDark ? 0 : 1.5,
                        shadowColor: Colors.black26,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: canPrev ? () => _stepEpisode(-1) : null,
                              child: SizedBox(
                                width: 44,
                                height: 40,
                                child: Icon(
                                  Icons.chevron_left_rounded,
                                  size: 22,
                                  color: canPrev
                                      ? scheme.onSurface
                                      : scheme.onSurface.withValues(alpha: 0.3),
                                ),
                              ),
                            ),
                            InkWell(
                              onTap: canNext ? () => _stepEpisode(1) : null,
                              child: SizedBox(
                                width: 44,
                                height: 40,
                                child: Icon(
                                  Icons.chevron_right_rounded,
                                  size: 22,
                                  color: canNext
                                      ? scheme.onSurface
                                      : scheme.onSurface.withValues(alpha: 0.3),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Flexible(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 240),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: FutureBuilder<Map<int, AnimeEpisode>>(
                  future: _pageFutureFor(ep),
                  initialData: syncPage,
                  builder: (context, snap) {
                    final pageMap = snap.data ?? syncPage;
                    final tenrai = pageMap?[ep.number];
                    final loading =
                        syncPage == null && snap.connectionState != ConnectionState.done;
                    final synopsis = _resolveSynopsis(ep, tenrai);
                    final meta = _metaFor(ep);
                    final extras = widget.extras ??
                        EpisodeExtras(meta: {if (meta != null) ep.number: meta});

                    final rawTitle = tenrai?.title?.trim();
                    final mainTitle = (rawTitle != null && rawTitle.isNotEmpty)
                        ? rawTitle
                        : extras.title(ep);

                    final subtitleCandidates = [
                      tenrai?.titleRomanji?.trim(),
                      ep.romaji.trim(),
                      tenrai?.titleJapanese?.trim(),
                      ep.japanese.trim(),
                    ];
                    String? subtitle;
                    for (final c in subtitleCandidates) {
                      if (c != null && c.isNotEmpty && c != mainTitle) {
                        subtitle = c;
                        break;
                      }
                    }

                    // Prefer meta.mywatchlist.goddivor.dev thumbnails over Tenrai.
                    final thumbUrl = meta?.thumbnail ??
                        widget.extras?.thumbnail(ep.number) ??
                        (ep.number == widget.episode.number ? widget.thumbnail : null) ??
                        tenrai?.imageUrl;
                    final fallbackCover = widget.extras?.cover;

                    final date = _formatFullDate(context, ep, tenrai);
                    final durationSec = tenrai?.duration;
                    final durationMin =
                        durationSec != null && durationSec > 0 ? (durationSec / 60).round() : null;
                    final score = tenrai?.score ?? ep.score;
                    final isFiller = (tenrai?.filler ?? false) || ep.filler;
                    final isRecap = (tenrai?.recap ?? false) || ep.recap;
                    final topicId = _resolveTopicId(ep, tenrai);

                    final metaTextStyle = theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontSize: 13.5,
                    );

                    final metaPieces = <InlineSpan>[
                      if (date.isNotEmpty) TextSpan(text: date),
                      if (durationMin != null)
                        TextSpan(text: S.current.Upv2_Filter_Min_Unit(durationMin)),
                      if (score != null)
                        WidgetSpan(
                          alignment: PlaceholderAlignment.middle,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.star_rounded,
                                size: 15,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 2),
                              Text(score.toStringAsFixed(1), style: metaTextStyle),
                            ],
                          ),
                        ),
                    ];

                    final separatedMeta = <InlineSpan>[];
                    for (var i = 0; i < metaPieces.length; i++) {
                      if (i > 0) separatedMeta.add(const TextSpan(text: ' · '));
                      separatedMeta.add(metaPieces[i]);
                    }

                    return SingleChildScrollView(
                      controller: _scrollController,
                      physics: widget.controls.bodyScrollPhysics,
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 24 + bottomInset),
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
                        switchInCurve: Curves.easeOut,
                        switchOutCurve: Curves.easeIn,
                        layoutBuilder: (currentChild, previousChildren) => Stack(
                          alignment: Alignment.topLeft,
                          children: [
                            ...previousChildren,
                            if (currentChild != null) currentChild,
                          ],
                        ),
                        child: KeyedSubtree(
                          key: ValueKey('ep-body-${ep.number}'),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (thumbUrl != null || fallbackCover != null) ...[
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(16),
                                  child: AspectRatio(
                                    aspectRatio: 16 / 9,
                                    child: thumbUrl != null
                                        ? AppImage(
                                            url: thumbUrl,
                                            fit: BoxFit.cover,
                                            placeholderColor: scheme.surfaceContainerHighest,
                                          )
                                        : EpisodePicture(
                                            url: null,
                                            fallbackUrl: fallbackCover,
                                            number: ep.number,
                                            width: double.infinity,
                                            height: double.infinity,
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 16),
                              ],
                              Text(
                                '${ep.number}. $mainTitle',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 20,
                                  height: 1.25,
                                ),
                              ),
                              if (subtitle != null) ...[
                                const SizedBox(height: 4),
                                Text(
                                  subtitle,
                                  style: theme.textTheme.bodyLarge?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontSize: 15,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                              if (separatedMeta.isNotEmpty || isFiller || isRecap) ...[
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    if (separatedMeta.isNotEmpty)
                                      Text.rich(
                                        TextSpan(style: metaTextStyle, children: separatedMeta),
                                      ),
                                    if (isFiller) _Tag(s.Ep_Filler, colors.warning),
                                    if (isRecap) _Tag(s.Ep_Recap, colors.warning),
                                  ],
                                ),
                              ],
                              const SizedBox(height: 18),
                              Text(
                                s.Ep_Synopsis,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w500,
                                  fontSize: 15.5,
                                ),
                              ),
                              const SizedBox(height: 8),
                              ConstrainedBox(
                                constraints: const BoxConstraints(minHeight: 88),
                                child: loading && synopsis == null
                                    ? Align(
                                        alignment: Alignment.topLeft,
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(999),
                                          child: const LinearProgressIndicator(minHeight: 3),
                                        ),
                                      )
                                    : Text(
                                        synopsis ?? s.Ep_No_Synopsis,
                                        style: theme.textTheme.bodyMedium?.copyWith(
                                          fontSize: 14.5,
                                          height: 1.48,
                                          color: synopsis == null
                                              ? scheme.onSurfaceVariant
                                              : scheme.onSurface.withValues(alpha: 0.92),
                                        ),
                                      ),
                              ),
                              if (!hideForums && topicId != null) ...[
                                const SizedBox(height: 18),
                                Material(
                                  color: pillColor,
                                  elevation: isDark ? 0 : 1.5,
                                  shadowColor: Colors.black26,
                                  shape: StadiumBorder(
                                    side: isDark
                                        ? BorderSide(
                                            color: scheme.outlineVariant.withValues(alpha: 0.3),
                                          )
                                        : BorderSide.none,
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () {
                                      Navigator.pop(context);
                                      gotoPage(
                                        context: context,
                                        newPage: ForumPostsScreen(
                                          topic: ForumTopicsData(
                                            id: topicId,
                                            title: mainTitle,
                                            numberOfPosts: ep.replies,
                                          ),
                                        ),
                                      );
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                        vertical: 11,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.forum_outlined,
                                            size: 18,
                                            color: scheme.onSurface,
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            s.Ep_Discussion,
                                            style: theme.textTheme.labelLarge?.copyWith(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                              color: scheme.onSurface,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 18,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
      ],
    );
  }
}
