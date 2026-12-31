import 'dart:async';

import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType, showToast;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/social/views/mal_web/messages_screen.dart' show openComposeMalMessage;
import 'package:mywatchlist/ui/features/profile/views/user_profile_data.dart';
import 'package:mywatchlist/ui/features/profile/views/user_profile_view.dart' show UserProfileTab;
import 'package:mywatchlist/ui/core/utils/app_routes.dart';
import 'package:mywatchlist/ui/core/utils/web_launcher.dart';
import 'package:mywatchlist/ui/core/widgets/common/app_colors.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_background.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_format.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_header.dart';
import 'package:mywatchlist/ui/features/profile/widgets/profile_states.dart';
import 'package:mywatchlist/ui/features/profile/widgets/report_user.dart';

/// Opens the quick profile sheet of [username] (null = the signed-in user): header, the main
/// numbers, and the actions that make sense for that user (open the full profile, open in
/// the browser, set or remove the profile background for yourself, report for others).
Future<void> showUserPopSheet(BuildContext context, {String? username}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => UserPopSheet(username: username),
  );
}

class UserPopSheet extends StatefulWidget {
  final String? username;

  const UserPopSheet({super.key, this.username});

  @override
  State<UserPopSheet> createState() => _UserPopSheetState();
}

class _UserPopSheetState extends State<UserPopSheet> {
  StreamSubscription<UserProfileData>? _sub;
  UserProfileData? _data;
  Object? _error;
  bool _busy = false;

  bool get _isSelf => widget.username == null;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  /// The official MAL data shows at once; Jikan's part merges when it answers.
  void _listen({bool force = false}) {
    _sub?.cancel();
    _sub = UserProfileRepository.instance.watch(widget.username, forceRefresh: force).listen(
      (data) {
        if (mounted)
          setState(() {
            _data = data;
            _error = null;
          });
      },
      onError: (Object e) {
        if (mounted && _data == null) setState(() => _error = e);
      },
    );
  }

  void _retry() {
    setState(() => _error = null);
    _listen(force: true);
  }

  Future<void> _setBackground(UserProfileData data) async {
    setState(() => _busy = true);
    final ok = await ProfileBackgroundStore.instance.pick(data.username);
    if (!mounted) return;
    setState(() => _busy = false);
    // Cancelling the picker is not an error; the store returns false for it too, so only a
    // saved picture is announced.
    if (ok) showToast(S.current.Prof_Bg_Set_Done);
  }

  Future<void> _removeBackground(UserProfileData data) async {
    final s = S.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(s.Prof_Bg_Remove_Confirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(s.Prof_Cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(s.Prof_Bg_Remove),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    final ok = await ProfileBackgroundStore.instance.remove(data.username);
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(ok ? S.current.Prof_Bg_Removed : S.current.Prof_Bg_Error);
  }

  void _openFull(UserProfileData data) {
    Navigator.of(context).pop();
    AppRoutes.openUserProfile(
      context,
      tracker: AccountType.myanimelist,
      username: _isSelf ? null : data.username,
      tab: _isSelf ? UserProfileTab.stats : UserProfileTab.list,
    );
  }

  /// Writing to a MAL user needs another user than the signed-in one.
  bool _canMessage(UserProfileData data) =>
      !_isSelf &&
      data.username.isNotEmpty &&
      data.username.toLowerCase() != UserProfileRepository.ownUsername?.toLowerCase();

  void _message(UserProfileData data) {
    final navigator = Navigator.of(context);
    final host = navigator.context;
    navigator.pop();
    openComposeMalMessage(host, to: data.username);
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final error = _error;
    if (data != null) return _content(context, data);
    if (error != null) {
      return SizedBox(
        height: 300,
        child: ProfileErrorView(error: error, onRetry: _retry),
      );
    }
    return SizedBox(
      height: 260,
      child: ProfileLoading(label: S.of(context).Prof_Loading),
    );
  }

  Widget _content(BuildContext context, UserProfileData data) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final hasBackground = _isSelf && ProfileBackgroundStore.instance.cached(data.username) != null;

    final tokens = AppColors.of(context);
    final mangaPending = data.manga.isEmpty && data.extras != ProfileExtras.ready;
    final tiles = <(String, String, Color?)>[
      (
        s.Prof_Mean_Score,
        profileMean(data.anime.meanScore),
        (data.anime.meanScore ?? 0) > 0 ? tokens.score.color : null,
      ),
      ('${s.Prof_Anime} · ${s.Prof_Entries_Label}', profileNumber(data.anime.totalEntries), null),
      (
        '${s.Prof_Manga} · ${s.Prof_Entries_Label}',
        mangaPending ? s.Pp_No_Value : profileNumber(data.manga.totalEntries),
        null,
      ),
    ];

    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 168,
            child: ProfileHeader(data: data, isSelf: _isSelf),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                for (var i = 0; i < tiles.length; i++) ...[
                  if (i > 0) const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tiles[i].$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: tiles[i].$3 ?? theme.colorScheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tiles[i].$1,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.icon(
                  // Another user's profile opens on their list (DailyAL's pop-up shows it).
                  onPressed: () => _openFull(data),
                  icon: Icon(_isSelf ? Icons.person_outline : Icons.view_list_rounded),
                  label: Text(s.Prof_Open_Full),
                ),
                if (_canMessage(data)) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => _message(data),
                    icon: const Icon(Icons.mail_outline),
                    label: Text(s.Pm_Message),
                  ),
                ],
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => openLink(context, data.profileUrl),
                  icon: const Icon(Icons.open_in_browser),
                  label: Text(s.Open_In_Browser),
                ),
                if (_isSelf) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => hasBackground ? _removeBackground(data) : _setBackground(data),
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(hasBackground ? Icons.hide_image_outlined : Icons.image_outlined),
                    label: Text(hasBackground ? s.Prof_Bg_Remove : s.Prof_Bg_Set),
                  ),
                ] else if (data.id != 0) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => reportUser(
                      context,
                      userId: data.id,
                      username: data.username,
                      pictureUrl: data.pictureUrl,
                    ),
                    icon: const Icon(Icons.flag_outlined),
                    label: Text(s.Prof_Report_Action),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
