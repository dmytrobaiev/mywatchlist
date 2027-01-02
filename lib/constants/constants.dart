// ignore_for_file: constant_identifier_names

export 'package:mwl_commons/src/constants/constant.dart' show ContentType;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/enums.dart' as enums show myAnimeStatusMap;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/search/general_search_screen.dart' show GeneralSearchScreen;
import 'package:mywatchlist/screens/search/search_filters.dart' show SearchCategory;
import 'package:mywatchlist/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/widgets/common/custombutton.dart';
import 'package:mywatchlist/widgets/common/app_colors.dart';

import 'package:mywatchlist/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/widgets/common/slivers.dart';
import 'package:scroll_to_index/scroll_to_index.dart';

enum AccountType {
  none,
  myanimelist,
  anilist,
  kitsu,
  simkl,
}

// ContentType is re-exported from mwl_commons (shared with backend).

enum DisplayType { list_vert, grid, list_horiz }

enum DisplaySubType { compact, comfortable, cover_only_grid, spacious }

enum TitleLang { en, ja, ro }

class Constants {

  // MyAnimeList client id, secret and redirect URI
  static String get malclientId => dotenv.env['MAL_CLIENT_ID'] ?? '';
  static String get malClientSecret => dotenv.env['MAL_CLIENT_SECRET'] ?? '';
  static const String malredirectUri = 'com.teen.mywatchlist://myanimelist-callback';
  static const String malCallbackScheme = 'com.teen.mywatchlist';

  // AniList client id, secret and redirect URI
  static String get anilistClientId => dotenv.env['ANILIST_CLIENT_ID'] ?? '';
  static String get anilistClientSecret => dotenv.env['ANILIST_CLIENT_SECRET'] ?? '';
  static const String anilistRedirectUri = 'com.teen.mywatchlist://anilist-callback';
  static const String anilistCallbackScheme = 'com.teen.mywatchlist';

  // Simkl client id, secret and redirect URI
  static String get simklClientId => dotenv.env['SIMKL_CLIENT_ID'] ?? '';
  static String get simklClientSecret => dotenv.env['SIMKL_CLIENT_SECRET'] ?? '';
  static const String simklRedirectUri = 'com.teen.mywatchlist://simkl-callback';
  static const String simklCallbackScheme = 'com.teen.mywatchlist';

  // Backend config
  static String get appConfigUrl => dotenv.env['APP_CONFIG_URL'] ?? '';
  static String get buildVariant => dotenv.env['BUILD_VARIANT'] ?? 'github';

  /// The F-Droid build: no self-updater, and the anonymous usage count starts off.
  /// False when `assets/.env` is not loaded (tests).
  static bool get isFdroidBuild => dotenv.isInitialized && buildVariant == 'fdroid';
  static String get apiUrl => dotenv.env['API_URL'] ?? '';
  static String get apiSecret => dotenv.env['API_SECRET'] ?? '';

  // MyAnimeList API endpoints
  static const String malapiUrl = 'https://api.myanimelist.net/v2';
  static const String maloauthEndPoint =
      'https://myanimelist.net/v1/oauth2/authorize';
  static const String maltokenEndPoint =
      'https://myanimelist.net/v1/oauth2/token';
  static const String maluserBaseEndPoint =
      'https://api.myanimelist.net/v2/users';
  static const String malanimeEndPoint = 'https://api.myanimelist.net/v2/anime';
  static const String malanimeRankingEndPoint =
      'https://api.myanimelist.net/v2/anime/ranking';
  static const String malmangaRankingEndPoint =
      'https://api.myanimelist.net/v2/manga/ranking';
  static const String malanimeSeasonalEndPoint =
      'https://api.myanimelist.net/v2/anime/season';
  static const String malanimeSuggestedEndPoint =
      'https://api.myanimelist.net/v2/anime/suggestions';
  static const String malmangaSuggestedEndPoint =
      'https://api.myanimelist.net/v2/manga/suggestions';
  static const String malmangaEndPoint =
      'https://api.myanimelist.net/v2/manga';
  static const String malforumEndPoint =
      'https://api.myanimelist.net/v2/forum';

  // AniList API endpoints
  static const String anilistOAuthEndPoint =
      'https://anilist.co/api/v2/oauth/authorize';
  static const String anilistTokenEndPoint =
      'https://anilist.co/api/v2/oauth/token';

  // Simkl API endpoints
  static const String simklOAuthEndPoint = 'https://simkl.com/oauth/authorize';
  static const String simklTokenEndPoint = 'https://api.simkl.com/oauth/token';

