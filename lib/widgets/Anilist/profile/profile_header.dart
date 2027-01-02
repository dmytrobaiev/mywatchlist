import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_actions.dart' show AnilistFollowState;
import 'package:mywatchlist/services/api/Anilist/anilist_follow_service.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_profile_service.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_actions.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_colors.dart';
import 'package:mywatchlist/widgets/Anilist/profile/profile_format.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';

/// What the header needs about the social side of the profile: the follower counts (null
/// while they load), whether the viewer follows the user, and the taps.
@immutable
class AnilistHeaderSocial {
  final int? followers;
  final int? following;
  final bool isFollowing;
  final ValueChanged<AnilistFollowState>? onFollowChanged;
  final ValueChanged<AnilistSocialList>? onOpenList;
  final VoidCallback? onMessage;
  final AnilistFollowService? service;

  const AnilistHeaderSocial({
    this.followers,
    this.following,
    this.isFollowing = false,
    this.onFollowChanged,
    this.onOpenList,
    this.onMessage,
    this.service,
  });
}

/// The header of an AniList profile, built like MAL's: avatar, name, supporter badge, join
/// date and the follower counts in the band between the toolbar and the tab strip, sliding
/// under the toolbar as it collapses. On another user's profile a Follow button and a
/// Message button sit under them.
///
/// The picture behind the whole header is the user's own AniList banner (`bannerImage`); the
/// app's MAL banner and avatar frame belong to MAL's profile and are never shown here.
/// Without a banner the header sits on the surface.
class AnilistProfileHeader extends StatelessWidget {
  final AnilistProfile profile;
  final bool isSelf;
  final AnilistHeaderSocial social;
  final double bottomInset;

  const AnilistProfileHeader({
    super.key,
    required this.profile,
    required this.isSelf,
    this.social = const AnilistHeaderSocial(),
    this.bottomInset = 0,
  });

  /// Height of the band inside the profile app bar: another user's has the buttons row.
  static double bandHeight({required bool isSelf}) => isSelf ? 124 : 172;

  @override
  Widget build(BuildContext context) {
    final url = profile.bannerUrl;
    final hasPicture = url != null && url.isNotEmpty;
    final band = _CollapsingBand(
      bottomInset: bottomInset,
      child: AnilistProfileHeaderBand(
        profile: profile,
        isSelf: isSelf,
        social: social,
        onPicture: hasPicture,
      ),
    );
    if (!hasPicture) return band;
    final tokens = AppColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(child: _Picture(url: url)),
              // MAL's two plain gradients: the top one for the toolbar icons, the bottom one
              // for the name.
              Align(
                alignment: Alignment.topCenter,
                child: FractionallySizedBox(
                  heightFactor: 0.35,
                  widthFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          tokens.imageScrim.withValues(alpha: 0.55),
                          tokens.imageScrim.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: 0.7,
                  widthFactor: 1,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [tokens.imageScrim.withValues(alpha: 0), tokens.imageScrim],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        band,
      ],
    );
  }
}

/// Places [child] between the toolbar and the tab bar of a `SliverAppBar`, fading it out as
/// it slides under the toolbar. Without an app bar around, [child] fills the box.
class _CollapsingBand extends StatelessWidget {
  final double bottomInset;
  final Widget child;

  const _CollapsingBand({required this.bottomInset, required this.child});

