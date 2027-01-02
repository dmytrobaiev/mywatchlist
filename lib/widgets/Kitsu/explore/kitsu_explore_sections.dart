import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_browse_screen.dart';
import 'package:mywatchlist/pages/Kitsu/kitsu_forum_page.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_catalog.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_explore_feed.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/calendar/kitsu_calendar_page.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_categories.dart';
import 'package:mywatchlist/widgets/Kitsu/explore/kitsu_explore_ui.dart';
import 'package:mywatchlist/widgets/Kitsu/kitsu_open.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_rows.dart' show kitsuStatusLabel;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart' show PlainButton, ShadowButton;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart' show ListEntryStatus;
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

/// The first year of the season picker.
const int kKitsuFirstYear = 1940;

/// The seasonal picker of MyAnimeList's Explore page: a row of years, the four seasons under
/// it, then "Search by season" (the titles of the picked season) and "Weekly anime" (the Kitsu
/// calendar). Same rows, font sizes, gaps and margins as MyAnimeList's; the rows grow with the
/// text size and the two buttons go one under the other when they do not fit side by side.
class KitsuSeasonPicker extends StatefulWidget {
  /// MyAnimeList's side margin of the picker.
  static const horizPadding = 20.0;

  const KitsuSeasonPicker({super.key, this.now});

  final DateTime Function()? now;

  @override
  State<KitsuSeasonPicker> createState() => _KitsuSeasonPickerState();
}

class _KitsuSeasonPickerState extends State<KitsuSeasonPicker> {
  late final (String, int) _current = kitsuSeasonOf((widget.now ?? DateTime.now)());
  late final List<int> _years = [
    for (var y = _current.$2 + 1; y >= kKitsuFirstYear; y--) y,
  ];
  late int _yearIndex = _years.indexOf(_current.$2).clamp(0, _years.length - 1);
  late int _seasonIndex = kKitsuSeasons.indexOf(_current.$1).clamp(0, 3);

  // The years row is a ScrollablePositionedList: it saves an `ItemPosition` in the page
  // storage, which a plain scroll view of the page would read back as its offset. It scrolls
  // to the selected year whenever it is built, so it needs no memory.
  final PageStorageBucket _bucket = PageStorageBucket();
  final ItemScrollController _yearsScroll = ItemScrollController();

  String get _season => kKitsuSeasons[_seasonIndex];
  int get _year => _years[_yearIndex];

