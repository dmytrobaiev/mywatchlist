import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_detail_models.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_title.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Simkl/detail/simkl_detail_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_progress.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_sections.dart';
import 'package:mywatchlist/widgets/common/translator.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// Genres in the page's order: Simkl's, else TMDB's.
List<String> simklGenres(SimklDetailData data) {
  final simkl = data.title?.genres ?? const <String>[];
  return simkl.isNotEmpty ? simkl : (data.tmdb?.genres ?? const []);
}

/// Synopsis: the next-episode card (or "Mark as watched" for a movie), the tagline, genres,
/// the overview in the reader's language (TMDB's keywords are in More info).
SimklDetailSection? simklSynopsisSection(SimklDetailData data, SimklDetailHost host) {
  final t = data.title;
  if (t == null) return null;
  final now = host.now();
  final next = data.isMovie ? null : simklNextUpFor(data, host, now);
  final movieButton = data.isMovie && data.signedIn && data.listKnown && data.entry?.status != ListEntryStatus.completed;
  final synopsis = data.synopsis;
  final genres = simklGenres(data);
  if (next == null && !movieButton && synopsis == null && genres.isEmpty && data.tagline == null) {
    return null;
  }
  return SimklDetailSection(
    SimklSectionType.synopsis,
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (next != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SimklNextEpisodeCard(
              next: next,
              now: now,
              marking: host.marking,
              checkingIn: host.checkingIn,
              onCheckIn: data.signedIn && data.listKnown && next.episode != null
                  ? () => host.checkIn(next.seasonEpisode ?? next.episode!, season: next.season, place: next.episode)
                  : null,
              onMark: next.episode == null || data.entry == null ? null : () => host.markWatched(next.episode!),
              onOpenSequel: next.sequel == null ? null : () => host.openTitle(next.sequel!),
            ),
          ),
        if (movieButton)
          Padding(
            padding: const EdgeInsets.fromLTRB(simklDetailPadding, 0, simklDetailPadding, 10),
            child: FilledButton.tonalIcon(
              onPressed: host.marking ? null : host.markMovieWatched,
              icon: host.marking
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2.5))
                  : const Icon(Icons.check_rounded),
              label: Text(S.current.Skm_Mark_Movie_Watched),
            ),
          ),
        _SynopsisBody(
          synopsis: synopsis,
          tagline: data.tagline,
          genres: genres,
        ),
      ],
    ),
  );
}

/// The next-episode card's content, with Simkl's own `next_to_watch_info` when the list has it.
SimklNextUp? simklNextUpFor(SimklDetailData data, SimklDetailHost host, DateTime now) {
  final t = data.title;
  if (t == null || data.isMovie) return null;
  return simklNextUp(
      title: t, episodes: data.episodes, entry: data.entry, now: now, info: host.nextToWatch(data.simklId));
}

class _SynopsisBody extends StatelessWidget {
  final String? synopsis;
  final String? tagline;
  final List<String> genres;

  const _SynopsisBody({this.synopsis, this.tagline, this.genres = const []});

