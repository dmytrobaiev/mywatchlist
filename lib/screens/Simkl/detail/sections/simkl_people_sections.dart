import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_data.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_host.dart';
import 'package:mywatchlist/screens/Simkl/detail/simkl_detail_sections.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_models.dart';
import 'package:mywatchlist/widgets/Simkl/detail/simkl_detail_widgets.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_person_widgets.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// Cast (TMDB `credits` of a movie, `aggregate_credits` of a show with every role and its
/// episode count; voice actors for an anime), in the MAL page's paged rows. A tap opens the
/// person, the arrow the full cast.
SimklDetailSection? simklCastSection(SimklDetailData data, SimklDetailHost host) {
  final cast = data.tmdb?.credits.cast ?? const <SimklTmdbCastMember>[];
  if (cast.isEmpty) return null;
  final shown = cast.take(30).toList();
  return SimklDetailSection(
    SimklSectionType.cast,
    SimklRowPages(
      length: shown.length,
      itemHeight: SimklCastRow.height,
      itemBuilder: (i) => SimklCastRow(
        name: shown[i].name,
        role: [
          if (shown[i].character.isNotEmpty) shown[i].character,
          if (data.tmdb!.isTv && (shown[i].episodeCount ?? 0) > 0) S.current.Skpe_Episodes(shown[i].episodeCount!),
        ].join('\n'),
        pictureUrl: shown[i].profileUrl,
        onTap: () => host.openPerson(shown[i].id, shown[i].name),
      ),
    ),
    onViewAll: (_) => host.openFullCast(),
  );
}

/// One cast row (the MAL page's single row): portrait, name, character and episodes.
class SimklCastRow extends StatelessWidget {
  static const double _pictureWidth = 100;
  static const double _pictureHeight = 120;
  static const double height = _pictureHeight + 8;

  final String name;
  final String role;
  final String? pictureUrl;
  final VoidCallback? onTap;

  const SimklCastRow({super.key, required this.name, required this.role, this.pictureUrl, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Row(
          children: [
            SimklCastPicture(url: pictureUrl, width: _pictureWidth, height: _pictureHeight, semanticLabel: name),
            const SizedBox(width: 15),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                  if (role.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(role,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One person of the Crew section; [id] is null for Simkl's director (no TMDB person).
@immutable
class SimklCrewItem {
  final int? id;
  final String name;
  final String job;
  final String? pictureUrl;

  const SimklCrewItem({this.id, required this.name, required this.job, this.pictureUrl});
}

/// The crew: the creators, then TMDB's crew by department (directing first), Simkl's director
/// when TMDB has none.
List<SimklCrewItem> simklCrew(SimklDetailData data) {
  final tm = data.tmdb;
  final out = <SimklCrewItem>[];
  final seen = <int>{};
  for (final c in tm?.creators ?? const <SimklTmdbCrewMember>[]) {
    if (seen.add(c.id)) {
      out.add(SimklCrewItem(id: c.id, name: c.name, job: simklDepartmentLabel('Creator'), pictureUrl: c.profileUrl));
    }
  }
  if (tm != null) {
    for (final group in tm.credits.crewByDepartment.values) {
      for (final c in group) {
        if (!seen.add(c.id)) continue;
        out.add(SimklCrewItem(id: c.id, name: c.name, job: c.jobLine, pictureUrl: c.profileUrl));
      }
    }
  }
  final director = data.title?.director;
  if (director != null && !out.any((c) => c.name.toLowerCase() == director.toLowerCase())) {
    out.insert(0, SimklCrewItem(name: director, job: S.current.Director));
  }
  return out;
}

SimklDetailSection? simklCrewSection(SimklDetailData data, SimklDetailHost host) {
  final crew = simklCrew(data);
  if (crew.isEmpty) return null;
  return SimklDetailSection(
    SimklSectionType.crew,
    SimklCrewPages(crew: crew.take(36).toList(), onOpen: (c) => host.openPerson(c.id!, c.name)),
    onViewAll: data.tmdb == null ? null : (_) => host.openFullCast(),
  );
}

/// The MAL page's Staff layout: pages of two columns by three rows, round photo, name, job.
class SimklCrewPages extends StatefulWidget {
  final List<SimklCrewItem> crew;
  final void Function(SimklCrewItem item) onOpen;

  const SimklCrewPages({super.key, required this.crew, required this.onOpen});

  @override
  State<SimklCrewPages> createState() => _SimklCrewPagesState();
}

class _SimklCrewPagesState extends State<SimklCrewPages> {
  static const int _rows = 3;
  static const int _perPage = _rows * 2;
  static const double _tile = 42;
  static const double _gap = 10;

  late final PageController _controller =
      PageController(viewportFraction: widget.crew.length > _perPage ? .95 : 1.0);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _column(List<SimklCrewItem> items) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var r = 0; r < items.length; r++) ...[
            if (r > 0) const SizedBox(height: _gap),
            SizedBox(height: _tile, child: _CrewTile(item: items[r], onOpen: widget.onOpen)),
          ],
        ],
      );

  @override
  Widget build(BuildContext context) {
    final crew = widget.crew;
    final pages = <(List<SimklCrewItem>, List<SimklCrewItem>)>[];
    for (var start = 0; start < crew.length; start += _perPage) {
      final chunk = crew.sublist(start, (start + _perPage).clamp(0, crew.length));
      pages.add(([for (var i = 0; i < chunk.length; i += 2) chunk[i]], [for (var i = 1; i < chunk.length; i += 2) chunk[i]]));
    }
    final rows = crew.length >= _perPage ? _rows : ((crew.length + 1) ~/ 2);
    return SizedBox(
      height: rows * _tile + (rows - 1) * _gap,
      child: PageView.builder(
        controller: _controller,
        padEnds: false,
        itemCount: pages.length,
        itemBuilder: (context, i) => Padding(
          padding: EdgeInsetsDirectional.only(start: simklDetailPadding, end: i == pages.length - 1 ? simklDetailPadding : 0),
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

class _CrewTile extends StatelessWidget {
  final SimklCrewItem item;
  final void Function(SimklCrewItem item) onOpen;

  const _CrewTile({required this.item, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const size = 40.0;
    final avatar = ClipOval(
      child: SizedBox.square(
        dimension: size,
        child: item.pictureUrl == null
            ? const SimklPersonPlaceholder()
            : AppImage(
                url: item.pictureUrl,
                width: size,
                height: size,
                fit: BoxFit.cover,
                alignment: const Alignment(0, -0.5),
                placeholderColor: scheme.surfaceContainerHighest,
                errorWidget: (_) => const SimklPersonPlaceholder(),
              ),
      ),
    );
    return Semantics(
      button: item.id != null,
      label: item.name,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: item.id == null ? null : () => onOpen(item),
          child: Row(
            children: [
              avatar,
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontSize: 12, fontWeight: FontWeight.w500, height: 1.2)),
                    if (item.job.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(item.job,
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
