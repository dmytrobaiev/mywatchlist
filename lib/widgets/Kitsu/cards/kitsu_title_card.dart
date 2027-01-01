import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuMediaKind, KitsuMediaRef;
import 'package:mywatchlist/services/api/Kitsu/kitsu_media.dart' show KitsuMedia;
import 'package:mywatchlist/user/list_cache/list_status_cache.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_quick_add_flow.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_user_list_adapter.dart' show kitsuStatusShortLabel;
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_rows.dart' show kitsuStatusLabel;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart' show listStatusIcon;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

export 'package:mywatchlist/widgets/Kitsu/cards/kitsu_quick_add_flow.dart'
    show KitsuCardEditor, KitsuCardEnvironment, KitsuCardScope, KitsuCardTitle, kitsuAddOrEdit, kitsuCardBusy;

// One NumberFormat per locale: a card is built many times while a row scrolls.
final Map<String, NumberFormat> _compact = {};
final Map<String, NumberFormat> _percent = {};
String _compactOf(int n) => _compact.putIfAbsent(Intl.getCurrentLocale(), NumberFormat.compact).format(n);
String _percentOf(int score) =>
    _percent.putIfAbsent(Intl.getCurrentLocale(), NumberFormat.percentPattern).format(score / 100);

/// The colour of a Kitsu approval percentage (0-100).
AppColorRole kitsuScoreRole(BuildContext context, int score) {
  final colors = AppColors.of(context);
  if (score < 50) return colors.danger;
  if (score < 75) return colors.warning;
  return colors.success;
}

/// How a [KitsuTitleCard] is drawn (MyAnimeList's home card `DisplaySubType`).
enum KitsuTitleCardLayout {
  /// The cover with the title over a bottom scrim, Kitsu's approval and members top-start,
  /// an optional band along the top, an optional progress bar, and the status / "+" corner
  /// bottom-end (MyAnimeList's compact home card).
  compact,

  /// The cover, a bar with the score and the status button (short status, your score), then
  /// the title and an optional line under it (MyAnimeList's comfortable card).
  comfortable,
}

/// The status of a card's title: the list status cache (Kitsu's, fed by every library read
/// and every edit) first, else the status the query brought ([fallback], e.g. a GraphQL
/// `myLibraryEntry.status`), unless the title was removed this session.
CachedListStatus? kitsuCardEntry({
  required int id,
  required String category,
  required CachedListStatus? cached,
  ListEntryStatus? fallback,
  ListStatusCache? cache,
}) {
  if (cached != null) return cached;
  if ((cache ?? ListStatusCache.instance).isRemoved(id, category: category, tracker: AccountType.kitsu)) {
    return null;
  }
  if (fallback == null) return null;
  return CachedListStatus(status: fallback.malValue(isAnime: category != 'manga'));
}

/// The one Kitsu title card: Home rows, Explore, Search, the people pages, the title page rows.
/// Drawn like MyAnimeList's home card with its status corner: "+" when the title is not in the
/// user's library (a tap adds it with the status for added titles, or opens the Kitsu edit
/// sheet, see [kitsuAddOrEdit]), the status colour and icon when it is. The status comes from
/// the shared list status cache, so the corner follows an edit made anywhere; nothing is asked
/// to show it. Signed out, there is no corner.
class KitsuTitleCard extends StatelessWidget {
  final KitsuCardTitle title;

  /// Kitsu's approval (`averageRating`), 0-100.
  final int? score;

  /// Members (`userCount`).
  final int? popularity;

  /// Text of the top band (air time, next episode, countdown).
  final String? band;

  /// Watched part (0-1), drawn along the top of the cover.
  final double? progress;

  /// The user's Kitsu status the query brought, used until the status cache knows the title.
  final ListEntryStatus? listStatus;

  /// Replaces the status corner (e.g. the "mark watched" tick of Up next).
  final Widget? action;

  /// Shows the status / "+" corner (signed in only).
  final bool showStatus;

  /// One line under the title (comfortable layout: a role, a year, why it is recommended).
  final String? subtitle;
  final KitsuTitleCardLayout layout;

  /// Opens the Kitsu title page by default.
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  static const double radius = 6;

  const KitsuTitleCard({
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
    this.layout = KitsuTitleCardLayout.compact,
    this.onTap,
    this.onLongPress,
  });

