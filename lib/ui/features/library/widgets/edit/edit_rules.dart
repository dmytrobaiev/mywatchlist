import 'package:html_unescape/html_unescape.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart';

/// The fields one list update sends; null fields are left unchanged on MAL.
class EntryPatch {
  final String? status;
  final int? score;
  final int? progress;
  final int? volumes;
  final bool? isRepeating;
  final int? timesRepeated;
  final int? repeatValue;
  final int? priority;
  final String? startDate;
  final String? finishDate;
  final bool clearStartDate;
  final bool clearFinishDate;
  final String? tags;
  final String? comments;

  const EntryPatch({
    this.status,
    this.score,
    this.progress,
    this.volumes,
    this.isRepeating,
    this.timesRepeated,
    this.repeatValue,
    this.priority,
    this.startDate,
    this.finishDate,
    this.clearStartDate = false,
    this.clearFinishDate = false,
    this.tags,
    this.comments,
  });

  bool get isEmpty =>
      status == null &&
      score == null &&
      progress == null &&
      volumes == null &&
      isRepeating == null &&
      timesRepeated == null &&
      repeatValue == null &&
      priority == null &&
      startDate == null &&
      finishDate == null &&
      !clearStartDate &&
      !clearFinishDate &&
      tags == null &&
      comments == null;

  @override
  String toString() => 'EntryPatch(status: $status, score: $score, '
      'progress: $progress, volumes: $volumes, start: $startDate, '
      'finish: $finishDate)';
}

/// Applies [patch] onto [entry] locally for staged Quick Edit drafts.
ListEntry applyEntryPatch(ListEntry entry, EntryPatch patch) {
  final nextTags = patch.tags == null
      ? entry.tags
      : patch.tags!.trim().isEmpty
          ? const <String>[]
          : List<String>.unmodifiable(
              patch.tags!
                  .split(',')
                  .map((t) => t.trim())
                  .where((t) => t.isNotEmpty),
            );
  return entry.copyWith(
    status: patch.status,
    score: patch.score,
    progress: patch.progress,
    volumes: patch.volumes,
    isRepeating: patch.isRepeating,
    timesRepeated: patch.timesRepeated,
    repeatValue: patch.repeatValue,
    priority: patch.priority,
    startDate: patch.startDate,
    finishDate: patch.finishDate,
    clearStartDate: patch.clearStartDate,
    clearFinishDate: patch.clearFinishDate,
    tags: nextTags,
    comments: patch.comments,
  );
}

/// Computes a single combined [EntryPatch] from [original] (null when adding a
/// new entry) to [draft].
EntryPatch diffEntries(ListEntry? original, ListEntry draft,
    {required bool isAnime}) {
  final draftTagsNorm = textToTags(tagsToText(draft.tags));
  if (original == null) {
    return EntryPatch(
      status: draft.status,
      score: draft.score != 0 ? draft.score : null,
      progress: draft.progress != 0 ? draft.progress : null,
      volumes: !isAnime && draft.volumes != 0 ? draft.volumes : null,
      isRepeating: draft.isRepeating ? true : null,
      timesRepeated: draft.timesRepeated != 0 ? draft.timesRepeated : null,
      repeatValue: draft.repeatValue != 0 ? draft.repeatValue : null,
      priority: draft.priority != 0 ? draft.priority : null,
      startDate: draft.startDate,
      finishDate: draft.finishDate,
      tags: draftTagsNorm.isNotEmpty ? draftTagsNorm : null,
      comments: draft.comments.isNotEmpty ? draft.comments : null,
    );
  }
  final origTagsNorm = textToTags(tagsToText(original.tags));
  final origComments = decodeMalText(original.comments);
  final draftComments = decodeMalText(draft.comments);
  return EntryPatch(
    status: draft.status != original.status ? draft.status : null,
    score: draft.score != original.score ? draft.score : null,
    progress: draft.progress != original.progress ? draft.progress : null,
    volumes:
        !isAnime && draft.volumes != original.volumes ? draft.volumes : null,
    isRepeating:
        draft.isRepeating != original.isRepeating ? draft.isRepeating : null,
    timesRepeated: draft.timesRepeated != original.timesRepeated
        ? draft.timesRepeated
        : null,
    repeatValue:
        draft.repeatValue != original.repeatValue ? draft.repeatValue : null,
    priority: draft.priority != original.priority ? draft.priority : null,
    startDate: draft.startDate != original.startDate && draft.startDate != null
        ? draft.startDate
        : null,
    clearStartDate: original.startDate != null && draft.startDate == null,
    finishDate:
        draft.finishDate != original.finishDate && draft.finishDate != null
            ? draft.finishDate
            : null,
    clearFinishDate: original.finishDate != null && draft.finishDate == null,
    tags: draftTagsNorm != origTagsNorm ? draftTagsNorm : null,
    comments: draftComments != origComments ? draftComments : null,
  );
}

