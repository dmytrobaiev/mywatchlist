import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/studios/studio_screen.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/enums.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/character_screen.dart';
import 'package:mywatchlist/screens/search/general_search_screen.dart';
import 'package:mywatchlist/screens/search/search_filters.dart';
import 'package:mywatchlist/screens/seasonal/season_utils.dart' show SeasonKey;
import 'package:mywatchlist/screens/seasonal/seasonal_screen.dart';
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/services/api/MAL/mal_api.dart';

/// The "More information" body of the detail screen: facts, alternative titles and genres.
///
/// Every chip is a link to a screen of the app: studios, magazines and genres open the filtered
/// search, authors open their person page, the season opens the season's anime and the media
/// type opens its ranking. Values without a destination are plain text.
///
/// [html] is the scraped MAL page (`DetailData.html`): it adds the producers, licensors, themes
/// and demographic that API v2 lacks (v2 merges themes and demographics into the genres).
///
/// With [isModal] the widget owns its scroll view (DailyAL `isModal`), so a dialog can host it
/// without wrapping it in a second one; otherwise it is a plain column for a parent scroll view.
class MoreInfoWidget extends StatelessWidget {
  final MalAnime? anime;
  final dynamic additionalTitles; // Use dynamic to allow for various types

  /// Scraped MAL page; null while it loads or when it failed.
  final Map<String, dynamic>? html;
  final double horizPadding;
  final String category;
  final bool isModal;

  const MoreInfoWidget({
    super.key,
    this.anime,
    this.additionalTitles,
    this.html,
    required this.horizPadding,
    this.category = "anime",
    this.isModal = false,
  });

  bool get _isManga => category == "manga";