  // MyAnimeList scraping endpoints
  static const String malnewsUrl = 'https://myanimelist.net/news';
  static const String malfeaturedUrl = 'https://myanimelist.net/featured';
  static const String malfeaturedTagsUrl =
      'https://myanimelist.net/featured/tag';
  static const String malnewsTagsUrl = 'https://myanimelist.net/news/tag';
  static const String malanimeUrl = 'https://myanimelist.net/anime';
  static const String malmangaUrl = 'https://myanimelist.net/manga';
  static const String malproducerUrl = 'https://myanimelist.net/anime/producer';
  static const String malmagazineUrl = 'https://myanimelist.net/manga/magazine';
  static const String maluserHistoryUrl = 'https://myanimelist.net/history';
  static const String maluserProfileUrl = 'https://myanimelist.net/profile';
  static const String malcdnEndPoint = "https://cdn.myanimelist.net/";
  static const String malUserImageEndPoint =
      "${malcdnEndPoint}images/userimages/";

  static const String jikanV4 = "https://jikan.lucashdo.com/v1";
  static const String jikanV4anime = "$jikanV4/anime";
  static const String jikanSeasonGetNow = "$jikanV4/seasons/now";
  static const String jikanSeasonUpcoming = "$jikanV4/seasons/upcoming";
  static const String jikanTopAnime = "$jikanV4/top/anime";
  static const String jikanTopManga = "$jikanV4/top/manga";

  static const String malAnimeFields =
      'id,title,main_picture,alternative_titles,ending_themes,opening_themes,start_date,end_date,synopsis,mean,rank,popularity,num_list_users,num_scoring_users,nsfw,created_at,updated_at,media_type,status,genres,my_list_status{status,score,num_episodes_watched,is_rewatching,updated_at,priority,num_times_rewatched,rewatch_value,start_date,finish_date,tags,comments},num_episodes,start_season,broadcast,source,average_episode_duration,rating,pictures,background,related_anime{my_list_status,mean,num_list_users,media_type},related_manga{my_list_status,mean,num_list_users,media_type},recommendations{my_list_status,mean,num_list_users,media_type},studios,statistics';

  static const String malMangaFields =
      'id,title,main_picture,alternative_titles,start_date,end_date,synopsis,mean,rank,popularity,num_list_users,num_scoring_users,nsfw,created_at,updated_at,media_type,status,genres,my_list_status{status,score,num_volumes_read,num_chapters_read,is_rereading,updated_at,priority,num_times_reread,reread_value,start_date,finish_date,tags,comments},num_volumes,num_chapters,authors{first_name,last_name},pictures,background,related_anime{my_list_status,mean,num_list_users,media_type},related_manga{my_list_status,mean,num_list_users,media_type},recommendations{my_list_status,mean,num_list_users,media_type},serialization{name}';

  static const String malDefaultAnimeListFields =
      'id,title,main_picture,alternative_titles,start_date,end_date,synopsis,mean,rank,popularity,num_list_users,num_scoring_users,nsfw,created_at,updated_at,media_type,status,genres,my_list_status,num_episodes,start_season,broadcast,source,average_episode_duration,rating,pictures,background,related_anime,related_manga,recommendations,studios,statistics';

  // Kitsu API
  static const String kitsuApiUrl = 'https://kitsu.app/api/edge';

  // Simkl API
  static const String simklApiBaseUrl = 'https://api.simkl.com';
}

Future<T?> gotoPage<T>(
    {required BuildContext context, required Widget newPage}) {
  return Navigator.push<T>(
    context,
    // No forced Directionality: pushed pages follow the app language (Arabic is RTL).
    MaterialPageRoute(builder: (context) => newPage),
  );
}

Widget title(
  String? title, {
  double fontSize = 13,
  double opacity = 1,
  int? colorVal,
  TextOverflow? textOverflow,
  TextStyle? textStyle,
  FontStyle? fontStyle = FontStyle.normal,
  TextAlign? align = TextAlign.left,
  FontWeight? fontWeight = FontWeight.normal,
  bool selectable = false,
  double? scaleFactor,
}) {
  title = title ?? '';
  textStyle ??= TextStyle();
  if (selectable) {
    return SelectableText(
      title,
      textAlign: align,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: fontWeight,
        fontStyle: fontStyle,
        color: colorVal == null ? null : Color(colorVal).withValues(alpha: opacity),
      ),
    );
  } else {
    return Text(
      title,
      overflow: textOverflow,
      textAlign: align,
      textScaler: scaleFactor == null ? null : TextScaler.linear(scaleFactor),
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: fontWeight,
        fontStyle: fontStyle,
        color: colorVal == null ? null : Color(colorVal).withValues(alpha: opacity),
      ),
    );
  }
}

