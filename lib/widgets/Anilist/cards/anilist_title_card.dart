import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_media_page.dart' show openAnilistMediaPage;
import 'package:mywatchlist/services/api/Anilist/anilist_list_service.dart' show anilistStatus;
import 'package:mywatchlist/services/api/Anilist/anilist_media.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_people_service.dart' show AnilistPeopleMedia;
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Anilist/cards/anilist_quick_add_flow.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_result_tiles.dart' show anilistScoreRole;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart' show listStatusIcon;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

export 'package:mywatchlist/widgets/Anilist/cards/anilist_quick_add_flow.dart'
    show AnilistCardEnvironment, AnilistCardScope, AnilistCardTitle, anilistAddOrEdit;

// One NumberFormat per locale: a card is built many times while a row scrolls.
final Map<String, NumberFormat> _compact = {};
final Map<String, NumberFormat> _percent = {};
String _compactOf(int n) => _compact.putIfAbsent(Intl.getCurrentLocale(), NumberFormat.compact).format(n);
String _percentOf(int score) =>
    _percent.putIfAbsent(Intl.getCurrentLocale(), NumberFormat.percentPattern).format(score / 100);

/// How an [AnilistTitleCard] is drawn (MyAnimeList's home card `DisplaySubType`).
enum AnilistTitleCardLayout {
  /// The cover with the title over a bottom scrim, AniList's score and popularity top-start,
  /// an optional band along the top, an optional progress bar, and the status / "+" corner
  /// bottom-end (MyAnimeList's compact home card).
  compact,

  /// The cover, a bar with the score and the status button (short status, your score), then
  /// the title and an optional line under it (MyAnimeList's comfortable card).
  comfortable,
}

/// The status of a card's title: the list status cache (AniList's, fed by every list read
/// and every edit) first, else the status the query brought ([fallback], AniList's
/// `mediaListEntry.status`), unless the title was removed this session.
CachedListStatus? anilistCardEntry({
  required int id,
  required String category,
  required CachedListStatus? cached,
  String? fallback,
  ListStatusCache? cache,
}) {
  if (cached != null) return cached;
  if ((cache ?? ListStatusCache.instance).isRemoved(id, category: category, tracker: AccountType.anilist)) {
    return null;
  }
  final status = anilistStatus(fallback);
  if (status == null) return null;
  return CachedListStatus(status: status.malValue(isAnime: category != 'manga'), repeating: fallback == 'REPEATING');
}

/// The one AniList title card: Home rows, the season page, the people pages (and Explore,
/// Search, the title page rows). Drawn like MyAnimeList's home card with its status corner:
/// "+" when the title is not on the user's list (a tap adds it with the status for added
/// titles, or opens the AniList editor, see [anilistAddOrEdit]), the status colour and icon
/// when it is. The status comes from the shared list status cache, so the corner follows an
/// edit made anywhere; nothing is asked to show it. Signed out, there is no corner.
class AnilistTitleCard extends StatelessWidget {
  final AnilistCardTitle title;

  /// AniList's score, 0-100.
  final int? score;
  final int? popularity;

  /// Text of the top band (air time, next episode, countdown).
  final String? band;

  /// Watched part (0-1), drawn along the top of the cover.
  final double? progress;

  /// The user's AniList status the query brought (`mediaListEntry.status`), used until the
  /// status cache knows the title.
  final String? listStatus;

  /// Replaces the status corner (e.g. the "mark watched" tick of Up next).
  final Widget? action;

  /// Shows the status / "+" corner (signed in only).
  final bool showStatus;

  /// One line under the title (comfortable layout: a role, a year, why it is recommended).
  final String? subtitle;
  final AnilistTitleCardLayout layout;

  /// Opens the AniList title page by default.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  static const double radius = 6;

  const AnilistTitleCard({
    super.key,
    required this.title,
    this.score,
    this.popularity,
    this.band,
    this.progress,
    this.listStatus,
    this.action,
    this.showStatus = true,
    this.subtitle,
    this.layout = AnilistTitleCardLayout.compact,
    this.onTap,
    this.onLongPress,
  });

  /// The card of a catalogue title ([AnilistMedia]).
  factory AnilistTitleCard.media(
    AnilistMedia media, {
    Key? key,
    String? band,
    String? subtitle,
    String? listStatus,
    AnilistTitleCardLayout layout = AnilistTitleCardLayout.compact,
    VoidCallback? onTap,
  }) =>
      AnilistTitleCard(
        key: key,
        title: AnilistCardTitle(
          id: media.id,
          category: media.category,
          title: media.title,
          coverUrl: media.coverUrl,
          format: media.format,
          total: media.isAnime ? media.episodes : media.chapters,
        ),
        score: media.score == null ? null : (media.score! * 10).round(),
        popularity: media.popularity,
        band: band,
        subtitle: subtitle,
        listStatus: listStatus,
        layout: layout,
        onTap: onTap,
      );

