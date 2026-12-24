#!/usr/bin/env python3
"""Build Wassla's home page into web/: / and /en/ in English, /fr/, /ar/, and assets/home/.

    python tools/web/home/build.py            write the pages
    python tools/web/home/build.py --check    fail when the committed pages differ from their source

One template (src/page.html and src/parts) and one file of words (src/strings.py). home.js is the only
place that prices a parcel, fills the phone and draws the Earth, so node runs it here for what shows
without a script. Needs Python and node, no package. The server only serves the files it writes.
"""

from __future__ import annotations

import hashlib
import html
import json
import math
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SRC = Path(__file__).resolve().parent / 'src'
WEB = ROOT / 'web'
sys.path[:0] = [str(SRC), str(ROOT / 'tools/web')]
sys.dont_write_bytecode = True
from build_fonts import HOME_ARABIC, HOME_LATIN  # noqa: E402
from strings import LANGS, T, WORDS  # noqa: E402


def read(path):
    return path.read_text(encoding='utf-8')


ICONS, CITIES, TRIPS, FLAGS = (json.loads(read(SRC / f'{name}.json')) for name in ('icons', 'cities', 'trips', 'flags'))
LANDS = json.loads(read(SRC / 'lands.json'))  # the app's 19 countries, west to east
PAGE = read(SRC / 'page.html')
PARTS = {p.stem: read(p).strip() for p in (SRC / 'parts').glob('*.html')}
LAND = ''.join(re.findall(r"'([A-Za-z0-9+/=]+)'", read(ROOT / 'mobile/lib/design/earth_land.dart')))  # the app's own land

COLORS = dict(edge='#C2C8CC', ink='#0E1F2C', white='#fff', soft='#525E69', blue='#2A62A6', green='#0B5D4B', clay='#9B4318', yellow='#FFCD28', cur='currentColor')
NAMES = {'fr': ('FR', 'Français'), 'en': ('EN', 'English'), 'ar': ('عربي', 'العربية')}
# Which of the app's icons each example parcel wears.
WEARS = dict(glasses='parcel', phones='electronics', shirts='clothes', burnous='clothes', coffee='parcel', shoes='parcel', baby='clothes', books='parcel', diploma='doc', djellaba='clothes', coat='clothes', tea='parcel')


def word(key, lang):
    return T[key][LANGS.index(lang)].replace('~', '\u00a0')


def icon(name, size, color='ink', *extra):
    """An app icon. The small yellow corner is drawn from 23 px up, as in the app."""
    kind, body = ICONS[name][0], ICONS[name][1:]
    line, _, corner = body.partition('|')
    line_color = COLORS[color]
    flips = [e for e in extra if e in ('flip', 'back', 'turn', 'arr')]
    accent = next((COLORS[e] for e in extra if e in COLORS), COLORS['yellow'])
    if kind == 'S':
        inner = f'<g fill="none" stroke="{line_color}" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round">{line}</g>'
        if corner and int(size) >= 23:
            inner += f'<g fill="{accent}">{corner}</g>'
    else:
        inner = f'<g fill="{line_color}">{line}</g>'
    cls = ' '.join(['ic', f'i{size}', *flips])
    return f'<svg class="{cls}" viewBox="0 0 24 24" aria-hidden="true">{inner.replace(chr(39), chr(34))}</svg>'


def flag(code):  # Portugal and Saudi Arabia can't be drawn faithfully this small: their names stand alone, as in the app
    return f'<svg class="flag" viewBox="0 0 20 14" aria-hidden="true">{FLAGS[code]}</svg>' if code in FLAGS else ''


def path(name):
    return re.search(r"d='([^']+)'", ICONS[name])[1]


