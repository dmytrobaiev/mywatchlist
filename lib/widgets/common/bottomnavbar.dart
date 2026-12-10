import 'package:flutter/material.dart';
import 'package:line_icons/line_icon.dart';
import 'package:mywatchlist/generated/l10n.dart';

/// The home shell's bottom bar: five tabs with line icons. The tap effect is DailyAL's: a
/// Material `shifting` bar without labels (the active tab widens and its icon grows, a ripple
/// on tap, the other icons dimmed), on MWL's rounded bar with the accent for the active tab.
class BottomNavBar extends StatefulWidget {
  final int? startIndex;
  final ValueChanged<int>? onChanged;
  final bool forceBackground;

  const BottomNavBar({
    super.key,
    this.onChanged,
    this.startIndex = 0,
    this.forceBackground = false,
  });

  /// Tab icons, in `HomeTab` order (home, forum, list, profile, explore).
  static const List<Widget> icons = [
    LineIcon.home(size: iconSize),
    LineIcon.comments(size: iconSize),
    LineIcon.list(size: iconSize),
    LineIcon.user(size: iconSize),
    LineIcon.globe(size: iconSize),
  ];

  static const double iconSize = 24.0;

  /// Accessible names of the tabs, in the same order.
  static List<String> labels() => [
        S.current.Hw_Tab_Home,
        S.current.Hw_Tab_Forum,
        S.current.Hw_Tab_List,
        S.current.Hw_Tab_Profile,
        S.current.Hw_Tab_Explore,
      ];

  @override
  State<BottomNavBar> createState() => _BottomNavBarState();
}

class _BottomNavBarState extends State<BottomNavBar> {
  late int pageIndex = widget.startIndex ?? 0;

  /// The shell can change tab from code (Back to home, a notification, the startup page):
  /// follow [BottomNavBar.startIndex] when it changes.
  @override
  void didUpdateWidget(covariant BottomNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final index = widget.startIndex;
    if (index != null && index != oldWidget.startIndex && index != pageIndex) {
      pageIndex = index;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final labels = BottomNavBar.labels();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: cs.surfaceContainer,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: ClipRRect(
        // The tap ripple stays inside the rounded corners.
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        child: BottomNavigationBar(
          type: BottomNavigationBarType.shifting,
          currentIndex: pageIndex,
          onTap: _onPageChange,
          enableFeedback: true,
          elevation: 0,
          iconSize: BottomNavBar.iconSize,
          showSelectedLabels: false,
          showUnselectedLabels: false,
          selectedItemColor: cs.primary,
          unselectedItemColor: cs.onSurfaceVariant,
          items: [
            for (var i = 0; i < BottomNavBar.icons.length; i++)
              BottomNavigationBarItem(
                icon: BottomNavBar.icons[i],
                label: labels[i],
                tooltip: labels[i],
                // The bar shows through: no colored circle behind the active tab.
                backgroundColor: Colors.transparent,
              ),
          ],
        ),
      ),
    );
  }

  void _onPageChange(int index) {
    if (pageIndex == index) return;
    setState(() => pageIndex = index);
    widget.onChanged?.call(index);
  }
}
