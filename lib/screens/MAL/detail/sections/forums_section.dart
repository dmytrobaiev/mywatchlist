import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show TabType, gotoPage;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_data.dart';
import 'package:mywatchlist/screens/MAL/detail/detail_sections.dart';
import 'package:mywatchlist/screens/forum/club_screen.dart';
import 'package:mywatchlist/screens/forum/forum_topics_screen.dart';
import 'package:mywatchlist/services/api/MAL/models/club/club_html.dart';
import 'package:mywatchlist/services/api/MAL/scrapper/title_clubs.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/MAL/content/show_forum.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Latest forum topics of the title; the arrow opens the full topic list. Hidden (and not
/// requested) when forums are hidden on anime and manga pages.
DetailSection? forumsSection(DetailData data) {
  if (!data.hasContent || Preferences.content.hideForumsOnDetail) return null;
  return DetailSection(
    TabType.Forums,
    ShowAnimeForum(animeId: data.id, category: data.category),
    onViewAll: (context) => gotoPage(
      context: context,
      newPage: ForumTopicsScreen(
        animeId: data.isAnime ? data.id : null,
        mangaId: data.isManga ? data.id : null,
        title: S.current.Forums,
      ),
    ),
  );
}

/// The clubs of the title, a section of its own: hidden (and not requested) when clubs are
/// hidden on anime and manga pages or the section is turned off.
DetailSection? clubsSection(DetailData data) {
  if (!data.hasContent || Preferences.content.hideClubsOnDetail) return null;
  return DetailSection(
    TabType.Clubs,
    TitleClubsRow(id: data.id, category: data.category, showHeader: false, showEmpty: true),
  );
}

/// The clubs of a title (MAL's `/<category>/<id>/_/clubs` page): a "Clubs" label and a
/// horizontal strip of cards that open the club. Nothing is drawn while loading, when the
/// title has no club or when the page cannot be read (no caption, no error line).
class TitleClubsRow extends StatefulWidget {
  const TitleClubsRow({
    super.key,
    required this.id,
    this.category = 'anime',
    this.showHeader = true,
    this.showEmpty = false,
    this.fetch,
  });

  /// Says "No clubs found" once loaded empty (the Clubs section), instead of nothing.
  final bool showEmpty;

  final int id;
  final String category;

  /// Whether to render the bold "Clubs" subheader above the strip. Hidden when
  /// the parent detail section already uses "Clubs" as its header.
  final bool showHeader;

  /// Test hook: replaces [TitleClubs.fetch].
  final Future<List<ClubHtml>> Function(int id, String category)? fetch;

  @override
  State<TitleClubsRow> createState() => _TitleClubsRowState();
}

class _TitleClubsRowState extends State<TitleClubsRow> {
  List<ClubHtml> _clubs = const [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final clubs = await (widget.fetch?.call(widget.id, widget.category) ??
          TitleClubs.cached(widget.id, category: widget.category));
      if (!mounted) return;
      setState(() {
        _loaded = true;
        _clubs = [
          for (final c in clubs)
            if (c.id != null && (c.name?.isNotEmpty ?? false)) c,
        ];
      });
    } catch (_) {
      // The row is optional: a page MAL does not answer simply adds nothing.
      if (mounted) setState(() => _loaded = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_clubs.isEmpty) {
      if (!widget.showEmpty || !_loaded) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: detailHorizPadding, vertical: 8),
        child: Text(
          S.current.Fc_Clubs_Empty,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      );
    }
    final list = SizedBox(
      height: 64,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(
          horizontal: widget.showHeader ? 4 : detailHorizPadding,
        ),
        itemCount: _clubs.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) => _ClubCard(club: _clubs[i]),
      ),
    );
    if (!widget.showHeader) return list;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
          child: Text(S.current.Clubs,
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
        ),
        list,
      ],
    );
  }
}

class _ClubCard extends StatelessWidget {
  const _ClubCard({required this.club});

  final ClubHtml club;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final members = int.tryParse((club.members ?? '').replaceAll(',', ''));
    return SizedBox(
      width: 220,
      child: Card(
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.5)),
        ),
        child: InkWell(
          onTap: () => gotoPage(context: context, newPage: ClubScreen(clubHtml: club)),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                height: 64,
                child: club.imgUrl == null
                    ? ColoredBox(
                        color: colors.surfaceContainerHighest,
                        child: Icon(Icons.groups_rounded, color: colors.onSurfaceVariant),
                      )
                    : AppImage(url: club.imgUrl, width: 64, height: 64),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(club.name ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600)),
                      if (members != null)
                        Text(
                            S.current.Fc_Members_Count(members).replaceFirst('$members',
                                NumberFormat.decimalPattern(Intl.getCurrentLocale()).format(members)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
