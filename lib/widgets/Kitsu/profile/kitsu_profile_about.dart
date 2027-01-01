import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_routes.dart' show openKitsuCharacter;
import 'package:mywatchlist/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/utils/web_launcher.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_header.dart' show kitsuNumber, kitsuProBadge;
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_states.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// About tab (MAL's): the user's Kitsu bio, their badge, their details (location, gender,
/// birthday, member since, waifu or husbando), what they wrote on Kitsu, their links and
/// previous names. Everything comes with the profile: the tab sends nothing.
class KitsuAboutSection extends StatelessWidget {
  final KitsuProfile profile;
  final bool isSelf;
  final String storageKey;

  const KitsuAboutSection({super.key, required this.profile, required this.isSelf, required this.storageKey});

  static String? _date(String? raw, {bool withDay = true}) {
    final date = DateTime.tryParse(raw ?? '');
    if (date == null) return null;
    return (withDay ? DateFormat.yMMMd() : DateFormat.yMMM()).format(date.toLocal());
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final p = profile;
    final badge = kitsuProBadge(p, s);
    final birthday = _date(p.birthday);
    final joined = _date(p.joined);
    final rows = <(IconData, String, String)>[
      if (p.location != null) (Icons.place_outlined, s.Prof_Location, p.location!),
      if (p.gender != null) (Icons.person_outline_rounded, s.Prof_Gender, p.gender!),
      if (birthday != null) (Icons.cake_outlined, s.Prof_Birthday, birthday),
      if (joined != null) (Icons.event_outlined, s.Kitsu_Member_Since, joined),
    ];
    final counters = <(String, int)>[
      (s.Kitsu_Stat_Posts, p.postsCount),
      (s.Kitsu_Stat_Comments, p.commentsCount),
      (s.Kitsu_Stat_Reactions, p.reactionsCount),
      (s.Kpr_Ratings, p.ratingsCount),
      (s.Reviews, p.reviewsCount),
      (s.Kitsu_Stat_Likes, p.likesReceivedCount),
    ].where((c) => c.$2 > 0).toList();
    return KitsuProfileTabScroll(
      storageKey: storageKey,
      slivers: [
        if (badge != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Wrap(spacing: 8, runSpacing: 6, children: [
                Chip(
                  avatar: Icon(Icons.workspace_premium_rounded, size: 16, color: cs.tertiary),
                  label: Text(badge),
                  visualDensity: VisualDensity.compact,
                ),
              ]),
            ),
          ),
        SliverToBoxAdapter(
          child: Card(
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: p.about == null
                  ? Text(isSelf ? s.Prof_About_Empty_Self : s.Prof_About_Empty,
                      style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant))
                  : SelectableText(p.about!, style: theme.textTheme.bodyMedium),
            ),
          ),
        ),
        SliverList.list(
          children: [
            for (final (icon, label, value) in rows)
              ListTile(leading: Icon(icon), title: Text(value), subtitle: Text(label)),
            if (p.waifuName != null)
              ListTile(
                leading: p.waifuImageUrl == null
                    ? const Icon(Icons.favorite_border_rounded)
                    : ClipOval(
                        child: AppImage(
                            url: p.waifuImageUrl, width: 40, height: 40, placeholderColor: cs.surfaceContainerHighest),
                      ),
                title: Text(p.waifuName!),
                subtitle: Text(p.isHusbando ? s.Kitsu_Husbando : s.Kitsu_Waifu),
                onTap: p.waifuId == null ? null : () => openKitsuCharacter(context, p.waifuId!),
              ),
          ],
        ),
        if (counters.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Wrap(
                spacing: 24,
                runSpacing: 12,
                children: [
                  for (final (label, value) in counters)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(kitsuNumber(value),
                            style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                        Text(label, style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                      ],
                    ),
                ],
              ),
            ),
          ),
        if (p.links.isNotEmpty)
          SliverList.list(
            children: [
              for (final link in p.links)
                ListTile(
                  leading: const Icon(Icons.link_rounded),
                  title: Text(link.site.isEmpty ? link.url : link.site),
                  subtitle:
                      link.site.isEmpty ? null : Text(link.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                  onTap: link.url.startsWith('http') ? () => launchWebView(link.url, context: context) : null,
                ),
            ],
          ),
        if (p.pastNames.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(s.Alpp_Previous_Names(p.pastNames.join(', ')),
                  style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          ),
      ],
    );
  }
}