Widget text(String? title, {double? fontSize}) {
  return Text(
    title ?? "",
    style: TextStyle(fontSize: fontSize ?? 16),
  );
}

Widget heading(String text,
    {double fontSize = 32, AlignmentGeometry alignment = Alignment.topLeft}) {
  return Container(
    alignment: alignment,
    padding: EdgeInsets.only(left: 20),
    child: title(text, opacity: 1, fontSize: fontSize),
  );
}

/// Shared spacing: `h*` and `w*` are SizedBoxes (height / width), `lh*` their sliver form.
class SB {
  static const h5 = SizedBox(height: 5);
  static const h10 = SizedBox(height: 10);
  static const h15 = SizedBox(height: 15);
  static const h20 = SizedBox(height: 20);
  static const h30 = SizedBox(height: 30);
  static const h80 = SizedBox(height: 80);
  static const z = SizedBox();
  static const w5 = SizedBox(width: 5);
  static const w10 = SizedBox(width: 10);
  static const w15 = SizedBox(width: 15);
  static const w20 = SizedBox(width: 20);
  static const lh10 = SliverWrapper(h10);
  static const lh30 = SliverWrapper(h30);
}

Widget showNoContent({
  String? text,
  MainAxisAlignment mainAxisAlignment = MainAxisAlignment.center,
  CrossAxisAlignment crossAxisAlignment = CrossAxisAlignment.center,
}) {
  text ??= S.current.No_Content;
  return Column(
    mainAxisAlignment: mainAxisAlignment,
    crossAxisAlignment: crossAxisAlignment,
    children: [
      const SizedBox(height: 20),
      Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 13),
      ),
      const SizedBox(height: 20),
    ],
  );
}

extension StringExtension on String {
  /// First letter upper case, the rest lower case.
  String? capitalize() {
    if (isEmpty) return this;
    return "${this[0].toUpperCase()}${substring(1).toLowerCase()}";
  }

  /// `"on_hold"` → `"On hold"`.
  String? standardize() => replaceAll("_", " ").capitalize();

  bool get isBlank => trim().isEmpty;

  bool get isNotBlank => !isBlank;
}

Widget loadingError() {
  return Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _logoImage(),
      ],
    ),
  );
}

Center _logoImage([double? height = 50.0, double? width = 50.0]) {
  return Center(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(32.0),
      child: SizedBox(
        height: height,
        width: width,
        child: Image.asset("assets/images/mal-icon.png"),
      ),
    ),
  );
}

Widget loadingText(BuildContext context) {
  return Padding(
    padding: const EdgeInsets.fromLTRB(15, 5, 15, 60),
    child: ShimmerColor(
        Column(
          mainAxisAlignment: MainAxisAlignment.start,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(
              height: 20,
            ),
            Container(
              width: 200,
              height: 15,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: Theme.of(context).dividerColor),
            ),
            const SizedBox(
              height: 20,
            ),
            Container(
              width: 160,
              height: 15,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: Theme.of(context).dividerColor),
            ),
            const SizedBox(
              height: 20,
            ),
            Container(
              width: 300,
              height: 15,
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(13),
                  color: Theme.of(context).dividerColor),
            )
          ],
        )),
  );
}

