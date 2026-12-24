// The built page, run in dom.mjs: what a visitor does, and what must then be true.
import vm from 'node:vm';
import { open, visits, Node } from './dom.mjs';
import { styles } from './style.mjs';
import { code, css, pages } from './site.mjs';
const ok = (name, value) => { console.log(value ? 'ok  ' : 'FAIL', name); if (!value) process.exitCode = 1; };
const plain = s => s.replace(/<[^>]+>/g, ' ').replace(/[\s\u00a0]+/g, ' ').trim();
const nb = s => s.replace(/\u00a0/g, ' ');
const start = ({ lang = 'fr', ...o } = {}) => open(code, pages[lang], o);
const PC = { W: 1366, H: 650 };
const m = { exports: {} };
vm.runInNewContext(code, { module: m, Math, String, Infinity, Array, Float32Array, atob });
const h = m.exports, SEND = h.STEPS.send, TRAVEL = h.STEPS.travel;
// What a browser would paint, by the page's own style sheet: style.mjs.
const looks = {};
const lookOf = (W, calm) => looks[W + '' + calm] ??= styles(css, W, calm);
const seen = e => lookOf(Node.size.W, false).painted(e);
const amount = p => plain(p.one('.amount').innerHTML);
const key = name => Object.keys(h.CITIES).find(c => ['fr', 'en', 'ar'].some(l => h.CITIES[c][l] === name || h.CITIES[c].long?.[l] === name));
const on = p => [p.one('.town-from'), p.one('.town-to')].map(e => key(e.querySelector('span').textContent.trim())).join();
const shows = p => p.all('.glass .screen').filter(e => e.on).map(e => e.getAttribute('data-s'));
const say = p => p.all('.say').filter(seen).map(e => nb(e.querySelector('h2').textContent));
const step = p => p.all('.stop').findIndex(e => e.classList.contains('on'));
const stop = (p, i) => p.click(p.all('.stop')[i]);
const does = p => p.one('.play').attrs['data-does'];
const names = p => p.all('.names .name').filter(e => !e.classList.contains('out') && seen(e));
const city = (p, c) => p.click(p.all('.names .name').find(e => e.getAttribute('data-city') === c && !e.classList.contains('out')));
const land = (p, l) => p.click(p.all('.lands button').find(e => e.getAttribute('data-land') === l));
const end = p => p.all('.pick').findIndex(e => e.attrs['aria-pressed'] === 'true');
const go = (p, a, b) => {
  p.click(p.one('.town-from'));
  land(p, h.CITIES[a].land);
  city(p, a);
  p.run(600);
  land(p, h.CITIES[b].land);
  city(p, b);
  p.run(600);
  p.click('.enough');
  p.run(700);
};
const hand = p => p.root.classList.contains('hand');
const fill = (p, i) => {
  const e = p.all('.stop i')[i], a = +/X\(([-\d.]+)/.exec(e.styles.transform)[1];
  return e.plays ? a + (1 - a) * Math.min(1, (p.now - e.plays.at) / e.plays.o.duration) : a;
};
const plane = p => hand(p) ? 100 * (step(p) + fill(p, step(p))) : +/translate3d\(([-\d.]+)px/.exec(p.one('.craft').styles.transform)[1];
const eur = c => (c / 100).toFixed(2).replace('.', ',') + ' €';
const whole = steps => steps.reduce((s, x) => s + h.lasts(x), 0);
const film = p => p.scroll(p.one('#film').filmTop + (parseFloat(p.root.styles['--goal']) || 0));
const belongs = { price: ['pay'], yes: ['ask', 'yes'], held: ['held'], code: ['code', 'type', 'taken'], way: ['fly', 'landed'], given: ['given'], paid: ['coming', 'paid'], carry: ['carry'] };
// One complete, understandable step: one name marked, one title, one screen, all of the same step.
const whole1 = (p, steps) => {
  const i = step(p), s = shows(p), t = p.all('.say').filter(seen);
  return i >= 0 && p.all('.stop').filter(e => e.attrs['aria-current'] === 'step').length === 1 && s.length === 1 && t.length === 1 && belongs[steps[i][0]].includes(s[0]) && t[0].scene === steps[i][0];
};

// The first screen.
let p = start(PC); p.run(400);
ok('a computer opens on Istanbul, Alger, 1,5 kg, 30,00 €, the film playing: ' + say(p), on(p) === 'istanbul,algiers' && amount(p) === '30,00 €' && does(p) === 'pause' && step(p) === 0 && shows(p).join() === 'pay' && plain(p.one('.screen .hero').innerHTML).includes('30,00 €'));
const worn = q => q.all('[data-photo]').map(e => e.innerHTML.includes('/assets/home/tshirts.webp') && !e.classList.contains('kind'));
{
  const q = start(PC); q.run(400); const first = worn(q); q.input('kg', 7); q.run(400);
  ok('the T-shirts have their photo, the other parcels an icon', first.length > 0 && first.every(Boolean) && !worn(q).some(Boolean) && q.all('[data-photo]').every(e => e.innerHTML.includes('<svg') && e.classList.contains('kind')));
}
{
  const q = start({ W: 360, H: 640 }), name = () => q.one('.town-from span'); q.run(400);
  const size = name().styles.fontSize; go(q, 'valencia', 'algiers');
  ok('on a small phone a long city name takes smaller type and is whole: ' + name().textContent, !size && name().styles.fontSize && name().scrollWidth <= name().clientWidth);
  go(q, 'paris', 'algiers'); ok('  and a short one has its size back', !name().styles.fontSize);
}
ok('six steps, named: ' + p.all('.stop b').map(e => e.textContent).join(' / '), p.all('.stop').length === 6 && p.all('.stop b').every(e => e.textContent));
{
  const at = [plane(p)];
  p.run(1000);
  at.push(plane(p));
  p.run(1000);
  at.push(plane(p));
  ok('the plane moves along as time runs', at[0] < at[1] && at[1] < at[2]);
}

// By itself, all the way, on both sides; and what is on show at every moment.
for (const [mode, steps] of [['send', SEND], ['travel', TRAVEL]]) for (const size of [PC, { W: 390, H: 664 }]) {
  p = start(size);
  if (size.W < 900) film(p);
  if (mode === 'travel') { p.run(300); p.change(p.one('[value=travel]')); } const t0 = p.now, all = whole(steps) + (size === PC && mode === 'send' ? 2500 : 0), green = [], seenSteps = [], shown = [];
  let half = 0, worst = 0, back = 0, last = -1e9;
  while (p.now - t0 < all + 1500) {
    p.run(16);
    const i = step(p);
    if (p.one('.arrival').classList.contains('on') && green.at(-1) !== shows(p).at(-1)) green.push(shows(p).at(-1));
    if (seenSteps.at(-1) !== i) seenSteps.push(i);
    const s = shows(p);
    if (s.length === 1 && shown.at(-1) !== s[0]) shown.push(s[0]);
    half = whole1(p, steps) ? 0 : half + 16;
    worst = Math.max(worst, half);
    if (step(p) < 5 && p.now - t0 > 500) { back += plane(p) < last - .5; last = plane(p); }
  }
  ok(`${mode} ${size.W}: plays ${seenSteps.join('')} in ${(all / 1000).toFixed(1)} s, longest change ${worst} ms`, seenSteps.join('') === '012345' && worst <= 300 && !back);
  if (size === PC) ok('  green at the last stop only with: ' + green, green.join() === (mode === 'send' ? 'given' : 'paid'));
  ok('  its screens: ' + shown, shown.join() === [].concat(...steps.map(s => s[1].map(x => x[0]))).join());
  ok('  and rests at the arrival, ready to play again', step(p) === 5 && does(p) === 'again' && (hand(p) ? [0, 1, 2, 3, 4, 5].every(i => fill(p, i) === 1) : p.one('.arrival').classList.contains('on')) && p.run(2000) === 0 && p.timers === 0);
  p.click('.play'); p.run(500); ok('  again from the first step', step(p) === 0 && does(p) === 'pause');
}
// The step's clock is exact however slow the frames.
{
  const at = [];
  for (const beat of [16, 33, 60]) { p = start(PC); let t = 0; while (step(p) < 3 && t < 30000) { p.run(beat, beat); t += beat; } at.push(t); } const want = 2500 + whole(SEND.slice(0, 3));
  ok(`the fourth step starts after ${at} ms at 60, 30 and 16 frames a second (${want} set)`, at.every(t => Math.abs(t - want) < 260));
}

// The visitor leads.
p = start(PC);
p.run(7000);
stop(p, 3);
p.run(60);
ok('a tap on a step changes title and name in the same moment', step(p) === 3 && shows(p).includes('code'));
p.run(260);
ok('and stands complete within 300 ms: ' + say(p), whole1(p, SEND));
p.run(12000);
ok('it stays there', step(p) === 3 && does(p) === 'play' && p.run(500) === 0);
p.click('.play');
p.run(400);
ok('play goes on with the next step', step(p) === 4 && does(p) === 'pause');
p.run(4000);
p.click('.play');
const held = plane(p), clock1 = p.one('[data-part=clock]').textContent;
p.run(4000);
ok('pause holds everything: ' + clock1, does(p) === 'play' && Math.abs(plane(p) - held) < 1 && p.one('[data-part=clock]').textContent === clock1 && p.run(300) === 0);
p.click('.play');
p.run(600);
ok('and play resumes in the same step', step(p) === 4 && plane(p) > held);
p = start(PC);
p.run(7000); /* the change to step two is about to start */ p.run(180);
ok('in the middle of a change', shows(p).length === 2);
stop(p, 4);
p.run(300);
ok('a tap still lands on one whole step: ' + say(p), step(p) === 4 && whole1(p, SEND));
stop(p, 2);
p.run(80);
stop(p, 0);
p.run(80);
stop(p, 5);
p.run(320);
ok('so do three quick ones', step(p) === 5 && whole1(p, SEND) && p.frames <= 1);
p.run(6000);
ok('the last step rests', does(p) === 'again');
p = start(PC);
p.run(500);
p.key(p.one('.play'), 'ArrowRight');
p.run(400);
ok('arrow keys: next', step(p) === 1);
p.key(p.one('body') ?? p.root, 'ArrowLeft');
p.run(400);
ok('and back', step(p) === 0 && does(p) === 'play');
p.key(p.root, 'ArrowDown');
p.run(300);
ok('up and down stay the page’s', step(p) === 0);
p.key(p.one('#kg'), 'ArrowRight'); p.run(300); ok('the slider keeps its own arrows', step(p) === 0);
p.key(p.all('.stop')[0], 'ArrowRight');
p.run(20);
ok('the keyboard follows to the next name', step(p) === 1);
ok('  focus on the step shown', p.doc.constructor.focused === p.all('.stop')[1]);
p.click('#phone', 1200, 300);
p.run(400);
ok('a tap on the phone: next', step(p) === 2);
p.click('#phone', 990, 300);
p.run(400);
ok('at its edge: back', step(p) === 1);
{
  const q = start(PC);
  q.run(300);
  q.drag(1200, 1100, '#phone');
  q.release();
  q.run(400);
  ok('one swipe, one step', step(q) === 1);
  q.drag(1100, 1200, '#phone');
  q.release();
  q.run(400);
  ok('the other way, back', step(q) === 0);
  q.drag(1200, 1180, '#phone');
  q.release();
  q.run(400);
  ok('a small one stays', step(q) === 0);
}
{
  const q = start({ ...PC, lang: 'ar' });
  q.run(300);
  q.drag(1100, 1200, '#phone');
  q.release();
  q.run(400);
  ok('in Arabic the swipe is mirrored', step(q) === 1);
  q.key(q.root, 'ArrowLeft');
  q.run(400);
  ok('and the arrows', step(q) === 2);
  const a = plane(q);
  q.click('.play');
  q.run(3000);
  ok('the plane flies to the left', plane(q) < a);
}

// On a phone: the bars fill, a finger draws the next screen along, in Arabic the other way round.
for (const lang of ['fr', 'ar']) { const s = lang === 'ar' ? -1 : 1, q = start({ W: 390, H: 664, lang }); q.run(300); film(q); q.run(1500); const f = fill(q, 0); q.run(1000); ok(`${lang}, phone: the first bar fills (${f.toFixed(2)}, ${fill(q, 0).toFixed(2)}), the others wait`, f > .2 && fill(q, 0) > f + .15 && fill(q, 1) === 0);
  const at = e => +/3d\(([-\d.]+)/.exec(e.styles.transform)[1], scr = n => q.one(`.glass [data-s=${n}]`);
  q.drag(200, 200 - s * 120, '#phone');
  ok('  under the finger the next screen comes along: ' + at(scr('yes')), shows(q).join() === 'pay,yes' && Math.sign(at(scr('yes'))) === s && Math.abs(Math.abs(at(scr('yes'))) - 246) < 2);
  q.release();
  q.run(400);
  ok('  let go, it is the next step', step(q) === 1 && whole1(q, SEND));
  q.drag(200, 200 + s * 90, '#phone');
  ok('  the other way, the one before', shows(q).join() === 'pay,yes' && Math.sign(at(scr('pay'))) === -s);
  q.release('pointercancel');
  q.run(400);
  ok('  taken away by a scroll, it comes back', step(q) === 1 && whole1(q, SEND));
  q.drag(200, 200 + s * 90, '#phone');
  q.release();
  q.run(400);
  ok('  let go, back', step(q) === 0 && whole1(q, SEND));
  q.drag(200, 200 + s * 90, '#phone');
  ok('  before the first there is nothing: it gives a little', shows(q).join() === 'pay' && Math.abs(at(scr('pay'))) > 5 && Math.abs(at(scr('pay'))) < 48);
  q.release();
  q.run(400);
  ok('  and stands again', step(q) === 0 && whole1(q, SEND));
  q.drag(200, 180, '#phone', 400, 6, 60);
  q.release();
  q.run(400);
  ok('  a small slow one stays', step(q) === 0);
  stop(q, 3); q.run(400); ok('  a tap on a bar: that step, the ones before it full', step(q) === 3 && [0, 1, 2].every(i => fill(q, i) === 1) && fill(q, 4) === 0 && whole1(q, SEND)); q.click('.play'); q.run(500); const h1 = fill(q, step(q)); q.click('.play'); q.run(50); const h2 = fill(q, step(q)); q.run(3000); ok('  a pause holds the bar', fill(q, step(q)) === h2 && h2 >= h1); }
{
  const q = start({ W: 390, H: 664, calm: true });
  q.run(300);
  film(q);
  q.run(300);
  q.drag(200, 60, '#phone');
  ok('phone, reduced motion: nothing follows the finger, the step still changes', shows(q).length === 1);
  q.release();
  q.run(40);
  ok('  at once', step(q) === 1 && whole1(q, SEND) && fill(q, 0) === 1);
}
{
  let q = start({ W: 390, H: 664 });
  q.run(300);
  q.size(1366, 650);
  q.run(300);
  ok('from a phone to a computer: every part is back in its place', q.one('.which').parent === q.one('.ways') && q.one('.earth').parent === q.one('#film') && q.one('.open').parent === q.one('#film') && q.one('.how').parent === q.one('#price') && q.one('#film').children.filter(c => c.tagName).map(c => c.className || c.id).join() === start(PC).one('#film').children.filter(c => c.tagName).map(c => c.className || c.id).join());
  q.size(390, 664);
  q.run(300);
  ok('  and to a phone again', hand(q) && q.one('.which').parent === q.one('#film') && q.one('.ball').width === 390);
}

// Scrolling: a little, a lot, not at all; the film waits out of sight and in a hidden tab.
for (const [size, ys] of [[PC, [0, 80, 200, 400, 9999]], [{ W: 390, H: 664 }, [0, 80, 200, 400, 700, 9999]], [{ W: 390, H: 844 }, [0, 80, 200, 400, 9999]]]) for (const y of ys) {
  p = start(size);
  p.run(900);
  p.scroll(y);
  let bad = 0;
  for (let i = 0; i < 180; i++) { p.run(100); bad = whole1(p, SEND) ? 0 : bad + 1; if (bad > 3) break; } ok(`${size.W}x${size.H} scrolled ${y}: always one whole step, now “${say(p)}”`, bad <= 3);
}
p = start({ W: 390, H: 664 });
p.run(9000);
ok('on a phone the film waits on its first step until it is in view', step(p) === 0 && plane(p) < 20 && p.run(1000) === 0);
film(p);
p.run(6000);
ok('then plays', step(p) === 1);
p.scroll(5000);
const kept = plane(p);
p.run(20000);
ok('out of view it stops', step(p) === 1 && Math.abs(plane(p) - kept) < 2 && p.run(1000) === 0);
film(p);
p.run(100);
ok('and picks up where it was', step(p) === 1 && Math.abs(plane(p) - kept) < 6);
p.leave(true);
p.run(300);
n1(p);
function n1(q) { const a = q.run(30000); ok('nothing runs in a hidden tab', a === 0); } p.leave(false);
p.run(200);
ok('and the time away does not count', step(p) === 1);
p.show();
p.show();
p.leave(false);
{ const a = p.run(1600); ok(`coming back twice still runs one clock (${a} frames in 1.6 s)`, a <= 101); }
p = start({ W: 390, H: 664 });
p.run(400);
p.click('.how');
ok('the yellow button on a phone goes to the film', p.asked && Math.round(p.asked.top) === 664 && p.asked.behavior === 'smooth');
film(p);
p.run(6000);
ok('  which plays from its start', step(p) === 1 && does(p) === 'pause');
p = start({ W: 390, H: 664 });
p.run(400);
stop(p, 2);
p.run(400);
ok('a step tapped from the first screen comes into view', step(p) === 2 && p.asked?.top === 664);

// Pause stops the life inside a screen too; nothing is caught half empty.
{ const greens = q => q.all('.s-code .tiles u').map(e => e.styles.opacity).join(); p = start(PC); p.run(14300 + 1750); p.click('.play'); p.run(32); const a = greens(p); p.run(3000); ok('a pause holds the code half green: ' + a, a === greens(p) && /1/.test(a) && /0/.test(a) && p.run(500) === 0); p.click('.play'); p.run(2000); ok('then it goes on', greens(p) === '1,1,1,1,1,1,1,1');
  p = start(PC);
  p.run(18900 + 300);
  p.click('.play');
  p.run(50);
  p.change(p.one('[value=travel]'));
  p.run(7000);
  ok('the other side, reached while paused, plays to its full picture', step(p) === 3 && shows(p).join() === 'landed' && does(p) === 'play');
  p = start(PC); p.run(7100 + 50); p.click('.play'); p.run(3000); ok('a pause in the middle of a change still leaves a whole screen', whole1(p, SEND) && p.one('[data-part=seal]').styles.opacity === '1'); }
{
  p = start(PC);
  p.run(300);
  p.change(p.one('[value=travel]'));
  p.run(600);
  const row = p.all('.c-row')[1];
  p.fire('focusin', { target: row });
  p.run(9000);
  ok('someone in the list by keyboard keeps it', step(p) === 0 && does(p) === 'play');
}
// The step names: whole dots, 12 px inside the window, clear of the phone.
{
  const bad = [];
  for (const lang of ['fr', 'en', 'ar']) for (const [W, H] of [[1024, 768], [1100, 700], [1200, 650], [1280, 600], [1366, 650], [1440, 900], [1920, 950]]) for (const mode of ['send', 'travel']) {
    const q = start({ W, H, lang });
    q.run(100);
    q.change(q.one(`[value=${mode}]`));
    q.run(100);
    const L = h.layout(W, H, lang === 'ar');
    q.all('.stop').forEach((e, i) => { const at = +/3d\(([-\d.]+)/.exec(e.styles.transform)[1] + +/X\(([-\d.]+)/.exec(e.children[0].styles.transform)[1], end = at + e.children[0].offsetWidth; if (at % 1 || at < 8 || end > W - 8 || (L.rtl ? at < L.phone.x + L.phone.w + 5 : end > L.phone.x - 5)) bad.push([lang, W, mode, i, at, end].join(' ')); });
  }
  ok('step names inside the window and off the phone ' + bad.slice(0, 5).join(' | '), !bad.length);
}

// The trip, the weight and the side, while a step shows.
p = start(PC);
p.run(300);
stop(p, 1);
p.run(500);
p.input('kg', 7);
p.run(17);
ok('the weight answers in the next frame, the step stays', amount(p) === eur(h.price('istanbul', 'algiers', 7).total) && step(p) === 1);
stop(p, 2);
p.run(400);
p.input('kg', 3);
p.run(17);
ok('the phone too: ' + plain(p.one('.money').innerHTML), plain(p.one('.money').innerHTML).includes(eur(h.price('istanbul', 'algiers', 3).total)) && step(p) === 2);
p.click('.swap');
p.run(400);
ok('swap: ' + plain(p.one('.s-held .what small').innerHTML), /Alger.*Istanbul/.test(plain(p.one('.s-held .what small').innerHTML)) && step(p) === 2);
p.click('.swap');
p.change(p.one('[value=travel]'));
p.run(400);
ok('the other side: no such step there, its other half: ' + say(p), step(p) === 2 && whole1(p, TRAVEL) && /Gagnez/.test(p.one('.hello h1').textContent) && p.one('.sum span').textContent === 'Ce colis vous rapporte');
stop(p, 3); p.run(400); p.change(p.one('[value=send]')); p.run(400); ok('the same step on both sides: ' + say(p), step(p) === 4 && whole1(p, SEND));
p = start(PC);
p.run(1200);
const t1 = plane(p);
p.input('kg', 5);
p.run(1500);
ok('the film waits while someone plays with the price', Math.abs(plane(p) - t1) < 3);
p.run(2500);
ok('then goes on', plane(p) > t1 + 8);
p = start(PC);
p.run(whole(SEND) + 3300);
p.change(p.one('[value=travel]'));
p.run(500);
ok('after the end, the other side starts its own film', step(p) === 0 && shows(p).join() === 'carry' && does(p) === 'pause');
{
  const total = () => plain(p.one('.total').innerHTML), want = k => eur(k.reduce((s, kg) => s + h.price('istanbul', 'algiers', kg).reward, 0));
  p.run(2600);
  ok('three parcels are picked and add up: ' + total(), total() === want([1.5, .9, 2.4]));
  const rows = p.all('.c-row');
  ok('  reached by the keyboard only while in view', rows.every(e => e.tabIndex === '0'));
  p.click(rows[3]);
  p.run(600);
  ok('  the visitor picks the fourth: ' + total(), total() === want([1.5, .9, 2.4, 3.8]) && does(p) === 'play' && step(p) === 0);
  p.run(9000);
  ok('  and the list stays', step(p) === 0);
  stop(p, 1);
  p.run(500);
  ok('  hidden again, out of the keyboard’s way', rows.every(e => e.tabIndex === '-1'));
}
{ const spoken = p.all('.scene').filter(e => !e.hidden).map(e => e.querySelector('.say').textContent).join(' ') + TRAVEL.flatMap(s => s[1].map(x => x[0])).map(s => (function read(e) { return e.classList?.contains('only-send') ? '' : e.children ? e.children.map(read).join(' ') : e.textContent; })(p.one(`.glass [data-s=${s}]`))).join(' ');
  ok('nothing there speaks to a sender', !/Vous payez|Vous montrez|Montrez|Rafik|votre colis|Terminé|Le voyageur/i.test(spoken)); ok('read in the story’s order', p.all('.scene').filter(e => !e.hidden).map(e => e.id).join() === TRAVEL.map(s => 's-' + s[0]).join()); }

// The Earth turns to the countries, a country to its cities, a city to the other end, then the whole trip.
for (const size of [PC, { W: 390, H: 664 }]) for (const calm of [false, true]) { p = start({ ...size, calm }); p.run(900); const open = size === PC ? '.trip' : '.town-from', who = `${size.W}${calm ? ' still' : ''}`;
  ok(`${who}: at rest the trip’s two names, nothing of the picker`, seen(p.one('.town-from')) && seen(p.one('.town-to')) && !p.all('.name').length && !seen(p.one('.enough')) && !seen(p.one('.pick')));
  p.click(open);
  p.run(900);
  ok('  asked, it shows the countries by name: ' + names(p).map(e => e.textContent).join(', '), names(p).length >= 12 && end(p) === 0 && seen(p.one('.enough')) && (hand(p) ? 'inert' in p.one('#stage').attrs && p.one('.picker').attrs.role === 'dialog' && p.one('.open').parent === p.one('main') : !seen(p.one('.rail')) && !seen(p.one('.town-from'))) && p.all('.lands button').filter(seen).length === 19);
  { const a = p.run(6000); ok('  and waits', a === 0 && names(p).length >= 12); }
  p.click(names(p).find(e => e.textContent === 'France'));
  p.run(900);
  ok('  a tap on France on the Earth: ' + names(p).map(e => e.textContent), names(p).length === 4 && p.one('.lands .on').textContent === 'France');
  const before = on(p);
  city(p, 'paris');
  p.run(17);
  ok('  a city answers at once: ' + plain(p.one('.cost').innerHTML), on(p) === 'paris,algiers' && before !== on(p) && plain(p.one('.cost').innerHTML) === eur(h.price('paris', 'algiers', 1.5).total));
  p.run(1300); ok('  and the Earth goes on to the other end, the countries again', end(p) === 1 && names(p).length >= 12);
  land(p, 'ca');
  p.run(1000);
  ok('  the row does the same: ' + names(p).map(e => e.textContent), names(p).length === 4);
  city(p, 'montreal');
  p.run(1500);
  ok('  then the whole trip: ' + names(p).map(e => e.textContent), names(p).map(e => e.textContent).join() === 'Paris,Montréal' && end(p) === -1 && on(p) === 'paris,montreal');
  { const a = p.run(9000); ok('  which stays, however long', seen(p.one('.enough')) && p.timers === 0 && a === 0); }
  p.click(p.one('.ends .swap'));
  p.run(400);
  ok('  swap works there too', on(p) === 'montreal,paris' && plain(p.one('.pick-from b').innerHTML) === 'Montréal');
  p.click('.enough');
  p.run(900);
  ok('  done: the page as it was, the step unmoved', !p.all('.name').length && !seen(p.one('.enough')) && step(p) === 0 && seen(p.one('.rail')) && whole1(p, SEND) && seen(p.one('.hello h1')));
  if (size !== PC) { const f = () => p.doc.constructor.focused; p.scroll(1200); p.asked = null; ok('  closed, the page is free again and the focus is back', !('inert' in p.one('#stage').attrs) && !('inert' in p.one('.foot').attrs) && f() === p.one('.town-from')); p.click('.town-to'); p.run(700); ok('  opened from the other name, it asks for that end, over the window, the page unmoved', end(p) === 1 && !p.asked && seen(p.one('.open'))); land(p, 'tr'); p.run(700); city(p, 'izmir'); p.run(1500); ok('  and one end is enough: ' + on(p), on(p) === 'montreal,izmir' && names(p).length === 2); p.click('.enough'); p.run(700); ok('  closing gives the page back where it was, and no canvas of the sheet stays', !p.asked && f() === p.one('.town-to') && p.one('.air').width === 0 && p.one('.fine').width === 0 && !seen(p.one('.open'))); p.click('.town-to'); p.run(700); p.key(p.one('.lands button'), 'Escape'); p.run(700); ok('  Escape too', !seen(p.one('.open')) && f() === p.one('.town-to')); } }
// On a phone the back button closes the sheet: it has one entry of its own in the browser's history while it is open, and none after.
{
  const PHONE = { W: 390, H: 664 }, isOpen = q => seen(q.one('.open')) && q.root.classList.contains('picking'), focus = q => q.doc.constructor.focused;
  const entries = q => q.past.list.slice(1, q.past.at + 1).map(e => e.state?.cities ? 'sheet' : 'page').join(), left = q => q.past.at === 0;
  const opened = (o = {}) => { const q = start({ ...PHONE, ...o }); q.run(300); q.scroll(700); q.click('.town-from'); q.run(700); return q; };
  const closed = (q, what) => {
    ok(`  ${what}: the page as it was, no entry left`, !isOpen(q) && entries(q) === 'page' && q.window.scrollY === 700 && !q.asked && q.past.history.scrollRestoration === 'auto' && !('inert' in q.one('#stage').attrs));
    q.go(-1);
    ok('    and the next back leaves the page', left(q));
  };

  let q = opened(); ok('phone, history: the sheet adds one entry', isOpen(q) && entries(q) === 'page,sheet');
  land(q, 'fr');
  q.run(700);
  city(q, 'paris');
  q.run(1500);
  q.click('.pick-to');
  q.run(700);
  ok('  choosing in it adds none', entries(q) === 'page,sheet');
  q.go(-1); q.run(400); ok('  back closes it and keeps the trip', on(q) === 'paris,algiers' && focus(q) === q.one('.town-from')); closed(q, 'back');
  q = opened(); q.click('.enough'); ok('  its button closes it at once', !q.root.classList.contains('picking')); q.run(400); closed(q, 'its button');
  q = opened(); q.key(q.one('.lands button'), 'Escape'); q.run(400); closed(q, 'Escape');
  q = opened();
  q.size(1366, 650);
  q.run(400);
  ok('  turned to the wide layout, it is closed', q.root.classList.contains('wide'));
  closed(q, 'a turn');

  q = opened();
  q.click('.enough');
  q.click('.town-to');
  q.run(700);
  ok('  opened again at once, before the browser went back: open, with one entry', isOpen(q) && end(q) === 1 && entries(q) === 'page,sheet');
  q.go(-1);
  q.run(400);
  closed(q, 'then back');
  q = opened(); q.click('.enough'); q.click('.town-to'); q.click('.enough'); q.run(700); closed(q, 'closed, opened and closed at once');
  q = opened(); q.past.history.go(-1); q.past.history.go(-1); q.run(400); ok('  back twice: the sheet, then the page', !isOpen(q) && left(q));
  q = opened();
  q.go(-1);
  q.run(400);
  q.go(1);
  q.run(700);
  ok('  forward opens it again', isOpen(q) && entries(q) === 'page,sheet');
  q.go(-1);
  q.run(400);
  closed(q, 'and back');

  q = opened();
  q = start({ ...PHONE, past: q.past });
  q.scroll(700);
  q.run(700);
  ok('  read again while open: open', isOpen(q) && entries(q) === 'page,sheet');
  q.go(-1);
  q.run(400);
  closed(q, 'then back');
  q = opened();
  q = start({ ...PC, past: q.past });
  q.run(700);
  ok('  read again in a wide window: no sheet and no entry', !isOpen(q) && entries(q) === 'page');
  q.go(1);
  q.run(700);
  ok('  where forward finds nothing either', entries(q) === 'page');
  q = opened();
  q.click('.enough');
  q.run(400);
  q.past.visit();
  q = opened({ lang: 'ar', past: q.past });
  q.click('.enough');
  q.run(400);
  q.past.visit();
  q = opened({ lang: 'en', past: q.past });
  q.go(-1);
  q.run(400);
  ok('  from language to language there are only pages to go back to', !isOpen(q) && entries(q) === 'page,page,page');

  q = start(PC);
  q.run(300);
  q.click('.trip');
  q.run(800);
  ok('a computer, where nothing covers the page: no entry', q.root.classList.contains('picking') && q.past.list.length === 2);
  q.click('.enough');
  q.run(800);
  q.go(-1);
  ok('  and back leaves the page', left(q));
}
// Two countries, always: the other end takes the place that was left.
p = start(PC);
p.run(800);
p.click('.trip');
land(p, 'dz');
city(p, 'oran');
p.run(700);
ok('from Algeria while the other end is Algiers: ' + on(p), on(p) === 'oran,istanbul');
land(p, 'dz');
city(p, 'algiers');
p.run(700);
ok('then to Algeria: ' + on(p), on(p) === 'istanbul,algiers');
{
  const bad = [];
  for (let i = 0, a = 7; i < 400; i++) {
    a = (a * 48271) % 2147483647;
    const c = Object.keys(h.CITIES)[a % 70];
    if (a % 3) p.click(p.one(a % 2 ? '.pick-to' : '.pick-from'));
    land(p, h.CITIES[c].land);
    city(p, c);
    p.run(a % 4 * 150, 50);
    const [x, y] = on(p).split(',');
    if (!x || !y || h.CITIES[x].land === h.CITIES[y].land) bad.push(on(p));
  }
  ok('400 cities in any order: always two countries ' + bad, !bad.length);
  p.run(1500);
  ok('  and one picture at the end', p.frames <= 1 && p.all('.name').length <= 19);
}
p = start(PC);
p.run(800);
for (const [name, close] of [['Escape', () => p.key(p.one('.lands button'), 'Escape')], ['its button', () => p.click('.enough')], ['a tap on the phone', () => p.click('#phone', 1200, 300)], ['a tap elsewhere', () => p.click('.top')]]) {
  p.click('.trip');
  p.run(800);
  const open = seen(p.one('.enough'));
  close();
  p.run(800);
  ok('  closed by ' + name, open && !seen(p.one('.enough')) && !p.all('.name').length);
}
// By keyboard, all the way.
{
  const f = () => p.doc.constructor.focused;
  p = start(PC);
  p.run(800);
  p.click('.trip', 0, 0, 0);
  ok('from the keyboard the focus goes to the country it is in', f().getAttribute('data-land') === 'tr');
  p.key(f(), 'ArrowLeft');
  p.run(700);
  ok('arrows go along the row, the Earth follows: ' + f().textContent, f().getAttribute('data-land') === 'it' && names(p).some(e => e.textContent === 'Rome'));
  p.click(f(), 0, 0, 0);
  ok('Enter goes to its cities: ' + f().textContent, h.CITIES[f().getAttribute('data-city')].land === 'it');
  p.key(f(), 'ArrowRight');
  p.run(300);
  ok('arrows choose among them, and the Earth stays: ' + on(p), on(p) === 'milan,algiers' && f().getAttribute('data-city') === 'milan' && f().attrs['aria-checked'] === 'true');
  p.click(f(), 0, 0, 0);
  p.run(700);
  ok('Enter goes on to the other end: ' + f().textContent, end(p) === 1 && f().getAttribute('data-land') === 'dz');
  p.key(f(), 'Escape');
  ok('Escape gives the focus back', f() === p.one('.trip'));
  p.run(700);
}
// Under a finger the Earth turns; a swipe at rest brings another trip.
{
  p = start({ W: 390, H: 664 });
  film(p);
  p.run(500);
  p.click('.town-from');
  p.run(800);
  const list = () => names(p).map(e => e.textContent).join();
  let l = list();
  p.drag(300, 120, '#sky');
  p.release();
  p.run(1200);
  ok('dragged, it shows the lands to the east: ' + list(), list() !== l && /Turquie/.test(list()));
  ok('  the picker stays, the trip too', seen(p.one('.enough')) && on(p) === 'istanbul,algiers');
  land(p, 'be');
  p.run(800);
  p.drag(120, 300, '#sky');
  p.release();
  p.run(1200);
  ok('  from one country, a pull shows the countries again: ' + list(), names(p).every(e => e.classList.contains('land')) && names(p).length > 3);
  { const a = p.run(3000); ok('  then rests', a === 0); } p.drag(60, 330, '#sky');
  p.release();
  p.run(1500);
  ok('  pushed on over the ocean, it goes to the next countries: ' + list(), /Canada/.test(list()) && /États-Unis/.test(list()));
  p.drag(330, 60, '#sky');
  p.release();
  p.run(1500);
  ok('  and back: ' + list(), /France/.test(list()) || /Maroc/.test(list()));
}
{
  p = start(PC);
  p.run(800);
  const t = on(p);
  p.drag(500, 300);
  p.release();
  p.run(900);
  ok('a swipe on the Earth brings another trip: ' + on(p), on(p) !== t);
}
p.run(600); ok('said to a screen reader: ' + p.one('#said').textContent, /, .*kg\. Vous payez/.test(p.one('#said').textContent));
const ALL = Object.keys(h.CITIES), LANDS = Object.keys(h.LANDS);
for (const lang of ['fr', 'en', 'ar']) {
  const bad = [];
  p = start({ lang, ...PC, calm: true });
  p.run(300);
  p.click('.trip');
  ALL.forEach((a, i) => { p.click('.pick-from'); land(p, h.CITIES[a].land); city(p, a); p.run(40); if (on(p).split(',')[0] !== a) bad.push('not chosen: ' + a); if (i % 2) p.click(p.one('.ends .swap')); if (i % 5 === 0) p.change(p.one(`[value=${i % 2 ? 'send' : 'travel'}]`)); p.run(40); const b = p.root.html().replace(/data-[tv]="[^"]*"/g, ''); if (/NaN|undefined|\{\w+\}/.test(b)) bad.push(a + ' ' + /.{30}(NaN|undefined|\{\w+\}).{20}/.exec(b)?.[0]); });
  ok(`${lang}: seventy cities chosen, no broken word or place ${bad.slice(0, 4)}`, !bad.length);
}

// Where things stand, at every size: nothing on anything else.
{ const sizes = [[320, 568], [360, 640], [375, 667], [390, 664], [390, 844], [412, 915], [430, 932], [768, 1024], [844, 390], [932, 430], [1024, 768], [1280, 600], [1280, 720], [1366, 620], [1366, 650], [1440, 900], [1536, 720], [1680, 930], [1920, 950], [2560, 1300]], bad = [], share = {};
  for (const [W, H] of sizes) for (const rtl of [false, true]) { if (!h.layout(W, H, rtl).wide) { const L = h.layout(W, H, rtl), P = L.phone, F = L.flight, no = x => bad.push(`${W}x${H} ${x}`); if (P.x < 8 || P.x + P.w > W - 8) no('app outside'); if (P.y + P.h > L.goal + H + .5) no('app not whole in the window'); if (P.y < 98 + L.name + 9) no('title on the app'); if ((P.w - 8) / 6 < 43) no('bars closer than a finger'); if (F.x0 < 20 || F.x1 > W - 20 || F.top < 8 || F.y + 40 > L.ground.h) no('flight outside'); if (L.box[3] - L.box[1] < 200) no('no room for names'); continue; } const L = h.layout(W, H, rtl), P = L.phone, R = L.rest, top = R.cy - R.r, a = h.over(L, 0), b = h.over(L, 1), say = x => bad.push(`${W}x${H}${rtl ? ' ar' : ''} ${x}`);
    if (!L.wide && P.y - 5 < a[1] + 46) say('city names on the phone');
    if (L.wide && H <= 1000 && L.H !== Math.max(H, 560) && W * .76 > H) say('not the whole window');
    if (P.x < 0 || P.x + P.w > W || P.y + P.h > L.H + 1) say('phone outside');
    if ((a[0] < b[0]) === rtl) say('line runs the wrong way');
    if (L.wide) {
      const near = rtl ? b[0] - (P.x + P.w) : P.x - b[0];
      if (near < 56) say('arrival under the phone ' + near);
      if (L.price.y + 84 + 62 * L.k > top + 8) say('price on the Earth');
      if (h.over(L, .5)[1] - 40 < L.words - 4) say('names on the sides ' + (h.over(L, .5)[1] - L.words));
    }
    else {
      if (P.h + P.y > H - 5 && L.u > .681) say('film taller than the window');
      for (let i = 0; i < 5; i++) if (Math.abs(h.over(L, (i + 1) / 5)[0] - h.over(L, i / 5)[0]) < 43) say('steps closer than a finger');
    }
    if (!rtl) { let blue = 0; for (let x = 2; x < W; x += 4) for (let y = 2, off = L.wide ? 0 : 376; y < H; y += 4) { const Y = y - off; if (Y > 0 && Y < L.H && !(x > P.x && x < P.x + P.w && Y > P.y && Y < P.y + P.h) && ((x - R.cx) ** 2 + (Y - R.cy) ** 2 < R.r ** 2 || (L.deep && Y > R.cy))) blue += 16; } share[`${W}x${H}`] = Math.round(100 * blue / W / Math.max(H, L.wide ? L.H : 0)); } }
  ok(`${sizes.length} windows, both directions: ` + (bad.slice(0, 6).join(' | ') || 'everything in its own place'), !bad.length); ok('on a computer never over a third', Object.values(share).every(v => v <= 33)); }
// Flags: every country has its own, under the headline and beside each name, and they follow the trip.
for (const W of [390, 1366]) { const q = start({ W, H: 650, calm: true }), art = e => e.querySelector('.flag')?.innerHTML; q.run(40);
  const flags = Object.fromEntries(q.all('.lands button').map(e => [e.getAttribute('data-land'), art(e)])), all = Object.values(flags), row = q.all('.flags .flag').map(e => e.innerHTML);
  ok(`${W} px: ${row.length} flags under the headline, one for each country`, all.every(Boolean) && new Set(all).size === Object.keys(h.LANDS).length && [...row].sort().join() === [...all].sort().join());
  go(q, 'lisbon', 'riyadh');
  ok('  the trip’s two flags follow it', ['.town', '.pick', '.at'].every(s => art(q.one(s + '-from')) === flags.pt && art(q.one(s + '-to')) === flags.sa));
  q.click(q.one(W === 390 ? '.town-from' : '.trip')); q.run(40);
  ok('  and each country on the Earth has its own', q.all('.names .land').length === all.length && q.all('.names .land').every(e => art(e) === flags[e.getAttribute('data-to')])); }
// Names on the turned Earth: none on another, none off it, all in reach of a finger, in every window and language.
{ const bad = []; let count = 0, near = 1e9, gaps = {};
  for (const [W, H] of [[320, 568], [390, 664], [430, 932], [768, 1024], [844, 390], [1024, 768], [1366, 650], [2560, 1300]]) for (const lang of ['fr', 'en', 'ar']) {
    const q = start({ W, H, lang, calm: true }); q.run(40); q.click(W > 700 && q.root.classList.contains('wide') ? '.trip' : '.town-from'); q.run(40);
    const L = h.layout(W, H, lang === 'ar', q.one('.lands').offsetHeight), look = (what, cam, want) => { const list = q.all('.names .name').filter(e => !e.classList.contains('out') && e.styles.opacity !== '0').map(e => { const [, x, y] = /3d\(([-\d.]+)px,([-\d.]+)px/.exec(e.styles.transform); return { n: e.textContent, x: +x + e.offsetWidth / 2, y: +y + 18, w: e.offsetWidth }; }), at = `${W}x${H} ${lang} ${what} `;
      if (list.length < want) bad.push(at + 'only ' + list.map(o => o.n)); list.forEach((o, i) => { count++; if (o.x - o.w / 2 < L.box[0] - 4 || o.x + o.w / 2 > L.box[2] + 4 || o.y + 12 > L.box[3] + 6 || o.y - 11 < h.rimAt(cam, o.x, o.w / 2 - 4)) bad.push(at + o.n + ' off the Earth ' + [o.x, o.y].map(Math.round));
        for (const r of list.slice(i + 1)) if (Math.abs(o.x - r.x) < (o.w + r.w) / 2 - 2) { const d = Math.abs(o.y - r.y); if (d < 26) bad.push(at + o.n + ' on ' + r.n + ' ' + Math.round(d)); if (d < near) near = d; } }); };
    look('countries', h.landsCam(L, L.middle), 10);
    for (const l of LANDS) { land(q, l); q.run(40); look(l, h.landCam(L, l), h.citiesOf(l).length); }
    q.click('.enough'); q.run(40); for (const [a, b] of [['istanbul', 'algiers'], ['brussels', 'antwerp'], ['geneva', 'lyon'], ['shanghai', 'losangeles'], ['hague', 'antwerp'], ['dubai', 'losangeles'], ['doha', 'sharjah'], ['vancouver', 'beijing'], ['medina', 'constantine']]) if (h.CITIES[a].land !== h.CITIES[b].land) { q.click(q.one('.town-from')); land(q, h.CITIES[a].land); city(q, a); q.run(40); land(q, h.CITIES[b].land); city(q, b); q.run(40); look(a + '-' + b, h.tripCam(L, a, b), 2); q.click('.enough'); q.run(40); } }
  ok(`${count} names on the turned Earth, none on another or off it, never closer than ${Math.round(near)} px ${bad.length ? bad.length + ': ' + bad.slice(0, 8).join(' | ') : ''}`, !bad.length); }
// Every trip: both ends in view, its line never behind the Earth.
{
  const bad = [];
  let n = 0;
  for (const [W, H] of [[360, 640], [1366, 650]]) {
    const L = h.layout(W, H, false, W > 900 ? 72 : 44);
    for (let i = 0; i < 70; i++) for (let j = i + 1; j < 70; j++) {
      const [a, b] = [ALL[i], ALL[j]].map(c => h.CITIES[c]);
      if (a.land === b.land) continue;
      n++;
      const cam = h.tripCam(L, ALL[i], ALL[j]), line = h.wayOf(cam, h.unit(a.lat, a.lon), h.unit(b.lat, b.lon)).points;
      if (line.some(p => !(p[2] > .05) || p[0] < L.box[0] || p[0] > L.box[2] || p[1] < h.rimAt(cam, p[0], 0) || p[1] > L.box[3])) bad.push(`${W} ${ALL[i]}-${ALL[j]}`);
    }
  }
  ok(`${n} trips drawn the short way round, whole and in front ${bad.length} ${bad.slice(0, 8)}`, !bad.length);
}
// The hours, against a table written by hand from what such flights and drives take, and each city's clock in January 2027.
{ const said = [['istanbul', 'algiers', 180, 250, -2, 0], ['montreal', 'algiers', 450, 540, 6, 1], ['shanghai', 'paris', 690, 870, -7, 0], ['dubai', 'london', 410, 470, -4, 0], ['newyork', 'rome', 480, 560, 6, 1], ['losangeles', 'shanghai', 760, 880, 16, 1], ['vancouver', 'beijing', 620, 710, 15, 1], ['casablanca', 'brussels', 170, 215, 1, 0], ['lisbon', 'geneva', 130, 165, 1, 0], ['tunis', 'frankfurt', 130, 165, 0, 0], ['riyadh', 'london', 385, 460, -3, 0], ['doha', 'miami', 890, 1000, -8, 0], ['paris', 'algiers', 120, 160, 0, 0], ['toronto', 'newyork', 70, 110, 0, 0], ['brussels', 'lille', 70, 130, 0, 0], ['geneva', 'lyon', 100, 150, 0, 0], ['dubai', 'doha', 330, 460, -1, 0], ['tunis', 'annaba', 200, 300, 0, 0]], bad = [];
  for (const [a, b, lo, hi, ahead, days] of said) {
    const t = h.times(a, b), d = Math.floor(t.lands / 1440);
    if (t.lasts < lo || t.lasts > hi || t.ahead !== ahead * 60 || d !== days || t.lands !== t.leaves + t.lasts + ahead * 60) bad.push(`${a}-${b} ${JSON.stringify(t)}`);
  }
  ok('hours of 18 trips against the table ' + bad.join(' | '), !bad.length);
  const odd = [];
  let n = 0;
  for (const a of ALL) for (const b of ALL) if (h.CITIES[a].land !== h.CITIES[b].land) {
    n++;
    const t = h.times(a, b), on = (t.lands + 2880) % 1440, back = h.times(b, a);
    if (t.leaves < 450 || t.leaves > 1360 || on < 400 || on > 1260 || t.lands < 0 || t.lands > 2880 || t.meet < 420 || t.road !== back.road || t.lasts !== back.lasts) odd.push(a + '-' + b);
  }
  ok(`${n} trips leave and land at hours people meet ${odd.slice(0, 5)}`, !odd.length);
  p = start(PC);
  p.run(300);
  go(p, 'montreal', 'algiers');
  stop(p, 5);
  p.run(2500);
  const t = plain(p.one('.s-given').innerHTML);
  ok('next morning, in the phone: ' + t.slice(0, 160), /17 janv\./.test(plain(p.one('.s-given .times').innerHTML)) && /remis à .* le 17 janv\./.test(t));
  p.change(p.one('[value=travel]'));
  p.run(300);
  ok('  and the money two days after that: ' + plain(p.one('.earned p').innerHTML), /19 janv\./.test(plain(p.one('.earned p').innerHTML)) && /19 janv\./.test(plain(p.one('.pays small').innerHTML)));
  go(p, 'brussels', 'lille'); p.change(p.one('[value=send]')); stop(p, 4); p.run(2500); ok('a short hop is a drive: ' + plain(p.one('.s-way .heads').innerHTML), /Sur la route/.test(plain(p.one('.s-way .heads').innerHTML)) && /En route vers Lille/.test(plain(p.one('.s-way .heads').innerHTML)) && !/vol|avion|Aéroport|décolle/.test(p.all('.glass .screen').filter(e => !/^(ask|carry)$/.test(e.getAttribute('data-s'))).map(e => plain(e.innerHTML)).join(' '))); }
// The people, for every pair of countries.
{
  const bad = [], used = new Set();
  for (const a of LANDS) for (const b of LANDS) if (a !== b) {
    const [x, y] = [h.citiesOf(a)[0], h.citiesOf(b)[0]], w = h.people(x, y), v = h.people(y, x), all = [w.by, w.from, w.to, w.older].map(o => o[0]);
    all.forEach(n => used.add(n));
    if (new Set(all).size < 4 || w.from !== v.to || w.to !== v.from || w.by !== v.by) bad.push(a + b + ' ' + all);
  }
  ok(`${used.size} names in use; four different people on every trip, each at home at one end ${bad.slice(0, 4)}`, !bad.length);
}
ok('19 countries, 3 or 4 cities each', LANDS.length === 19 && ALL.length === 70 && LANDS.every(l => [3, 4].includes(h.citiesOf(l).length)));
ok('at most a third of the ready trips touch Algeria', h.TRIPS.filter(t => [t.from, t.to].some(c => h.CITIES[c].land === 'dz')).length * 3 <= h.TRIPS.length);

// A phone turned, reduced motion, the other languages.
p = start({ W: 390, H: 844 });
film(p);
p.run(9500);
{
  const s = step(p);
  for (const [W, H, fit] of [[390, 760], [844, 390], [390, 844, 780], [390, 844]]) {
    p.size(W, H, fit);
    p.run(200);
    ok(`turned to ${W}x${fit ?? H}: still step ${step(p) + 1}`, step(p) === s && whole1(p, SEND));
  }
  ok('and playing', does(p) === 'pause');
  const a = p.run(800);
  ok(`one clock (${a} frames in 0.8 s)`, a <= 51);
}
p = start({ lang: 'en' });
p.run(300);
ok('English: ' + amount(p), /^€/.test(amount(p)) && /Send/.test(p.one('.hello h1').textContent));
ok('a language link is a plain link, no preview is left', p.all('.langs a').map(a => a.attrs.href).join() === '/fr/,/en/,/ar/' && !p.click(p.all('.langs a')[2]) && !p.one('button[data-press]'));
p = start({ ...PC, calm: true });
let n = p.run(20000);
ok(`reduced motion: ${n} drawings, then rest on the first step`, n <= 3 && step(p) === 0 && seen(p.one('.play')) && does(p) === 'next');
for (let i = 1; i < 6; i++) {
  p.click('.play');
  p.run(40);
  ok('  its button leads to ' + say(p), step(p) === i && whole1(p, SEND) && does(p) === (i < 5 ? 'next' : 'again'));
}
p.click('.play');
p.run(40);
ok('  and back to the first', step(p) === 0);
for (let i = 0; i < 6; i++) { stop(p, i); p.run(40); ok('  step ' + (i + 1) + ' at once: ' + say(p), step(p) === i && whole1(p, SEND)); } stop(p, 3);
p.run(40);
ok('  the code’s step is a finished picture', p.all('.s-code .tiles u').every(e => +e.styles.opacity === 1));
p.change(p.one('[value=travel]'));
stop(p, 0);
p.run(40);
ok('  the list too: ' + plain(p.one('.total').innerHTML), plain(p.one('.total').innerHTML) === eur([1.5, .9, 2.4].reduce((s, kg) => s + h.price('istanbul', 'algiers', kg).reward, 0)));
stop(p, 5);
p.run(40);
ok('  and the last one is paid', shows(p).join() === 'paid' && p.one('.arrival').classList.contains('on'));
p.change(p.one('[value=send]'));
p.run(40);
n = p.run(5000);
ok('  nothing running', n <= 5);

// When things fail or come late.
{
  const x = open(code, pages.fr.replace('class="glass"', 'class="gone"'), { quiet: true });
  ok('a script that fails leaves the still page, readable', x.failed.length > 0 && !x.root.classList.contains('js') && !x.root.classList.contains('up') && x.all('.scene .screen').length === 13);
}
{ const x = start(PC); ok('nothing shows before it has its place', !x.root.classList.contains('up')); x.run(40); ok('then all at once', x.root.classList.contains('up')); const e = (type, more) => ({ target: x.one('#sky'), clientX: 300, clientY: 600, pointerId: 1, type, ...more }), t = on(x); x.fire('pointerdown', e('pointerdown', { button: 2 })); x.fire('pointermove', e('pointermove', { clientX: 150 })); x.fire('pointerup', e('pointerup', { clientX: 150 })); x.run(300); ok('another button does not turn the Earth', on(x) === t);
  x.fire('pointerdown', e('pointerdown', { button: 0, pointerType: 'mouse' })); x.fire('pointermove', e('pointermove', { clientX: 250, buttons: 1, pointerType: 'mouse' })); ok('a mouse turns it', x.one('#sky').classList.contains('turning')); x.fire('pointermove', e('pointermove', { clientX: 200, buttons: 0, pointerType: 'mouse' })); ok('and lets go when its button was let go outside', !x.one('#sky').classList.contains('turning')); }

// What it costs a device: counted, never timed, so that a slow machine says the same.
{ const phone = { W: 390, H: 664, dpr: 3 }, looks6 = styles(css, 390), light = e => /transform|opacity/.test(looks6.get(e, 'will-change') ?? '');
  const spy = (p, ms, after) => {
    const seen = { frames: 0, again: [], writes: 0 };
    Node.spy = (what, el, k, v) => {
      if (what === 'read') return;
      const same = (what === 'style' ? el.styles[k] : what === 'attr' ? el.attrs[k] : what === 'class' ? el.className : null) === String(v);
      if (same) return;
      seen.writes++;
      if (what === 'style' && /^(transform|opacity)$/.test(k) && light(el)) return;
      let n = el;
      while (n && !light(n)) n = n.parent;
      seen.again.push([what, k, el.className || el.tagName, n ? n.attrs['data-part'] ?? n.className : 'the page']);
    };
    seen.frames = p.run(ms);
    Node.spy = null;
    return seen;
  };
  let p = start(phone);
  film(p);
  p.run(500);
  p.click('.play');
  p.run(1200);
  let s = spy(p, 20000);
  ok(`paused: ${s.frames} frames, ${s.writes} writes, ${p.timers} timers in 20 s`, !s.frames && !s.writes && !p.timers);
  p.click('.play');
  p.run(800);
  p.scroll(5000);
  p.run(200);
  s = spy(p, 20000);
  ok(`out of the window while playing: ${s.frames} frames, ${s.writes} writes`, !s.frames && !s.writes && !p.timers);
  p.click('.town-from');
  p.run(2500);
  s = spy(p, 20000);
  ok(`the countries shown: ${s.frames} frames, ${s.writes} writes`, !s.frames && !s.writes && !p.timers);
  p = start(phone);
  film(p);
  p.run(1500);
  s = spy(p, 2800);
  ok(`the first step standing, playing: ${s.frames} frames in 2.8 s, only the plane and its line move, and ${s.again.length} stops change color`, s.frames <= 95 && s.again.length <= 2 && s.again.every(a => a[0] === 'class' && /^stop/.test(a[2])));
  p.run(100);
  stop(p, 4);
  p.run(16);
  p.click('.play');
  p.run(900);
  s = spy(p, 3200);
  const parts = [...new Set(s.again.filter(a => !(a[0] === 'class' && /^stop/.test(a[2]))).map(a => a[3]))];
  ok(`the flight: ${s.frames} frames, what is drawn again lies in: ${parts}`, s.frames <= 201 && parts.join() === 'clock' && s.again.length < 45);
  p = start(phone);
  film(p);
  p.run(300);
  stop(p, 1);
  p.run(16);
  p.click('.play');
  p.run(2900);
  const ready = p.all('.glass .screen').find(e => e.ready);
  s = spy(p, 700);
  ok(`the change to the next step: “${ready?.shows}” was ready before, no screen is drawn at its start: ${[...new Set(s.again.map(a => a[2] + ' in ' + a[3]))].join(', ')}`, ready?.shows === 'held' && ready.on && !s.again.some(a => /screen/.test(a[3]) && a[1] !== 'zIndex' && a[1] !== 'display'));
  p = start(phone);
  film(p);
  p.run(400);
  {
    let reads = 0;
    Node.spy = what => { if (what === 'read') reads++; };
    for (let i = 0; i < 60; i++) p.scroll(370 + i);
    Node.spy = null;
    ok(`sixty scrolls measure ${reads} boxes and ask for ${p.frames} frames`, !reads && p.frames <= 1);
  }
  p = start({ ...phone, watch: false });
  p.run(300);
  film(p);
  p.run(6000);
  ok('without the browser’s own watcher the film still starts in view', step(p) === 1);
  p.scroll(5000);
  p.run(100);
  ok('  and stops out of it', p.run(3000) === 0);
  // The same moments, whatever the pace of the device.
  {
    const seen = [16, 50, 120].map(beat => { const q = start(phone); film(q); let t = 0; const at = []; while (t < 26000) { q.run(beat, beat); t += beat; if (step(q) >= at.length) at.push(t); } return at; });
    ok('steps begin at the same times at 60, 20 and 8 frames a second: ' + seen.map(a => a.join(' ')).join(' | '), seen.every(a => a.length === 6 && a.every((t, i) => Math.abs(t - seen[0][i]) < 130 * (i + 1))));
  }
  // The Earth itself: the dots it sets for one frame, and the pixels it hands over.
  // (Not in a node context, where every Math goes a long way round.)
  const m2 = { exports: {} }; new Function('module', 'window', code)(m2, undefined); const h2 = m2.exports;
  for (const [W, H, k] of [[390, 664, 1.385], [1366, 650, 1]]) { const L = h2.layout(W, H, false), land = h2.patches(Math.min(.6, Math.max(.27, 3.7 / L.rest.r * 180 / Math.PI))), f = h2.field({ createImageData: (w, n) => ({ width: w, height: n, data: new Uint8ClampedArray(w * n * 4) }) }, W, L.H, k, 2.3);
    for (const [name, make] of Object.entries({ 'the countries': i => h2.landsCam(L, L.middle + i % 60 / 3), 'near to one': i => h2.landCam(L, LANDS[i % 19]), 'a long trip': () => h2.tripCam(L, 'shanghai', 'losangeles') })) { let most = 0, least = 1e9; for (let i = 0; i < 19; i++) { const cam = make(i); h2.sow(f, cam, land, cam.fine, 0, L.H, L.shade, L.deep, null, true); most = Math.max(most, f.sown); least = Math.min(least, f.sown); } const px = f.w * f.rows / 1e6; ok(`${W}x${H}, ${name}: ${least} to ${most} dots, one hand-over of ${px.toFixed(2)} million pixels`, least > 300 && most < 12000 && px < 1); } }
}
