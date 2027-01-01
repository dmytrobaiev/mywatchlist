import 'package:flutter/material.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_tmdb_person_card.dart';

/// Width and picture height of a person card in the trending row.
const double kSimklPeopleCardWidth = 110;
const double kSimklPeopleCardImage = 156;

/// Room under the picture of a person card: the gap, two lines of name, one of known-for.
const double _kCardText = 58;

/// The people of the Simkl search (Simkl has no people search: TMDB's, through the metadata
/// API), as the search shows its titles: a list of rows, or a grid of cards.
Widget simklPeopleResultsSliver({required List<SimklTmdbListItem> people, required bool grid}) {
  if (!grid) {
    return SliverList.builder(
      itemCount: people.length,
      itemBuilder: (context, i) => SimklTmdbPersonTile(
        key: ValueKey('simkl-search-person-${people[i].id}'),
        person: people[i],
      ),
    );
  }
  return SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    sliver: SliverLayoutBuilder(builder: (context, constraints) {
      const spacing = 10.0;
      final width = constraints.crossAxisExtent;
      final columns = ((width + spacing) / (kSimklPeopleCardWidth + spacing)).floor().clamp(2, 8);
      final cell = (width - spacing * (columns - 1)) / columns;
      final image = cell * kSimklPeopleCardImage / kSimklPeopleCardWidth;
      return SliverGrid.builder(
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          crossAxisSpacing: spacing,
          mainAxisSpacing: 12,
          mainAxisExtent: image + _kCardText * MediaQuery.textScalerOf(context).scale(1),
        ),
        itemCount: people.length,
        itemBuilder: (context, i) => SimklTmdbPersonCard(
          key: ValueKey('simkl-search-person-${people[i].id}'),
          person: people[i],
          width: cell,
          imageHeight: image,
        ),
      );
    }),
  );
}

/// The people trending this week on TMDB, as a row of cards; nothing when the metadata API
/// does not answer or has no one.
class SimklTrendingPeopleRow extends StatefulWidget {
  /// Test hook; defaults to [SimklTmdbClient.instance].
  final SimklTmdbClient? client;

  /// Builds the header above the row, shown only when the row has people.
  final Widget Function(BuildContext context) header;

  const SimklTrendingPeopleRow({super.key, this.client, required this.header});

  @override
  State<SimklTrendingPeopleRow> createState() => _SimklTrendingPeopleRowState();
}

class _SimklTrendingPeopleRowState extends State<SimklTrendingPeopleRow> {
  late final Future<SimklTmdbPage?> _page =
      (widget.client ?? SimklTmdbClient.instance).feed(SimklTmdbFeed.trendingPersonWeek);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<SimklTmdbPage?>(
      future: _page,
      builder: (context, snapshot) {
        final people = snapshot.data?.items ?? const <SimklTmdbListItem>[];
        if (people.isEmpty) return const SizedBox.shrink();
        final height = kSimklPeopleCardImage + _kCardText * MediaQuery.textScalerOf(context).scale(1);
        return Column(
          key: const ValueKey('simkl-search-trending-people'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            widget.header(context),
            SizedBox(
              height: height,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: people.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) => SimklTmdbPersonCard(person: people[i]),
              ),
            ),
          ],
        );
      },
    );
  }
}
