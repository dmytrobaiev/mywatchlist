import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mywatchlist/data/services/api/MAL/mal_api.dart';
import 'package:mywatchlist/data/services/api/MAL/mal_connect.dart' show MalSessionExpired;
import 'package:mywatchlist/data/services/list_export/mal_xml.dart';

/// The entries of a MyAnimeList export file (also what other trackers write in the same
/// format), ready to send to the list API.
class MalXmlDocument {
  const MalXmlDocument({
    this.anime = const [],
    this.manga = const [],
    this.invalid = 0,
  });

  final List<MalXmlEntry> anime;
  final List<MalXmlEntry> manga;

  /// Entries the file holds that cannot be imported (no id or no status).
  final int invalid;

  int get length => anime.length + manga.length;
  bool get isEmpty => length == 0;
}

/// Reads MyAnimeList export XML with a CDATA-safe single-pass scanner.
class MalXmlReader {
  const MalXmlReader._();

  /// Maximum uncompressed XML payload size accepted by [decodeBytes] (50 MB).
  static const int maxDecodedBytes = 50 * 1024 * 1024;

  /// Text of an export file; gzip (`.xml.gz`, what MAL's own export gives) is unpacked
  /// with a strict 50 MB streaming cap to prevent gzip-bomb OOMs.
  static String decodeBytes(Uint8List bytes) {
    final List<int> raw;
    if (bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
      final out = _BoundedBytesSink(maxDecodedBytes);
      final input = gzip.decoder.startChunkedConversion(out);
      const chunkSize = 64 * 1024;
      var failed = false;
      try {
        for (var offset = 0; offset < bytes.length; offset += chunkSize) {
          final end = offset + chunkSize < bytes.length ? offset + chunkSize : bytes.length;
          input.add(Uint8List.sublistView(bytes, offset, end));
        }
        input.close();
      } catch (_) {
        failed = true;
        rethrow;
      } finally {
        if (failed) {
          out.ignoreFurtherData = true;
          try {
            input.close();
          } catch (_) {}
        }
      }
      raw = out.takeBytes();
    } else {
      if (bytes.length > maxDecodedBytes) {
        throw const FormatException('Export file exceeds 50 MB limit');
      }
      raw = bytes;
    }
    return utf8.decode(raw, allowMalformed: true);
  }

  /// Parses [xml]; throws [FormatException] when it is not a MyAnimeList export.
  static MalXmlDocument parse(String xml) {
    final anime = <MalXmlEntry>[];
    final manga = <MalXmlEntry>[];
    var invalid = 0;
    var hasRoot = false;

    String? entryKind;
    Map<String, StringBuffer>? fields;
    String? currentField;
    StringBuffer? activeBuffer;

    final len = xml.length;
    var pos = 0;
    while (pos < len) {
      final lt = xml.indexOf('<', pos);
      if (lt == -1) {
        if (activeBuffer != null) {
          activeBuffer.write(_entities(xml.substring(pos)));
        }
        break;
      }
      if (lt > pos) {
        if (activeBuffer != null) {
          activeBuffer.write(_entities(xml.substring(pos, lt)));
        }
        pos = lt;
      }

      if (xml.startsWith('<![CDATA[', pos)) {
        final end = xml.indexOf(']]>', pos + 9);
        if (end == -1) {
          activeBuffer?.write(xml.substring(pos + 9));
          break;
        }
        activeBuffer?.write(xml.substring(pos + 9, end));
        pos = end + 3;
        continue;
      }

      if (xml.startsWith('<!--', pos)) {
        final end = xml.indexOf('-->', pos + 4);
        pos = end == -1 ? len : end + 3;
        continue;
      }

      if (xml.startsWith('<?', pos)) {
        final end = xml.indexOf('?>', pos + 2);
        pos = end == -1 ? len : end + 2;
        continue;
      }

      if (xml.startsWith('<!', pos)) {
        final end = xml.indexOf('>', pos + 2);
        pos = end == -1 ? len : end + 1;
        continue;
      }

      if (xml.startsWith('</', pos)) {
        final gt = xml.indexOf('>', pos + 2);
        if (gt == -1) break;
        final name = xml.substring(pos + 2, gt).trim();
        pos = gt + 1;

        if (currentField != null && name == currentField) {
          currentField = null;
          activeBuffer = null;
        } else if (entryKind != null && name == entryKind) {
          final isAnime = entryKind == 'anime';
          final entry = _entryFromFields(fields!, isAnime);
          if (entry == null) {
            invalid++;
          } else if (isAnime) {
            anime.add(entry);
          } else {
            manga.add(entry);
          }
          entryKind = null;
          fields = null;
          currentField = null;
          activeBuffer = null;
        }
        continue;
      }

      final gt = xml.indexOf('>', pos + 1);
      if (gt == -1) break;
      final inside = xml.substring(pos + 1, gt).trim();
      pos = gt + 1;
      if (inside.isEmpty) continue;

      final selfClosing = inside.endsWith('/');
      final header = selfClosing ? inside.substring(0, inside.length - 1).trim() : inside;
      final name = _tagName(header);
      if (name.isEmpty) continue;

      if (name == 'myanimelist') {
        hasRoot = true;
      } else if (hasRoot && entryKind == null && (name == 'anime' || name == 'manga')) {
        if (selfClosing) {
          invalid++;
        } else {
          entryKind = name;
          fields = <String, StringBuffer>{};
        }
      } else if (entryKind != null && currentField == null) {
        if (selfClosing) {
          fields!.putIfAbsent(name, StringBuffer.new);
        } else {
          currentField = name;
          if (fields!.containsKey(name)) {
            activeBuffer = null;
          } else {
            activeBuffer = fields[name] = StringBuffer();
          }
        }
      }
    }

    if (!hasRoot) {
      throw const FormatException('not a MyAnimeList export');
    }
    return MalXmlDocument(anime: anime, manga: manga, invalid: invalid);
  }

