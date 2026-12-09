import 'package:http/http.dart' as http;
import 'package:mywatchlist/constants/constants.dart';
import 'package:mywatchlist/services/api/Anilist/anilist_graphql.dart';
import 'package:mywatchlist/widgets/user/sync/sync_entry.dart';
import 'package:mywatchlist/widgets/user/sync/sync_errors.dart';

/// Runs one request with the tracker's session (`BaseUser.sendAuthenticated`:
/// token renewed, one replay on 401). Null means no usable session.
typedef AuthSender = Future<http.Response?> Function(
  Future<http.Response> Function(http.Client client, String token) send, {
  bool? idempotent,
});

/// One tracker's list, read and written in [SyncEntry] terms.
abstract class TrackerEntryClient {
  AccountType get tracker;

  /// Whether the tracker supports this category.
  bool supports({required bool isAnime});

  /// The user's entry for [mediaId]; null when it is not on their list.
  Future<SyncEntry?> read(String mediaId,
      {required bool isAnime, int? malId});

  /// Creates or updates the entry with the non-null fields of [entry] and
  /// returns what the tracker now holds.
  Future<SyncEntry> write(String mediaId, SyncEntry entry,
      {required bool isAnime, int? malId});

  Future<void> delete(String mediaId, {required bool isAnime, int? malId});

  /// The tracker's id of the media with this MyAnimeList id, null when the
  /// tracker does not know it.
  Future<String?> findByMalId(int malId, {required bool isAnime});
}

// ---------------------------------------------------------------------------
// AniList
// ---------------------------------------------------------------------------

class AnilistEntryClient implements TrackerEntryClient {
  /// Every call goes through [AnilistGraphql] (shared rate limiter, error mapping): reads with
  /// `query`, writes with `mutate` (sent once, never replayed after a network failure).
  /// [graphql] defaults to [AnilistGraphql.instance]; [auth] (tests, older callers) builds a
  /// client over that sender instead, without a limiter.
  AnilistEntryClient({AuthSender? auth, AnilistGraphql? graphql})
      : _graphql = graphql ?? (auth == null ? null : _overSender(auth));

  final AnilistGraphql? _graphql;

  AnilistGraphql get _client => _graphql ?? AnilistGraphql.instance;

  static const endpoint = AnilistGraphql.endpoint;

  static AnilistGraphql _overSender(AuthSender send) {
    GraphqlSender over({required bool idempotent}) => (body, {required bool auth}) => send(
          (client, token) => client.post(
            Uri.parse(endpoint),
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: body,
          ),
          idempotent: idempotent,
        );
    return AnilistGraphql(
        sender: over(idempotent: true), mutationSender: over(idempotent: false));
  }

  @override
  AccountType get tracker => AccountType.anilist;

  @override
  bool supports({required bool isAnime}) => true;

  // POINT_10_DECIMAL makes the score a 0-10 decimal whatever format the user
  // chose on AniList; writes use `scoreRaw` (0-100) for the same reason.
  static const _entryFields = '''
    id status progress progressVolumes repeat notes
    score(format: POINT_10_DECIMAL)
    startedAt { year month day }
    completedAt { year month day }
  ''';

  /// Runs [operation] and maps AniList's errors to the sync's.
  Future<Map<String, dynamic>> _gql(String operation, Map<String, dynamic> vars,
      {bool write = false}) async {
    try {
      final data = write
          ? await _client.mutate(operation, variables: vars)
          : await _client.query(operation, variables: vars, auth: true);
      return {'data': data};
    } on AnilistSessionExpired {
      throw SyncAuthRequired(tracker);
    } on AnilistError catch (e) {
      throw SyncRequestFailed(tracker, e.statusCode, e.message ?? '');
    }
  }