Widget genresWidget(List<Genre> genres, String category, BuildContext context,
    {TextAlign textAlign = TextAlign.center}) {
  if (genres.isEmpty) return const SizedBox.shrink();
  final scheme = Theme.of(context).colorScheme;
  Widget genreTag(Genre e) => TextButton(
        onPressed: () => _onGenrePress(e, category, context),
        style: TextButton.styleFrom(
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          shape: const StadiumBorder(),
        ),
        child: Text(
          e.name.replaceAll("_", " "),
          style: const TextStyle(fontSize: 12.0),
        ),
      );
  Widget dotSeparator() => IgnorePointer(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: SizedBox(
            width: 3.0,
            height: 3.0,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
      );
  return _GenreTagWrap(
    textAlign: textAlign,
    runSpacing: 2.0,
    children: [
      for (var i = 0; i < genres.length; i++) ...[
        genreTag(genres[i]),
        if (i < genres.length - 1) dotSeparator(),
      ],
    ],
  );
}

class _GenreTagParentData extends ContainerBoxParentData<RenderBox> {
  bool visible = true;
}

/// Wraps interleaved `[tag, dot, tag, dot, ..., tag]` children into aligned
/// rows, placing dots strictly between adjacent tags on the same line and
/// hiding line-break dots so no row ends with a dangling separator.
class _GenreTagWrap extends MultiChildRenderObjectWidget {
  final TextAlign textAlign;
  final double runSpacing;

  const _GenreTagWrap({
    required this.textAlign,
    required this.runSpacing,
    required super.children,
  });

  @override
  _RenderGenreTagWrap createRenderObject(BuildContext context) {
    return _RenderGenreTagWrap(
      textAlign: textAlign,
      runSpacing: runSpacing,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderGenreTagWrap renderObject,
  ) {
    renderObject
      ..textAlign = textAlign
      ..runSpacing = runSpacing;
  }
}

class _RenderGenreTagWrap extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _GenreTagParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _GenreTagParentData> {
  _RenderGenreTagWrap({
    required TextAlign textAlign,
    required double runSpacing,
  })  : _textAlign = textAlign,
        _runSpacing = runSpacing;

  TextAlign _textAlign;
  TextAlign get textAlign => _textAlign;
  set textAlign(TextAlign value) {
    if (_textAlign == value) return;
    _textAlign = value;
    markNeedsLayout();
  }

  double _runSpacing;
  double get runSpacing => _runSpacing;
  set runSpacing(double value) {
    if (_runSpacing == value) return;
    _runSpacing = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _GenreTagParentData) {
      child.parentData = _GenreTagParentData();
    }
  }

  @override
  void performLayout() {
    final children = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      children.add(child);
      child = childAfter(child);
    }
    if (children.isEmpty) {
      size = constraints.smallest;
      return;
    }

    final maxWidth = constraints.maxWidth;
    final childConstraints = BoxConstraints(maxWidth: maxWidth);
    for (final c in children) {
      c.layout(childConstraints, parentUsesSize: true);
      (c.parentData! as _GenreTagParentData)
        ..visible = false
        ..offset = Offset.zero;
    }

    final tagCount = (children.length + 1) ~/ 2;
    final rows = <List<int>>[];
    final rowWidths = <double>[];
    var currentRow = <int>[];
    var currentWidth = 0.0;

    for (var i = 0; i < tagCount; i++) {
      final tagW = children[i * 2].size.width;
      if (currentRow.isEmpty) {
        currentRow.add(i);
        currentWidth = tagW;
      } else {
        final dotW = children[(i - 1) * 2 + 1].size.width;
        if (currentWidth + dotW + tagW <= maxWidth) {
          currentRow.add(i);
          currentWidth += dotW + tagW;
        } else {
          rows.add(currentRow);
          rowWidths.add(currentWidth);
          currentRow = [i];
          currentWidth = tagW;
        }
      }
    }
    if (currentRow.isNotEmpty) {
      rows.add(currentRow);
      rowWidths.add(currentWidth);
    }

    var widestRow = 0.0;
    for (final w in rowWidths) {
      if (w > widestRow) widestRow = w;
    }
    final containerWidth = constraints.constrainWidth(widestRow);

    var y = 0.0;
    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      final rowW = rowWidths[r];
      var rowH = 0.0;
      for (var k = 0; k < row.length; k++) {
        final tagIdx = row[k];
        final tagH = children[tagIdx * 2].size.height;
        if (tagH > rowH) rowH = tagH;
        if (k < row.length - 1) {
          final dotH = children[tagIdx * 2 + 1].size.height;
          if (dotH > rowH) rowH = dotH;
        }
      }

      double x;
      switch (_textAlign) {
        case TextAlign.center:
          x = ((containerWidth - rowW) / 2).clamp(0.0, double.infinity);
        case TextAlign.right:
        case TextAlign.end:
          x = (containerWidth - rowW).clamp(0.0, double.infinity);
        case TextAlign.left:
        case TextAlign.start:
        case TextAlign.justify:
          x = 0.0;
      }

      for (var k = 0; k < row.length; k++) {
        final tagIdx = row[k];
        final tag = children[tagIdx * 2];
        final tagData = tag.parentData! as _GenreTagParentData;
        tagData
          ..visible = true
          ..offset = Offset(x, y + (rowH - tag.size.height) / 2);
        x += tag.size.width;

        if (k < row.length - 1) {
          final dot = children[tagIdx * 2 + 1];
          final dotData = dot.parentData! as _GenreTagParentData;
          dotData
            ..visible = true
            ..offset = Offset(x, y + (rowH - dot.size.height) / 2);
          x += dot.size.width;
        }
      }

      y += rowH;
      if (r < rows.length - 1) y += _runSpacing;
    }

    size = constraints.constrain(Size(containerWidth, y));
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var child = firstChild;
    while (child != null) {
      final data = child.parentData! as _GenreTagParentData;
      if (data.visible) {
        context.paintChild(child, offset + data.offset);
      }
      child = data.nextSibling;
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    var child = lastChild;
    while (child != null) {
      final current = child;
      final data = current.parentData! as _GenreTagParentData;
      if (data.visible) {
        final isHit = result.addWithPaintOffset(
          offset: data.offset,
          position: position,
          hitTest: (BoxHitTestResult result, Offset transformed) {
            return current.hitTest(result, position: transformed);
          },
        );
        if (isHit) return true;
      }
      child = data.previousSibling;
    }
    return false;
  }
}

