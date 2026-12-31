import 'package:flutter/material.dart';
import 'package:line_icons/line_icons.dart';
import 'package:mywatchlist/utils/web_launcher.dart' show openLink;

/// A link found in a biography, with the icon and name of its site.
class SocialLink {
  final String url;
  final String label;
  final IconData icon;

  const SocialLink(this.url, this.label, this.icon);
}

const List<(List<String> hosts, String label, IconData icon)> _sites = [
  (['twitter.com', 'x.com'], 'X (Twitter)', LineIcons.twitter),
  (['instagram.com'], 'Instagram', LineIcons.instagram),
  (['youtube.com', 'youtu.be'], 'YouTube', LineIcons.youtube),
  (['facebook.com', 'fb.com'], 'Facebook', LineIcons.facebookF),
  (['twitch.tv'], 'Twitch', LineIcons.twitch),
  (['tiktok.com'], 'TikTok', Icons.music_note_rounded),
  (['discord.gg', 'discord.com'], 'Discord', LineIcons.discord),
  (['patreon.com'], 'Patreon', LineIcons.patreon),
  (['spotify.com'], 'Spotify', LineIcons.spotify),
  (['soundcloud.com'], 'SoundCloud', LineIcons.soundcloud),
  (['weibo.com', 'weibo.cn'], 'Weibo', LineIcons.weibo),
  (['tumblr.com'], 'Tumblr', LineIcons.tumblr),
  (['reddit.com'], 'Reddit', LineIcons.redditAlien),
  (['vk.com'], 'VK', LineIcons.vk),
  (['linkedin.com'], 'LinkedIn', LineIcons.linkedinIn),
  (['bsky.app'], 'Bluesky', Icons.cloud_outlined),
  (['pixiv.net'], 'pixiv', Icons.brush_outlined),
  (['ameblo.jp', 'lineblog.me', 'note.com'], 'Blog', Icons.article_outlined),
];

final RegExp _urlPattern = RegExp(
  r'''(?:https?://|www\.)[^\s<>"'\]\[)(]+|\b(?:twitter\.com|x\.com|instagram\.com|youtube\.com|youtu\.be|tiktok\.com|twitch\.tv|facebook\.com|bsky\.app|pixiv\.net)/[^\s<>"'\]\[)(]+''',
  caseSensitive: false,
);

/// "Twitter: @name", "X: @name", "Instagram: @name" (no link written).
final RegExp _handlePattern = RegExp(
  r'\b(twitter|x|instagram|tiktok)\s*(?:account)?\s*[:：]\s*@([A-Za-z0-9_.]{1,30})',
  caseSensitive: false,
);

/// The links of [text] (and [extra], e.g. the official website), one per address, with the
/// icon of their site; unknown sites get a globe.
List<SocialLink> findSocialLinks(String text, {Iterable<String> extra = const []}) {
  final urls = <String>[
    ...extra.where((u) => u.trim().isNotEmpty),
    for (final m in _urlPattern.allMatches(text)) m.group(0)!,
    for (final m in _handlePattern.allMatches(text))
      switch (m.group(1)!.toLowerCase()) {
        'instagram' => 'https://instagram.com/${m.group(2)}',
        'tiktok' => 'https://www.tiktok.com/@${m.group(2)}',
        _ => 'https://x.com/${m.group(2)}',
      },
  ];
  final seen = <String>{};
  final links = <SocialLink>[];
  for (var raw in urls) {
    raw = raw.trim().replaceAll(RegExp(r'[.,;:!?]+$'), '');
    final url = raw.toLowerCase().startsWith('http') ? raw : 'https://$raw';
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) continue;
    final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^(www|m|mobile)\.'), '');
    if (host.endsWith('myanimelist.net')) continue;
    final key = '$host${uri.path.toLowerCase().replaceAll(RegExp(r'/+$'), '')}';
    if (!seen.add(key)) continue;
    final site = _sites.where((s) => s.$1.any((h) => host == h || host.endsWith('.$h'))).firstOrNull;
    links.add(SocialLink(url, site?.$2 ?? host, site?.$3 ?? Icons.language_rounded));
  }
  return links;
}

/// One round icon button per link, the site name as tooltip.
class SocialLinksRow extends StatelessWidget {
  final List<SocialLink> links;

  const SocialLinksRow({super.key, required this.links});

  @override
  Widget build(BuildContext context) {
    if (links.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final link in links)
          IconButton.filledTonal(
            tooltip: link.label,
            icon: Icon(link.icon, size: 20),
            onPressed: () => openLink(context, link.url),
          ),
      ],
    );
  }
}
