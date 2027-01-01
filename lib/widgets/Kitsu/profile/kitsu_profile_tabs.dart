import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';

/// The tabs of a Kitsu profile, MAL's where Kitsu has the same thing: the library (first on
/// another user's profile, as on MAL), Stats, Favourites, History (library updates and the
/// user's feed, with the activity heatmap), Kitsu's Reactions, Posts and Groups, About and Social
/// (MAL's Friends: followers, following, find a user).
enum KitsuProfileTab { lists, stats, favourites, history, reactions, posts, groups, about, social }

/// The tabs of a profile in display order ([isSelf] = the signed-in user's).
List<KitsuProfileTab> kitsuProfileTabsFor({required bool isSelf}) => isSelf
    ? const [
        KitsuProfileTab.stats,
        KitsuProfileTab.lists,
        KitsuProfileTab.favourites,
        KitsuProfileTab.history,
        KitsuProfileTab.reactions,
        KitsuProfileTab.posts,
        KitsuProfileTab.groups,
        KitsuProfileTab.about,
        KitsuProfileTab.social,
      ]
    : KitsuProfileTab.values;

/// Label and icon of a tab (MAL's icons where MAL has the tab).
(String, IconData) kitsuProfileTabLook(KitsuProfileTab tab, S s) => switch (tab) {
      KitsuProfileTab.lists => (s.Alpp_Lists, Icons.view_list_rounded),
      KitsuProfileTab.stats => (s.Prof_Tab_Stats, Icons.stacked_bar_chart_rounded),
      KitsuProfileTab.favourites => (s.Prof_Tab_Favorites, Icons.favorite_rounded),
      KitsuProfileTab.history => (s.Prof_Tab_History, Icons.history_rounded),
      KitsuProfileTab.reactions => (s.Kitsu_Tab_Reactions, Icons.chat_bubble_rounded),
      KitsuProfileTab.posts => (s.Kitsu_Tab_Posts, Icons.article_rounded),
      KitsuProfileTab.groups => (s.Kf_Tab_Groups, Icons.groups_rounded),
      KitsuProfileTab.about => (s.Prof_Tab_About, Icons.info_rounded),
      KitsuProfileTab.social => (s.Alpp_Tab_Social, Icons.people_alt_rounded),
    };

/// MAL's profile tab strip: one icon per tab, the selected one widened into a tonal pill with
/// its label. Driven by [TabController.animation], so a swipe widens and narrows the pills and
/// scrolls the strip frame by frame.
class KitsuProfileTabStrip extends StatefulWidget implements PreferredSizeWidget {
  final TabController controller;
  final List<KitsuProfileTab> tabs;

  const KitsuProfileTabStrip({super.key, required this.controller, required this.tabs});

  static const double height = 48;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  State<KitsuProfileTabStrip> createState() => _KitsuProfileTabStripState();
}

class _KitsuProfileTabStripState extends State<KitsuProfileTabStrip> {
  final GlobalKey _stripKey = GlobalKey();
  final ScrollController _stripScroll = ScrollController();
  late List<GlobalKey> _keys = [for (final _ in widget.tabs) GlobalKey()];
  bool _scrollSyncScheduled = false;
  bool _userScrollingStrip = false;

  Animation<double>? get _animation => widget.controller.animation;

  @override
  void initState() {
    super.initState();
    _animation?.addListener(_onAnimationTick);
    _scheduleScrollSync();
  }

