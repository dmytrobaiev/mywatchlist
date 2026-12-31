import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/data/services/user/preferences/preferences.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';

/// Reads one field of the content preferences; rebuilds when it changes and
/// falls back to [Preferences.content] without a bloc above (tests).
T contentPref<T>(BuildContext context, T Function(ContentPreferences) read) {
  try {
    return context.select((PreferencesBloc bloc) => read(bloc.state.content));
  } on ProviderNotFoundException {
    return read(Preferences.content);
  }
}

/// Cover picture behind the header, faded into the page color from 78 % to
/// 100 % (as DailyAL). With the "detail background" preference off, or no
/// picture, it is just the page color. The picture is decoded at its
/// displayed size ([AppImage]) and the fade is a plain gradient.
class DetailHeaderBackground extends StatelessWidget {
  final String? url;

  /// A wide banner (metadata API) is a real picture, not a repeat of the cover: it gets a
  /// lighter veil (55 % at the top, 75 % in the middle) and still fades fully at the bottom.
  final bool banner;

  /// Shown when [url] does not load (the cover behind a banner).
  final String? fallbackUrl;

  const DetailHeaderBackground({super.key, this.url, this.banner = false, this.fallbackUrl});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).scaffoldBackgroundColor;
    final show = contentPref(context, (c) => c.showDetailBackground);
    final picture = url;
    return ColoredBox(
      color: color,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: !show || picture == null || picture.isEmpty
            ? const SizedBox.expand(key: ValueKey('detail-bg-empty'))
            : Stack(
                key: ValueKey('detail-bg-$banner-$picture'),
                fit: StackFit.expand,
                children: [
                  AppImage(
                    url: picture,
                    fit: BoxFit.cover,
                    errorWidget: (_) =>
                        fallbackUrl == null || fallbackUrl == picture
                            ? const SizedBox.shrink()
                            : AppImage(
                                url: fallbackUrl!,
                                fit: BoxFit.cover,
                                errorWidget: (_) => const SizedBox.shrink(),
                              ),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: banner
                            ? [
                                color.withValues(alpha: .55),
                                color.withValues(alpha: .75),
                                color,
                              ]
                            : [color.withValues(alpha: .78), color],
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
