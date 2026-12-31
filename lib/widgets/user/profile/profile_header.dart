import 'dart:io';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/utils/sidebar_bg_manager.dart';
import 'package:mywatchlist/services/profile/shared_banner.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/user_profile/user_profile_data.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';
import 'package:mywatchlist/widgets/common/framed_avatar.dart';
import 'package:mywatchlist/widgets/user/profile/avatar_frame_sheet.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/user/profile/profile_background.dart';

/// Formats an ISO date from the profile data as a short localized date; null when it cannot
/// be read. A day without its year ("--01-31", a birthday from MAL's page) reads "Jan 31".
String? formatProfileDate(String? iso, {bool withDay = true}) {
  final dayMonth = iso == null ? null : RegExp(r'^--(\d{2})-(\d{2})$').firstMatch(iso);
  if (dayMonth != null) {
    if (!withDay) return null;
    final month = int.parse(dayMonth.group(1)!);
    final day = int.parse(dayMonth.group(2)!);
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;
    return DateFormat.MMMd().format(DateTime(2000, month, day));
  }
  final date = iso == null ? null : DateTime.tryParse(iso);
  if (date == null) return null;
  final format = withDay ? DateFormat.yMMMd() : DateFormat.yMMM();
  return format.format(date.toLocal());
}

/// When a user was last online: an ISO time (Jikan) as a localized date and time, MAL's
/// "Now" translated, any other text of MAL's page ("5 minutes ago") as MAL gives it.
String? formatProfileLastOnline(String? raw) {
  final text = raw?.trim();
  if (text == null || text.isEmpty) return null;
  if (text.toLowerCase() == 'now') return S.current.Prof_Online_Now;
  final date = DateTime.tryParse(text);
  if (date == null) return text;
  return DateFormat.yMMMd().add_jm().format(date.toLocal());
}

/// Avatar, name and key numbers of a profile.
///
/// It follows the theme: on the page surface with `onSurface` text, like the rest of the app
/// (light header in light mode, dark in dark and black). When the signed-in user picked a
/// profile background, the picture fills the header behind the image scrim token and the
/// text uses `onImageScrim`, so it reads on any picture.
///
/// Inside a `SliverAppBar.flexibleSpace` it only paints the band between the toolbar and the
/// [bottomInset] left for the tab bar: the toolbar and the tabs stay on the opaque themed app
/// bar, so the title, icons, tabs and status bar keep the theme's contrast. While the app bar
/// collapses the band slides up under the toolbar (clipped, no opacity layer). Anywhere else
/// (the quick sheet) it fills its parent.
class ProfileHeader extends StatefulWidget {
  final UserProfileData data;
  final bool isSelf;
  final double bottomInset;

  const ProfileHeader({
    super.key,
    required this.data,
    required this.isSelf,
    this.bottomInset = 0,
  });

  /// Height of the band (avatar, name, numbers) inside the profile app bar.
  static const double bandHeight = 120;

  @override
  State<ProfileHeader> createState() => _ProfileHeaderState();
}

class _ProfileHeaderState extends State<ProfileHeader> {
  final _store = ProfileBackgroundStore.instance;

  /// The banner the user shares through MyWatchList (the sidebar picture), seen by everyone.
  String? _sharedUrl;

  /// This phone's copy of that banner (own profile only), shown before the online one.
  String? _bannerPath;

  Future<void> _loadBanner() async {
    final path = await SidebarBackgroundManager.instance.getCurrentBackgroundImagePath();
    if (mounted && path != _bannerPath) setState(() => _bannerPath = path);
  }

  @override
  void initState() {
    super.initState();
    _loadShared();
    if (widget.isSelf) {
      SidebarBackgroundManager.changes.addListener(_onBannerChanged);
      _loadBanner();
      _store.addListener(_onBackgroundChanged);
      _store.load(widget.data.username).then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    if (widget.isSelf) {
      _store.removeListener(_onBackgroundChanged);
      SidebarBackgroundManager.changes.removeListener(_onBannerChanged);
    }
    super.dispose();
  }

  @override
  void didUpdateWidget(ProfileHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.username != widget.data.username) _loadShared();
  }

  void _loadShared() {
    final name = widget.data.username;
    SharedBanners.instance.urlOf(name).then((url) {
      if (mounted && widget.data.username == name && url != _sharedUrl) setState(() => _sharedUrl = url);
    });
  }

  void _onBannerChanged() {
    _loadBanner();
    _loadShared();
  }

