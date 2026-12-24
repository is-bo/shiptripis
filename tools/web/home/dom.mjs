// A small stand-in for the browser: enough of the page's tree for home.js to run as it is.
import vm from 'vm';
const VOID = new Set(['img', 'input', 'meta', 'link', 'br', 'circle', 'path', 'rect', 'polygon', 'stop']);
const esc = s => s.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;');
const unesc = s => s.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#x27;/g, "'").replace(/&amp;/g, '&');

// Widths of the page's own type, in ems, for the names on the trip's line; Arabic letters by their average.
const EM = {" ":0.266,"!":0.25,"\"":0.291,"#":0.804,"$":0.58,"%":0.786,"&":0.734,"'":0.159,"(":0.373,")":0.373,"*":0.48,"+":0.55,",":0.182,"-":0.541,".":0.198,"/":0.392,"0":0.684,"1":0.312,"2":0.576,"3":0.591,"4":0.607,"5":0.61,"6":0.628,"7":0.534,"8":0.608,"9":0.628,":":0.202,";":0.227,"<":0.55,"=":0.55,">":0.55,"?":0.524,"@":1.005,"A":0.664,"B":0.603,"C":0.717,"D":0.688,"E":0.565,"F":0.535,"G":0.758,"H":0.681,"I":0.234,"J":0.501,"K":0.584,"L":0.527,"M":0.841,"N":0.691,"O":0.774,"P":0.58,"Q":0.774,"R":0.594,"S":0.58,"T":0.561,"U":0.655,"V":0.669,"W":0.968,"X":0.603,"Y":0.58,"Z":0.541,"[":0.314,"\\":0.392,"]":0.314,"^":0.622,"_":0.66,"`":0.213,"a":0.544,"b":0.626,"c":0.572,"d":0.627,"e":0.568,"f":0.34,"g":0.558,"h":0.575,"i":0.24,"j":0.243,"k":0.504,"l":0.223,"m":0.891,"n":0.574,"o":0.593,"p":0.626,"q":0.627,"r":0.37,"s":0.502,"t":0.392,"u":0.573,"v":0.527,"w":0.763,"x":0.496,"y":0.556,"z":0.458,"{":0.427,"|":0.234,"}":0.427,"~":0.55,"é":0.568,"è":0.568,"à":0.544,"ç":0.572,"Î":0.234,"ü":0.573,"ï":0.24,"â":0.544,"ô":0.593,"É":0.565,"À":0.664,"’":0.21};
const typed = (text, size) => Math.round([...text].reduce((sum, c) => sum + (EM[c] ?? .47), 0) * size * 1.02 + 8);

// A canvas that draws nothing: the page only needs its sizes and its pixels.
function canvas() {
  const context = { createImageData: (width, height) => ({ width, height, data: new Uint8ClampedArray(width * height * 4) }) }, gradient = () => ({ addColorStop() {} });
  for (const name of ['setTransform', 'save', 'restore', 'translate', 'scale', 'rotate', 'clearRect', 'beginPath', 'moveTo', 'lineTo', 'arc', 'rect', 'fill', 'stroke', 'fillRect', 'clip', 'setLineDash', 'drawImage', 'putImageData']) context[name] = () => {};
  context.createLinearGradient = context.createRadialGradient = gradient;
  return { width: 300, height: 150, getContext: () => context };
}

