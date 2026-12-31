import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:mywatchlist/ui/core/utils/web_launcher.dart';

/// Converts bare `https://myanimelist.net/<category>/<id>` links inside user
/// content (forum posts, reviews, profile bios, comments, stack descriptions)
/// into concise clickable links using the `"category, id"` pattern (e.g.
/// `https://myanimelist.net/stacks/32405` -> `stacks, 32405`), while preserving
/// custom author-supplied anchor labels.
abstract final class MalContentLinkifier {
  static final RegExp _bareMalUrlRe = RegExp(
    r'https?://(?:[a-z0-9-]+\.)?myanimelist\.net/[^\s<>"\x27\]]+',
    caseSensitive: false,
  );

  static final RegExp _anchorRe = RegExp(
    r'<a\b([^>]*\bhref\s*=\s*(?:"([^"]*)"|\x27([^\x27]*)\x27)[^>]*)>([\s\S]*?)</a>',
    caseSensitive: false,
  );

  static final RegExp _skipBlockRe = RegExp(
    r'<(a|pre|code|script|style)\b[^>]*>[\s\S]*?</\1>|<[^>]+>',
    caseSensitive: false,
  );

  /// Strips trailing sentence punctuation that is not part of a URL.
  static ({String url, String trailing}) splitTrailingPunctuation(String raw) {
    var end = raw.length;
    while (end > 0) {
      final ch = raw[end - 1];
      if (ch == '.' ||
          ch == ',' ||
          ch == ';' ||
          ch == ':' ||
          ch == '!' ||
          ch == '?' ||
          ch == '"' ||
          ch == "'") {
        end--;
      } else if (ch == ')') {
        final slice = raw.substring(0, end);
        final opens = '('.allMatches(slice).length;
        final closes = ')'.allMatches(slice).length;
        if (closes > opens) {
          end--;
        } else {
          break;
        }
      } else {
        break;
      }
    }
    return (url: raw.substring(0, end), trailing: raw.substring(end));
  }