  /// The card of a title of a character, staff or studio page.
  factory AnilistTitleCard.people(
    AnilistPeopleMedia media, {
    Key? key,
    String? subtitle,
    AnilistTitleCardLayout layout = AnilistTitleCardLayout.comfortable,
    VoidCallback? onTap,
  }) =>
      AnilistTitleCard(
        key: key,
        title: AnilistCardTitle(
          id: media.id,
          category: media.category,
          title: media.title,
          coverUrl: media.coverUrl,
          format: media.format,
        ),
        score: media.score,
        popularity: media.popularity,
        listStatus: media.listStatus,
        subtitle: subtitle,
        layout: layout,
        onTap: onTap,
      );

  /// The card of a row of the user's list.
  factory AnilistTitleCard.entry(
    ListEntryView e, {
    Key? key,
    String? band,
    double? progress,
    Widget? action,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
  }) =>
      AnilistTitleCard(
        key: key,
        title: AnilistCardTitle(id: e.id, category: e.category, title: e.title, coverUrl: e.imageUrl, total: e.total),
        score: e.meanScore == null ? null : (e.meanScore! * 10).round(),
        popularity: e.popularity,
        band: band,
        progress: progress,
        action: action,
        onTap: onTap,
        onLongPress: onLongPress,
      );

  void _open(BuildContext context) => onTap != null
      ? onTap!()
      : openAnilistMediaPage(context, id: title.id, title: title.title, coverUrl: title.coverUrl);

  @override
  Widget build(BuildContext context) {
    final env = AnilistCardScope.of(context);
    final corner = showStatus && action == null && env.signedIn;
    return switch (layout) {
      AnilistTitleCardLayout.compact => _compact(context, corner),
      AnilistTitleCardLayout.comfortable => _comfortable(context, corner),
    };
  }

  Widget _compact(BuildContext context, bool corner) {
    final tokens = AppColors.of(context);
    final band = this.band;
    final progress = this.progress;
    final badgeTop = band != null ? 22.0 : 6.0;
    return Padding(
      padding: const EdgeInsets.only(top: 4, left: 6, right: 6),
      child: Stack(
        fit: StackFit.expand,
        children: [
          _Cover(title: title, radius: BorderRadius.circular(radius)),
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            height: 84,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(radius)),
                  gradient: tokens.bottomScrimGradient,
                ),
              ),
            ),
          ),
          if (band != null) _Band(text: band),
          if (progress != null)
            PositionedDirectional(
              top: band != null ? 20 : 0,
              start: 2,
              end: 2,
              height: 3,
              child: IgnorePointer(child: _ProgressLine(value: progress.clamp(0.0, 1.0))),
            ),
          if (score != null || (popularity ?? 0) > 0)
            PositionedDirectional(
              top: badgeTop,
              start: 5,
              child: AnilistScoreBadge(score: score, popularity: popularity),
            ),
          _Tap(label: title.title, onTap: () => _open(context), onLongPress: onLongPress),
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: IgnorePointer(
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(6, 0, 6, 6),
                      child: Text(
                        title.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: tokens.onImageScrim, fontSize: 14, height: 1.2),
                      ),
                    ),
                  ),
                ),
                if (action != null)
                  action!
                else if (corner)
                  _EntryScope(
                    title: title,
                    fallback: listStatus,
                    builder: (context, entry, busy) => AnilistCardStatusButton(
                      entry: entry,
                      isAnime: title.isAnime,
                      busy: busy,
                      radius: radius,
                      onPressed: () => anilistAddOrEdit(context, title),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _comfortable(BuildContext context, bool corner) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final subtitle = this.subtitle;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                _Cover(
                  title: title,
                  radius: corner
                      ? const BorderRadius.vertical(top: Radius.circular(radius))
                      : BorderRadius.circular(radius),
                ),
                if (band != null) _Band(text: band!),
                if (!corner && (score != null || (popularity ?? 0) > 0))
                  PositionedDirectional(
                    top: band != null ? 22 : 6,
                    start: 5,
                    child: AnilistScoreBadge(score: score, popularity: popularity),
                  ),
                _Tap(label: title.title, onTap: () => _open(context), onLongPress: onLongPress),
              ],
            ),
          ),
          if (corner)
            SizedBox(
              height: 30,
              child: Material(
                color: scheme.surfaceContainerHigh,
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(radius)),
                child: Row(
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(start: 8, end: 4),
                        child: _BarScore(score: score),
                      ),
                    ),
                    _EntryScope(
                      title: title,
                      fallback: listStatus,
                      builder: (context, entry, busy) => _BarStatusButton(
                        entry: entry,
                        isAnime: title.isAnime,
                        busy: busy,
                        onPressed: () => anilistAddOrEdit(context, title),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              title.title,
              maxLines: subtitle == null ? 2 : 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w400),
            ),
          ),
          if (subtitle != null && subtitle.isNotEmpty)
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}

