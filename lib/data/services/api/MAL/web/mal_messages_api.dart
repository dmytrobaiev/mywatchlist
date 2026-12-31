import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:mywatchlist/data/cache/cachemanager.dart';
import 'package:mywatchlist/ui/features/profile/views/sections/profile_tabs_source.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_client.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_form_submitter.dart';
import 'package:mywatchlist/data/services/api/MAL/web/mal_web_store.dart';
import 'package:mywatchlist/data/services/api/MAL/web/profile_comments_api.dart' show checkWriteAnswer;
import 'package:mywatchlist/data/services/auth/mal_web_session.dart';
import 'package:mywatchlist/data/services/user/user_mal_v2.dart';
import 'package:mywatchlist/ui/features/social/widgets/forum/forum_common.dart' show ForumAvatarPictures;
import 'package:mywatchlist/data/services/api/MAL/web/mal_time_zone.dart';
import 'package:timezone/timezone.dart' as tz;

/// One row of the MAL inbox or sent box (`mymessages.php`).
@immutable
class MalMessage {
  final int id;

  /// The other person: the sender in the inbox, the recipient in the sent box.
  final String counterpart;
  final String subject;

  /// The start of the body, as MAL prints it next to the subject.
  final String preview;

  /// MAL's own date text (`Oct 27, 2026 4:12 PM`, `Today, 9:03 AM`, `5 hours ago`).
  final String? date;
  final bool isRead;

  /// A row of the sent box (read with `&f=1`).
  final bool isSent;

  /// The ids of MAL's Reply link (`go=send&replyid=&threadid=&toname=`), when it has one.
  final int? threadId;
  final int? replyId;

  /// The `box` MAL's delete script posts with the id (`data-json.type`, 1 = inbox).
  final int box;

  /// The other person's picture, when the row shows one.
  final String? avatarUrl;

  /// The id of the row itself (`div#message_<id>`, the `id` MAL's Delete form posts); it is
  /// not the id of the message's page ([id]).
  final int? rowId;

  /// A sent-box row the recipient has not opened yet: false when MAL marks the row `unread`.
  /// MAL marks its sent rows `read` as soon as they are sent (seen 2026-11-20), so `read`
  /// says nothing: null then, and for inbox rows.
  final bool? recipientRead;

  const MalMessage({
    required this.id,
    required this.counterpart,
    required this.subject,
    this.preview = '',
    this.date,
    this.isRead = true,
    this.isSent = false,
    this.threadId,
    this.replyId,
    int? box,
    this.avatarUrl,
    this.recipientRead,
    this.rowId,
  }) : box = box ?? (isSent ? 2 : 1);

  MalMessage copyWith({bool? isRead, int? threadId, int? replyId}) => MalMessage(
        id: id,
        counterpart: counterpart,
        subject: subject,
        preview: preview,
        date: date,
        isRead: isRead ?? this.isRead,
        isSent: isSent,
        threadId: threadId ?? this.threadId,
        replyId: replyId ?? this.replyId,
        box: box,
        avatarUrl: avatarUrl,
        recipientRead: recipientRead,
        rowId: rowId,
      );

  Map<String, Object?> toJson() => {
        'id': id,
        'counterpart': counterpart,
        'subject': subject,
        'preview': preview,
        'date': date,
        'isRead': isRead,
        'isSent': isSent,
        'threadId': threadId,
        'replyId': replyId,
        'box': box,
        'avatarUrl': avatarUrl,
        'recipientRead': recipientRead,
        'rowId': rowId,
      };

  static MalMessage? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final who = json['counterpart'];
    if (id is! int || who is! String) return null;
    String? str(String k) => json[k] is String ? json[k] as String : null;
    int? number(String k) => json[k] is int ? json[k] as int : null;
    return MalMessage(
      id: id,
      counterpart: who,
      subject: str('subject') ?? '',
      preview: str('preview') ?? '',
      date: str('date'),
      isRead: json['isRead'] != false,
      isSent: json['isSent'] == true,
      threadId: number('threadId'),
      replyId: number('replyId'),
      box: number('box'),
      avatarUrl: str('avatarUrl'),
      recipientRead: json['recipientRead'] is bool ? json['recipientRead'] as bool : null,
      rowId: number('rowId'),
    );
  }

  /// The page of this message on MAL.
  String get url => '${MalWebClient.base}/mymessages.php?go=read&id=$id${isSent ? '&f=1' : ''}';
}

/// One page (20 rows) of the inbox or the sent box.
@immutable
class MalMessagesPage {
  final List<MalMessage> messages;

  /// MAL prints "You have 0 messages" (or an empty box).
  final bool isEmpty;

  const MalMessagesPage(this.messages, {this.isEmpty = false});

  int get unread => messages.where((m) => !m.isRead).length;
}

/// One message of a conversation, oldest first.
@immutable
class MalThreadMessage {
  final String sender;
  final String? date;

  /// The body as MAL renders it (HTML from BBCode).
  final String html;
  final bool isMine;

