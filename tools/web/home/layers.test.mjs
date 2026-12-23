// Nothing of a screen that has left may stay on top of another. Every element of every screen is walked,
// at rest and every 40 ms through every change, tapped at random moments in random order.
import { open } from './dom.mjs';
import { styles, seenUnder } from './style.mjs';
import { code, css, pages } from './site.mjs';

let seed = 20261223; const any = n => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return Math.floor(seed / 0x7fffffff * n) % n; };
let swipes = 0, taps = 0, walks = 0, parts = 0, ready = 0; const bad = [];
for (const lang of ['fr', 'en', 'ar']) for (const [W, H] of [[390, 664], [1366, 650]]) for (const calm of [false, true]) {
  const p = open(code, pages[lang], { W, H, calm }), look = styles(css, W, calm), screens = p.all('.glass .screen'), wrong = x => { if (bad.length < 12) bad.push(`${lang} ${W} ${side}: ${x}`); else bad.push(''); };
  let pulls = false, side = 'send', was = new Map();
  const check = () => {
    walks++; const w = 360 * parseFloat(p.root.styles['--u']);
    const on = screens.filter(s => s.on), at = s => +(/3d\(([-\d.]+)/.exec(s.styles.transform)?.[1] ?? 0), now = new Map();
    if (on.length < 1 || on.length > 2) wrong(on.length + ' screens on show');
    // The next screen may wait beside the glass, laid out but never seen: one at most, clear of the glass by
    // more than its shadow reaches, in a glass that cuts off what is outside.
    const beside = screens.filter(s => !s.on && s.styles.display === 'block'), u1 = w / 360; ready += beside.length;
    if (beside.length > 1 || beside.some(s => !s.ready)) wrong('waiting: ' + beside.map(s => s.shows));
    for (const s of beside) if (!(Math.abs(at(s)) >= w + 26 * u1 * 1.5 - .1) || look.get(p.one('.glass'), 'overflow') !== 'hidden' || s.styles.transform.includes('scale')) wrong(s.shows + ' waits where it can be seen');
    for (const s of screens) if (!beside.includes(s)) for (const e of seenUnder(look, s)) {
      parts++;
      if (!s.on) { wrong(`${s.shows}: <${e.tagName} class="${e.className}"> over ${on.map(o => o.shows)}`); break; }
    }
    if (on.length === 1 && (Math.abs(at(on[0])) > (pulls ? w * .13 : .01) || (on[0].styles.opacity ?? '1') !== '1')) wrong(on[0].shows + ' alone, not in its place');
    if (on.length === 2) {
      const [under, over] = [...on].sort((a, b) => a.styles.zIndex - b.styles.zIndex);
      if (under.styles.zIndex === over.styles.zIndex || (under.styles.opacity ?? '1') !== '1' || (over.styles.opacity ?? '1') !== '1') wrong(`${under.shows} and ${over.shows} mixed`);
      const x = at(over), u = at(under); /* at 0 it covers the whole glass */ if ((Math.abs(x) < .01 ? Math.abs(u) > w * .29 : x > 0 ? u < -w * .29 || u > .01 : u > w * .29 || u < -.01) || Math.abs(x) > w + 1) wrong('a gap between two screens');
    }
    for (const s of on) {
      now.set(s, [at(s), s.styles.zIndex]);
      if (was.has(s) && was.get(s)[1] === s.styles.zIndex && Math.abs(at(s) - was.get(s)[0]) > w * .6) wrong(s.shows + ' jumped');
    }
    for (const s of on) if (look.get(s, 'overflow') !== 'hidden') wrong(s.shows + ' may stick out');
    was = now;
  };
  const run = ms => { for (let t = 0; t < ms; t += 40) { p.run(40, 20); check(); } };
  p.run(200); if (W < 900) p.scroll(p.one('#film').filmTop - 6);
  if (!calm) { run(24000); if (p.one('.play').attrs['data-does'] === 'again') { p.click('.play'); run(9000); } } // all the way, and once more
  for (let i = 0; i < 46; i++) {
    const what = any(W < 900 ? 16 : 12), stops = p.all('.stop'); taps++;
    if (what < 6) p.click(stops[any(6)]);
    else if (what === 6) { side = side === 'send' ? 'travel' : 'send'; p.change(p.one(`[value=${side}]`)); }
    else if (what === 7) p.input('kg', .5 + any(29) / 2);
    else if (what === 8) p.click(p.all('.swap')[0]);
    else if (what === 9) p.click('.play');
    else if (what === 10) p.click('#phone', W < 900 ? 200 : 1100, 300);
    else if (what > 11) { // a finger: across, back and forth, let go anywhere, or taken away by the page's own scrolling
      pulls = true;
      let x = 200;
      const e = type => ({ target: p.one('#phone'), clientX: x, clientY: 300, pointerId: 1, isPrimary: true, type }), way = any(2) ? 1 : -1;
      swipes++;
      p.fire('pointerdown', e('pointerdown'));
      for (let n = 2 + any(12); n > 0; n--) {
        x += way * (any(5) ? 1 : -1) * (8 + any(28));
        p.fire('pointermove', e('pointermove'));
        p.run(20, 20);
        check();
      }
      const end = any(4) ? 'pointerup' : 'pointercancel'; p.fire(end, e(end)); for (let n = 0; n < 12; n++) { if (n === 5 && !any(3)) p.click(stops[any(6)]); p.run(20, 20); check(); } p.run(20, 20); pulls = false; check(); }
    else p.size(W, H, H - any(3) * 20);
    run(40 * (1 + any(9)));
  }
  p.size(W, H); run(1200);
  if (screens.filter(s => s.on).length !== 1) wrong('not at rest');
}
console.log(`${bad.length ? 'FAIL' : 'ok  '} ${taps} taps, ${swipes} swipes among them, ${walks} looks, ${parts} painted parts: ${bad.length ? bad.length + ' times something stood where it should not: ' + bad.filter(Boolean).slice(0, 6).join(' | ') : 'only the one screen or the two that change, and ' + ready + ' times the next one, waiting clear of the glass'}`);
if (bad.length) process.exitCode = 1;
