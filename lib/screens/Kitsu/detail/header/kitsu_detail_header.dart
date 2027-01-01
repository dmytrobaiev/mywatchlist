import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_format.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_widgets.dart' show KitsuChipLabel, KitsuScoreRing;
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/user/preferences/preferences.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart' show kitsuScoreRole;
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';

/// The expanded app bar of the Kitsu title page (the MAL page's header): Kitsu's cover picture
/// faded into the page (the poster without one), the title in two lines (Kitsu has no logos),
/// the poster card and the facts column.
///
/// Its height never depends on the data, so the app bar does not jump when the title arrives.
class KitsuDetailHeader extends StatelessWidget {
  static const double toolbarHeight = 40.0;
  static const double tabBarHeight = 48.0;
  static const double _titleHeight = 76.0;
  static const double _gap = 10.0;

  static const double extent = toolbarHeight + _titleHeight + _gap + KitsuPosterCard.height + _gap + tabBarHeight;

  final KitsuDetailData data;
  final String title;
  final KitsuTitleLang? titleLang;
  final ValueChanged<KitsuTitleLang> onTitleLangChanged;
  final VoidCallback? onMoreInfo;
  final void Function(KitsuRanking ranking)? onRanking;

  /// Adds or removes the title from the favourites (signed in).
  final VoidCallback? onFavourite;

  /// "Now" of the countdown (tests).
  final DateTime now;

  const KitsuDetailHeader({
    super.key,
    required this.data,
    required this.title,
    required this.titleLang,
    required this.onTitleLangChanged,
    required this.now,
    this.onMoreInfo,
    this.onRanking,
    this.onFavourite,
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
              child: Center(child: _Title(title)),
            ),
          ),
          const SizedBox(height: _gap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: KitsuPosterCard.height,
              child: Row(
                children: [
                  Expanded(
                    flex: 9,
                    child: KitsuPosterCard(
                      data: data,
                      titleLang: titleLang,
                      onTitleLangChanged: onTitleLangChanged,
                      onMoreInfo: onMoreInfo,
                    ),
                  ),
                  Expanded(
                    flex: 8,
                    child: KitsuHeaderMeta(data: data, now: now, onRanking: onRanking, onFavourite: onFavourite),
                  ),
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
        KitsuHeaderBackground(
          url: data.hasContent ? (banner ?? data.posterUrl) : null,
          banner: banner != null,
          fallbackUrl: data.posterUrl,
        ),
        Material(color: Colors.transparent, child: content),
      ],
    );
  }
}

/// The picture behind the header, faded into the page colour (the MAL page's): a wide cover
/// gets a lighter veil than the poster. With the "detail background" preference off, or no
/// picture, it is the page colour.
class KitsuHeaderBackground extends StatelessWidget {
  final String? url;
  final bool banner;
  final String? fallbackUrl;

