import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_routes.dart' show openKitsuCharacter, openKitsuPerson;
import 'package:mywatchlist/services/api/Kitsu/kitsu_profile.dart';
import 'package:mywatchlist/widgets/Kitsu/cards/kitsu_title_card.dart';
import 'package:mywatchlist/widgets/Kitsu/profile/kitsu_profile_states.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

String _kindTitle(S s, KitsuFavouriteKind kind) => switch (kind) {
      KitsuFavouriteKind.anime => s.Prof_Fav_Anime,
      KitsuFavouriteKind.manga => s.Prof_Fav_Manga,
      KitsuFavouriteKind.character => s.Prof_Fav_Characters,
      KitsuFavouriteKind.person => s.Prof_Fav_People,
    };

/// The shared Kitsu title card of a favourite title.
KitsuCardTitle kitsuFavouriteCard(KitsuProfileFavourite f) => KitsuCardTitle(
      id: int.tryParse(f.itemId) ?? 0,
      category: f.kind == KitsuFavouriteKind.manga ? 'manga' : 'anime',
      title: f.name,
      posterUrl: f.imageUrl,
      subtype: f.subtype,
      total: f.total,
    );

/// A favourite opens its Kitsu page: a title the Kitsu title, a character or a person their
/// Kitsu page.
void openKitsuFavourite(BuildContext context, KitsuProfileFavourite f) {
  switch (f.kind) {
    case KitsuFavouriteKind.character:
      openKitsuCharacter(context, f.itemId);
    case KitsuFavouriteKind.person:
      openKitsuPerson(context, f.itemId);
    case KitsuFavouriteKind.anime || KitsuFavouriteKind.manga:
      // The title card opens the title itself.
      break;
  }
}

/// Favourites tab, MAL's: one horizontal shelf per kind (anime, manga, characters, people), in
/// the user's order, all read with the profile (the tab sends nothing). "View all" shows the
/// whole kind and, on the own profile, reorders it.
class KitsuFavouritesSection extends StatefulWidget {
  final KitsuProfile profile;
  final bool isSelf;
  final String storageKey;
  final KitsuProfiles? profiles;

  /// Called after a new order was saved (the profile reads itself again).
  final VoidCallback? onReordered;

  const KitsuFavouritesSection({
    super.key,
    required this.profile,
    required this.isSelf,
    required this.storageKey,
    this.profiles,
    this.onReordered,
  });

  @override
  State<KitsuFavouritesSection> createState() => _KitsuFavouritesSectionState();
}

class _KitsuFavouritesSectionState extends State<KitsuFavouritesSection> with AutomaticKeepAliveClientMixin {
  /// More than this many in a kind: "View all".
  static const int _preview = 12;

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final s = S.of(context);
    final groups = <(KitsuFavouriteKind, List<KitsuProfileFavourite>)>[
      for (final kind in KitsuFavouriteKind.values)
        if (widget.profile.favouritesOf(kind) case final items when items.isNotEmpty) (kind, items),
    ];
    if (groups.isEmpty) {
      return KitsuProfileTabScroll(
        storageKey: widget.storageKey,
        slivers: [kitsuTabFill(KitsuProfileMessage(icon: Icons.favorite_border, title: s.Prof_Fav_Empty))],
      );
    }
    return KitsuProfileTabScroll(
      storageKey: widget.storageKey,
      slivers: [
        SliverList.builder(
          itemCount: groups.length,
          itemBuilder: (context, i) {
            final (kind, items) = groups[i];
            final canReorder = widget.isSelf && items.length > 1;
            return _Shelf(
              title: _kindTitle(s, kind),
              items: items,
              onViewAll: items.length > _preview || canReorder
                  ? () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => KitsuFavouritesPage(
                          title: _kindTitle(s, kind),
                          items: items,
                          canReorder: canReorder,
                          profiles: widget.profiles,
                          onReordered: widget.onReordered,
                        ),
                      ))
                  : null,
              viewAllLabel: canReorder ? s.Alpp_View_Reorder : s.Alpp_View_All,
            );
          },
        ),
      ],
    );
  }
}

/// One kind of favourites: its title and a row of covers (MAL's shelf).
class _Shelf extends StatelessWidget {
  final String title;
  final List<KitsuProfileFavourite> items;
  final VoidCallback? onViewAll;
  final String viewAllLabel;

  static const double _cardWidth = 112;
  static const double _cardHeight = 168;

