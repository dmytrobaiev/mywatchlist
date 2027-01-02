import 'dart:ui' show ImageFilter;

import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_widgets.dart' show AnilistScoreRing;
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Anilist/media/anilist_media_format.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_labels.dart';
import 'package:mywatchlist/widgets/Anilist/search/anilist_result_tiles.dart' show anilistScoreRole;
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';

/// The expanded app bar of the AniList title page (the MAL page's header): AniList's banner
/// faded into the page (the cover without one), the title logo (else the title in two
/// lines), the cover card and the facts column.
///
/// Its height never depends on the data, so the app bar does not jump when a source answers.
class AnilistDetailHeader extends StatelessWidget {
  static const double toolbarHeight = 40.0;
  static const double tabBarHeight = 48.0;
  static const double _titleHeight = 76.0;
  static const double _gap = 10.0;

  static const double extent = toolbarHeight + _titleHeight + _gap + AnilistCoverCard.height + _gap + tabBarHeight;

  final AnilistDetailData data;
  final String title;
  final AnilistTitleLang? titleLang;
  final ValueChanged<AnilistTitleLang> onTitleLangChanged;
  final VoidCallback? onMoreInfo;
  final void Function(AnilistRanking ranking)? onRanking;

  /// "Now" of the countdown (tests).
  final DateTime now;

