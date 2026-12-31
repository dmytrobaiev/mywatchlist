import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/character_screen.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/detail/sections/section_states.dart';
import 'package:mywatchlist/data/services/api/MAL/scrapper/anime_detailed_html.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_image.dart';

/// Extracts the MAL ID from a URL like `/character/12345/...` or `/people/12345/...`
int? _extractMalId(String? url) {
  if (url == null || url.isEmpty) return null;
  final match = RegExp(r'/(?:character|people)/(\d+)').firstMatch(url);
  if (match != null) return int.tryParse(match.group(1)!);
  return null;
}

/// Determines the category from a URL (`character` or `person`)
String _extractCategory(String? url) {
  if (url == null) return 'character';
  if (url.contains('/people/')) return 'person';
  return 'character';
}

/// MAL's character role ("Main", "Supporting") in the app's language; any
/// other value is shown as MAL gives it.
String castRoleLabel(String? role) {
  final value = role?.trim() ?? '';
  return switch (value.toLowerCase()) {
    'main' => S.current.Dp_Role_Main,
    'supporting' => S.current.Dp_Role_Supporting,
    _ => value,
  };
}

/// A voice actor's language as MAL names it ("Japanese", "English"...), in the
/// app's language for the common ones.
String castLanguageLabel(String? language) {
  final value = language?.trim() ?? '';
  return switch (value.toLowerCase()) {
    'japanese' => S.current.Dp_Lang_Japanese,
    'english' => S.current.Dp_Lang_English,
    'french' => S.current.Dp_Lang_French,
    'german' => S.current.Dp_Lang_German,
    'spanish' => S.current.Dp_Lang_Spanish,
    'italian' => S.current.Dp_Lang_Italian,
    'korean' => S.current.Dp_Lang_Korean,
    'portuguese (br)' => S.current.Dp_Lang_Portuguese_Br,
    'mandarin' => S.current.Dp_Lang_Mandarin,
    _ => value,
  };
}

/// Formats MAL's `"Family, Given"` person/character names into natural
/// `"Given Family"` order (e.g. `"Ishiyama, Takahiro"` → `"Takahiro Ishiyama"`).
/// Names without a comma or with multiple commas are returned trimmed as-is.
String formatPersonName(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return trimmed;
  final comma = trimmed.indexOf(',');
  if (comma < 0 || trimmed.indexOf(',', comma + 1) >= 0) return trimmed;
  final family = trimmed.substring(0, comma).trim();
  final given = trimmed.substring(comma + 1).trim();
  if (family.isEmpty || given.isEmpty) return trimmed;
  return '$given $family';
}

/// Splits a comma-separated MAL staff position string into individual roles
/// without splitting on commas inside parentheses (e.g. `(eps 1, 8)`).
List<String> _splitStaffRoles(String raw) {
  final out = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < raw.length; i++) {
    final code = raw.codeUnitAt(i);
    if (code == 40) {
      depth++;
    } else if (code == 41 && depth > 0) {
      depth--;
    } else if (code == 44 && depth == 0) {
      final part = raw.substring(start, i).trim();
      if (part.isNotEmpty) out.add(part);
      start = i + 1;
    }
  }
  final tail = raw.substring(start).trim();
  if (tail.isNotEmpty) out.add(tail);
  return out;
}

final RegExp _episodicRolePattern = RegExp(
  r'\((?:[^)]*(?:\beps?\b|\bop\d*\b|\bed\d*\b|\btheme\b|\bepisode|\bsegment|\bpart\b)[^)]*)\)',
  caseSensitive: false,
);

