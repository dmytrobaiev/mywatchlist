import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_colors.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_states.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_html.dart';
import 'package:mywatchlist/widgets/Anilist/social/anilist_reviews_feed.dart' show openAnilistReviews;

/// About tab (MAL's): the user's AniList bio (their markdown, as AniList renders it), their
/// roles and supporter badge, previous names, and a link to their reviews.
class AnilistAboutSection extends StatelessWidget {
  final AnilistProfile profile;
  final bool isSelf;
  final String storageKey;

  const AnilistAboutSection({
    super.key,
    required this.profile,
    required this.isSelf,
    required this.storageKey,
  });

  /// AniList's moderator role as a readable label (`ADMIN` → "Admin", `FORUM_MOD` → "Forum
  /// mod"); the translated ones for the common roles.
  static String roleLabel(S s, String role) => switch (role) {
        'ADMIN' => s.Alpp_Role_Admin,
        'MODERATOR' || 'FORUM_MOD' || 'COMMUNITY_MOD' => s.Alpp_Role_Moderator,
        _ => role
            .split('_')
            .map((w) => w.isEmpty ? w : w[0] + w.substring(1).toLowerCase())
            .join(' '),
      };

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final about = profile.about;
    final accent = anilistProfileColor(profile.profileColor);
    final chips = <Widget>[
      if (profile.donatorBadge != null)
        Chip(
          avatar: Icon(Icons.favorite_rounded, size: 16, color: accent ?? cs.primary),
          label: Text(profile.donatorBadge!),
          visualDensity: VisualDensity.compact,
        ),
      for (final role in profile.moderatorRoles)
        Chip(
          avatar: Icon(Icons.shield_outlined, size: 16, color: cs.tertiary),
          label: Text(roleLabel(s, role)),
          visualDensity: VisualDensity.compact,
        ),
    ];
    return AnilistProfileTabScroll(
      storageKey: storageKey,
      slivers: [
        if (chips.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
              child: Wrap(spacing: 8, runSpacing: 6, children: chips),
            ),
          ),
        SliverToBoxAdapter(
          child: Card(
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 6),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: about == null
                  ? Text(isSelf ? s.Prof_About_Empty_Self : s.Prof_About_Empty,
                      style: theme.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant))
                  : LayoutBuilder(
                      builder: (context, constraints) =>
                          AnilistHtml(about, maxImageWidth: constraints.maxWidth),
                    ),
            ),
          ),
        ),
        if (profile.previousNames.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(s.Alpp_Previous_Names(profile.previousNames.join(', ')),
                  style: theme.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ),
          ),
        if (profile.data.id > 0)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: ListTile(
                leading: const Icon(Icons.rate_review_outlined),
                title: Text(s.Reviews),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => openAnilistReviews(context,
                    userId: profile.data.id, title: profile.data.username),
              ),
            ),
          ),
      ],
    );
  }
}
