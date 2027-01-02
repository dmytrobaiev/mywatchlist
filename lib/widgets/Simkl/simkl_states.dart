import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/user/base_user.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Simkl/calendar/simkl_calendar.dart' show simklListById;
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/profile/profile_states.dart';

/// Whether the Simkl account is signed in right now.
bool get simklSignedIn => UserSimklV2.instance.status == AuthStatus.AUTHENTICATED;

/// The user's lists of [kinds] only, by Simkl id (empty when signed out); a list that fails is
/// left out. The sections that show one or two catalogues do not pull the others.
Future<Map<int, ListEntryView>> simklListByIdOf(Iterable<SimklKind> kinds) async {
  if (!simklSignedIn) return const {};
  final lists = await Future.wait([for (final k in kinds) simklListById(service: SimklListService.of(k))]);
  return {for (final list in lists) ...list};
}

/// "Sign in with Simkl" (or "Sign in again" after a dead session) for the tabs that need the
/// account. [what] is the sentence saying what the sign-in unlocks.
class SimklSignInPrompt extends StatelessWidget {
  final IconData icon;
  final String what;

  const SimklSignInPrompt({super.key, required this.icon, required this.what});

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final expired = UserSimklV2.instance.needsReLogin;
    return ProfileMessage(
      icon: expired ? Icons.lock_outline_rounded : icon,
      title: expired ? s.Sk_Session_Expired : s.Sk_Sign_In_Title,
      body: expired ? s.Sk_Session_Expired_Hint : what,
      actionLabel: expired ? s.Sk_Sign_In_Again : s.Sk_Sign_In,
      onAction: () => AppRoutes.signInAgain(context, AccountType.simkl),
    );
  }
}

/// What a Simkl cover shows while it loads or when it cannot load: Simkl's logo in a circle,
/// where MyAnimeList's pages show MyAnimeList's.
class SimklCoverLogo extends StatelessWidget {
  final double size;

  const SimklCoverLogo({super.key, this.size = 50});

  static const String asset = 'assets/images/simkl-icon.png';

  @override
  Widget build(BuildContext context) => Center(
        child: ClipOval(
          child: Image.asset(asset, width: size, height: size, fit: BoxFit.cover, cacheWidth: 150),
        ),
      );
}
