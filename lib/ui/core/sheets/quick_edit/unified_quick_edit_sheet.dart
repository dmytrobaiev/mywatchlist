import 'package:flutter/material.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/capabilities/tracker_capabilities.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/quick_edit_sheet.dart';

/// Declarative configuration describing what a page wants from Quick Edit.
///
/// Pages pass a [UnifiedQuickEditConfig] instead of re-implementing draggable
/// sheet chrome, keyboard/input locking, or tracker capability branching.
@immutable
class UnifiedQuickEditConfig {
  final AccountType tracker;
  final MediaKind kind;
  final String siteId;
  final String title;
  final int? totalUnits;
  final int? totalVolumes;
  final bool showDelete;
  final bool showPrivateNotes;
  final bool showCrossTrackerSync;

  const UnifiedQuickEditConfig({
    required this.tracker,
    required this.kind,
    required this.siteId,
    required this.title,
    this.totalUnits,
    this.totalVolumes,
    this.showDelete = true,
    this.showPrivateNotes = true,
    this.showCrossTrackerSync = true,
  });

  TrackerCapabilities get capabilities => TrackerCapabilities.of(tracker);

  bool supportsField(EntryField field) =>
      capabilities.capabilityOf(field).isSupported;
}

/// Single reusable modal entry point for Quick Edit across all pages and
/// trackers, delegating sheet physics & active-input gesture locking to
/// [showQuickEditModalSheet].
Future<T?> showUnifiedQuickEditSheet<T>({
  required BuildContext context,
  required QuickEditSheetBuilder builder,
}) {
  return showQuickEditModalSheet<T>(
    context: context,
    builder: builder,
  );
}
