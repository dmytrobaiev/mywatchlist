import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_studio_page.dart' show openAnilistStudio;
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_host.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_widgets.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_discover_service.dart' show AnilistMediaQuery;
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openLink;
import 'package:mywatchlist/widgets/Anilist/anilist_chips.dart' show openAnilistBrowse;
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_html.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Synopsis: "Continue watching" (the official episode after the user's progress; their
/// status stays on the header and the list button), the genres (a tap browses them) and
/// AniList's description, folded when long.
AnilistDetailSection? anilistSynopsisSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null) return null;
  final next = d.continueEpisode;
  return AnilistDetailSection(
    AnilistSectionType.synopsis,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final style = theme.textTheme.bodyMedium?.copyWith(fontSize: 14);
      final html = d.description?.trim() ?? '';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (next != null)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: AnilistContinueCard(episode: next)),
          AnilistFoldedBody(
            foldable: html.length > 400,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(anilistDetailPadding + 5, 5, anilistDetailPadding + 5, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Center(
                    child: AnilistDotWrap(
                      d.genres,
                      onTap: (i) => openAnilistBrowse(
                        context,
                        d.genres[i],
                        AnilistMediaQuery(category: d.category, sort: 'POPULARITY_DESC', genre: d.genres[i]),
                      ),
                    ),
                  ),
                  const SizedBox(height: 5),
                  if (html.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(S.current.Synopsis_Empty,
                          style: style?.copyWith(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant)),
                    )
                  else
                    SizedBox(width: double.infinity, child: AnilistHtml(html, style: style)),
                ],
              ),
            ),
          ),
        ],
      );
    }),
  );
}

/// The official episode after the user's progress: thumbnail, title and site.
class AnilistContinueCard extends StatelessWidget {
  const AnilistContinueCard({super.key, required this.episode});

  final AnilistStreamingEpisode episode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openLink(context, episode.url),
          child: Row(
            children: [
              AppImage(
                  url: episode.thumbnail, width: 128, height: 72, placeholderColor: scheme.surfaceContainerHighest),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(S.of(context).Amp_Continue_Watching,
                        style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary)),
                    Text(episode.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                    if (episode.site != null)
                      Text(episode.site!, style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(12),
                child: Icon(Icons.play_circle_fill_rounded, color: scheme.primary, size: 32),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tags: AniList's tags with their rank %, the first ones then "N more"; spoiler tags stay
/// hidden until the switch shows them. A tap browses the tag, a long press shows its
/// description.
AnilistDetailSection? anilistTagsSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null || d.tags.isEmpty) return null;
  return AnilistDetailSection(AnilistSectionType.tags, AnilistTagCloud(detail: d));
}

class AnilistTagCloud extends StatefulWidget {
  const AnilistTagCloud({super.key, required this.detail});

  final AnilistMediaDetail detail;

  @override
  State<AnilistTagCloud> createState() => _AnilistTagCloudState();
}

class _AnilistTagCloudState extends State<AnilistTagCloud> {
  bool _spoilers = false;
  bool _all = false;

  static const int _limit = 12;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    final d = widget.detail;
    final hasSpoilers = d.tags.any((t) => t.spoiler);
    final shown = [
      for (final t in d.tags)
        if (_spoilers || !t.spoiler) t
    ];
    final visible = _all ? shown : shown.take(_limit).toList();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: anilistDetailPadding + 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasSpoilers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FilterChip(
                selected: _spoilers,
                onSelected: (v) => setState(() => _spoilers = v),
                avatar: Icon(_spoilers ? Icons.visibility_rounded : Icons.visibility_off_rounded, size: 18),
                showCheckmark: false,
                label: Text(_spoilers ? s.Amp_Hide_Spoilers : s.Amp_Show_Spoilers),
              ),
            ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in visible)
                Tooltip(
                  message: t.description ?? t.name,
                  triggerMode: TooltipTriggerMode.longPress,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => openAnilistBrowse(
                      context,
                      t.name,
                      AnilistMediaQuery(category: d.category, sort: 'POPULARITY_DESC', tag: t.name),
                    ),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: t.spoiler ? colors.danger.container : scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Text.rich(
                          TextSpan(children: [
                            TextSpan(text: t.name),
                            if (t.rank > 0)
                              TextSpan(
                                text: '  ${AnilistMediaFormat.percent(t.rank)}',
                                style: TextStyle(
                                    color: t.spoiler ? colors.danger.onContainer : scheme.primary,
                                    fontWeight: FontWeight.w600),
                              ),
                          ]),
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(color: t.spoiler ? colors.danger.onContainer : scheme.onSecondaryContainer),
                        ),
                      ),
                    ),
                  ),
                ),
              if (!_all && shown.length > _limit)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(s.Amp_More_Tags(shown.length - _limit)),
                  onPressed: () => setState(() => _all = true),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// More info: every fact AniList has on the title.
