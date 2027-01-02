import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_routes.dart' show openKitsuCharacter;
import 'package:mywatchlist/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_follow_button.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';

/// Which list the follower counts of the header open in the Social tab.
enum KitsuSocialList { followers, following }

/// What the header needs about the social side of the profile: the follower counts, whether the
/// viewer may follow the user, and the taps.
@immutable
class KitsuHeaderSocial {
  final int followers;
  final int following;

  /// Another user's profile with a Kitsu account signed in: the Follow button shows.
  final bool canFollow;
  final ValueChanged<bool>? onFollowChanged;
  final ValueChanged<KitsuSocialList>? onOpenList;
  final KitsuProfiles? profiles;

  const KitsuHeaderSocial({
    this.followers = 0,
    this.following = 0,
    this.canFollow = false,
    this.onFollowChanged,
    this.onOpenList,
    this.profiles,
  });
}

/// A number with the locale's grouping.
String kitsuNumber(num value, {int digits = 0}) {
  final format = NumberFormat.decimalPattern()
    ..minimumFractionDigits = digits
    ..maximumFractionDigits = digits;
  return format.format(value);
}

/// The header of a Kitsu profile, built like MAL's: avatar, name, Kitsu Pro or staff badge,
/// join date and location, waifu or husbando, and the follower counts in the band between the
/// toolbar and the tab strip, sliding under the toolbar as it collapses. On another user's
/// profile a Follow button sits under them.
///
/// The picture behind the whole header is the user's own Kitsu cover (`coverImage`); the app's
/// MAL banner and avatar frame belong to MAL's profile and are never shown here. Without a cover
/// the header sits on the surface.
class KitsuProfileHeader extends StatelessWidget {
  final KitsuProfile profile;
  final bool isSelf;
  final KitsuHeaderSocial social;
  final double bottomInset;

  const KitsuProfileHeader({
    super.key,
    required this.profile,
    required this.isSelf,
    this.social = const KitsuHeaderSocial(),
    this.bottomInset = 0,
  });

  /// Height of the band inside the profile app bar: a waifu line and the Follow row add to it.
  static double bandHeight(KitsuProfile profile, {required bool canFollow}) =>
      124 + (profile.waifuName != null ? 22 : 0) + (canFollow ? 48 : 0);

  @override
  Widget build(BuildContext context) {
    final url = profile.coverUrl;
    final hasPicture = url != null && url.isNotEmpty;
    final band = _CollapsingBand(
      bottomInset: bottomInset,
      child: KitsuProfileHeaderBand(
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

/// Avatar, name, badge, join date and location, waifu, follower counts and (another user) the
/// Follow button.
class KitsuProfileHeaderBand extends StatelessWidget {
  final KitsuProfile profile;
  final bool isSelf;
  final KitsuHeaderSocial social;

  /// The band sits on a picture (text in the image scrim colours).
  final bool onPicture;

  const KitsuProfileHeaderBand({
    super.key,
    required this.profile,
    required this.isSelf,
    this.social = const KitsuHeaderSocial(),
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
    final joined = DateTime.tryParse(profile.joined ?? '');
    final details = [
      if (joined != null) s.Prof_Joined(DateFormat.yMMM().format(joined.toLocal())),
      if (profile.location != null) profile.location!,
    ].join(' · ');
    final badge = kitsuProBadge(profile, s);
    final waifu = profile.waifuName;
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
                _Avatar(name: profile.name, url: profile.avatarUrl),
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
                              profile.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge
                                  ?.copyWith(color: nameColor, fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (badge != null) ...[
                            const SizedBox(width: 8),
                            Flexible(child: _Badge(label: badge)),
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
                      if (waifu != null)
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: profile.waifuId == null
                              ? null
                              : () => openKitsuCharacter(context, profile.waifuId!),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 1),
                            child: Text(
                              '${profile.isHusbando ? s.Kitsu_Husbando : s.Kitsu_Waifu} · $waifu',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(color: detailColor),
                            ),
                          ),
                        ),
                      const SizedBox(height: 4),
                      _Counts(social: social, color: nameColor, labelColor: detailColor),
                    ],
                  ),
                ),
              ],
            ),
            if (social.canFollow) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 36,
                child: KitsuFollowButton(
                  userId: profile.id,
                  profiles: social.profiles,
                  onChanged: social.onFollowChanged,
                  expand: true,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// The mark next to the name: the Kitsu title of the user (staff, moderator) or their Kitsu
/// Pro tier, null for none.
String? kitsuProBadge(KitsuProfile profile, S s) {
  final title = profile.title;
  if (title != null) return title;
  final tier = profile.proTier?.toLowerCase();
  if (tier == null || tier.isEmpty) return null;
  return switch (tier) {
    'ao_pro' => s.Kpr_Pro_Ao,
    'patron' => s.Kpr_Pro_Patron,
    _ => s.Kpr_Pro,
  };
}

/// "539 Followers · 100 Following": each opens that list in the Social tab.
class _Counts extends StatelessWidget {
  final KitsuHeaderSocial social;
  final Color color;
  final Color labelColor;

  const _Counts({required this.social, required this.color, required this.labelColor});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    Widget count(int value, String label, KitsuSocialList list) {
      final open = social.onOpenList;
      return InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: open == null ? null : () => open(list),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                text: kitsuNumber(value),
                style: theme.textTheme.labelLarge?.copyWith(color: color, fontWeight: FontWeight.w700),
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
        count(social.followers, s.Alpp_Followers, KitsuSocialList.followers),
        count(social.following, s.Alpp_Following, KitsuSocialList.following),
      ],
    );
  }
}

/// The badge next to the name (MAL's supporter badge), with Kitsu's own words.
class _Badge extends StatelessWidget {
  final String label;

  const _Badge({required this.label});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(color: cs.tertiaryContainer, borderRadius: BorderRadius.circular(10)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.workspace_premium_rounded, size: 14, color: cs.onTertiaryContainer),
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

/// A round user picture with the user's initial while it loads or when there is none.
class KitsuProfileAvatar extends StatelessWidget {
  final String name;
  final String? url;
  final double size;

  const KitsuProfileAvatar({super.key, required this.name, this.url, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final initial = name.isEmpty ? '?' : name.characters.first.toUpperCase();
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: ColoredBox(
          color: cs.secondaryContainer,
          child: url == null || url!.isEmpty
              ? Center(
                  child: Text(initial,
                      style: TextStyle(
                          fontSize: size * 0.42,
                          fontWeight: FontWeight.w600,
                          color: cs.onSecondaryContainer)),
                )
              : AppImage(url: url, width: size, height: size, placeholderColor: cs.secondaryContainer),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String name;
  final String? url;

  static const double _size = 72;

  const _Avatar({required this.name, required this.url});

  @override
  Widget build(BuildContext context) => PreviewableImageHero(
        url: url,
        placeholderSize: const Size(_size, _size),
        child: KitsuProfileAvatar(name: name, url: url, size: _size),
      );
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
      image: AppImage.provider(url, logicalWidth: media.size.width, devicePixelRatio: media.devicePixelRatio),
      fit: BoxFit.cover,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => ColoredBox(color: cs.surfaceContainerHighest),
    );
  }
}
