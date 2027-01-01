#!/usr/bin/env python3
"""Builds the pictures of the Kitsu Explore cards (assets/images/kitsu_explore/).

Every card of the Kitsu Explore tab and search home (rankings, category groups, formats) gets
one hand-picked Kitsu title (`picks.json`, card -> Kitsu kind and id), chosen on a contact
sheet for a striking picture that matches the card. The tool asks Kitsu's GraphQL API for the
picked titles (aliases, 20 a request), downloads the cover (`bannerImage`, else the poster) from
Kitsu's CDN (media.kitsu.app) and crops it to 320x200, the shape of the cards.

Usage (from the repository root, network needed, Pillow installed):
    python3 -I tools/kitsu_explore_images/fetch.py --resolve   # ids of the picks given by title
    python3 -I tools/kitsu_explore_images/fetch.py             # pictures from picks.json
    python3 -I tools/kitsu_explore_images/fetch.py --sheet OUT.jpg  # contact sheet

A pick is `{"kind": "anime", "id": "1376"}`; `--resolve` fills the `id` of a pick written as
`{"kind": "anime", "search": "Cowboy Bebop", "subtype": "TV"}` (the first title of Kitsu's
title search of that subtype not picked elsewhere) and saves picks.json. The tool waits between
its requests and sends a handful of API requests (plus one download per picture).
"""

import io
import json
import sys
import time
import urllib.request
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path.cwd()
HERE = ROOT / 'tools' / 'kitsu_explore_images'
OUT = ROOT / 'assets' / 'images' / 'kitsu_explore'
DATA = ROOT / 'lib' / 'widgets' / 'Kitsu' / 'explore' / 'kitsu_explore_images_data.dart'
API = 'https://kitsu.app/api/graphql'
UA = 'mywatchlist-explore-images/1.0'
WIDTH, HEIGHT, QUALITY = 320, 200, 82
PAUSE = 2.0  # seconds between requests
PER_REQUEST = 20

# Rankings with a picture of their own (the format rankings show their format's picture).
RANKINGS = {
    'anime': ['trending', 'popular', 'top', 'airing', 'upcoming', 'favourites', 'season', 'next_season'],
    'manga': ['trending', 'popular', 'top', 'publishing', 'upcoming', 'favourites'],
}
FORMATS = {
    'anime': ['tv', 'movie', 'ova', 'ona', 'special', 'music'],
    'manga': ['manga', 'novel', 'manhua', 'manhwa', 'oneshot', 'doujin', 'oel'],
}
# Kitsu's root categories shown as groups (see KitsuCategoryGroup in the app).
GROUPS = ['elements', 'themes', 'setting', 'demographics', 'dynamic']

MEDIA = ('__typename id slug subtype titles { canonical } '
         'bannerImage { original { url } } posterImage { original { url } }')


def cards():
    out = []
    for cat in ('anime', 'manga'):
        out += ['rank_%s_%s' % (cat, w) for w in RANKINGS[cat]]
        out += ['format_%s_%s' % (cat, w) for w in FORMATS[cat]]
        out += ['group_%s_%s' % (cat, w) for w in GROUPS]
    return sorted(out)


def post(query):
    body = json.dumps({'query': query}).encode()
    req = urllib.request.Request(API, data=body, headers={
        'Content-Type': 'application/json', 'Accept': 'application/json', 'User-Agent': UA})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=40) as r:
                answer = json.load(r)
            time.sleep(PAUSE)
            if answer.get('errors'):
                print('  ! errors: %s' % answer['errors'][:2])
            return answer.get('data') or {}
        except Exception as e:  # noqa: BLE001 - retried, then reported
            print('  ! %s' % e)
            time.sleep(15 * (attempt + 1))
    sys.exit('Kitsu did not answer')


def load_picks():
    raw = json.loads((HERE / 'picks.json').read_text())
    return raw, {k: v for k, v in raw.items() if not k.startswith('_')}


def resolve():
    """Fills the id of every pick given by a title search, 20 searches a request."""
    raw, chosen = load_picks()
    todo = [n for n in sorted(chosen) if not chosen[n].get('id')]
    used = {(p['kind'], str(p['id'])) for p in chosen.values() if p.get('id')}
    for i in range(0, len(todo), PER_REQUEST):
        chunk = todo[i:i + PER_REQUEST]
        parts = []
        for j, n in enumerate(chunk):
            p = chosen[n]
            root = 'searchAnimeByTitle' if p['kind'] == 'anime' else 'searchMangaByTitle'
            parts.append('s%d: %s(title: %s, first: 8) { nodes { %s } }' % (j, root, json.dumps(p['search']), MEDIA))
        data = post('query {\n  %s\n}' % '\n  '.join(parts))
        for j, n in enumerate(chunk):
            p = chosen[n]
            nodes = ((data.get('s%d' % j) or {}).get('nodes')) or []
            want = (p.get('subtype') or '').upper()
            hit = next((m for m in nodes if m and (not want or (m.get('subtype') or '').upper() == want)
                        and (p['kind'], m['id']) not in used), None)
            if hit is None:
                print('%s: nothing for %r (%s)' % (n, p['search'], want or 'any'))
                continue
            used.add((p['kind'], hit['id']))
            p['id'] = hit['id']
            p['title'] = hit['titles']['canonical']
            print('%s: %s %s' % (n, hit['id'], hit['titles']['canonical']))
    (HERE / 'picks.json').write_text(json.dumps(raw, indent=2, ensure_ascii=False) + '\n')