class _Cover extends StatelessWidget {
  final AnilistCardTitle title;
  final BorderRadius radius;

  const _Cover({required this.title, required this.radius});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppImage(
      url: title.coverUrl,
      borderRadius: radius,
      placeholderColor: scheme.surfaceContainerHighest,
      errorWidget: (_) => DecoratedBox(
        decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: radius),
        child: Center(
          child: Icon(title.isAnime ? Icons.movie_outlined : Icons.menu_book_outlined, color: scheme.onSurfaceVariant),
        ),
      ),
    );
  }
}

class _Tap extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const _Tap({required this.label, required this.onTap, this.onLongPress});

  @override
  Widget build(BuildContext context) => Positioned.fill(
        child: Semantics(
          button: true,
          label: label,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(AnilistTitleCard.radius),
              splashColor: AppColors.imageSplash,
              highlightColor: AppColors.imageHighlight,
              onTap: onTap,
              onLongPress: onLongPress,
            ),
          ),
        ),
      );
}

class _Band extends StatelessWidget {
  final String text;

  const _Band({required this.text});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    return PositionedDirectional(
      top: 0,
      start: 0,
      end: 0,
      height: 20,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tokens.imageScrim,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(AnilistTitleCard.radius)),
          ),
          child: Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(text, maxLines: 1, style: TextStyle(color: tokens.onImageScrim, fontSize: 10)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The watched part on a thin track, painted (no clip, no progress widget per card).
class _ProgressLine extends StatelessWidget {
  final double value;

  const _ProgressLine({required this.value});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    return CustomPaint(
      painter: _ProgressPainter(
        value: value,
        track: tokens.onImageScrim.withValues(alpha: 0.4),
        color: tokens.completed.container,
        direction: Directionality.of(context),
      ),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  final double value;
  final Color track;
  final Color color;
  final TextDirection direction;

  const _ProgressPainter({required this.value, required this.track, required this.color, required this.direction});

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    void bar(double f, Color c) {
      final w = size.width * f;
      final left = direction == TextDirection.rtl ? size.width - w : 0.0;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(left, 0, w, size.height), r), Paint()..color = c);
    }

    bar(1, track);
    bar(value, color);
  }

  @override
  bool shouldRepaint(_ProgressPainter old) =>
      old.value != value || old.track != track || old.color != color || old.direction != direction;
}

/// AniList's score (a percentage in anilist.co's colours) and popularity on a cover, like
/// MyAnimeList's score and members badge.
class AnilistScoreBadge extends StatelessWidget {
  final int? score;
  final int? popularity;

  const AnilistScoreBadge({super.key, this.score, this.popularity});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    final soft = tokens.onImageScrim.withValues(alpha: 0.75);
    final text = TextStyle(color: tokens.onImageScrim, fontSize: 11, fontWeight: FontWeight.w500, height: 1.1);
    final score = this.score;
    final popularity = this.popularity;
    final showPopularity = popularity != null && popularity > 0;
    return IgnorePointer(
      child: DecoratedBox(
        decoration:
            BoxDecoration(color: tokens.imageScrim, borderRadius: BorderRadius.circular(AnilistTitleCard.radius)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (score != null) ...[
                Icon(Icons.sentiment_satisfied_alt_rounded, size: 12, color: anilistScoreRole(context, score).container),
                const SizedBox(width: 2),
                Text(_percentOf(score), style: text),
              ],
              if (score != null && showPopularity) const SizedBox(width: 6),
              if (showPopularity) ...[
                Icon(Icons.people_alt_outlined, size: 11, color: soft),
                const SizedBox(width: 2),
                Text(_compactOf(popularity), style: text),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _BarScore extends StatelessWidget {
  final int? score;

  const _BarScore({this.score});

  @override
  Widget build(BuildContext context) {
    final score = this.score;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.sentiment_satisfied_alt_rounded,
              size: 14,
              color: score == null ? Theme.of(context).colorScheme.onSurfaceVariant : anilistScoreRole(context, score).color),
          const SizedBox(width: 3),
          Text(score == null ? '-' : _percentOf(score), style: const TextStyle(fontSize: 11.5)),
        ],
      ),
    );
  }
}

String _semantics(CachedListStatus? entry, bool isAnime) {
  final status = ListEntryStatus.fromMal(entry?.status);
  if (status == null) return S.current.Alfc_Add_To_List;
  return S.current.Card_Edit_Status(status.label(isAnime: isAnime));
}

/// The status corner of a compact AniList card (MyAnimeList's `CardEditButton`): "+" on the
/// image scrim off the list, the status colour and icon on it.
class AnilistCardStatusButton extends StatelessWidget {
  final CachedListStatus? entry;
  final bool isAnime;
  final bool busy;
  final double radius;
  final VoidCallback onPressed;