/// Why a progress value was refused.
enum ProgressError { negative, overMaximum }

/// A progress change: either the patch to send or the reason it was refused.
class ProgressPlan {
  final EntryPatch? patch;
  final ProgressError? error;
  const ProgressPlan.send(EntryPatch this.patch) : error = null;
  const ProgressPlan.refuse(ProgressError this.error) : patch = null;
}

String _today(DateTime now) => formatApiDate(now);

bool _isPlanned(String? status) =>
    status == null || status == 'plan_to_watch' || status == 'plan_to_read';

/// Status in progress for the category: `watching` or `reading`.
String activeStatus(bool isAnime) => isAnime ? 'watching' : 'reading';

/// Patch for a status change.
///
/// Completing sets the progress (and manga volumes) to the known total. With
/// [autoDates] on, starting fills the start date and completing fills the
/// finish date, each only when the entry has none (DAL 704b5b5): an existing
/// date is never overwritten.
EntryPatch planStatusChange({
  required EditableContent content,
  required ListEntry? entry,
  required String status,
  required bool autoDates,
  required DateTime now,
}) {
  final completing = status == 'completed';
  int? progress;
  int? volumes;
  if (completing && content.progressTotal > 0) progress = content.progressTotal;
  if (completing && !content.isAnime && content.numVolumes > 0) {
    volumes = content.numVolumes;
  }
  String? start;
  String? finish;
  if (autoDates) {
    if (status == activeStatus(content.isAnime) && entry?.startDate == null) {
      start = _today(now);
    }
    if (completing && entry?.finishDate == null) finish = _today(now);
  }
  return EntryPatch(
    status: status,
    progress: progress,
    volumes: volumes,
    startDate: start,
    finishDate: finish,
  );
}

/// Patch for a new episode (anime) or chapter (manga) count.
///
/// Reaching the known total completes the entry; a planned entry that gets
/// progress moves to watching/reading. With [autoDates] on, the first progress
/// fills an empty start date and completing fills an empty finish date.
ProgressPlan planProgressChange({
  required EditableContent content,
  required ListEntry entry,
  required int progress,
  required bool autoDates,
  required DateTime now,
}) {
  if (progress < 0) return const ProgressPlan.refuse(ProgressError.negative);
  final total = content.progressTotal;
  if (total > 0 && progress > total) {
    return const ProgressPlan.refuse(ProgressError.overMaximum);
  }
  String? status;
  bool? isRepeating;
  int? timesRepeated;
  final completes = total > 0 && progress == total;
  if (completes && entry.isRepeating) {
    isRepeating = false;
    timesRepeated = entry.timesRepeated + 1;
  } else if (completes && entry.status != 'completed') {
    status = 'completed';
  } else if (!completes && progress > 0 && _isPlanned(entry.status)) {
    status = activeStatus(content.isAnime);
  }
  String? start;
  String? finish;
  if (autoDates) {
    if (progress > 0 && entry.startDate == null) start = _today(now);
    if (completes && entry.finishDate == null) finish = _today(now);
  }
  int? volumes;
  if ((status == 'completed' || (completes && entry.isRepeating)) &&
      !content.isAnime &&
      content.numVolumes > 0) {
    volumes = content.numVolumes;
  }
  return ProgressPlan.send(EntryPatch(
    progress: progress,
    status: status,
    volumes: volumes,
    isRepeating: isRepeating,
    timesRepeated: timesRepeated,
    startDate: start,
    finishDate: finish,
  ));
}