  const MalThreadMessage({required this.sender, required this.html, this.date, this.isMine = false});
}

/// A message read on MAL, with the earlier messages of its thread.
@immutable
class MalMessageThread {
  final String subject;

  /// The other person of the conversation.
  final String counterpart;
  final String? avatarUrl;
  final List<MalThreadMessage> messages;

  /// Reply ids from the page's Reply button; null when MAL offers no reply.
  final int? threadId;
  final int? replyId;

  /// The thread of the "View Message History" link, on a page shown without its history (a
  /// message the user sent, opened without its thread).
  final int? historyThreadId;

  /// The page had MAL's history table.
  final bool hasHistory;

  /// The id of the page of the message answered ([MalMessage.id]), to read the thread again;
  /// [replyId] is the id of its row, which MAL's pages do not take.
  final int? pageId;

  const MalMessageThread({
    required this.subject,
    required this.counterpart,
    required this.messages,
    this.avatarUrl,
    this.threadId,
    this.replyId,
    this.historyThreadId,
    this.hasHistory = true,
    this.pageId,
  });

  bool get canReply => replyId != null && threadId != null;

  MalMessageThread withMessage(MalThreadMessage message) => MalMessageThread(
        subject: subject,
        counterpart: counterpart,
        avatarUrl: avatarUrl,
        messages: [...messages, message],
        threadId: threadId,
        replyId: replyId,
      );
}

/// A user MAL can address a message to: a friend, or a result of MAL's user search.
@immutable
class MalUserSuggestion {
  final String name;
  final String? imageUrl;
  final bool isFriend;

  const MalUserSuggestion(this.name, {this.imageUrl, this.isFriend = false});

  @override
  bool operator ==(Object other) =>
      other is MalUserSuggestion && other.name.toLowerCase() == name.toLowerCase();

  @override
  int get hashCode => name.toLowerCase().hashCode;

  @override
  String toString() => name;
}

// ---------------------------------------------------------------------------------------------
// Parsers (pure, run on a background isolate).

final RegExp _idParam = RegExp(r'[?&](?:amp;)?id=(\d+)');
final RegExp _replyParam = RegExp(r'replyid=(\d+)');
final RegExp _threadParam = RegExp(r'threadid=(\d+)');
final RegExp _tonameParam = RegExp(r'toname=([^&#"' "'" r']+)');
final RegExp _rowId = RegExp(r'^message_(\d+)$');