def script():
    """home.js with its data put in."""
    text = read(SRC / 'home.js')
    icons = {name: icon(wears, 28, 'cur') for name, wears in WEARS.items()}
    icons |= {'held': icon('shield', 17, 'green', 'green'), 'done': icon('check', 17, 'green')}
    icons |= {f'flag_{c}': flag(c) for c in FLAGS} | {'arrow': icon('arrow', 17, 'cur', 'flip', 'arr'), 'pin': icon('pin', 26, 'ink')}
    icons |= {'chip_air': icon('plane', 16, 'green'), 'line_air': icon('plane', 21, 'ink', 'turn'), 'head_air': icon('takeoff', 22, 'yellow', 'flip'),
              'chip_road': icon('car', 16, 'green'), 'line_road': icon('car', 21, 'ink'), 'head_road': icon('car', 22, 'yellow')}
    for name, value, empty in (('cities', CITIES, '{}'), ('lands', LANDS, '{}'), ('trips', TRIPS, '[]'), ('words', WORDS, '{}'), ('icons', icons, '{}')):
        text = text.replace(f'/*{{{{{name}}}}}*/{empty}', json.dumps(value, ensure_ascii=False, separators=(',', ':')))
    # A visitor does not download the comments and the indentation.
    text = re.sub(r'(?m)^\s*//.*\n|^[ \t]+|\s+// [^\'"\n]*$', '', text)
    return text.replace('/*{{land}}*/', LAND).replace('/*{{plane}}*/', path('plane')).replace('/*{{car}}*/', path('car'))


def ask_script():
    """What home.js says of the first trip, so that the page and the script never differ."""
    run = """
import fs from 'fs'; import vm from 'vm';
const m = { exports: {} };
vm.runInNewContext(fs.readFileSync(0, 'utf8'), { module: m, Math, String, Infinity, Array, Float32Array, Int16Array, Uint8Array, Uint32Array, atob });
const h = m.exports;
process.stdout.write(JSON.stringify({ facts: Object.fromEntries(['fr', 'en', 'ar'].map(l => [l, h.facts(h.TRIPS[0], l)])), steps: h.STEPS.send.map(s => s[0]) }));
"""
    done = subprocess.run(['node', '--input-type=module', '-e', run], input=script(), capture_output=True, encoding='utf-8')
    if done.returncode:
        sys.exit(done.stderr)
    return json.loads(done.stdout)


SAID = {}


def told(text, lang):
    return re.sub(r'\{(\w+)\}', lambda m: str(SAID['facts'][lang].get(m[1], m[0])), text)


def template(tag, key, lang, cls=''):
    """A word of the phone that follows the visitor's trip: home.js fills data-t again on each change."""
    text = word(key, lang)
    other = f' data-v="{html.escape(word(key + "_v", lang))}"' if key + '_v' in T else ''  # what a traveler reads there
    return f'<{tag}{f" class={chr(34)}{cls}{chr(34)}" if cls else ""} data-t="{html.escape(text)}"{other}>{told(text, lang)}</{tag}>'


def lands_row(lang):
    here = CITIES[TRIPS[0]['from']]['land']
    return ''.join(f'<button type="button" role="radio" aria-checked="{str(k == here).lower()}" tabindex="{0 if k == here else -1}" data-land="{k}"><bdi>{v[lang]}</bdi></button>' for k, v in LANDS.items())


def carry(number, lang):
    f = SAID['facts'][lang]
    live = lambda tag, text, cls='': f'<{tag}{cls and f" class={chr(34)}{cls}{chr(34)}"} data-t="{text}">{re.sub(r"{(.+?)}", lambda m: f[m[1]], text)}</{tag}>'
    return ('<button class="card c-row" type="button" aria-pressed="false">' + live('span', f'{{icon{number}}}', 'kind tile') + '<span>' + live('strong', f'{{item{number}}}')
            + live('span', '{from}{arrow}{to}', 'r') + f'<small>{live("span", f"{{kg{number}}}")} · {word("by" + number, lang)}</small></span>'
            + live('b', f'{{get{number}}}') + icon('chevron', 22, 'soft', 'flip') + f'<i class="picked">{icon("check", 20, "white")}</i></button>')


