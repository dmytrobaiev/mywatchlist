import 'package:flutter/material.dart';
import 'package:mywatchlist/constants/constants.dart' show AccountType;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_feed_service.dart';
import 'package:mywatchlist/services/api/Kitsu/kitsu_http.dart' show KitsuHttpError, KitsuRateLimited, KitsuSessionExpired;
import 'package:mywatchlist/utils/app_routes.dart';
import 'package:mywatchlist/widgets/Kitsu/media/kitsu_media_format.dart';

/// The writes of the Kitsu community screens: the sign-in guard, error messages, likes, the
/// reply bar and the composer.

/// The message of a failed Kitsu call.
String kitsuErrorText(Object error) {
  final s = S.current;
  if (error is KitsuPostLimit) return s.Kso_Post_Limit(error.retryAfter.inSeconds.clamp(1, 60));
  if (error is KitsuRateLimited) return s.Kso_Rate_Limited(error.retryAfter.inSeconds.clamp(1, 3600));
  if (error is KitsuSessionExpired) return s.Kso_Session_Expired;
  if (error is KitsuHttpError && (error.statusCode == 403 || error.statusCode == 422)) return s.Kso_Refused;
  return s.Kso_Action_Failed;
}

/// Checks a Kitsu account is signed in before a write; otherwise offers to sign in and returns
/// false.
bool requireKitsuSignIn(BuildContext context, KitsuFeedService service) {
  if (service.signedIn) return true;
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(SnackBar(
    content: Text(S.current.Kso_Sign_In_To_Act),
    action: SnackBarAction(
      label: S.current.Kit_Sign_In,
      onPressed: () => AppRoutes.signInAgain(context, AccountType.kitsu),
    ),
  ));
  return false;
}

/// Runs a Kitsu write: refuses without an account, shows the error in a snackbar (with "Sign in
/// again" for a dead session). Returns null on failure.
Future<T?> runKitsuWrite<T>(BuildContext context, KitsuFeedService service, Future<T> Function() write) async {
  if (!requireKitsuSignIn(context, service)) return null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    return await write();
  } catch (e) {
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(SnackBar(
      content: Text(kitsuErrorText(e)),
      action: e is KitsuSessionExpired && context.mounted
          ? SnackBarAction(
              label: S.current.Kit_Sign_In_Again,
              onPressed: () => AppRoutes.signInAgain(context, AccountType.kitsu),
            )
          : null,
    ));
    return null;
  }
}

/// Asks before deleting; true when confirmed.
Future<bool> confirmKitsuDelete(BuildContext context, String title) async {
  final s = S.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      actions: [
        TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: Text(s.Cancel)),
        FilledButton.tonal(onPressed: () => Navigator.of(dialogContext).pop(true), child: Text(s.Delete)),
      ],
    ),
  );
  return ok == true;
}

/// A heart with the like count.
class KitsuLikeButton extends StatelessWidget {
  const KitsuLikeButton({super.key, required this.isLiked, required this.count, required this.onToggle});

  final bool isLiked;
  final int count;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final s = S.of(context);
    final color = isLiked ? scheme.error : scheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: isLiked ? s.Kit_Unlike : s.Kit_Like,
          isSelected: isLiked,
          onPressed: onToggle,
          icon: Icon(Icons.favorite_border, size: 20, color: color),
          selectedIcon: Icon(Icons.favorite, size: 20, color: color),
        ),
        if (count > 0)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: Text(
              KitsuMediaFormat.compact(count),
              semanticsLabel: s.Kc_Like_Count(count),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
            ),
          ),
      ],
    );
  }
}

/// Toggles a like at once on screen, then keeps what Kitsu answers (or rolls back on failure).
/// [likeId] is the current like (null: not liked); [apply] redraws with a like and a count.
Future<void> toggleKitsuLike(
  BuildContext context, {
  required KitsuFeedService service,
  required String? likeId,
  required int count,
  required Future<String> Function() like,
  required Future<void> Function(String likeId) unlike,
  required void Function(String? likeId, int count) apply,
}) async {
  // A like still on its way (no id yet): wait for Kitsu's answer.
  if (likeId == '' || !requireKitsuSignIn(context, service)) return;
  final liked = likeId != null;
  // A placeholder id until Kitsu answers.
  apply(liked ? null : '', (count + (liked ? -1 : 1)).clamp(0, 1 << 31));
  if (liked) {
    final done = await runKitsuWrite(context, service, () async {
      await unlike(likeId);
      return true;
    });
    if (done == null) apply(likeId, count);
  } else {
    final id = await runKitsuWrite(context, service, like);
    apply(id, id == null ? count : count + 1);
  }
}

/// The "write a comment" bar pinned under a page.
class KitsuReplyBar extends StatelessWidget {
  const KitsuReplyBar({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Material(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(24),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  Icon(Icons.mode_comment_outlined, size: 20, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Text(S.of(context).Kso_Write_Comment, style: TextStyle(color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What the composer sends.
typedef KitsuDraft = ({String text, bool spoiler, bool nsfw});

/// Opens the Kitsu composer (post, comment, reply) in a bottom sheet. [flags] shows the Spoiler
/// and NSFW switches (posts). The sheet stays open while [submit] runs and when it fails (the
/// error shows in a snackbar); it closes on success. Returns true when [submit] succeeded.
Future<bool> showKitsuComposer(
  BuildContext context, {
  required KitsuFeedService service,
  required String title,
  required String sendLabel,
  required Future<void> Function(KitsuDraft draft) submit,
  bool flags = false,
  String? hint,
}) async {
  if (!requireKitsuSignIn(context, service)) return false;
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => KitsuComposer(title: title, sendLabel: sendLabel, submit: submit, flags: flags, hint: hint),
  );
  return sent == true;
}

/// The composer of [showKitsuComposer].
class KitsuComposer extends StatefulWidget {
  const KitsuComposer({
    super.key,
    required this.title,
    required this.sendLabel,
    required this.submit,
    this.flags = false,
    this.hint,
  });

  final String title;
  final String sendLabel;
  final Future<void> Function(KitsuDraft draft) submit;
  final bool flags;
  final String? hint;

  @override
  State<KitsuComposer> createState() => _KitsuComposerState();
}

class _KitsuComposerState extends State<KitsuComposer> {
  final TextEditingController _text = TextEditingController();
  bool _spoiler = false;
  bool _nsfw = false;
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await widget.submit((text: text, spoiler: _spoiler, nsfw: _nsfw));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      messenger?.showSnackBar(SnackBar(content: Text(kitsuErrorText(e))));
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final theme = Theme.of(context);
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + insets),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: 120, maxHeight: MediaQuery.sizeOf(context).height * 0.45),
            child: TextField(
              controller: _text,
              autofocus: true,
              minLines: 4,
              maxLines: null,
              keyboardType: TextInputType.multiline,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: widget.hint ?? s.Kso_Composer_Hint,
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              if (widget.flags) ...[
                FilterChip(
                  label: Text(s.Kso_Spoiler),
                  selected: _spoiler,
                  onSelected: (v) => setState(() => _spoiler = v),
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: Text(s.Kc_Nsfw_Badge),
                  selected: _nsfw,
                  onSelected: (v) => setState(() => _nsfw = v),
                ),
              ],
              const Spacer(),
              FilledButton.icon(
                onPressed: _text.text.trim().isEmpty || _sending ? null : _send,
                icon: _sending
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(widget.sendLabel),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