  @override
  Widget build(BuildContext context) {
    final content = anime;
    if (content == null) return const SizedBox.shrink();

    final column = Padding(
      padding: EdgeInsets.symmetric(horizontal: horizPadding, vertical: isModal ? 4 : 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InfoCard(
            title: S.current.Mi_Information,
            children: _isManga ? _mangaRows(context, content) : _animeRows(context, content),
          ),
          ..._titlesCard(context, content),
          ..._genresCard(context, content),
          const SizedBox(height: 12),
        ],
      ),
    );
    if (!isModal) return column;
    return Scrollbar(child: SingleChildScrollView(child: column));
  }

  // --- Rows -----------------------------------------------------------------------------------

  List<Widget> _animeRows(BuildContext context, MalAnime a) {
    final season = a.startSeason;
    final seasonType = season == null ? null : seasonMapInverse[season.season.toLowerCase()];
    final studios = a.studios ?? const <Studio>[];
    return [
      _mediaTypeRow(context, a),
      _InfoRow(S.current.Episodes, _text(_count(a.numEpisodes))),
      if (a.status != null) _InfoRow(S.current.Status, _text(_status(a.status!))),
      _InfoRow(S.current.Mi_Mal_Id, _text(a.id.toString())),
      if (season != null)
        _InfoRow(
          S.current.Premiered,
          seasonType == null
              ? _text(_seasonLabel(season.season, season.year))
              : _LinkWrap([
                  _Link(
                    _seasonLabel(season.season, season.year),
                    () => _open(
                      context,
                      SeasonalScreen(initial: SeasonKey(seasonType, season.year)),
                    ),
                  ),
                ]),
        ),
      _InfoRow(S.current.Aired, _text(_dates(context, a.startDate, a.endDate))),
      if (a.source != null) _InfoRow(S.current.Source, _text(_source(a.source!))),
      if (_broadcast(a) case final broadcast?) _InfoRow(S.current.Broadcast, _text(broadcast)),
      if (_duration(a.averageEpisodeDuration) case final duration?)
        _InfoRow(S.current.Duration, _text(duration)),
      if (a.rating != null) _InfoRow(S.current.Rating, _text(_rating(a.rating!))),
      ..._producerRows(context),
      if (studios.isNotEmpty)
        _InfoRow(
          S.current.Studios,
          _LinkWrap([
            for (final studio in studios)
              _Link(
                studio.name,
                studio.id > 0
                    ? () => _open(context, StudioScreen(id: studio.id, name: studio.name))
                    : null,
              ),
          ]),
        ),
      ..._themeRows(context),
      ..._addedRow(context, a),
    ];
  }

  /// Producers and licensors of the MAL page, each opening the studio pager.
  List<Widget> _producerRows(BuildContext context) => [
        for (final (label, key) in [
          (S.current.Dsb_Producers, 'producers'),
          (S.current.Dsb_Licensors, 'licensors'),
        ])
          if (_pageLinks(key) case final links when links.isNotEmpty)
            _InfoRow(
              label,
              _LinkWrap([
                for (final link in links)
                  _Link(
                    link.name,
                    link.id > 0
                        ? () => _open(context, StudioScreen(id: link.id, name: link.name))
                        : null,
                  ),
              ]),
            ),
      ];

  /// When the entry was added to MyAnimeList (API v2 `created_at`).
  List<Widget> _addedRow(BuildContext context, MalAnime a) {
    final created = DateTime.tryParse(a.createdAt ?? '');
    if (created == null) return const [];
    final locale = Localizations.localeOf(context).toString();
    return [
      _InfoRow(S.current.Dsb_Added_To_Mal, _text(DateFormat.yMMMd(locale).format(created.toLocal()))),
    ];
  }

  /// Links of the scraped page under [key] (`producers`, `themes`…) with the MAL id of their URL.
  List<({String name, int id})> _pageLinks(String key) {
    final raw = html?[key];
    if (raw is! List) return const [];
    final result = <({String name, int id})>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final name = item['name']?.toString().trim() ?? '';
      if (name.isEmpty) continue;
      final match = _idInUrl.firstMatch(item['url']?.toString() ?? '');
      result.add((name: name, id: match == null ? 0 : int.parse(match.group(1)!)));
    }
    return result;
  }

  static final RegExp _idInUrl = RegExp(r'/(?:producer|genre)/(\d+)');

  List<Widget> _mangaRows(BuildContext context, MalAnime a) {
    final magazines = a.serialization ?? const <MalSerialization>[];
    final authors = a.authors ?? const <MalAuthor>[];
    return [
      _mediaTypeRow(context, a),
      _InfoRow(S.current.Volumes, _text(_count(a.numVolumes))),
      _InfoRow(S.current.Chapters, _text(_count(a.numChapters))),
      if (a.status != null) _InfoRow(S.current.Status, _text(_status(a.status!))),
      _InfoRow(S.current.Mi_Mal_Id, _text(a.id.toString())),
      _InfoRow(S.current.Published, _text(_dates(context, a.startDate, a.endDate))),
      if (magazines.isNotEmpty)
        _InfoRow(
          S.current.Serialization,
          _LinkWrap([
            for (final magazine in magazines)
              _Link(
                magazine.name,
                magazine.id > 0
                    ? () => _open(context, GeneralSearchScreen.byMagazine(id: magazine.id, name: magazine.name))
                    : null,
              ),
          ]),
        ),
      if (authors.isNotEmpty)
        _InfoRow(
          S.current.Authors,
          _LinkWrap([
            for (final author in authors)
              _Link(
                _authorLabel(author),
                author.author.id > 0
                    ? () => _open(context, CharacterScreen(id: author.author.id, category: 'person'))
                    : null,
              ),
          ]),
        ),
      ..._themeRows(context),
      ..._addedRow(context, a),
    ];
  }

  Widget _mediaTypeRow(BuildContext context, MalAnime a) {
    final type = a.mediaType;
    if (type == null || type.isEmpty) return _InfoRow(S.current.Media, _text(S.current.Mi_Unknown));
    final open = _mediaTypeSearch(type);
    final label = _mediaTypeLabel(type);
    return _InfoRow(
      S.current.Media,
      open == null ? _text(label) : _LinkWrap([_Link(label, () => _open(context, open))]),
    );
  }

  /// The ranking of a media type (`tv`, `movie`, `light_novel`…), or null when no ranking
  /// exists for it (then the type is plain text, not a dead chip).
  GeneralSearchScreen? _mediaTypeSearch(String type) {
    final key = type.toLowerCase();
    if (_isManga) {
      final ranking = switch (key) {
        'manga' => MangaRanking.manga,
        'novel' => MangaRanking.novels,
        'light_novel' => MangaRanking.lightnovels,
        'one_shot' => MangaRanking.oneshots,
        'doujinshi' => MangaRanking.doujin,
        'manhwa' => MangaRanking.manhwa,
        'manhua' => MangaRanking.manhua,
        _ => null,
      };
      return ranking == null ? null : GeneralSearchScreen.byMangaRanking(ranking);
    }
    final ranking = switch (key) {
      'tv' => RankingType.TV,
      'movie' => RankingType.MOVIE,
      'ova' => RankingType.OVA,
      'special' => RankingType.SPECIAL,
      'ona' => RankingType.ONA,
      _ => null,
    };
    return ranking == null ? null : GeneralSearchScreen.byRanking(ranking);
  }

  // --- Alternative titles and genres ------------------------------------------------------------

  List<Widget> _titlesCard(BuildContext context, MalAnime a) {
    final titles = <(String, String)>[
      if (a.title.isNotEmpty) (S.current.Mi_Original, a.title),
      if (a.alternativeTitles?.en case final en? when en.isNotEmpty) (S.current.English, en),
      if (a.alternativeTitles?.ja case final ja? when ja.isNotEmpty) (S.current.Japanese, ja),
      for (final synonym in a.alternativeTitles?.synonyms ?? const <String>[])
        if (synonym.isNotEmpty) (S.current.Synonyms, synonym),
      ..._additionalTitles(),
    ];
    if (titles.isEmpty) return const [];
    return [
      const SizedBox(height: 16),
      _InfoCard(
        title: S.current.Mi_Alternative_Titles,
        children: [for (final (label, title) in titles) _InfoRow(label, SelectableText(title), labelWidth: 90)],
      ),
    ];
  }

  /// Genres of API v2 without the themes and demographics the MAL page lists apart (those get
  /// their own rows in the information card, as on the website).
  List<Widget> _genresCard(BuildContext context, MalAnime a) {
    final apart = [..._pageLinks('themes'), ..._pageLinks('demographics')];
    final apartIds = {for (final link in apart) if (link.id > 0) link.id};
    final apartNames = {for (final link in apart) link.name.toLowerCase()};
    final genres = [
      for (final genre in a.genres ?? const <Genre>[])
        if (!apartIds.contains(genre.id) &&
            !apartNames.contains(genre.name.replaceAll('_', ' ').toLowerCase()))
          (name: genre.name.replaceAll('_', ' '), id: genre.id),
    ];
    if (genres.isEmpty) return const [];
    return [
      const SizedBox(height: 16),
      _InfoCard(title: S.current.Genres, children: [_genreWrap(context, genres)]),
    ];
  }

  /// Themes and demographic rows of the information card (scraped page only).
  List<Widget> _themeRows(BuildContext context) => [
        for (final (label, key) in [
          (S.current.Themes, 'themes'),
          (S.current.Dsb_Demographic, 'demographics'),
        ])
          if (_pageLinks(key) case final links when links.isNotEmpty)
            _InfoRow(label, _genreWrap(context, links)),
      ];

  /// Genre chips, each opening the genre search of this category.
  Widget _genreWrap(BuildContext context, List<({String name, int id})> links) {
    final searchCategory = _isManga ? SearchCategory.manga : SearchCategory.anime;
    return _LinkWrap([
      for (final link in links)
        _Link(
          link.name,
          link.name.isEmpty
              ? null
              : () => _open(
                    context,
                    GeneralSearchScreen.byGenre(
                      ids: link.id > 0 ? [link.id] : const [],
                      names: [link.name],
                      category: searchCategory,
                    ),
                  ),
        ),
    ]);
  }

  List<(String, String)> _additionalTitles() {
    final raw = additionalTitles;
    if (raw is! List) return const [];
    final result = <(String, String)>[];
    for (final item in raw) {
      String? language;
      String? title;
      if (item is Map) {
        language = item['language']?.toString();
        title = item['title']?.toString();
      } else {
        try {
          language = (item as dynamic).language?.toString();
          title = (item as dynamic).title?.toString();
        } catch (_) {}
      }
      if (language == null || title == null || language.isEmpty || title.isEmpty || title == 'N/A') continue;
      result.add((language, title));
    }
    return result;
  }

  // --- Formatting -------------------------------------------------------------------------------

  void _open(BuildContext context, Widget page) => gotoPage(context: context, newPage: page);

  Widget _text(String value) => SelectableText(value);

  String _count(int? value) => value == null || value == 0 ? S.current.Mi_Unknown : value.toString();

  String _authorLabel(MalAuthor a) {
    final name = '${a.author.firstName} ${a.author.lastName}'.trim();
    return a.role.isEmpty ? name : S.current.Mi_Author_Role(name, a.role);
  }

  String _seasonLabel(String season, int year) {
    final name = switch (season.toLowerCase()) {
      'winter' => S.current.Dh_Winter,
      'spring' => S.current.Dh_Spring,
      'summer' => S.current.Dh_Summer,
      'fall' => S.current.Dh_Fall,
      _ => season.standardize() ?? season,
    };
    return S.current.Mi_Season_Year(name, year.toString());
  }

  /// A MAL date (`2024-04-06`, `2024-04` or `2024`) in the app language; unknown shapes stay raw.
  String _date(BuildContext context, String value) {
    final locale = Localizations.localeOf(context).toString();
    try {
      final full = RegExp(r'^\d{4}-\d{2}-\d{2}$');
      final month = RegExp(r'^\d{4}-\d{2}$');
      if (full.hasMatch(value)) return DateFormat.yMMMd(locale).format(DateTime.parse(value));
      if (month.hasMatch(value)) return DateFormat.yMMM(locale).format(DateTime.parse('$value-01'));
    } catch (_) {}
    return value;
  }

  String _dates(BuildContext context, String? start, String? end) {
    final from = start == null || start.isEmpty ? null : _date(context, start);
    final to = end == null || end.isEmpty ? null : _date(context, end);
    if (from == null && to == null) return S.current.Mi_Unknown;
    if (from != null && from == to) return from;
    return S.current.Mi_Date_Range(from ?? S.current.Mi_Date_Unknown, to ?? S.current.Mi_Date_Unknown);
  }

  String? _broadcast(MalAnime a) {
    final b = a.broadcast;
    if (b == null) return null;
    try {
      final formatted = MalApi.getFormattedAiringDate(b);
      if (formatted != null) return formatted;
    } catch (_) {}
    final day = b.dayOfTheWeek.capitalize() ?? '';
    if (day.isEmpty) return null;
    return b.startTime.isEmpty ? day : S.current.Mi_Broadcast_Jst(day, b.startTime);
  }

  String? _duration(int? seconds) {
    if (seconds == null || seconds <= 0) return null;
    final total = Duration(seconds: seconds);
    final minutes = total.inMinutes.remainder(60);
    if (total.inHours == 0) return S.current.Mi_Duration_Minutes(minutes);
    return S.current.Mi_Duration_Hours(total.inHours, minutes);
  }

  String _status(String value) => switch (value) {
        'finished_airing' => S.current.Mi_Status_Finished_Airing,
        'currently_airing' => S.current.Mi_Status_Currently_Airing,
        'not_yet_aired' => S.current.Mi_Status_Not_Yet_Aired,
        'finished' => S.current.Mi_Status_Finished,
        'currently_publishing' => S.current.Mi_Status_Currently_Publishing,
        'on_hiatus' => S.current.Mi_Status_On_Hiatus,
        'discontinued' => S.current.Mi_Status_Discontinued,
        'not_yet_published' => S.current.Mi_Status_Not_Yet_Published,
        _ => value.standardize() ?? value,
      };

  String _rating(String value) => switch (value) {
        'g' => S.current.Mi_Rating_G,
        'pg' => S.current.Mi_Rating_Pg,
        'pg_13' => S.current.Mi_Rating_Pg_13,
        'r' => S.current.Mi_Rating_R,
        'r+' => S.current.Mi_Rating_R_Plus,
        'rx' => S.current.Mi_Rating_Rx,
        _ => value.toUpperCase(),
      };

  String _source(String value) => switch (value) {
        'original' => S.current.Mi_Source_Original,
        'manga' => S.current.Mi_Source_Manga,
        '4_koma_manga' => S.current.Mi_Source_Four_Koma,
        'web_manga' => S.current.Mi_Source_Web_Manga,
        'digital_manga' => S.current.Mi_Source_Digital_Manga,
        'novel' => S.current.Mi_Source_Novel,
        'light_novel' => S.current.Mi_Source_Light_Novel,
        'visual_novel' => S.current.Mi_Source_Visual_Novel,
        'game' => S.current.Mi_Source_Game,
        'card_game' => S.current.Mi_Source_Card_Game,
        'book' => S.current.Mi_Source_Book,
        'picture_book' => S.current.Mi_Source_Picture_Book,
        'radio' => S.current.Mi_Source_Radio,
        'music' => S.current.Mi_Source_Music,
        'web_novel' => S.current.Mi_Source_Web_Novel,
        'mixed_media' => S.current.Mi_Source_Mixed_Media,
        'other' => S.current.Mi_Source_Other,
        _ => value.standardize() ?? value,
      };

  /// Short codes (TV, OVA, ONA…) stay upper case in every language; the others are translated.
  String _mediaTypeLabel(String value) => switch (value.toLowerCase()) {
        'movie' => S.current.Mi_Type_Movie,
        'special' => S.current.Mi_Type_Special,
        'tv_special' => S.current.Mi_Type_Tv_Special,
        'music' => S.current.Mi_Type_Music,
        'manga' => S.current.Mi_Type_Manga,
        'novel' => S.current.Mi_Type_Novel,
        'light_novel' => S.current.Mi_Type_Light_Novel,
        'one_shot' => S.current.Mi_Type_One_Shot,
        'doujinshi' => S.current.Mi_Type_Doujinshi,
        'manhwa' => S.current.Mi_Type_Manhwa,
        'manhua' => S.current.Mi_Type_Manhua,
        _ => value.replaceAll('_', ' ').toUpperCase(),
      };
}

