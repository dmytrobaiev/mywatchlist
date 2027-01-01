import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_stats_service.dart' show simklIsPaid;
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/utils/sidebar_bg_manager.dart';
import 'package:mywatchlist/widgets/Simkl/profile/simkl_profile_data.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';

/// The name shown for the profile: Simkl's account name, else the one stored at sign-in.
String simklProfileName(SimklProfileData data) {
  final account = data.account;
  return (account?.name.isNotEmpty ?? false) ? account!.name : (UserSimklV2.instance.username ?? '');
}

/// The picture of the profile: Simkl's avatar, else the one stored at sign-in.
String? simklProfilePicture(SimklProfileData data) {
  final account = data.account;
  return (account?.avatar.isNotEmpty ?? false) ? account!.avatar : UserSimklV2.instance.profileImage;
}

/// The header of the Simkl profile, built like MAL's: avatar, name, plan badge, join date and
/// place, in the band between the toolbar and the tab strip of the profile app bar, sliding
/// under the toolbar as it collapses.
///
/// The banner behind the whole header is the picture the user chose (the app's banner, the
/// one MAL's profile and the sidebar show), else the fanart of what the user watches now on
/// Simkl; without either the header sits on the surface.
class SimklProfileHeader extends StatefulWidget {
  final SimklProfileData data;
  final double bottomInset;

  /// Test hook: the chosen banner's file (null = ask [SidebarBackgroundManager]).
  final Future<String?> Function()? bannerPath;

  const SimklProfileHeader({super.key, required this.data, this.bottomInset = 0, this.bannerPath});

  /// Height of the band (avatar, name, details) inside the profile app bar.
  static const double bandHeight = 120;

  @override
  State<SimklProfileHeader> createState() => _SimklProfileHeaderState();
}

class _SimklProfileHeaderState extends State<SimklProfileHeader> {
  String? _bannerPath;

  @override
  void initState() {
    super.initState();
    SidebarBackgroundManager.changes.addListener(_loadBanner);
    _loadBanner();
  }

  @override
  void dispose() {
    SidebarBackgroundManager.changes.removeListener(_loadBanner);
    super.dispose();
  }

  Future<void> _loadBanner() async {
    String? path;
    try {
      path = await (widget.bannerPath ?? SidebarBackgroundManager.instance.getCurrentBackgroundImagePath)();
    } catch (_) {
      path = null;
    }
    if (mounted && path != _bannerPath) setState(() => _bannerPath = path);
  }

  @override
  Widget build(BuildContext context) {
    final path = _bannerPath;
    final cover = widget.data.nowWatching?.coverUrl;
    final url = path == null && cover != null && cover.isNotEmpty ? cover : null;
    final hasPicture = path != null || url != null;
    final band = _CollapsingBand(
      bottomInset: widget.bottomInset,
      child: SimklProfileHeaderBand(data: widget.data, onPicture: hasPicture),
    );
    if (!hasPicture) return band;
    final tokens = AppColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: widget.bottomInset),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ExcludeSemantics(child: _Picture(path: path, url: url)),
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
                        colors: [tokens.imageScrim.withValues(alpha: 0.55), tokens.imageScrim.withValues(alpha: 0)],
                      ),
                    ),
                  ),
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: FractionallySizedBox(
                  heightFactor: 0.55,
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
    if (settings == null) return Padding(padding: EdgeInsets.only(bottom: bottomInset), child: child);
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
          child: OverflowBox(alignment: Alignment.bottomCenter, minHeight: band, maxHeight: band, child: child),
        ),
      ),
    );
  }
}

/// Avatar, name, PRO / VIP badge, join date and place.
class SimklProfileHeaderBand extends StatelessWidget {
  final SimklProfileData data;

  /// The band sits on a picture (text in the image scrim colours).
  final bool onPicture;

  const SimklProfileHeaderBand({super.key, required this.data, this.onPicture = false});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppColors.of(context);
    final s = S.of(context);
    final account = data.account;
    final nameColor = onPicture ? tokens.onImageScrim : cs.onSurface;
    final detailColor = onPicture ? tokens.onImageScrim : cs.onSurfaceVariant;
    final joined = account?.joinedAt == null ? null : DateFormat.yMMM().format(account!.joinedAt!.toLocal());
    final details = [
      if (joined != null) s.Prof_Joined(joined),
      if (account != null && account.location.isNotEmpty) account.location,
    ].join(' · ');
    return Align(
      alignment: AlignmentDirectional.bottomStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
        child: Row(
          children: [
            _Avatar(url: simklProfilePicture(data)),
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
                          simklProfileName(data),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(color: nameColor, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (account != null && simklIsPaid(account.accountType)) ...[
                        const SizedBox(width: 8),
                        _PlanBadge(label: account.accountType.toUpperCase()),
                      ],
                    ],
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      details,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: detailColor),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The PRO / VIP mark next to the name (MAL's supporter badge).
class _PlanBadge extends StatelessWidget {
  final String label;

  const _PlanBadge({required this.label});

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
            Text(
              label,
              style: Theme.of(context)
                  .textTheme
                  .labelSmall
                  ?.copyWith(color: cs.onTertiaryContainer, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  final String? url;

  static const double _size = 72;

  const _Avatar({required this.url});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final placeholder = SizedBox.square(
      dimension: _size,
      child: ColoredBox(
        color: cs.surfaceContainerHighest,
        child: Icon(Icons.person_rounded, size: 40, color: cs.onSurfaceVariant),
      ),
    );
    return PreviewableImageHero(
      url: url,
      placeholderSize: const Size(_size, _size),
      child: ClipOval(
        child: AppImage.isNoPicture(url)
            ? placeholder
            : AppImage(
                url: url,
                width: _size,
                height: _size,
                placeholderColor: cs.secondaryContainer,
                errorWidget: (_) => placeholder,
              ),
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  final String? path;
  final String? url;

  const _Picture({this.path, this.url});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final path = this.path;
    if (path == null) {
      final link = url;
      if (link == null || link.isEmpty) return ColoredBox(color: cs.surfaceContainerHighest);
      // Decoded once at the screen width (MAL's header: a layout-sized decode changed on every
      // scrolled frame).
      final media = MediaQuery.of(context);
      return Image(
        image: AppImage.provider(link, logicalWidth: media.size.width, devicePixelRatio: media.devicePixelRatio),
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => ColoredBox(color: cs.surfaceContainerHighest),
      );
    }
    return Image(
      image: ResizeImage(FileImage(File(path)), width: 1080),
      fit: BoxFit.cover,
      errorBuilder: (_, __, ___) => ColoredBox(color: cs.surfaceContainerHighest),
    );
  }
}