  static bool _autoTranslate(BuildContext context) {
    try {
      return context.select<PreferencesBloc, bool>((b) => b.state.general.autoTranslateSynopsis);
    } on Object {
      return Preferences.general.autoTranslateSynopsis;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final textStyle = theme.textTheme.bodyMedium?.copyWith(fontSize: 14);
    final text = synopsis?.trim() ?? '';
    final body = Padding(
      padding: const EdgeInsets.fromLTRB(simklDetailPadding + 5, 5, simklDetailPadding + 5, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (tagline != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Center(
                child: Text(
                  tagline!,
                  textAlign: TextAlign.center,
                  style: textStyle?.copyWith(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
          Center(child: SimklDotWrap(genres)),
          const SizedBox(height: 5),
          if (text.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(S.current.Synopsis_Empty,
                  style: textStyle?.copyWith(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant)),
            )
          else
            TranslatorWidget(
              content: text,
              autoTranslate: _autoTranslate(context),
              reversed: true,
              translateLabel: S.current.Translate_Synopsis2,
              originalLabel: S.current.Show_Original,
              builder: (_, value) => SizedBox(
                width: double.infinity,
                child: Text(value, textAlign: TextAlign.justify, style: textStyle),
              ),
            ),
        ],
      ),
    );
    return SimklFoldedBody(foldable: text.length > 300, child: body);
  }
}

/// Formats a date in the app's language ("31 mars 1999").
String simklDay(DateTime d) => DateFormat.yMMMd(Intl.getCurrentLocale()).format(d);

/// The type line of a title: "Movie", "TV show", or the anime format ("TV", "OVA"...).
String simklTypeLabel(SimklDetailData data) {
  final t = data.title;
  if (data.kind.name == 'movie') return S.current.Skm_Movie;
  final format = SimklFormat.type(t?.animeType);
  if (data.isShow) return format == null || format == SimklFormat.type('tv') ? S.current.Skm_Show : format;
  return format ?? S.current.Skm_Show;
}

/// Every other field: Simkl's information table, then TMDB's companies, languages, countries,
/// release dates and age ratings by country, alternative titles, money, the other sites, then
/// simkl.com's tags and TMDB's keywords.
SimklDetailSection? simklMoreInfoSection(SimklDetailData data, SimklDetailHost host) {
  final t = data.title;
  if (t == null) return null;
  return SimklDetailSection(SimklSectionType.moreInfo, SimklMoreInfo(data: data, host: host));
}

/// Body of the More info section and of the cover's More info dialog.
class SimklMoreInfo extends StatelessWidget {
  final SimklDetailData data;
  final SimklDetailHost host;

  const SimklMoreInfo({super.key, required this.data, required this.host});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final t = data.title!;
    final tm = data.tmdb;
    final page = data.page;
    final movie = data.isMovie;
    final studios = page?.studios?.isNotEmpty == true ? page!.studios! : t.studios;
    final budget = (t.budget ?? 0) > 0 ? t.budget : ((tm?.budget ?? 0) > 0 ? tm!.budget : null);
    final revenue = (t.revenue ?? 0) > 0 ? t.revenue : ((tm?.revenue ?? 0) > 0 ? tm!.revenue : null);
    final runtime = (t.runtime ?? 0) > 0 ? t.runtime : tm?.runtime;
    final altTitles = <String>{
      ...t.altTitles,
      for (final a in tm?.alternativeTitles ?? const <SimklTmdbAltTitle>[])
        a.country == null ? a.title : '${a.title} (${a.country})',
    }.toList();
    final rows = <(String, String?)>[
      (s.Smp_Type, simklTypeLabel(data)),
      if (data.originalTitle case final o?) (s.Skd_Original_Title, o),
      (s.Smp_Episodes, t.totalEpisodes != null && t.totalEpisodes! > 0 ? SimklFormat.count(t.totalEpisodes!) : null),
      if (tm != null && tm.isTv && (tm.numberOfSeasons ?? 0) > 0)
        (s.Skd_Tab_Seasons, SimklFormat.count(tm.numberOfSeasons!)),
      (s.Smp_Status, SimklFormat.status(t.status) ?? tm?.status),
      if (movie)
        (s.Skm_Released, SimklFormat.date(t.released) ?? (tm?.releaseDate == null ? null : simklDay(tm!.releaseDate!)))
      else
        (s.Smp_Aired, SimklFormat.aired(t)),
      if (movie) (s.Director, t.director),
      if (budget != null) (s.Skm_Budget, SimklFormat.money(budget)),
      if (revenue != null) (s.Skm_Box_Office, SimklFormat.money(revenue)),
      (s.Smp_Season, t.seasonNameYear),
      (s.Smp_Airs, SimklFormat.airs(t.airs)),
      (movie ? s.Skd_Runtime : s.Smp_Runtime, runtime != null && runtime > 0 ? s.Smp_Minutes(runtime) : null),
      (s.Smp_Network, t.network ?? (tm?.networks.isNotEmpty == true ? tm!.networks.map((n) => n.name).join(', ') : null)),
      (s.Smp_Studios, studios.isEmpty ? null : studios.join(', ')),
      (s.Smp_Producers, page?.producers?.join(', ')),
      (s.Smp_Licensors, page?.licensors?.join(', ')),
      (s.Skd_Companies, tm == null || tm.companies.isEmpty ? null : tm.companies.map((c) => c.name).join(', ')),
      (s.Smp_Certification, t.certification ?? tm?.certificationIn(data.country)),
      (s.Skd_Original_Language, tm?.originalLanguage?.toUpperCase() ?? t.originalLanguage?.toUpperCase()),
      (s.Skd_Languages, tm == null || tm.spokenLanguages.isEmpty ? null : tm.spokenLanguages.join(', ')),
      (s.Skd_Countries,
          tm == null || tm.productionCountries.isEmpty ? t.country : tm.productionCountries.join(', ')),
      if (tm?.homepage case final h?) (s.Skpe_Website, h),
      (s.Smp_Alt_Titles, altTitles.isEmpty ? null : altTitles.take(20).join('\n')),
    ];
    final releases = tm?.releasesByCountry ?? const <SimklTmdbRelease>[];
    final dated = movie ? releases.where((r) => r.date != null).toList() : const <SimklTmdbRelease>[];
    final ratings = releases.where((r) => r.certification != null).toList();
    final ids = simklExternalLinks(t.externalIds, animeType: t.animeType, kind: data.kind);
    final tmdbExtra = [
      if (tm?.externalIds['wikidata_id'] case final w?) (name: 'Wikidata', url: 'https://www.wikidata.org/wiki/$w'),
      if (tm?.externalIds['facebook_id'] case final f?) (name: 'Facebook', url: 'https://www.facebook.com/$f'),
      if (tm?.externalIds['instagram_id'] case final i?) (name: 'Instagram', url: 'https://www.instagram.com/$i'),
      if (tm?.externalIds['twitter_id'] case final x?) (name: 'X', url: 'https://x.com/$x'),
    ];
    final allIds = [...ids, ...tmdbExtra];
    final tags = page?.tags ?? const <String>[];
    final keywords = simklKeywordsBesideTags(tm?.keywords ?? const <String>[], tags);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in rows)
          if (value != null && value.isNotEmpty) SimklInfoRow(label, value),
        if (dated.isNotEmpty)
          SimklInfoRow(
            s.Skd_Release_Dates,
            [
              for (final r in dated.take(12))
                '${r.country}  ${simklDay(r.date!)}${r.certification == null ? '' : ' · ${r.certification}'}',
            ].join('\n'),
          ),
        if (!movie && ratings.isNotEmpty)
          SimklInfoRow(s.Skd_Age_Ratings, [for (final r in ratings.take(12)) '${r.country}  ${r.certification}'].join('\n')),
        if (allIds.isNotEmpty)
          SimklLabelled(
            s.Sdp_Other_Sites,
            SimklChips([for (final l in allIds) l.name], onTap: (i) => host.openUrl(allIds[i].url)),
          ),
        if (tags.isNotEmpty) SimklChipsBlock(s.Smp_Tags, tags, key: const ValueKey('simkl-tags')),
        if (keywords.isNotEmpty) SimklChipsBlock(s.Skd_Keywords, keywords, key: const ValueKey('simkl-keywords')),
      ],
    );
  }
}