/// Opens the search on the anime (or manga) of genre [e]. The MyAnimeList id is used when it
/// is one; the name also matches other trackers' genres.
void _onGenrePress(Genre e, String category, BuildContext context) {
  final manga = category == 'manga';
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => GeneralSearchScreen.byGenre(
      ids: [if (e.id > 0) e.id],
      names: [if (e.name.trim().isNotEmpty) e.name],
      category: manga ? SearchCategory.manga : SearchCategory.anime,
    ),
  ));
}

bool nullOrEmpty(dynamic value) {
  if (value == null) return true;
  if (value is String) return value.trim().isEmpty;
  if (value is Iterable) return value.isEmpty;
  if (value is Map) return value.isEmpty;
  return true;
}

String formatText(String text) {
  // Replace line breaks (\n) and carriage returns (\r\n) with spaces
  return text.replaceAll(RegExp(r'(\r\n|\n|\r)'), ' ');
}

Widget conditional({
  Key? key,
  required bool on,
  required Widget child,
  required Widget Function(Widget child) parent,
}) {
  if (on) {
    return parent(child);
  } else {
    return child;
  }
}

const invalidUserNames = ['MyAnimeList', 'removed-user'];

String getUserImage(int id) {
  return "${Constants.malUserImageEndPoint}$id.jpg";
}

/// "3 days ago", "a week ago", "Just now"… for [date]. With [numericDates] false the
/// one-unit steps read "Last year", "Last month", "Last week" and "Yesterday".
String displayTimeAgo(DateTime date, {bool numericDates = true}) {
  final s = S.current;
  final difference = DateTime.now().difference(date);
  final years = (difference.inDays / 365).floor();
  final months = (difference.inDays / 30).floor();
  final weeks = (difference.inDays / 7).floor();

  if (years >= 2) return s.Time_Years_Ago(years);
  if (years >= 1) return numericDates ? s.Mq_Year_Ago : s.Last_year;
  if (months >= 2) return s.Time_Months_Ago(months);
  if (months >= 1) return numericDates ? s.month_ago : s.Last_month;
  if (weeks >= 2) return s.Time_Weeks_Ago(weeks);
  if (weeks >= 1) return numericDates ? s.week_ago : s.Last_week;
  if (difference.inDays >= 2) return s.Time_Days_Ago(difference.inDays);
  if (difference.inDays >= 1) return numericDates ? s.day_ago : s.Yesterday;
  if (difference.inHours >= 2) return s.Time_Hours_Ago(difference.inHours);
  if (difference.inHours >= 1) return s.hour_ago;
  if (difference.inMinutes >= 2) return s.Time_Minutes_Ago(difference.inMinutes);
  if (difference.inMinutes >= 1) return s.minute_ago;
  if (difference.inSeconds >= 3) return s.Time_Seconds_Ago(difference.inSeconds);
  return s.Just_now;
}

enum TabType {
  Synopsis,
  Media,
  Related,
  Adaptations,
  Reviews,
  Recommendations,
  Interest_Stacks,
  Characters,
  Staff,
  Forums,
  Pictures,
  News,
  Featured_Articles,
  User_Updates,
  Stats,
  ScoreStats,
  More_Info,
  Episodes,
  Clubs,
}

