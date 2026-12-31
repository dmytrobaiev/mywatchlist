import 'dart:async';
import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:mywatchlist/domain/models/constants.dart';
import 'package:mywatchlist/generated/l10n.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/character_screen.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/contentdetailedscreen.dart';
import 'package:mywatchlist/ui/features/detail/views/mal/interest_stack_detail_screen.dart';
import 'package:mywatchlist/data/services/api/Jikan/jikan_json.dart' show jikanYoutubeId;
import 'package:mywatchlist/data/services/api/MAL/scrapper/anime_detailed_html.dart'
    show InterestStack;
import 'package:mywatchlist/ui/core/text/mal_content_linkifier.dart';
import 'package:mywatchlist/ui/core/utils/web_launcher.dart';
import 'package:mywatchlist/ui/features/detail/widgets/mal/videowidget.dart' show showYouTubeVideo;
import 'package:mywatchlist/ui/core/widgets/common/image_preview.dart';
import 'package:mywatchlist/ui/features/social/widgets/forum/forum_common.dart';

/// Parsed MyAnimeList route target from an anchored MAL URL.
@visibleForTesting
class MalLinkTarget {
  final String kind;
  final String value;

  const MalLinkTarget(this.kind, this.value);
}

/// Converts MAL forum BBCode (preserving plain-text brackets like `[1]` or `[edit]`)
/// into HTML and renders it with [HtmlWidget].
class BbcodeWidget extends StatelessWidget {
  /// Transformed bodies by source text: a post is transformed once, not on every rebuild.
  static final Map<String, String> _transformed = {};

  static String _transformCached(String body) {
    final hit = _transformed.remove(body);
    final value = hit ?? const BbcodeWidget(body: '').applyTransform(body);
    _transformed[body] = value;
    if (_transformed.length > 150) _transformed.remove(_transformed.keys.first);
    return value;
  }

  /// Safely decodes a URI component without throwing on malformed `%` sequences.
  @visibleForTesting
  static String safeDecodeComponent(String value) {
    try {
      return Uri.decodeComponent(value);
    } catch (_) {
      return value;
    }
  }

  /// Parses an anchored `myanimelist.net` URL (rejecting spoofing hosts like
  /// `evil.com/myanimelist.net/anime/1`) into an in-app navigation target.
  @visibleForTesting
  static MalLinkTarget? parseMalUrl(String rawUrl) {
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return null;
    final scheme = uri.scheme.toLowerCase();
    if (scheme != 'http' && scheme != 'https') return null;
    final host = uri.host.toLowerCase();
    if (host != 'myanimelist.net' && !host.endsWith('.myanimelist.net')) {
      return null;
    }
    final segments =
        uri.path.split('/').where((segment) => segment.isNotEmpty).toList();
    if (segments.length < 2) return null;
    final kind = segments[0].toLowerCase();
    final target = segments[1];
    switch (kind) {
      case 'profile':
        return MalLinkTarget('profile', safeDecodeComponent(target));
      case 'anime':
      case 'manga':
      case 'character':
      case 'people':
      case 'stacks':
        final id = int.tryParse(target);
        if (id != null && id > 0) return MalLinkTarget(kind, '$id');
        return null;
      default:
        return null;
    }
  }

