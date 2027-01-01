#!/usr/bin/env python3
"""Builds the pictures of the Simkl Explore cards (assets/images/simkl_explore/).

For every card (catalogue x ranking, catalogue x genre, anime format) it asks the Simkl
catalogue call the card opens (`/{anime|tv|movies}/genres/...`), keeps the most famous title
(IMDb votes for shows and movies, MyAnimeList votes for anime) not already used by another
card, downloads its Simkl poster and crops it to 225x321 (the size of MyAnimeList's Explore
pictures). `picks.json` overrides the automatic choice of a card with a Simkl id or a title
(checked by hand on a contact sheet: on-topic, no text-heavy or explicit artwork).

Usage (from the repository root, network needed, Pillow installed):
    python3 -I tools/simkl_explore_images/fetch.py            # candidates (cached) + pictures
    python3 -I tools/simkl_explore_images/fetch.py --refresh  # ask the API again
    python3 -I tools/simkl_explore_images/fetch.py --list CARD  # a card's candidates

The Simkl key is read from assets/.env (SIMKL_CLIENT_ID) and never printed. Candidates are
cached in .dart_tool/simkl_explore_images/ (git-ignored).
"""

import io
import json
import re
import sys
import time
import urllib.parse
import urllib.request
from pathlib import Path

from PIL import Image

ROOT = Path.cwd()
HERE = ROOT / 'tools' / 'simkl_explore_images'
OUT = ROOT / 'assets' / 'images' / 'simkl_explore'
DATA = ROOT / 'lib' / 'widgets' / 'Simkl' / 'explore' / 'simkl_explore_images_data.dart'
CACHE = ROOT / '.dart_tool' / 'simkl_explore_images'
API = 'https://api.simkl.com'
WIDTH, HEIGHT, QUALITY = 225, 321, 85

KINDS = {'anime': 'anime', 'tv': 'tv', 'movie': 'movies'}

# The rankings of simklRankings(kind): file word -> API sort.
RANKINGS = {
    'rank': 'rank',
    'popular_month': 'popular-this-month',
    'popular_all': 'popular-all-time',
    'voted': 'voted',
    'newest': 'release-date',
}
FORMATS = ['tv', 'movies', 'ovas', 'onas']


def dart_list(name):
    """A genre list of lib/services/api/SimKl/simkl_discover_service.dart."""
    text = (ROOT / 'lib/services/api/SimKl/simkl_discover_service.dart').read_text()
    body = re.search(r'const List<String> %s = \[(.*?)\];' % name, text, re.S).group(1)
    return [g for g in re.findall(r"'([^']+)'", body) if g != 'all']


GENRES = {
    'anime': dart_list('simklGenres'),
    'tv': dart_list('simklTvGenres'),
    'movie': dart_list('simklMovieGenres'),
}


def key():
    for line in (ROOT / 'assets/.env').read_text().splitlines():
        if line.startswith('SIMKL_CLIENT_ID='):
            return line.split('=', 1)[1].strip().strip('"\'')
    sys.exit('SIMKL_CLIENT_ID missing from assets/.env')


def path_of(kind, genre='all', sort='popular-all-time', fmt='all'):
    if kind == 'anime':
        return '/anime/genres/%s/%s/all/all/%s' % (genre, fmt, sort)
    if kind == 'tv':
        return '/tv/genres/%s/all-types/all-countries/all-networks/all-years/%s' % (genre, sort)
    return '/movies/genres/%s/all-types/all-countries/all-years/%s' % (genre, sort)


def get(path, api_key):
    query = urllib.parse.urlencode({'page': 1, 'limit': 50, 'client_id': api_key})
    req = urllib.request.Request('%s%s?%s' % (API, path, query), headers={
        'simkl-api-key': api_key,
        'User-Agent': 'mywatchlist-explore-images/1.0',
    })
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=30) as r:
                data = json.load(r)
                return data if isinstance(data, list) else []
        except Exception as e:  # noqa: BLE001 - retried, then reported
            if attempt == 3:
                print('  ! %s: %s' % (path, e))
                return []
            time.sleep(2 * (attempt + 1))
    return []


def cards():
    """Every card: (file name, kind, [API paths whose titles are candidates])."""
    out = []
    for kind in KINDS:
        for word, sort in RANKINGS.items():
            out.append(('rank_%s_%s' % (kind, word), kind, [path_of(kind, sort=sort)]))
        for g in GENRES[kind]:
            paths = [path_of(kind, genre=g, sort=s) for s in ('popular-all-time', 'rank')]
            out.append(('genre_%s_%s' % (kind, g.replace('-', '_')), kind, paths))
    for f in FORMATS:
        out.append(('format_anime_%s' % f, 'anime', [path_of('anime', sort='rank', fmt=f)]))
    return out


