// What a browser would paint: the few properties that decide it (display, visibility, opacity), worked
// out from the page's own style sheet with the cascade and with inheritance. A child that says
// "visible" is painted although its parent is hidden, exactly as in a browser.
const WATCH = ['display', 'visibility', 'opacity', 'overflow', 'position', 'isolation', 'z-index', 'will-change'];

function blocks(css) { // [head, body] pairs of one level
  const out = []; let at = 0;
  while (at < css.length) {
    const open = css.indexOf('{', at), semi = css.indexOf(';', at);
    if (open < 0) break;
    if (semi >= 0 && semi < open) { at = semi + 1; continue; }
    let depth = 1, end = open + 1;
    while (depth) { const c = css[end++]; if (c === '{') depth++; else if (c === '}') depth--; }
    out.push([css.slice(at, open).trim(), css.slice(open + 1, end - 1)]); at = end;
  }
  return out;
}
function split(text, by) { // at the top level only
  const out = ['']; let depth = 0;
  for (const c of text) {
    if (c === '(' || c === '[') depth++;
    if (c === ')' || c === ']') depth--;
    if (!depth && c === by) out.push('');
    else out[out.length - 1] += c;
  }
  return out.map(s => s.trim()).filter(Boolean);
}
function compound(text) { // tests on one element
  const tests = []; let weight = 0, rest = text, m;
  while (rest) {
    if ((m = /^\*/.exec(rest))) { /* anything */ }
    else if ((m = /^[a-z][\w-]*/i.exec(rest))) { const t = m[0]; tests.push(e => e.tagName === t); weight += 1; }
    else if ((m = /^#([\w-]+)/.exec(rest))) { const t = m[1]; tests.push(e => e.attrs.id === t); weight += 10000; }
    else if ((m = /^\.([\w-]+)/.exec(rest))) { const t = m[1]; tests.push(e => e.classList.contains(t)); weight += 100; }
    else if ((m = /^\[([\w-]+)(?:([~^$*]?=)"?([^\]"]*)"?)?\]/.exec(rest))) {
      const [, k, op, v] = m;
      tests.push(e => k in e.attrs && (!op || (op === '=' ? e.attrs[k] === v : (e.attrs[k] ?? '').includes(v))));
      weight += 100;
    }
    else if ((m = /^::[\w-]+/.exec(rest))) return null;
    else if ((m = /^:(is|not|where)\(/.exec(rest))) {
      let depth = 1, i = m[0].length; while (depth) { const c = rest[i++]; if (c === '(') depth++; if (c === ')') depth--; }
      const list = split(rest.slice(m[0].length, i - 1), ',').map(selector).filter(Boolean), kind = m[1];
      tests.push(e => list.some(s => s.fits(e)) === (kind !== 'not'));
      if (kind !== 'where') weight += Math.max(0, ...list.map(s => s.weight));
      m = [rest.slice(0, i)];
    } else if ((m = /^:root/.exec(rest))) { tests.push(e => e.tagName === 'html'); weight += 100; }
    else if ((m = /^:checked/.exec(rest))) { tests.push(e => 'checked' in e.attrs); weight += 100; }
    else if ((m = /^:empty/.exec(rest))) { tests.push(e => !e.children.length); weight += 100; }
    else if ((m = /^:first-child|^:last-child/.exec(rest))) {
      const last = m[0].includes('last');
      tests.push(e => { const l = (e.parent?.children ?? []).filter(c => c.tagName); return l[last ? l.length - 1 : 0] === e; });
      weight += 100;
    }
    else if ((m = /^:[\w-]+(\([^)]*\))?/.exec(rest))) { tests.push(() => false); weight += 100; } // hover, focus: nobody there
    else throw new Error('selector? ' + text);
    rest = rest.slice(m[0].length);
  }
  return { weight, fits: e => tests.every(t => t(e)) };
}
function selector(text) {
  const parts = text.replace(/\s*([>+~])\s*(?![^\[]*\])/g, ' $1 ').trim().split(/\s+(?![^(]*\))/), chain = [];
  for (const p of parts) if (/^[>+~]$/.test(p)) chain.push(p); else { const c = compound(p); if (!c) return null; chain.push(c); }
  const back = (e, i) => {
    if (!chain[i].fits(e)) return false;
    if (!i) return true;
    const how = typeof chain[i - 1] === 'string' ? chain[i - 1] : ' ', next = how === ' ' ? i - 1 : i - 2;
    if (how === '>') return !!e.parent?.attrs && back(e.parent, next);
    if (how === '+') { const l = (e.parent?.children ?? []).filter(c => c.tagName), n = l.indexOf(e); return n > 0 && back(l[n - 1], next); }
    for (let n = e.parent; n?.attrs; n = n.parent) if (back(n, next)) return true;
    return false;
  };
  return { weight: chain.reduce((s, c) => s + (c.weight ?? 0), 0), fits: e => back(e, chain.length - 1) };
}
function media(head, W, calm) {
  return split(head.replace(/^@media/, ''), ',').some(q => q.split(/\band\b/).every(t => { const m = /(min|max)-width:\s*([\d.]+)px/.exec(t); return m ? (m[1] === 'min' ? W >= +m[2] : W <= +m[2]) : /reduced-motion:\s*reduce/.test(t) ? calm : /reduced-motion/.test(t) ? !calm : /screen|all/.test(t); }));
}

/** styles(css, W, calm)(element) -> { display, visibility, opacity, ... } as set on it, or undefined. */
export function styles(css, W, calm = false) {
  const rules = []; let order = 0;
  const take = list => { for (const [head, body] of list) {
    if (head.startsWith('@media')) { if (media(head, W, calm)) take(blocks(body)); continue; }
    if (head.startsWith('@')) continue;
    const set = split(body, ';').map(d => /^([\w-]+)\s*:\s*(.*)$/s.exec(d)).filter(d => d && WATCH.includes(d[1]));
    if (!set.length) continue;
    for (const s of split(head, ',')) {
      const made = selector(s);
      if (made) for (const [, k, v] of set) rules.push({ k, v: v.replace(/\s*!important/, ''), hard: /!important/.test(v), made, order: order++ });
    }
  } };
  take(blocks(css.replace(/\/\*[\s\S]*?\*\//g, '')));
  rules.sort((a, b) => a.hard - b.hard || a.made.weight - b.made.weight || a.order - b.order);
  const by = {}; for (const r of rules) (by[r.k] ??= []).unshift(r); // the strongest first
  const get = (e, k) => {
    const own = e.styles[k], set = own !== undefined && own !== '';
    for (const r of by[k] ?? []) { if (set && !r.hard) break; if (r.made.fits(e)) return r.v; }
    return set ? own : undefined;
  };
  const gone = e => get(e, 'display') === 'none' || ('hidden' in e.attrs && get(e, 'display') === undefined);
  const visible = e => {
    for (let n = e; n?.attrs; n = n.parent) { const v = get(n, 'visibility'); if (v && v !== 'inherit') return v === 'visible'; } return true;
  };
  const there = e => {
    for (let n = e; n?.attrs; n = n.parent) if (gone(n) || parseFloat(get(n, 'opacity') ?? '1') <= .004) return false;
    return true;
  };
  return { get, gone, visible, painted: e => visible(e) && there(e) };
}

/** Every element under [root] that a browser would paint, found from the top down. */
export function* seenUnder(look, root, up = true) {
  if (look.gone(root) || parseFloat(look.get(root, 'opacity') ?? '1') <= .004) return;
  const v = look.get(root, 'visibility'), on = v && v !== 'inherit' ? v === 'visible' : up;
  if (on) yield root;
  for (const c of root.children) if (c.tagName) yield* seenUnder(look, c, on);
}
