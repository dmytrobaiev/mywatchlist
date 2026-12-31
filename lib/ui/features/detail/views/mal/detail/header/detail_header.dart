import 'package:auto_size_text/auto_size_text.dart';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/domain/models/constants.dart' show TitleLang;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/header/cover_card.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/header/header_background.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/header/header_meta.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';

/// Expanded part of the app bar: faded background (the metadata API's banner, else the
/// cover), title (the show's logo in the title language when there is one, else two lines
/// of text), cover card with the meta column.
///
/// The height is a pure function of the data ([extentFor]) so the app bar
/// never measures the content and does not jump when a source answers.
class DetailHeader extends StatelessWidget {
  static const double toolbarHeight = 40.0;
  static const double tabBarHeight = 48.0;
  /// Same height with or without a logo: the header never jumps when the logo arrives.
  static const double _titleHeight = 76.0;
  static const double _gap = 10.0;

  final DetailData data;
  final String title;
  final TitleLang titleLang;
  final ValueChanged<TitleLang> onTitleLangChanged;
  final VoidCallback? onMoreInfo;

  const DetailHeader({
    super.key,
    required this.data,
    required this.title,
    required this.titleLang,
    required this.onTitleLangChanged,
    this.onMoreInfo,
  });

  /// Height of the app bar when expanded, without the status bar: `SliverAppBar` adds the top
  /// padding to `expandedHeight` itself (counted twice, it left a status bar of empty space
  /// under the cover). Toolbar, header content and tab bar; the next-episode countdown sits
  /// in the synopsis.
  static double extentFor(DetailData data) =>
      toolbarHeight +
      _titleHeight +
      _gap +
      DetailCoverCard.height +
      _gap +
      tabBarHeight;

  /// The logo matching the title language (English for romaji), else null.
  String? get _logoUrl => data.art?.logoFor(switch (titleLang) {
        TitleLang.ja => 'ja',
        TitleLang.en || TitleLang.ro => 'en',
      });

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final content = Padding(
      padding: EdgeInsets.only(top: topInset + toolbarHeight, bottom: tabBarHeight),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: SizedBox(
              height: _titleHeight,
              width: double.infinity,
              child: Center(child: _Title(title, logoUrl: _logoUrl)),
            ),
          ),
          const SizedBox(height: _gap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: DetailCoverCard.height,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    flex: 9,
                    child: DetailCoverCard(
                      data: data,
                      titleLang: titleLang,
                      onTitleLangChanged: onTitleLangChanged,
                      onMoreInfo: onMoreInfo,
                    ),
                  ),
                  Expanded(flex: 8, child: DetailHeaderMeta(data: data)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final hasBanner = data.art?.background != null;
    final backgroundUrl = hasBanner
        ? data.art!.background
        : (data.artPending ? null : data.coverUrl);
    return Stack(
      fit: StackFit.expand,
      children: [
        DetailHeaderBackground(
          url: backgroundUrl,
          banner: hasBanner,
          fallbackUrl: data.coverUrl,
        ),
        if (data.hasContent) Material(color: Colors.transparent, child: content) else content,
      ],
    );
  }
}

/// The show's logo when there is one, else the title in at most two lines, shrunk to fit.
/// A tap switches between the logo and the text; a long press copies the title.
class _Title extends StatefulWidget {
  final String text;
  final String? logoUrl;

  const _Title(this.text, {this.logoUrl});

  @override
  State<_Title> createState() => _TitleState();
}

class _TitleState extends State<_Title> {
  bool _showText = false;

  @override
  Widget build(BuildContext context) {
    final text = widget.text;
    final logo = widget.logoUrl;
    final textWidget = AutoSizeText(
      text,
      maxLines: 2,
      minFontSize: 14,
      textAlign: TextAlign.center,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
    );
    final showLogo = logo != null && !_showText;
    return Semantics(
      label: showLogo ? text : null,
      excludeSemantics: showLogo,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: logo == null ? null : () => setState(() => _showText = !_showText),
        onLongPress: text.isEmpty || text == '?'
            ? null
            : () async {
                final messenger = ScaffoldMessenger.maybeOf(context);
                await Clipboard.setData(ClipboardData(text: text));
                messenger
                  ?..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text(S.current.Dh_Title_Copied)));
              },
        child: !showLogo
            ? textWidget
            : _Logo(url: logo, fallback: textWidget),
      ),
    );
  }
}

/// A transparent logo. On a light page it gets a soft dark halo (its own shape, blurred), so
/// the many white logos stay readable; dark logos barely change.
class _Logo extends StatelessWidget {
  final String url;
  final Widget fallback;

  const _Logo({required this.url, required this.fallback});

  @override
  Widget build(BuildContext context) {
    final logo = AppImage(
      key: ValueKey(url),
      url: url,
      fit: BoxFit.contain,
      fadeInDuration: const Duration(milliseconds: 200),
      placeholder: (_) => fallback,
      errorWidget: (_) => fallback,
    );
    if (Theme.of(context).brightness == Brightness.dark) return logo;
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 5, sigmaY: 5, tileMode: TileMode.decal),
            child: ColorFiltered(
              colorFilter: ColorFilter.mode(Colors.black.withValues(alpha: .55), BlendMode.srcIn),
              child: AppImage(
                url: url,
                fit: BoxFit.contain,
                placeholder: (_) => const SizedBox.shrink(),
                errorWidget: (_) => const SizedBox.shrink(),
              ),
            ),
          ),
        ),
        logo,
      ],
    );
  }
}