  @override
  Widget build(BuildContext context) {
    // MyAnimeList's rows are 45 high; they follow the text size so large text is not clipped.
    final rowHeight = MediaQuery.textScalerOf(context).scale(45);
    const listPadding = EdgeInsets.symmetric(horizontal: KitsuSeasonPicker.horizPadding);
    final base = Theme.of(context).textTheme.bodyMedium;
    Widget label(String text, bool selected, double size) => Text(
          text,
          style: base?.copyWith(fontSize: size, color: base.color?.withValues(alpha: selected ? 1.0 : 0.4)),
        );
    Widget item(String text, bool selected, VoidCallback onTap, EdgeInsets padding, double size, Key key) => Padding(
          key: key,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: selected
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: ShadowButton(onPressed: onTap, padding: padding, child: label(text, true, size)),
                )
              : PlainButton(onPressed: onTap, padding: padding, child: label(text, false, size)),
        );
    return PageStorage(
      bucket: _bucket,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: rowHeight,
            child: ScrollablePositionedList.builder(
              key: const ValueKey('kse-season-years'),
              initialScrollIndex: _yearIndex,
              itemScrollController: _yearsScroll,
              itemCount: _years.length,
              scrollDirection: Axis.horizontal,
              padding: listPadding,
              itemBuilder: (context, i) => item('${_years[i]}', i == _yearIndex, () => setState(() => _yearIndex = i),
                  const EdgeInsets.symmetric(horizontal: 17), 19, ValueKey('kse-year-${_years[i]}')),
            ),
          ),
          const SizedBox(height: 15),
          SizedBox(
            height: rowHeight,
            child: SingleChildScrollView(
              key: const ValueKey('kse-season-seasons'),
              scrollDirection: Axis.horizontal,
              padding: listPadding,
              child: Row(
                children: [
                  for (var i = 0; i < kKitsuSeasons.length; i++)
                    item(kitsuSeasonLabel(kKitsuSeasons[i]), i == _seasonIndex, () => setState(() => _seasonIndex = i),
                        const EdgeInsets.symmetric(horizontal: 20), 13, ValueKey('kse-season-${kKitsuSeasons[i]}')),
                ],
              ),
            ),
          ),
          const SizedBox(height: 15),
          Padding(
            padding: listPadding,
            child: OverflowBar(
              alignment: MainAxisAlignment.spaceEvenly,
              overflowAlignment: OverflowBarAlignment.center,
              overflowSpacing: 8,
              children: [
                ShadowButton(
                  key: const ValueKey('kse-season-open'),
                  onPressed: () => openKitsuBrowse(
                    context,
                    S.current.Hw_Sec_Season(kitsuSeasonLabel(_season), '$_year'),
                    kitsuSeasonQuery(_season, _year),
                  ),
                  child: Text(S.current.Search_By_Season),
                ),
                ShadowButton(
                  key: const ValueKey('kse-season-weekly'),
                  onPressed: () => AppRoutes.push<void>(context, const KitsuCalendarPage()),
                  child: Text(S.current.WeeklyAnime),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Kitsu's community: the feed of posts, the Kitsu news and the groups.
class KitsuCommunityBlock extends StatelessWidget {
  const KitsuCommunityBlock({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: kKitsuExplorePadding),
        child: KitsuEntryCard(
          key: const ValueKey('kse-community-feed'),
          icon: Icons.forum_outlined,
          title: S.current.Kta_Tab_Feed,
          onTap: () => AppRoutes.push<void>(context, const KitsuForumPage()),
        ),
      );
}

/// A reaction as MyAnimeList's review card: the title's poster, the reaction, its author and
/// its votes. A tap opens the title's Kitsu page.
class KitsuReactionCard extends StatelessWidget {
  final KitsuReaction reaction;

  const KitsuReactionCard({super.key, required this.reaction});

  static const double cardWidth = 290;
  static const double cardHeight = 150;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = reaction.media;
    return SizedBox(
      width: cardWidth,
      height: cardHeight,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: media == null
              ? null
              : () => openKitsuTitle(context,
                  kind: media.kind, id: media.id, slug: media.slug, title: media.titles.display, posterUrl: media.poster?.url),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppImage(
                  url: media?.poster?.url,
                  width: 86,
                  borderRadius: BorderRadius.circular(10),
                  placeholderColor: scheme.surfaceContainerHighest,
                  semanticLabel: media?.titles.display,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (media != null)
                        Text(media.titles.display,
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                      const SizedBox(height: 4),
                      Expanded(
                        child: Text(
                          reaction.text,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                        ),
                      ),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              reaction.author.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant),
                            ),
                          ),
                          Icon(Icons.arrow_upward_rounded, size: 14, color: scheme.primary),
                          Text(
                            '${reaction.likes}',
                            semanticsLabel: S.current.Kr_Reaction_Votes(reaction.likes),
                            style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A strip of [KitsuReactionCard]s.
class KitsuReactionsStrip extends StatelessWidget {
  final List<KitsuReaction> items;

  const KitsuReactionsStrip({super.key, required this.items});

  @override
  Widget build(BuildContext context) => KitsuStrip(
        height: KitsuReactionCard.cardHeight,
        count: items.length,
        itemBuilder: (context, i) => KitsuReactionCard(key: ValueKey('kse-reaction-${items[i].id}'), reaction: items[i]),
      );
}

/// A strip of title cards (the shared [KitsuTitleCard], MyAnimeList's home card).
class KitsuExploreTitleStrip extends StatelessWidget {
  final List<KitsuExploreTitle> items;

  const KitsuExploreTitleStrip({super.key, required this.items});

  @override
  Widget build(BuildContext context) => KitsuStrip(
        height: kitsuStripCardHeight(context),
        gap: 0,
        count: items.length,
        itemBuilder: (context, i) {
          final t = items[i];
          return SizedBox(
            width: kKitsuStripCardWidth + 12,
            child: KitsuTitleCard(
              key: ValueKey('kse-title-${t.ref.kind.name}-${t.ref.id}'),
              title: KitsuCardTitle(
                id: int.tryParse(t.ref.id) ?? 0,
                category: t.ref.kind == KitsuMediaKind.manga ? 'manga' : 'anime',
                title: t.ref.titles.display,
                posterUrl: t.ref.poster?.url,
                subtype: t.subtype,
                total: t.total,
              ),
              score: t.score,
              popularity: t.popularity,
            ),
          );
        },
      );
}

/// Where a random pick comes from.
enum KitsuRandomSource {
  /// Any title of Kitsu (Kitsu's own random pick, adult titles left out).
  anywhere,

  /// The user's "Currently watching" ("reading") list.
  current,

  /// The user's "Want to watch" ("read") list.
  planned,

  /// The user's "On hold" list.
  onHold;

  ListEntryStatus? get status => switch (this) {
        anywhere => null,
        current => ListEntryStatus.current,
        planned => ListEntryStatus.planned,
        onHold => ListEntryStatus.onHold,
      };

  /// Kitsu's library status value.
  String? get kitsuStatus => switch (this) {
        anywhere => null,
        current => 'current',
        planned => 'planned',
        onHold => 'on_hold',
      };

  String label(bool isAnime) {
    final status = this.status;
    return status == null ? S.current.Random : kitsuStatusLabel(status, isAnime: isAnime);
  }
}

/// MyAnimeList's row of "surprise me" buttons over Kitsu: any title, then one of the user's
/// current, want to watch and on hold lists (signed in).
class KitsuRandomRow extends StatelessWidget {
  final bool isAnime;
  final KitsuExploreFeed? feed;
  final KitsuCatalog? catalog;

  const KitsuRandomRow({super.key, required this.isAnime, this.feed, this.catalog});

  @override
  Widget build(BuildContext context) {
    final tokens = AppColors.of(context);
    final signedIn = KitsuCardScope.of(context).signedIn;
    final sources = signedIn ? KitsuRandomSource.values : const [KitsuRandomSource.anywhere];
    Widget button(KitsuRandomSource source) {
      final (icon, color) = switch (source) {
        KitsuRandomSource.anywhere => (Icons.shuffle_rounded, tokens.success.color),
        KitsuRandomSource.current => (Icons.play_circle_outline_rounded, tokens.score.color),
        KitsuRandomSource.planned => (Icons.history_rounded, tokens.planned.color),
        KitsuRandomSource.onHold => (Icons.pause_circle_outline_rounded, tokens.onHold.color),
      };
      return ShadowButton(
        key: ValueKey('kse-random-${source.name}'),
        onPressed: () => pickKitsuRandom(context, isAnime, source, feed: feed, catalog: catalog),
        elevation: 2,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 26, color: color),
            const SizedBox(width: 10),
            Text(source.label(isAnime), style: const TextStyle(fontSize: 13)),
          ],
        ),
      );
    }

    return Center(
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: kKitsuExplorePadding, vertical: 3),
        child: Row(
          children: [
            for (var i = 0; i < sources.length; i++) ...[
              if (i > 0) const SizedBox(width: 10),
              button(sources[i]),
            ],
          ],
        ),
      ),
    );
  }
}

/// Picks a random Kitsu title of [isAnime] from [source] and opens it, with a progress dialog
/// while it is read and a message when it fails or the list is empty.
Future<void> pickKitsuRandom(
  BuildContext context,
  bool isAnime,
  KitsuRandomSource source, {
  KitsuExploreFeed? feed,
  KitsuCatalog? catalog,
  math.Random? random,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  final label = source.label(isAnime);
  final text =
      source == KitsuRandomSource.anywhere ? S.current.Sxp_Picking_Random : S.current.Explore_Picking_From(label);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    useRootNavigator: true,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(width: 28, height: 28, child: CircularProgressIndicator(strokeWidth: 3)),
            const SizedBox(width: 20),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    ),
  );
  ({String id, String title, String? poster})? picked;
  String? error;
  try {
    final status = source.kitsuStatus;
    if (status == null) {
      final m = await (feed ?? KitsuExploreFeed.instance).randomTitle(isAnime: isAnime);
      if (m == null) {
        error = S.current.Kitsu_Surprise_Failed;
      } else {
        picked = (id: m.id, title: m.titles.display, poster: m.poster?.url);
      }
    } else {
      final c = catalog ?? KitsuCatalog.instance;
      final m = await c.randomInLibrary(await c.viewer.id(), isAnime: isAnime, status: status, random: random);
      if (m == null) {
        error = S.current.Explore_Nothing_In_List(label);
      } else {
        picked = (id: '${m.id}', title: m.title, poster: m.largePosterUrl ?? m.posterUrl);
      }
    }
  } catch (_) {
    error = S.current.Couldnt_connect_network;
  }
  navigator.pop();
  if (!context.mounted) return;
  if (picked != null) {
    await openKitsuTitle(context,
        kind: isAnime ? KitsuMediaKind.anime : KitsuMediaKind.manga,
        id: picked.id,
        title: picked.title,
        posterUrl: picked.poster);
  } else if (error != null) {
    messenger.showSnackBar(SnackBar(content: Text(error), behavior: SnackBarBehavior.floating));
  }
}