  const AnilistDetailHeader({
    super.key,
    required this.data,
    required this.title,
    required this.titleLang,
    required this.onTitleLangChanged,
    required this.now,
    this.onMoreInfo,
    this.onRanking,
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
              child: Center(child: _Title(title, logoUrl: data.logoFor(titleLang))),
            ),
          ),
          const SizedBox(height: _gap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: AnilistCoverCard.height,
              child: Row(
                children: [
                  Expanded(
                    flex: 9,
                    child: AnilistCoverCard(
                      data: data,
                      titleLang: titleLang,
                      onTitleLangChanged: onTitleLangChanged,
                      onMoreInfo: onMoreInfo,
                    ),
                  ),
                  Expanded(flex: 8, child: AnilistHeaderMeta(data: data, now: now, onRanking: onRanking)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final banner = data.bannerUrl;
    return Stack(
      fit: StackFit.expand,
      children: [
        AnilistHeaderBackground(
          url: data.hasContent ? (banner ?? data.coverUrl) : null,
          banner: banner != null,
          fallbackUrl: data.coverUrl,
        ),
        Material(color: Colors.transparent, child: content),
      ],
    );
  }
}

/// The picture behind the header, faded into the page colour (the MAL page's): a wide banner
/// gets a lighter veil than the cover. With the "detail background" preference off, or no
/// picture, it is the page colour.
class AnilistHeaderBackground extends StatelessWidget {
  final String? url;
  final bool banner;
  final String? fallbackUrl;

  const AnilistHeaderBackground({super.key, this.url, this.banner = false, this.fallbackUrl});

  static bool _show(BuildContext context) {
    try {
      return context.select((PreferencesBloc bloc) => bloc.state.content.showDetailBackground);
    } on Object {
      return Preferences.content.showDetailBackground;
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).scaffoldBackgroundColor;
    final picture = url;
    return ColoredBox(
      color: color,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: !_show(context) || picture == null || picture.isEmpty
            ? const SizedBox.expand(key: ValueKey('anilist-bg-empty'))
            : Stack(
                key: ValueKey('anilist-bg-$banner-$picture'),
                fit: StackFit.expand,
                children: [
                  AppImage(
                    url: picture,
                    fit: BoxFit.cover,
                    errorWidget: (_) => fallbackUrl == null || fallbackUrl == picture
                        ? const SizedBox.shrink()
                        : AppImage(url: fallbackUrl!, fit: BoxFit.cover, errorWidget: (_) => const SizedBox.shrink()),
                  ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: banner
                            ? [color.withValues(alpha: .55), color.withValues(alpha: .75), color]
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

/// The logo when there is one, else the title in at most two lines; a tap switches between
/// them, a long press copies the title.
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
        onLongPress: text.isEmpty
            ? null
            : () async {
                final messenger = ScaffoldMessenger.maybeOf(context);
                await Clipboard.setData(ClipboardData(text: text));
                messenger
                  ?..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text(S.current.Dh_Title_Copied)));
              },
        child: showLogo ? _Logo(url: logo, fallback: textWidget) : textWidget,
      ),
    );
  }
}

/// A transparent logo; on a light page it gets a soft dark halo so white logos stay readable.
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

/// Cover (tap: zoomable picture), the title language switch and the More info button.
class AnilistCoverCard extends StatelessWidget {
  static const double height = 300.0;

  final AnilistDetailData data;
  final AnilistTitleLang? titleLang;
  final ValueChanged<AnilistTitleLang> onTitleLangChanged;
  final VoidCallback? onMoreInfo;

  const AnilistCoverCard({
    super.key,
    required this.data,
    required this.titleLang,
    required this.onTitleLangChanged,
    this.onMoreInfo,
  });

  @override
  Widget build(BuildContext context) {
    final cover = data.coverUrl;
    final radius = BorderRadius.circular(10);
    final tag = data.heroTag ?? 'anilist-cover-${data.id}';
    final langs = data.titleLangs;
    final scheme = Theme.of(context).colorScheme;
    final accent = AnilistMediaFormat.hexColor(data.detail?.coverColor) ?? scheme.surfaceContainerHighest;
    return Hero(
      tag: tag,
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox(
          height: height,
          child: Stack(
            children: [
              InkWell(
                splashColor: AppColors.imageSplash,
                highlightColor: AppColors.imageHighlight,
                borderRadius: radius,
                onTap: cover == null
                    ? null
                    : () => zoomInImageList(
                          context,
                          [cover],
                          0,
                          [tag],
                          [
                            AppImage.provider(cover,
                                logicalHeight: height,
                                devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                                fit: BoxFit.cover),
                          ],
                        ),
                child: AppImage(
                  url: cover,
                  height: height,
                  placeholderColor: accent,
                  imageBuilder: (context, provider) => Ink(
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      image: DecorationImage(fit: BoxFit.cover, image: provider),
                    ),
                  ),
                ),
              ),
              if (langs.isNotEmpty && titleLang != null)
                PositionedDirectional(
                  top: 6,
                  end: 6,
                  child: AnilistTitleLangSwitch(
                    langs: langs,
                    value: titleLang!,
                    nativeIsJapanese: (data.detail?.country ?? 'JP') == 'JP',
                    onChanged: onTitleLangChanged,
                  ),
                ),
              PositionedDirectional(bottom: 6, end: 6, child: _MoreInfoButton(onPressed: onMoreInfo)),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoreInfoButton extends StatelessWidget {
  final VoidCallback? onPressed;

  const _MoreInfoButton({this.onPressed});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: S.current.Dh_More_Info,
      child: Material(
        color: scheme.surface.withValues(alpha: onPressed == null ? .5 : .9),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Icon(Icons.info, color: onPressed == null ? scheme.onSurface.withValues(alpha: .4) : scheme.onSurface),
          ),
        ),
      ),
    );
  }
}

/// The MAL cover's segmented switch with the titles AniList has: romaji, English, native. It
/// opens on the user's preferred title; a tap changes this page only.
class AnilistTitleLangSwitch extends StatelessWidget {
  final List<AnilistTitleLang> langs;
  final AnilistTitleLang value;
  final bool nativeIsJapanese;
  final ValueChanged<AnilistTitleLang> onChanged;

  const AnilistTitleLangSwitch({
    super.key,
    required this.langs,
    required this.value,
    required this.onChanged,
    this.nativeIsJapanese = true,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final scheme = Theme.of(context).colorScheme;
    (String, String) labels(AnilistTitleLang l) => switch (l) {
          AnilistTitleLang.romaji => (s.Dh_Lang_Romaji, s.Dh_Lang_Romaji_Long),
          AnilistTitleLang.english => (s.Dh_Lang_English, s.Dh_Lang_English_Long),
          AnilistTitleLang.native => nativeIsJapanese
              ? (s.Dh_Lang_Japanese, s.Dh_Lang_Japanese_Long)
              : (s.Skd_Lang_Original, s.Skd_Original_Title),
        };
    return Semantics(
      label: s.Dh_Title_Language,
      container: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < langs.length; i++)
            _segment(
              scheme,
              langs[i],
              labels(langs[i]),
              BorderRadius.horizontal(
                left: Radius.circular(i == 0 ? 12 : 4),
                right: Radius.circular(i == langs.length - 1 ? 12 : 4),
              ),
            ),
        ],
      ),
    );
  }

  Widget _segment(ColorScheme scheme, AnilistTitleLang lang, (String, String) label, BorderRadius radius) {
    final selected = value == lang;
    return Semantics(
      button: true,
      selected: selected,
      label: label.$2,
      excludeSemantics: true,
      child: SizedBox(
        width: 30,
        height: 25,
        child: Material(
          color: selected ? scheme.surfaceContainerLow : Colors.black.withValues(alpha: .35),
          elevation: selected ? 2 : 0,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: selected ? null : () => onChanged(lang),
            child: Center(
              child: Text(label.$1,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: selected ? scheme.primary : Colors.white,
                  )),
            ),
          ),
        ),
      ),
    );
  }
}

/// The best ranking of a kind for the header (all time first): rated or popular.
AnilistRanking? anilistTopRanking(AnilistMediaDetail d, {required bool rated}) {
  for (final r in d.topRankings) {
    if (r.rated == rated) return r;
  }
  return null;
}

/// The facts right of the cover (the MAL page's column): AniList rank and 18+ mark, the
/// score ring with AniList's %, the users who scored it, the format / season / status chips,
/// then the user's progress or the next episode's countdown, the season, the studio, the
/// popularity rank and the members with the favourites.
class AnilistHeaderMeta extends StatelessWidget {
  final AnilistDetailData data;
  final DateTime now;
  final void Function(AnilistRanking ranking)? onRanking;