/// Niro-style (#22) grouped information table: title header above a rounded
/// surface card with hairline dividers separating each key-value row.
class _InfoCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _InfoCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, bottom: 10),
          child: Text(
            title,
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(18),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: scheme.outlineVariant.withValues(alpha: 0.28),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    child: children[i],
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Muted left label with right-aligned bold value or chip group (#22).
class _InfoRow extends StatelessWidget {
  final String label;
  final Widget value;
  final double labelWidth;
  const _InfoRow(this.label, this.value, {this.labelWidth = 112});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: labelWidth * 0.75, maxWidth: labelWidth),
          child: Padding(
            padding: const EdgeInsets.only(top: 2, right: 10),
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ),
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: DefaultTextStyle.merge(
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
              child: value,
            ),
          ),
        ),
      ],
    );
  }
}

class _Link {
  final String label;

  /// Null for a value that has no destination: shown as plain text.
  final VoidCallback? onTap;
  const _Link(this.label, this.onTap);
}

/// Right-aligned compact pill chips with an expandable `+N more` pill (#22).
class _LinkWrap extends StatefulWidget {
  final List<_Link> links;
  const _LinkWrap(this.links);

  @override
  State<_LinkWrap> createState() => _LinkWrapState();
}

class _LinkWrapState extends State<_LinkWrap> {
  static const int _collapsedMax = 5;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final links = widget.links;
    final hasOverflow = !_expanded && links.length > _collapsedMax;
    final visible = hasOverflow ? links.take(_collapsedMax).toList() : links;
    final hiddenCount = links.length - visible.length;

    Widget pill(String text, VoidCallback? onTap, {bool muted = false}) {
      return Material(
        color: muted
            ? scheme.surfaceContainerHighest.withValues(alpha: 0.7)
            : scheme.surfaceContainerHighest,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.35)),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            child: Text(
              text,
              style: theme.textTheme.labelMedium?.copyWith(
                color: muted ? scheme.onSurfaceVariant : scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      );
    }

    return Wrap(
      alignment: WrapAlignment.end,
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final link in visible)
          if (link.onTap == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(link.label, textAlign: TextAlign.end),
            )
          else
            pill(link.label, link.onTap),
        if (hasOverflow)
          pill('+$hiddenCount more', () => setState(() => _expanded = true), muted: true),
      ],
    );
  }
}