def arc(name):
    """The flight along the edge of the app's Earth (earth.dart, _FlightPainter), on a 360-wide page."""
    edge = math.asin(154 / 367)
    points = []
    for i in range(41):
        s = i / 40
        a, far = -edge + 2 * edge * s, 367 + 27 * math.sin(math.pi * s)
        points.append(f'{180 + far * math.sin(a):.1f} {403 - far * math.cos(a):.1f}')
    way = 'M' + 'L'.join(points)
    a, b = points[0].split(), points[-1].split()
    stop = lambda p, fill: ''.join(f'<circle cx="{p[0]}" cy="{p[1]}" r="{r}" fill="{f}"/>' for r, f in ((7.7, '#042D49'), (6.3, '#fff'), (3.7, fill)))
    end = name == 'sky2'
    plane = ICONS['plane'][1:].replace("'", '"')
    done = lambda d, cap: f'<path class="done" d="{d}" fill="none" stroke="#F2B600" stroke-width="3.4" stroke-linecap="{cap}"/>'
    svg = lambda inner, cls='': f'<svg{cls} viewBox="0 0 360 90" aria-hidden="true">{inner}</svg>'
    # What moves lies in small boxes of its own over a picture that stays: the yellow line in one that opens
    # (.cut), from the rim of the first stop to the rim of the last; the plane and the tick each in theirs.
    far = lambda p, q: math.hypot(p[0] - q[0], p[1] - q[1])
    xy = [tuple(map(float, p.split())) for p in points]
    inside = [p for p in xy if far(p, xy[0]) > 7.7 and far(p, xy[-1]) > 7.7]
    rim = lambda stop, on: tuple(stop[n] + (on[n] - stop[n]) * 7.4 / far(stop, on) for n in (0, 1))
    line = 'M' + 'L'.join(f'{x:.1f} {y:.1f}' for x, y in [rim(xy[0], inside[0]), *inside, rim(xy[-1], inside[-1])])
    still = f'<path d="{way}" fill="none" stroke="#6B7785" stroke-width="1.9" stroke-linecap="round" stroke-dasharray="2.8 5.2"/>' + (done(way, 'round') if end else '') + stop(a, '#F2B600') + stop(b, '#042D49')
    if end:
        moves = '<svg class="tick" viewBox="-15 -15 30 30" aria-hidden="true"><circle r="14" fill="#fff"/><circle r="12" fill="#0B5D4B"/><path d="M-5 .4l3.6 3.6L5.4-3.8" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/></svg>'
    else:
        moves = (f'<div class="cut"><div>{svg(done(line, "butt"))}</div></div><svg class="ring" viewBox="-15 -15 30 30" aria-hidden="true"><circle r="13" fill="none" stroke="#F2B600" stroke-width="2"/></svg>'
                 f'<svg class="plane" viewBox="0 0 24 24" fill="#0E1F2C" aria-hidden="true">{plane}</svg>')
    return f'<div class="arc" data-part="{name}">{svg(still)}{moves}</div>'


def body(lang):
    f = SAID['facts'][lang]
    special = dict(
        lang=lang,
        langs='\n    '.join(f'<a href="/{c}/" lang="{c}" hreflang="{c}" aria-label="{NAMES[c][1]}"{" aria-current=" + chr(34) + "true" + chr(34) if c == lang else ""}>{NAMES[c][0]}</a>' for c in LANGS),
        delete_at={'fr': '#fr', 'en': '', 'ar': '#ar'}[lang],
        stops=''.join(f'<li><button class="stop" type="button"><b>{WORDS[lang]["steps"][name]}</b><i></i></button></li>' for name in SAID['steps']),
        plane=ICONS['plane'][1:].replace("'", '"'),
        title_now=WORDS[lang]['title'][0], line_now=WORDS[lang]['line'][0],
        first_from=CITIES[TRIPS[0]['from']][lang], first_to=CITIES[TRIPS[0]['to']][lang], lands_row=lands_row(lang),
        first_pay=f['pay'], first_kg=f['kg'], first_get=f['get'], first_total=f['get1'], first_sofar=f['sofar'])

    def fill(match):
        name, *args = match[1].split(':')
        if name.startswith('>'):
            return expand(PARTS[name[1:]])
        if name == 'ic':
            return icon(*args)
        if name == 't':
            return template(args[0], args[1], lang, *args[2:])
        if name == 'carry':
            return carry(*args, lang)
        if name == 'arc':
            return arc(*args)
        if name == 'bar':
            time = ':'.join(args)
            key = time.lstrip('@')
            said = f'<span data-t="{{{key}}}">{f[key]}</span>' if time.startswith('@') else f'<span data-part="{time[1:]}">{f["leaves"]}</span>' if time.startswith('=') else f'<span>{time}</span>'
            return expand(PARTS['bar'].replace('<span>{{time}}</span>', said))
        return special[name] if name in special else expand(told(word(name, lang), lang))

    def expand(text):
        return re.sub(r'\{\{([^}]+)\}\}', fill, text)

    return expand(PAGE)


