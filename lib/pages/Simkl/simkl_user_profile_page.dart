import 'package:flutter/material.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/user/user_simkl_v2.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_app_bar.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_profile_view.dart';
import 'package:mywatchlist/widgets/Simkl/simkl_states.dart';

/// The "Profile" tab of the home shell for a Simkl account: the signed-in user's own profile
/// (MAL-like header and tabs from Simkl's data), or a sign-in prompt.
///
/// Simkl shows no other user's profile, so [isSelf] false is not used by the shell.
class SimklUserProfilePage extends StatelessWidget {
  final bool isSelf;

  const SimklUserProfilePage({super.key, required this.isSelf});

  @override
  Widget build(BuildContext context) {
    final user = UserSimklV2.instance;
    return ListenableBuilder(
      listenable: user,
      builder: (context, _) {
        if (!simklSignedIn) {
          // MAL's signed-out profile: the title bar with the settings, then the prompt.
          return Column(
            children: [
              AppBar(
                automaticallyImplyLeading: false,
                title: Text(S.of(context).Prof_Title_Own),
                actions: [
                  IconButton(
                    tooltip: S.of(context).Settings,
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: () => SimklAppBar.openSettings(context),
                  ),
                ],
              ),
              Expanded(
                child: SimklSignInPrompt(
                  icon: Icons.account_circle_outlined,
                  what: S.of(context).Sk_Profile_Sign_In_Hint,
                ),
              ),
            ],
          );
        }
        // Rebuilt from scratch when another Simkl account signs in.
        return SimklProfileView(key: ValueKey(user.username));
      },
    );
  }
}