/// Seniority tier matching AniList's `RELEVANCE` staff sort order (verified
/// against `Sousou no Frieren`, media 154587):
/// - Series-wide (unqualified) roles precede episodic / OP / ED credits.
/// - Core creative & department heads (`Original Story` → `Original Character
///   Design` → `Director` → `Series Composition` → `Action Director` →
///   `Character Design` → `Design Works` → `Art` → `Color` → `Photography` →
///   `Editing` → `CG` → `Sound` → `Music`) precede production/producer roles
///   (`Animation Producer` → `Planning` → `Executive Producer` → `Producer`),
///   followed by theme songs and episodic direction/animation craft.
int _singleRoleSeniority(String token) {
  final hasEpisodicQualifier = _episodicRolePattern.hasMatch(token);
  final base = token
      .replaceAll(RegExp(r'\s*\([^)]*\)'), '')
      .trim()
      .toLowerCase();
  if (base.isEmpty) return 200;

  int tier;
  if (base == 'original story' ||
      base == 'original creator' ||
      base == 'creator') {
    tier = 0;
  } else if (base == 'original character design') {
    tier = 1;
  } else if (base == 'director' ||
      base == 'chief director' ||
      base == 'general director' ||
      base == 'supervising director') {
    tier = 2;
  } else if (base == 'series director' ||
      base == 'assistant director' ||
      base == 'co-director' ||
      base == 'unit director' ||
      base == 'sub-director') {
    tier = 3;
  } else if (base == 'series composition' || base == 'head writer') {
    tier = 4;
  } else if (base == 'action director') {
    tier = 5;
  } else if (base == 'character design' ||
      base == 'chief character design' ||
      base == 'sub character design' ||
      base == 'sub-character design') {
    tier = 6;
  } else if (base == 'original work assistance' ||
      base == 'title logo design' ||
      base == 'design works' ||
      base == 'mechanical design' ||
      base == 'mecha design' ||
      base == 'prop design' ||
      base == 'monster design' ||
      base == 'creature design' ||
      base == 'costume design') {
    tier = 7;
  } else if (base == 'art director' ||
      base == 'chief art director' ||
      base == 'art design' ||
      base == 'concept art' ||
      base == 'setting') {
    tier = 8;
  } else if (base == 'color design' || base == 'color setting') {
    tier = 9;
  } else if (base == 'director of photography' ||
      base == 'assistant director of photography' ||
      base == 'photography') {
    tier = 10;
  } else if (base == 'editing') {
    tier = 11;
  } else if (base == 'cg director' ||
      base == 'cgi director' ||
      base == '3d director') {
    tier = 12;
  } else if (base == 'sound director' || base == 'sound effects') {
    tier = 13;
  } else if (base == 'music' ||
      base == 'music director' ||
      base == 'music composition' ||
      base == 'music producer') {
    tier = 14;
  } else if (base == 'animation producer' || base == 'production desk') {
    tier = 15;
  } else if (base == 'planning' || base == 'planning producer') {
    tier = 16;
  } else if (base == 'executive producer' || base == 'chief producer') {
    tier = 17;
  } else if (base == 'producer' ||
      base == 'line producer' ||
      base == 'creative producer' ||
      base == 'associate producer' ||
      base == 'assistant producer') {
    tier = 18;
  } else if (base == 'advertising producer' ||
      base == 'advertising' ||
      base == 'online editing' ||
      base == 'sound production' ||
      base == 'recording') {
    tier = 19;
  } else if (base == 'layout design' || base == 'cg producer') {
    tier = 20;
  } else if (base.contains('producer')) {
    tier = 21;
  } else if (base.startsWith('theme song') || base.startsWith('inserted song')) {
    tier = 22;
  } else if (base == 'script' || base == 'screenplay' || base == 'scenario') {
    tier = 23;
  } else if (base == 'episode director' || base == 'chief episode director') {
    tier = 24;
  } else if (base == 'storyboard') {
    tier = 25;
  } else if (base == 'chief animation director' ||
      base == 'supervising animation director' ||
      base == 'animation supervisor') {
    tier = 26;
  } else if (base == 'animation director' || base == 'effect director') {
    tier = 27;
  } else if (base == 'animation' ||
      base == 'key animation' ||
      base == '2nd key animation' ||
      base == 'in-between animation' ||
      base.contains('animation') ||
      base.contains('background') ||
      base.contains('sound') ||
      base.contains('layout') ||
      base.contains('paint') ||
      base.contains('production') ||
      base.contains('recording')) {
    tier = 28;
  } else {
    tier = 29;
  }

  // AniList places episodic / OP / ED qualified roles (e.g. `Director (ED2)`,
  // `Script (eps 1-28)`, `Chief Animation Director (OP2, eps 2-27)`) in the
  // secondary block after series-wide production & producer credits.
  if (hasEpisodicQualifier && tier < 22) {
    return 40 + tier;
  }
  if (hasEpisodicQualifier) {
    return 40 + tier;
  }
  return tier;
}