def static(lang):
    alternates = '\n'.join(f'  <link rel="alternate" hreflang="{c}" href="/{c}/">' for c in LANGS)
    faces = ['home/fonts/elmessiri', 'home/fonts/notosansarabic'] if lang == 'ar' else ['home/fonts/fraunces', 'home/fonts/dmsans']
    preload = '\n'.join(f'  <link rel="preload" href="/assets/{f}.woff2" as="font" type="font/woff2" crossorigin>' for f in faces)
    title, about = word('title', lang), word('description', lang)
    return f'''<!doctype html>
<html lang="{lang}" dir="{'rtl' if lang == 'ar' else 'ltr'}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>{title}</title>
  <meta name="description" content="{about}">
  <meta name="theme-color" content="#F8F6F1">
  <meta name="color-scheme" content="light">
  <link rel="icon" href="/assets/favicon.svg" type="image/svg+xml">
  <link rel="icon" href="/favicon.ico" sizes="48x48">
  <link rel="canonical" href="/{lang}/">
{alternates}
  <link rel="alternate" hreflang="x-default" href="/en/">
  <meta property="og:type" content="website">
  <meta property="og:title" content="{title}">
  <meta property="og:description" content="{about}">
  <meta property="og:url" content="/{lang}/">
  <meta property="og:locale" content="{lang}">
  <meta property="og:site_name" content="Wassla">
{preload}
  <link rel="stylesheet" href="{versioned('home.css', css())}">
  <script src="{versioned('home.js', script())}"></script>
</head>
<body>
{body(lang)}
</body>
</html>
'''


def versioned(name, text):
    """A browser keeps this address for a year (gateway.Caddyfile); another text has another address."""
    return f'/assets/home/{name}?v={hashlib.sha256(text.encode()).hexdigest()[:10]}'


def check_letters(files):
    """Every character of the pages must be in the fonts cut for them."""
    ranges = [r[2:].split('-') for r in f'{HOME_LATIN},{HOME_ARABIC}'.split(',')]
    has = {chr(c) for r in ranges for c in range(int(r[0], 16), int(r[-1], 16) + 1)} | set('\n\u200e\u200f')
    missing = set(html.unescape(''.join(files.values()))) - has
    if missing:
        sys.exit(f'Not in HOME_LATIN or HOME_ARABIC of tools/web/build_fonts.py: {sorted(missing)}')


def css():
    text = read(SRC / 'home.css')
    # `12u` is 12 of the phone's own pixels: the app is drawn on a 360-wide screen.
    text = re.sub(r'(?<![\w.#])(-?\d*\.?\d+)u\b', r'calc(var(--u)*\1)', text)
    sizes = sorted({int(n) for n in re.findall(r'\{\{ic:\w+:(\d+)', PAGE + ''.join(PARTS.values()))} | {15, 16, 17, 20, 21, 22, 26, 28})  # and those home.js sets
    text = re.sub(r'\s*\n\s*', '\n', re.sub(r'/\*.*?\*/', '', text, flags=re.S)).lstrip()
    return ''.join(f'.i{n}{{width:calc(var(--u)*{n});height:calc(var(--u)*{n})}}' for n in sizes) + '\n' + text


def main():
    SAID.update(ask_script())
    files = {f'{lang}/index.html': static(lang) for lang in LANGS}
    files |= {'index.html': files['en/index.html'], 'assets/home/home.css': css(), 'assets/home/home.js': script()}
    check_letters(files)
    if '--check' in sys.argv:
        old = [name for name, text in files.items() if not (WEB / name).is_file() or read(WEB / name) != text]
        if old:
            sys.exit('Not what the source gives: ' + ', '.join(f'web/{name}' for name in old) + '. Run: python tools/web/home/build.py')
        print(f'the home page is what its source gives ({len(files)} files)')
        return
    for name, text in files.items():
        (WEB / name).parent.mkdir(parents=True, exist_ok=True)
        (WEB / name).write_text(text, encoding='utf-8', newline='\n')


if __name__ == '__main__':
    main()
