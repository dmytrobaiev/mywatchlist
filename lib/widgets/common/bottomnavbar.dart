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
import 'package:mywatchlist/widgets/common/framed_avatar.dart';
import 'package:mywatchlist/widgets/home/profile_account_menu.dart';

/// The home shell's bottom bar: five tabs (`Home`, `Search`, `My List`,
/// `Explore`, `Profile`) styled as a Material `shifting` bar without labels
/// (the active tab widens and its icon grows, with a ripple on tap and no
/// colored pill behind the active tab), on MWL's rounded bar.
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

  void _openProfileAccountMenu(BuildContext itemContext) {
    final renderBox = itemContext.findRenderObject() as RenderBox?;
    final size = MediaQuery.sizeOf(context);
    final rect = renderBox != null && renderBox.hasSize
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
    return BlocSelector<AccountBloc, AccountState, ({AccountType type, String? image, String? malName})>(
      bloc: bloc,
      selector: (state) => state is AccountLoaded
          ? (
              type: state.selectedAccountType,
              image: state.profileImageUrl,
              // Frames are worn by MAL accounts only.
              malName: state.selectedAccountType == AccountType.myanimelist
                  ? state.availableAccounts
                      .where((a) => a.typeAcc == AccountType.myanimelist)
                      .map((a) => a.name)
                      .firstOrNull
                  : null,
            )
          : (type: AccountType.none, image: null, malName: null),
      builder: (context, account) {
        if (account.type == AccountType.none) {
          return const LineIcon.user(size: BottomNavBar.iconSize);
        }
        final hasImage = account.image != null && account.image!.isNotEmpty;
        final ring = selected
            ? cs.primary
            : (TrackerInfo.of(account.type)?.color ?? cs.outline);
        const size = 28.0;
        // The header avatar of before: the tracker ring, the MAL avatar frame and the
        // small swap badge that opens the account switcher.
        return SizedBox(
          width: size + 6,
          height: size + 4,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              FramedAvatar(
                username: account.malName,
                size: size,
                child: AvatarWidget(
                  url: hasImage ? account.image : null,
                  isNetworkImage: hasImage,
                  height: size,
                  width: size,
                  borderColor: ring,
                  borderWidth: selected ? 2.0 : 1.5,
                  // A long press opens the account switcher, not the picture preview.
                  onLongPress: () => _openProfileAccountMenu(context),
                ),
                framedChild: AvatarWidget(
                  url: hasImage ? account.image : null,
                  isNetworkImage: hasImage,
                  height: size,
                  width: size,
                  borderWidth: 0,
                  onLongPress: () => _openProfileAccountMenu(context),
                  borderColor: Colors.transparent,
                ),
              ),
              PositionedDirectional(
                end: -3,
                bottom: -3,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _openProfileAccountMenu(context),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: cs.surfaceContainerHighest,
                      shape: BoxShape.circle,
                      border: Border.all(color: cs.surface, width: 1.5),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(1.5),
                      child: Icon(Icons.sync_rounded, size: 10, color: cs.onSurface),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _wrapProfileTab(ColorScheme cs, {required bool selected}) {
    return Builder(
      builder: (itemContext) => Semantics(
        customSemanticsActions: {
          CustomSemanticsAction(label: S.current.Hw_Switch_Account): () =>
              _openProfileAccountMenu(itemContext),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onLongPress: () => _openProfileAccountMenu(itemContext),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: _buildProfileIcon(itemContext, cs, selected),
          ),
        ),
      ),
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
                icon: i == BottomNavBar.profileIndex
                    ? _wrapProfileTab(cs, selected: false)
                    : BottomNavBar.icons[i],
                activeIcon: i == BottomNavBar.profileIndex
                    ? _wrapProfileTab(cs, selected: true)
                    : null,
                label: labels[i],
                tooltip: labels[i],
                // The bar shows through: no colored circle or pill behind the active tab.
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
