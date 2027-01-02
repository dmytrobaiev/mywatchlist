import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mywatchlist/constants/constants.dart' show showToast;
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_client.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_kind.dart';
import 'package:mywatchlist/services/api/SimKl/simkl_list_service.dart';
import 'package:mywatchlist/user/Simkl/simkl_quick_add.dart';
import 'package:mywatchlist/widgets/Simkl/edit/simkl_editor.dart';
import 'package:mywatchlist/widgets/user/edit/quick_edit_sheet.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';
import 'package:mywatchlist/widgets/user/list/user_list_adapter.dart';

export 'package:mywatchlist/widgets/Simkl/edit/simkl_editor.dart' show simklAddStatusFor, simklStatusesFor;

/// Opens the Simkl edit sheet of [entry] (status, episodes watched, score, remove) in the same
/// draggable Quick Edit sheet as MyAnimeList, and reports what was saved. An entry without a
/// status is created on Add. The entry's category picks the list (shows, anime or movies); a
/// movie has no episodes and only Plan to watch, Completed and Dropped.
Future<ListEditResult> showSimklEditSheet(
  BuildContext context,
  ListEntryView entry, {
  SimklListService? service,
}) async {
  final lists = service ?? SimklListService.of(SimklKind.ofCategory(entry.category));
  // A save that failed halfway already changed Simkl: a swipe away still reports it.
  ListEntryView? confirmed;
  final result = await showQuickEditModalSheet<ListEditResult>(
    context: context,
    builder: (_, scrollController, controls) => SimklEditor(
      entry: entry,
      service: lists,
      scrollController: scrollController,
      controls: controls,
      onConfirmed: (saved) => confirmed = saved,
    ),
  );
  if (result != null) return result;
  final saved = confirmed;
  return saved == null ? const ListEditUnchanged() : ListEditUpdated(saved);
}

final Set<String> _adding = {};

/// The "+" of a Simkl title: a title on the list opens the edit sheet; a title off the list is
/// added at once with the status for added titles, or opens the sheet, as the Simkl setting
/// [SimklQuickAdd] says. A failed add says so and changes nothing.
Future<ListEditResult> simklAddOrEdit(
  BuildContext context,
  ListEntryView entry, {
  SimklListService? service,
}) async {
  final lists = service ?? SimklListService.of(SimklKind.ofCategory(entry.category));
  if (entry.status != null) return showSimklEditSheet(context, entry, service: lists);
  final action = await SimklQuickAdd.load();
  if (!context.mounted) return const ListEditUnchanged();
  if (action == SimklQuickAddAction.openSheet) return showSimklEditSheet(context, entry, service: lists);

  final key = '${entry.category}:${entry.id}';
  if (!_adding.add(key)) return const ListEditUnchanged();
  final messenger = ScaffoldMessenger.maybeOf(context);
  HapticFeedback.lightImpact();
  try {
    final saved = await lists.save(entry, status: simklAddStatusFor(entry));
    return ListEditUpdated(saved);
  } catch (e) {
    final message = e is SimklSessionExpired ? S.current.Sk_Session_Expired : S.current.Sk_Edit_Failed;
    if (messenger != null && messenger.mounted) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    } else {
      showToast(message).ignore();
    }
    return const ListEditUnchanged();
  } finally {
    _adding.remove(key);
  }
}