/// Patch for a new volume count (manga); volumes never change the status.
ProgressPlan planVolumesChange({
  required EditableContent content,
  required int volumes,
}) {
  if (volumes < 0) return const ProgressPlan.refuse(ProgressError.negative);
  if (content.numVolumes > 0 && volumes > content.numVolumes) {
    return const ProgressPlan.refuse(ProgressError.overMaximum);
  }
  return ProgressPlan.send(EntryPatch(volumes: volumes));
}

/// Patch for toggling Rewatching (anime) or Rereading (manga) on a completed
/// entry.
///
/// On MAL, rewatching/rereading tracks its own progress in `num_episodes_watched`
/// / `num_chapters_read` (`0` up to the total): turning it on resets progress
/// (and manga volumes) to `0` (or [savedRepeatProgress] when toggling back on
/// within the same edit session), and turning it off restores the completed
/// total (or [savedCompletedProgress] when total is unknown).
EntryPatch planRepeatToggle({
  required EditableContent content,
  required ListEntry entry,
  required bool repeating,
  int? savedRepeatProgress,
  int? savedRepeatVolumes,
  int? savedCompletedProgress,
  int? savedCompletedVolumes,
}) {
  if (repeating) {
    final total = content.progressTotal;
    final rawProgress = savedRepeatProgress ?? 0;
    final nextProgress = total > 0 ? rawProgress.clamp(0, total) : rawProgress;
    int? nextVolumes;
    if (!content.isAnime) {
      final rawVol = savedRepeatVolumes ?? 0;
      nextVolumes =
          content.numVolumes > 0 ? rawVol.clamp(0, content.numVolumes) : rawVol;
    }
    return EntryPatch(
      isRepeating: true,
      progress: nextProgress,
      volumes: nextVolumes,
    );
  }
  final restoredProgress = savedCompletedProgress ??
      (content.progressTotal > 0 ? content.progressTotal : entry.progress);
  final restoredVolumes = !content.isAnime
      ? (savedCompletedVolumes ??
          (content.numVolumes > 0 ? content.numVolumes : entry.volumes))
      : null;
  return EntryPatch(
    isRepeating: false,
    progress: restoredProgress,
    volumes: restoredVolumes,
  );
}

/// Patch for finishing an in-progress rewatch/reread in one tap:
/// turns repeating off, increments [ListEntry.timesRepeated] by 1, and restores
/// episode/chapter (and manga volume) progress to the completed total (or
/// [savedCompletedProgress] when total is unknown).
EntryPatch planFinishRepeat({
  required EditableContent content,
  required ListEntry entry,
  int? savedCompletedProgress,
  int? savedCompletedVolumes,
}) {
  final restoredProgress = content.progressTotal > 0
      ? content.progressTotal
      : (savedCompletedProgress ?? entry.progress);
  final restoredVolumes = !content.isAnime
      ? (content.numVolumes > 0
          ? content.numVolumes
          : (savedCompletedVolumes ?? entry.volumes))
      : null;
  return EntryPatch(
    isRepeating: false,
    timesRepeated: entry.timesRepeated + 1,
    progress: restoredProgress,
    volumes: restoredVolumes,
  );
}

/// Patch for adding the content with the default status of the preferences.
EntryPatch planAdd({
  required EditableContent content,
  required String preferredStatus,
  required bool autoDates,
  required DateTime now,
}) {
  final status = validStatus(preferredStatus, isAnime: content.isAnime);
  return planStatusChange(
    content: content,
    entry: null,
    status: status,
    autoDates: autoDates,
    now: now,
  );
}

