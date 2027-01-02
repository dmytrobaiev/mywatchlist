import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Simkl/person/simkl_person_routes.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_client.dart';
import 'package:mywatchlist/services/api/SimKl/tmdb/simkl_tmdb_lookup.dart';
import 'package:mywatchlist/widgets/Simkl/person/simkl_person_widgets.dart';
import 'package:mywatchlist/widgets/loading/shimmercolor.dart';

/// Full cast and crew of a TMDB movie (`credits`) or show (`aggregate_credits`), laid out like
/// the MAL "Characters & staff" page: Cast / Crew chips, each actor's portrait, name, the
/// characters and the episode count; the crew grouped by department. A person opens the Simkl
/// person page.
class SimklFullCastScreen extends StatefulWidget {
  final int tmdbId;
  final bool isTv;
  final String? title;
  final int initialTab;
  final SimklTmdbClient? client;
  final SimklTmdbLookup? lookup;

  const SimklFullCastScreen({
    super.key,
    required this.tmdbId,
    required this.isTv,
    this.title,
    this.initialTab = 0,
    this.client,
    this.lookup,
  });

  @override
  State<SimklFullCastScreen> createState() => _SimklFullCastScreenState();
}

class _SimklFullCastScreenState extends State<SimklFullCastScreen> {
  SimklTmdbCredits? _credits;
  bool _loading = true;
  bool _failed = false;
  late int _tab = widget.initialTab;

  SimklTmdbClient get _client => widget.client ?? SimklTmdbClient.instance;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final credits = await _client.credits(widget.tmdbId, isTv: widget.isTv);
    if (!mounted) return;
    setState(() {
      _credits = credits;
      _failed = credits == null;
      _loading = false;
    });
  }

  void _openPerson(int id, String name) =>
      openSimklPerson(context, id, name: name, client: widget.client, lookup: widget.lookup);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(S.current.Skpe_Cast_Crew)),
      body: _body(),
    );
  }

  Widget _body() {
    if (_loading) return const _CastSkeleton();
    final credits = _credits;
    if (_failed || credits == null) return SimklPersonMessage.error(height: 300, onRetry: _load);
    if (credits.isEmpty) {
      return SimklPersonMessage(icon: Icons.groups_outlined, message: S.current.Skpe_Nothing, height: 300);
    }
    final hasCrew = credits.crew.isNotEmpty;
    final tab = hasCrew && credits.cast.isNotEmpty ? _tab : (credits.cast.isEmpty ? 1 : 0);
    final crew = credits.crewByDepartment;
    return CustomScrollView(
      slivers: [
        if (hasCrew && credits.cast.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  _chip(S.current.Skpe_Cast, credits.cast.length, 0, tab),
                  const SizedBox(width: 8),
                  _chip(S.current.Skpe_Crew, credits.crew.length, 1, tab),
                ],
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 10)),
        if (tab == 0)
          SliverList.builder(
            itemCount: credits.cast.length,
            itemBuilder: (_, i) => _castTile(credits.cast[i]),
          )
        else
          for (final entry in crew.entries) ...[
            SliverToBoxAdapter(
              child: SimklSectionHeader(
                title: simklDepartmentLabel(entry.key),
                count: entry.value.length,
                padding: const EdgeInsets.fromLTRB(12, 16, 12, 4),
              ),
            ),
            SliverList.builder(
              itemCount: entry.value.length,
              itemBuilder: (_, i) => _crewTile(entry.value[i]),
            ),
          ],
        const SliverToBoxAdapter(child: SizedBox(height: 30)),
      ],
    );
  }

  Widget _chip(String label, int count, int index, int current) {
    final scheme = Theme.of(context).colorScheme;
    final selected = current == index;
    return FilterChip(
      selected: selected,
      label: Text('$label  $count'),
      onSelected: (_) {
        if (_tab != index) setState(() => _tab = index);
      },
      showCheckmark: false,
      selectedColor: scheme.primaryContainer,
      labelStyle: TextStyle(
        fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
        color: selected ? scheme.onPrimaryContainer : scheme.onSurface,
      ),
    );
  }

  Widget _row({
    required int id,
    required String name,
    required String? picture,
    required List<String> lines,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => _openPerson(id, name),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SimklCastPicture(url: picture, semanticLabel: name),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(name, style: const TextStyle(fontSize: 14), maxLines: 2, overflow: TextOverflow.ellipsis),
                  for (final line in lines)
                    if (line.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        line,
                        style: TextStyle(fontSize: 11, color: scheme.onSurface.withValues(alpha: 0.8)),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _castTile(SimklTmdbCastMember c) => _row(
        id: c.id,
        name: c.name,
        picture: c.profileUrl,
        lines: [
          c.character,
          if (widget.isTv && (c.episodeCount ?? 0) > 0) S.current.Skpe_Episodes(c.episodeCount!),
        ],
      );

  Widget _crewTile(SimklTmdbCrewMember c) => _row(
        id: c.id,
        name: c.name,
        picture: c.profileUrl,
        lines: [
          c.jobLine,
          if (widget.isTv && (c.episodeCount ?? 0) > 0) S.current.Skpe_Episodes(c.episodeCount!),
        ],
      );
}

/// Loading rows of the cast list (the MAL cast page's).
class _CastSkeleton extends StatelessWidget {
  const _CastSkeleton();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface;
    Widget box(double w, double h, double r) => ShimmerColor(
          Container(width: w, height: h, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(r))),
        );
    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      itemCount: 8,
      itemBuilder: (_, __) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            box(60, 80, 8),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [box(120, 14, 4), const SizedBox(height: 10), box(80, 12, 4)],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
