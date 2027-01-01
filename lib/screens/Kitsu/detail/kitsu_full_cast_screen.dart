import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_format.dart';
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_sections.dart' show kitsuDetailPadding;
import 'package:mywatchlist/screens/Kitsu/detail/kitsu_detail_widgets.dart';
import 'package:mywatchlist/screens/Kitsu/detail/sections/kitsu_people_sections.dart' show KitsuStaffTile;
import 'package:mywatchlist/screens/Kitsu/person/kitsu_person_routes.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_graphql.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';
import 'package:mywatchlist/widgets/common/app_image.dart';

/// The whole cast of a Kitsu title (MAL's characters and staff page): a Characters tab with
/// every voice actor of each character and their language (the title page's rows show only
/// the Japanese one), and a Staff tab. Each list is read page by page as it scrolls; the Staff
/// tab starts with the page the title page holds.
class KitsuFullCastScreen extends StatelessWidget {
  final String title;
  final int initialTab;
  final Future<KitsuConnection<KitsuCharacterRole>> Function(KitsuPageArgs page) characters;
  final Future<KitsuConnection<KitsuStaffMember>> Function(KitsuPageArgs page) staff;
  final KitsuConnection<KitsuStaffMember>? firstStaff;
  final bool hasCharacters;
  final bool hasStaff;

  const KitsuFullCastScreen({
    super.key,
    required this.title,
    required this.characters,
    required this.staff,
    this.firstStaff,
    this.initialTab = 0,
    this.hasCharacters = true,
    this.hasStaff = true,
  });

  @override
  Widget build(BuildContext context) {
    final s = S.current;
    final tabs = <(String, Widget)>[
      if (hasCharacters)
        (
          s.Dh_Tab_Characters,
          KitsuPagedList<KitsuCharacterRole>(
            load: characters,
            itemBuilder: (context, c) => KitsuCastRow(role: c),
          ),
        ),
      if (hasStaff)
        (
          s.Dh_Tab_Staff,
          KitsuPagedList<KitsuStaffMember>(
            first: firstStaff,
            load: staff,
            itemBuilder: (context, m) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding, vertical: 6),
              child: SizedBox(height: 48, child: KitsuStaffTile(member: m, size: 46)),
            ),
          ),
        ),
    ];
    return DefaultTabController(
      length: tabs.length,
      initialIndex: initialTab.clamp(0, tabs.length - 1),
      child: Scaffold(
        appBar: AppBar(
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          bottom: tabs.length > 1 ? TabBar(tabs: [for (final (label, _) in tabs) Tab(text: label)]) : null,
        ),
        body: TabBarView(children: [for (final (_, body) in tabs) body]),
      ),
    );
  }
}

/// One character of the full cast: portrait, name and role, then each voice actor with their
/// language. A tap opens the character or the actor.
class KitsuCastRow extends StatelessWidget {
  final KitsuCharacterRole role;

  const KitsuCastRow({super.key, required this.role});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kitsuDetailPadding, vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => openKitsuCharacter(context, role.characterId),
            child: AppImage(
              url: role.image?.url,
              width: 64,
              height: 86,
              borderRadius: BorderRadius.circular(8),
              placeholderColor: scheme.surfaceContainerHighest,
              person: true,
              semanticLabel: role.name,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () => openKitsuCharacter(context, role.characterId),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(role.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                      Text(KitsuMediaFormat.role(role.role),
                          style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                for (final va in role.voices)
                  InkWell(
                    onTap: () => openKitsuPerson(context, va.id),
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(children: [
                        ClipOval(
                          child: AppImage(
                            url: va.image?.url,
                            width: 36,
                            height: 36,
                            placeholderColor: scheme.surfaceContainerHighest,
                            person: true,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(va.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
                        ),
                        const SizedBox(width: 8),
                        Text(KitsuDetailFormat.language(va.locale),
                            style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSurfaceVariant)),
                      ]),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A list of one connection of a title read page by page as it scrolls, [first] shown at once
/// when the page already holds it.
class KitsuPagedList<T> extends StatefulWidget {
  final KitsuConnection<T>? first;
  final Future<KitsuConnection<T>> Function(KitsuPageArgs page) load;
  final Widget Function(BuildContext context, T item) itemBuilder;

  const KitsuPagedList({super.key, this.first, required this.load, required this.itemBuilder});

  @override
  State<KitsuPagedList<T>> createState() => _KitsuPagedListState<T>();
}

class _KitsuPagedListState<T> extends State<KitsuPagedList<T>> with AutomaticKeepAliveClientMixin {
  final ScrollController _scroll = ScrollController();
  late final List<T> _items = [...?widget.first?.nodes];
  late KitsuPageArgs? _next = widget.first == null ? const KitsuPageArgs() : widget.first!.nextPage();
  bool _loading = false;
  bool _failed = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!mounted || _next == null || _loading || _failed) return;
    if (!_scroll.hasClients || _scroll.position.pixels >= _scroll.position.maxScrollExtent - 600) _more();
  }

  Future<void> _more() async {
    final page = _next;
    if (page == null || _loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final result = await widget.load(page);
      if (!mounted) return;
      setState(() {
        _items.addAll(result.nodes);
        _next = result.nodes.isEmpty ? null : result.nextPage();
        _loading = false;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _onScroll());
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final footer = _failed || _loading || _next != null;
    if (_items.isEmpty && !footer) return KitsuDetailMessage(S.current.Rg_Nothing_Here);
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _items.length + (footer ? 1 : 0),
      itemBuilder: (context, i) {
        if (i < _items.length) return widget.itemBuilder(context, _items[i]);
        if (_failed) {
          return KitsuDetailMessage(S.current.Kmp_List_Load_Error, onRetry: _more, retryLabel: S.current.Kr_Retry);
        }
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Center(child: CircularProgressIndicator.adaptive()),
        );
      },
    );
  }
}

/// Every item of one section of a Kitsu title (episodes, chapters, reactions), read page by
/// page as the user scrolls; [first] is the page the title page holds, so it opens filled.
class KitsuPagedListScreen<T> extends StatelessWidget {
  final String title;
  final KitsuConnection<T>? first;
  final Future<KitsuConnection<T>> Function(KitsuPageArgs page) load;
  final Widget Function(BuildContext context, T item) itemBuilder;

  const KitsuPagedListScreen({
    super.key,
    required this.title,
    required this.load,
    required this.itemBuilder,
    this.first,
  });

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: KitsuPagedList<T>(first: first, load: load, itemBuilder: itemBuilder),
      );
}