  const AnilistHeaderMeta({super.key, required this.data, required this.now, this.onRanking});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final locale = Localizations.localeOf(context).toString();
    final countFormat = NumberFormat.decimalPattern(locale);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final scheme = theme.colorScheme;
    final faded = scheme.onSurface.withValues(alpha: .65);
    final d = data.detail;
    final facts = d == null ? const <(String, String)>[] : anilistHeaderFacts(d, now);
    final gap = facts.length > 3 ? 5.0 : 9.0;

    Widget fact(String label, String value, {Widget? trailing}) => Padding(
          padding: EdgeInsets.only(top: gap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: textTheme.bodySmall?.copyWith(color: faded)),
              const SizedBox(height: 2),
              Row(children: [
                Flexible(
                  child: Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: textTheme.labelLarge),
                ),
                if (trailing != null) trailing,
              ]),
            ],
          ),
        );

    final rated = d == null ? null : anilistTopRanking(d, rated: true);
    final popular = d == null ? null : anilistTopRanking(d, rated: false);
    final score = d?.weightedScore;
    final scored = d?.scoreDistribution.values.fold<int>(0, (a, b) => a + b) ?? 0;
    final role = score == null ? null : anilistScoreRole(context, score);
    final chips = d == null
        ? const <String>[]
        : [
            if (d.format != null) AnilistLabels.format(d.format!),
            if (d.season != null && d.seasonYear != null)
              '${AnilistLabels.season(d.season!)} ${d.seasonYear}'
            else if (d.seasonYear != null)
              '${d.seasonYear}',
            if (d.status != null) AnilistLabels.status(d.status!),
          ];
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 16),
      child: LayoutBuilder(
        builder: (context, constraints) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(
            width: constraints.maxWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Flexible(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: rated == null || onRanking == null ? null : () => onRanking!(rated),
                      child: Semantics(
                        label: s.Dh_Rank,
                        child: Text(
                          rated == null ? '# ?' : '# ${countFormat.format(rated.rank)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleLarge,
                        ),
                      ),
                    ),
                  ),
                  if (d?.isAdult ?? false) ...[const SizedBox(width: 8), const _AdultChip()],
                ]),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (score != null) ...[
                      AnilistScoreRing(
                        score: score,
                        color: role!.color,
                        size: 30,
                        label: const SizedBox.shrink(),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        score == null ? '?' : AnilistMediaFormat.percent(score),
                        style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600, color: role?.color),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${scored > 0 ? countFormat.format(scored) : '?'} ${s.Dh_Users}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall,
                ),
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final c in chips)
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh.withValues(alpha: .85),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            child: Text(c, style: textTheme.labelSmall?.copyWith(color: scheme.onSurface)),
                          ),
                        ),
                    ],
                  ),
                ],
                for (final (label, value) in facts) fact(label, value),
                if (d != null) ...[
                  if (popular != null)
                    fact(s.Dh_Popularity, '# ${countFormat.format(popular.rank)}'),
                  fact(
                    s.Dh_Members,
                    countFormat.format(d.popularity),
                    trailing: d.favourites <= 0
                        ? null
                        : Semantics(
                            label: S.current.Dsb_Favorites_Semantics(countFormat.format(d.favourites)),
                            excludeSemantics: true,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(start: 8),
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                Icon(d.isFavourite ? Icons.favorite : Icons.favorite_border,
                                    size: 14, color: AppColors.of(context).dropped.color),
                                const SizedBox(width: 3),
                                Text(AnilistMediaFormat.compact(d.favourites), maxLines: 1, style: textTheme.labelLarge),
                              ]),
                            ),
                          ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AdultChip extends StatelessWidget {
  const _AdultChip();

  @override
  Widget build(BuildContext context) {
    final role = AppColors.of(context).danger;
    return DecoratedBox(
      decoration: BoxDecoration(color: role.container, borderRadius: BorderRadius.circular(6)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          S.current.Dsb_Adult,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: role.onContainer, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

/// The labelled facts of the header, at most three, in order: the user's progress (with
/// their score), the next episode's countdown, the season or start date, the main studio.
List<(String, String)> anilistHeaderFacts(AnilistMediaDetail d, DateTime now) {
  final s = S.current;
  final out = <(String, String)>[];
  final e = d.entry;
  if (e != null && e.status != null && e.status != 'PLANNING') {
    final total = d.total;
    out.add((s.Skd_Progress, total > 0 ? '${e.progress} / $total' : '${e.progress}'));
  }
  final next = d.nextEpisode;
  final at = d.nextAiringAt;
  final when = at == null ? null : AnilistMediaFormat.countdown(at, now: now);
  if (next != null && when != null) out.add((s.Dsb_Next_Episode, s.Amp_Next_Episode(next, when)));
  if (d.startDate != null) out.add((d.isAnime ? s.Dh_Aired : s.Start_Date, AnilistMediaFormat.date(d.startDate!)));
  final studio = [for (final st in d.studios) if (st.main) st.name];
  if (studio.isNotEmpty) out.add((s.Dh_Studios, studio.join(', ')));
  return out.take(3).toList();
}