  /// Extracts a YouTube video ID from an embed/watch/short URL or bare ID.
  @visibleForTesting
  static String? extractYoutubeId(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    final fromHelper = jikanYoutubeId(trimmed);
    if (fromHelper != null && fromHelper.isNotEmpty) return fromHelper;
    final embedMatch = RegExp(
      r'(?:youtube\.com|youtube-nocookie\.com)/(?:embed|shorts|live)/([A-Za-z0-9_-]{6,})',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (embedMatch != null) return embedMatch.group(1);
    if (RegExp(r'^[A-Za-z0-9_-]{6,20}$').hasMatch(trimmed)) return trimmed;
    return null;
  }

  static String _cssColor(Color color) {
    final r = (color.r * 255).round();
    final g = (color.g * 255).round();
    final b = (color.b * 255).round();
    return 'rgba($r, $g, $b, ${color.a.toStringAsFixed(2)})';
  }

  static String? _ancestorLinkHref(dynamic element) {
    dynamic current = element.parent;
    while (current != null) {
      if (current.localName == 'a') {
        final href = current.attributes['href'] as String?;
        if (href != null && href.trim().isNotEmpty) return href.trim();
        return '';
      }
      current = current.parent;
    }
    return null;
  }

  static Future<bool> _handleUrl(BuildContext context, String url) async {
    final malTarget = parseMalUrl(url);
    if (malTarget != null) {
      switch (malTarget.kind) {
        case 'profile':
          openForumUser(context, malTarget.value);
          return true;
        case 'anime':
        case 'manga':
          final id = int.tryParse(malTarget.value);
          if (id != null) {
            unawaited(gotoPage(
              context: context,
              newPage: ContentDetailedScreen(
                  node: null, category: malTarget.kind, id: id),
            ));
            return true;
          }
        case 'character':
          final id = int.tryParse(malTarget.value);
          if (id != null) {
            unawaited(gotoPage(
              context: context,
              newPage: CharacterScreen(id: id, category: 'character'),
            ));
            return true;
          }
        case 'people':
          final id = int.tryParse(malTarget.value);
          if (id != null) {
            unawaited(gotoPage(
              context: context,
              newPage: CharacterScreen(id: id, category: 'person'),
            ));
            return true;
          }
        case 'stacks':
          final id = int.tryParse(malTarget.value);
          if (id != null) {
            unawaited(gotoPage(
              context: context,
              newPage: InterestStackDetailScreen(
                stack: InterestStack(url: '/stacks/$id'),
              ),
            ));
            return true;
          }
      }
    }
    if (context.mounted) await openLink(context, url);
    return true;
  }

  final String body;
  final Color? color;
  final bool minimize;
  final bool alignCenter;
  final bool shrinkWrap;

  const BbcodeWidget({
    super.key,
    required this.body,
    this.color,
    this.shrinkWrap = true,
    this.minimize = false,
    this.alignCenter = false,
  });

  @override
  Widget build(BuildContext context) {
    final transformedHtml =
        '<div ${alignCenter ? 'style="text-align:center;"' : ''}>${_transformCached(body)}</div>';
    final theme = Theme.of(context);
    final maxImageWidth = (MediaQuery.sizeOf(context).width - 80).clamp(160.0, 720.0);

    return HtmlWidget(
      transformedHtml,
      textStyle: TextStyle(
        fontSize: minimize ? 12 : 14,
        color: color ?? theme.colorScheme.onSurface,
        fontFamily: theme.textTheme.bodyMedium?.fontFamily,
      ),
      customStylesBuilder: (element) {
        if (element.localName == 'blockquote') {
          final scheme = theme.colorScheme;
          return {
            'margin': '6px 0',
            'padding': '8px 12px',
            'background-color':
                _cssColor(scheme.surfaceContainerHighest.withValues(alpha: 0.45)),
            'border': '1px solid ${_cssColor(scheme.outlineVariant)}',
            'border-left':
                '3px solid ${_cssColor(scheme.primary.withValues(alpha: 0.65))}',
            'border-radius': '8px',
          };
        }
        return null;
      },
      onTapUrl: (url) => _handleUrl(context, url),
      customWidgetBuilder: (element) {
        // Handle images: render at natural/original dimensions (clamped only by maxWidth),
        // keeping inline images/badges inline without stretching or forcing full width.
        // Linked images inside <a> open their link instead of hijacking with zoomInImage.
        if (element.localName == 'img') {
          if (minimize) return const SizedBox.shrink();
          final src = element.attributes['src']?.trim();
          if (src != null && src.isNotEmpty) {
            final linkHref = _ancestorLinkHref(element);
            final align = element.attributes['align']?.toLowerCase();
            final padding = switch (align) {
              'left' => const EdgeInsets.only(right: 8, bottom: 4),
              'right' => const EdgeInsets.only(left: 8, bottom: 4),
              _ => EdgeInsets.zero,
            };
            Widget imageWidget = Padding(
              padding: padding,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxImageWidth),
                child: Image(
                  image: CachedNetworkImageProvider(src),
                  fit: BoxFit.scaleDown,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            );
            if (linkHref != null) {
              if (linkHref.isNotEmpty) {
                imageWidget = GestureDetector(
                  onTap: () => unawaited(_handleUrl(context, linkHref)),
                  child: imageWidget,
                );
              }
            } else {
              imageWidget = PreviewableImageHero(
                url: src,
                placeholderProvider: CachedNetworkImageProvider(src),
                child: imageWidget,
              );
            }
            if (align == 'left' || align == 'right') {
              return Align(
                alignment: align == 'right'
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: imageWidget,
              );
            }
            return InlineCustomWidget(
              alignment: PlaceholderAlignment.middle,
              child: imageWidget,
            );
          }
        }
        // Handle YouTube iframes as a clickable preview card opening showYouTubeVideo.
        if (element.localName == 'iframe') {
          if (minimize) return const SizedBox.shrink();
          final src = element.attributes['src']?.trim();
          final videoId = extractYoutubeId(src);
          if (videoId != null) {
            return _YoutubePreviewCard(
              videoId: videoId,
              maxWidth: math.min(maxImageWidth, 360.0),
            );
          }
          return const SizedBox.shrink();
        }
        // Handle BBCode <spoiler> tags
        if (element.localName == 'spoiler') {
          if (minimize) return const SizedBox.shrink();
          final name = element.attributes['name'] ?? S.current.Fc_Spoiler;
          final innerHtml = element.innerHtml;
          return _SpoilerWidget(
            name: name,
            content: innerHtml,
            color: color,
          );
        }
        // Handle MAL HTML <div class="spoiler"> blocks
        if (element.localName == 'div' && element.classes.contains('spoiler')) {
          if (minimize) return const SizedBox.shrink();
          final showButton = element.querySelector('.show_button');
          var label = showButton?.attributes['value']?.trim() ?? '';
          if (label.toLowerCase().startsWith('show ')) {
            label = label.substring(5).trim();
          }
          if (label.isEmpty) label = S.current.Fc_Spoiler;
          final contentEl = element.querySelector('.spoiler_content');
          var innerHtml = contentEl?.innerHtml ?? element.innerHtml;
          innerHtml = innerHtml.replaceAll(
            RegExp(
              r'<input\b[^>]*class="[^"]*(?:show_button|hide_button)[^"]*"[^>]*/?>',
              caseSensitive: false,
            ),
            '',
          );
          return _SpoilerWidget(
            name: label,
            content: innerHtml.trim(),
            color: color,
          );
        }
        return null;
      },
    );
  }

  static const Set<String> _knownTags = {
    'b',
    'i',
    'u',
    's',
    'sub',
    'sup',
    'left',
    'center',
    'right',
    'justify',
    'color',
    'size',
    'url',
    'img',
    'spoiler',
    'quote',
    'code',
    'list',
    '*',
    'yt',
    'hr',
  };

  /// Matches only recognized BBCode tokens (`[tag]`, `[tag=val]`, `[tag attr=val]`, `[/tag]`).
  /// Plain-text brackets like `[1]`, `[edit]`, or `[Level]` are never matched and stay literal.
  static final RegExp _bbTokenRe = RegExp(
    r'\[(/?)(b|i|u|s|sub|sup|left|center|right|justify|color|size|url|img|spoiler|quote|code|list|\*|yt|hr)(?:(=[^\]]*|\s+[^\]]*))?\]',
    caseSensitive: false,
  );

  static final RegExp _brStripRe = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final RegExp _preBlockRe =
      RegExp(r'<pre\b[^>]*>[\s\S]*?</pre>', caseSensitive: false);
  static final RegExp _brNewlineRe =
      RegExp(r'(<br\s*/?>)[ \t]*\n', caseSensitive: false);
  static final RegExp _afterBlockNewlineRe = RegExp(
    r'(<(?:div|blockquote|ul|ol|li|spoiler|p|table|tr|td|th|h[1-6])\b[^>]*>|</(?:div|blockquote|ul|ol|li|spoiler|p|table|tr|td|th|pre|h[1-6])>|<hr\s*/?>)[ \t]*\n',
    caseSensitive: false,
  );
  static final RegExp _beforeBlockNewlineRe = RegExp(
    r'\n[ \t]*(<(?:div|blockquote|ul|ol|li|spoiler|p|table|tr|td|th|pre|hr|h[1-6])\b[^>]*>|</(?:div|blockquote|ul|ol|li|spoiler|p|table|tr|td|th|h[1-6])>)',
    caseSensitive: false,
  );

  /// Converts bare `\n` line breaks into `<br />` outside `<pre>` and block-tag
  /// boundaries so HTML whitespace collapsing never smashes lines together.
  static String _convertNewlines(String html) {
    if (!html.contains('\n')) return html;

    String convertSegment(String segment) {
      if (!segment.contains('\n')) return segment;
      var out = segment.replaceAllMapped(_brNewlineRe, (m) => m.group(1)!);
      out = out.replaceAllMapped(_afterBlockNewlineRe, (m) => m.group(1)!);
      out = out.replaceAllMapped(_beforeBlockNewlineRe, (m) => m.group(1)!);
      return out.replaceAll('\n', '<br />');
    }

    final matches = _preBlockRe.allMatches(html).toList();
    if (matches.isEmpty) return convertSegment(html);

    final out = StringBuffer();
    var cursor = 0;
    for (final m in matches) {
      out.write(convertSegment(html.substring(cursor, m.start)));
      out.write(m.group(0)!);
      cursor = m.end;
    }
    out.write(convertSegment(html.substring(cursor)));
    return out.toString();
  }

  /// Token/stack BBCode-to-HTML transformer with per-tag-name matching.
  String applyTransform(String text) {
    if (text.isEmpty) return '';
    final source = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final tokens = _bbTokenRe.allMatches(source).toList();
    if (tokens.isEmpty) {
      return MalContentLinkifier.linkifyHtml(_convertNewlines(source));
    }

    final frames = <_BbFrame>[_BbFrame(tag: '', attr: '', rawOpen: '')];
    var cursor = 0;

    void writeText(String chunk) {
      if (chunk.isEmpty) return;
      frames.last.buf.write(chunk);
    }

    for (final match in tokens) {
      writeText(source.substring(cursor, match.start));
      cursor = match.end;

      final isClosing = match.group(1) == '/';
      final tag = match.group(2)!.toLowerCase();
      final rawAttr = match.group(3) ?? '';
      final rawToken = match.group(0)!;

      if (!_knownTags.contains(tag)) {
        writeText(rawToken);
        continue;
      }

      // Self-closing tags
      if (tag == 'hr' && !isClosing) {
        writeText('<hr />');
        continue;
      }
      if (tag == '*' && !isClosing) {
        // Only treat [*] as a list item marker inside an open [list].
        final inList = frames.any((f) => f.tag == 'list');
        if (inList) {
          writeText('<!--BB_LI-->');
        } else {
          writeText(rawToken);
        }
        continue;
      }

      if (!isClosing) {
        frames.add(_BbFrame(tag: tag, attr: rawAttr.trim(), rawOpen: rawToken));
      } else {
        // Find the nearest matching open tag of the same name.
        final idx = frames.lastIndexWhere((f) => f.tag == tag);
        if (idx <= 0) {
          // Unmatched closing tag — ignore stray [/tag] cleanly.
          continue;
        }
        // Flush any unclosed inner frames back as literal text.
        while (frames.length - 1 > idx) {
          final orphan = frames.removeLast();
          frames.last.buf
            ..write(orphan.rawOpen)
            ..write(orphan.buf);
        }
        final frame = frames.removeLast();
        frames.last.buf.write(_renderTag(frame.tag, frame.attr, frame.buf.toString()));
      }
    }

    writeText(source.substring(cursor));

    // Any remaining unclosed tags stay literal so no user text is ever lost.
    while (frames.length > 1) {
      final orphan = frames.removeLast();
      frames.last.buf
        ..write(orphan.rawOpen)
        ..write(orphan.buf);
    }

    return MalContentLinkifier.linkifyHtml(
      _convertNewlines(frames.first.buf.toString()),
    );
  }

  static String _attrValue(String attr) {
    final trimmed = attr.trim();
    if (!trimmed.startsWith('=')) return '';
    var val = trimmed.substring(1).trim();
    if ((val.startsWith('"') && val.endsWith('"')) ||
        (val.startsWith("'") && val.endsWith("'"))) {
      if (val.length >= 2) val = val.substring(1, val.length - 1);
    }
    return val.trim();
  }

  static String _escapeAttr(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  static String _renderTag(String tag, String attr, String inner) {
    final val = _attrValue(attr);
    switch (tag) {
      case 'b':
        return '<b>$inner</b>';
      case 'i':
        return '<i>$inner</i>';
      case 'u':
        return '<u>$inner</u>';
      case 's':
        return '<s>$inner</s>';
      case 'sub':
        return '<sub>$inner</sub>';
      case 'sup':
        return '<sup>$inner</sup>';
      case 'left':
        return '<div style="text-align: left;">$inner</div>';
      case 'center':
        return '<div style="text-align: center;">$inner</div>';
      case 'right':
        return '<div style="text-align: right;">$inner</div>';
      case 'justify':
        return '<div style="text-align: justify;">$inner</div>';
      case 'color':
        if (val.isEmpty) return inner;
        return '<span style="color: ${_escapeAttr(val)};">$inner</span>';
      case 'size':
        final size = int.tryParse(val);
        if (size == null || size <= 0) return inner;
        final clamped = size.clamp(50, 200);
        return '<span style="font-size: $clamped%;">$inner</span>';
      case 'url':
        final href = (val.isNotEmpty ? val : inner)
            .replaceAll(_brStripRe, '')
            .trim();
        final label = inner.trim().isEmpty ? href : inner;
        if (href.isEmpty) return label;
        return '<a href="${_escapeAttr(href)}">$label</a>';
      case 'img':
        final src = inner.replaceAll(_brStripRe, '').replaceAll(RegExp(r'\s+'), '').trim();
        if (src.isEmpty) return '';
        final alignMatch = RegExp(
          r'(?:align\s*=\s*|^=)["\x27]?(left|right)["\x27]?',
          caseSensitive: false,
        ).firstMatch(attr.trim());
        final align = alignMatch?.group(1)?.toLowerCase();
        final alignAttr = align != null ? ' align="$align"' : '';
        return '<img src="${_escapeAttr(src)}"$alignAttr />';
      case 'spoiler':
        final nameAttr = val.isEmpty ? '' : ' name="${_escapeAttr(val)}"';
        return '<spoiler$nameAttr>$inner</spoiler>';
      case 'quote':
        return '<blockquote>$inner</blockquote>';
      case 'code':
        return '<pre><code>$inner</code></pre>';
      case 'list':
        final parts = inner.split('<!--BB_LI-->');
        final items = StringBuffer();
        for (var i = 0; i < parts.length; i++) {
          final item = parts[i]
              .replaceAll(RegExp(r'^(?:\s*<br\s*/?>\s*)+|(?:\s*<br\s*/?>\s*)+$', caseSensitive: false), '')
              .trim();
          if (i == 0 && item.isEmpty) continue;
          if (item.isNotEmpty) items.write('<li>$item</li>');
        }
        final listTag = val.isNotEmpty ? 'ol type="${_escapeAttr(val)}"' : 'ul';
        final closeTag = val.isNotEmpty ? 'ol' : 'ul';
        return '<$listTag>$items</$closeTag>';
      case 'yt':
        final rawVid = inner.replaceAll(_brStripRe, '').trim();
        final vid = extractYoutubeId(rawVid) ?? rawVid;
        if (vid.isEmpty) return '';
        return '<div style="text-align: center;"><iframe height="315" src="https://www.youtube.com/embed/${_escapeAttr(vid)}"></iframe></div>';
      default:
        return inner;
    }
  }
}

class _YoutubePreviewCard extends StatelessWidget {
  final String videoId;
  final double maxWidth;

  const _YoutubePreviewCard({
    required this.videoId,
    required this.maxWidth,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final url = 'https://www.youtube.com/watch?v=$videoId';
    final thumbUrl = 'https://img.youtube.com/vi/$videoId/hqdefault.jpg';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Material(
            color: theme.colorScheme.surfaceContainerHighest,
            child: InkWell(
              onTap: () => unawaited(showYouTubeVideo(url: url, context: context)),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image(
                      image: CachedNetworkImageProvider(thumbUrl),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(color: Color(0x40000000)),
                    ),
                    Center(
                      child: Container(
                        width: 52,
                        height: 52,
                        decoration: const BoxDecoration(
                          color: Color(0xCC000000),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 34,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BbFrame {
  final String tag;
  final String attr;
  final String rawOpen;
  final StringBuffer buf = StringBuffer();

  _BbFrame({
    required this.tag,
    required this.attr,
    required this.rawOpen,
  });
}

/// Spoiler widget with reveal toggle.
class _SpoilerWidget extends StatefulWidget {
  final String name;
  final String content;
  final Color? color;

  const _SpoilerWidget({
    required this.name,
    required this.content,
    this.color,
  });

  @override
  State<_SpoilerWidget> createState() => _SpoilerWidgetState();
}

class _SpoilerWidgetState extends State<_SpoilerWidget> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          ),
          icon: Icon(
            _revealed ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            size: 16,
          ),
          label: Text(
            _revealed ? '${S.current.Hide} ${widget.name}' : widget.name,
            style: const TextStyle(fontSize: 12),
          ),
          onPressed: () => setState(() => _revealed = !_revealed),
        ),
        if (_revealed)
          Container(
            margin: const EdgeInsets.only(top: 4),
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(8),
            ),
            child: BbcodeWidget(
              body: widget.content,
              color: widget.color,
            ),
          ),
      ],
    );
  }
}
