// ignore_for_file: deprecated_member_use, unnecessary_const, unnecessary_null_comparison, unnecessary_this, constant_identifier_names

export 'package:mwl_commons/src/constants/constant.dart' show ContentType;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:fluttertoast/fluttertoast.dart';
import 'package:intl/intl.dart';
import 'package:mywatchlist/domain/models/enums.dart' as enums show myAnimeStatusMap;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/search/views/general_search_screen.dart' show GeneralSearchScreen;
import 'package:mywatchlist/ui/features/search/views/search_filters.dart' show SearchCategory;
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/ui/core/widgets/common/custombutton.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';

import 'package:mywatchlist/ui/core/widgets/loading/shimmercolor.dart';
import 'package:mywatchlist/ui/core/widgets/common/slivers.dart';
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
  static const String chars =
      'AaBbCcDdEeFfGgHhIiJjKkLlMmNnOoPpQqRrSsTtUuVvWwXxYyZz1234567890-._~';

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
  static String get apiUrl => dotenv.env['API_URL'] ?? '';
  static String get apiSecret => dotenv.env['API_SECRET'] ?? '';

  // MyAnimeList API endpoints
  static const String malapiUrl = 'https://api.myanimelist.net/v2';
  static const String maloauthEndPoint =
      'https://myanimelist.net/v1/oauth2/authorize';
  static const String maltokenEndPoint =
      'https://myanimelist.net/v1/oauth2/token';
  static const String maluserEndPoint =
      'https://api.myanimelist.net/v2/users/@me';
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
  static const String simklapiUrl = 'https://api.simkl.com/';
  static const String simklOAuthEndPoint = 'https://simkl.com/oauth/authorize';
  static const String simklTokenEndPoint = 'https://api.simkl.com/oauth/token';
  static const String simkUserSettingEndPoint =
      'https://api.simkl.com/users/settings';

  // Standard token keys for all APIs
  static const String refreshToken = 'refreshToken';
  static const String expiresAt = 'expiresAt';

  // MyAnimeList scraping endpoints
  static const String malnewsUrl = 'https://myanimelist.net/news';
  static const String malfeaturedUrl = 'https://myanimelist.net/featured';
  static const String malfeaturedTagsUrl =
      'https://myanimelist.net/featured/tag';
  static const String malnewsTagsUrl = 'https://myanimelist.net/news/tag';
  static const String malanimeUrl = 'https://myanimelist.net/anime';
  static const String malmangaUrl = 'https://myanimelist.net/manga';
  static const String malanimeGenreUrl = 'https://myanimelist.net/anime/genre';
  static const String malanimeGenrephp = 'https://myanimelist.net/manga/genre';
  static const String malproducerUrl = 'https://myanimelist.net/anime/producer';
  static const String malmagazineUrl = 'https://myanimelist.net/manga/magazine';
  static const String maluserHistoryUrl = 'https://myanimelist.net/history';
  static const String maluserProfileUrl = 'https://myanimelist.net/profile';
  static const String malcharacterUrl = 'https://myanimelist.net/character.php';
  static const String malcdnEndPoint = "https://cdn.myanimelist.net/";
  static const String malUserImageEndPoint =
      "${malcdnEndPoint}images/userimages/";

  static const String malclientHeader = 'X-MAL-CLIENT-ID';

  static const String jikanV4 = "https://jikan.lucashdo.com/v1";
  static const String jikanV4anime = "https://jikan.lucashdo.com/v1/anime";
  static const String jikanSeasonGetNow =
      "https://jikan.lucashdo.com/v1/seasons/now";
  static const String jikanSeasonUpcoming =
      "https://jikan.lucashdo.com/v1/seasons/upcoming";
  static const String jikanTopAnime = "https://jikan.lucashdo.com/v1/top/anime";
  static const String jikanTopManga = "https://jikan.lucashdo.com/v1/top/manga";

  static const String malAnimeFields =
      'id,title,main_picture,alternative_titles,ending_themes,opening_themes,start_date,end_date,synopsis,mean,rank,popularity,num_list_users,num_scoring_users,nsfw,created_at,updated_at,media_type,status,genres,my_list_status{status,score,num_episodes_watched,is_rewatching,updated_at,priority,num_times_rewatched,rewatch_value,start_date,finish_date,tags,comments},num_episodes,start_season,broadcast,source,average_episode_duration,rating,pictures,background,related_anime{my_list_status,mean,num_list_users,media_type},related_manga{my_list_status,mean,num_list_users,media_type},recommendations{my_list_status,mean,num_list_users,media_type},studios,statistics';

  static const String malMangaFields =
      'id,title,main_picture,alternative_titles,start_date,end_date,synopsis,mean,rank,popularity,num_list_users,num_scoring_users,nsfw,created_at,updated_at,media_type,status,genres,my_list_status{status,score,num_volumes_read,num_chapters_read,is_rereading,updated_at,priority,num_times_reread,reread_value,start_date,finish_date,tags,comments},num_volumes,num_chapters,authors{first_name,last_name},pictures,background,related_anime{my_list_status,mean,num_list_users,media_type},related_manga{my_list_status,mean,num_list_users,media_type},recommendations{my_list_status,mean,num_list_users,media_type},serialization{name}';

  static const String malDefaultAnimeListFields =
      'id,title,main_picture,alternative_titles,start_date,end_date,synopsis,mean,rank,popularity,num_list_users,num_scoring_users,nsfw,created_at,updated_at,media_type,status,genres,my_list_status,num_episodes,start_season,broadcast,source,average_episode_duration,rating,pictures,background,related_anime,related_manga,recommendations,studios,statistics';

  // Kitsu API
  static const String kitsuApiUrl = 'https://kitsu.io/api/edge';

  // AniList API
  static const String anilistApiUrl = 'https://graphql.anilist.co';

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

