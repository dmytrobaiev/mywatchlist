#!/usr/bin/env python3
"""Builds the pictures of the AniList Explore cards (assets/images/anilist_explore/).

Every card of the AniList Explore tab and search home (rankings, genre groups, genres,
formats) gets one hand-picked AniList title (`picks.json`, card -> AniList media id), chosen on
a contact sheet for a striking picture that matches the card. The tool asks AniList for the
picked titles (a few requests with aliases), downloads the banner (else the extra large
cover) from AniList's CDN and crops it to 320x200, the shape of the cards.

Usage (from the repository root, network needed, Pillow installed):
    python3 -I tools/anilist_explore_images/fetch.py              # pictures from picks.json
    python3 -I tools/anilist_explore_images/fetch.py --suggest    # candidates of every card
    python3 -I tools/anilist_explore_images/fetch.py --sheet OUT.jpg  # contact sheet

`--suggest` asks each card's own list (the query the card opens) and writes the candidates
to .dart_tool/anilist_explore_images/candidates.json (git-ignored). AniList allows 30
requests a minute: the tool waits between its requests and sends at most a few dozen.
"""

import io
import json
import re
import sys
import time
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path.cwd()
HERE = ROOT / 'tools' / 'anilist_explore_images'
OUT = ROOT / 'assets' / 'images' / 'anilist_explore'
DATA = ROOT / 'lib' / 'widgets' / 'Anilist' / 'explore' / 'anilist_explore_images_data.dart'
CACHE = ROOT / '.dart_tool' / 'anilist_explore_images'
API = 'https://graphql.anilist.co'
UA = 'mywatchlist-explore-images/1.0'
WIDTH, HEIGHT, QUALITY = 320, 200, 82
PAUSE = 2.5  # seconds between API requests (24 a minute at most)

GENRES = [
    'Action', 'Adventure', 'Comedy', 'Drama', 'Ecchi', 'Fantasy', 'Horror', 'Mahou Shoujo',
    'Mecha', 'Music', 'Mystery', 'Psychological', 'Romance', 'Sci-Fi', 'Slice of Life',
    'Sports', 'Supernatural', 'Thriller',
]
ANIME_FORMATS = ['TV', 'TV_SHORT', 'MOVIE', 'SPECIAL', 'OVA', 'ONA', 'MUSIC']
# Manga formats of the Formats row: AniList's formats plus manhwa and manhua (by country).
MANGA_FORMATS = {'MANGA': 'format_in: [MANGA], countryOfOrigin: JP', 'NOVEL': 'format_in: [NOVEL]',
                 'ONE_SHOT': 'format_in: [ONE_SHOT]', 'MANHWA': 'countryOfOrigin: KR',
                 'MANHUA': 'countryOfOrigin: CN'}
# Rankings with a picture of their own (the format rankings show their format's picture).
RANKINGS = {
    'anime': {
        'trending': 'sort: [TRENDING_DESC]',
        'popular': 'sort: [POPULARITY_DESC]',
        'top': 'sort: [SCORE_DESC]',
        'airing': 'status: RELEASING, sort: [SCORE_DESC]',
        'upcoming': 'status: NOT_YET_RELEASED, sort: [POPULARITY_DESC]',
        'favourites': 'sort: [FAVOURITES_DESC]',
        'season': 'season: WINTER, seasonYear: 2027, sort: [POPULARITY_DESC]',
        'next_season': 'season: SPRING, seasonYear: 2027, sort: [POPULARITY_DESC]',
    },
    'manga': {
        'trending': 'sort: [TRENDING_DESC]',
        'popular': 'sort: [POPULARITY_DESC]',
        'top': 'sort: [SCORE_DESC]',
        'publishing': 'status: RELEASING, sort: [POPULARITY_DESC]',
        'upcoming': 'status: NOT_YET_RELEASED, sort: [POPULARITY_DESC]',
        'favourites': 'sort: [FAVOURITES_DESC]',
        'doujin': 'source_in: [DOUJINSHI], sort: [POPULARITY_DESC]',
    },
}
# Genre groups (MyAnimeList's Genres / Themes / Demographics cards): AniList's genres and
# its tag categories; a representative tag gives the candidates.
GROUPS = {
    'genres': 'sort: [POPULARITY_DESC]',
    'themes': 'tag_in: ["Super Power"], sort: [POPULARITY_DESC]',
    'demographic': 'tag_in: ["Shounen"], sort: [POPULARITY_DESC]',
    'cast': 'tag_in: ["Ensemble Cast"], sort: [POPULARITY_DESC]',
    'setting': 'tag_in: ["Post-Apocalyptic"], sort: [POPULARITY_DESC]',
    'technical': 'tag_in: ["Episodic"], sort: [POPULARITY_DESC]',
}