Widget loadingGraph(BuildContext context) {
  return Padding(
    padding: const EdgeInsets.all(15),
    child: ShimmerColor(
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(5, (index) {
          // Bars of growing heights, the outline of a chart.
          return Container(
            width: 20,
            height: (index + 1) * 40.0,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: AppColors.of(context).shimmerBase,
            ),
          );
        }),
      ),
    ),
  );
}

Widget wrapScrollTag({
  required int index,
  required Widget child,
  required AutoScrollController controller,
  Color? highlightColor,
}) {
  return AutoScrollTag(
      key: ValueKey(index),
      controller: controller,
      index: index,
      highlightColor: highlightColor,
      child: child);
}

Widget loadingInner() {
  return Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _logoImage(),
      ],
    ),
  );
}

/// Same as `myAnimeStatusMap` in `enums.dart` (labels translated at each read).
Map<String, String> get myAnimeStatusMap => enums.myAnimeStatusMap;

Widget loadingCenter({
  double? width,
  double containerSide = 20,
}) {
  return Builder(
    builder: (context) => Center(
      child: ShimmerColor(
        SizedBox(
          width: containerSide,
          height: containerSide,
          child: Container(
            decoration: BoxDecoration(
              color: AppColors.of(context).shimmerBase,
              borderRadius: BorderRadius.circular(containerSide / 2),
            ),
          ),
        ),
      ),
    ),
  );
}

enum HomePageTileSize { xs, s, m, l, xl }

class TileSize {
  final double contentHeight;
  final double contentWidth;
  final double containerHeight;
  final double loadingContainerHeight;

  const TileSize({
    required this.contentHeight,
    required this.contentWidth,
    required this.containerHeight,
    required this.loadingContainerHeight,
  });
}

TileSize getTileSizeValues(HomePageTileSize size) {
  switch (size) {
    case HomePageTileSize.xs:
      return const TileSize(
        contentHeight: 104,
        contentWidth: 80,
        containerHeight: 187.6,
        loadingContainerHeight: 130,
      );
    case HomePageTileSize.s:
      return const TileSize(
        contentHeight: 130,
        contentWidth: 100,
        containerHeight: 215,
        loadingContainerHeight: 162.5,
      );
    case HomePageTileSize.m:
      return const TileSize(
        contentHeight: 160,
        contentWidth: 120,
        containerHeight: 237,
        loadingContainerHeight: 200,
      );
    case HomePageTileSize.l:
      return const TileSize(
        contentHeight: 200,
        contentWidth: 150,
        containerHeight: 280,
        loadingContainerHeight: 250,
      );
    case HomePageTileSize.xl:
      return const TileSize(
        contentHeight: 230,
        contentWidth: 172.93,
        containerHeight: 322,
        loadingContainerHeight: 287.5,
      );
  }
}

Future<void> showToast(String message, {Toast? toast}) async {
  await Fluttertoast.showToast(
      gravity: ToastGravity.CENTER,
      msg: message,
      // No colours: the system toast (dark pill, light text) in every theme.
      toastLength: toast);
}

List<Widget> _yesOrNoButtons(BuildContext context) {
  return [
    PlainButton(
      onPressed: () {
        Navigator.of(context, rootNavigator: true)
            .pop(false); // dismisses only the dialog and returns false
      },
      child: Text(S.current.No),
    ),
    ShadowButton(
      onPressed: () {
        Navigator.of(context, rootNavigator: true)
            .pop(true); // dismisses only the dialog and returns true
      },
      child: Text(S.current.Yes),
    ),
  ];
}

Future<bool> showConfirmationDialog({
  String alertTitle = "",
  String desc = "",
  required BuildContext context,
  List<Widget>? addtionalActions,
}) async {
  // A tap outside or back closes the dialog without an answer (null): that
  // is a "no".
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: title(alertTitle, opacity: 1, fontSize: 14),
      content: title(desc, opacity: 1, fontSize: 14),
      actions: addtionalActions == null
          ? _yesOrNoButtons(context)
          : [
              ...addtionalActions,
              ..._yesOrNoButtons(context),
            ],
    ),
  );
  return answer ?? false;
}

extension DateTimeExtension on DateTime {
  /// The next [day] of the week (DateTime.monday..sunday), today included.
  DateTime nextDateTime(int day) {
    return add(
      Duration(
        days: (day - weekday) % DateTime.daysPerWeek,
      ),
    );
  }

  DateTime nextDate(int day) {
    return DateFormat("yyyy-MM-dd")
        .parse(DateFormat("yyyy-MM-dd").format(nextDateTime(day)));
  }
}