  static String _tagName(String header) {
    for (var i = 0; i < header.length; i++) {
      final code = header.codeUnitAt(i);
      if (code == 0x20 || code == 0x09 || code == 0x0A || code == 0x0D) {
        return header.substring(0, i);
      }
    }
    return header;
  }

  /// Same as [parse], off the UI isolate when the file is big.
  static Future<MalXmlDocument> parseAsync(String xml) =>
      xml.length > 200 * 1024 ? compute(parse, xml) : Future.value(parse(xml));

  static MalXmlEntry? _entryFromFields(Map<String, StringBuffer> fields, bool isAnime) {
    String? field(String name) => fields[name]?.toString().trim();

    final id = int.tryParse(field(isAnime ? 'series_animedb_id' : 'manga_mangadb_id') ?? '') ?? 0;
    final status = statusOf(field('my_status'), isAnime: isAnime);
    if (id <= 0 || status == null) return null;
    int number(String? v, int max) => (int.tryParse(v ?? '') ?? 0).clamp(0, max);
    final tags = (field('my_tags') ?? '')
        .split(',')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .toList();
    return MalXmlEntry(
      id: id,
      isAnime: isAnime,
      title: field(isAnime ? 'series_title' : 'manga_title') ?? '',
      status: status,
      score: number(field('my_score'), 10),
      progress: number(field(isAnime ? 'my_watched_episodes' : 'my_read_chapters'), 100000),
      volumesRead: isAnime ? 0 : number(field('my_read_volumes'), 100000),
      repeating: _flag(field(isAnime ? 'my_rewatching' : 'my_rereading')),
      timesRepeated: number(field(isAnime ? 'my_times_watched' : 'my_times_read'), 100000),
      repeatValue: valueOf(field(isAnime ? 'my_rewatch_value' : 'my_reread_value')),
      priority: priorityOf(field('my_priority')),
      startDate: apiDate(field('my_start_date')),
      finishDate: apiDate(field('my_finish_date')),
      tags: tags,
      comments: field('my_comments') ?? '',
    );
  }

  static bool _flag(String? v) => v == '1' || v?.toLowerCase() == 'true';

  static String _entities(String s) => s.replaceAllMapped(
        RegExp(r'&(#x[0-9a-fA-F]+|#\d+|amp|lt|gt|quot|apos);'),
        (m) {
          final e = m.group(1)!;
          switch (e) {
            case 'amp':
              return '&';
            case 'lt':
              return '<';
            case 'gt':
              return '>';
            case 'quot':
              return '"';
            case 'apos':
              return "'";
          }
          final code = e.startsWith('#x')
              ? int.tryParse(e.substring(2), radix: 16)
              : int.tryParse(e.substring(1));
          return code == null || code <= 0 || code > 0x10FFFF ? m.group(0)! : String.fromCharCode(code);
        },
      );