  const AnilistCardStatusButton({
    super.key,
    required this.entry,
    required this.isAnime,
    required this.onPressed,
    this.busy = false,
    this.radius = AnilistTitleCard.radius,
    this.size = 30,
  });

  /// Side of the square button.
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    final role = tokens.statusOf(entry?.repeating == true ? 'repeating' : entry?.status);
    final background = role?.container ?? tokens.imageScrim;
    final foreground = role?.onContainer ?? tokens.onImageScrim;
    final status = ListEntryStatus.fromMal(entry?.status);
    return Semantics(
      button: true,
      label: _semantics(entry, isAnime),
      excludeSemantics: true,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadiusDirectional.only(
            topStart: Radius.circular(radius * 2),
            bottomEnd: Radius.circular(radius),
          ),
        ),
        child: InkWell(
          onTap: busy ? null : onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(
              child: busy && entry == null
                  ? SizedBox.square(
                      dimension: 14, child: CircularProgressIndicator(strokeWidth: 2, color: foreground))
                  : Icon(listStatusIcon(status, repeating: entry?.repeating ?? false), size: 16, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}

/// The status button of the comfortable bar: your score, the short status and its icon.
class _BarStatusButton extends StatelessWidget {
  final CachedListStatus? entry;
  final bool isAnime;
  final bool busy;
  final VoidCallback onPressed;

  const _BarStatusButton({required this.entry, required this.isAnime, required this.busy, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final role = AppColors.of(context).statusOf(entry?.repeating == true ? 'repeating' : entry?.status);
    final background = role?.container ?? scheme.surfaceContainerHighest;
    final foreground = role?.onContainer ?? scheme.onSurfaceVariant;
    final status = ListEntryStatus.fromMal(entry?.status);
    final score = entry?.score ?? 0;
    return Semantics(
      button: true,
      label: _semantics(entry, isAnime),
      excludeSemantics: true,
      child: Material(
        color: background,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadiusDirectional.only(bottomEnd: Radius.circular(AnilistTitleCard.radius)),
        ),
        child: InkWell(
          onTap: busy ? null : onPressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: SizedBox(
              height: double.infinity,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (score > 0) ...[
                    Icon(Icons.star_rounded, size: 13, color: foreground),
                    Text('$score ', style: TextStyle(fontSize: 12, color: foreground)),
                  ],
                  if (status != null) ...[
                    Text(
                      status.shortLabel(isAnime: isAnime),
                      maxLines: 1,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: foreground),
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (busy && entry == null)
                    SizedBox.square(dimension: 12, child: CircularProgressIndicator(strokeWidth: 2, color: foreground))
                  else
                    Icon(listStatusIcon(status, repeating: entry?.repeating ?? false), size: 14, color: foreground),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The status / "+" corner of [title] alone, for a cover that is not an [AnilistTitleCard]
/// (a list row of a people page): nothing signed out.
class AnilistCardCorner extends StatelessWidget {
  final AnilistCardTitle title;

  /// The status the query brought (`mediaListEntry.status`).
  final String? listStatus;
  final double size;
  final double radius;

  const AnilistCardCorner({
    super.key,
    required this.title,
    this.listStatus,
    this.size = 30,
    this.radius = AnilistTitleCard.radius,
  });

  @override
  Widget build(BuildContext context) {
    if (!AnilistCardScope.of(context).signedIn) return const SizedBox.shrink();
    return _EntryScope(
      title: title,
      fallback: listStatus,
      builder: (context, entry, busy) => AnilistCardStatusButton(
        entry: entry,
        isAnime: title.isAnime,
        busy: busy,
        size: size,
        radius: radius,
        onPressed: () => anilistAddOrEdit(context, title),
      ),
    );
  }
}

/// Follows the list status of one title in the status cache (and whether an add or an edit of
/// it is on the way), so only the corner rebuilds when it changes.
class _EntryScope extends StatefulWidget {
  final AnilistCardTitle title;
  final String? fallback;
  final Widget Function(BuildContext context, CachedListStatus? entry, bool busy) builder;

  const _EntryScope({required this.title, required this.builder, this.fallback});

  @override
  State<_EntryScope> createState() => _EntryScopeState();
}

class _EntryScopeState extends State<_EntryScope> {
  ListStatusCache? _cache;
  ValueListenable<CachedListStatus?>? _watch;

  String get _key => '${widget.title.category}:${widget.title.id}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cache = AnilistCardScope.of(context).cache;
    if (!identical(cache, _cache)) {
      _cache = cache;
      _subscribe();
    }
  }

  void _subscribe() {
    _watch?.removeListener(_changed);
    _watch = _cache!.watch(widget.title.id, category: widget.title.category, tracker: AccountType.anilist)
      ..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    anilistCardBusy.addListener(_busyChanged);
  }

  bool _busy = false;

  void _busyChanged() {
    final busy = anilistCardBusy.value.contains(_key);
    if (busy != _busy && mounted) setState(() => _busy = busy);
  }

  @override
  void didUpdateWidget(_EntryScope old) {
    super.didUpdateWidget(old);
    if (old.title.id != widget.title.id || old.title.category != widget.title.category) {
      _subscribe();
      _busy = anilistCardBusy.value.contains(_key);
    }
  }

  @override
  void dispose() {
    _watch?.removeListener(_changed);
    anilistCardBusy.removeListener(_busyChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entry = anilistCardEntry(
      id: widget.title.id,
      category: widget.title.category,
      cached: _watch?.value,
      fallback: widget.fallback,
      cache: _cache,
    );
    return widget.builder(context, entry, _busy);
  }
}

// ---------------------------------------------------------------------------------------------
// Rows and grids
// ---------------------------------------------------------------------------------------------

/// A lazy horizontal row of title cards with MyAnimeList's home row metrics: [cardHeight] tall
/// with 8 of padding, each card [cardWidth] wide plus 12 of side padding.
class AnilistTitleRow extends StatelessWidget {
  final int itemCount;
  final double cardWidth;
  final double cardHeight;
  final IndexedWidgetBuilder itemBuilder;

  const AnilistTitleRow({
    super.key,
    required this.itemCount,
    required this.cardWidth,
    required this.cardHeight,
    required this.itemBuilder,
  });

  /// A row of catalogue titles; a tap opens the AniList title page. [band] writes the top band
  /// of a card, [subtitle] nothing in the compact layout.
  factory AnilistTitleRow.media(
    List<AnilistMedia> items, {
    Key? key,
    required double cardWidth,
    required double cardHeight,
    String? Function(AnilistMedia media)? band,
  }) =>
      AnilistTitleRow(
        key: key,
        itemCount: items.length,
        cardWidth: cardWidth,
        cardHeight: cardHeight,
        itemBuilder: (context, i) => AnilistTitleCard.media(
          items[i],
          key: ValueKey('${items[i].category}:${items[i].id}'),
          band: band?.call(items[i]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      height: cardHeight,
      padding: const EdgeInsets.all(8),
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: itemCount,
        itemExtent: cardWidth + 12,
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        itemBuilder: (context, i) => RepaintBoundary(child: itemBuilder(context, i)),
      ),
    );
  }
}

/// The grid delegate of title cards: cells at most [maxWidth] wide, [aspect] = width / height
/// of a cell (the comfortable layout adds its bar and title under the cover).
SliverGridDelegate anilistTitleGridDelegate({
  double maxWidth = 140,
  double aspect = 0.52,
  double spacing = 4,
}) =>
    SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: maxWidth,
      childAspectRatio: aspect,
      crossAxisSpacing: spacing,
      mainAxisSpacing: spacing,
    );

/// A lazy grid of title cards (season page, people pages).
class AnilistTitleSliverGrid extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final SliverGridDelegate? gridDelegate;
  final EdgeInsetsGeometry padding;

  const AnilistTitleSliverGrid({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.gridDelegate,
    this.padding = const EdgeInsets.all(8),
  });

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: padding,
        sliver: SliverGrid.builder(
          gridDelegate: gridDelegate ?? anilistTitleGridDelegate(),
          itemCount: itemCount,
          itemBuilder: (context, i) => RepaintBoundary(child: itemBuilder(context, i)),
        ),
      );
}