class Text { constructor(t) { this.text = t; } get textContent() { return unesc(this.text); } html() { return this.text; } }
export class Node {
  static shape = 0;
  constructor(tag, attrs = {}) {
    this.tagName = tag; this.attrs = attrs; this.children = []; this.parent = null; this.on = undefined; this.fade = undefined;
    const props = {}; this.styles = props;
    this.style = new Proxy(props, { get: (o, k) => k === 'setProperty' ? (n, v) => { Node.spy?.('style', this, n, v); o[n] = String(v); } : o[k] ?? '', set: (o, k, v) => { Node.spy?.('style', this, k, v); o[k] = v; return true; } });
    const list = () => (this.attrs.class ?? '').split(/\s+/).filter(Boolean), has = c => ` ${this.attrs.class ?? ''} `.includes(` ${c} `), save = l => {
      const c = l.join(' ');
      if (c !== (this.attrs.class ?? '')) { Node.spy?.('class', this, '', c); this.attrs.class = c; }
    };
    this.classList = { contains: has, add: c => { if (!has(c)) save([...list(), c]); }, remove: c => { if (has(c)) save(list().filter(x => x !== c)); }, toggle: (c, v) => { (v ?? !has(c)) ? this.classList.add(c) : this.classList.remove(c); } };
    if (tag === 'canvas') {
      const c = canvas();
      this.getContext = c.getContext;
      Object.defineProperty(this, 'width', { set: v => { c.width = v; }, get: () => c.width });
      Object.defineProperty(this, 'height', { set: v => { c.height = v; }, get: () => c.height });
    }
  }
  get className() { return this.attrs.class ?? ''; } set className(v) { Node.spy?.('class', this, '', v); this.attrs.class = v; }
  get id() { return this.attrs.id; } get name() { return this.attrs.name; } get lang() { return this.attrs.lang; } set lang(v) { this.attrs.lang = v; }
  get dir() { return this.attrs.dir; } set dir(v) { this.attrs.dir = v; } get tabIndex() { return this.attrs.tabindex; } set tabIndex(v) { this.attrs.tabindex = String(v); }
  get value() { return this.attrs.value; } set value(v) { this.attrs.value = v; } get checked() { return 'checked' in this.attrs; } set checked(v) { if (v) this.attrs.checked = ''; else delete this.attrs.checked; }
  getAttribute(k) { return this.attrs[k] ?? null; } setAttribute(k, v) { Node.spy?.('attr', this, k, v); this.attrs[k] = String(v); } hasAttribute(k) { return k in this.attrs; }
  removeChild(n) { Node.shape++; this.children = this.children.filter(c => c !== n); n.parent = null; return n; }
  appendChild(n) {
    Node.shape++;
    if (n.parent) n.parent.children = n.parent.children.filter(c => c !== n);
    n.parent = this;
    this.children.push(n);
    return n;
  }
  get innerHTML() { return this.children.map(c => c.html()).join(''); } set innerHTML(h) { Node.spy?.('html', this, '', h); Node.shape++; this.children = []; parse(h, this); }
  get textContent() { return this.children.map(c => c.textContent).join(''); } set textContent(t) { Node.spy?.('html', this, '', esc(t)); Node.shape++; this.children = [new Text(esc(t))]; }
  html() {
    const css = Object.entries(this.styles).map(([k, v]) => `${k.replace(/[A-Z]/g, c => '-' + c.toLowerCase())}:${v}`).join(';'), a = { ...this.attrs };
    if (css) a.style = css;
    const open = '<' + this.tagName + Object.entries(a).map(([k, v]) => v === '' ? ' ' + k : ` ${k}="${esc(v)}"`).join('') + '>';
    return VOID.has(this.tagName) && !this.children.length ? open.replace(/>$/, this.tagName.match(/^(img|input|br|meta|link)$/) ? '>' : '/>') : open + this.innerHTML + `</${this.tagName}>`;
  }
  walk() { // every element inside, kept until the tree changes
    if (this.all?.of === Node.shape) return this.all;
    const found = [], add = n => { for (const c of n.children) if (c.attrs) { found.push(c); add(c); } };
    add(this); found.of = Node.shape;
    return this.all = found;
  }
  matches(selector) { return made(selector).some(s => fits(this, s)); }
  closest(selector) { for (let n = this; n; n = n.parent) if (n.matches(selector)) return n; return null; }
  querySelectorAll(selector) { const list = made(selector); return this.walk().filter(n => list.some(s => fits(n, s))); }
  querySelector(selector) { for (const n of this.walk()) if (n.matches(selector)) return n; return null; }
  contains(n) { for (; n; n = n.parent) if (n === this) return true; return false; }
  get hidden() { return 'hidden' in this.attrs; } set hidden(v) { if (v) this.attrs.hidden = ''; else delete this.attrs.hidden; }
  addEventListener(t, f) { ((this.heard ??= {})[t] ??= []).push(f); }
  focus() { Node.focused = this; }
  animate(frames, o) { return this.plays = { frames, o, at: Node.now(), cancel: () => { this.plays = null; } }; }
  insertBefore(n, before) {
    Node.shape++;
    if (n.parent) n.parent.children = n.parent.children.filter(c => c !== n);
    n.parent = this;
    const i = before ? this.children.indexOf(before) : -1;
    if (i < 0) this.children.push(n);
    else this.children.splice(i, 0, n);
    return n;
  }
  get parentNode() { return this.parent; } get firstChild() { return this.children[0] ?? null; } get nextSibling() { const l = this.parent.children; return l[l.indexOf(this) + 1] ?? null; }
  // Sizes stand in for the browser's own: near enough to place things, not to judge them.
  get offsetWidth() { Node.spy?.('read', this, 'offsetWidth'); if (this.tagName === 'b' && this.parent?.classList.contains('stop')) return typed(this.textContent, 15 * Math.max(1, (parseFloat(this.closest('html').styles['--k']) || 1) * .9 + .1));
    const c = this.classList, text = this.textContent;
    if (c.contains('town')) return typed(this.querySelector('span').textContent, 15.5) + 31 + 27; // 27: the flag before the name
    if (c.contains('name')) return typed(text, c.contains('land') ? 15.5 : this.tagName === 'button' ? 17 : 16) + (c.contains('on') ? 20 : c.contains('land') ? 6 + 27 : 6);
    if ('data-land' in this.attrs) return typed(text, this.closest('html').classList.contains('rows') ? 15 : 15.5) + (this.closest('html').classList.contains('rows') ? 12 : 16) + 27;
    return text.length * 8 + 10; }
  get offsetHeight() {
    Node.spy?.('read', this, 'offsetHeight');
    if (this.classList.contains('fit')) return Node.size.fit;
    if (this.classList.contains('earth')) return Node.earth ?? Math.round(Node.size.fit < 500 ? 215 : Node.size.fit - Math.min(116, Math.max(74, Node.size.fit * .135)) - Math.min(62, Math.max(33, Node.size.W * .112)) * 2.1 - 37 - 14 - 43 - Math.min(32, Math.max(16, Node.size.fit * .036)) - 56); // what the words leave
    if (!this.classList.contains('lands')) return 32;
    const root = this.closest('html'); if (!root.classList.contains('rows')) return 44; // one row to push along, or as many as it takes
    const room = parseFloat(root.styles['--room']) + 20; let rows = 1, x = 0;
    for (const b of this.children) if (b.tagName) { if (x + b.offsetWidth > room) { rows++; x = 0; } x += b.offsetWidth; }
    return rows * 36;
  }
  get offsetLeft() { let x = 0; for (const b of this.parent.children) { if (b === this) break; if (b.tagName) x += b.offsetWidth; } return x; }
  // A city's name on a phone, in the type home.css gives it or a smaller one, and the room beside its label and the swap button.
  get fontSize() { return parseFloat(this.styles.fontSize) || Math.min(36, Math.max(26, Node.size.W * .082)); }
  get scrollWidth() { return typed(this.textContent, this.fontSize) - 8; }
  get clientWidth() {
    const root = this.closest('html');
    if (this.parent?.classList.contains('town')) return Node.size.W - 183 - 43;
    return this.classList.contains('lands') && root.classList.contains('wide') ? parseFloat(root.styles['--room']) + 16 : Node.size.W;
  }
  scrollTo(o) { this.scrollLeft = Math.max(0, o.left); }
  removeAttribute(k) { if (k in this.attrs) Node.spy?.('attr', this, k); delete this.attrs[k]; }
  get filmTop() { const { W } = Node.size; return this.closest('html').classList.contains('wide') ? 0 : Math.max(500, Node.size.fit); }
  getBoundingClientRect() {
    Node.spy?.('read', this, 'rect');
    if (this.attrs.id === 'film') return { left: 0, top: this.filmTop - Node.scrollY, width: Node.size.W };
    if (this.attrs.id === 'phone') {
      const m = /translate3d\(([-\d.]+)px,([-\d.]+)px/.exec(this.styles.transform ?? '');
      return { left: +(m?.[1] ?? 0), top: 0, width: 300 };
    }
    return { left: 0, top: 0, width: 0 };
  }
}
const known = new Map();
function made(selector) { // a selector, taken apart once
  if (!known.has(selector)) known.set(selector, selector.split(',').map(one => one.trim().split(/\s+/).map(part => (part.match(/^[\w-]+|[.#][\w-]+|\[[^\]]+\]/g) ?? []).map(p =>
    p[0] === '.' ? ['class', p.slice(1)] : p[0] === '#' ? ['id', p.slice(1)] : p[0] === '[' ? p.slice(1, -1).split('=') : [null, p]))));
  return known.get(selector);
}
function fits(n, parts) {
  let i = parts.length - 1;
  if (!simple(n, parts[i])) return false;
  for (let up = n.parent; i > 0; up = up.parent) { if (!up) return false; if (simple(up, parts[i - 1])) i--; }
  return true;
}
function simple(n, tests) {
  for (const [k, v] of tests) {
    if (k === null) { if (n.tagName !== v) return false; } else if (k === 'class') { const c = n.attrs.class; if (!c || !(' ' + c + ' ').includes(' ' + v + ' ')) return false; }
    else if (v === undefined ? !(k in n.attrs) : n.attrs[k] !== v) return false;
  }
  return true;
}
export function parse(text, into) {
  const stack = [into];
  for (const [, comment, close, open, attrs, self, words] of text.matchAll(/(<!--[\s\S]*?-->|<!doctype[^>]*>)|<\/([\w-]+)>|<([\w-]+)((?:\s+[^\s=>/]+(?:="[^"]*")?)*)\s*(\/?)>|([^<]+)/g)) {
    const top = stack.at(-1);
    if (comment) continue;
    if (words !== undefined) top.children.push(new Text(words));
    else if (close) { if (top.tagName !== close) throw new Error(`</${close}> closes <${top.tagName}>`); stack.pop(); }
    else {
      const n = new Node(open, Object.fromEntries([...attrs.matchAll(/([^\s=]+)(?:="([^"]*)")?/g)].map(m => [m[1], unesc(m[2] ?? '')])));
      n.parent = top; top.children.push(n);
      if ('style' in n.attrs) throw new Error('an inline style, which the site\'s policy refuses: ' + attrs);
      if (!self && !VOID.has(open)) stack.push(n); else if (!self && /^(circle|path|rect)$/.test(open)) stack.push(n);
    }
  }
  if (stack.length !== 1) throw new Error('left open: ' + stack.at(-1).tagName);
}

/** The browser's history: this page's own entries after the one it came from. Going back takes effect a moment later. */
export function visits() {
  const list = [{ from: true }, { state: null, restores: 'auto', y: 0 }], due = [];
  let at = 1;
  const past = { list, get at() { return at; }, page: null,
    visit() { at += 1; list.splice(at, Infinity, { state: null, restores: 'auto', y: 0 }); }, // a link to another page
    settle() {
      for (const by of due.splice(0)) {
        const to = at + by;
        if (to < 0 || to >= list.length) continue;
        list[at].y = past.page.y;
        at = to;
        if (list[at].from) continue; // the visitor has left
        if (list[at].restores === 'auto') past.page.scroll(list[at].y);
        past.page.told();
      }
    },
    history: {
      get state() { return list[at].state; }, get length() { return list.length; },
      get scrollRestoration() { return list[at].restores; }, set scrollRestoration(v) { list[at].restores = v; },
      pushState(state) {
        list[at].y = past.page.y;
        list.splice(at + 1, Infinity, { state: structuredClone(state), restores: list[at].restores, y: past.page.y });
        at += 1;
      },
      go(n) { due.push(n); }, back() { due.push(-1); },
    } };
  return past;
}

/** The page, running. Time only passes when asked to. */
export function open(code, htmlText, { W = 390, H = 844, fit = H, past = visits(), calm = false, scrollY = 0, quiet = false, dpr = 1, watch = true, idle = false } = {}) {
  const failed = [];
  Node.size = { W, H, fit }; Node.focused = null; Node.scrollY = scrollY;
  const doc = new Node('#document'); parse(htmlText, doc);
  const root = doc.querySelector('html'), on = { doc: {}, win: {} }, frames = [], timers = [];
  let now = 1000, serial = 1; Node.now = () => now;
  const listen = m => (t, f) => (m[t] ??= []).push(f);
  const document = { readyState: 'loading', documentElement: root, hidden: false, addEventListener: listen(on.doc), createElement: t => new Node(t),
    querySelector: s => doc.querySelector(s), querySelectorAll: s => doc.querySelectorAll(s), getElementById: id => doc.querySelector('#' + id) };
  const window = { console: { error: e => { failed.push(e); if (!quiet) console.error(e); } }, innerWidth: W, innerHeight: fit, scrollY, devicePixelRatio: dpr, performance: { now: () => now }, addEventListener: listen(on.win), get innerHeightNow() { return Node.size.fit; }, matchMedia: () => ({ matches: calm }), getComputedStyle: el => ({ fontSize: el.fontSize + 'px' }),
    requestAnimationFrame: f => { frames.push(f); return serial++; }, cancelAnimationFrame() { frames.length = 0; },
    setTimeout: (f, d = 0) => { timers.push({ id: serial, f, at: now + d }); return serial++; }, clearTimeout: id => { const i = timers.findIndex(t => t.id === id); if (i >= 0) timers.splice(i, 1); },
    scrollTo: o => { p.asked = o; if (o.behavior === 'instant') p.scroll(o.top); } };
  // Tells when a box in the film comes into the window or leaves it, only when that changes, as a browser does.
  const spare = []; if (idle) window.requestIdleCallback = f => { spare.push(f); };
  const watchers = []; let filmBox = null;
  if (watch) window.IntersectionObserver = class {
    constructor(f, { threshold = 0 } = {}) { this.f = f; this.at = threshold; this.boxes = new Map(); watchers.push(this); }
    observe(e) { this.boxes.set(e, null); this.look(); } disconnect() { this.boxes.clear(); watchers.splice(watchers.indexOf(this), 1); }
    look() {
      for (const [e, was] of this.boxes) {
        const h = parseFloat(e.styles.height), top = (filmBox?.parent ? filmBox : (filmBox = root.querySelector('#film'))).filmTop - Node.scrollY + parseFloat(e.styles.top), shown = Math.max(0, Math.min(window.innerHeight, top + h) - Math.max(0, top)), on = shown / h >= this.at;
        if (on !== was) {
          this.boxes.set(e, on);
          this.f([{ target: e, isIntersecting: on, intersectionRatio: shown / h, intersectionRect: { height: shown }, boundingClientRect: { height: h } }]);
        }
      }
    }
  };
  const context = { window, document, history: past.history, performance: window.performance, Path2D: class {}, atob, Math, String, Number, Array, Float32Array, Int16Array, Uint8Array, Uint8ClampedArray, Uint32Array, Infinity, JSON, Object, Date };
  vm.createContext(context);
  // In a node context every look at a global goes a long way round, unlike in a browser: these are handed over.
  vm.runInContext(`(function (Math, String, Number, Array, Float32Array, Uint8Array, Uint32Array, Infinity, window, document) {${code}\n})(Math, String, Number, Array, Float32Array, Uint8Array, Uint32Array, Infinity, window, document)`, context);
  const fire = (m, type, event = {}) => (m[type] ?? []).forEach(f => f(event));
  const p = {
    doc, root, past, failed, window, document, asked: null, idled: 0, get now() { return now; }, get frames() { return frames.length; }, get timers() { return timers.length; },
    one: s => doc.querySelector(s), all: s => doc.querySelectorAll(s),
    /** Let [ms] pass, a frame every 16. */
    run(ms, beat = 16) {
      const end = now + ms;
      let n = 0;
      while (now < end) {
        now = Math.min(end, now + beat);
        past.settle();
        const t0 = p.beat ? performance.now() : 0;
        let k = 0;
        for (const t of timers.filter(t => t.at <= now)) { timers.splice(timers.indexOf(t), 1); t.f(); k++; } const list = frames.splice(0);
        n += list.length;
        list.forEach(f => f(now));
        p.beat?.(performance.now() - t0, list.length, k);
        for (const f of spare.splice(0)) {
          const t1 = performance.now();
          f({ timeRemaining: () => 10 - performance.now() + t1 });
          p.idled += performance.now() - t1;
        }
      }
      return n;
    },
    scroll(y) { window.scrollY = Node.scrollY = y; fire(on.win, 'scroll'); watchers.forEach(w => w.look()); },
    size(W2, H2, fit2 = H2) {
      Node.size = { W: W2, H: H2, fit: fit2 };
      window.innerHeight = fit2;
      fire(on.win, 'resize');
      watchers.forEach(w => w.look());
    },
    click(target, x = 0, y = 0, detail = 1) {
      const el = typeof target === 'string' ? doc.querySelector(target) : target;
      let stopped = false;
      fire(on.doc, 'pointerdown', { target: el, clientX: x, clientY: y, pointerId: 1 });
      fire(on.doc, 'pointerup', { target: el, clientX: x, clientY: y, pointerId: 1, type: 'pointerup' });
      fire(on.doc, 'click', { target: el, clientX: x, clientY: y, detail, preventDefault() { stopped = true; } });
      return stopped;
    },
    drag(x0, x1, part = '#sky', y = 400, steps = 6, ms = 16) {
      const el = doc.querySelector(part), e = (x, type) => ({ target: el, clientX: x, clientY: y, pointerId: 1, isPrimary: true, type });
      fire(on.doc, 'pointerdown', e(x0, 'pointerdown'));
      for (let i = 1; i <= steps; i++) { fire(on.doc, 'pointermove', e(x0 + (x1 - x0) * i / steps, 'pointermove')); p.run(ms); } p.release = (type = 'pointerup') => fire(on.doc, type, e(x1, type));
      return p;
    },
    fire: (type, event) => fire(on.doc, type, event),
    input(id, value) { const el = doc.querySelector('#' + id); el.value = String(value); fire(on.doc, 'input', { target: el }); },
    change(el) { fire(on.doc, 'change', { target: el }); },
    key(el, key) { fire(on.doc, 'keydown', { target: el, key, preventDefault() {} }); },
    get watchers() { return watchers.length; },
    leave(hidden) { document.hidden = hidden; fire(on.doc, 'visibilitychange'); },
    show() { fire(on.win, 'pageshow', { persisted: true }); },
    /** The browser's own buttons; [n] steps back or on. */
    go(n) { past.history.go(n); p.run(20); },
  };
  past.page = { get y() { return Node.scrollY; }, scroll: y => p.scroll(y), told: () => fire(on.win, 'popstate') };
  document.readyState = 'complete';
  fire(on.doc, 'DOMContentLoaded');
  return p;
}
