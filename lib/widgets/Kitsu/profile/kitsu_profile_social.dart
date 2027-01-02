import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart' show KitsuAuthor;
import 'package:mywatchlist/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_social.dart' show KitsuPager;
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_paged_tab.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_people.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_header.dart' show KitsuSocialList;

/// Social tab (MAL's Friends): the followers and the people the user follows, page by page
/// (the first page kept like the profile), and "Find a user" over Kitsu's user search.
class KitsuSocialSection extends StatefulWidget {
  final String userId;
  final KitsuSocialList initial;
  final String storageKey;
  final KitsuProfiles? profiles;

  const KitsuSocialSection({
    super.key,
    required this.userId,
    required this.storageKey,
    this.initial = KitsuSocialList.followers,
    this.profiles,
  });

  @override
  State<KitsuSocialSection> createState() => _KitsuSocialSectionState();
}

class _KitsuSocialSectionState extends State<KitsuSocialSection> with AutomaticKeepAliveClientMixin {
  late KitsuSocialList _list = widget.initial;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    final api = widget.profiles ?? KitsuProfiles.instance;
    final list = _list;
    final header = SliverToBoxAdapter(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              children: [
                for (final (l, label) in [
                  (KitsuSocialList.followers, s.Alpp_Followers),
                  (KitsuSocialList.following, s.Alpp_Following),
                ])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ChoiceChip(
                      label: Text(label),
                      selected: l == list,
                      showCheckmark: false,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _list = l),
                    ),
                  ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.person_search_outlined),
            title: Text(s.Alpp_Find_User),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => Navigator.of(context)
                .push(MaterialPageRoute<void>(builder: (_) => const KitsuUserSearchPage())),
          ),
          const Divider(height: 1, indent: 16, endIndent: 16),
        ],
      ),
    );
    return KitsuPagedList<KitsuAuthor>(
      // A new list is a new pager.
      key: ValueKey(list),
      storageKey: '${widget.storageKey}_${list.name}',
      header: [header],
      createPager: () => KitsuPager((page) => list == KitsuSocialList.followers
          ? api.followers(widget.userId, page)
          : api.followingOf(widget.userId, page)),
      emptyText: s.Alpp_Social_Empty,
      itemBuilder: (context, user) => KitsuPersonTile(key: ValueKey(user.id), user: user),
    );
  }
}