  /// Formats a recognized `myanimelist.net` URL as `"category, id"` (lowercase),
  /// or returns `null` if the URL is not a recognized MAL entity link.
  static String? labelForUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return null;
    return labelForUri(uri);
  }

  static String? labelForUri(Uri uri) {
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    final host = uri.host.toLowerCase();
    if (host != 'myanimelist.net' && !host.endsWith('.myanimelist.net')) {
      return null;
    }
    final segments =
        uri.path.split('/').where((segment) => segment.isNotEmpty).toList();
    if (segments.isEmpty) return null;

    final first = segments[0].toLowerCase();
    switch (first) {
      case 'stacks':
      case 'anime':
      case 'manga':
      case 'character':
      case 'people':
      case 'featured':
      case 'news':
        if (segments.length >= 2) {
          final id = int.tryParse(segments[1]);
          if (id != null && id > 0) return '$first, $id';
        }
        return null;
      case 'profile':
        if (segments.length >= 2 && segments[1].trim().isNotEmpty) {
          return 'profile, ${_safeDecode(segments[1].trim())}';
        }
        return null;
      case 'forum':
        final topic = int.tryParse(uri.queryParameters['topicid'] ?? '');
        if (topic != null && topic > 0) return 'forum, $topic';
        final board = int.tryParse(uri.queryParameters['board'] ?? '');
        if (board != null && board > 0) return 'forum, $board';
        final sub = int.tryParse(uri.queryParameters['subboard'] ?? '');
        if (sub != null && sub > 0) return 'forum, $sub';
        return null;
      case 'clubs.php':
        final cid = int.tryParse(uri.queryParameters['cid'] ?? '');
        if (cid != null && cid > 0) return 'clubs, $cid';
        return null;
      case 'reviews.php':
        final id = int.tryParse(uri.queryParameters['id'] ?? '');
        if (id != null && id > 0) return 'reviews, $id';
        return null;
      default:
        return null;
    }
  }

  static String _safeDecode(String value) {
    try {
      return Uri.decodeComponent(value);
    } catch (_) {
      return value;
    }
  }

  static String _normalizeForCompare(String raw) {
    var s = raw.trim().replaceAll('&amp;', '&');
    s = s.replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
    s = s.replaceFirst(RegExp(r'^www\.', caseSensitive: false), '');
    while (s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s.toLowerCase();
  }

  static String _escapeAttr(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _escapeHtml(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  /// Rewrites HTML user content:
  /// 1. Existing `<a href="MAL_URL">MAL_URL</a>` tags whose visible label is
  ///    the raw URL itself have their visible text replaced with `"category, id"`
  ///    (custom author labels are left untouched).
  /// 2. Bare MAL URLs in plain text segments (outside `<a>`, `<pre>`, `<code>`,
  ///    `<script>`, `<style>`, and HTML tag attributes) are wrapped in
  ///    `<a href="MAL_URL">category, id</a>`.
  static String linkifyHtml(String html) {
    if (html.isEmpty || !html.toLowerCase().contains('myanimelist.net')) {
      return html;
    }

    // Pass 1: compact anchor tags whose inner text is the raw MAL URL itself.
    final compactedAnchors = html.replaceAllMapped(_anchorRe, (m) {
      final attrs = m.group(1)!;
      final href = (m.group(2) ?? m.group(3) ?? '').replaceAll('&amp;', '&').trim();
      final inner = m.group(4) ?? '';
      if (href.isEmpty || inner.contains('<')) return m.group(0)!;
      final label = labelForUrl(href);
      if (label == null) return m.group(0)!;
      if (_normalizeForCompare(inner) != _normalizeForCompare(href)) {
        return m.group(0)!;
      }
      return '<a$attrs>${_escapeHtml(label)}</a>';
    });

    // Pass 2: linkify bare MAL URLs in plain-text segments between HTML tags.
    final out = StringBuffer();
    var cursor = 0;

    void writePlain(String segment) {
      if (segment.isEmpty) return;
      if (!segment.toLowerCase().contains('myanimelist.net')) {
        out.write(segment);
        return;
      }
      out.write(segment.replaceAllMapped(_bareMalUrlRe, (m) {
        final split = splitTrailingPunctuation(m.group(0)!);
        final unescaped = split.url.replaceAll('&amp;', '&');
        final label = labelForUrl(unescaped);
        if (label == null) return m.group(0)!;
        return '<a href="${_escapeAttr(unescaped)}">${_escapeHtml(label)}</a>${split.trailing}';
      }));
    }

    for (final m in _skipBlockRe.allMatches(compactedAnchors)) {
      writePlain(compactedAnchors.substring(cursor, m.start));
      out.write(m.group(0)!);
      cursor = m.end;
    }
    writePlain(compactedAnchors.substring(cursor));
    return out.toString();
  }

  /// Parses plain text into segments of plain text and clickable MAL links.
  static List<MalTextSegment> parsePlainText(String text) {
    if (text.isEmpty || !text.toLowerCase().contains('myanimelist.net')) {
      return <MalTextSegment>[MalTextSegment.plain(text)];
    }
    final segments = <MalTextSegment>[];
    var cursor = 0;
    for (final m in _bareMalUrlRe.allMatches(text)) {
      final split = splitTrailingPunctuation(m.group(0)!);
      final label = labelForUrl(split.url);
      if (label == null) continue;
      if (m.start > cursor) {
        segments.add(MalTextSegment.plain(text.substring(cursor, m.start)));
      }
      segments.add(MalTextSegment.link(url: split.url, label: label));
      if (split.trailing.isNotEmpty) {
        segments.add(MalTextSegment.plain(split.trailing));
      }
      cursor = m.end;
    }
    if (segments.isEmpty) {
      return <MalTextSegment>[MalTextSegment.plain(text)];
    }
    if (cursor < text.length) {
      segments.add(MalTextSegment.plain(text.substring(cursor)));
    }
    return segments;
  }

  /// Convenience test helper returning the display string after linkifying plain text.
  static String formatPlainTextForDisplay(String text) =>
      parsePlainText(text).map((s) => s.text).join();
}

@immutable
class MalTextSegment {
  final String text;
  final String? url;

  const MalTextSegment.plain(this.text) : url = null;
  const MalTextSegment.link({required String label, required String this.url})
      : text = label;

  bool get isLink => url != null;
}

/// Renders plain user content (reviews, stack descriptions, bios) while
/// converting bare `myanimelist.net` links into clickable `"category, id"`
/// hrefs without altering surrounding font weight or line metrics.
class LinkifiedUserText extends StatefulWidget {
  const LinkifiedUserText(
    this.text, {
    super.key,
    this.style,
    this.selectable = false,
    this.maxLines,
    this.overflow,
  });

  final String text;
  final TextStyle? style;
  final bool selectable;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  State<LinkifiedUserText> createState() => _LinkifiedUserTextState();
}

class _LinkifiedUserTextState extends State<LinkifiedUserText> {
  final List<TapGestureRecognizer> _recognizers = <TapGestureRecognizer>[];

  void _disposeRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _disposeRecognizers();
    final segments = MalContentLinkifier.parsePlainText(widget.text);
    final hasLinks = segments.any((s) => s.isLink);
    if (!hasLinks) {
      return widget.selectable
          ? SelectableText(widget.text, style: widget.style)
          : Text(
              widget.text,
              style: widget.style,
              maxLines: widget.maxLines,
              overflow: widget.overflow,
            );
    }

    final scheme = Theme.of(context).colorScheme;
    final linkStyle = (widget.style ?? const TextStyle()).copyWith(
      color: scheme.primary,
      decoration: TextDecoration.underline,
      decorationColor: scheme.primary.withValues(alpha: 0.6),
    );

    final children = <InlineSpan>[];
    for (final seg in segments) {
      if (!seg.isLink) {
        children.add(TextSpan(text: seg.text));
      } else {
        final targetUrl = seg.url!;
        final recognizer = TapGestureRecognizer()
          ..onTap = () => unawaited(openLink(context, targetUrl));
        _recognizers.add(recognizer);
        children.add(
          TextSpan(
            text: seg.text,
            style: linkStyle,
            recognizer: recognizer,
          ),
        );
      }
    }

    final span = TextSpan(style: widget.style, children: children);
    if (widget.selectable) {
      return SelectableText.rich(span);
    }
    return Text.rich(
      span,
      maxLines: widget.maxLines,
      overflow: widget.overflow ?? TextOverflow.clip,
    );
  }
}