  @override
  Widget build(BuildContext context) {
    final settings = context.dependOnInheritedWidgetOfExactType<FlexibleSpaceBarSettings>();
    if (settings == null) {
      return Padding(padding: EdgeInsets.only(bottom: bottomInset), child: child);
    }
    final top = settings.minExtent - bottomInset;
    final band = settings.maxExtent - settings.minExtent;
    if (band <= 0) return const SizedBox.shrink();
    final shown = ((settings.currentExtent - settings.minExtent) / band).clamp(0.0, 1.0);
    final opacity = ((shown - 0.35) / 0.65).clamp(0.0, 1.0);
    return Padding(
      padding: EdgeInsets.only(top: top, bottom: bottomInset),
      child: IgnorePointer(
        ignoring: opacity == 0,
        child: Opacity(
          opacity: opacity,
          child: OverflowBox(
            alignment: Alignment.bottomCenter,
            minHeight: band,
            maxHeight: band,
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Avatar, name, supporter badge, join date, follower counts and (another user) the Follow
/// and Message buttons.
class AnilistProfileHeaderBand extends StatelessWidget {
  final AnilistProfile profile;
  final bool isSelf;
  final AnilistHeaderSocial social;

  /// The band sits on a picture (text in the image scrim colours).
  final bool onPicture;

  const AnilistProfileHeaderBand({
    super.key,
    required this.profile,
    required this.isSelf,
    this.social = const AnilistHeaderSocial(),
    this.onPicture = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppColors.of(context);
    final s = S.of(context);
    final nameColor = onPicture ? tokens.onImageScrim : cs.onSurface;
    final detailColor = onPicture ? tokens.onImageScrim : cs.onSurfaceVariant;
    final joined = profile.data.joined;
    final details = [
      if (joined != null) s.Prof_Joined(DateFormat.yMMM().format(joined.toLocal())),
      if (!isSelf && profile.isFollower)
        social.isFollowing ? s.Alpp_Follow_Each_Other : s.Alpp_Follows_You,
    ].join(' · ');
    final accent = anilistProfileColor(profile.profileColor);
    final badge = profile.donatorBadge;
    final canAct = !isSelf && profile.data.id > 0;
    return Align(
      alignment: AlignmentDirectional.bottomStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _Avatar(
                  name: profile.data.username,
                  url: profile.data.pictureUrl,
                  ring: accent == null ? null : anilistReadableAccent(accent, cs),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              profile.data.username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge
                                  ?.copyWith(color: nameColor, fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 8),
                            Flexible(child: _DonatorBadge(label: badge)),
                          ],
                        ],
                      ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          details,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(color: detailColor),
                        ),
                      ],
                      const SizedBox(height: 4),
                      _Counts(social: social, color: nameColor, labelColor: detailColor),
                    ],
                  ),
                ),
              ],
            ),
            if (canAct) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: AnilistFollowButton(
                      userId: profile.data.id,
                      isFollowing: social.isFollowing,
                      service: social.service,
                      onChanged: social.onFollowChanged,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: onPicture
                          ? OutlinedButton.styleFrom(
                              foregroundColor: tokens.onImageScrim,
                              side: BorderSide(color: tokens.onImageScrim.withValues(alpha: 0.7)),
                            )
                          : null,
                      onPressed: social.onMessage,
                      icon: const Icon(Icons.mail_outline_rounded, size: 18),
                      label: Text(s.Alpp_Message, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "539 Followers · 100 Following": each opens that list in the Social tab.
class _Counts extends StatelessWidget {
  final AnilistHeaderSocial social;
  final Color color;
  final Color labelColor;

  const _Counts({required this.social, required this.color, required this.labelColor});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    Widget count(int? value, String label, AnilistSocialList list) {
      final open = social.onOpenList;
      return InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: open == null ? null : () => open(list),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                text: value == null ? '-' : anilistNumber(value),
                style: theme.textTheme.labelLarge
                    ?.copyWith(color: color, fontWeight: FontWeight.w700),
              ),
              const TextSpan(text: ' '),
              TextSpan(
                text: label,
                style: theme.textTheme.bodyMedium?.copyWith(color: labelColor),
              ),
            ]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
    }

    return Wrap(
      spacing: 16,
      children: [
        count(social.followers, s.Alpp_Followers, AnilistSocialList.followers),
        count(social.following, s.Alpp_Following, AnilistSocialList.following),
      ],
    );
  }
}

/// The supporter mark next to the name (MAL's supporter badge), with AniList's own text.
class _DonatorBadge extends StatelessWidget {
  final String label;

  const _DonatorBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration:
          BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.favorite_rounded, size: 14, color: cs.onTertiaryContainer),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context)
                    .textTheme
                    .labelSmall
                    ?.copyWith(color: cs.onTertiaryContainer, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String name;
  final String? url;

  /// The user's profile colour around the picture, null for none.
  final Color? ring;

  static const double _size = 72;

  const _Avatar({required this.name, required this.url, this.ring});

  @override
  Widget build(BuildContext context) {
    final picture = PreviewableImageHero(
      url: url,
      placeholderSize: const Size(_size, _size),
      child: AnilistAvatar(name: name, url: url, size: _size),
    );
    if (ring == null) return picture;
    return DecoratedBox(
      decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: ring!, width: 2.5)),
      child: Padding(padding: const EdgeInsets.all(1.5), child: picture),
    );
  }
}

class _Picture extends StatelessWidget {
  final String url;

  const _Picture({required this.url});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Decoded once at the screen width (a layout-sized decode changed on every scrolled frame).
    final media = MediaQuery.of(context);
    return Image(
      image: AppImage.provider(url,
          logicalWidth: media.size.width, devicePixelRatio: media.devicePixelRatio),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => ColoredBox(color: cs.surfaceContainerHighest),
    );
  }
}