  const _Shelf({
    required this.title,
    required this.items,
    required this.onViewAll,
    required this.viewAllLabel,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 8, 6),
          child: Row(
            children: [
              Flexible(child: Text(title, style: theme.textTheme.titleMedium)),
              const SizedBox(width: 8),
              Text('${items.length}',
                  style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const Spacer(),
              if (onViewAll != null) TextButton(onPressed: onViewAll, child: Text(viewAllLabel)),
            ],
          ),
        ),
        SizedBox(
          height: items.first.isTitle ? _cardHeight + 4 : _cardHeight + 44,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            itemCount: items.length,
            itemBuilder: (context, i) => SizedBox(
              width: _cardWidth,
              child: KitsuFavouriteTile(key: ValueKey(items[i].id), favourite: items[i], imageHeight: _cardHeight - 8),
            ),
          ),
        ),
      ],
    );
  }
}

/// One favourite: a title as the shared Kitsu title card, a character or a person as a
/// portrait with the name under it.
class KitsuFavouriteTile extends StatelessWidget {
  final KitsuProfileFavourite favourite;
  final double? imageHeight;

  const KitsuFavouriteTile({super.key, required this.favourite, this.imageHeight});

  @override
  Widget build(BuildContext context) {
    final f = favourite;
    if (f.isTitle) return KitsuTitleCard(title: kitsuFavouriteCard(f));
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => openKitsuFavourite(context, f),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (imageHeight != null)
              SizedBox(height: imageHeight, width: double.infinity, child: _Portrait(f))
            else
              Expanded(child: SizedBox(width: double.infinity, child: _Portrait(f))),
            const SizedBox(height: 6),
            Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.labelMedium),
          ],
        ),
      ),
    );
  }
}

class _Portrait extends StatelessWidget {
  final KitsuProfileFavourite favourite;

  const _Portrait(this.favourite);

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AppImage(
      url: favourite.imageUrl,
      borderRadius: BorderRadius.circular(KitsuTitleCard.radius),
      placeholderColor: cs.surfaceContainerHighest,
      errorWidget: (_) => DecoratedBox(
        decoration: BoxDecoration(
            color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(KitsuTitleCard.radius)),
        child: Center(child: Icon(Icons.person_outline_rounded, color: cs.onSurfaceVariant)),
      ),
    );
  }
}

/// Every favourite of one kind, in the user's order. On the own profile "Reorder" turns the
/// grid into a draggable list; Save sends the new ranks to Kitsu (only on that tap, one write
/// per favourite that moved).
class KitsuFavouritesPage extends StatefulWidget {
  final String title;
  final List<KitsuProfileFavourite> items;
  final bool canReorder;
  final KitsuProfiles? profiles;
  final VoidCallback? onReordered;

  const KitsuFavouritesPage({
    super.key,
    required this.title,
    required this.items,
    this.canReorder = false,
    this.profiles,
    this.onReordered,
  });

  @override
  State<KitsuFavouritesPage> createState() => _KitsuFavouritesPageState();
}

class _KitsuFavouritesPageState extends State<KitsuFavouritesPage> {
  late List<KitsuProfileFavourite> _items = List.of(widget.items);
  List<KitsuProfileFavourite> _before = const [];
  bool _reordering = false;
  bool _saving = false;

  KitsuProfiles get _api => widget.profiles ?? KitsuProfiles.instance;

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final saved = await _api.reorderFavourites(_items);
      if (!mounted) return;
      setState(() {
        _items = saved;
        _saving = false;
        _reordering = false;
      });
      widget.onReordered?.call();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(S.current.Kpr_Reorder_Failed)));
    }
  }

  void _cancel() => setState(() {
        _items = List.of(_before);
        _reordering = false;
      });

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          if (_reordering) ...[
            IconButton(tooltip: s.Cancel, icon: const Icon(Icons.close), onPressed: _saving ? null : _cancel),
            IconButton(
                tooltip: s.Alpp_Save_Order, icon: const Icon(Icons.check), onPressed: _saving ? null : _save),
          ] else if (widget.canReorder && _items.length > 1)
            IconButton(
              tooltip: s.Alpp_Reorder,
              icon: const Icon(Icons.swap_vert),
              onPressed: () => setState(() {
                _before = List.of(_items);
                _reordering = true;
              }),
            ),
        ],
      ),
      body: _reordering
          ? ReorderableListView.builder(
              itemCount: _items.length,
              onReorder: (from, to) => setState(() {
                if (to > from) to--;
                _items.insert(to, _items.removeAt(from));
              }),
              itemBuilder: (context, i) {
                final f = _items[i];
                return ListTile(
                  key: ValueKey(f.id),
                  leading: SizedBox(width: 40, height: 56, child: _Portrait(f)),
                  title: Text(f.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                  trailing: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                );
              },
            )
          : GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 130,
                childAspectRatio: 0.58,
                mainAxisSpacing: 6,
                crossAxisSpacing: 0,
              ),
              itemCount: _items.length,
              itemBuilder: (context, i) => KitsuFavouriteTile(key: ValueKey(_items[i].id), favourite: _items[i]),
            ),
    );
  }
}
