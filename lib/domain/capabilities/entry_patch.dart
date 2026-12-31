import 'package:flutter/foundation.dart';
import 'package:mywatchlist/domain/capabilities/tracker_capabilities.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_entry.dart';

/// Immutable field-level diff of a list entry mutation.
///
/// Only non-null fields (or fields explicitly listed in [clearedFields]) are
/// sent during a write or queued in `pending_writes`, guaranteeing untouched
/// remote fields are never accidentally overwritten.
@immutable
class EntryPatch {
  final String? status;
  final double? score;
  final int? progress;
  final int? volumes;
  final int? rewatches;
  final bool? isRewatching;
  final int? priority;
  final int? rewatchValue;
  final String? startDate;
  final String? finishDate;
  final String? notes;
  final List<String>? tags;
  final bool? isPrivate;
  final Map<String, bool>? customLists;

  /// Fields explicitly cleared by the user (distinct from "not touched").
  final Set<EntryField> clearedFields;

  const EntryPatch({
    this.status,
    this.score,
    this.progress,
    this.volumes,
    this.rewatches,
    this.isRewatching,
    this.priority,
    this.rewatchValue,
    this.startDate,
    this.finishDate,
    this.notes,
    this.tags,
    this.isPrivate,
    this.customLists,
    this.clearedFields = const <EntryField>{},
  });

  static const EntryPatch empty = EntryPatch();

  /// Builds a patch from non-empty fields of a [SyncEntry].
  factory EntryPatch.fromSyncEntry(SyncEntry entry) {
    final compact = entry.compact();
    return EntryPatch(
      status: compact.status,
      score: compact.score,
      progress: compact.progress,
      volumes: compact.volumes,
      rewatches: compact.repeat,
      startDate: compact.startDate,
      finishDate: compact.finishDate,
      notes: compact.notes,
    );
  }

  /// Every field either set or explicitly cleared by this patch.
  Set<EntryField> get touchedFields => <EntryField>{
        if (status != null) EntryField.status,
        if (score != null) EntryField.score,
        if (progress != null) EntryField.progress,
        if (volumes != null) EntryField.volumes,
        if (rewatches != null) EntryField.rewatches,
        if (isRewatching != null) EntryField.isRewatching,
        if (priority != null) EntryField.priority,
        if (rewatchValue != null) EntryField.rewatchValue,
        if (startDate != null) EntryField.startDate,
        if (finishDate != null) EntryField.finishDate,
        if (notes != null) EntryField.notes,
        if (tags != null) EntryField.tags,
        if (isPrivate != null) EntryField.isPrivate,
        if (customLists != null) EntryField.customLists,
        ...clearedFields,
      };

  bool get isEmpty => touchedFields.isEmpty;
  bool get isNotEmpty => !isEmpty;

  /// Coalesces [newer] on top of this patch.
  ///
  /// Fields touched in [newer] replace earlier values; fields only touched in
  /// `this` are preserved. Setting a field removes it from [clearedFields];
  /// clearing a field removes its value and adds it to [clearedFields].
  EntryPatch merge(EntryPatch newer) {
    final mergedCleared = <EntryField>{...clearedFields, ...newer.clearedFields};

    T? pick<T>(EntryField field, T? oldVal, T? newVal) {
      if (newer.clearedFields.contains(field)) {
        return null;
      }
      if (newVal != null) {
        mergedCleared.remove(field);
        return newVal;
      }
      return oldVal;
    }

    return EntryPatch(
      status: pick(EntryField.status, status, newer.status),
      score: pick(EntryField.score, score, newer.score),
      progress: pick(EntryField.progress, progress, newer.progress),
      volumes: pick(EntryField.volumes, volumes, newer.volumes),
      rewatches: pick(EntryField.rewatches, rewatches, newer.rewatches),
      isRewatching: pick(EntryField.isRewatching, isRewatching, newer.isRewatching),
      priority: pick(EntryField.priority, priority, newer.priority),
      rewatchValue: pick(EntryField.rewatchValue, rewatchValue, newer.rewatchValue),
      startDate: pick(EntryField.startDate, startDate, newer.startDate),
      finishDate: pick(EntryField.finishDate, finishDate, newer.finishDate),
      notes: pick(EntryField.notes, notes, newer.notes),
      tags: pick(EntryField.tags, tags, newer.tags),
      isPrivate: pick(EntryField.isPrivate, isPrivate, newer.isPrivate),
      customLists: pick(EntryField.customLists, customLists, newer.customLists),
      clearedFields: Set.unmodifiable(mergedCleared),
    );
  }