  /// The card of a catalogue title ([KitsuMedia], JSON:API).
  factory KitsuTitleCard.media(
    KitsuMedia media, {
    Key? key,
    String? band,
    String? subtitle,
    ListEntryStatus? listStatus,
    KitsuTitleCardLayout layout = KitsuTitleCardLayout.compact,
    VoidCallback? onTap,
  }) =>
      KitsuTitleCard(
        key: key,
        title: KitsuCardTitle(
          id: media.id,
          category: media.category,
          title: media.title,
          posterUrl: media.largePosterUrl ?? media.posterUrl,
          subtype: media.subtype,
          total: media.total,
        ),
        score: media.meanScore == null ? null : (media.meanScore! * 10).round(),
        popularity: media.userCount,
        band: band,
        subtitle: subtitle,
        listStatus: listStatus,
        layout: layout,
        onTap: onTap,
      );

  /// The card of a title a GraphQL answer points at ([KitsuMediaRef]: a relation, a favourite,
  /// a character's or a person's title). [score] and [popularity] when the query asked them.
  factory KitsuTitleCard.ref(
    KitsuMediaRef ref, {
    Key? key,
    int? score,
    int? popularity,
    int total = 0,
    String? subtitle,
    ListEntryStatus? listStatus,
    KitsuTitleCardLayout layout = KitsuTitleCardLayout.comfortable,
    VoidCallback? onTap,
  }) =>
      KitsuTitleCard(
        key: key,
        title: KitsuCardTitle(
          id: int.tryParse(ref.id) ?? 0,
          category: ref.kind == KitsuMediaKind.manga ? 'manga' : 'anime',
          title: ref.titles.display,
          posterUrl: ref.poster?.url,
          total: total,
        ),
        score: score,
        popularity: popularity,
        subtitle: subtitle,
        listStatus: listStatus,
        layout: layout,
        onTap: onTap,
      );

  /// The card of a row of the user's library.
  factory KitsuTitleCard.entry(
    ListEntryView e, {
    Key? key,
    String? band,
    double? progress,
    Widget? action,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
  }) =>
      KitsuTitleCard(
        key: key,
        title: KitsuCardTitle(
          id: e.id,
          category: e.category,
          title: e.title,
          posterUrl: e.largeImageUrl ?? e.imageUrl,
          subtype: e.mediaType,
          total: e.total,
        ),
        score: e.meanScore == null ? null : (e.meanScore! * 10).round(),
        popularity: e.members,
        band: band,
        progress: progress,
        action: action,
        listStatus: e.status,
        onTap: onTap,
        onLongPress: onLongPress,
      );

  void _open(BuildContext context) => onTap != null
      ? onTap!()
      : openKitsuTitle(context, kind: title.kind, id: '${title.id}', title: title.title, posterUrl: title.posterUrl);