/// A label above a block (chips) in the information table.
class SimklLabelled extends StatelessWidget {
  final String label;
  final Widget child;

  const SimklLabelled(this.label, this.child, {super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(simklDetailPadding + 10, 12, simklDetailPadding + 10, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// TMDB's keywords without the ones simkl.com's tags already show (case-insensitive) or twice.
List<String> simklKeywordsBesideTags(List<String> keywords, List<String> tags) {
  final seen = {for (final t in tags) t.trim().toLowerCase()};
  return [
    for (final k in keywords)
      if (k.trim().isNotEmpty && seen.add(k.trim().toLowerCase())) k.trim(),
  ];
}

/// A labelled block of chips (simkl.com's tags, TMDB's keywords): the first [limit], then all
/// of them on Show more.
class SimklChipsBlock extends StatefulWidget {
  static const int defaultLimit = 12;

  final String label;
  final List<String> items;
  final int limit;

  const SimklChipsBlock(this.label, this.items, {super.key, this.limit = defaultLimit});

  @override
  State<SimklChipsBlock> createState() => _SimklChipsBlockState();
}

class _SimklChipsBlockState extends State<SimklChipsBlock> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final more = widget.items.length > widget.limit;
    return SimklLabelled(
      widget.label,
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimklChips(widget.items, limit: _all ? null : widget.limit),
          if (more)
            TextButton(
              style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? S.current.Smp_Show_Less : S.current.Smp_Show_More),
            ),
        ],
      ),
    );
  }
}