  const KitsuHeaderBackground({super.key, this.url, this.banner = false, this.fallbackUrl});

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
            ? const SizedBox.expand(key: ValueKey('kitsu-bg-empty'))
            : Stack(
                key: ValueKey('kitsu-bg-$banner-$picture'),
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

/// The title in at most two lines; a long press copies it.
class _Title extends StatelessWidget {
  final String text;

  const _Title(this.text);

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: text.isEmpty
          ? null
          : () async {
              final messenger = ScaffoldMessenger.maybeOf(context);
              await Clipboard.setData(ClipboardData(text: text));
              messenger
                ?..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(S.current.Dh_Title_Copied)));
            },
      child: AutoSizeText(
        text,
        maxLines: 2,
        minFontSize: 14,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// Poster (tap: zoomable picture), the title language switch and the More info button.
class KitsuPosterCard extends StatelessWidget {
  static const double height = 300.0;

  final KitsuDetailData data;
  final KitsuTitleLang? titleLang;
  final ValueChanged<KitsuTitleLang> onTitleLangChanged;
  final VoidCallback? onMoreInfo;

  const KitsuPosterCard({
    super.key,
    required this.data,
    required this.titleLang,
    required this.onTitleLangChanged,
    this.onMoreInfo,
  });

  @override
  Widget build(BuildContext context) {
    final poster = data.posterUrl;
    final radius = BorderRadius.circular(10);
    final tag = 'kitsu-poster-${data.kind.path}-${data.key}';
    final langs = data.titleLangs;
    final scheme = Theme.of(context).colorScheme;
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
                onTap: poster == null
                    ? null
                    : () => zoomInImageList(
                          context,
                          [poster],
                          0,
                          [tag],
                          [
                            AppImage.provider(poster,
                                logicalHeight: height,
                                devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
                                fit: BoxFit.cover),
                          ],
                        ),
                child: AppImage(
                  url: poster,
                  height: height,
                  placeholderColor: scheme.surfaceContainerHighest,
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
                  child: KitsuTitleLangSwitch(langs: langs, value: titleLang!, onChanged: onTitleLangChanged),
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

/// The MAL cover's segmented switch with the titles Kitsu has: English, romanized, Japanese and
/// the canonical title when it is none of those. It opens on the account's title preference; a
/// tap changes this page only.
class KitsuTitleLangSwitch extends StatelessWidget {
  final List<KitsuTitleLang> langs;
  final KitsuTitleLang value;
  final ValueChanged<KitsuTitleLang> onChanged;

  const KitsuTitleLangSwitch({super.key, required this.langs, required this.value, required this.onChanged});

  static (String, String) labels(KitsuTitleLang l) {
    final s = S.current;
    return switch (l) {
      KitsuTitleLang.en => (s.Dh_Lang_English, s.Dh_Lang_English_Long),
      KitsuTitleLang.enJp => (s.Dh_Lang_Romaji, s.Dh_Lang_Romaji_Long),
      KitsuTitleLang.jaJp => (s.Dh_Lang_Japanese, s.Dh_Lang_Japanese_Long),
      KitsuTitleLang.canonical => (s.Kti_Lang_Canonical, s.Kti_Lang_Canonical_Long),
    };
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: S.current.Dh_Title_Language,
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

  Widget _segment(ColorScheme scheme, KitsuTitleLang lang, (String, String) label, BorderRadius radius) {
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
            key: ValueKey('kitsu-lang-${lang.name}'),
            borderRadius: radius,
            onTap: selected ? null : () => onChanged(lang),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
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
      ),
    );
  }
}

/// The facts right of the poster (the MAL page's column): Kitsu's rating rank and the age
/// rating, the score ring with Kitsu's approval, the type / season / status chips, then the
/// user's progress, the next release's countdown, the start date and the studio, the
/// popularity rank and the members with the favourites (a tap on the heart adds or removes the
/// favourite).
class KitsuHeaderMeta extends StatelessWidget {
  final KitsuDetailData data;
  final DateTime now;
  final void Function(KitsuRanking ranking)? onRanking;
  final VoidCallback? onFavourite;

  const KitsuHeaderMeta({super.key, required this.data, required this.now, this.onRanking, this.onFavourite});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final faded = theme.colorScheme.onSurface.withValues(alpha: .65);
    final d = data.detail;
    final facts = d == null ? const <(String, String)>[] : kitsuHeaderFacts(data, now);
    final gap = facts.length > 2 ? 5.0 : 9.0;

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

    final rank = d?.averageRatingRank;
    final popular = d?.userCountRank;
    final average = d?.averageRating;
    final score = average?.round();
    final role = score == null ? null : kitsuScoreRole(context, score);
    final ratings = data.ratings?.total ?? 0;
    final chips = d == null ? const <String>[] : kitsuHeaderChips(d);
    final adult = d?.ageRating?.toUpperCase() == 'R18';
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
                      onTap: rank == null || onRanking == null ? null : () => onRanking!(KitsuRanking.rated),
                      child: Semantics(
                        label: s.Dh_Rank,
                        child: Text(
                          rank == null ? '# ?' : '# ${KitsuDetailFormat.number(rank)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: textTheme.titleLarge,
                        ),
                      ),
                    ),
                  ),
                  if (d?.ageRating != null) ...[
                    const SizedBox(width: 8),
                    KitsuChipLabel(d!.ageRating!, role: adult ? AppColors.of(context).danger : null),
                  ],
                ]),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (score != null) ...[
                      KitsuScoreRing(score: score, color: role!.color, size: 30, label: const SizedBox.shrink()),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Text(
                        average == null ? '?' : KitsuMediaFormat.score(average),
                        style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600, color: role?.color),
                      ),
                    ),
                  ],
                ),
                if (ratings > 0) ...[
                  const SizedBox(height: 2),
                  Text(
                    KitsuMediaFormat.ratings(ratings),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: textTheme.labelSmall,
                  ),
                ],
                if (chips.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 4, runSpacing: 4, children: [for (final c in chips) KitsuChipLabel(c)]),
                ],
                for (final (label, value) in facts) fact(label, value),
                if (d != null) ...[
                  if (popular != null)
                    InkWell(
                      onTap: onRanking == null ? null : () => onRanking!(KitsuRanking.popular),
                      child: fact(s.Dh_Popularity, '# ${KitsuDetailFormat.number(popular)}'),
                    ),
                  fact(
                    s.Dh_Members,
                    d.userCount == null ? '?' : KitsuDetailFormat.number(d.userCount!),
                    trailing: data.favourites <= 0 && onFavourite == null
                        ? null
                        : _Favourites(data: data, onTap: onFavourite),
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

class _Favourites extends StatelessWidget {
  final KitsuDetailData data;
  final VoidCallback? onTap;

  const _Favourites({required this.data, this.onTap});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final style = Theme.of(context).textTheme.labelLarge;
    final fav = data.isFavourite;
    return Semantics(
      button: onTap != null,
      label: [
        s.Dsb_Favorites_Semantics(KitsuDetailFormat.number(data.favourites)),
        if (onTap != null) fav ? s.Kr_Unfavourite : s.Kr_Favourite,
      ].join(', '),
      excludeSemantics: true,
      child: InkWell(
        key: const ValueKey('kitsu-header-favourite'),
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(start: 8, end: 2),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(fav ? Icons.favorite : Icons.favorite_border, size: 14, color: AppColors.of(context).dropped.color),
            const SizedBox(width: 3),
            Text(KitsuDetailFormat.compact(data.favourites), maxLines: 1, style: style),
          ]),
        ),
      ),
    );
  }
}