def fame(item, kind):
    ratings = item.get('ratings') or {}
    source = ratings.get('mal' if kind == 'anime' else 'imdb') or ratings.get('simkl') or {}
    return source.get('votes') or 0


def candidates(refresh):
    CACHE.mkdir(parents=True, exist_ok=True)
    cached = CACHE / 'candidates.json'
    if cached.exists() and not refresh:
        return json.loads(cached.read_text())
    api_key = key()
    result = {}
    for name, kind, paths in cards():
        seen, items = set(), []
        for p in paths:
            for it in get(p, api_key):
                sid = (it.get('ids') or {}).get('simkl_id')
                if sid and it.get('poster') and sid not in seen:
                    seen.add(sid)
                    items.append({'id': sid, 'title': it.get('title'), 'year': it.get('year'),
                                  'poster': it['poster'], 'fame': fame(it, kind)})
        items.sort(key=lambda x: -x['fame'])
        result[name] = items
        print('%-40s %3d candidates' % (name, len(items)))
        time.sleep(0.3)
    cached.write_text(json.dumps(result, indent=1, ensure_ascii=False))
    return result


def choose(cands):
    """Card -> chosen title: picks.json first, then the most famous title not used yet."""
    picks = {k: v for k, v in json.loads((HERE / 'picks.json').read_text()).items() if not k.startswith('_')}
    chosen, used = {}, set()
    for name, items in cands.items():
        want = picks.get(name)
        if want is None:
            continue
        hit = next((i for i in items if i['id'] == want), None)
        # A famous title of the same catalogue when the card's own list has none (the newest
        # movies are all unknown): looked up in the other cards' candidates of that kind.
        hit = hit or next((i for other, its in cands.items() if other.split('_')[1] == name.split('_')[1]
                           for i in its if i['id'] == want), None)
        if hit is None:
            sys.exit('%s: pick %r is not among the candidates' % (name, want))
        chosen[name] = hit
        used.add(hit['id'])
    for name, items in cands.items():
        if name in chosen:
            continue
        pool = [i for i in items if i['id'] not in used] or items
        if pool:
            chosen[name] = pool[0]
            used.add(pool[0]['id'])
    return chosen


def picture(poster):
    url = 'https://simkl.in/posters/%s_m.jpg' % poster
    with urllib.request.urlopen(urllib.request.Request(url, headers={
            'User-Agent': 'mywatchlist-explore-images/1.0'}), timeout=30) as r:
        image = Image.open(io.BytesIO(r.read())).convert('RGB')
    # Cover crop to 225x321, centred.
    scale = max(WIDTH / image.width, HEIGHT / image.height)
    image = image.resize((round(image.width * scale), round(image.height * scale)), Image.LANCZOS)
    left, top = (image.width - WIDTH) // 2, (image.height - HEIGHT) // 2
    return image.crop((left, top, left + WIDTH, top + HEIGHT))


def main():
    args = sys.argv[1:]
    cands = candidates('--refresh' in args)
    if '--list' in args:
        name = args[args.index('--list') + 1]
        for i in cands.get(name, [])[:25]:
            print('%8d %9d  %s (%s)' % (i['id'], i['fame'], i['title'], i['year']))
        return
    chosen = choose(cands)
    OUT.mkdir(parents=True, exist_ok=True)
    wanted = {'%s.jpg' % n for n in chosen}
    for old in OUT.glob('*.jpg'):
        if old.name not in wanted:
            old.unlink()
    lines = [
        '# Simkl Explore pictures',
        '',
        'Posters of the Simkl Explore cards, built by `tools/simkl_explore_images/fetch.py`',
        'from the Simkl catalogue call each card opens (manual picks in `picks.json`).',
        'Artwork from the Simkl CDN (simkl.in); every picture is the copyright of its owners.',
        '',
        '| File | Title | Simkl id |',
        '| --- | --- | --- |',
    ]
    for name in sorted(chosen):
        hit = chosen[name]
        target = OUT / ('%s.jpg' % name)
        picture(hit['poster']).save(target, 'JPEG', quality=QUALITY, optimize=True, progressive=True)
        lines.append('| %s.jpg | %s (%s) | %s |' % (name, hit['title'], hit['year'], hit['id']))
    (OUT / 'SOURCES.md').write_text('\n'.join(lines) + '\n')
    dart = [
        '// Generated by tools/simkl_explore_images/fetch.py: do not edit.',
        '',
        "part of 'simkl_explore_images.dart';",
        '',
        '/// The pictures bundled under `assets/images/simkl_explore/` (names without `.jpg`).',
        'const Set<String> _simklExploreFiles = {',
    ] + ["  '%s'," % n for n in sorted(chosen)] + ['};', '']
    DATA.write_text('\n'.join(dart))
    total = sum(p.stat().st_size for p in OUT.glob('*.jpg'))
    print('%d pictures, %.1f MB' % (len(chosen), total / 1e6))


if __name__ == '__main__':
    main()