  /// API status of an export status (word or MAL's number), null when unknown.
  static String? statusOf(String? value, {required bool isAnime}) {
    final v = (value ?? '').toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
    final planned = isAnime ? 'plan_to_watch' : 'plan_to_read';
    final current = isAnime ? 'watching' : 'reading';
    return switch (v) {
      '1' || 'watching' || 'reading' || 'currentlywatching' || 'currentlyreading' => current,
      '2' || 'completed' => 'completed',
      '3' || 'onhold' => 'on_hold',
      '4' || 'dropped' => 'dropped',
      '6' || 'plantowatch' || 'plantoread' => planned,
      _ => null,
    };
  }

  /// 0 low, 1 medium, 2 high.
  static int priorityOf(String? value) => switch ((value ?? '').toLowerCase()) {
        '1' || 'medium' => 1,
        '2' || 'high' => 2,
        _ => 0,
      };

  /// Rewatch value 0 to 5, from MAL's word or number.
  static int valueOf(String? value) => switch ((value ?? '').toLowerCase().trim()) {
        '1' || 'very low' => 1,
        '2' || 'low' => 2,
        '3' || 'medium' => 3,
        '4' || 'high' => 4,
        '5' || 'very high' => 5,
        _ => 0,
      };

  /// An export date as the API takes it (`0000-00-00` is none, `2020-00-00` is `2020`).
  static String? apiDate(String? value) {
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value ?? '');
    if (m == null || m.group(1) == '0000') return null;
    if (m.group(2) == '00') return m.group(1);
    if (m.group(3) == '00') return '${m.group(1)}-${m.group(2)}';
    return value;
  }
}

/// What an import did.
class MalXmlImportResult {
  const MalXmlImportResult({
    required this.saved,
    required this.skipped,
    required this.failed,
    required this.total,
    this.cancelled = false,
    this.sessionExpired = false,
  });

  /// Entries written to the list.
  final int saved;

  /// Entries left alone because they were already in the list.
  final int skipped;

  /// Entries MAL refused (a title that no longer exists, a network error).
  final int failed;
  final int total;
  final bool cancelled;

  /// The import stopped because the MAL session ended.
  final bool sessionExpired;
}

typedef MalXmlSaveAnime = Future<void> Function(MalXmlEntry entry);
typedef MalXmlSaveManga = Future<void> Function(MalXmlEntry entry);

/// Writes the entries of a [MalXmlDocument] to the signed-in MAL list, one list update each
/// (`PUT my_list_status`), paced and retried on a rate limit.
class MalXmlImporter {
  MalXmlImporter({
    MalXmlSaveAnime? saveAnime,
    MalXmlSaveManga? saveManga,
    Future<http.Response> Function(String url)? get,
    Future<void> Function(Duration)? pause,
    this.gap = const Duration(milliseconds: 250),
    this.retries = 3,
  })  : _saveAnime = saveAnime ?? _defaultSaveAnime,
        _saveManga = saveManga ?? _defaultSaveManga,
        _get = get ?? MalApi.authorizedGet,
        _pause = pause ?? Future.delayed;

  final MalXmlSaveAnime _saveAnime;
  final MalXmlSaveManga _saveManga;
  final Future<http.Response> Function(String url) _get;
  final Future<void> Function(Duration) _pause;

  /// Wait between two writes.
  final Duration gap;

  /// Extra tries of a write that hit a rate limit or a network error.
  final int retries;

  static Future<void> _defaultSaveAnime(MalXmlEntry e) async {
    await MalApi().saveAnimeListStatus(
      animeId: e.id,
      status: e.status,
      score: e.score,
      numWatchedEpisodes: e.progress,
      isRewatching: e.repeating,
      numTimesRewatched: e.timesRepeated,
      rewatchValue: e.repeatValue,
      priority: e.priority,
      tags: e.tags.join(','),
      comments: e.comments,
      startDate: e.startDate,
      finishDate: e.finishDate,
    );
  }

  static Future<void> _defaultSaveManga(MalXmlEntry e) async {
    await MalApi().saveMangaListStatus(
      mangaId: e.id,
      status: e.status,
      score: e.score,
      numChaptersRead: e.progress,
      numVolumesRead: e.volumesRead,
      isRereading: e.repeating,
      numTimesReread: e.timesRepeated,
      rereadValue: e.repeatValue,
      priority: e.priority,
      tags: e.tags.join(','),
      comments: e.comments,
      startDate: e.startDate,
      finishDate: e.finishDate,
    );
  }

