import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/domain/capabilities/entry_patch.dart';
import 'package:mywatchlist/domain/capabilities/tracker_capabilities.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_anime.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_connect.dart';
import 'package:mywatchlist/data/services/user/user_manager.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/edit/list_entry_service.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_entry.dart';
import 'package:mywatchlist/ui/features/library/widgets/sync/sync_errors.dart';

/// The MyAnimeList end of a sync, in [SyncEntry] terms.
abstract class MalEntrySide {
  /// A MyAnimeList account is signed in (the sync needs it either way).
  bool get connected;

  /// The user's MAL entry; null when it is not on their list.
  Future<SyncEntry?> read(int malId, {required bool isAnime});

  Future<SyncEntry> write(int malId, SyncEntry entry, {required bool isAnime});

  /// Writes a full [EntryPatch] including MAL-native fields (`tags`, `priority`,
  /// `rewatchValue`, `isRewatching`) and explicit clears.
  Future<SyncEntry> writePatch(int malId, EntryPatch patch, {required bool isAnime}) =>
      write(malId, patch.toSyncEntry(), isAnime: isAnime);

  /// Deletes the MAL list entry for [malId] (404 treated as already absent).
  Future<void> delete(int malId, {required bool isAnime});
}

/// [MalEntrySide] over [MalApi] (token renewal and the session-expired signal
/// included): reads through the edit sheet's loader, writes through
/// `saveAnimeListStatus` / `saveMangaListStatus`.
class MalApiSide implements MalEntrySide {
  const MalApiSide();

  @override
  bool get connected =>
      UserManager.instance.isAuthenticated(AccountType.myanimelist);

  @override
  Future<SyncEntry?> read(int malId, {required bool isAnime}) async {
    try {
      final content =
          await const MalListEntryService().load(malId, isAnime: isAnime);
      final e = content.entry;
      return e == null ? null : fromListEntry(e, isAnime);
    } on MalSessionExpired {
      throw const SyncAuthRequired(AccountType.myanimelist);
    }
  }

  @override
  Future<SyncEntry> write(int malId, SyncEntry entry,
      {required bool isAnime}) async {
    final e = entry.compact();
    final score = e.score == null ? null : SyncScores.toMal(e.score!);
    try {
      final MyListStatus saved = isAnime
          ? await MalApi().saveAnimeListStatus(
              animeId: malId,
              status: e.status,
              score: score,
              numWatchedEpisodes: e.progress,
              numTimesRewatched: e.repeat,
              comments: e.notes,
              startDate: e.startDate,
              finishDate: e.finishDate,
            )
          : await MalApi().saveMangaListStatus(
              mangaId: malId,
              status: e.status,
              score: score,
              numChaptersRead: e.progress,
              numVolumesRead: e.volumes,
              numTimesReread: e.repeat,
              comments: e.notes,
              startDate: e.startDate,
              finishDate: e.finishDate,
            );
      return fromStatus(saved, isAnime);
    } on MalSessionExpired {
      throw const SyncAuthRequired(AccountType.myanimelist);
    }
  }

  @override
  Future<SyncEntry> writePatch(int malId, EntryPatch patch,
      {required bool isAnime}) async {
    final score = patch.clearedFields.contains(EntryField.score)
        ? 0
        : (patch.score == null ? null : SyncScores.toMal(patch.score!));
    final startDate =
        patch.clearedFields.contains(EntryField.startDate) ? '' : patch.startDate;
    final finishDate =
        patch.clearedFields.contains(EntryField.finishDate) ? '' : patch.finishDate;
    final comments =
        patch.clearedFields.contains(EntryField.notes) ? '' : patch.notes;
    final tags = patch.clearedFields.contains(EntryField.tags)
        ? ''
        : patch.tags?.join(', ');
    try {
      final MyListStatus saved = isAnime
          ? await MalApi().saveAnimeListStatus(
              animeId: malId,
              status: patch.status,
              isRewatching: patch.isRewatching,
              score: score,
              numWatchedEpisodes: patch.progress,
              priority: patch.priority,
              numTimesRewatched: patch.rewatches,
              rewatchValue: patch.rewatchValue,
              tags: tags,
              comments: comments,
              startDate: startDate,
              finishDate: finishDate,
            )
          : await MalApi().saveMangaListStatus(
              mangaId: malId,
              status: patch.status,
              isRereading: patch.isRewatching,
              score: score,
              numChaptersRead: patch.progress,
              numVolumesRead: patch.volumes,
              priority: patch.priority,
              numTimesReread: patch.rewatches,
              rereadValue: patch.rewatchValue,
              tags: tags,
              comments: comments,
              startDate: startDate,
              finishDate: finishDate,
            );
      return fromStatus(saved, isAnime);
    } on MalSessionExpired {
      throw const SyncAuthRequired(AccountType.myanimelist);
    }
  }

  @override
  Future<void> delete(int malId, {required bool isAnime}) async {
    try {
      if (isAnime) {
        await MalApi().deleteAnimeFromList(malId);
      } else {
        await MalApi().deleteMangaFromList(malId);
      }
    } on MalSessionExpired {
      throw const SyncAuthRequired(AccountType.myanimelist);
    }
  }

  static SyncEntry fromListEntry(ListEntry e, bool isAnime) => SyncEntry(
        status: e.status,
        score: e.score.toDouble(),
        progress: e.progress,
        volumes: isAnime ? null : e.volumes,
        startDate: e.startDate,
        finishDate: e.finishDate,
        repeat: e.timesRepeated,
        notes: e.comments,
      );

  static SyncEntry fromStatus(MyListStatus s, bool isAnime) => SyncEntry(
        status: s.status.isEmpty ? null : s.status,
        score: s.score.toDouble(),
        progress: isAnime ? s.numEpisodesWatched : s.numChaptersRead,
        volumes: isAnime ? null : s.numVolumesRead,
        startDate: s.startDate,
        finishDate: s.finishDate,
        repeat: isAnime ? s.numTimesRewatched : s.numTimesReread,
        notes: s.comments,
      );
}