const List<String> animeStatuses = [
  'watching',
  'completed',
  'on_hold',
  'dropped',
  'plan_to_watch',
];

const List<String> mangaStatuses = [
  'reading',
  'completed',
  'on_hold',
  'dropped',
  'plan_to_read',
];

/// [status] when it is a list status of the category, else the matching one
/// (`watching` ↔ `reading`, `plan_to_watch` ↔ `plan_to_read`), else plan to.
String validStatus(String status, {required bool isAnime}) {
  final statuses = isAnime ? animeStatuses : mangaStatuses;
  if (statuses.contains(status)) return status;
  const swap = {
    'watching': 'reading',
    'reading': 'watching',
    'plan_to_watch': 'plan_to_read',
    'plan_to_read': 'plan_to_watch',
  };
  final other = swap[status];
  if (other != null && statuses.contains(other)) return other;
  return isAnime ? 'plan_to_watch' : 'plan_to_read';
}

/// Number of episodes the episode picker offers, or null for a free number.
///
/// The known total first; for a show still airing without a total, the weeks
/// since its release start (or start season) + 1, never below what was
/// watched (DAL b5f1e8d / e7eef19); otherwise the watched count + 10.
int? episodePickerCount(EditableContent content, int watched, DateTime now) {
  if (!content.isAnime) return null;
  if (content.numEpisodes > 0) return content.numEpisodes;
  final aired = estimateAiredEpisodes(content, now);
  if (aired != null) return aired > watched ? aired : watched + 1;
  if (watched > 0) return watched + 10;
  return null;
}

/// Episodes aired so far for a weekly show still airing, or null.
int? estimateAiredEpisodes(EditableContent content, DateTime now) {
  if (!content.isAnime || content.airingStatus != 'currently_airing') {
    return null;
  }
  final start = _releaseStart(content);
  if (start == null || start.isAfter(now)) return null;
  return now.difference(start).inDays ~/ 7 + 1;
}

DateTime? _releaseStart(EditableContent content) {
  final full = content.releaseStart == null
      ? null
      : DateTime.tryParse(content.releaseStart!);
  if (full != null) return full;
  final year = content.startSeasonYear;
  final month = switch (content.startSeason?.toLowerCase()) {
    'winter' => 1,
    'spring' => 4,
    'summer' => 7,
    'fall' || 'autumn' => 10,
    _ => null,
  };
  if (year == null || month == null) return null;
  return DateTime(year, month, 1);
}

final HtmlUnescape _unescape = HtmlUnescape();
final RegExp _lineBreak = RegExp(r'<br\s*/?>\r?\n?', caseSensitive: false);

/// MAL text as the user typed it: `<br />` back to line breaks and HTML
/// entities decoded (`&amp;` → `&`, `&#039;` → `'`) — DAL 3f89382 / 2f6b9da.
String decodeMalText(String text) =>
    _unescape.convert(text.replaceAll(_lineBreak, '\n'));

/// Tags as one editable line: decoded and comma separated.
String tagsToText(List<String> tags) => tags
    .map(decodeMalText)
    .map((t) => t.trim())
    .where((t) => t.isNotEmpty)
    .join(', ');

/// The tags line the user typed, as MAL's comma separated `tags` field.
String textToTags(String text) =>
    text.split(',').map((t) => t.trim()).where((t) => t.isNotEmpty).join(',');

/// Parses a MAL date, partial ones (`2024-03`, `2024`) included, for the picker.
DateTime? parseApiDate(String? date) {
  if (date == null) return null;
  final full = DateTime.tryParse(date);
  if (full != null) return full;
  final parts = date.split('-').map(int.tryParse).toList();
  if (parts.isEmpty || parts.first == null) return null;
  final month = parts.length > 1 ? parts[1] : null;
  return DateTime(parts.first!, month ?? 1, 1);
}