  /// Converts this patch to a [SyncEntry] for existing tracker entry clients.
  SyncEntry toSyncEntry({String? entryId}) => SyncEntry(
        status: status,
        score: clearedFields.contains(EntryField.score) ? 0 : score,
        progress: progress,
        volumes: volumes,
        startDate: clearedFields.contains(EntryField.startDate) ? '' : startDate,
        finishDate: clearedFields.contains(EntryField.finishDate) ? '' : finishDate,
        repeat: rewatches,
        notes: clearedFields.contains(EntryField.notes) ? '' : notes,
        entryId: entryId,
      );

  Map<String, Object?> toJson() => <String, Object?>{
        if (status != null) 'status': status,
        if (score != null) 'score': score,
        if (progress != null) 'progress': progress,
        if (volumes != null) 'volumes': volumes,
        if (rewatches != null) 'rewatches': rewatches,
        if (isRewatching != null) 'isRewatching': isRewatching,
        if (priority != null) 'priority': priority,
        if (rewatchValue != null) 'rewatchValue': rewatchValue,
        if (startDate != null) 'startDate': startDate,
        if (finishDate != null) 'finishDate': finishDate,
        if (notes != null) 'notes': notes,
        if (tags != null) 'tags': tags,
        if (isPrivate != null) 'isPrivate': isPrivate,
        if (customLists != null) 'customLists': customLists,
        if (clearedFields.isNotEmpty)
          'cleared': clearedFields.map((f) => f.name).toList()..sort(),
      };

  factory EntryPatch.fromJson(Map<String, dynamic> json) {
    final clearedRaw = json['cleared'];
    final cleared = <EntryField>{};
    if (clearedRaw is List) {
      final byName = EntryField.values.asNameMap();
      for (final item in clearedRaw) {
        final field = byName['$item'];
        if (field != null) cleared.add(field);
      }
    }

    List<String>? parsedTags;
    if (json['tags'] is List) {
      parsedTags = <String>[
        for (final t in json['tags'] as List)
          if (t is String) t,
      ];
    }

    Map<String, bool>? parsedLists;
    if (json['customLists'] is Map) {
      parsedLists = <String, bool>{};
      (json['customLists'] as Map).forEach((k, v) {
        if (k is String && v is bool) parsedLists![k] = v;
      });
    }

    final rawScore = json['score'];
    return EntryPatch(
      status: json['status'] is String ? json['status'] as String : null,
      score: rawScore is num ? rawScore.toDouble() : null,
      progress: json['progress'] is int ? json['progress'] as int : null,
      volumes: json['volumes'] is int ? json['volumes'] as int : null,
      rewatches: json['rewatches'] is int ? json['rewatches'] as int : null,
      isRewatching: json['isRewatching'] is bool ? json['isRewatching'] as bool : null,
      priority: json['priority'] is int ? json['priority'] as int : null,
      rewatchValue: json['rewatchValue'] is int ? json['rewatchValue'] as int : null,
      startDate: json['startDate'] is String ? json['startDate'] as String : null,
      finishDate: json['finishDate'] is String ? json['finishDate'] as String : null,
      notes: json['notes'] is String ? json['notes'] as String : null,
      tags: parsedTags,
      isPrivate: json['isPrivate'] is bool ? json['isPrivate'] as bool : null,
      customLists: parsedLists,
      clearedFields: Set.unmodifiable(cleared),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EntryPatch &&
      other.status == status &&
      other.score == score &&
      other.progress == progress &&
      other.volumes == volumes &&
      other.rewatches == rewatches &&
      other.isRewatching == isRewatching &&
      other.priority == priority &&
      other.rewatchValue == rewatchValue &&
      other.startDate == startDate &&
      other.finishDate == finishDate &&
      other.notes == notes &&
      listEquals(other.tags, tags) &&
      other.isPrivate == isPrivate &&
      mapEquals(other.customLists, customLists) &&
      setEquals(other.clearedFields, clearedFields);

  @override
  int get hashCode => Object.hash(
        status,
        score,
        progress,
        volumes,
        rewatches,
        isRewatching,
        priority,
        rewatchValue,
        startDate,
        finishDate,
        notes,
        tags == null ? null : Object.hashAll(tags!),
        isPrivate,
        customLists == null
            ? null
            : Object.hashAll(customLists!.entries.map((e) => Object.hash(e.key, e.value))),
        Object.hashAllUnordered(clearedFields),
      );
}