  @override
  Widget build(BuildContext context) {
    final env = KitsuCardScope.of(context);
    final corner = showStatus && action == null && env.signedIn;
    return switch (layout) {
      KitsuTitleCardLayout.compact => _compact(context, corner),
      KitsuTitleCardLayout.comfortable => _comfortable(context, corner),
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
              child: KitsuScoreBadge(score: score, popularity: popularity),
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
                    builder: (context, entry, busy) => KitsuCardStatusButton(
                      entry: entry,
                      isAnime: title.isAnime,
                      busy: busy,
                      radius: radius,
                      onPressed: () => kitsuAddOrEdit(context, title),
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
                    child: KitsuScoreBadge(score: score, popularity: popularity),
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
                        onPressed: () => kitsuAddOrEdit(context, title),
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
  final KitsuCardTitle title;
  final BorderRadius radius;

  const _Cover({required this.title, required this.radius});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AppImage(
      url: title.posterUrl,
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
              borderRadius: BorderRadius.circular(KitsuTitleCard.radius),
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
            borderRadius: const BorderRadius.vertical(top: Radius.circular(KitsuTitleCard.radius)),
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

/// Kitsu's approval (a percentage) and members on a cover, like MyAnimeList's score and members
/// badge.
class KitsuScoreBadge extends StatelessWidget {
  final int? score;
  final int? popularity;

  const KitsuScoreBadge({super.key, this.score, this.popularity});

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
            BoxDecoration(color: tokens.imageScrim, borderRadius: BorderRadius.circular(KitsuTitleCard.radius)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (score != null) ...[
                Icon(Icons.favorite_rounded, size: 12, color: kitsuScoreRole(context, score).container),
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
          Icon(Icons.favorite_rounded,
              size: 14,
              color: score == null ? Theme.of(context).colorScheme.onSurfaceVariant : kitsuScoreRole(context, score).color),
          const SizedBox(width: 3),
          Text(score == null ? '-' : _percentOf(score), style: const TextStyle(fontSize: 11.5)),
        ],
      ),
    );
  }
}

String _semantics(CachedListStatus? entry, bool isAnime) {
  final status = ListEntryStatus.fromMal(entry?.status);
  if (status == null) return S.current.Kr_Add_To_Library;
  return S.current.Card_Edit_Status(kitsuStatusLabel(status, isAnime: isAnime));
}

/// The status corner of a compact Kitsu card (MyAnimeList's `CardEditButton`): "+" on the
/// image scrim off the list, the status colour and icon on it.
class KitsuCardStatusButton extends StatelessWidget {
  final CachedListStatus? entry;
  final bool isAnime;
  final bool busy;
  final double radius;
  final VoidCallback onPressed;

  const KitsuCardStatusButton({
    super.key,
    required this.entry,
    required this.isAnime,
    required this.onPressed,
    this.busy = false,
    this.radius = KitsuTitleCard.radius,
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
          borderRadius: BorderRadiusDirectional.only(bottomEnd: Radius.circular(KitsuTitleCard.radius)),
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
                      kitsuStatusShortLabel(status, isAnime: isAnime),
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

/// The status / "+" corner of [title] alone, for a cover that is not a [KitsuTitleCard]
/// (a list row of a people page): nothing signed out.
class KitsuCardCorner extends StatelessWidget {
  final KitsuCardTitle title;

  /// The status the query brought.
  final ListEntryStatus? listStatus;
  final double size;
  final double radius;

  const KitsuCardCorner({
    super.key,
    required this.title,
    this.listStatus,
    this.size = 30,
    this.radius = KitsuTitleCard.radius,
  });

  @override
  Widget build(BuildContext context) {
    if (!KitsuCardScope.of(context).signedIn) return const SizedBox.shrink();
    return _EntryScope(
      title: title,
      fallback: listStatus,
      builder: (context, entry, busy) => KitsuCardStatusButton(
        entry: entry,
        isAnime: title.isAnime,
        busy: busy,
        size: size,
        radius: radius,
        onPressed: () => kitsuAddOrEdit(context, title),
      ),
    );
  }
}

/// Follows the list status of one title in the status cache (and whether an add or an edit of
/// it is on the way), so only the corner rebuilds when it changes.
class _EntryScope extends StatefulWidget {
  final KitsuCardTitle title;
  final ListEntryStatus? fallback;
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
    final cache = KitsuCardScope.of(context).cache;
    if (!identical(cache, _cache)) {
      _cache = cache;
      _subscribe();
    }
  }

  void _subscribe() {
    _watch?.removeListener(_changed);
    _watch = _cache!.watch(widget.title.id, category: widget.title.category, tracker: AccountType.kitsu)
      ..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    kitsuCardBusy.addListener(_busyChanged);
  }

  bool _busy = false;

  void _busyChanged() {
    final busy = kitsuCardBusy.value.contains(_key);
    if (busy != _busy && mounted) setState(() => _busy = busy);
  }

  @override
  void didUpdateWidget(_EntryScope old) {
    super.didUpdateWidget(old);
    if (old.title.id != widget.title.id || old.title.category != widget.title.category) {
      _subscribe();
      _busy = kitsuCardBusy.value.contains(_key);
    }
  }

  @override
  void dispose() {
    _watch?.removeListener(_changed);
    kitsuCardBusy.removeListener(_busyChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final entry = kitsuCardEntry(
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
class KitsuTitleRow extends StatelessWidget {
  final int itemCount;
  final double cardWidth;
  final double cardHeight;
  final IndexedWidgetBuilder itemBuilder;

  const KitsuTitleRow({
    super.key,
    required this.itemCount,
    required this.cardWidth,
    required this.cardHeight,
    required this.itemBuilder,
  });

  /// A row of catalogue titles; a tap opens the Kitsu title page. [band] writes the top band
  /// of a card, [subtitle] nothing in the compact layout.
  factory KitsuTitleRow.media(
    List<KitsuMedia> items, {
    Key? key,
    required double cardWidth,
    required double cardHeight,
    String? Function(KitsuMedia media)? band,
  }) =>
      KitsuTitleRow(
        key: key,
        itemCount: items.length,
        cardWidth: cardWidth,
        cardHeight: cardHeight,
        itemBuilder: (context, i) => KitsuTitleCard.media(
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
SliverGridDelegate kitsuTitleGridDelegate({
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
class KitsuTitleSliverGrid extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final SliverGridDelegate? gridDelegate;
  final EdgeInsetsGeometry padding;

  const KitsuTitleSliverGrid({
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
          gridDelegate: gridDelegate ?? kitsuTitleGridDelegate(),
          itemCount: itemCount,
          itemBuilder: (context, i) => RepaintBoundary(child: itemBuilder(context, i)),
        ),
      );
}