  @override
  Future<SyncEntry?> read(String mediaId,
      {required bool isAnime, int? malId}) async {
    final id = int.tryParse(mediaId);
    if (id == null) return null;
    final body = await _gql('''
      query (\$id: Int) { Media(id: \$id) { mediaListEntry { $_entryFields } } }
    ''', {'id': id});
    final entry = body['data']?['Media']?['mediaListEntry'];
    return entry is Map<String, dynamic> ? parseEntry(entry, isAnime) : null;
  }

  @override
  Future<SyncEntry> write(String mediaId, SyncEntry entry,
      {required bool isAnime, int? malId}) async {
    final id = int.tryParse(mediaId);
    if (id == null) {
      throw SyncRequestFailed(tracker, 400, 'invalid media id');
    }
    final status = entry.status == null
        ? null
        : StatusMaps.toTracker(entry.status!, tracker,
            repeating: entry.repeating);
    final vars = <String, dynamic>{
      'mediaId': id,
      if (status != null) 'status': status,
      if (entry.score != null) 'scoreRaw': SyncScores.toAnilistRaw(entry.score!),
      if (entry.progress != null) 'progress': entry.progress,
      if (!isAnime && entry.volumes != null) 'progressVolumes': entry.volumes,
      if (entry.repeat != null) 'repeat': entry.repeat,
      if (entry.notes != null) 'notes': entry.notes,
      if (SyncDates.toFuzzy(entry.startDate) != null)
        'startedAt': SyncDates.toFuzzy(entry.startDate),
      if (SyncDates.toFuzzy(entry.finishDate) != null)
        'completedAt': SyncDates.toFuzzy(entry.finishDate),
    };
    final body = await _gql('''
      mutation (
        \$mediaId: Int, \$status: MediaListStatus, \$scoreRaw: Int,
        \$progress: Int, \$progressVolumes: Int, \$repeat: Int,
        \$notes: String, \$startedAt: FuzzyDateInput,
        \$completedAt: FuzzyDateInput
      ) {
        SaveMediaListEntry(
          mediaId: \$mediaId, status: \$status, scoreRaw: \$scoreRaw,
          progress: \$progress, progressVolumes: \$progressVolumes,
          repeat: \$repeat, notes: \$notes, startedAt: \$startedAt,
          completedAt: \$completedAt
        ) { $_entryFields }
      }
    ''', vars, write: true);
    final saved = body['data']?['SaveMediaListEntry'];
    if (saved is! Map<String, dynamic>) {
      throw SyncRequestFailed(tracker, 200, 'no entry in the answer');
    }
    return parseEntry(saved, isAnime);
  }

  @override
  Future<void> delete(String mediaId,
      {required bool isAnime, int? malId}) async {
    final current = await read(mediaId, isAnime: isAnime);
    final id = int.tryParse(current?.entryId ?? '');
    if (id == null) return;
    await _gql('''
      mutation (\$id: Int) { DeleteMediaListEntry(id: \$id) { deleted } }
    ''', {'id': id}, write: true);
  }

  @override
  Future<String?> findByMalId(int malId, {required bool isAnime}) async {
    final body = await _gql('''
      query (\$mal: Int, \$type: MediaType) {
        Media(idMal: \$mal, type: \$type) { id }
      }
    ''', {'mal': malId, 'type': isAnime ? 'ANIME' : 'MANGA'});
    return body['data']?['Media']?['id']?.toString();
  }

  static SyncEntry parseEntry(Map<String, dynamic> m, bool isAnime) {
    final status = m['status'];
    final score = m['score'];
    return SyncEntry(
      status: status is String
          ? StatusMaps.fromTracker(status, AccountType.anilist, isAnime)
          : null,
      score: score is num ? score.toDouble() : null,
      progress: m['progress'] as int?,
      volumes: isAnime ? null : m['progressVolumes'] as int?,
      startDate: SyncDates.fromFuzzy(m['startedAt']),
      finishDate: SyncDates.fromFuzzy(m['completedAt']),
      repeat: m['repeat'] as int?,
      notes: m['notes'] as String?,
      repeating: status == 'REPEATING',
      entryId: m['id']?.toString(),
    );
  }
}