  static MalXmlPage _parsePageInput((String, bool) input) =>
      MalXmlExporter.parsePage(input.$1, isAnime: input.$2);

  /// Ids already in the signed-in user's list.
  Future<Set<int>> existingIds({required bool isAnime}) async {
    final ids = <int>{};
    var offset = 0;
    while (true) {
      final url = '${MalApi.userBaseEndPoint}/@me/${isAnime ? 'animelist' : 'mangalist'}'
          '?fields=id&limit=${MalXmlExporter.pageSize}&offset=$offset&nsfw=1';
      final response = await _get(url);
      if (response.statusCode == 401 && MalApi.sessionExpired.value) {
        throw const MalSessionExpired();
      }
      if (response.statusCode != 200) throw MalXmlExportError(response.statusCode);
      final input = (response.body, isAnime);
      final page = response.body.length > 32 * 1024
          ? await compute(_parsePageInput, input)
          : _parsePageInput(input);
      ids.addAll(page.entries.map((e) => e.id));
      if (!page.hasNext || page.entries.isEmpty) break;
      offset += MalXmlExporter.pageSize;
    }
    return ids;
  }

  static final RegExp _httpStatusPattern = RegExp(
    r'(?:\bstatus(?:\s+code)?\s*[:=]|\bHTTP(?:/\d(?:\.\d)?)?)\s*(\d{3})\b',
    caseSensitive: false,
  );

  static bool _isRetryableStatus(int code) => code == 429 || (code >= 500 && code < 600);

  static int? _extractHttpStatusCode(Object e) {
    if (e is MalXmlExportError) return e.statusCode;
    final m = _httpStatusPattern.firstMatch(e.toString());
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  bool _worthRetrying(Object e) {
    if (e is SocketException || e is TimeoutException || e is http.ClientException) {
      return true;
    }
    final status = _extractHttpStatusCode(e);
    return status != null && _isRetryableStatus(status);
  }

  /// Imports [doc]. With [overwrite] false, titles already in the list are left alone.
  /// [onProgress] gets (done, total); [isCancelled] is polled between writes.
  Future<MalXmlImportResult> run(
    MalXmlDocument doc, {
    required bool overwrite,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final total = doc.length;
    var done = 0, saved = 0, skipped = 0, failed = 0;
    MalXmlImportResult result({bool cancelled = false, bool expired = false}) =>
        MalXmlImportResult(
          saved: saved,
          skipped: skipped,
          failed: failed,
          total: total,
          cancelled: cancelled,
          sessionExpired: expired,
        );
    try {
      for (final isAnime in [true, false]) {
        final entries = isAnime ? doc.anime : doc.manga;
        if (entries.isEmpty) continue;
        final existing = overwrite ? const <int>{} : await existingIds(isAnime: isAnime);
        for (final entry in entries) {
          if (isCancelled?.call() ?? false) return result(cancelled: true);
          if (existing.contains(entry.id)) {
            skipped++;
          } else if (await _write(entry)) {
            saved++;
            await _pause(gap);
          } else {
            failed++;
          }
          onProgress?.call(++done, total);
        }
      }
    } on MalSessionExpired {
      return result(expired: true);
    }
    return result();
  }

  Future<bool> _write(MalXmlEntry entry) async {
    for (var attempt = 0;; attempt++) {
      try {
        await (entry.isAnime ? _saveAnime(entry) : _saveManga(entry));
        return true;
      } on MalSessionExpired {
        rethrow;
      } catch (e) {
        if (attempt >= retries || !_worthRetrying(e)) {
          debugPrint('MAL XML import: ${entry.id} refused: $e');
          return false;
        }
        await _pause(Duration(seconds: 2 << attempt));
      }
    }
  }
}

class _BoundedBytesSink implements Sink<List<int>> {
  _BoundedBytesSink(this.maxBytes);

  final int maxBytes;
  final BytesBuilder _builder = BytesBuilder(copy: false);
  bool ignoreFurtherData = false;

  Uint8List takeBytes() => _builder.takeBytes();

  @override
  void add(List<int> data) {
    if (ignoreFurtherData) return;
    if (_builder.length + data.length > maxBytes) {
      throw const FormatException('Export file exceeds 50 MB limit');
    }
    _builder.add(data);
  }

  @override
  void close() {}
}