def slug(value):
    return re.sub(r'[^a-z0-9]+', '_', value.lower()).strip('_')


def cards():
    """Every card: file name -> (type, Page.media arguments of its list)."""
    out = {}
    for cat in ('anime', 'manga'):
        t = cat.upper()
        for g in GENRES:
            out['genre_%s_%s' % (cat, slug(g))] = (t, 'genre: "%s", sort: [POPULARITY_DESC]' % g)
        for word, args in RANKINGS[cat].items():
            out['rank_%s_%s' % (cat, word)] = (t, args)
        for word, args in GROUPS.items():
            out['group_%s_%s' % (cat, word)] = (t, args)
    for f in ANIME_FORMATS:
        out['format_anime_%s' % slug(f)] = ('ANIME', 'format_in: [%s], sort: [POPULARITY_DESC]' % f)
    for f, args in MANGA_FORMATS.items():
        out['format_manga_%s' % slug(f)] = ('MANGA', '%s, sort: [POPULARITY_DESC]' % args)
    return out


def post(query):
    body = json.dumps({'query': query}).encode()
    req = urllib.request.Request(API, data=body, headers={
        'Content-Type': 'application/json', 'Accept': 'application/json', 'User-Agent': UA})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=40) as r:
                answer = json.load(r)
            time.sleep(PAUSE)
            if answer.get('errors'):
                print('  ! errors: %s' % answer['errors'][:2])
            return answer.get('data') or {}
        except Exception as e:  # noqa: BLE001 - retried, then reported
            print('  ! %s' % e)
            time.sleep(20 * (attempt + 1))
    sys.exit('AniList did not answer')


FIELDS = 'id title { romaji english } bannerImage coverImage { extraLarge } popularity'


def suggest():
    """Top 12 popular titles of each card's list, 10 cards a request."""
    all_cards = cards()
    names = sorted(all_cards)
    result = {}
    for i in range(0, len(names), 10):
        chunk = names[i:i + 10]
        parts = ['c%d: Page(perPage: 12) { media(type: %s, isAdult: false, %s) { %s } }'
                 % (j, all_cards[n][0], all_cards[n][1], FIELDS) for j, n in enumerate(chunk)]
        data = post('query {\n  %s\n}' % '\n  '.join(parts))
        for j, n in enumerate(chunk):
            result[n] = ((data.get('c%d' % j) or {}).get('media')) or []
        print('%d/%d cards' % (min(i + 10, len(names)), len(names)))
    CACHE.mkdir(parents=True, exist_ok=True)
    (CACHE / 'candidates.json').write_text(json.dumps(result, indent=1, ensure_ascii=False))
    for n in names:
        print(n)
        for m in result[n]:
            print('   %7d %s%s' % (m['id'], 'B ' if m.get('bannerImage') else '  ',
                                  m['title'].get('english') or m['title']['romaji']))


def picks():
    raw = json.loads((HERE / 'picks.json').read_text())
    chosen = {k: v for k, v in raw.items() if not k.startswith('_')}
    missing = sorted(set(cards()) - set(chosen))
    if missing:
        sys.exit('picks.json misses: %s' % ', '.join(missing))
    return chosen