/// Seniority rank for a MAL staff role string (lower = more senior).
/// When a person holds multiple comma-separated positions, returns their most
/// senior position's rank.
int staffRoleSeniority(String raw) {
  final roles = _splitStaffRoles(raw);
  if (roles.isEmpty) return 200;
  var best = 200;
  for (final role in roles) {
    final rank = _singleRoleSeniority(role);
    if (rank < best) best = rank;
  }
  return best;
}

/// Returns a new list of [items] stably sorted by staff role seniority
/// (most senior first, preserving original order within the same tier).
List<T> sortStaffBySeniority<T>(List<T> items, String Function(T) roleOf) {
  if (items.length <= 1) return List<T>.of(items);
  final indexed = [
    for (var i = 0; i < items.length; i++)
      (item: items[i], rank: staffRoleSeniority(roleOf(items[i])), index: i),
  ];
  indexed.sort((a, b) {
    final cmp = a.rank.compareTo(b.rank);
    return cmp != 0 ? cmp : a.index.compareTo(b.index);
  });
  return [for (final entry in indexed) entry.item];
}

/// Extracts the most senior primary role from a comma-separated MAL position
/// string (e.g. `"Episode Director (eps 1, 8), Director"` → `"Director"`).
String primaryStaffRole(String raw) {
  final roles = _splitStaffRoles(raw);
  if (roles.isEmpty) return raw.trim();
  var bestRole = roles.first;
  var bestRank = _singleRoleSeniority(bestRole);
  for (var i = 1; i < roles.length; i++) {
    final rank = _singleRoleSeniority(roles[i]);
    if (rank < bestRank) {
      bestRank = rank;
      bestRole = roles[i];
    }
  }
  return bestRole;
}

/// Theme-aware foreground for empty character/person/staff avatar icons:
/// black on light themes, white on dark/black themes.
Color emptyAvatarIconColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark ? Colors.white : Colors.black;

/// Which outer corners of a [CastPicture] are rounded: DailyAL rounds the
/// side facing the edge of the row (character on the left, voice actor on
/// the right).
enum CastPictureSide { start, end, all }

/// A character's, voice actor's or staff member's portrait in DailyAL's
/// shape: a 5:6 picture with rounded outer corners. Unlike DailyAL there is
/// no elevation and nothing painted behind the picture (owner's rule: no
/// grey shadow or box). A missing picture (MAL's question mark, broken link)
/// is the round person placeholder of [RoundAvatar], never a grey rectangle.
class CastPicture extends StatelessWidget {
  final String? url;
  final double width;
  final double height;
  final CastPictureSide side;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final bool plainPlaceholder;
  final bool rectangularPlaceholder;

  const CastPicture({
    super.key,
    required this.url,
    this.width = 100,
    this.height = 120,
    this.side = CastPictureSide.all,
    this.onTap,
    this.semanticLabel,
    this.plainPlaceholder = false,
    this.rectangularPlaceholder = true,
  });

  static const Radius _radius = Radius.circular(8);