String _clean(String? s) => (s ?? '').replaceAll(' ', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

String _text(Node? n) => _clean(n?.text);

int? _int(String? s) => s == null ? null : int.tryParse(s);

/// A user picture of MAL's markup (`data-src` of lazy images, then `src`); null for a
/// placeholder (spacer, question mark, inline data).
String? _picture(Element? img) {
  if (img == null) return null;
  for (final key in const ['data-src', 'data-srcset', 'src']) {
    var v = img.attributes[key]?.trim();
    if (v == null || v.isEmpty) continue;
    v = v.split(RegExp(r'\s+')).first;
    if (v.startsWith('data:') || v.endsWith('spacer.gif') || v.contains('questionmark')) continue;
    if (v.startsWith('//')) v = 'https:$v';
    if (v.startsWith('/')) v = '${MalWebClient.base}$v';
    return v;
  }
  return null;
}

/// The user's picture on their MAL profile page (`.user-image img`), or null.
String? parseProfilePicture(String raw) {
  final doc = html.parse(raw);
  return _picture(doc.querySelector('.user-image img') ?? doc.querySelector('.user-profile .user-image img'));
}

/// Not a MAL page (challenge, maintenance, the login form).
bool _isMalPage(Document doc) =>
    doc.querySelector('#content') != null || doc.querySelector('#contentWrapper') != null;

bool _isLoginPage(Document doc) =>
    doc.querySelector('form[action*="login.php"]') != null && doc.querySelector('input[name=password]') != null;

/// Reads one `div.message` row of `mymessages.php` (inbox `spot1`, sent `spot2`), with the
/// selectors MAL's own script binds (`.mym_checkboxes`, `.js-pmessage-delete-message`) and the
/// ones MALClient read (`.mym_user`, `.mym_subject a.subject-link` + `span`, `span.mym_date`,
/// the Reply link of `.mym_actions`).
MalMessage? parseMessageRow(Element row, {required bool sent}) {
  final link = row.querySelector('a.subject-link') ??
      row.querySelector('.mym_subject a[href*="go=read"]') ??
      row.querySelector('a[href*="go=read"]');
  final href = (link?.attributes['href'] ?? '').replaceAll('&amp;', '&');
  final id = _int(_idParam.firstMatch(href)?.group(1)) ??
      _int(_rowId.firstMatch(row.id)?.group(1)) ??
      _int(row.querySelector('.mym_checkboxes input')?.attributes['value']);
  if (id == null) return null;

  final userNode = row.querySelector('.mym_user');
  final counterpart = _text(userNode?.querySelector('a') ?? userNode);
  if (counterpart.isEmpty) return null;

  // The subject is the link's own text; the preview its `span` ("- start of the body").
  var subject = '';
  var preview = '';
  final subjectBox = row.querySelector('.mym_subject');
  if (link != null) {
    subject = _clean(link.nodes.where((n) => n.nodeType == Node.TEXT_NODE).map((n) => n.text).join(' '));
    if (subject.isEmpty) subject = _text(link.querySelector('strong') ?? link.querySelector('.subject'));
  }
  final span = subjectBox?.querySelector('span') ?? link?.querySelector('span');
  preview = _text(span);
  if (subject.isEmpty) subject = _text(link);
  subject = subject.replaceFirst(RegExp(r'\s*-\s*$'), '').trim();
  preview = preview.replaceFirst(RegExp(r'^-\s*'), '').trim();

  final dateNode = row.querySelector('span.mym_date') ?? row.querySelector('.mym_date');
  final date = _text(dateNode);

  int? threadId;
  int? replyId;
  for (final a in row.querySelectorAll('a[href*="replyid"]')) {
    final h = (a.attributes['href'] ?? '').replaceAll('&amp;', '&');
    replyId = _int(_replyParam.firstMatch(h)?.group(1));
    threadId = _int(_threadParam.firstMatch(h)?.group(1));
    if (replyId != null) break;
  }

  int? box;
  final delete = row.querySelector('.js-pmessage-delete-message');
  final json = delete?.attributes['data-json'];
  if (json != null) {
    try {
      final data = jsonDecode(json.replaceAll('&quot;', '"'));
      if (data is Map) box = _int('${data['type']}');
    } on FormatException {
      // MAL's script falls back to box 1 too.
    }
  }

  return MalMessage(
    avatarUrl: _picture(row.querySelector('img')),
    id: id,
    counterpart: counterpart,
    subject: subject,
    preview: preview,
    date: date.isEmpty ? null : date,
    isRead: sent || !row.classes.contains('unread'),
    isSent: sent,
    recipientRead: sent && row.classes.contains('unread') ? false : null,
    rowId: _int(_rowId.firstMatch(row.id)?.group(1)),
    threadId: threadId,
    replyId: replyId,
    box: box,
  );
}

/// The inbox (`?go=&show=`) or the sent box (`?go=sent`). Null when the page is not MAL's
/// messages page (login form, challenge, maintenance).
MalMessagesPage? parseMessagesPage(String raw, {bool sent = false}) {
  final doc = html.parse(raw);
  if (!_isMalPage(doc) || _isLoginPage(doc)) return null;
  final rows = doc.querySelectorAll('div.message');
  final seen = <int>{};
  final out = <MalMessage>[];
  for (final row in rows) {
    if (!row.classes.contains('read') && !row.classes.contains('unread')) continue;
    final m = parseMessageRow(row, sent: sent);
    if (m != null && seen.add(m.id)) out.add(m);
  }
  if (out.isEmpty) {
    // Rows MAL sent but none could be read, or no row without MAL's "0 messages" text: the
    // markup changed, which is an error, not an empty box.
    if (!raw.contains('You have 0 messages')) return null;
    return const MalMessagesPage([], isEmpty: true);
  }
  return MalMessagesPage(out);
}

final DateFormat _malDate = DateFormat('MMM d, yyyy h:mm a', 'en_US');
final DateFormat _malShortDate = DateFormat('MMM d, h:mm a', 'en_US');
final DateFormat _malTime = DateFormat('h:mm a', 'en_US');
final RegExp _ago = RegExp(r'^(\d+)\s+(second|minute|hour|day)s?\s+ago$', caseSensitive: false);

/// MAL's date text as a time, when it can be read (absolute, `Today`/`Yesterday, h:mm a`,
/// `N hours ago`); null otherwise.
///
/// MAL writes its absolute dates in the account's time zone ([zone], by default
/// [MalTimeZone.instance]), not the phone's: they are read there and returned as the phone's
/// local time. Without a known zone they are read as the phone's time.
DateTime? parseMalMessageDate(String? raw, {DateTime? now, tz.Location? zone}) {
  final s = _clean(raw);
  if (s.isEmpty) return null;
  final at = now ?? DateTime.now();
  final z = zone ?? MalTimeZone.instance.location;
  // "Today" and the year of a short date are the account's, in its own zone.
  final here = z == null ? at : tz.TZDateTime.from(at, z);
  DateTime wall(int y, int m, int d, int h, int min) =>
      z == null
          ? DateTime(y, m, d, h, min)
          // The phone's own clock (the timezone package's `local` is UTC unless set).
          : DateTime.fromMillisecondsSinceEpoch(tz.TZDateTime(z, y, m, d, h, min).millisecondsSinceEpoch);
  for (final f in [_malDate, _malShortDate]) {
    try {
      final d = f.parseStrict(s);
      return wall(f == _malShortDate ? here.year : d.year, d.month, d.day, d.hour, d.minute);
    } on FormatException {
      // next format
    }
  }
  final rel = RegExp(r'^(Today|Yesterday),\s*(.+)$', caseSensitive: false).firstMatch(s);
  if (rel != null) {
    try {
      final t = _malTime.parseStrict(rel.group(2)!.trim());
      final today = DateTime(here.year, here.month, here.day);
      final day = rel.group(1)!.toLowerCase() == 'today' ? today : DateTime(today.year, today.month, today.day - 1);
      return wall(day.year, day.month, day.day, t.hour, t.minute);
    } on FormatException {
      return null;
    }
  }
  final ago = _ago.firstMatch(s);
  if (ago != null) {
    final n = int.parse(ago.group(1)!);
    final unit = ago.group(2)!.toLowerCase();
    final d = switch (unit) {
      'second' => Duration(seconds: n),
      'minute' => Duration(minutes: n),
      'hour' => Duration(hours: n),
      _ => Duration(days: n),
    };
    return at.subtract(d);
  }
  return null;
}

String _bodyHtml(Element td) {
  // The cell starts with MAL's header blocks (sender, date, subject); the body follows them.
  final nodes = td.nodes.toList();
  var start = 0;
  while (start < nodes.length) {
    final n = nodes[start];
    final blank = n.nodeType == Node.TEXT_NODE && _clean(n.text).isEmpty;
    final header = n is Element && (n.localName == 'div' || n.localName == 'h2' || n.localName == 'h3');
    if (!blank && !header) break;
    start++;
  }
  if (start >= nodes.length) {
    // Everything is in blocks: the last one is the body.
    final blocks = td.children;
    return blocks.isEmpty ? td.innerHtml.trim() : blocks.last.innerHtml.trim();
  }
  final out = StringBuffer();
  for (final n in nodes.skip(start)) {
    out.write(n is Element ? n.outerHtml : (n is Text ? const HtmlEscape(HtmlEscapeMode.element).convert(n.text) : ''));
  }
  return out.toString().trim();
}

String _norm(String htmlBody) => _clean(html.parseFragment(htmlBody).text).toLowerCase();

/// The text of a message body (HTML) reduced for comparison: tags dropped, spaces folded,
/// lower case. Two copies of one message (thread page, sent locally) give the same key.
///
/// Pictures count too (`[img]` becomes MAL's `<img>`): a message of one picture has a key.
String messageTextKey(String htmlBody) {
  final text = _norm(htmlBody);
  final pictures = RegExp(r'<img\b', caseSensitive: false).allMatches(htmlBody).length;
  return pictureKey(text, pictures);
}

/// [text] followed by a mark for [pictures] pictures (none: [text] alone).
String pictureKey(String text, int pictures) =>
    pictures == 0 ? text : (text.isEmpty ? '[img$pictures]' : '$text [img$pictures]');

/// A `mymessages.php?go=read&id=…[&threadid=…]` page: the message in `td.dialog-text`, the
/// Reply button's ids (`replyid`, `threadid`, `toname` in its `onclick`, as MALClient read
/// them) and the thread in `table.pmessage-message-history` (`td` date, sender, text). [me] is
/// the signed-in user name (own messages are drawn on the other side).
MalMessageThread? parseMessageThread(String raw, {String? subject, String? counterpart, String? me}) {
  final doc = html.parse(raw);
  if (!_isMalPage(doc) || _isLoginPage(doc)) return null;
  final mine = me?.toLowerCase();
  bool isMine(String name) => mine != null && name.toLowerCase() == mine;

  final td = doc.querySelector('td.dialog-text');
  String? sender;
  String? date;
  String? body;
  if (td != null) {
    sender = _text(td.querySelector('a[href*="/profile/"]'));
    if (sender.isEmpty) sender = _text(doc.querySelector('td.dialog-avatar a[href*="/profile/"]'));
    final dateNode = td.querySelector('.lightLink') ?? td.querySelector('small') ?? td.querySelector('.date');
    date = _text(dateNode);
    body = _bodyHtml(td);
  }

  int? threadId;
  int? replyId;
  String? toname;
  for (final e in doc.querySelectorAll('[onclick*="replyid"], a[href*="replyid"]')) {
    final s = (e.attributes['onclick'] ?? e.attributes['href'] ?? '').replaceAll('&amp;', '&');
    replyId = _int(_replyParam.firstMatch(s)?.group(1));
    threadId = _int(_threadParam.firstMatch(s)?.group(1));
    final t = _tonameParam.firstMatch(s)?.group(1);
    if (t != null) toname = Uri.decodeQueryComponent(t);
    if (replyId != null) break;
  }

  int? historyThreadId;
  if (threadId == null) {
    for (final a in doc.querySelectorAll('a[href*="threadid="]')) {
      final h = (a.attributes['href'] ?? '').replaceAll('&amp;', '&');
      historyThreadId = _int(_threadParam.firstMatch(h)?.group(1));
      if (historyThreadId != null) break;
    }
  }

  final history = <MalThreadMessage>[];
  final table = doc.querySelector('table.pmessage-message-history');
  for (final tr in table?.querySelectorAll('tr') ?? const <Element>[]) {
    final tds = tr.querySelectorAll('td');
    if (tds.length < 3) continue;
    final text = tds[2].innerHtml.trim();
    if (_clean(tds[2].text).isEmpty && tds[2].querySelector('img') == null) continue;
    final who = _text(tds[1]);
    history.add(MalThreadMessage(sender: who, date: _text(tds[0]), html: text, isMine: isMine(who)));
  }

  final messages = <MalThreadMessage>[...history];
  if (body != null && body.isNotEmpty) {
    final key = _norm(body);
    final known = history.any((m) => _norm(m.html) == key);
    if (!known) {
      final who = (sender == null || sender.isEmpty) ? (counterpart ?? '') : sender;
      messages.add(MalThreadMessage(
        sender: who,
        date: (date == null || date.isEmpty) ? null : date,
        html: body,
        isMine: isMine(who),
      ));
    }
  }
  if (messages.isEmpty) return null;

  // Oldest first: by date when MAL's texts can all be read, page order otherwise.
  final now = DateTime.now();
  final times = messages.map((m) => parseMalMessageDate(m.date, now: now)).toList();
  if (times.every((t) => t != null)) {
    final indexed = List.generate(messages.length, (i) => i)
      ..sort((a, b) {
        final c = times[a]!.compareTo(times[b]!);
        return c != 0 ? c : a.compareTo(b);
      });
    final sorted = [for (final i in indexed) messages[i]];
    messages
      ..clear()
      ..addAll(sorted);
  }

  final other = toname ??
      counterpart ??
      messages.map((m) => m.sender).firstWhere((s) => s.isNotEmpty && !isMine(s), orElse: () => '');
  final src = _picture(doc.querySelector('td.dialog-avatar img'));
  final pageSubject = _text(doc.querySelector('.dialog-subject') ?? doc.querySelector('td.dialog-text .fw-b'));
  return MalMessageThread(
    subject: (subject != null && subject.isNotEmpty) ? subject : pageSubject,
    counterpart: other,
    avatarUrl: src,
    messages: List.unmodifiable(messages),
    threadId: threadId,
    replyId: replyId,
    historyThreadId: historyThreadId,
    hasHistory: table != null,
  );
}

/// The answer of `POST mymessages.php?go=send`: a redirect or MAL's `goodresult` is a sent
/// message; its `badresult` box (or the form shown again) a refusal, with MAL's text.
void checkSendAnswer(http.Response response) {
  final code = response.statusCode;
  if (code >= 400) throw MalWebActionFailed(statusCode: code);
  if (code >= 300) return;
  final doc = html.parse(response.body);
  final bad = doc.querySelector('.badresult') ?? doc.querySelector('.badresult-text');
  if (bad != null) {
    final text = _text(bad);
    throw MalWebActionFailed(statusCode: code, message: text.isEmpty ? null : text);
  }
  if (doc.querySelector('.goodresult') != null) return;
  if (doc.querySelector('textarea[name=message]') != null) {
    throw MalWebActionFailed(statusCode: code);
  }
}

/// The answer of MAL's Delete form: its redirect back to the boxes, or a page without an error
/// box. A refusal (`badresult`, an error status) throws [MalWebActionFailed].
void checkDeleteAnswer(http.Response response) {
  final code = response.statusCode;
  if (code >= 300 && code < 400) return;
  if (code != 200) throw MalWebActionFailed(message: 'MAL answered $code');
  final bad = RegExp(r'class="[^"]*\bbadresult\b[^"]*"[^>]*>([\s\S]*?)</div>').firstMatch(response.body);
  if (bad != null) {
    throw MalWebActionFailed(message: html.parseFragment(bad.group(1)!).text?.trim());
  }
}

/// MAL's answer to a form sent through [MalWebFormSubmitter] could not be read as sent nor as
/// refused: the message may have gone, so the user checks the sent box before sending again.
class MalWebSendUnconfirmed implements Exception {
  const MalWebSendUnconfirmed();
  @override
  String toString() => 'MalWebSendUnconfirmed';
}

/// MAL's answer page to a form sent through [MalWebFormSubmitter]. Sent: MAL's `goodresult`
/// box, or a redirect to a messages page that is not the form (the sent box, the inbox, the
/// thread). Refused: its `badresult` box (with MAL's text), or the form shown again. Anything
/// else at the compose address is [MalWebSendUnconfirmed], never taken for a sent message.
/// Without an address (some WebViews give none), a page without the form counts as sent.
void checkSendPage(MalWebFormResult result) {
  final doc = html.parse(result.html);
  final bad = doc.querySelector('.badresult') ?? doc.querySelector('.badresult-text');
  if (bad != null) {
    final text = _text(bad);
    throw MalWebActionFailed(message: text.isEmpty ? null : text);
  }
  if (doc.querySelector('.goodresult') != null) return;
  if (doc.querySelector('textarea[name=message]') != null) throw const MalWebActionFailed();
  final url = result.url;
  if (url == null) return;
  // The inbox, the sent box or a thread: MAL redirected after sending.
  final host = url.host.toLowerCase();
  final onMal = host.isEmpty || host == 'myanimelist.net' || host == 'www.myanimelist.net';
  if (onMal && url.path == '/mymessages.php' && url.queryParameters['go'] != 'send') return;
  throw const MalWebSendUnconfirmed();
}

/// The users of MAL's `/search/prefix.json?type=user` answer.
List<MalUserSuggestion> parseUserPrefix(String raw) {
  final out = <MalUserSuggestion>[];
  try {
    final json = jsonDecode(raw);
    final categories = json is Map ? json['categories'] : null;
    if (categories is! List) return out;
    for (final c in categories) {
      if (c is! Map || c['type'] != 'user' || c['items'] is! List) continue;
      for (final item in c['items'] as List) {
        if (item is! Map) continue;
        final name = item['name'];
        if (name is! String || name.isEmpty) continue;
        final image = item['image_url'];
        out.add(MalUserSuggestion(
          name,
          imageUrl: image is String && !image.contains('kaomoji') ? image : null,
        ));
      }
    }
  } on FormatException {
    // Not JSON: no suggestion.
  }
  return out;
}

/// `Re: ` once, as MAL's reply form writes it.
String replySubject(String subject) {
  final s = subject.trim();
  return RegExp(r'^re\s*:', caseSensitive: false).hasMatch(s) ? s : 'Re: $s';
}

/// The body as typed: BBCode and line breaks go to MAL unchanged (it renders them); only the
/// line ends are made uniform and the outer blank lines dropped.
String messageBody(String text) => text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();

// ---------------------------------------------------------------------------------------------

/// MAL private messages through the website (`mymessages.php`), with the website session of
/// `mal-session`. Every call needs the session; a login redirect marks it expired
/// ([MalWebSessionExpired]).
class MalMessagesApi {
  MalMessagesApi({
    MalWebClient? client,
    Future<List<MalUserSuggestion>> Function(String me)? friends,
    MalWebFormSubmitter? submitter,
    MalUserPictures? pictures,
  })  : _clientOverride = client,
        _friendsOverride = friends,
        _submitterOverride = submitter,
        _picturesOverride = pictures;

  static MalMessagesApi instance = MalMessagesApi();

  final MalWebClient? _clientOverride;
  final Future<List<MalUserSuggestion>> Function(String me)? _friendsOverride;
  MalWebClient get client => _clientOverride ?? MalWebClient.instance;

  final MalWebFormSubmitter? _submitterOverride;

  /// Sends MAL's message form from its own page (reCAPTCHA v3 protects it).
  MalWebFormSubmitter get submitter => _submitterOverride ?? MalWebFormSubmitter.instance;

  final MalUserPictures? _picturesOverride;

  /// The pictures of the people in the boxes and threads.
  MalUserPictures get pictures => _picturesOverride ?? MalUserPictures.instance;

  /// Starts reading the pictures of [messages]' people (their rows' own first).
  void prefetchPictures(Iterable<MalMessage> messages) => pictures.prefetch(
        messages.map((m) => m.counterpart),
        known: {for (final m in messages) if (m.avatarUrl != null) m.counterpart: m.avatarUrl},
      );

  static const int pageSize = 20;

  /// The section of [MalWebStore] holding the inbox's first page.
  static const String inboxSection = 'pm_inbox';

  /// The inbox's first page as last read (by the app or the background job), or empty.
  static List<MalMessage> savedInbox() {
    final saved = MalWebStore.instance.read(inboxSection);
    return saved is List ? [...saved.map(MalMessage.fromJson).whereType<MalMessage>()] : const [];
  }

  /// Unread messages of the inbox's first page (MAL lists unread first), for a badge.
  static final ValueNotifier<int> unread = ValueNotifier<int>(0);

  /// Unread messages opened or deleted since the inbox was last read: each one lowers
  /// [unread] once, however often its thread is refreshed.
  final Set<int> _readSinceInbox = {};

  void _markRead(MalMessage message) {
    if (message.isRead || !_readSinceInbox.add(message.id)) return;
    if (unread.value > 0) unread.value = unread.value - 1;
  }

  /// Tests parse on the calling isolate (`compute` needs a real event loop).
  @visibleForTesting
  static bool parseInline = false;

  Future<R> _parse<R>(R Function(String) parser, String body) =>
      parseInline ? Future.value(parser(body)) : compute(parser, body);

  MalWebSession get _session => client.session;

  /// The signed-in MAL user name.
  String? get me => _session.username ?? UserMalV2.instance.username;

  Future<void> _requireSession() async {
    await _session.ensureLoaded();
    if (!_session.isConnected) throw const MalWebNoSession();
  }

  String _ok(http.Response response, String path) {
    if (response.statusCode != 200) {
      throw http.ClientException('MAL answered ${response.statusCode}', Uri.parse(path));
    }
    return response.body;
  }

  Future<MalMessagesPage> _box(String path, {required bool sent}) async {
    await _requireSession();
    // The dates of the page are in the account's time zone.
    await MalTimeZone.instance.ensure();
    final response = await client.get(path);
    final body = _ok(response, path);
    final page = await _parse(sent ? _parseSent : _parseInbox, body);
    if (page == null) throw const FormatException('Not the MAL messages page');
    return page;
  }

  /// One inbox page from [offset] (`?go=&show=`, 20 rows).
  Future<MalMessagesPage> inbox({int offset = 0}) async {
    final page = await _box('/mymessages.php?go=&show=$offset', sent: false);
    if (offset == 0) {
      unread.value = page.unread;
      _readSinceInbox.clear();
      // For the notifications tab, the badges and the chats, at once next time.
      MalWebStore.instance.write(inboxSection, [for (final m in page.messages) m.toJson()]);
    }
    return page;
  }

  /// One sent-box page from [offset].
  Future<MalMessagesPage> sent({int offset = 0}) =>
      _box('/mymessages.php?go=sent${offset > 0 ? '&show=$offset' : ''}', sent: true);

  /// Reads [message] (MAL marks it read) with the earlier messages of its thread.
  Future<MalMessageThread> thread(MalMessage message) async {
    await _requireSession();
    await MalTimeZone.instance.ensure();
    final thread = message.threadId;
    final path = '/mymessages.php?go=read&id=${message.id}'
        '${message.isSent ? '&f=1' : ''}${thread != null ? '&threadid=$thread' : ''}';
    final response = await client.get(path);
    final body = _ok(response, path);
    final me = this.me;
    final parsed = await _parse(
      (String b) => parseMessageThread(b, subject: message.subject, counterpart: message.counterpart, me: me),
      body,
    );
    if (parsed == null) throw const FormatException('Not a MAL message page');
    _markRead(message);
    // A message the user sent, opened without its thread, comes without its history: MAL's
    // "View Message History" link gives the thread, read once more.
    final history = parsed.historyThreadId;
    if (!parsed.hasHistory && thread == null && history != null) {
      try {
        return await this.thread(message.copyWith(threadId: history));
      } catch (_) {
        return parsed;
      }
    }
    return parsed;
  }

  /// The fields of MAL's message form (`subject`, `message`, `action_type` empty = Send, as
  /// opposed to `preview`). The form is MAL's `recaptcha-form`: its script adds the reCAPTCHA
  /// v3 token and `csrf_token` itself.
  static MalWebForm messageForm(String path, {required String subject, required String body, String? to}) =>
      MalWebForm(
        page: Uri.parse('${MalWebClient.base}$path'),
        fields: {
          if (to != null) 'toname': to,
          'subject': subject,
          'message': messageBody(body),
          'action_type': '',
        },
        required: const {'subject', 'message'},
      );

  /// Sends a new message to [to] through MAL's compose page (`go=send&toname=`).
  Future<void> send({required String to, required String subject, required String body}) async {
    await _requireSession();
    final name = to.trim();
    final path = '/mymessages.php?go=send&toname=${Uri.encodeQueryComponent(name)}';
    final result = await submitter.submit(messageForm(path, subject: subject.trim(), body: body, to: name));
    checkSendPage(result);
  }

  /// Replies in [thread] through MAL's reply page (`replyid`, `threadid`, `toname`).
  Future<void> reply(MalMessageThread thread, String body) async {
    final replyId = thread.replyId;
    final threadId = thread.threadId;
    if (replyId == null || threadId == null) throw const MalWebActionFailed();
    await _requireSession();
    final to = Uri.encodeQueryComponent(thread.counterpart);
    final path = '/mymessages.php?go=send&replyid=$replyId&threadid=$threadId&toname=$to';
    final result = await submitter.submit(messageForm(path, subject: replySubject(thread.subject), body: body));
    checkSendPage(result);
  }

  /// Deletes [message] from its box with the Delete form of its MAL page
  /// (`POST mymessages.php?go=delete` for the inbox, `go=deletesent` for the sent box, `id` =
  /// the row id). A row read without its own id falls back on MAL's AJAX delete.
  Future<void> delete(MalMessage message) async {
    await _requireSession();
    final rowId = message.rowId;
    if (rowId == null) {
      final response = await client.postForm(
        '/includes/ajax.inc.php?t=75',
        {'id': '${message.id}', 'box': '${message.box}'},
        referer: '${MalWebClient.base}/mymessages.php${message.isSent ? '?go=sent' : ''}',
      );
      checkWriteAnswer(response);
    } else {
      final response = await client.postForm(
        '/mymessages.php?go=${message.isSent ? 'deletesent' : 'delete'}',
        {'id': '$rowId'},
        referer: message.url,
      );
      checkDeleteAnswer(response);
    }
    _markRead(message);
  }

  List<MalUserSuggestion>? _friends;
  String? _friendsOf;

  /// The signed-in user's friends (first page of MAL's friends list), kept for the session.
  Future<List<MalUserSuggestion>> friends() async {
    final me = this.me;
    if (me == null || me.isEmpty) return const [];
    if (_friendsOf == me && _friends != null) return _friends!;
    final List<MalUserSuggestion> list;
    final override = _friendsOverride;
    if (override != null) {
      list = await override(me);
    } else {
      final page = await ProfileTabsSource.friends(me);
      list = [
        for (final f in page.friends) MalUserSuggestion(f.username, imageUrl: f.imageUrl, isFriend: true),
      ];
    }
    _friends = list;
    _friendsOf = me;
    return list;
  }

  /// MAL's user search (`/search/prefix.json?type=user`, the one its compose field uses).
  Future<List<MalUserSuggestion>> searchUsers(String keyword) async {
    final q = keyword.trim();
    if (q.length < 3) return const [];
    final path = '/search/prefix.json?type=user&keyword=${Uri.encodeQueryComponent(q)}&v=1';
    final response = await client.get(path, withSession: false);
    if (response.statusCode != 200) return const [];
    return _parse(parseUserPrefix, response.body);
  }
}

/// MAL user pictures by name, for the message rows (MAL's inbox has none): read from each
/// user's public profile page (no session, its own queue so the messages are never held
/// behind it), kept for 7 days, and published to [ForumAvatarPictures].
class MalUserPictures {
  MalUserPictures({
    Future<http.Response> Function(Uri url)? fetch,
    Future<String?> Function(String name)? readCache,
    Future<void> Function(String name, String url)? writeCache,
    this.gap = const Duration(milliseconds: 400),
  })  : _fetch = fetch ?? _get,
        _readCache = readCache ?? _cacheRead,
        _writeCache = writeCache ?? _cacheWrite;

  static MalUserPictures instance = MalUserPictures();

  static const String cacheService = 'mal-user-picture';

  final Future<http.Response> Function(Uri url) _fetch;
  final Future<String?> Function(String name) _readCache;
  final Future<void> Function(String name, String url) _writeCache;
  final Duration gap;

  final Map<String, Future<String?>> _known = {};
  Future<void> _queue = Future.value();

  static Future<http.Response> _get(Uri url) => http.get(url, headers: {
        'User-Agent': MalWebClient.userAgent,
        'Accept-Language': 'en-US,en;q=0.9',
      }).timeout(const Duration(seconds: 15));

  static Future<String?> _cacheRead(String name) =>
      CacheManager.instance.getValueForServiceAutoExpire(cacheService, name, 7 * 24 * 60 * 60);

  static Future<void> _cacheWrite(String name, String url) =>
      CacheManager.instance.setValueForServiceAutoExpireIn(cacheService, name, url);

  /// [name]'s picture (null when the profile has none or cannot be read). Asked once per name.
  Future<String?> of(String name) {
    final key = name.trim().toLowerCase();
    if (key.isEmpty) return Future.value();
    return _known.putIfAbsent(key, () => _resolve(name.trim(), key));
  }

  /// Resolves the pictures of [names] in the background; [known] are pictures already read
  /// from MAL's markup (name to URL).
  void prefetch(Iterable<String> names, {Map<String, String?> known = const {}}) {
    known.forEach((name, url) {
      if (url == null || url.isEmpty) return;
      ForumAvatarPictures.remember(name, url);
      _known.putIfAbsent(name.trim().toLowerCase(), () => Future.value(url));
    });
    for (final name in names) {
      if (ForumAvatarPictures.lookup(name) != null) continue;
      unawaited(of(name).then((url) => ForumAvatarPictures.remember(name, url), onError: (_) {}));
    }
  }

  Future<String?> _resolve(String name, String key) async {
    try {
      final cached = await _readCache(key);
      if (cached != null && cached.isNotEmpty) return cached;
    } catch (_) {
      // No cache: read the profile.
    }
    final done = Completer<String?>();
    _queue = _queue.then((_) async {
      try {
        final response = await _fetch(Uri.parse('${MalWebClient.base}/profile/${Uri.encodeComponent(name)}'));
        final url = response.statusCode != 200
            ? null
            : MalMessagesApi.parseInline
                ? parseProfilePicture(response.body)
                : await compute(parseProfilePicture, response.body);
        if (url != null) {
          try {
            await _writeCache(key, url);
          } catch (_) {
            // Kept in memory only.
          }
        }
        done.complete(url);
      } catch (_) {
        done.complete(null);
      }
      if (gap > Duration.zero) await Future<void>.delayed(gap);
    });
    return done.future;
  }

  @visibleForTesting
  void reset() => _known.clear();
}

MalMessagesPage? _parseInbox(String raw) => parseMessagesPage(raw);
MalMessagesPage? _parseSent(String raw) => parseMessagesPage(raw, sent: true);
