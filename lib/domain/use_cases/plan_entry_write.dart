import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/models/constants.dart' show AccountType;
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/capabilities/tracker_capabilities.dart';
import 'package:mywatchlist/domain/identity/work_identity.dart';

/// Explains why a field was transformed or dropped when planning a write.
@immutable
class CapabilityNotice {
  final EntryField? field;
  final FieldSupportKind kind;
  final String message;

  const CapabilityNotice({
    this.field,
    required this.kind,
    required this.message,
  });

  @override
  bool operator ==(Object other) =>
      other is CapabilityNotice &&
      other.field == field &&
      other.kind == kind &&
      other.message == message;

  @override
  int get hashCode => Object.hash(field, kind, message);
}

/// Output of [PlanEntryWrite]: an adapted [EntryPatch] guaranteed to respect
/// [target]'s capabilities, plus explicit transform and skip notices for UI.
@immutable
class PlannedWrite {
  final AccountType target;
  final MediaKind kind;
  final EntryPatch adaptedPatch;
  final List<CapabilityNotice> transforms;
  final List<CapabilityNotice> skipped;

  const PlannedWrite({
    required this.target,
    required this.kind,
    required this.adaptedPatch,
    this.transforms = const <CapabilityNotice>[],
    this.skipped = const <CapabilityNotice>[],
  });

  /// True when at least one field survives adaptation and can be sent.
  bool get hasWritableChanges => adaptedPatch.isNotEmpty;

  /// True when the write can proceed to the target tracker.
  bool get canExecute => hasWritableChanges;
}

/// Pure Domain Use Case that validates and adapts an [EntryPatch] against a
/// target tracker's [TrackerCapabilities] before queuing or executing a write.
class PlanEntryWrite {
  const PlanEntryWrite();

