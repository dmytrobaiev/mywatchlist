import 'package:flutter/material.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_data.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_format.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_host.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_widgets.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_routes.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Characters, main ones first, each with its Japanese voice actor like MAL's title page, in the
/// MAL page's paged rows; the full cast behind the arrow has every voice actor with their
/// language. A tap on either side opens the character or the actor. Hidden when Kitsu has no
/// character for the title (recent titles often have none yet).
///
/// The title's first read only says whether there are characters and how many; the rows with
/// their voices are ONE JSON:API request when the section comes near (GraphQL's voices of a
/// character are empty), kept like every answer, shared with the full cast.
KitsuDetailSection? kitsuCharactersSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || d.characters.nodes.isEmpty) return null;
  // MAL's: a slice of the next page shows; manga rows (no voice actor) are narrower.
  final fraction = d.isAnime ? .89 : .79;
  final expected = (d.characters.totalCount ?? d.characters.nodes.length).clamp(1, kitsuCharacterRows);
  Widget rows(List<KitsuCharacterRole> cast) => KitsuRowPages(
        length: cast.length,
        itemHeight: KitsuCharacterRow.height,
        viewportFraction: fraction,
        itemBuilder: (i) => KitsuCharacterRow(role: cast[i]),
      );
  return KitsuDetailSection(
    KitsuSectionType.characters,
    KitsuLazyLoad<KitsuConnection<KitsuCharacterRole>>(
      key: ValueKey(('kitsu-cast', d.id, host.generation)),
      initial: host.keptCast,
      load: host.cast,
      builder: (context, cast, done) {
        final nodes = cast?.nodes ?? const <KitsuCharacterRole>[];
        if (nodes.isNotEmpty) return rows(nodes.take(kitsuCharacterRows).toList());
        // A failure keeps the characters of the first read (without their voices).
        if (done) return rows(d.characters.nodes);
        return KitsuBlockSkeletonBox(height: expected.clamp(1, 3) * KitsuCharacterRow.height - 16);
      },
    ),
    onViewAll: (_) => host.openAllCharacters(),
  );
}

/// The characters the title page shows (the full cast has them all).
const int kitsuCharacterRows = 12;

/// One character row, MyAnimeList's (DailyAL's) cast row copied: the character's portrait
/// (100×120, rounded on the outer side), then the whole middle for the names (the character and
/// its role at the top, the voice actor and the language at the bottom, end-aligned), then the
/// voice actor's portrait. A tap on either side opens the character or the actor.
class KitsuCharacterRow extends StatelessWidget {
  static const double _pictureWidth = 100;
  static const double _pictureHeight = 120;
  static const double _rowPadding = 4;
  static const double height = _pictureHeight + 2 * _rowPadding;
  static const Radius _radius = Radius.circular(8);

  final KitsuCharacterRole role;

  /// The voice actor shown (the Japanese one by default).
  final KitsuVoiceActor? voice;

  const KitsuCharacterRow({super.key, required this.role, this.voice});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final va = voice ?? role.voice;
    Widget picture(String? url, String name, BorderRadiusDirectional corners, VoidCallback onTap) => GestureDetector(
          onTap: onTap,
          child: ClipRRect(
            borderRadius: corners.resolve(Directionality.of(context)),
            child: AppImage(
              url: url,
              width: _pictureWidth,
              height: _pictureHeight,
              placeholderColor: scheme.surfaceContainerHighest,
              person: true,
              semanticLabel: name,
            ),
          ),
        );
    Widget names(String name, String? line, {bool end = false}) => Column(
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
            if (line != null && line.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(line,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: end ? TextAlign.end : TextAlign.start,
                  style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
            ],
          ],
        );
    void openCharacter() => openKitsuCharacter(context, role.characterId);
    void openActor() => openKitsuPerson(context, va!.id);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: _rowPadding),
      child: Row(
        children: [
          picture(role.image?.url, role.name, const BorderRadiusDirectional.horizontal(start: _radius), openCharacter),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: InkWell(onTap: openCharacter, child: names(role.name, KitsuMediaFormat.role(role.role))),
                  ),
                  if (va != null)
                    Flexible(
                      child: InkWell(
                        onTap: openActor,
                        child: names(va.name, KitsuDetailFormat.language(va.locale ?? 'ja_jp'), end: true),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (va != null)
            picture(va.image?.url, va.name, const BorderRadiusDirectional.horizontal(end: _radius), openActor),
        ],
      ),
    );
  }
}

/// Staff: the MAL page's layout, pages of two columns by three rows, round photo, name, role.
/// Hidden when Kitsu has no staff for the title.
KitsuDetailSection? kitsuStaffSection(KitsuDetailData data, KitsuDetailHost host) {
  final d = data.detail;
  if (d == null || d.staff.nodes.isEmpty) return null;
  return KitsuDetailSection(
    KitsuSectionType.staff,
    KitsuStaffPages(staff: d.staff.nodes),
    onViewAll: (_) => host.openAllStaff(),
  );
}

class KitsuStaffPages extends StatefulWidget {
  final List<KitsuStaffMember> staff;

  const KitsuStaffPages({super.key, required this.staff});

  @override
  State<KitsuStaffPages> createState() => _KitsuStaffPagesState();
}

class _KitsuStaffPagesState extends State<KitsuStaffPages> {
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

  Widget _column(List<KitsuStaffMember> items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var r = 0; r < items.length; r++) ...[
            if (r > 0) const SizedBox(height: _gap),
            SizedBox(height: _tile, child: KitsuStaffTile(member: items[r])),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    final staff = widget.staff;
    final pages = <(List<KitsuStaffMember>, List<KitsuStaffMember>)>[];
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
              start: kitsuDetailPadding, end: i == pages.length - 1 ? kitsuDetailPadding : 0),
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

/// One staff member: round photo, name, role; a tap opens the person.
class KitsuStaffTile extends StatelessWidget {
  final KitsuStaffMember member;
  final double size;

  const KitsuStaffTile({super.key, required this.member, this.size = 40});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: member.name,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openKitsuPerson(context, member.personId),
          child: Row(
            children: [
              ClipOval(
                child: AppImage(
                  url: member.image?.url,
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
                    Text(member.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(fontSize: 12, fontWeight: FontWeight.w500, height: 1.2)),
                    if (member.role.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(member.role,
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