  void _onBackgroundChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final bgPath = widget.isSelf ? (_bannerPath ?? _store.cached(widget.data.username)) : null;
    final url = bgPath == null ? _sharedUrl : null;
    final hasPicture = bgPath != null || url != null;
    // The band is built here once per data or picture change; only [_CollapsingBand] reads
    // the app bar's scroll extent, so scrolling never rebuilds the content.
    final band = _CollapsingBand(
      bottomInset: widget.bottomInset,
      child: ProfileHeaderBand(
        data: widget.data,
        backgroundPath: bgPath,
        backgroundUrl: url,
        isSelf: widget.isSelf,
        drawPicture: !hasPicture,
      ),
    );
    if (!hasPicture) return band;
    // The banner covers the whole header, status bar and toolbar included (owner request), down
    // to the tab strip; a scrim keeps the toolbar icons and the name readable.
    final tokens = AppColors.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: EdgeInsets.only(bottom: widget.bottomInset),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _Picture(path: bgPath, url: url),
              // Two plain two-colour gradients (top for the toolbar icons, bottom for the name):
              // a four-stop gradient over the whole collapsing header crashed the emulator's
              // renderer while scrolling.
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

/// Places [child] between the toolbar and the tab bar of a `SliverAppBar`, sliding it up
/// under the toolbar as the bar collapses. Without an app bar around, [child] fills the box.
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
    // minExtent = status bar + toolbar + tab bar; the band is what the bar adds above that.
    final top = settings.minExtent - bottomInset;
    final band = settings.maxExtent - settings.minExtent;
    if (band <= 0) return const SizedBox.shrink();
    // Fades out as it slides under the toolbar instead of being cut by a hard line (the line
    // showed over a banner covering the whole header). Gone before it reaches the toolbar.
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

/// The content of the header: optional picture with its scrim, avatar, name, join date and
/// number of entries.
class ProfileHeaderBand extends StatelessWidget {
  final UserProfileData data;

  /// The local profile background, null for none (the header then sits on the surface).
  final String? backgroundPath;

  /// The banner the user shares (used when there is no local [backgroundPath]).
  final String? backgroundUrl;

  /// The signed-in user's own profile: a long press on the avatar picks its frame.
  final bool isSelf;

  /// False when the picture is drawn behind the whole header instead ([ProfileHeader]): the
  /// band then only lays out its text for a picture.
  final bool drawPicture;

  const ProfileHeaderBand({
    super.key,
    required this.data,
    this.backgroundPath,
    this.backgroundUrl,
    this.isSelf = false,
    this.drawPicture = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final tokens = AppColors.of(context);
    final s = S.of(context);
    final onPicture = backgroundPath != null || backgroundUrl != null;
    final nameColor = onPicture ? tokens.onImageScrim : cs.onSurface;
    final detailColor = onPicture ? tokens.onImageScrim : cs.onSurfaceVariant;
    final joined = formatProfileDate(data.joined, withDay: false);
    final entries = data.anime.totalEntries + data.manga.totalEntries;
    final details = [
      if (joined != null) s.Prof_Joined(joined),
      if (entries > 0) s.Prof_Entry_Count(entries),
    ].join(' · ');

    return Stack(
      fit: StackFit.expand,
      children: [
        if (onPicture && drawPicture) ...[
          _Picture(path: backgroundPath, url: backgroundUrl),
          // The text sits in the lower part: full scrim there (white text ≥ 4.5:1 on a white
          // picture), fading out towards the top so the picture still shows.
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.35],
                colors: [tokens.imageScrim.withValues(alpha: 0.25), tokens.imageScrim],
              ),
            ),
          ),
        ],
        Align(
          alignment: AlignmentDirectional.bottomStart,
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 8, 16, 16),
            child: Row(
              children: [
                _Avatar(url: data.pictureUrl, username: data.username, isSelf: isSelf),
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
                              data.username,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: nameColor,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (data.isSupporter) ...[
                            const SizedBox(width: 8),
                            _SupporterBadge(label: s.Mpe_Supporter),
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
        ),
      ],
    );
  }
}

/// The "Supporter" mark next to the name, on the tonal container colours so it reads on the
/// surface and on a picture alike.
class _SupporterBadge extends StatelessWidget {
  final String label;

  const _SupporterBadge({required this.label});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        borderRadius: BorderRadius.circular(10),
      ),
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
  final String username;
  final bool isSelf;

  static const double _size = 72;

  const _Avatar({required this.url, required this.username, required this.isSelf});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final url = this.url;
    const placeholder = SizedBox.square(dimension: _size, child: PersonPlaceholder());
    return PreviewableImageHero(
      url: url,
      placeholderSize: const Size(_size, _size),
      onLongPress: isSelf ? () => showAvatarFrameSheet(context, username: username) : null,
      child: FramedAvatar(
        username: username,
        size: _size,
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
      // Decoded once at the screen width. Sized from the layout (AppImage's default), the
      // picture behind the collapsing header got a new decode size on every scrolled frame:
      // one decode and one texture per frame, enough to crash the emulator's GPU.
      final media = MediaQuery.of(context);
      return Image(
        image: AppImage.provider(
          link,
          logicalWidth: media.size.width,
          devicePixelRatio: media.devicePixelRatio,
        ),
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

/// The place of an IANA time zone, as people read it: `America/Los_Angeles` gives
/// `Los Angeles`, `America/Argentina/Buenos_Aires` gives `Buenos Aires`; `UTC` stays. Null for
/// an empty zone.
String? timeZoneLabel(String? zone) {
  final z = zone?.trim() ?? '';
  if (z.isEmpty) return null;
  return z.split('/').last.replaceAll('_', ' ');
}