  PlannedWrite call({
    required AccountType target,
    required MediaKind kind,
    required EntryPatch patch,
  }) {
    final caps = TrackerCapabilities.of(target);
    if (!caps.supportsKind(kind)) {
      return PlannedWrite(
        target: target,
        kind: kind,
        adaptedPatch: EntryPatch.empty,
        skipped: <CapabilityNotice>[
          CapabilityNotice(
            kind: FieldSupportKind.unsupported,
            message: '${target.name} does not support ${kind.name}',
          ),
        ],
      );
    }

    final transforms = <CapabilityNotice>[];
    final skipped = <CapabilityNotice>[];
    final keptCleared = <EntryField>{};

    bool acceptField(EntryField field, {bool kindAllowed = true}) {
      if (!kindAllowed) {
        skipped.add(CapabilityNotice(
          field: field,
          kind: FieldSupportKind.unsupported,
          message: '${field.name} applies to manga only',
        ));
        return false;
      }
      final cap = caps.capabilityOf(field);
      if (!cap.isSupported) {
        skipped.add(CapabilityNotice(
          field: field,
          kind: FieldSupportKind.unsupported,
          message: cap.reason ?? '${field.name} is not supported on ${target.name}',
        ));
        return false;
      }
      if (patch.clearedFields.contains(field)) {
        keptCleared.add(field);
      }
      return true;
    }

    String? status;
    if (patch.status != null || patch.clearedFields.contains(EntryField.status)) {
      if (acceptField(EntryField.status)) {
        status = patch.status;
      }
    }

    double? score;
    if (patch.score != null || patch.clearedFields.contains(EntryField.score)) {
      if (acceptField(EntryField.score) && patch.score != null) {
        final snapped = caps.snapScore(patch.score!);
        score = snapped;
        if (snapped != patch.score) {
          transforms.add(CapabilityNotice(
            field: EntryField.score,
            kind: FieldSupportKind.transformed,
            message: caps.score.reason ??
                'Score adjusted from ${patch.score} to $snapped',
          ));
        }
      }
    }

    int? progress;
    if (patch.progress != null || patch.clearedFields.contains(EntryField.progress)) {
      if (acceptField(EntryField.progress)) {
        progress = patch.progress;
      }
    }

    int? volumes;
    if (patch.volumes != null || patch.clearedFields.contains(EntryField.volumes)) {
      if (acceptField(EntryField.volumes, kindAllowed: kind.isManga)) {
        volumes = patch.volumes;
      }
    }

    int? rewatches;
    if (patch.rewatches != null || patch.clearedFields.contains(EntryField.rewatches)) {
      if (acceptField(EntryField.rewatches) && patch.rewatches != null) {
        rewatches = patch.rewatches;
        if (caps.rewatches.isTransformed) {
          transforms.add(CapabilityNotice(
            field: EntryField.rewatches,
            kind: FieldSupportKind.transformed,
            message: caps.rewatches.reason ?? 'Rewatch count transformed',
          ));
        }
      }
    }

    bool? isRewatching;
    if (patch.isRewatching != null || patch.clearedFields.contains(EntryField.isRewatching)) {
      if (acceptField(EntryField.isRewatching) && patch.isRewatching != null) {
        isRewatching = patch.isRewatching;
        if (caps.isRewatching.isTransformed) {
          transforms.add(CapabilityNotice(
            field: EntryField.isRewatching,
            kind: FieldSupportKind.transformed,
            message: caps.isRewatching.reason ?? 'Rewatching flag transformed',
          ));
        }
      }
    }

    int? priority;
    if (patch.priority != null || patch.clearedFields.contains(EntryField.priority)) {
      if (acceptField(EntryField.priority) && patch.priority != null) {
        priority = patch.priority!.clamp(0, 2);
      }
    }

    int? rewatchValue;
    if (patch.rewatchValue != null || patch.clearedFields.contains(EntryField.rewatchValue)) {
      if (acceptField(EntryField.rewatchValue) && patch.rewatchValue != null) {
        rewatchValue = patch.rewatchValue!.clamp(0, 5);
      }
    }

    String? normalizeDate(EntryField field, String? raw) {
      if (raw == null) return null;
      if (caps.supportsPartialDates) return raw;
      // Full YYYY-MM-DD required when tracker lacks partial-date support.
      if (_fullIsoDate.hasMatch(raw)) return raw;
      if (_yearMonth.hasMatch(raw)) {
        transforms.add(CapabilityNotice(
          field: field,
          kind: FieldSupportKind.transformed,
          message: 'Partial date $raw expanded to $raw-01',
        ));
        return '$raw-01';
      }
      if (_yearOnly.hasMatch(raw)) {
        transforms.add(CapabilityNotice(
          field: field,
          kind: FieldSupportKind.transformed,
          message: 'Partial date $raw expanded to $raw-01-01',
        ));
        return '$raw-01-01';
      }
      return raw;
    }

    String? startDate;
    if (patch.startDate != null || patch.clearedFields.contains(EntryField.startDate)) {
      if (acceptField(EntryField.startDate)) {
        startDate = normalizeDate(EntryField.startDate, patch.startDate);
      }
    }

    String? finishDate;
    if (patch.finishDate != null || patch.clearedFields.contains(EntryField.finishDate)) {
      if (acceptField(EntryField.finishDate)) {
        finishDate = normalizeDate(EntryField.finishDate, patch.finishDate);
      }
    }

    String? notes;
    if (patch.notes != null || patch.clearedFields.contains(EntryField.notes)) {
      if (acceptField(EntryField.notes)) {
        notes = patch.notes;
      }
    }

    List<String>? tags;
    if (patch.tags != null || patch.clearedFields.contains(EntryField.tags)) {
      if (acceptField(EntryField.tags)) {
        tags = patch.tags;
      }
    }

    bool? isPrivate;
    if (patch.isPrivate != null || patch.clearedFields.contains(EntryField.isPrivate)) {
      if (acceptField(EntryField.isPrivate)) {
        isPrivate = patch.isPrivate;
      }
    }

    Map<String, bool>? customLists;
    if (patch.customLists != null || patch.clearedFields.contains(EntryField.customLists)) {
      if (acceptField(EntryField.customLists)) {
        customLists = patch.customLists;
      }
    }

    return PlannedWrite(
      target: target,
      kind: kind,
      adaptedPatch: EntryPatch(
        status: status,
        score: score,
        progress: progress,
        volumes: volumes,
        rewatches: rewatches,
        isRewatching: isRewatching,
        priority: priority,
        rewatchValue: rewatchValue,
        startDate: startDate,
        finishDate: finishDate,
        notes: notes,
        tags: tags,
        isPrivate: isPrivate,
        customLists: customLists,
        clearedFields: Set.unmodifiable(keptCleared),
      ),
      transforms: List.unmodifiable(transforms),
      skipped: List.unmodifiable(skipped),
    );
  }

  static final RegExp _fullIsoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final RegExp _yearMonth = RegExp(r'^\d{4}-\d{2}$');
  static final RegExp _yearOnly = RegExp(r'^\d{4}$');
}