AnilistDetailSection? anilistMoreInfoSection(AnilistDetailData data, AnilistDetailHost host) {
  if (data.detail == null) return null;
  return AnilistDetailSection(AnilistSectionType.moreInfo, AnilistMoreInfo(data: data, host: host));
}

/// Body of the More info section and of the cover's More info dialog: formats, dates,
/// source, studios and producers (a tap opens them), hashtag, country, the titles and
/// synonyms, the ids (MyAnimeList's as text only) and the anilist.co page.
class AnilistMoreInfo extends StatelessWidget {
  final AnilistDetailData data;
  final AnilistDetailHost host;

  const AnilistMoreInfo({super.key, required this.data, required this.host});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final d = data.detail!;
    final theme = Theme.of(context);
    final season = [
      if (d.season != null) AnilistLabels.season(d.season!),
      if (d.seasonYear != null) '${d.seasonYear}',
    ].join(' ');
    final main = [
      for (final st in d.studios)
        if (st.main) st
    ];
    final producers = [
      for (final st in d.studios)
        if (!st.main) st
    ];
    final rows = <(String, String?)>[
      (s.Amp_Format, d.format == null ? null : AnilistLabels.format(d.format!)),
      (s.Status, d.status == null ? null : AnilistLabels.status(d.status!)),
      (s.Episodes, d.episodes == null ? null : AnilistMediaFormat.number(d.episodes!)),
      (s.Duration, (d.duration ?? 0) > 0 ? s.Smp_Minutes(d.duration!) : null),
      (s.Chapters, d.chapters == null ? null : AnilistMediaFormat.number(d.chapters!)),
      (s.Volumes, d.volumes == null ? null : AnilistMediaFormat.number(d.volumes!)),
      (s.Start_Date, d.startDate == null ? null : AnilistMediaFormat.date(d.startDate!)),
      (s.End_Date, d.endDate == null ? null : AnilistMediaFormat.date(d.endDate!)),
      (s.Season, season.isEmpty ? null : season),
      (s.Source, d.source == null ? null : AnilistLabels.source(d.source!)),
      (s.Amp_Country, d.country == null ? null : AnilistLabels.country(d.country!)),
      (s.Genres, d.genres.isEmpty ? null : d.genres.join(', ')),
      (s.Amp_Average, d.weightedScore == null ? null : AnilistMediaFormat.percent(d.weightedScore!)),
      (s.Amp_Mean, d.meanScore == null ? null : AnilistMediaFormat.percent(d.meanScore!)),
      (s.Popularity, AnilistMediaFormat.number(d.popularity)),
      (s.Favorites, AnilistMediaFormat.number(d.favourites)),
      (s.Amp_Hashtag, d.hashtag),
      (s.Amp_Licensed, d.isLicensed == null ? null : (d.isLicensed! ? s.Amp_Yes : s.Amp_No)),
      (s.Amp_Romaji, d.romaji),
      (s.English, d.english),
      (s.Amp_Native, d.native),
      (s.Synonyms, d.synonyms.isEmpty ? null : d.synonyms.join('\n')),
      (s.Alt_Anilist_Id, '${d.id}'),
      (s.Alt_Mal_Id, d.malId?.toString()),
    ];
    Widget studios(List<AnilistMediaStudio> list) => Wrap(
          spacing: 10,
          runSpacing: 2,
          children: [
            for (final st in list)
              InkWell(
                onTap: () => openAnilistStudio(context, st.id),
                child: Text(st.name, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary)),
              ),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in rows.take(12))
          if (value != null && value.isNotEmpty) AnilistInfoRow(label, value),
        if (main.isNotEmpty) AnilistInfoRow(s.Studios, null, child: studios(main)),
        if (producers.isNotEmpty) AnilistInfoRow(s.Amp_Producers, null, child: studios(producers)),
        for (final (label, value) in rows.skip(12))
          if (value != null && value.isNotEmpty) AnilistInfoRow(label, value),
        AnilistInfoRow(
          s.Alt_Site_Url,
          null,
          child: InkWell(
            onTap: () => host.openUrl(d.siteUrl),
            child: Text(d.siteUrl, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary)),
          ),
        ),
      ],
    );
  }
}
