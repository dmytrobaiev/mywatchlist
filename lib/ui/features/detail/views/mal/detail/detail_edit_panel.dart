import 'package:flutter/material.dart';
import 'package:mywatchlist/data/services/user/accounts/active_tracker_session.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/ui/features/detail/views/mal/detail/detail_data.dart';
import 'package:mywatchlist/data/services/api/MAL/models/my_anime_list_status.dart'
    as mal_status;
import 'package:mywatchlist/data/services/api/MAL/models/my_manga_list_status.dart'
    as mal_manga_status;
import 'package:mywatchlist/ui/features/library/widgets/contenteditwidget.dart';
import 'package:mywatchlist/ui/features/library/widgets/cross_tracker_widget.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart' show EditableContent;
import 'package:mywatchlist/ui/features/library/widgets/edit/quick_edit_sheet.dart';

/// MAL list status the user just saved, so the cross-tracker panel follows
/// an edit at once (before the details reload).
@immutable
class LiveListStatus {
  final String? status;
  final int? score;
  final int? progress;

  const LiveListStatus({this.status, this.score, this.progress});

  /// From the object `ContentEditWidget.onListStatusChange` reports.
  static LiveListStatus? from(dynamic status) {
    if (status is mal_status.MyAnimeListStatus) {
      return LiveListStatus(
        status: status.status,
        score: status.score,
        progress: status.numEpisodesWatched,
      );
    }
    if (status is mal_manga_status.MyMangaListStatus) {
      return LiveListStatus(
        status: status.status,
        score: status.score,
        progress: status.numChaptersRead,
      );
    }
    return null;
  }
}

/// Floating edit panel above the FAB: the list editor, then the
/// cross-tracker sync when other trackers are signed in.
class DetailEditPanel extends StatelessWidget {
  final DetailData data;
  final bool showCrossTracker;
  final LiveListStatus? live;
  final ValueChanged<bool> onUpdate;
  final ValueChanged<LiveListStatus> onLiveStatus;
  final VoidCallback? onSaveRollback;
  final void Function(Future<void> commit)? onOptimisticDelete;
  final VoidCallback? onDeleteRollback;
  final VoidCallback onDelete;
  final bool deletedOptimistically;

  /// Closes the panel (a swipe down on the editor's handle).
  final VoidCallback? onClose;

  /// Optional [DraggableScrollableSheet] controller + header drag callbacks
  /// passed from [showQuickEditModalSheet].
  final ScrollController? scrollController;
  final QuickEditSheetControls? sheetControls;

  const DetailEditPanel({
    super.key,
    required this.data,
    required this.showCrossTracker,
    required this.live,
    required this.onUpdate,
    required this.onLiveStatus,
    this.onSaveRollback,
    this.onOptimisticDelete,
    this.onDeleteRollback,
    required this.onDelete,
    this.deletedOptimistically = false,
    this.onClose,
    this.scrollController,
    this.sheetControls,
  });

  @override
  Widget build(BuildContext context) {
    final content = data.content;
    final saved = deletedOptimistically ? null : content?.myListStatus;
    final isMalMain =
        ActiveTrackerSession.current.active == AccountType.myanimelist;
    final initialJson = isMalMain ? content?.toJson() : null;
    if (deletedOptimistically && initialJson != null) {
      initialJson.remove('my_list_status');
    }
    final editor = ContentEditWidget(
      id: data.id,
      contentDetailed: content,
      category: data.category,
      onUpdate: onUpdate,
      onListStatusChange: (status) {
        final value = LiveListStatus.from(status);
        if (value != null) onLiveStatus(value);
      },
      onSaveRollback: onSaveRollback,
      onOptimisticDelete: onOptimisticDelete,
      onDeleteRollback: onDeleteRollback,
      onDelete: onDelete,
      onDismiss: onClose,
      scrollController: scrollController,
      sheetControls: sheetControls,
      // The page already holds the whole list entry: no wait when opening.
      initial: initialJson == null
          ? null
          : EditableContent.fromMalJson(initialJson, isAnime: data.isAnime),
    );
    if (scrollController != null) {
      return Column(
        children: [
          Expanded(child: editor),
          if (showCrossTracker)
            CrossTrackerWidget(
              malId: data.id,
              title: content?.title ?? '',
              category: data.category,
              malStatus: live?.status ?? saved?.status,
              malScore: live?.score ?? saved?.score,
              malProgress: live?.progress ??
                  (data.isAnime ? saved?.numEpisodesWatched : null),
            ),
        ],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (constraints.hasBoundedHeight) Flexible(child: editor) else editor,
          if (showCrossTracker)
            CrossTrackerWidget(
              malId: data.id,
              title: content?.title ?? '',
              category: data.category,
              malStatus: live?.status ?? saved?.status,
              malScore: live?.score ?? saved?.score,
              // The MAL manga list status has no parsed chapter count yet.
              malProgress: live?.progress ??
                  (data.isAnime ? saved?.numEpisodesWatched : null),
            ),
        ],
      ),
    );
  }
}