def media_of(ids):
    """The picked titles, 25 aliases a request."""
    ids = sorted(set(ids))
    found = {}
    for i in range(0, len(ids), 25):
        chunk = ids[i:i + 25]
        parts = ['m%d: Media(id: %d) { %s }' % (x, x, FIELDS) for x in chunk]
        data = post('query {\n  %s\n}' % '\n  '.join(parts))
        for x in chunk:
            if data.get('m%d' % x):
                found[x] = data['m%d' % x]
    return found


def picture(media):
    url = media.get('bannerImage') or media['coverImage']['extraLarge']
    with urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': UA}), timeout=40) as r:
        image = Image.open(io.BytesIO(r.read())).convert('RGB')
    scale = max(WIDTH / image.width, HEIGHT / image.height)
    image = image.resize((round(image.width * scale), round(image.height * scale)), Image.LANCZOS)
    left = (image.width - WIDTH) // 2
    # A cover is cropped around its upper third (faces), a banner around its middle.
    top = (image.height - HEIGHT) // (2 if media.get('bannerImage') else 4)
    return image.crop((left, top, left + WIDTH, top + HEIGHT)), url


def build():
    chosen = picks()
    titles = media_of(chosen.values())
    OUT.mkdir(parents=True, exist_ok=True)
    wanted = {'%s.jpg' % n for n in chosen}
    for old in OUT.glob('*.jpg'):
        if old.name not in wanted:
            old.unlink()
    lines = [
        '# AniList Explore pictures',
        '',
        'Pictures of the AniList Explore and search cards, built by',
        '`tools/anilist_explore_images/fetch.py` from the titles hand-picked in `picks.json`:',
        "the title's AniList banner (else its extra large cover), cropped to 320x200.",
        "Artwork from AniList's CDN (s4.anilist.co); every picture is the copyright of its owners.",
        '',
        '| File | Title | AniList id | Source |',
        '| --- | --- | --- | --- |',
    ]
    for name in sorted(chosen):
        m = titles.get(chosen[name])
        if m is None:
            sys.exit('%s: AniList has no title %s' % (name, chosen[name]))
        image, url = picture(m)
        image.save(OUT / ('%s.jpg' % name), 'JPEG', quality=QUALITY, optimize=True, progressive=True)
        title = m['title'].get('english') or m['title']['romaji']
        lines.append('| %s.jpg | %s | %d | %s |' % (name, title.replace('|', '/'), m['id'],
                                                     'banner' if m.get('bannerImage') else 'cover'))
    (OUT / 'SOURCES.md').write_text('\n'.join(lines) + '\n')
    dart = [
        '// Generated by tools/anilist_explore_images/fetch.py: do not edit.',
        '',
        "part of 'anilist_explore_images.dart';",
        '',
        '/// The pictures bundled under `assets/images/anilist_explore/` (names without `.jpg`).',
        'const Set<String> _anilistExploreFiles = {',
    ] + ["  '%s'," % n for n in sorted(chosen)] + ['};', '']
    DATA.write_text('\n'.join(dart))
    total = sum(p.stat().st_size for p in OUT.glob('*.jpg'))
    print('%d pictures, %.2f MB' % (len(chosen), total / 1e6))


def sheet(target):
    """Every bundled picture with its file name, to check the picks by eye."""
    files = sorted(OUT.glob('*.jpg'))
    cols, cw, ch, label = 6, WIDTH // 2, HEIGHT // 2, 14
    rows = (len(files) + cols - 1) // cols
    board = Image.new('RGB', (cols * cw, rows * (ch + label)), 'white')
    draw = ImageDraw.Draw(board)
    for i, f in enumerate(files):
        x, y = (i % cols) * cw, (i // cols) * (ch + label)
        board.paste(Image.open(f).resize((cw, ch)), (x, y))
        draw.text((x + 2, y + ch + 1), f.stem[:30], fill='black')
    board.save(target, 'JPEG', quality=85)
    print('%d pictures on %s' % (len(files), target))


def main():
    args = sys.argv[1:]
    if '--suggest' in args:
        suggest()
    elif '--sheet' in args:
        sheet(args[args.index('--sheet') + 1])
    else:
        build()


if __name__ == '__main__':
    main()
