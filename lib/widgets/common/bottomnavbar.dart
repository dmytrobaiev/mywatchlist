import 'dart:async' show unawaited;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:line_icons/line_icon.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/accounts/account_bloc.dart';
import 'package:mywatchlist/user/trackers/models/tracker_model.dart';
import 'package:mywatchlist/widgets/common/avatar_widget.dart';
import 'package:mywatchlist/widgets/common/nav_indicator.dart';
import 'package:mywatchlist/widgets/home/profile_account_menu.dart';

/// The home shell's bottom bar: five tabs (`Home`, `Search`, `My List`,
/// `Explore`, `Profile`), with the active tab in a rounded accent-tinted pill.
///
/// The right-most `Profile` tab shows the signed-in user's circular avatar
/// (falling back to [LineIcon.user] when signed out) and opens the anchored
/// account switcher context menu ([showProfileAccountMenu]) on long press.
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

  /// Tab icons, in `HomeTab` order (home, search, list, explore, profile).
  static const List<Widget> icons = [
    LineIcon.home(size: iconSize),
    LineIcon.search(size: iconSize),
    LineIcon.list(size: iconSize),
    LineIcon.globe(size: iconSize),
    LineIcon.user(size: iconSize),
  ];

  static const int profileIndex = 4;
  static const double iconSize = 24.0;

  /// The active tab's pill: the accent at 12 % over the bar, so the accent icon on it keeps
  /// 3:1 even for vivid accents (a `secondaryContainer` pill did not for red or pink).
  static Color pillColor(ColorScheme cs) =>
      Color.alphaBlend(cs.primary.withValues(alpha: 0.12), cs.surfaceContainer);

  /// Accessible names of the tabs, in the same order.
  static List<String> labels() => [
        S.current.Hw_Tab_Home,
        S.current.Hw_Search,
        S.current.Hw_Tab_List,
        S.current.Hw_Tab_Explore,
        S.current.Hw_Tab_Profile,
      ];

  @override
  State<BottomNavBar> createState() => _BottomNavBarState();
}

class _BottomNavBarState extends State<BottomNavBar> {
  late int pageIndex = widget.startIndex ?? 0;
  final GlobalKey _profileTabKey = GlobalKey();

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

  void _openProfileAccountMenu() {
    final renderBox = _profileTabKey.currentContext?.findRenderObject() as RenderBox?;
    final size = MediaQuery.sizeOf(context);
    final rect = renderBox != null
        ? renderBox.localToGlobal(Offset.zero) & renderBox.size
        : Rect.fromLTWH(size.width - 72, size.height - 64, 64, 56);
    unawaited(showProfileAccountMenu(context, anchorRect: rect));
  }

  Widget _buildProfileIcon(BuildContext context, ColorScheme cs, bool selected) {
    AccountBloc? bloc;
    try {
      bloc = context.read<AccountBloc>();
    } catch (_) {
      bloc = null;
    }
    if (bloc == null) {
      return const LineIcon.user(size: BottomNavBar.iconSize);
    }
    return BlocSelector<AccountBloc, AccountState, ({AccountType type, String? image})>(
      bloc: bloc,
      selector: (state) => state is AccountLoaded
          ? (type: state.selectedAccountType, image: state.profileImageUrl)
          : (type: AccountType.none, image: null),
      builder: (context, account) {
        final hasImage = account.image != null && account.image!.isNotEmpty;
        if (!hasImage) {
          return const LineIcon.user(size: BottomNavBar.iconSize);
        }
        final ring = selected
            ? cs.primary
            : (TrackerInfo.of(account.type)?.color ?? cs.outline);
        return AvatarWidget(
          url: account.image,
          isNetworkImage: true,
          height: 26,
          width: 26,
          borderColor: ring,
          borderWidth: selected ? 2.0 : 1.5,
        );
      },
    );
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
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: List.generate(BottomNavBar.icons.length, (index) {
              final selected = pageIndex == index;
              final isProfile = index == BottomNavBar.profileIndex;
              return Expanded(
                key: isProfile ? _profileTabKey : null,
                child: Tooltip(
                  message: labels[index],
                  child: Semantics(
                    selected: selected,
                    button: true,
                    label: labels[index],
                    excludeSemantics: true,
                    customSemanticsActions: isProfile
                        ? {
                            CustomSemanticsAction(label: S.current.Hw_Switch_Account):
                                _openProfileAccountMenu,
                          }
                        : null,
                    child: NavItemContainer(
                      isSelected: selected,
                      activeColor: cs.primary,
                      pillColor: BottomNavBar.pillColor(cs),
                      onTap: () => _onPageChange(index),
                      onLongPress: isProfile ? _openProfileAccountMenu : null,
                      child: AnimatedScale(
                        scale: selected ? 1.1 : 1.0,
                        duration: const Duration(milliseconds: 200),
                        curve: const Cubic(0.23, 1, 0.32, 1),
                        child: IconTheme(
                          data: IconThemeData(
                            color: selected ? cs.primary : cs.onSurfaceVariant,
                            size: BottomNavBar.iconSize,
                          ),
                          child: isProfile
                              ? _buildProfileIcon(context, cs, selected)
                              : BottomNavBar.icons[index],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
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
