import 'dart:ui' show ImageFilter;

import 'package:auto_size_text/auto_size_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/constants/constants.dart' show TitleLang;
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart' show SimklCoverLogo;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/MAL/detail/header/header_background.dart';
import 'package:mywatchlist/screens/Simkl/detail/sections/simkl_info_sections.dart' show simklTypeLabel;
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/widgets/Simkl/media/simkl_media_format.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';
import 'package:mywatchlist/widgets/common/image_preview.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The expanded app bar of the Simkl title page (the MAL page's header): faded banner, the
/// logo (else the title in two lines), the cover card and the facts column.
///
/// Its height never depends on the data, so the app bar does not jump when a source answers.
class SimklDetailHeader extends StatelessWidget {
  static const double toolbarHeight = 40.0;
  static const double tabBarHeight = 48.0;
  static const double _titleHeight = 76.0;
  static const double _gap = 10.0;

  static const double extent =
      toolbarHeight + _titleHeight + _gap + SimklCoverCard.height + _gap + tabBarHeight;

  final SimklDetailData data;
  final String title;
  final TitleLang? titleLang;
  final ValueChanged<TitleLang> onTitleLangChanged;
  final VoidCallback? onMoreInfo;

  /// "Now" of the countdown (tests).
  final DateTime now;

  const SimklDetailHeader({
    super.key,
    required this.data,
    required this.title,
    required this.titleLang,
    required this.onTitleLangChanged,
    required this.now,
    this.onMoreInfo,
  });

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;
    final logo = data.logoFor(titleLang ?? TitleLang.en);
    final content = Padding(
      padding: EdgeInsets.only(top: topInset + toolbarHeight, bottom: tabBarHeight),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: SizedBox(
              height: _titleHeight,
              width: double.infinity,
              child: Center(child: _Title(title, logoUrl: logo)),
            ),
          ),
          const SizedBox(height: _gap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              height: SimklCoverCard.height,
              child: Row(
                children: [
                  Expanded(
                    flex: 9,
                    child: SimklCoverCard(
                      data: data,
                      titleLang: titleLang,
                      onTitleLangChanged: onTitleLangChanged,
                      onMoreInfo: onMoreInfo,
                    ),
                  ),
                  Expanded(flex: 8, child: SimklHeaderMeta(data: data, now: now)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    final banner = data.bannerUrl;
    // Until the record is in, TMDB's backdrop may still come: no cover in between.
    final waiting = banner == null &&
        (data.artPending || data.tmdbPending || (!data.hasContent && data.state == SimklDetailLoadState.loading));
    return Stack(
      fit: StackFit.expand,
      children: [
        DetailHeaderBackground(
          url: waiting ? null : (banner ?? data.coverUrl),
          banner: banner != null,
          fallbackUrl: data.coverUrl,
        ),
        Material(color: Colors.transparent, child: content),
      ],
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

/// Cover (tap: zoomable gallery), the title language switch and the More info button.
class SimklCoverCard extends StatelessWidget {
  static const double height = 300.0;

  final SimklDetailData data;
  final TitleLang? titleLang;
  final ValueChanged<TitleLang> onTitleLangChanged;
  final VoidCallback? onMoreInfo;

  const SimklCoverCard({
    super.key,
    required this.data,
    required this.titleLang,
    required this.onTitleLangChanged,
    this.onMoreInfo,
  });

  @override
  Widget build(BuildContext context) {
    final urls = data.galleryUrls;
    final cover = urls.isEmpty ? null : urls.first;
    final radius = BorderRadius.circular(10);
    final tag = data.heroTag ?? 'simkl-cover-${data.kind.name}-${data.simklId}';
    final langs = data.titleLangs;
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
                          urls,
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
                  placeholder: (context) => const SimklCoverLogo(),
                  errorWidget: (context) => const SimklCoverLogo(),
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
                  child: SimklTitleLangSwitch(langs: langs, value: titleLang!, onChanged: onTitleLangChanged),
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

/// The MAL cover's segmented switch with only the languages the title has: romaji, English,
/// original. A tap changes this page only.
class SimklTitleLangSwitch extends StatelessWidget {
  final List<TitleLang> langs;
  final TitleLang value;
  final ValueChanged<TitleLang> onChanged;

  const SimklTitleLangSwitch({super.key, required this.langs, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final scheme = Theme.of(context).colorScheme;
    (String, String) labels(TitleLang l) => switch (l) {
          TitleLang.ro => (s.Dh_Lang_Romaji, s.Dh_Lang_Romaji_Long),
          TitleLang.en => (s.Dh_Lang_English, s.Dh_Lang_English_Long),
          TitleLang.ja => (s.Skd_Lang_Original, s.Skd_Original_Title),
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

  Widget _segment(ColorScheme scheme, TitleLang lang, (String, String) label, BorderRadius radius) {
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
          color: selected ? scheme.surfaceContainerLow : Colors.transparent,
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

/// The facts right of the cover (the MAL page's column): Simkl rank, score and votes, type and
/// episodes, then the user's progress or the next episode's countdown, the year (or season),
/// the runtime, the age rating, the network or studio, the status.
class SimklHeaderMeta extends StatelessWidget {
  final SimklDetailData data;
  final DateTime now;

  const SimklHeaderMeta({super.key, required this.data, required this.now});

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final locale = Localizations.localeOf(context).toString();
    final countFormat = NumberFormat.decimalPattern(locale);
    final ratingFormat = NumberFormat.decimalPatternDigits(locale: locale, decimalDigits: 2);
    final theme = Theme.of(context);
    final textTheme = theme.textTheme;
    final faded = theme.colorScheme.onSurface.withValues(alpha: .65);
    final facts = simklHeaderFacts(data, now);
    final gap = facts.length > 4 ? 5.0 : 9.0;

    Widget fact(String label, String value) => Padding(
          padding: EdgeInsets.only(top: gap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: textTheme.bodySmall?.copyWith(color: faded)),
              const SizedBox(height: 2),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: textTheme.labelLarge),
            ],
          ),
        );

    final t = data.title;
    final simkl = t?.simklRating;
    final tm = data.tmdb;
    final score = simkl?.rating ?? ((tm?.voteAverage ?? 0) > 0 ? tm!.voteAverage : null);
    final votes = simkl?.votes ?? (simkl == null ? tm?.voteCount : null);
    final type = t == null ? '?' : simklHeaderType(data);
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
                Semantics(
                  label: s.Dh_Rank,
                  child: Text(
                    t?.rank == null ? '# ?' : '# ${countFormat.format(t!.rank)}',
                    maxLines: 1,
                    style: textTheme.titleLarge,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    SizedBox(height: 24, child: Image.asset('assets/images/star.png')),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        score == null ? '?' : ratingFormat.format(score),
                        style: textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${votes == null ? '?' : countFormat.format(votes)} ${s.Dh_Users}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall,
                ),
                const SizedBox(height: 10),
                Text(type, maxLines: 1, overflow: TextOverflow.ellipsis, style: textTheme.bodyMedium?.copyWith(color: faded)),
                for (final (label, value) in facts) fact(label, value),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "TV (26 eps)", "Movie", "TV show (5 eps)".
String simklHeaderType(SimklDetailData data) {
  final type = simklTypeLabel(data);
  final eps = data.title?.totalEpisodes ?? data.tmdb?.numberOfEpisodes;
  if (data.isMovie || eps == null || eps <= 0) return type;
  return '$type ${S.current.Dh_Episodes('$eps')}';
}

/// The labelled facts of the header, at most five, in order.
List<(String, String)> simklHeaderFacts(SimklDetailData data, DateTime now) {
  final s = S.current;
  final t = data.title;
  if (t == null) return const [];
  final tm = data.tmdb;
  final out = <(String, String)>[];

  // The user's place first, else the next episode's countdown.
  final entry = data.entry;
  if (!data.isMovie && entry != null && entry.status != null && entry.status != ListEntryStatus.planned) {
    final total = entry.total > 0 ? entry.total : (t.totalEpisodes ?? 0);
    out.add((s.Skd_Progress, total > 0 ? '${entry.progress} / $total' : '${entry.progress}'));
  }
  final next = simklNextAiring(data, now);
  if (next != null) out.add((s.Skr_Next_Episode, next));

  if (data.isMovie) {
    final released = SimklFormat.date(t.released) ?? (tm?.releaseDate == null ? null : DateFormat.yMMMd(Intl.getCurrentLocale()).format(tm!.releaseDate!));
    if (released != null) out.add((s.Skm_Released, released));
  } else {
    final aired = t.seasonNameYear ?? SimklFormat.aired(t);
    if (aired != null) out.add((s.Smp_Aired, aired));
  }
  final runtime = (t.runtime ?? 0) > 0 ? t.runtime : tm?.runtime;
  if (runtime != null && runtime > 0) {
    out.add((data.isMovie ? s.Skd_Runtime : s.Smp_Runtime, data.isMovie ? SimklFormat.minutes(runtime) : s.Smp_Minutes(runtime)));
  }
  final studio = data.isAnime
      ? (data.page?.studios?.isNotEmpty == true ? data.page!.studios!.join(', ') : (t.studios.isEmpty ? t.network : t.studios.join(', ')))
      : (t.network ?? tm?.networks.map((n) => n.name).firstOrNull ?? tm?.companies.map((c) => c.name).firstOrNull);
  if (studio != null) out.add((data.isAnime ? s.Smp_Studios : s.Smp_Network, studio));
  final certification = t.certification ?? tm?.certificationIn(data.country);
  if (certification != null) out.add((s.Smp_Certification, certification));
  final status = SimklFormat.status(t.status);
  if (status != null) out.add((s.Smp_Status, status));
  return out.take(5).toList();
}

/// "S2E5 · in 3 d 4 h" when an episode is still to air: Simkl's episode list first, else TMDB's
/// `next_episode_to_air` (a date without time).
String? simklNextAiring(SimklDetailData data, DateTime now) {
  if (data.isMovie) return null;
  for (final e in data.episodes ?? const []) {
    final date = e.date;
    if (e.isSpecial || date == null || !date.isAfter(now)) continue;
    final when = SimklFormat.countdown(date, now);
    if (when == null) continue;
    final code = e.season != null ? e.code : S.current.Sk_Episode_Short(e.number ?? 0);
    return '$code · $when';
  }
  final next = data.tmdb?.nextEpisode;
  final date = next?.airDate;
  if (next == null || date == null) return null;
  // A calendar day without time: the local day, not midnight UTC.
  final at = DateTime(date.year, date.month, date.day);
  final when = at.isAfter(now) ? SimklFormat.countdown(at, now) : null;
  final code = 'S${next.season}E${next.number}';
  return when == null ? '$code · ${SimklFormat.calendarDay(at)}' : '$code · $when';
}
