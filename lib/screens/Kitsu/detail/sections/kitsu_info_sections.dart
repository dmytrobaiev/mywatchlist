import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_format.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_host.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_widgets.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';

/// Synopsis: Kitsu's categories (a tap browses them) and its description, folded when long.
KitsuDetailSection? kitsuSynopsisSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null) return null;
  return KitsuDetailSection(
    KitsuSectionType.synopsis,
    Builder(builder: (context) {
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final style = theme.textTheme.bodyMedium?.copyWith(fontSize: 14);
      final text = d.description?.trim() ?? '';
      return KitsuFoldedBody(
        foldable: text.length > 400,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(kitsuDetailPadding + 5, 5, kitsuDetailPadding + 5, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: KitsuDotWrap(
                  [for (final c in d.categories) c.title],
                  onTap: (i) => host.openCategory(d.categories[i]),
                ),
              ),
              const SizedBox(height: 5),
              if (text.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(S.current.Synopsis_Empty,
                      style: style?.copyWith(fontStyle: FontStyle.italic, color: scheme.onSurfaceVariant)),
                )
              else
                SizedBox(width: double.infinity, child: SelectableText(text, style: style)),
            ],
          ),
        ),
      );
    }),
  );
}

/// More info: every fact Kitsu has on the title.
KitsuDetailSection? kitsuMoreInfoSection(KitsuDetailData data, KitsuDetailHost host) {
  if (data.detail == null) return null;
  return KitsuDetailSection(KitsuSectionType.moreInfo, KitsuMoreInfo(data: data, host: host));
}

/// Body of the More info section and of the poster's More info dialog: type, length, status,
/// dates, season, lengths, age rating and its guide, origin, the companies by role (a tap opens
/// them), the categories, every title and abbreviation, the ranks and counts, and the kitsu.app
/// page. No other site's ids: the Kitsu app shows Kitsu only.
class KitsuMoreInfo extends StatelessWidget {
  final KitsuDetailData data;
  final KitsuDetailHost host;

  const KitsuMoreInfo({super.key, required this.data, required this.host});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final d = data.detail!;
    final theme = Theme.of(context);
    final anime = d.isAnime;
    String? positive(int? n) => n != null && n > 0 ? KitsuDetailFormat.number(n) : null;
    final dates = d.startDate == null ? d.tba : KitsuMediaFormat.span(d.startDate, d.endDate);
    final age = [
      if (d.ageRating != null) d.ageRating!,
      if (d.ageRatingGuide != null && d.ageRatingGuide!.isNotEmpty) d.ageRatingGuide!,
    ].join(' · ');
    final next = d.nextRelease;
    final t = d.titles;
    final rows = <(String, String?)>[
      (s.Kmp_Type, d.subtype == null ? null : KitsuMediaFormat.subtype(d.subtype)),
      (anime ? s.Episodes : s.Chapters, positive(anime ? d.episodeCount : d.chapterCount)),
      (s.Volumes, anime ? null : positive(d.volumeCount)),
      (s.Status, d.status == null ? null : KitsuMediaFormat.status(d.status, d.kind)),
      (anime ? s.Kmp_Aired : s.Kmp_Published, dates),
      (s.Kmp_Season, anime && d.season != null ? KitsuMediaFormat.season(d.season, d.startDate) : null),
      (s.Kmp_Episode_Length, anime ? KitsuDetailFormat.length(d.episodeLength) : null),
      (s.Kmp_Total_Length, anime ? KitsuDetailFormat.totalLength(d) : null),
      (s.Kmp_Next_Release, next == null ? null : KitsuDetailFormat.day(next, withTime: true)),
      (s.Kmp_Age_Rating, age.isEmpty ? null : age),
      (s.Kmp_Origin, d.originCountries.isEmpty ? null : d.originCountries.join(', ')),
      (s.Kti_Original_Language, d.originLanguages.isEmpty ? null : d.originLanguages.map(KitsuDetailFormat.language).join(', ')),
    ];
    final titles = <(String, String?)>[
      (s.Kti_Canonical_Title, t.canonical),
      (s.English, t.translated),
      (s.Kti_Romanized_Title, t.romanized),
      (s.Japanese, t.original),
      (s.Synonyms, t.alternatives.isEmpty ? null : t.alternatives.join('\n')),
    ];
    final counts = <(String, String?)>[
      (s.Kti_Rating_Rank, d.averageRatingRank == null ? null : '#${KitsuDetailFormat.number(d.averageRatingRank!)}'),
      (s.Kti_Popularity_Rank, d.userCountRank == null ? null : '#${KitsuDetailFormat.number(d.userCountRank!)}'),
      (s.Members, positive(d.userCount)),
      (s.Favorites, positive(data.favourites)),
    ];
    final companies = <(String, List<KitsuProduction>)>[
      (s.Kmp_Studios, d.productionsOf('STUDIO')),
      (s.Kmp_Producers, d.productionsOf('PRODUCER')),
      (s.Kmp_Licensors, d.productionsOf('LICENSOR')),
      (s.Kmp_Serialization, d.productionsOf('SERIALIZATION')),
    ];
    final link = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.primary);
    Widget names(List<KitsuProduction> list) => Wrap(
          spacing: 10,
          runSpacing: 2,
          children: [
            for (final p in list) InkWell(onTap: () => host.openCompany(p), child: Text(p.name, style: link)),
          ],
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, value) in rows)
          if (value != null && value.isNotEmpty) KitsuDetailInfoRow(label, value),
        for (final (label, list) in companies)
          if (list.isNotEmpty) KitsuDetailInfoRow(label, null, child: names(list)),
        if (d.categories.isNotEmpty)
          KitsuDetailInfoRow(
            s.Kmp_Categories,
            null,
            child: Wrap(
              spacing: 10,
              runSpacing: 2,
              children: [
                for (final c in d.categories)
                  InkWell(onTap: () => host.openCategory(c), child: Text(c.title, style: link)),
              ],
            ),
          ),
        for (final (label, value) in [...titles, ...counts])
          if (value != null && value.isNotEmpty) KitsuDetailInfoRow(label, value),
        KitsuDetailInfoRow(
          s.Kti_Kitsu_Page,
          null,
          child: InkWell(onTap: () => host.openUrl(data.pageUrl), child: Text(data.pageUrl, style: link)),
        ),
      ],
    );
  }
}