  @override
  void didUpdateWidget(KitsuProfileTabStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.animation?.removeListener(_onAnimationTick);
      _animation?.addListener(_onAnimationTick);
      _scheduleScrollSync();
    }
    if (oldWidget.tabs.length != widget.tabs.length) {
      _keys = [for (final _ in widget.tabs) GlobalKey()];
      _scheduleScrollSync();
    }
  }

  @override
  void dispose() {
    _animation?.removeListener(_onAnimationTick);
    _stripScroll.dispose();
    super.dispose();
  }

  void _onAnimationTick() {
    if (_userScrollingStrip) return;
    _scheduleScrollSync();
  }

  void _scheduleScrollSync() {
    if (_scrollSyncScheduled) return;
    _scrollSyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollSyncScheduled = false;
      _syncScroll();
    });
  }

  double? _tabCenterInScrollSpace(int index, RenderBox stripBox) {
    if (index < 0 || index >= _keys.length) return null;
    final ctx = _keys[index].currentContext;
    if (ctx == null || !ctx.mounted) return null;
    final render = ctx.findRenderObject();
    if (render is! RenderBox || !render.hasSize) return null;
    final topLeft = render.localToGlobal(Offset.zero, ancestor: stripBox);
    return _stripScroll.offset + topLeft.dx + render.size.width / 2;
  }

  void _syncScroll() {
    if (!mounted || !_stripScroll.hasClients || _userScrollingStrip || widget.tabs.isEmpty) return;
    final stripObj = _stripKey.currentContext?.findRenderObject();
    if (stripObj is! RenderBox || !stripObj.hasSize) return;
    final maxIdx = widget.tabs.length - 1;
    final value = (_animation?.value ?? widget.controller.index.toDouble()).clamp(0.0, maxIdx.toDouble());
    final leftIdx = value.floor();
    final rightIdx = value.ceil();
    final frac = value - leftIdx;
    final leftCenter = _tabCenterInScrollSpace(leftIdx, stripObj);
    final rightCenter = _tabCenterInScrollSpace(rightIdx, stripObj);
    if (leftCenter == null && rightCenter == null) return;
    final targetCenter = leftCenter != null && rightCenter != null
        ? leftCenter + (rightCenter - leftCenter) * frac
        : (leftCenter ?? rightCenter!);
    final desired = (targetCenter - stripObj.size.width / 2).clamp(0.0, _stripScroll.position.maxScrollExtent);
    if ((desired - _stripScroll.offset).abs() > 0.5) _stripScroll.jumpTo(desired);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final cs = Theme.of(context).colorScheme;
    final labelStyle = Theme.of(context).textTheme.labelLarge;
    final anim = _animation;
    return SizedBox(
      key: _stripKey,
      height: KitsuProfileTabStrip.height,
      child: NotificationListener<UserScrollNotification>(
        onNotification: (n) {
          _userScrollingStrip = n.direction.index != 0;
          return false;
        },
        child: SingleChildScrollView(
          controller: _stripScroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: AnimatedBuilder(
            animation: anim ?? widget.controller,
            builder: (context, _) {
              final value = anim?.value ?? widget.controller.index.toDouble();
              return Row(
                children: [
                  for (final (i, tab) in widget.tabs.indexed)
                    Padding(
                      key: _keys[i],
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: _StripButton(
                        icon: kitsuProfileTabLook(tab, s).$2,
                        label: kitsuProfileTabLook(tab, s).$1,
                        progress: (1.0 - (value - i).abs()).clamp(0.0, 1.0),
                        colors: cs,
                        labelStyle: labelStyle,
                        onTap: () {
                          _userScrollingStrip = false;
                          widget.controller.animateTo(i);
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StripButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final double progress;
  final ColorScheme colors;
  final TextStyle? labelStyle;
  final VoidCallback onTap;

  const _StripButton({
    required this.icon,
    required this.label,
    required this.progress,
    required this.colors,
    required this.labelStyle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final t = progress.clamp(0.0, 1.0);
    final selected = t >= 0.5;
    final foreground = Color.lerp(colors.onSurfaceVariant, colors.onSecondaryContainer, t)!;
    final background = Color.lerp(Colors.transparent, colors.secondaryContainer, t)!;
    final horizPad = 10.0 + 4.0 * t;
    const radius = BorderRadius.all(Radius.circular(18));
    return Semantics(
      selected: selected,
      button: true,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: Material(
          color: background,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: horizPad, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 20, color: foreground),
                  if (t > 0.001)
                    ClipRect(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: t,
                        child: Opacity(
                          opacity: t,
                          child: Padding(
                            padding: const EdgeInsetsDirectional.only(start: 8),
                            child: Text(
                              label,
                              maxLines: 1,
                              softWrap: false,
                              style: labelStyle?.copyWith(color: foreground),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