def media_of(chosen):
    """The picked titles by (kind, id), 20 aliases a request."""
    keys = sorted({(p['kind'], str(p['id'])) for p in chosen.values()})
    found = {}
    for i in range(0, len(keys), PER_REQUEST):
        chunk = keys[i:i + PER_REQUEST]
        parts = ['m%d: %s(id: "%s") { %s }' % (j, 'findAnimeById' if k == 'anime' else 'findMangaById', x, MEDIA)
                 for j, (k, x) in enumerate(chunk)]
        data = post('query {\n  %s\n}' % '\n  '.join(parts))
        for j, key in enumerate(chunk):
            if data.get('m%d' % j):
                found[key] = data['m%d' % j]
    return found


def url_of(image):
    return ((image or {}).get('original') or {}).get('url')


def picture(media):
    banner = url_of(media.get('bannerImage'))
    url = banner or url_of(media.get('posterImage'))
    if not url:
        sys.exit('%s %s has no picture' % (media['__typename'], media['id']))
    with urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': UA}), timeout=60) as r:
        image = Image.open(io.BytesIO(r.read())).convert('RGB')
    time.sleep(1.0)
    scale = max(WIDTH / image.width, HEIGHT / image.height)
    image = image.resize((round(image.width * scale), round(image.height * scale)), Image.LANCZOS)
    left = (image.width - WIDTH) // 2
    # A poster is cropped around its upper third (faces), a cover around its middle.
    top = (image.height - HEIGHT) // (2 if banner else 4)
    return image.crop((left, top, left + WIDTH, top + HEIGHT)), 'cover' if banner else 'poster'


def build():
    _, chosen = load_picks()
    missing = sorted(set(cards()) - set(chosen))
    if missing:
        sys.exit('picks.json misses: %s' % ', '.join(missing))
    unresolved = sorted(n for n, p in chosen.items() if not p.get('id'))
    if unresolved:
        sys.exit('run --resolve first: %s' % ', '.join(unresolved))
    seen = {}
    for n, p in chosen.items():
        key = (p['kind'], str(p['id']))
        if key in seen:
            sys.exit('%s and %s use the same title' % (seen[key], n))
        seen[key] = n
    titles = media_of(chosen)
    OUT.mkdir(parents=True, exist_ok=True)
    wanted = {'%s.jpg' % n for n in chosen}
    for old in OUT.glob('*.jpg'):
        if old.name not in wanted:
            old.unlink()
    lines = [
        '# Kitsu Explore pictures',
        '',
        'Pictures of the Kitsu Explore and search cards, built by',
        '`tools/kitsu_explore_images/fetch.py` from the titles hand-picked in `picks.json`:',
        "the title's Kitsu cover (else its poster), cropped to 320x200.",
        "Artwork from Kitsu's CDN (media.kitsu.app); every picture is the copyright of its owners.",
        '',
        '| File | Title | Kitsu | Source |',
        '| --- | --- | --- | --- |',
    ]
    for name in sorted(chosen):
        p = chosen[name]
        m = titles.get((p['kind'], str(p['id'])))
        if m is None:
            sys.exit('%s: Kitsu has no %s %s' % (name, p['kind'], p['id']))
        image, source = picture(m)
        image.save(OUT / ('%s.jpg' % name), 'JPEG', quality=QUALITY, optimize=True, progressive=True)
        title = m['titles']['canonical'] or m['slug']
        lines.append('| %s.jpg | %s | %s/%s | %s |' % (name, title.replace('|', '/'), p['kind'], m['id'], source))
        print('%s: %s (%s)' % (name, title, source))
    (OUT / 'SOURCES.md').write_text('\n'.join(lines) + '\n')
    dart = [
        '// Generated by tools/kitsu_explore_images/fetch.py: do not edit.',
        '',
        "part of 'kitsu_explore_images.dart';",
        '',
        '/// The pictures bundled under `assets/images/kitsu_explore/` (names without `.jpg`).',
        'const Set<String> _kitsuExploreFiles = {',
    ] + ["  '%s'," % n for n in sorted(chosen)] + ['};', '']
    DATA.parent.mkdir(parents=True, exist_ok=True)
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
    if '--resolve' in args:
        resolve()
    elif '--sheet' in args:
        sheet(args[args.index('--sheet') + 1])
    else:
        build()


if __name__ == '__main__':
    main()