  BorderRadiusDirectional get _corners => switch (side) {
        CastPictureSide.start => const BorderRadiusDirectional.horizontal(start: _radius),
        CastPictureSide.end => const BorderRadiusDirectional.horizontal(end: _radius),
        CastPictureSide.all => const BorderRadiusDirectional.all(_radius),
      };

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final radius = _corners.resolve(Directionality.of(context));
    Widget placeholder(BuildContext _) {
      if (rectangularPlaceholder) {
        return DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHighest,
            borderRadius: radius,
          ),
          child: Center(
            child: Icon(
              Icons.person,
              size: (width < height ? width : height) * 0.5,
              color: emptyAvatarIconColor(context),
            ),
          ),
        );
      }
      return Center(
        child: RoundAvatar(
          url: null,
          size: (width < height ? width : height) * 0.7,
          plainPlaceholder: plainPlaceholder,
        ),
      );
    }
    final picture = RoundAvatar.isPlaceholderUrl(url)
        ? placeholder(context)
        : AppImage(
            url: url,
            width: width,
            height: height,
            fit: BoxFit.cover,
            alignment: const Alignment(0, -0.5),
            borderRadius: radius,
            placeholderColor: scheme.surfaceContainerHighest,
            errorWidget: placeholder,
          );
    final sized = SizedBox(width: width, height: height, child: picture);
    final tap = onTap;
    if (tap == null) return Semantics(label: semanticLabel, image: true, child: sized);
    return Semantics(
      button: true,
      label: semanticLabel,
      child: ClipRRect(
        borderRadius: radius,
        child: SizedBox(
          width: width,
          height: height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              picture,
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  splashColor: AppColors.imageSplash,
                  highlightColor: AppColors.imageHighlight,
                  onTap: tap,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Crew-style Staff section: circular avatars (or clean muted circles when no
/// portrait exists) beside bold name + muted role, arranged in snapping
/// 2-column × 3-row horizontal pages matching the Characters section's paging.
class StaffCrewSection extends StatefulWidget {
  final List<CharacterNode> staffList;
  final double horizPadding;

  const StaffCrewSection({
    super.key,
    required this.staffList,
    this.horizPadding = 15,
  });

  @override
  State<StaffCrewSection> createState() => _StaffCrewSectionState();
}

class _StaffCrewSectionState extends State<StaffCrewSection> {
  static const int _rowsPerColumn = 3;
  static const int _itemsPerPage = _rowsPerColumn * 2;
  static const double _tileHeight = 42;
  static const double _rowGap = 10;
  static const double _colGap = 16;
  static const double _multiPageFraction = 0.95;

  late PageController _controller;
  late double _fraction;

  int _pageCountFor(int length) =>
      length <= 0 ? 0 : (length / _itemsPerPage).ceil();

  double _fractionFor(int length) =>
      _pageCountFor(length) > 1 ? _multiPageFraction : 1.0;

  @override
  void initState() {
    super.initState();
    _fraction = _fractionFor(widget.staffList.length);
    _controller = PageController(viewportFraction: _fraction);
  }

  @override
  void didUpdateWidget(covariant StaffCrewSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextFraction = _fractionFor(widget.staffList.length);
    if (nextFraction != _fraction) {
      _fraction = nextFraction;
      _controller.dispose();
      _controller = PageController(viewportFraction: _fraction);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildColumn(List<CharacterNode> col) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var r = 0; r < col.length; r++) ...[
          if (r > 0) const SizedBox(height: _rowGap),
          SizedBox(
            height: _tileHeight,
            child: _StaffCrewTile(node: col[r]),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.staffList.isEmpty) return const SizedBox.shrink();
    final ordered = sortStaffBySeniority(widget.staffList, (n) => n.role);
    final pages = <({List<CharacterNode> left, List<CharacterNode> right})>[];
    for (var start = 0; start < ordered.length; start += _itemsPerPage) {
      final end = (start + _itemsPerPage).clamp(0, ordered.length);
      final chunk = ordered.sublist(start, end);
      final leftCol = <CharacterNode>[];
      final rightCol = <CharacterNode>[];
      for (var i = 0; i < chunk.length; i++) {
        if (i.isEven) {
          leftCol.add(chunk[i]);
        } else {
          rightCol.add(chunk[i]);
        }
      }
      pages.add((left: leftCol, right: rightCol));
    }

    var maxRows = 1;
    for (final page in pages) {
      if (page.left.length > maxRows) maxRows = page.left.length;
      if (page.right.length > maxRows) maxRows = page.right.length;
    }
    final totalHeight = maxRows * _tileHeight + (maxRows - 1) * _rowGap;

    return SizedBox(
      height: totalHeight,
      child: PageView.builder(
        controller: _controller,
        padEnds: false,
        itemCount: pages.length,
        itemBuilder: (context, pageIndex) {
          final page = pages[pageIndex];
          final isLast = pageIndex == pages.length - 1;
          return Padding(
            padding: EdgeInsetsDirectional.only(
              start: widget.horizPadding,
              end: isLast ? widget.horizPadding : 0,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _buildColumn(page.left)),
                const SizedBox(width: _colGap),
                Expanded(
                  child: page.right.isEmpty
                      ? const SizedBox.shrink()
                      : _buildColumn(page.right),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _StaffCrewTile extends StatelessWidget {
  final CharacterNode node;

  const _StaffCrewTile({required this.node});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final name = formatPersonName(node.name.name);
    final role = primaryStaffRole(node.role);
    final id = _extractMalId(node.name.url);
    const avatarSize = 40.0;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        shape: BoxShape.circle,
      ),
      child: const SizedBox(width: avatarSize, height: avatarSize),
    );
    final avatar = ClipOval(
      child: SizedBox(
        width: avatarSize,
        height: avatarSize,
        child: RoundAvatar.isPlaceholderUrl(node.image)
            ? placeholder
            : AppImage(
                url: node.image,
                width: avatarSize,
                height: avatarSize,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -0.5),
                placeholderColor: scheme.surfaceContainerHighest,
                errorWidget: (_) => placeholder,
              ),
      ),
    );

    return Semantics(
      button: id != null,
      label: name.isBlank ? S.current.Res_Unknown : name,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: id == null
              ? null
              : () => gotoPage(
                    context: context,
                    newPage: CharacterScreen(id: id, category: 'person'),
                  ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              avatar,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name.isBlank ? S.current.Res_Unknown : name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.15,
                        color: scheme.onSurface,
                        height: 1.2,
                      ),
                    ),
                    if (role.isNotBlank) ...[
                      const SizedBox(height: 2),
                      Text(
                        role,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontSize: 11,
                          fontWeight: FontWeight.w400,
                          letterSpacing: -0.1,
                          color: isDark ? const Color(0xFF9E9E9E) : const Color(0xFF858585),
                          height: 1.2,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Characters (with their voice actor), manga characters or staff of a
/// detail page, laid out like DailyAL: pages of three rows (grid, swiped
/// sideways) or one vertical list. An anime row is the character's portrait,
/// name and role on the left, the voice actor's name, language and portrait
/// on the right; a manga or staff row is the portrait, the name and the role.
class AnimeCharacterWidget extends StatelessWidget {
  final List<CharactersVoiceActors> animeCharacterList;
  final List<MangaCharacters>? mangaCharacterList;
  final List<CharacterNode>? staffList;
  final DisplayType type;
  const AnimeCharacterWidget({
    super.key,
    this.animeCharacterList = const [],
    this.mangaCharacterList,
    this.staffList,
    required double horizPadding,
    this.type = DisplayType.grid,
  });

  static const double _pictureWidth = 100;
  static const double _pictureHeight = 120;
  static const double _rowPadding = 4;
  static const double _rowHeight = _pictureHeight + 2 * _rowPadding;
  static const int _rowsPerPage = 3;

  bool get _isStaff => staffList != null && staffList!.isNotEmpty;
  bool get _isManga => mangaCharacterList != null && mangaCharacterList!.isNotEmpty;
  int get _length =>
      _isStaff ? staffList!.length : (_isManga ? mangaCharacterList!.length : animeCharacterList.length);

  Widget _row(int index) {
    if (_isStaff) {
      final staff = staffList![index];
      return _SingleRow(node: staff, role: staff.role, category: 'person');
    }
    if (_isManga) {
      final character = mangaCharacterList![index].character;
      return _SingleRow(node: character, role: castRoleLabel(character.role));
    }
    return _CharacterVoiceRow(details: animeCharacterList[index]);
  }

  @override
  Widget build(BuildContext context) {
    if (type == DisplayType.grid) {
      return _CharacterPages(
        length: _length,
        itemBuilder: _row,
        // DailyAL shows a slice of the next page; manga rows are narrower.
        viewportFraction: (_isManga || _isStaff) ? .79 : .89,
        itemsPerPage: _rowsPerPage,
        itemHeight: _rowHeight,
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 20),
      itemExtent: _rowHeight,
      itemBuilder: (context, index) => _row(index),
      itemCount: _length,
    );
  }
}

Widget _castPicture(
  BuildContext context,
  CharacterNode node, {
  required CastPictureSide side,
  String? category,
}) {
  final id = _extractMalId(node.name.url);
  final kind = category ?? _extractCategory(node.name.url);
  final name = node.name.name;
  return CastPicture(
    url: node.image,
    width: AnimeCharacterWidget._pictureWidth,
    height: AnimeCharacterWidget._pictureHeight,
    side: side,
    semanticLabel: name.isBlank ? null : S.current.Res_Open_Character(name),
    onTap: id == null
        ? null
        : () => gotoPage(context: context, newPage: CharacterScreen(id: id, category: kind)),
  );
}

/// DailyAL's anime row: character portrait | names | voice actor portrait.
class _CharacterVoiceRow extends StatelessWidget {
  final CharactersVoiceActors details;

  const _CharacterVoiceRow({required this.details});

  @override
  Widget build(BuildContext context) {
    final character = details.character;
    final voice = details.voiceActor;
    final hasVoice = voice.name.name.isNotBlank;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AnimeCharacterWidget._rowPadding),
      child: Row(
        children: [
          _castPicture(context, character, side: CastPictureSide.start),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Flexible: two long names in a narrow row shrink instead of overflowing.
                  Flexible(
                    child: CastNameAndRole(name: character.name.name, role: castRoleLabel(character.role)),
                  ),
                  if (hasVoice)
                    Flexible(
                      child: CastNameAndRole(
                        name: voice.name.name,
                        role: castLanguageLabel(voice.role),
                        end: true,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (hasVoice) _castPicture(context, voice, side: CastPictureSide.end, category: 'person'),
        ],
      ),
    );
  }
}

/// DailyAL's manga row (also used for staff): portrait, then name and role.
class _SingleRow extends StatelessWidget {
  final CharacterNode node;
  final String role;
  final String? category;

  const _SingleRow({required this.node, required this.role, this.category});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = formatPersonName(node.name.name);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AnimeCharacterWidget._rowPadding),
      child: Row(
        children: [
          _castPicture(context, node, side: CastPictureSide.all, category: category),
          const SizedBox(width: 15),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isBlank ? S.current.Res_Unknown : name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium,
                ),
                if (role.isNotBlank) ...[
                  const SizedBox(height: 10),
                  Text(
                    role,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A name and, under it, a smaller role (DailyAL's two-line label). [end]
/// aligns both to the end of the row (voice actor side).
class CastNameAndRole extends StatelessWidget {
  final String name;
  final String role;
  final bool end;
  final int maxLines;

  const CastNameAndRole({
    super.key,
    required this.name,
    required this.role,
    this.end = false,
    this.maxLines = 2,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final align = end ? TextAlign.end : TextAlign.start;
    final displayName = formatPersonName(name);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
      children: [
        Flexible(
          child: Text(
            displayName.isBlank ? S.current.Res_Unknown : displayName,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: theme.textTheme.bodyMedium,
          ),
        ),
        if (role.isNotBlank) ...[
          const SizedBox(height: 5),
          Text(
            role,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: align,
            style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

/// Pages of [itemsPerPage] rows (DailyAL's paging grid). The page controller
/// lives in the state (created once, disposed) and each page is a plain
/// column of at most [itemsPerPage] rows of a fixed height.
class _CharacterPages extends StatefulWidget {
  final int length;
  final Widget Function(int index) itemBuilder;
  final double viewportFraction;
  final int itemsPerPage;
  final double itemHeight;

  const _CharacterPages({
    required this.length,
    required this.itemBuilder,
    required this.viewportFraction,
    required this.itemsPerPage,
    required this.itemHeight,
  });

  @override
  State<_CharacterPages> createState() => _CharacterPagesState();
}

class _CharacterPagesState extends State<_CharacterPages> {
  late PageController _controller = _newController();

  PageController _newController() => PageController(viewportFraction: widget.viewportFraction);

  @override
  void didUpdateWidget(_CharacterPages old) {
    super.didUpdateWidget(old);
    if (old.viewportFraction != widget.viewportFraction) {
      _controller.dispose();
      _controller = _newController();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final length = widget.length;
    final perPage = widget.itemsPerPage;
    final noOfPages = (length / perPage).ceil();
    final lastPage = noOfPages - 1;
    final rowsShown = noOfPages == 1 ? length : perPage;
    return SizedBox(
      height: rowsShown * widget.itemHeight,
      child: PageView.builder(
        itemCount: noOfPages,
        controller: _controller,
        itemBuilder: (context, pageIndex) {
          final rows = pageIndex == lastPage ? (length % perPage == 0 ? perPage : length % perPage) : perPage;
          return Padding(
            padding: const EdgeInsetsDirectional.only(end: 12),
            child: Column(
              children: [
                for (var i = 0; i < rows; i++)
                  SizedBox(
                    height: widget.itemHeight,
                    child: widget.itemBuilder(pageIndex * perPage + i),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
