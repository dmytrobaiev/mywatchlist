import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/pages/Anilist/anilist_character_page.dart' show openAnilistCharacter;
import 'package:mywatchlist/pages/Anilist/anilist_staff_page.dart' show openAnilistStaff;
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_data.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_host.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_sections.dart';
import 'package:mywatchlist/screens/Anilist/detail/anilist_detail_widgets.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_media_detail.dart';
import 'package:mywatchlist/widgets/Anilist/people/anilist_people_ui.dart'
    show anilistLanguageLabel, anilistRoleLabel;
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Characters, main ones first, each with its Japanese voice actor like MAL's title page
/// (AniList needs `sort: [RELEVANCE, ID]` to give the voice actors), in the MAL page's paged
/// rows; the full cast behind the arrow has every language. A tap on either side opens the character or the actor.
AnilistDetailSection? anilistCharactersSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null || d.characters.isEmpty) return null;
  final cast = host.characters;
  return AnilistDetailSection(
    AnilistSectionType.characters,
    cast == null
        ? const AnilistBlockSkeleton(height: AnilistCharacterRow.height * 3)
        : cast.isEmpty
            ? AnilistDetailMessage(S.current.Amp_No_Characters)
            : AnilistRowPages(
                length: cast.length,
                itemHeight: AnilistCharacterRow.height,
                // MAL's: a slice of the next page shows; manga rows (no voice actor) are narrower.
                viewportFraction: d.isAnime ? .89 : .79,
                itemBuilder: (i) => AnilistCharacterRow(edge: cast[i]),
              ),
    onViewAll: (_) => host.openAllCharacters(),
  );
}

/// One character row, MyAnimeList's (DailyAL's) cast row copied: the character's portrait
/// (100×120, rounded on the outer side), then the whole middle for the names (the character
/// and its role at the top, the voice actor and the language at the bottom, end-aligned), then
/// the voice actor's portrait. A tap on either side opens the character or the actor.
class AnilistCharacterRow extends StatelessWidget {
  static const double _pictureWidth = 100;
  static const double _pictureHeight = 120;
  static const double _rowPadding = 4;
  static const double height = _pictureHeight + 2 * _rowPadding;
  static const Radius _radius = Radius.circular(8);

  final AnilistCastEdge edge;

  const AnilistCharacterRow({super.key, required this.edge});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final va = edge.voiceActors.firstOrNull;
    Widget picture(AnilistMediaPerson p, BorderRadiusDirectional corners, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: ClipRRect(
            borderRadius: corners.resolve(Directionality.of(context)),
            child: AppImage(
              url: p.imageUrl,
              width: _pictureWidth,
              height: _pictureHeight,
              placeholderColor: scheme.surfaceContainerHighest,
              person: true,
              semanticLabel: p.name,
            ),
          ),
        );
    Widget names(String name, String? role, {bool end = false}) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            Flexible(
              child: Text(name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: end ? TextAlign.end : TextAlign.start,
                  style: theme.textTheme.bodyMedium),
            ),
            if (role != null && role.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(role,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: end ? TextAlign.end : TextAlign.start,
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ],
        );
    void openCharacter() => openAnilistCharacter(context, edge.character.id);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: _rowPadding),
      child: Row(
        children: [
          picture(edge.character, const BorderRadiusDirectional.horizontal(start: _radius), openCharacter),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: InkWell(
                      onTap: openCharacter,
                      child: names(edge.character.name, anilistRoleLabel(edge.role)),
                    ),
                  ),
                  if (va != null)
                    Flexible(
                      child: InkWell(
                        onTap: () => openAnilistStaff(context, va.id),
                        child: names(va.name, va.language == null ? null : anilistLanguageLabel(va.language!), end: true),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (va != null)
            picture(va, const BorderRadiusDirectional.horizontal(end: _radius), () => openAnilistStaff(context, va.id)),
        ],
      ),
    );
  }
}

/// Staff: the MAL page's layout, pages of two columns by three rows, round photo, name, role.
AnilistDetailSection? anilistStaffSection(AnilistDetailData data, AnilistDetailHost host) {
  final d = data.detail;
  if (d == null || d.staff.isEmpty) return null;
  return AnilistDetailSection(
    AnilistSectionType.staff,
    AnilistStaffPages(staff: d.staff),
    onViewAll: (_) => host.openAllStaff(),
  );
}

class AnilistStaffPages extends StatefulWidget {
  final List<AnilistStaffEdge> staff;

  const AnilistStaffPages({super.key, required this.staff});

  @override
  State<AnilistStaffPages> createState() => _AnilistStaffPagesState();
}

class _AnilistStaffPagesState extends State<AnilistStaffPages> {
  static const int _rows = 3;
  static const int _perPage = _rows * 2;
  static const double _tile = 42;
  static const double _gap = 10;

  late final PageController _controller = PageController(viewportFraction: widget.staff.length > _perPage ? .95 : 1.0);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _column(List<AnilistStaffEdge> items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var r = 0; r < items.length; r++) ...[
            if (r > 0) const SizedBox(height: _gap),
            SizedBox(height: _tile, child: _StaffTile(edge: items[r])),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    final staff = widget.staff;
    final pages = <(List<AnilistStaffEdge>, List<AnilistStaffEdge>)>[];
    for (var start = 0; start < staff.length; start += _perPage) {
      final chunk = staff.sublist(start, (start + _perPage).clamp(0, staff.length));
      pages.add(([for (var i = 0; i < chunk.length; i += 2) chunk[i]], [for (var i = 1; i < chunk.length; i += 2) chunk[i]]));
    }
    final rows = staff.length >= _perPage ? _rows : ((staff.length + 1) ~/ 2);
    return SizedBox(
      height: rows * _tile + (rows - 1) * _gap,
      child: PageView.builder(
        controller: _controller,
        padEnds: false,
        itemCount: pages.length,
        itemBuilder: (context, i) => Padding(
          padding: EdgeInsetsDirectional.only(
              start: anilistDetailPadding, end: i == pages.length - 1 ? anilistDetailPadding : 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _column(pages[i].$1)),
              const SizedBox(width: 16),
              Expanded(child: pages[i].$2.isEmpty ? const SizedBox.shrink() : _column(pages[i].$2)),
            ],
          ),
        ),
      ),
    );
  }
}

class _StaffTile extends StatelessWidget {
  final AnilistStaffEdge edge;

  const _StaffTile({required this.edge});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const size = 40.0;
    return Semantics(
      button: true,
      label: edge.person.name,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openAnilistStaff(context, edge.person.id),
          child: Row(
            children: [
              ClipOval(
                child: AppImage(
                  url: edge.person.imageUrl,
                  width: size,
                  height: size,
                  fit: BoxFit.cover,
                  alignment: const Alignment(0, -0.5),
                  placeholderColor: scheme.surfaceContainerHighest,
                  person: true,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(edge.person.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w500, height: 1.2)),
                    if (edge.role != null) ...[
                      const SizedBox(height: 2),
                      Text(edge.role!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(fontSize: 11, color: scheme.onSurfaceVariant, height: 1.2)),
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
