import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Simkl/simkl_tmdb_feed_page.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_person_routes.dart' show openSimklPerson, openSimklTmdbTitle;
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/user/Simkl/simkl_home_preferences.dart';
import 'package:mywatchlist/widgets/Simkl/home/simkl_home_card.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_tmdb_person_card.dart';
import 'package:mywatchlist/widgets/home/home_sections.dart' show HomeAsync, HomeMessage;

/// Prefix of the keys of the TMDB rows in the home section cache.
const String simklTmdbCacheKey = 'simkl_home_tmdb_';

/// Pages read at most for one home row (a page holds 20 entries).
const int _maxPages = 3;

/// The first [count] entries of the TMDB list [feed] (as many pages as needed, duplicates
/// dropped). Throws when the metadata API does not answer at all, so the row shows its retry.
Future<List<SimklTmdbListItem>> loadSimklTmdbRow(SimklTmdbClient client, SimklTmdbFeed feed, int count) async {
  final items = <SimklTmdbListItem>[];
  final seen = <String>{};
  for (var page = 1; page <= _maxPages && items.length < count; page++) {
    final answer = await client.feed(feed, page: page);
    if (answer == null) {
      if (items.isEmpty) throw StateError('TMDB list ${feed.api} unreachable');
      break;
    }
    for (final item in answer.items) {
      if (seen.add('${item.type.name}:${item.id}')) items.add(item);
    }
    if (!answer.hasMore) break;
  }
  return items.take(count).toList();
}

/// Opens a TMDB entry: the Simkl person page, or the Simkl page of the movie or show.
void openSimklTmdbItem(BuildContext context, SimklTmdbListItem item) {
  if (item.isPerson) {
    openSimklPerson(context, item.id, name: item.title);
  } else {
    openSimklTmdbTitle(context, tmdbId: item.id, isTv: item.isTv);
  }
}

/// The home card of a TMDB movie or show (a person of the mixed trending lists too): the
/// poster, the title and TMDB's score.
SimklHomeCard simklTmdbHomeCard(BuildContext context, SimklTmdbListItem item) => SimklHomeCard(
      key: ValueKey('tmdb:${item.type.name}:${item.id}'),
      title: item.title,
      posterUrl: item.pictureUrl,
      rating: item.voteCount > 0 && (item.voteAverage ?? 0) > 0 ? item.voteAverage : null,
      onTap: () => openSimklTmdbItem(context, item),
    );

/// A TMDB list on the Simkl home: a row of poster cards for movies and shows, a row of person
/// cards for people. The header opens the whole list ([SimklTmdbFeedPage]). The answer is kept
/// per list, language and size.
class SimklHomeTmdbSection extends StatelessWidget {
  final SimklHomeSection section;
  final double cardWidth;
  final double cardHeight;
  final int refresh;

  /// Test hook; defaults to [SimklTmdbClient.instance].
  final SimklTmdbClient? client;

  const SimklHomeTmdbSection({
    super.key,
    required this.section,
    required this.cardWidth,
    required this.cardHeight,
    required this.refresh,
    this.client,
  });

  @override
  Widget build(BuildContext context) {
    final client = this.client ?? SimklTmdbClient.instance;
    final feed = section.feed;
    final people = feed.isPeople;
    final personWidth = cardWidth * 0.85;
    final personImage = personWidth * 1.42;
    final personRow = personImage + MediaQuery.textScalerOf(context).scale(48) + 16;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SimklHomeHeader(
            title: section.displayTitle,
            source: S.current.Sht_On_Tmdb,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => SimklTmdbFeedPage(feed: feed, title: section.displayTitle, client: this.client),
            )),
          ),
          HomeAsync<List<SimklTmdbListItem>>(
            cacheKey: '$simklTmdbCacheKey${feed.api}_${client.language}_${section.itemCount}',
            maxAge: const Duration(minutes: 30),
            refresh: refresh,
            load: () => loadSimklTmdbRow(client, feed, section.itemCount),
            loading: people
                ? SimklHomeRowSkeleton(cardWidth: personWidth, cardHeight: personImage + 16)
                : SimklHomeRowSkeleton(cardWidth: cardWidth, cardHeight: cardHeight),
            builder: (context, items) {
              if (items.isEmpty) {
                return HomeMessage(
                  icon: people ? Icons.person_off_outlined : Icons.movie_filter_outlined,
                  text: S.of(context).Sk_Feed_Empty,
                );
              }
              if (people) {
                return SizedBox(
                  height: personRow,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (context, i) => SimklTmdbPersonCard(
                      key: ValueKey('tmdb-person:${items[i].id}'),
                      person: items[i],
                      width: personWidth,
                      imageHeight: personImage,
                    ),
                  ),
                );
              }
              return SimklHomeRow(
                itemCount: items.length,
                cardWidth: cardWidth,
                cardHeight: cardHeight,
                itemBuilder: (context, i) => simklTmdbHomeCard(context, items[i]),
              );
            },
          ),
        ],
      ),
    );
  }
}