Widget starField(
  String score, {
  double starHeight = 17.0,
  TextStyle? textStyle,
  bool useIcon = false,
}) {
  return Row(
    children: [
      if (useIcon)
        Icon(
          Icons.star,
          size: starHeight,
        )
      else
        SizedBox(
          height: starHeight,
          child: Image.asset("assets/images/star.png"),
        ),
      const SizedBox(
        width: 5,
      ),
      Text(
        score,
        style: textStyle,
      )
    ],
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
      textScaleFactor: scaleFactor,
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

Widget cardLoading({
  double radius = 1.0,
  BorderRadius? borderRadius,
  double height = 150,
  double width = 100,
}) {
  return ShimmerColor(SizedBox(
    height: height,
    width: width,
    child: Material(
      borderRadius: borderRadius ?? BorderRadius.circular(radius),
    ),
  ));
}

Widget iconAndText(
  IconData iconData,
  String? text, {
  double width = 10.0,
  double fontSize = 13,
  int? colorVal,
  int? iconColorVal,
  double iconSize = 16,
  bool reverse = false,
  FontStyle? fontStyle = FontStyle.normal,
  MainAxisAlignment mainAxisAlignment = MainAxisAlignment.start,
  MainAxisSize mainAxisSize = MainAxisSize.max,
  TextOverflow? overflow,
}) {
  final iconColor = iconColorVal ?? colorVal;
  var content = [
    Icon(
      iconData,
      size: iconSize,
      color: iconColor == null ? null : Color(iconColor),
    ),
    SizedBox(
      width: width,
    ),
    Text(
      text ?? '',
      style: TextStyle(
        fontSize: fontSize,
        color: colorVal == null ? null : Color(colorVal),
        fontStyle: fontStyle,
        overflow: overflow,
      ),
      textAlign: TextAlign.start,
    )
  ];
  if (reverse) {
    content = content.reversed.toList();
  }
  return Row(
    mainAxisAlignment: mainAxisAlignment,
    mainAxisSize: mainAxisSize,
    children: content,
  );
}

/// SizedBOX & Sliver SizedBox
class SB {
  /// const SizedBox(height: 5)
  static const h5 = const SizedBox(height: 5);

  /// const SizedBox(height: 10)
  static const h10 = const SizedBox(height: 10);

  /// const SizedBox(height: 15)
  static var h15 = const SizedBox(height: 15);

  /// const SizedBox(height: 20)
  static const h20 = const SizedBox(height: 20);

  /// const SizedBox(height: 30)
  static const h30 = const SizedBox(height: 30);
  static const h35 = const SizedBox(height: 35);

  /// const SizedBox(height: 40)
  static const h40 = const SizedBox(height: 40);

  /// const SizedBox(height: 60)
  static const h60 = const SizedBox(height: 60);

  /// const SizedBox(height: 80)
  static const h80 = const SizedBox(height: 80);

  /// const SizedBox()
  static const z = const SizedBox();

  /// const SizedBox(height: 120)
  static const h120 = const SizedBox(height: 120);

  /// const SizedBox(height: 200)
  static const h200 = const SizedBox(height: 200);

  /// const SizedBox(width: 5)
  static const w5 = const SizedBox(width: 5);

  /// const SizedBox(width: 10)
  static const w10 = const SizedBox(width: 10);

  /// const SizedBox(width: 10)
  static const w15 = const SizedBox(width: 15);

  /// const SizedBox(width: 20)
  static const w20 = const SizedBox(width: 20);

  /// const SizedBox(width: 30)
  static const w30 = const SizedBox(width: 30);

  /// const SizedBox(width: 40)
  static const w40 = const SizedBox(width: 40);

  /// const SizedBox(width: 60)
  static const w60 = const SizedBox(width: 60);

  static const lz = const SliverWrapper(z);
  static const lh10 = const SliverWrapper(h10);
  static const lh20 = const SliverWrapper(h20);
  static const lh30 = const SliverWrapper(h30);
  static const lh35 = const SliverWrapper(h35);
  static const lh40 = const SliverWrapper(h40);
  static const lh60 = const SliverWrapper(h60);
  static const lh80 = const SliverWrapper(h80);
  static const lh120 = const SliverWrapper(h120);
  static const lw10 = const SliverWrapper(w10);
  static const lw20 = const SliverWrapper(w20);
  static const lw40 = const SliverWrapper(w40);
  static const lw60 = const SliverWrapper(w60);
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

Widget showNoContentSliver() {
  return SliverList(
    delegate: SliverChildListDelegate(
      [
        const SizedBox(height: 20),
        Text(
          S.current.No_Content,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13),
        ),
      ],
    ),
  );
}

Widget showEmptySliverWidget() {
  return SliverList(
    delegate: SliverChildListDelegate([]),
  );
}

extension StringExtension on String {
  static final RegExp numberRegExp = RegExp(r'\d');
  static final RegExp alphaDigitExp = RegExp(r'^[a-zA-Z\d]$');

  String substringToN(int n) {
    if (n >= this.length) {
      return this; // Return the original string if n is greater than or equal to the string's length.
    } else {
      return this.substring(0, n);
    }
  }

  String? capitalize() {
    if (this == null) return null;
    if (isEmpty) return this;
    return "${this[0].toUpperCase()}${substring(1).toLowerCase()}";
  }

  String? capitalise() {
    if (isEmpty) return this;
    return "${this[0].toUpperCase()}${substring(1)}";
  }

  String? capitalizeAll() {
    if (this == null) return null;
    var split = this.split(" ");
    var result = "";
    for (var str in split) {
      result += '${StringExtension(str).capitalize()} ';
    }
    return result.substring(0, result.length - 1);
  }

  String titleCase() {
    if (isEmpty) return this;
    return "${this[0].toUpperCase()}${substring(1).toLowerCase()}";
  }

  bool equals(String? other) {
    if (other == null) return false;
    return compareTo(other) == 0;
  }

  bool notEquals(String? other) {
    return !equals(other);
  }

  bool equalsIgnoreCase(String? other) {
    if (other == null) return false;
    return toLowerCase().compareTo(other.toLowerCase()) == 0;
  }

  String? standardize() {
    return StringExtension(replaceAll("_", " ")).capitalize();
  }

  String? standardizeLower() {
    return replaceAll(" ", "_").toLowerCase();
  }

  String? toDate() {
    if (this == null) return null;
    return substring(0, indexOf(":") - 2);
  }

  bool isAlphaDigit() {
    return (alphaDigitExp.hasMatch(this));
  }

  bool isDigit() {
    return (numberRegExp.hasMatch(this));
  }

  String formattedTitleforSearch() {
    String formattedTitle = "";
    for (int i = 0; i < length; ++i) {
      if (this[i] == ".") {
        continue;
      }
      if (this[i] == " ") {
        formattedTitle += "_";
      } else {
        formattedTitle += this[i];
      }
    }
    return formattedTitle;
  }

  String? getFormattedTitleForHtml([bool includeDigits = false]) {
    if (this == null) return null;
    String formattedTitle = "";
    for (int i = 0; i < length; ++i) {
      if (includeDigits && codeUnitAt(i) ^ 0x30 <= 9) {
        formattedTitle += this[i];
      } else if (this[i].isAlphaDigit()) {
        formattedTitle += this[i];
      } else {
        formattedTitle += "_";
      }
    }
    return formattedTitle;
  }

  String? getOnlyDigits() {
    if (this == null) return null;
    String formattedTitle = "";
    for (int i = 0; i < length; ++i) {
      if (this[i].isDigit()) {
        formattedTitle += this[i];
      }
    }
    return formattedTitle;
  }

  String getAlphabets() {
    String output = "";
    for (int i = 0; i < length; ++i) {
      if (this[i].isAlphaDigit()) {
        output += this[i];
      }
    }
    return output;
  }

  int countAll(String string) {
    int count = 0;
    String current = this;
    while (current.contains(string)) {
      current = current.replaceFirst(string, "");
      count++;
    }
    return count;
  }

  bool get isBlank {
    return trim().equals("");
  }

  bool get isNotBlank {
    return !isBlank;
  }
}

const strList = <String>[];

bool shouldUpdateContent(
    {@required dynamic result, double timeinHoursD = 0, int timeinHours = 0}) {
  try {
    var lastUpdated = result is String
        ? DateTime.parse(result)
        : result is Map
            ? DateTime.parse(result['lastUpdated'])
            : result?.lastUpdated;
    return ((DateTime.now().difference(lastUpdated).inMinutes / 60.0) >=
        (timeinHoursD + timeinHours));
  } catch (e) {
    return false;
  }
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
        onPressed: () => onGenrePress(e, category, context),
        style: TextButton.styleFrom(
          minimumSize: Size.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          shape: const StadiumBorder(),
        ),
        child: Text(
          convertGenre(e, category).replaceAll("_", " "),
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

String convertGenre(Genre g, [String category = "anime"]) {
  // var genres = category.equals("anime") ? Mal.animeGenres : Mal.mangaGenres;
  // var genre = genres[g.id];
  // if (genre == null) {
  // genre = g.name;
  // }
  return g.name;
}

/// Opens the search on the anime (or manga) of genre [e], as DailyAL's genre buttons do. The
/// MyAnimeList id is used when it is one; the name also matches other trackers' genres.
void onGenrePress(Genre e, String category, BuildContext context) {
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

extension ListExtension<T> on List<T> {
  T? tryAt([int index = 0]) {
    if (this == null) null;
    if (index < 0) return null;
    if (index >= length) return null;
    try {
      return elementAt(index);
    } catch (e) {
      return null;
    }
  }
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

String displayTimeAgo(DateTime date, {bool numericDates = true}) {
  final date2 = DateTime.now();
  final difference = date2.difference(date);

  if ((difference.inDays / 365).floor() >= 2) {
    return '${(difference.inDays / 365).floor()} ${Intl.message(
      'years ago',
      name: 'years_ago',
      desc: '',
      args: [],
    )}';
  } else if ((difference.inDays / 365).floor() >= 1) {
    return (numericDates)
        ? S.current.Mq_Year_Ago
        : Intl.message(
            'Last year',
            name: 'Last_year',
            desc: '',
            args: [],
          );
  } else if ((difference.inDays / 30).floor() >= 2) {
    return '${(difference.inDays / 30).floor()} ${Intl.message(
      'months ago',
      name: 'months_ago',
      desc: '',
      args: [],
    )}';
  } else if ((difference.inDays / 30).floor() >= 1) {
    return (numericDates)
        ? Intl.message(
            'a month ago',
            name: 'month_ago',
            desc: '',
            args: [],
          )
        : Intl.message(
            'Last month',
            name: 'Last_month',
            desc: '',
            args: [],
          );
  } else if ((difference.inDays / 7).floor() >= 2) {
    return '${(difference.inDays / 7).floor()} ${Intl.message(
      'weeks ago',
      name: 'weeks_ago',
      desc: '',
      args: [],
    )}';
  } else if ((difference.inDays / 7).floor() >= 1) {
    return (numericDates)
        ? Intl.message(
            'a week ago',
            name: 'week_ago',
            desc: '',
            args: [],
          )
        : Intl.message(
            'Last week',
            name: 'Last_week',
            desc: '',
            args: [],
          );
  } else if (difference.inDays >= 2) {
    return '${difference.inDays} ${Intl.message(
      'days ago',
      name: 'days_ago',
      desc: '',
      args: [],
    )}';
  } else if (difference.inDays >= 1) {
    return (numericDates)
        ? Intl.message(
            'a day ago',
            name: 'day_ago',
            desc: '',
            args: [],
          )
        : Intl.message(
            'Yesterday',
            name: 'Yesterday',
            desc: '',
            args: [],
          );
  } else if (difference.inHours >= 2) {
    return '${difference.inHours} ${Intl.message(
      'hours ago',
      name: 'hours_ago',
      desc: '',
      args: [],
    )}';
  } else if (difference.inHours >= 1) {
    return Intl.message(
      'An hour ago',
      name: 'hour_ago',
      desc: '',
      args: [],
    );
  } else if (difference.inMinutes >= 2) {
    return '${difference.inMinutes} ${Intl.message(
      'minutes ago',
      name: 'minutes_ago',
      desc: '',
      args: [],
    )}';
  } else if (difference.inMinutes >= 1) {
    return Intl.message(
      'a minute ago',
      name: 'minute_ago',
      desc: '',
      args: [],
    );
  } else if (difference.inSeconds >= 3) {
    return '${difference.inSeconds} ${Intl.message(
      'seconds ago',
      name: 'seconds_ago',
      desc: '',
      args: [],
    )}';
  } else {
    return Intl.message(
      'Just now',
      name: 'Just_now',
      desc: '',
      args: [],
    );
  }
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
  Related_Anime,
  News,
  Featured_Articles,
  User_Updates,
  Stats,
  ScoreStats,
  More_Info,
  Episodes,
}

Widget loadingGraph(BuildContext context) {
  return Padding(
    padding: const EdgeInsets.all(15),
    child: ShimmerColor(
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: List.generate(5, (index) {
          // Create bars of varying heights to simulate a graph
          double height =
              (index + 1) * 40.0; // Each bar has a different height
          return Container(
            width: 20, // Fixed bar width
            height: height,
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

// DateTime extension for calculating next weekday dates
extension DateTimeExtension on DateTime {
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