/// The header's chips: type (with its length), season or year, status.
List<String> kitsuHeaderChips(KitsuMediaDetail d) {
  final s = S.current;
  final total = d.total;
  final type = d.subtype == null ? null : KitsuMediaFormat.subtype(d.subtype);
  final length = total <= 0
      ? null
      : d.isAnime
          ? s.Kmp_Episodes_Short(total)
          : s.Kmp_Chapters_Short(total);
  return [
    if (type != null && type.isNotEmpty) length == null ? type : '$type · $length',
    if (d.isAnime && d.season != null && d.startDate != null)
      KitsuMediaFormat.season(d.season, d.startDate)
    else if (d.startDate != null)
      '${d.startDate!.year}',
    if (d.status != null) KitsuMediaFormat.status(d.status, d.kind),
  ];
}

/// The labelled facts of the header, at most three, in order: the user's progress (with
/// their total), the next release's countdown, the start date, the first studio (the first
/// serialization for a manga).
List<(String, String)> kitsuHeaderFacts(KitsuDetailData data, DateTime now) {
  final s = S.current;
  final d = data.detail!;
  final out = <(String, String)>[];
  final e = data.entry;
  if (e != null) {
    final total = d.total;
    out.add((s.Skd_Progress, total > 0 ? '${e.progress} / $total' : '${e.progress}'));
  }
  final next = d.nextRelease;
  final when = next == null ? null : KitsuDetailFormat.countdown(next, now: now);
  if (when != null) out.add((s.Kmp_Next_Release, when));
  if (d.startDate != null) {
    out.add((d.isAnime ? s.Dh_Aired : s.Kmp_Published, KitsuMediaFormat.date(d.startDate)));
  }
  final makers = d.productionsOf(d.isAnime ? 'STUDIO' : 'SERIALIZATION');
  if (makers.isNotEmpty) {
    out.add((d.isAnime ? s.Dh_Studios : s.Dh_Serialization, makers.map((p) => p.name).join(', ')));
  }
  return out.take(3).toList();
}
