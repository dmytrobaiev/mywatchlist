import 'package:mywatchlist/widgets/user/list/cards/entry_parts.dart';
import 'package:mywatchlist/widgets/user/list/list_entry_view.dart';

/// The list cards' actions on Simkl: the "+" of a title off the list goes to [onQuickAdd], which
/// follows Simkl's own "Add to list action" (`simklAddOrEdit`); MyAnimeList's setting is not
/// read. A long press still opens the edit sheet.
class SimklEntryActions extends EntryActions {
  const SimklEntryActions({
    required super.onOpen,
    required super.onEdit,
    super.onQuickAdd,
    required super.onStep,
    required super.canStep,
    required super.busy,
  });

  @override
  void Function(ListEntryView entry)? primaryStatusAction(ListEntryView entry) =>
      entry.status == null && onQuickAdd != null ? onQuickAdd : onEdit;
}
