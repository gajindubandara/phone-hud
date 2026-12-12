// HUD screen editor (ARCHITECTURE §3). Plain JavaScript + GridStack. All text from the layout is put in the page
// with textContent, never as HTML (SECURITY §6). Changes need the page's token (SECURITY §5).
'use strict';

const TOKEN = document.querySelector('meta[name="hud-token"]').content;
// Changing the phone's screens (widgets, screens, import) is switched off for now: the phone shows the built-in
// screens and this page is set-up and settings only (the user, 2026-12-11; ROADMAP backlog "Layout editing").
// Set to true to bring the layout editor back; its code below is unchanged.
const LAYOUT_EDITING = false;
const GRID = { portrait: { cols: 4, rows: 8 }, landscape: { cols: 8, rows: 4 } };
/** Each widget's colour, as on the phone (one colour per kind of data). */
const TYPE_COLOR = {
  clock: '#ffffff', 'machine-switcher': '#34d399', weather: '#fcd34d', music: '#c084fc', 'process-list': '#38bdf8',
  cpu: '#38bdf8', memory: '#34d399', gpu: '#818cf8', temperatures: '#fcd34d', disks: '#c084fc', network: '#22d3ee',
  battery: '#34d399',
};
/** The phone's top bar: 30 + 12 px of a 360 × 720 screen (ui/screen_view.dart). */
const TOP_BAR = 42 / 360;
const MAX_UNDO = 40;
const MANY_WIDGETS = 12;

const S = {
  info: null,          // this computer {id, name}
  reg: null,           // widgets.json
  byType: {},
  doc: null,           // the working copy of the layout
  base: null,          // the layout as last loaded or saved
  editing: 'shared',   // 'shared' or a machine id
  screenId: null,
  orientation: 'portrait',
  selected: null,      // widget id
  undo: [],
  phone: null,         // {width, height} of the last phone
  grid: null,
  dragSnapshot: null,
};

// --- small helpers -----------------------------------------------------------------------------------------------

function h(tag, props, ...children) {
  const el = document.createElement(tag);
  for (const [k, v] of Object.entries(props || {})) {
    if (v === undefined || v === null || v === false) continue;
    if (k === 'class') el.className = v;
    else if (k === 'text') el.textContent = v;
    else if (k.startsWith('on')) el.addEventListener(k.slice(2), v);
    else if (k in el && typeof v !== 'string') el[k] = v;
    else el.setAttribute(k, v === true ? '' : v);
  }
  for (const c of children.flat()) if (c !== null && c !== undefined && c !== false) el.append(c);
  return el;
}
const $ = (id) => document.getElementById(id);
/** replaceChildren without the null/false placeholders (the DOM would print them as text). */
function fill(el, ...children) { el.replaceChildren(...children.flat().filter((c) => c !== null && c !== undefined && c !== false)); }
const clone = (x) => JSON.parse(JSON.stringify(x));
const rid = (prefix) => `${prefix}-${Math.random().toString(16).slice(2, 8)}`;

async function api(method, path, body) {
  const opt = { method, headers: {} };
  if (method !== 'GET') opt.headers['X-HUD-Editor'] = TOKEN;
  if (body !== undefined) {
    opt.headers['Content-Type'] = 'application/json';
    opt.body = typeof body === 'string' ? body : JSON.stringify(body);
  }
  const r = await fetch(path, opt);
  let data = null;
  try { data = await r.json(); } catch { /* empty */ }
  return { ok: r.ok, status: r.status, data };
}

function msg(text, error = false) {
  const m = $('msg');
  m.textContent = text;
  m.className = error ? 'error' : '';
}

function sizeClass(w, h) {
  const a = w * h;
  return a <= 1 ? 'XS' : a === 2 ? 'S' : a <= 4 ? 'M' : a <= 8 ? 'L' : 'XL';
}

// --- the document ------------------------------------------------------------------------------------------------

function sectionOf(editing = S.editing) {
  return editing === 'shared' ? S.doc.shared : S.doc.machines[editing];
}
function screensOf(editing = S.editing) { return sectionOf(editing).screens; }
function realScreens(editing = S.editing) { return screensOf(editing).filter((s) => s.kind !== 'machineSlot'); }
function screen() { return realScreens().find((s) => s.id === S.screenId) || null; }
function widget(id = S.selected) { return screen()?.widgets.find((w) => w.id === id) || null; }
function machineName(id) { return S.doc.machines[id]?.name || id; }
function dirty() { return JSON.stringify(S.doc) !== JSON.stringify(S.base); }

/** Every change goes through here: one undo step, then redraw. */
function change(fn, { redraw = true } = {}) {
  S.undo.push(JSON.stringify(S.doc));
  if (S.undo.length > MAX_UNDO) S.undo.shift();
  fn();
  if (!LAYOUT_EDITING) { autoSave(); return; }
  if (redraw) render(); else renderStatus();
}

// Settings only: each change is saved by itself (no Save button), a moment after the last one.
let autoSaveTimer = null;
function autoSave() {
  clearTimeout(autoSaveTimer);
  autoSaveTimer = setTimeout(save, 500);
}

function allIds() {
  const ids = new Set();
  for (const s of S.doc.shared.screens) ids.add(s.id);
  for (const m of Object.values(S.doc.machines)) for (const s of m.screens) ids.add(s.id);
  return ids;
}

function newScreenId() {
  const ids = allIds();
  let id;
  do id = rid('s'); while (ids.has(id));
  return id;
}

function newWidgetId(type, scr) {
  const ids = new Set(scr.widgets.map((w) => w.id));
  let id;
  do id = rid(type); while (ids.has(id));
  return id;
}

function defaults(type) {
  const out = {};
  for (const s of S.byType[type]?.settings || []) out[s.key] = clone(s.default);
  return out;
}

/** The first free spot for a w×h widget on a cols×rows grid, scanning rows then columns. */
function firstFree(placements, o, w, h) {
  const { cols, rows } = GRID[o];
  if (w > cols || h > rows) return null;
  const taken = new Set();
  for (const p of placements) for (let x = p.x; x < p.x + p.w; x++) for (let y = p.y; y < p.y + p.h; y++) taken.add(`${x},${y}`);
  for (let y = 0; y + h <= rows; y++) {
    for (let x = 0; x + w <= cols; x++) {
      let ok = true;
      for (let xx = x; xx < x + w && ok; xx++) for (let yy = y; yy < y + h && ok; yy++) if (taken.has(`${xx},${yy}`)) ok = false;
      if (ok) return { x, y, w, h };
    }
  }
  return null;
}

/** A place for a widget of [type] in orientation o: its default size (fitted to the grid), else its minimum. */
function placeFor(scr, type, o, prefer, skipId) {
  const spec = S.byType[type];
  const { cols, rows } = GRID[o];
  const others = scr.widgets.filter((w) => w.id !== skipId && w[o]).map((w) => w[o]);
  const sizes = [];
  const fit = (w, h) => ({ w: Math.max(spec.minSize.w, Math.min(w, cols, spec.maxSize.w)), h: Math.max(spec.minSize.h, Math.min(h, rows, spec.maxSize.h)) });
  if (prefer) sizes.push(fit(prefer.w, prefer.h));
  sizes.push(fit(spec.defaultSize.w, spec.defaultSize.h), fit(spec.minSize.w, spec.minSize.h));
  for (const s of sizes) {
    const p = firstFree(others, o, s.w, s.h);
    if (p) return p;
  }
  return null;
}

// --- loading and saving ------------------------------------------------------------------------------------------

/** "1.2.3" > "1.2.0"? Missing parts count as 0. */
function newer(a, b) {
  const pa = String(a).split('.').map(Number), pb = String(b).split('.').map(Number);
  for (let i = 0; i < 3; i++) {
    const x = pa[i] || 0, y = pb[i] || 0;
    if (x !== y) return x > y;
  }
  return false;
}

function showVersions() {
  const v = S.info.version, app = S.phone?.appVersion;
  const old = app && newer(app, v);
  $('who').textContent = `${S.info.name} · HUD ${v}` + (old ? ` · the phone app (${app}) is newer: install the new HUD here` : '');
  $('who').classList.toggle('warn', !!old);
}

async function load() {
  const [info, reg, layout, phone] = await Promise.all([
    api('GET', '/api/editor/info'), api('GET', '/api/editor/widgets'), api('GET', '/api/editor/layout'),
    api('GET', '/api/editor/phone'),
  ]);
  if (!info.ok || !reg.ok || !layout.ok) { msg('Could not load the layout from HUD.', true); return; }
  S.info = info.data;
  S.reg = reg.data;
  S.byType = Object.fromEntries(S.reg.widgets.map((w) => [w.type, w]));
  S.phone = phone.data && phone.data.width ? phone.data : null;
  showVersions();
  setDoc(layout.data);
  S.undo = [];
  if (S.editing !== 'shared' && !S.doc.machines[S.editing]) S.editing = 'shared';
  if (!screen()) S.screenId = realScreens()[0]?.id || null;
  if (LAYOUT_EDITING) buildPalette();
  render();
  msg('');
}

function setDoc(doc) {
  S.doc = clone(doc);
  S.base = clone(doc);
}

function changedSections(a, b) {
  const out = [];
  if (JSON.stringify(a.shared) !== JSON.stringify(b.shared)) out.push('shared');
  for (const id of Object.keys(a.machines)) if (JSON.stringify(a.machines[id]) !== JSON.stringify(b.machines[id])) out.push(id);
  return out;
}

async function save() {
  if (!dirty()) { msg('Nothing to save.'); return; }
  const mine = changedSections(S.doc, S.base);
  // Someone else (the other computer's editor, through the phone) may have saved since this page loaded.
  const now = await api('GET', '/api/editor/layout');
  if (now.ok) {
    const theirs = changedSections(now.data, S.base).filter((x) => mine.includes(x));
    if (theirs.length) {
      const names = theirs.map((x) => (x === 'shared' ? 'the shared screens' : `${machineName(x)}'s screens`)).join(', ');
      if (!confirm(`${names} changed elsewhere since this page loaded. Save anyway and replace those changes?`)) return;
    }
  }
  const body = { shared: S.doc.shared, machines: Object.fromEntries(mine.filter((x) => x !== 'shared').map((x) => [x, S.doc.machines[x]])) };
  if (!mine.includes('shared')) delete body.shared;
  const r = await api('PUT', '/api/editor/layout', body);
  if (r.ok) {
    setDoc(r.data);
    hideProblems();
    render();
    msg('Saved. The phone shows it within a second.');
  } else if (r.status === 422 && r.data?.problems) {
    showProblems(r.data.problems);
    msg('Not saved: see the problems.', true);
  } else {
    msg(`Not saved: ${r.data?.detail ?? r.status}`, true);
  }
}

function showProblems(list) {
  const ul = $('problems-list');
  ul.replaceChildren(...list.map((p) => h('li', { text: p })));
  $('problems').hidden = false;
}
function hideProblems() { $('problems').hidden = true; }

// --- rendering ---------------------------------------------------------------------------------------------------

function render() {
  if (!LAYOUT_EDITING) { renderConfig(); return; }
  renderEditing();
  renderScreens();
  renderScreenBar();
  renderOrientation();
  renderGrid();
  renderInspector();
  renderStatus();
}

/** The settings page's cards: a line each on how things stand. */
async function renderConfig() {
  const p = S.doc.shared.phone;
  const wx = S.doc.shared.weather;
  $('c-weather').textContent = wx ? wx.name : 'Not set';
  const parts = [`${(p.theme || 'aurora').replace(/^./, (c) => c.toUpperCase())} theme`];
  if (p.nightDim.enabled) parts.push(`dim ${p.nightDim.from}–${p.nightDim.to}`);
  if (p.darkOff?.enabled) parts.push('off in the dark');
  if (p.battery?.heat !== false) parts.push('heat guard');
  $('c-phone').textContent = parts.join(' · ');
  const [pair, games, dc] = await Promise.all([
    api('GET', '/api/editor/phones'), api('GET', '/api/editor/games'), api('GET', '/api/editor/discord'),
  ]);
  if (pair.ok) $('c-pair').textContent = pair.data.phones.length ? pair.data.phones.map((x) => x.name).join(', ') : 'No phone paired';
  if (games.ok) $('c-games').textContent = games.data.games.length ? `${games.data.games.length} added by you; others found by themselves` : 'Found by themselves; none added';
  if (dc.ok) $('c-discord').textContent = dc.data.user ? `Connected as ${dc.data.user}` : 'Not set up';
}

function renderStatus() {
  const d = dirty();
  const st = $('status');
  st.textContent = d ? '● Unsaved changes' : 'Saved';
  st.className = d ? 'dirty' : 'muted';
  $('save').disabled = !d;
  $('undo').disabled = S.undo.length === 0;
}

function renderEditing() {
  const sel = $('editing');
  const opts = [h('option', { value: 'shared', text: 'Shared screens' })];
  for (const [id, m] of Object.entries(S.doc.machines)) {
    opts.push(h('option', { value: id, text: `${m.name}'s screens${id === S.info.id ? ' (this computer)' : ''}` }));
  }
  sel.replaceChildren(...opts);
  sel.value = S.editing;
}

function renderScreens() {
  const list = screensOf();
  const items = list.map((s, i) => {
    const up = h('button', { type: 'button', title: 'Move up', text: '↑', disabled: i === 0,
      onclick: (e) => { e.stopPropagation(); change(() => { list.splice(i - 1, 0, list.splice(i, 1)[0]); }); } });
    const down = h('button', { type: 'button', title: 'Move down', text: '↓', disabled: i === list.length - 1,
      onclick: (e) => { e.stopPropagation(); change(() => { list.splice(i + 1, 0, list.splice(i, 1)[0]); }); } });
    if (s.kind === 'machineSlot') {
      return h('li', { class: 'slot', title: "The selected computer's own screens are shown here on the phone" },
        h('span', { class: 'name', text: "▸ computer's own screens" }), up, down);
    }
    const tag = s.builtIn ? h('span', { class: 'tag', text: 'pre-built' }) : null;
    return h('li', { class: [s.id === S.screenId ? 'on' : '', s.hidden ? 'hidden' : ''].join(' '),
      onclick: () => { S.screenId = s.id; S.selected = null; render(); } },
      h('span', { class: 'name', text: s.name }), tag, up, down);
  });
  if (S.editing !== 'shared' && !items.length) items.push(h('li', { class: 'slot', text: 'No screens' }));
  $('screens').replaceChildren(...items);
}

function renderScreenBar() {
  const bar = $('screen-bar');
  const s = screen();
  if (!s) { fill(bar, h('span', { class: 'muted', text: 'No screen selected' })); return; }
  const name = h('input', { type: 'text', value: s.name, maxLength: 40, title: 'Screen name',
    onchange: (e) => { const v = e.target.value.trim(); if (v) change(() => { s.name = v; }); else e.target.value = s.name; } });
  const bg = h('input', { type: 'color', value: s.background, title: 'Background colour',
    onchange: (e) => change(() => { s.background = e.target.value.toUpperCase(); }) });
  const top = h('label', {}, h('input', { type: 'checkbox', checked: s.showTopBar,
    onchange: (e) => change(() => { s.showTopBar = e.target.checked; }) }), ' Top bar');
  const hid = h('label', { title: 'Hidden screens stay in the layout but the phone skips them' },
    h('input', { type: 'checkbox', checked: s.hidden, onchange: (e) => change(() => { s.hidden = e.target.checked; }) }), ' Hidden');
  const btns = [h('button', { type: 'button', text: 'Duplicate', onclick: duplicateScreen })];
  if (S.editing === 'shared' && s.builtIn !== 'processes') {
    for (const [id, m] of Object.entries(S.doc.machines)) {
      btns.push(h('button', { type: 'button', text: `Move to ${m.name} only`, onclick: () => moveScreen(id) }));
    }
  } else if (S.editing !== 'shared' && s.builtIn !== 'resources') {
    btns.push(h('button', { type: 'button', text: 'Move to shared', onclick: () => moveScreen('shared') }));
  }
  if (s.builtIn) btns.push(h('button', { type: 'button', text: 'Reset', title: 'Back to the pre-built version', onclick: resetScreen }));
  else btns.push(h('button', { type: 'button', class: 'danger', text: 'Delete', onclick: deleteScreen }));
  fill(bar, name, bg, top, hid, ...btns);
}

function renderOrientation() {
  for (const b of document.querySelectorAll('#orient button')) b.classList.toggle('on', b.dataset.o === S.orientation);
}

/** Frame size from the phone's real shape (720×1440 on the Huawei), fitted into the stage. */
function frameSize() {
  const stage = $('stage');
  const W = stage.clientWidth - 30, H = stage.clientHeight - 30;
  const ratio = S.phone ? S.phone.width / S.phone.height : 0.5; // portrait width / height
  if (S.orientation === 'portrait') {
    const hh = Math.max(200, Math.min(H, W / ratio));
    return { w: Math.round(hh * ratio), h: Math.round(hh) };
  }
  const ww = Math.max(300, Math.min(W, H / ratio));
  return { w: Math.round(ww), h: Math.round(ww * ratio) };
}

function renderGrid() {
  const frame = $('frame');
  if (S.grid) { S.grid.destroy(true); S.grid = null; }
  const s = screen();
  frame.replaceChildren();
  if (!s) return;
  const o = S.orientation;
  const { cols, rows } = GRID[o];
  const size = frameSize();
  frame.style.width = `${size.w}px`;
  frame.style.height = `${size.h}px`;
  const plain = (s.background || '#000000').toUpperCase() === '#000000'; // the app's near-black with its glows
  frame.style.background = plain ? '' : s.background;
  frame.classList.toggle('glows', plain);
  applyTheme();
  // The top bar takes the same share of the screen as on the phone; the grid gets the rest.
  const barH = s.showTopBar ? Math.round(size.h * TOP_BAR * (o === 'landscape' ? 1 : 0.5)) : 0;
  if (barH) frame.append(topBarPreview(s, o, barH));
  const gridH = size.h - barH;
  S.cell = { w: size.w / cols, h: gridH / rows }; // px, for the previews' text sizes
  const el = h('div', { class: 'grid-stack' });
  el.style.setProperty('--cw', `${size.w / cols}px`);
  el.style.setProperty('--ch', `${gridH / rows}px`);
  frame.append(el);

  const grid = GridStack.init({
    column: cols, minRow: rows, maxRow: rows, cellHeight: gridH / rows, margin: 3, float: true, animate: false,
    acceptWidgets: true, resizable: { handles: 'e,se,s,sw,w' },
  }, el);
  S.grid = grid;
  grid.batchUpdate();
  for (const w of s.widgets) {
    const p = w[o];
    if (!p) continue;
    const spec = S.byType[w.type];
    grid.addWidget({
      id: w.id, x: p.x, y: p.y, w: p.w, h: p.h, hudType: w.type,
      minW: spec?.minSize.w, minH: spec?.minSize.h,
      maxW: spec ? Math.min(spec.maxSize.w, cols) : cols, maxH: spec ? Math.min(spec.maxSize.h, rows) : rows,
    });
  }
  grid.batchUpdate(false);
  for (const item of grid.getGridItems()) {
    const id = item.gridstackNode?.id;
    item.classList.toggle('selected', id === S.selected);
    item.addEventListener('click', () => { S.selected = id; renderSelection(); renderInspector(); });
  }

  const snapshot = () => { S.dragSnapshot = JSON.stringify(S.doc); };
  grid.on('dragstart', snapshot);
  grid.on('resizestart', snapshot);
  grid.on('change', (_e, nodes) => {
    const known = (nodes || []).filter((n) => n.id && s.widgets.some((w) => w.id === n.id));
    if (!known.length) return;
    if (S.dragSnapshot) { S.undo.push(S.dragSnapshot); if (S.undo.length > MAX_UNDO) S.undo.shift(); S.dragSnapshot = null; }
    for (const n of known) {
      const w = s.widgets.find((x) => x.id === n.id);
      w[o] = { x: n.x, y: n.y, w: n.w, h: n.h };
      const content = n.el?.querySelector('.grid-stack-item-content');
      if (content) content.replaceChildren(preview(w.type, n.w, n.h, w.settings));
    }
    renderInspector();
    renderStatus();
  });
  grid.on('dropped', (_e, _prev, node) => {
    const type = node?.el?.dataset.type;
    const at = { x: node.x, y: node.y, w: node.w, h: node.h };
    grid.removeWidget(node.el, true, false);
    if (type) addWidget(type, at);
  });

  // Widgets not shown in this orientation.
  const hidden = s.widgets.filter((w) => !w[o]);
  fill($('hidden-list'), ...(hidden.length ? [
    h('span', { text: `Not shown in ${o}: ` }),
    ...hidden.map((w) => h('span', {}, h('span', { text: ` ${S.byType[w.type]?.name ?? w.type}` }),
      h('button', { type: 'button', text: 'Show', onclick: () => showHere(w.id) }))),
  ] : []));
}

function renderSelection() {
  for (const item of S.grid?.getGridItems() || []) item.classList.toggle('selected', item.gridstackNode?.id === S.selected);
}

// GridStack calls this to fill each widget (v11+: it never sets innerHTML itself).
function installRenderer() {
  GridStack.renderCB = (el, w) => {
    const scr = screen();
    const data = scr?.widgets.find((x) => x.id === w.id);
    el.replaceChildren(preview(w.hudType || data?.type, w.w, w.h, data?.settings || {}));
  };
}

/** The phone's top bar, drawn small: weather, computer, battery and settings (or the monitor header on screens without
 *  a clock), as ui/top_bar.dart shows it. */
function topBarPreview(s, o, barH) {
  const clock = s.widgets.some((w) => w.type === 'clock' && w[o]);
  const machine = S.editing !== 'shared' ? S.doc.machines[S.editing]?.name
    : Object.values(S.doc.machines)[0]?.name || 'Computer';
  const pill = (...kids) => h('span', { class: 'pill' }, ...kids);
  const kids = clock
    ? [pill('☁ ', h('b', { text: '25°' })), h('span', { class: 'grow' }),
      pill('💻 ', h('b', { text: machine }), h('span', { class: 'dot' })), pill(h('b', { text: '87%' })), pill('⚙')]
    : [pill(h('span', { class: 'dot' }), h('b', { text: `${machine}  •  ${s.name}` })), h('span', { class: 'grow' }),
      pill(h('b', { text: '87%' })), pill('⚙')];
  const bar = h('div', { class: 'topbar' }, ...kids);
  bar.style.height = `${barH}px`;
  return bar;
}

/** A small stand-in for the widget, with sample data, by size class: a glass card with its coloured title. */
function preview(type, w, hh, settings) {
  const spec = S.byType[type];
  if (!spec) return h('div', { class: 'prev unknown' }, h('div', { class: 'v', text: `Unknown widget "${type}"` }));
  const sc = sizeClass(w, hh);
  const big = sc === 'XS' ? 14 : sc === 'S' ? 18 : sc === 'M' ? 24 : sc === 'L' ? 32 : 44;
  const h12 = settings.hour24 === false;
  const sample = {
    clock: [h12 ? '9:41' : '21:41', settings.showDate === false ? '' : 'Thursday, Dec 10'],
    'machine-switcher': ['● Laptop', 'USB'],
    weather: ['☁ 21°', 'Partly cloudy · H 28° L 21°'],
    music: ['▶ Song title', 'Artist'],
    'process-list': ['chrome.exe  6.9%', 'Code.exe ×18 · svchost.exe ×99'],
    cpu: ['23%', '3.10 GHz'],
    memory: ['61%', '9.5 / 15.6 GB'],
    gpu: ['8%', settings.showExtras === false ? '' : '54°C · 35 W'],
    temperatures: ['54°C', 'CPU · GPU · Disk'],
    disks: ['C: 56%', 'R 1 MB/s  W 2 MB/s'],
    network: ['↓ 1.2 MB/s', '↑ 64 KB/s'],
    battery: ['87%', 'Plugged in'],
  }[type] || [spec.name, ''];
  const v = h('div', { class: 'v', text: sample[0] });
  if (type === 'clock') {
    v.style.fontSize = `${Math.round(big * 1.8)}px`;
    if (h12 && sc !== 'XS') v.append(h('small', { text: ' AM', style: 'font-size:.3em;font-weight:700;opacity:.75' }));
    return h('div', { class: 'prev clock' },
      sc === 'XS' || sc === 'S' ? null : h('div', { class: 's', text: sample[1] }), v);
  }
  const px = S.cell ? S.cell.h * hh - 6 : 200; // the card's height in px
  if (type === 'process-list') {
    const rows = [['chrome.exe', 6.9], ['Code.exe', 5.7], ['MsMpEng.exe', 5.3], ['System', 2.5], ['dwm.exe', 1.1],
      ['svchost.exe', 0.9], ['explorer.exe', 0.6], ['Teams.exe', 0.4], ['audiodg.exe', 0.3], ['HUD.exe', 0.1]];
    const n = Math.max(1, Math.floor((px - 52) / 22));
    const card = h('div', { class: 'prev' },
      h('div', { class: 't' }, spec.name, h('span', { text: `  ${w}×${hh} ${sc}` })),
      h('div', { class: 'search', text: '⌕  Search process…' }),
      h('div', { class: 'rows' }, ...rows.slice(0, n).map(([name, cpu]) => h('div', { class: 'r' },
        h('span', { class: 'n', text: name }), h('i', { style: `--f:${Math.min(1, cpu / 25)}` }),
        h('span', { class: 'p', text: `${cpu.toFixed(1)}%` })))));
    card.style.setProperty('--c', TYPE_COLOR[type] || '');
    return card;
  }
  if (hh === 1 && w >= 2) {
    // One row high: the title over the number, the detail beside it (as on the phone).
    v.style.fontSize = `${Math.max(12, Math.min(24, px - 36))}px`;
    const card = h('div', { class: 'prev short' },
      h('div', { class: 't' }, spec.name, h('span', { text: `  ${w}×${hh} ${sc}` })),
      h('div', { class: 'line' }, v, w >= 3 ? h('span', { class: 's', text: sample[1] }) : null));
    card.style.setProperty('--c', TYPE_COLOR[type] || '');
    return card;
  }
  v.style.fontSize = `${Math.max(12, Math.min(big, (px - 40) * 0.6))}px`;
  const card = h('div', { class: 'prev' },
    h('div', { class: 't' }, spec.name, h('span', { text: `  ${w}×${hh} ${sc}` })), v,
    sc === 'XS' || sc === 'S' ? null : h('div', { class: 's', text: sample[1] }));
  card.style.setProperty('--c', TYPE_COLOR[type] || '');
  return card;
}

// --- the inspector -------------------------------------------------------------------------------------------------

function renderInspector() {
  const box = $('inspector');
  const s = screen();
  const w = widget();
  if (!s) { fill(box, ); return; }
  if (!w) {
    const n = s.widgets.length;
    fill(box, 
      h('h3', { text: s.name }),
      h('p', { class: 'muted', text: 'Click a widget to change its settings. Drag widgets from the left onto the phone, or click one to add it.' }),
      h('p', { class: 'muted small', text: `${n} widget${n === 1 ? '' : 's'} on this screen.` }),
      n > MANY_WIDGETS ? h('p', { class: 'note', text: `More than ${MANY_WIDGETS} widgets can make the phone slower to swipe.` }) : null,
      s.builtIn ? h('p', { class: 'muted small', text: 'A pre-built screen: it can be hidden or reset, not deleted.' }) : null,
    );
    return;
  }
  const spec = S.byType[w.type];
  const o = S.orientation;
  const p = w[o];
  const form = h('div', { class: 'form' });
  for (const def of spec?.settings || []) form.append(settingField(w, def));
  if (!spec?.settings?.length) form.append(h('p', { class: 'muted', text: 'No settings.' }));
  const other = o === 'portrait' ? 'landscape' : 'portrait';
  fill(box, 
    h('h3', { text: spec?.name ?? w.type }),
    h('p', { class: 'muted small', text: p ? `${o}: ${p.w}×${p.h} cells (${sizeClass(p.w, p.h)}) at ${p.x},${p.y}` : `not shown in ${o}` }),
    h('p', { class: 'muted small', text: w[other] ? `${other}: ${w[other].w}×${w[other].h}` : `not shown in ${other}` }),
    spec ? h('p', { class: 'muted small', text: `Size ${spec.minSize.w}×${spec.minSize.h} to ${spec.maxSize.w}×${spec.maxSize.h}` }) : null,
    form,
    h('div', { class: 'actions' },
      p ? h('button', { type: 'button', text: `Hide in ${o}`, onclick: () => change(() => { w[o] = null; }) }) : null,
      h('button', { type: 'button', class: 'danger', text: 'Delete widget', onclick: deleteWidget })),
  );
}

function capabilitiesForEditing() {
  const list = S.editing === 'shared' ? Object.entries(S.doc.machines) : [[S.editing, S.doc.machines[S.editing]]];
  return list.map(([id, m]) => ({ id, name: m.name, caps: m.capabilities || {} }));
}

function settingField(w, def) {
  const cur = w.settings[def.key] ?? def.default;
  const set = (v) => change(() => { w.settings[def.key] = v; }, { redraw: false });
  const refresh = () => { renderGrid(); renderSelection(); };
  switch (def.type) {
    case 'bool':
      return h('label', { class: 'check' }, h('input', { type: 'checkbox', checked: !!cur,
        onchange: (e) => { set(e.target.checked); refresh(); } }), ` ${def.label}`);
    case 'number':
      return h('label', {}, def.label, h('input', { type: 'number', min: def.min, max: def.max, step: def.step ?? 1, value: cur,
        onchange: (e) => {
          const v = Number(e.target.value);
          if (Number.isFinite(v) && v >= def.min && v <= def.max) set(v); else e.target.value = cur;
        } }));
    case 'choice':
      return h('label', {}, def.label, h('select', { onchange: (e) => { set(e.target.value); refresh(); } },
        ...def.options.map((x) => h('option', { value: x, text: x, selected: x === cur }))));
    case 'text':
      return h('label', {}, def.label, h('input', { type: 'text', maxLength: def.maxLength ?? 100, value: cur,
        onchange: (e) => set(e.target.value) }));
    case 'color':
      return h('label', {}, def.label, h('input', { type: 'color', value: cur, onchange: (e) => set(e.target.value.toUpperCase()) }));
    case 'drives':
    case 'sensors': {
      const chosen = new Set(cur || []);
      const options = [];
      for (const m of capabilitiesForEditing()) {
        const items = def.type === 'drives' ? (m.caps.drives || []).map((d) => ({ id: d, label: d }))
          : (m.caps.sensors?.list || []).map((x) => ({ id: x.id, label: `${x.name}${x.hw ? ` (${x.hw})` : ''}` }));
        for (const it of items) if (!options.some((o) => o.id === it.id)) options.push({ ...it, machine: m.name });
      }
      const several = capabilitiesForEditing().length > 1;
      const list = h('div', { class: 'list' },
        options.length ? options.map((it) => h('label', {}, h('input', { type: 'checkbox', checked: chosen.has(it.id),
          onchange: (e) => {
            const next = new Set(w.settings[def.key] || []);
            if (e.target.checked) next.add(it.id); else next.delete(it.id);
            set([...next]);
          } }), ` ${it.label}${several ? ` · ${it.machine}` : ''}`))
          : h('span', { class: 'muted small', text: def.type === 'drives' ? 'No drives known yet.'
            : 'No sensors known: LibreHardwareMonitor is not running on this computer. The widget picks them itself.' }));
      return h('label', {}, `${def.label} (none ticked: ${def.type === 'drives' ? 'all' : 'automatic'})`, list);
    }
    default:
      return h('p', { class: 'muted', text: `${def.label}: unknown setting type` });
  }
}

// --- actions -----------------------------------------------------------------------------------------------------

function addWidget(type, at) {
  const s = screen();
  if (!s) return;
  const spec = S.byType[type];
  const o = S.orientation, other = o === 'portrait' ? 'landscape' : 'portrait';
  const here = at || placeFor(s, type, o);
  if (!here) { msg(`No room for ${spec.name} in ${o}: make space first.`, true); return; }
  change(() => {
    const w = { id: newWidgetId(type, s), type, portrait: null, landscape: null, settings: defaults(type) };
    w[o] = here;
    w[other] = placeFor(s, type, other, here); // null if there is no room there: shown under the frame
    s.widgets.push(w);
    S.selected = w.id;
  });
  if (!widget()?.[other]) msg(`Added in ${o}; no room in ${other}, so it is not shown there yet.`);
}

function showHere(id) {
  const s = screen();
  const w = s.widgets.find((x) => x.id === id);
  const o = S.orientation;
  const other = o === 'portrait' ? 'landscape' : 'portrait';
  const p = placeFor(s, w.type, o, w[other], w.id);
  if (!p) { msg(`No room for it in ${o}: make space first.`, true); return; }
  change(() => { w[o] = p; S.selected = w.id; });
}

function deleteWidget() {
  const s = screen();
  change(() => { s.widgets = s.widgets.filter((w) => w.id !== S.selected); S.selected = null; });
}

function duplicateScreen() {
  const s = screen();
  change(() => {
    const c = clone(s);
    c.id = newScreenId();
    c.name = `${s.name} copy`.slice(0, 40);
    delete c.builtIn;
    c.builtIn = null;
    c.widgets = c.widgets.map((w) => ({ ...w, id: rid(w.type) }));
    const list = screensOf();
    list.splice(list.indexOf(s) + 1, 0, c);
    S.screenId = c.id;
    S.selected = null;
  });
}

function deleteScreen() {
  const s = screen();
  if (!confirm(`Delete the screen "${s.name}"? (Undo brings it back until you leave the page.)`)) return;
  change(() => {
    const list = screensOf();
    list.splice(list.indexOf(s), 1);
    S.screenId = realScreens()[0]?.id || null;
    S.selected = null;
  });
}

async function resetScreen() {
  const s = screen();
  const kind = s.builtIn;
  const q = kind === 'resources' ? `?machine=${encodeURIComponent(S.editing)}` : '';
  const r = await api('GET', `/api/editor/builtin/${kind}${q}`);
  if (!r.ok) { msg('Could not get the pre-built screen.', true); return; }
  if (!confirm(`Reset "${s.name}" to the pre-built version? Its widgets are replaced.`)) return;
  change(() => {
    const list = screensOf();
    list[list.indexOf(s)] = { ...r.data, id: s.id, hidden: s.hidden };
    S.selected = null;
  });
}

function moveScreen(to) {
  const s = screen();
  const from = screensOf();
  change(() => {
    from.splice(from.indexOf(s), 1);
    const target = screensOf(to);
    if (to === 'shared') {
      const slot = target.findIndex((x) => x.kind === 'machineSlot');
      target.splice(slot < 0 ? target.length : slot, 0, s);
    } else {
      target.push(s);
    }
    S.editing = to;
    S.screenId = s.id;
  });
  msg(`Moved "${s.name}". Save to keep it.`);
}

function addScreen() {
  change(() => {
    const s = { id: newScreenId(), name: 'New screen', builtIn: null, hidden: false, background: '#000000', showTopBar: false, widgets: [] };
    const list = screensOf();
    if (S.editing === 'shared') {
      const slot = list.findIndex((x) => x.kind === 'machineSlot');
      list.splice(slot < 0 ? list.length : slot + 1, 0, s);
    } else list.push(s);
    S.screenId = s.id;
    S.selected = null;
  });
}

function setOrientation(o) {
  if (o === S.orientation) return;
  S.orientation = o;
  // The first time a screen is opened in this orientation, fill it from the other one (left to right, top to bottom).
  const s = screen();
  const other = o === 'portrait' ? 'landscape' : 'portrait';
  if (s && s.widgets.length && s.widgets.every((w) => !w[o]) && s.widgets.some((w) => w[other])) {
    change(() => {
      const order = [...s.widgets].filter((w) => w[other]).sort((a, b) => a[other].y - b[other].y || a[other].x - b[other].x);
      for (const w of order) w[o] = placeFor(s, w.type, o, w[other], w.id);
    });
    msg(`Filled ${o} from ${other}: check it.`);
    return;
  }
  render();
}

function undo() {
  const prev = S.undo.pop();
  if (!prev) return;
  S.doc = JSON.parse(prev);
  if (!sectionOf()) S.editing = 'shared';
  if (!screen()) S.screenId = realScreens()[0]?.id || null;
  if (!widget()) S.selected = null;
  render();
}

// --- the palette ---------------------------------------------------------------------------------------------------

function buildPalette() {
  const byCat = {};
  for (const w of S.reg.widgets) (byCat[w.category] ||= []).push(w);
  const box = $('palette');
  fill(box, );
  for (const [cat, list] of Object.entries(byCat)) {
    box.append(h('div', { class: 'cat', text: cat }));
    for (const w of list) {
      const item = h('div', { class: 'grid-stack-item palette-item', 'data-type': w.type, title: `${w.name}: drag onto the phone or click` },
        h('div', { class: 'grid-stack-item-content', text: w.name }));
      item.style.setProperty('--c', TYPE_COLOR[w.type] || '');
      item.addEventListener('click', () => addWidget(w.type));
      box.append(item);
    }
  }
  sizePalette();
  GridStack.setupDragIn('#palette .palette-item', { appendTo: 'body', helper: 'clone' });
}

/** Dragged-in size: the widget's default, fitted to this orientation's grid. */
function sizePalette() {
  const { cols, rows } = GRID[S.orientation];
  for (const item of document.querySelectorAll('#palette .palette-item')) {
    const spec = S.byType[item.dataset.type];
    item.setAttribute('gs-w', Math.max(spec.minSize.w, Math.min(spec.defaultSize.w, cols)));
    item.setAttribute('gs-h', Math.max(spec.minSize.h, Math.min(spec.defaultSize.h, rows)));
  }
}

// --- dialogs -------------------------------------------------------------------------------------------------------

function openWeather() {
  const d = $('dlg-weather');
  const wx = S.doc.shared.weather;
  $('w-current').textContent = wx ? `Now: ${wx.name} (${wx.lat}, ${wx.lon})` : 'No location set yet.';
  $('w-units').value = wx?.units || 'metric';
  $('w-results').replaceChildren();
  d.showModal();
  $('w-q').focus();
}

async function weatherSearch() {
  const q = $('w-q').value.trim();
  const ul = $('w-results');
  if (q.length < 2) return;
  ul.replaceChildren(h('li', { class: 'muted', text: 'Searching…' }));
  const r = await api('GET', `/api/editor/weather/search?q=${encodeURIComponent(q)}`);
  if (!r.ok) { ul.replaceChildren(h('li', { class: 'muted', text: r.data?.detail || 'Search failed' })); return; }
  if (!r.data.length) { ul.replaceChildren(h('li', { class: 'muted', text: 'Nothing found' })); return; }
  ul.replaceChildren(...r.data.map((p) => h('li', {
    text: `${p.name}${p.where ? `, ${p.where}` : ''}`,
    onclick: () => {
      const region = p.where.split(',')[0].trim();
      change(() => { S.doc.shared.weather = { name: `${p.name}${region ? `, ${region}` : ''}`.slice(0, 80), lat: p.lat, lon: p.lon, units: $('w-units').value }; }, { redraw: false });
      $('w-current').textContent = `Now: ${S.doc.shared.weather.name} (${p.lat}, ${p.lon})`;
      ul.replaceChildren();
      if (LAYOUT_EDITING) msg('Weather location set. Save to send it to the phone.');
    },
  })));
}

// The mockup's colour sets (the app's common.dart has the same): two glows (r,g,b) and the accent.
const THEMES = {
  aurora: { g1: '99,102,241', g2: '16,185,129', accent: '#34D399' },
  sunset: { g1: '245,158,11', g2: '244,63,94', accent: '#FB7185' },
  ocean: { g1: '6,182,212', g2: '14,165,233', accent: '#38BDF8' },
};
function applyTheme() {
  const t = THEMES[S.doc?.shared?.phone?.theme] || THEMES.aurora;
  const root = document.documentElement.style;
  root.setProperty('--g1', t.g1);
  root.setProperty('--g2', t.g2);
  root.setProperty('--accent', t.accent);
}

const BATTERY_DEFAULT = { heat: true, warnC: 40, offC: 45, reminder: false, unplugAt: 80, plugAt: 50 };

function openPhone() {
  const p = S.doc.shared.phone;
  $('p-theme').value = p.theme || 'aurora';
  $('p-rotation').value = p.rotation;
  $('p-home').value = p.homeAfterSeconds;
  $('p-dim').checked = p.nightDim.enabled;
  $('p-from').value = p.nightDim.from;
  $('p-to').value = p.nightDim.to;
  $('p-bright').value = p.nightDim.brightness;
  $('p-bright-v').textContent = p.nightDim.brightness;
  const off = p.darkOff || { enabled: false, minutes: 5, darkLux: 3 };
  $('p-doff').checked = off.enabled;
  $('p-doff-min').value = off.minutes;
  $('p-doff-lux').value = off.darkLux;
  const bat = p.battery || BATTERY_DEFAULT;
  $('p-heat').checked = bat.heat;
  $('p-warn').value = bat.warnC;
  $('p-hotoff').value = bat.offC;
  $('p-rem').checked = bat.reminder;
  $('p-unplug').value = bat.unplugAt;
  $('p-plug').value = bat.plugAt;
  $('dlg-phone').showModal();
}

function phoneChanged() {
  const home = Math.round(Number($('p-home').value));
  const bright = Number($('p-bright').value);
  $('p-bright-v').textContent = bright;
  change(() => {
    const p = S.doc.shared.phone;
    p.theme = $('p-theme').value;
    p.rotation = $('p-rotation').value;
    if (Number.isFinite(home) && home >= 0 && home <= 3600) p.homeAfterSeconds = home;
    p.nightDim.enabled = $('p-dim').checked;
    if (/^\d\d:\d\d$/.test($('p-from').value)) p.nightDim.from = $('p-from').value;
    if (/^\d\d:\d\d$/.test($('p-to').value)) p.nightDim.to = $('p-to').value;
    p.nightDim.brightness = bright;
    p.darkOff = p.darkOff || { enabled: false, minutes: 5, darkLux: 3 };
    p.darkOff.enabled = $('p-doff').checked;
    const mins = Math.round(Number($('p-doff-min').value)), lux = Math.round(Number($('p-doff-lux').value));
    if (Number.isFinite(mins) && mins >= 1 && mins <= 60) p.darkOff.minutes = mins;
    if (Number.isFinite(lux) && lux >= 1 && lux <= 200) p.darkOff.darkLux = lux;
    const b = (p.battery = p.battery || { ...BATTERY_DEFAULT });
    b.heat = $('p-heat').checked;
    b.reminder = $('p-rem').checked;
    // Only a consistent set is kept (warn below off, plug-in below unplug); otherwise the old numbers stay.
    const warn = Math.round(Number($('p-warn').value)), hot = Math.round(Number($('p-hotoff').value));
    if (warn >= 30 && warn <= 50 && hot >= 35 && hot <= 60 && warn < hot) { b.warnC = warn; b.offC = hot; }
    const unp = Math.round(Number($('p-unplug').value)), plg = Math.round(Number($('p-plug').value));
    if (unp >= 50 && unp <= 100 && plg >= 5 && plg <= 80 && plg < unp) { b.unplugAt = unp; b.plugAt = plg; }
  }, { redraw: false });
  applyTheme();
}

let diagTimer = null;
async function refreshDiag() {
  const r = await api('GET', '/api/editor/diag');
  const box = $('d-body');
  if (!r.ok) { fill(box, h('p', { class: 'muted', text: 'HUD did not answer.' })); return; }
  const d = r.data;
  const a = d.agent;
  const rows = Object.entries(d.topics).map(([name, t]) => h('tr', {},
    h('td', { text: name }), h('td', { text: t.running ? 'on' : '—' }), h('td', { text: t.subscribers }),
    h('td', { text: t.samples }), h('td', { text: t.errors }), h('td', { text: t.lastMs }), h('td', { text: t.maxMs }),
    h('td', { text: t.cpuMsPerSample })));
  fill(box, 
    h('p', { text: `HUD ${d.version} · CPU ${a.cpu}% · RAM ${a.rssMb} MB (private ${a.privateMb} MB) · ${a.threads} threads · ${d.streams} phone stream(s)` }),
    d.layoutProblem ? h('p', { class: 'note', text: d.layoutProblem }) : null,
    h('table', { class: 'diag' },
      h('tr', {}, ...['Topic', 'Running', 'Phones', 'Samples', 'Errors', 'Last ms', 'Max ms', 'CPU ms'].map((x) => h('th', { text: x }))),
      ...rows),
    h('p', { class: 'muted small', text: 'Updated every 2 s while open.' }),
  );
}
function openDiag() {
  refreshDiag();
  diagTimer = setInterval(refreshDiag, 2000);
  $('dlg-diag').showModal();
}

// --- pairing (SECURITY §2) ------------------------------------------------------------------------------------------

let pairTimer = null;
function fmtTime(t) { return t ? new Date(t * 1000).toLocaleString() : 'never'; }

async function refreshPair() {
  const [p, ph] = await Promise.all([api('GET', '/api/editor/pairing'), api('GET', '/api/editor/phones')]);
  const box = $('pr-window');
  if (!p.ok) { fill(box, h('p', { class: 'muted', text: 'HUD did not answer.' })); return; }
  const s = p.data;
  const check = h('p', {}, 'Certificate check code: ', h('strong', { class: 'code', text: s.checkCode ?? '—' }),
    h('span', { class: 'muted small', text: '  (the phone shows the same; if not, don\'t pair)' }));
  if (s.open) {
    fill(box,
      h('p', { text: 'On the phone: long press → settings → Pair with a computer, pick this computer, and type:' }),
      h('p', { class: 'pair-code', text: s.lockedSeconds ? '······' : `${s.code.slice(0, 3)} ${s.code.slice(3)}` }),
      s.lockedSeconds ? h('p', { class: 'note', text: `Too many wrong codes: wait ${s.lockedSeconds} s for a new code.` }) : null,
      check,
      h('div', { class: 'row' }, h('span', { class: 'muted', text: `Open for ${s.secondsLeft} s more, for one phone.` }),
        h('span', { class: 'grow' }),
        h('button', { type: 'button', text: 'Stop pairing', onclick: async () => { await api('POST', '/api/editor/pairing/close'); refreshPair(); } })));
  } else {
    fill(box,
      s.lastPaired ? h('p', { class: 'ok', text: `Paired: ${s.lastPaired}.` }) : null,
      h('p', { class: 'muted', text: 'Pairing is closed. Open it for 2 minutes to pair one phone.' }),
      check,
      h('div', { class: 'row' }, h('button', { type: 'button', class: 'primary', text: 'Pair a phone', disabled: s.phones >= s.maxPhones,
        onclick: async () => { await api('POST', '/api/editor/pairing/open'); refreshPair(); } })));
  }
  const phones = ph.ok ? ph.data.phones : [];
  fill($('pr-phones'), ...(phones.length ? phones.map((x) => h('li', {},
    h('span', { text: x.name }),
    h('span', { class: 'muted small', text: `  paired ${fmtTime(x.paired)} · last seen ${fmtTime(x.seen)}` }),
    h('span', { class: 'grow' }),
    h('button', { type: 'button', class: 'danger', text: 'Remove', onclick: async () => {
      if (!confirm(`Remove ${x.name}? It stops working at once and must pair again.`)) return;
      await api('DELETE', `/api/editor/phones/${encodeURIComponent(x.id)}`);
      refreshPair();
    } }))) : [h('li', { class: 'muted', text: 'None yet.' })]));
}

async function openPair(start = false) {
  if (start) await api('POST', '/api/editor/pairing/open');
  refreshPair();
  clearInterval(pairTimer);
  pairTimer = setInterval(refreshPair, 1000);
  if (!$('dlg-pair').open) $('dlg-pair').showModal();
}

// --- games (providers/game.py) -----------------------------------------------------------------------------------
let gamesList = [];
async function refreshGames() {
  const r = await api('GET', '/api/editor/games');
  if (!r.ok) { fill($('g-now'), h('p', { class: 'muted', text: 'HUD did not answer.' })); return; }
  gamesList = r.data.games;
  const now = r.data.now;
  fill($('g-now'), now && now.active
    ? h('p', { class: 'ok', text: `Playing now: ${now.name} (${now.exe})` })
    : h('p', { class: 'muted small', text: 'No game in front right now (the phone must be on Home to check).' }));
  fill($('g-list'), ...(gamesList.length ? gamesList.map((g) => h('li', {},
    h('span', { class: 'mono', text: g }), h('span', { class: 'grow' }),
    h('button', { type: 'button', class: 'danger', text: 'Remove', onclick: () => saveGames(gamesList.filter((x) => x !== g)) }),
  )) : [h('li', { class: 'muted', text: 'None added.' })]));
  $('g-bar').textContent = r.data.gameBar.length ? r.data.gameBar.join(', ') : 'None yet.';
}
async function saveGames(list) {
  const r = await api('PUT', '/api/editor/games', { games: list });
  if (!r.ok) { msg('Not saved: a game is a program name ending in .exe, like game.exe.', true); return false; }
  refreshGames();
  return true;
}
async function addGame() {
  let v = $('g-add').value.trim();
  if (!v) return;
  v = v.split(/[\\/]/).pop(); // a full path pasted: keep the file name
  if (!/\.exe$/i.test(v)) v += '.exe';
  if (await saveGames([...gamesList, v])) $('g-add').value = '';
}
function openGames() { refreshGames(); $('dlg-games').showModal(); }

// --- updates (updates.py) -----------------------------------------------------------------------------------------
let upd = null;
function updateLine(u) {
  if (u.status === 'checking') return 'Looking for a new version…';
  if (u.available) return `HUD ${u.latest.version} is available`;
  if (u.status === 'error') return `Couldn't check: ${u.error}`;
  return u.checked ? `Up to date (HUD ${u.current})` : `HUD ${u.current}`;
}
function showUpdate(u) {
  upd = u;
  $('c-update').textContent = updateLine(u);
  // The banner: a newer version, unless put off with "Later" (the Updates card still offers it).
  const b = $('update-banner');
  const busy = u.status === 'downloading' || u.status === 'installing';
  b.hidden = !(u.available && (u.latest.version !== u.later || busy));
  if (!b.hidden) {
    fill(b,
      h('div', { class: 'grow' }, h('b', { text: `HUD ${u.latest.version} is available` }),
        h('span', { class: 'muted small', text: ` (you have ${u.current})` }),
        u.latest.notes ? h('p', { class: 'small notes', text: u.latest.notes }) : null),
      busy ? h('span', { class: 'muted', text: 'Updating…' })
        : h('button', { type: 'button', class: 'primary', text: 'Update now', onclick: installUpdate }),
      busy ? null : h('button', { type: 'button', text: 'Later', onclick: laterUpdate }));
  }
  if ($('dlg-update').open) fillUpdateDialog(u);
}
function fillUpdateDialog(u) {
  $('u-now').textContent = `This computer has HUD ${u.current}.`;
  $('u-auto').checked = u.auto;
  const lines = [h('p', { class: u.available ? 'ok' : (u.status === 'error' ? 'error' : 'muted'), text: updateLine(u) })];
  if (u.available) {
    if (u.latest.notes) lines.push(h('p', { class: 'small notes', text: u.latest.notes }));
    if (u.status === 'downloading' || u.status === 'installing') lines.push(h('p', { class: 'muted', text: 'Updating…' }));
    else lines.push(h('div', { class: 'row' }, h('button', { type: 'button', class: 'primary', text: `Update to ${u.latest.version}`, onclick: installUpdate })));
  }
  fill($('u-latest'), ...lines);
}
async function refreshUpdate() {
  const r = await api('GET', '/api/editor/update');
  if (r.ok) showUpdate(r.data);
}
async function checkUpdate() {
  showUpdate({ ...(upd || {}), status: 'checking' });
  const r = await api('POST', '/api/editor/update/check');
  if (r.ok) showUpdate(r.data);
}
async function laterUpdate() {
  const r = await api('POST', '/api/editor/update/later');
  if (r.ok) showUpdate(r.data);
}
async function installUpdate() {
  if (!confirm(`Install HUD ${upd.latest.version} now? HUD closes for a few seconds and starts again; the phone reconnects by itself.`)) return;
  const r = await api('POST', '/api/editor/update/install');
  if (!r.ok) { msg(`Not updated: ${r.data?.detail ?? r.status}`, true); return; }
  showUpdate(r.data);
  msg('Downloading the update…');
  const from = upd.current;
  // HUD stops, installs and starts again: wait for the new version to answer, then load the new page.
  const started = Date.now();
  const t = setInterval(async () => {
    let info = null;
    try { info = await api('GET', '/api/editor/info'); } catch { /* HUD is restarting */ }
    if (info?.ok && info.data.version !== from) { clearInterval(t); location.reload(); return; }
    if (info?.ok) {
      const u = await api('GET', '/api/editor/update');
      if (u.ok && u.data.status === 'error') { clearInterval(t); showUpdate(u.data); msg(`Not updated: ${u.data.error}`, true); return; }
    } else msg('Installing… HUD starts again in a few seconds.');
    if (Date.now() - started > 180000) { clearInterval(t); msg('The update is taking long: open Settings… from the tray again in a minute.', true); }
  }, 2000);
}
async function setAutoUpdate() {
  const r = await api('POST', '/api/editor/update/auto', { on: $('u-auto').checked });
  if (r.ok) showUpdate(r.data);
}
function openUpdate() {
  if (upd) fillUpdateDialog(upd);
  $('dlg-update').showModal();
  refreshUpdate();
}

// --- Discord voice (providers/discord.py) ---------------------------------------------------------------------------
const DC_STATES = {
  voice: 'In a voice channel now.', idle: 'Connected to Discord.', setup: 'Not connected yet.',
  closed: 'Discord is not running, or did not answer.', off: '',
};
function showDiscord(d) {
  $('dc-id').value = d.clientId || '';
  $('dc-secret').value = '';
  $('dc-secret').placeholder = d.hasSecret ? 'saved (type to replace)' : '';
  $('dc-redirect').textContent = d.redirect;
  const s = d.status || {};
  const lines = [];
  if (d.user) lines.push(h('p', { class: 'ok', text: `Connected as ${d.user}.` }));
  else lines.push(h('p', { class: 'muted small', text: d.clientId ? 'Saved; click Connect.' : 'Not set up.' }));
  if (d.user && DC_STATES[s.state]) lines.push(h('p', { class: 'muted small', text: `${DC_STATES[s.state]} ${s.detail || ''}` }));
  if (d.connecting) lines.push(h('p', { class: 'muted', text: 'Waiting for you in Discord…' }));
  fill($('dc-state'), ...lines);
  $('dc-forget').disabled = !d.clientId;
}
async function refreshDiscord() {
  const r = await api('GET', '/api/editor/discord');
  if (r.ok) showDiscord(r.data);
}
async function saveDiscord() {
  const body = { clientId: $('dc-id').value.trim() };
  const secret = $('dc-secret').value.trim();
  if (secret) body.clientSecret = secret;
  const r = await api('PUT', '/api/editor/discord', body);
  if (!r.ok) { msg('Not saved: the Client ID is a long number, the secret letters, digits, - and _.', true); return false; }
  showDiscord(r.data);
  return true;
}
async function connectDiscord() {
  if (!(await saveDiscord())) return;
  fill($('dc-state'), h('p', { class: 'muted', text: 'Look at Discord: click Authorize in its window (2 minutes)…' }));
  $('dc-connect').disabled = true;
  const r = await api('POST', '/api/editor/discord/connect');
  $('dc-connect').disabled = false;
  if (r.ok) { showDiscord(r.data); msg('Connected to Discord.'); return; }
  fill($('dc-state'), h('p', { class: 'error', text: `Not connected: ${r.data?.detail ?? r.status}` }));
}
async function forgetDiscord() {
  if (!confirm('Remove the Discord set-up from this computer?')) return;
  const r = await api('DELETE', '/api/editor/discord');
  if (r.ok) showDiscord(r.data);
}
function openDiscord() { refreshDiscord(); $('dlg-discord').showModal(); }

async function importFile(file) {
  if (!file) return;
  if (file.size > 1024 * 1024) { msg('That file is over 1 MB: not a HUD layout.', true); return; }
  if (dirty() && !confirm('Importing replaces your unsaved changes. Go on?')) return;
  const text = await file.text();
  const r = await api('POST', '/api/editor/import', text);
  if (r.ok) {
    setDoc(r.data);
    S.undo = [];
    S.screenId = realScreens()[0]?.id || null;
    hideProblems();
    render();
    msg('Imported and saved.');
  } else if (r.status === 422 && r.data?.problems) {
    showProblems(r.data.problems);
    msg('Not imported: see the problems.', true);
  } else {
    msg(`Not imported: ${r.data?.detail ?? r.status}`, true);
  }
}

// --- start ---------------------------------------------------------------------------------------------------------

function wire() {
  if (!LAYOUT_EDITING) {
    document.body.classList.add('config');
    document.querySelector('.brand span').textContent = 'settings';
    $('config').hidden = false;
    const open = { pair: () => openPair(), phone: openPhone, weather: openWeather, games: openGames, discord: openDiscord, diag: openDiag, update: openUpdate };
    $('u-check').addEventListener('click', checkUpdate);
    $('u-auto').addEventListener('change', setAutoUpdate);
    refreshUpdate();
    for (const b of document.querySelectorAll('#config .card')) b.addEventListener('click', () => open[b.dataset.open]());
    // The cards' lines follow what the dialogs changed.
    for (const d of document.querySelectorAll('dialog')) d.addEventListener('close', () => { if (S.doc) renderConfig(); });
  }
  $('save').addEventListener('click', save);
  $('undo').addEventListener('click', undo);
  $('reload').addEventListener('click', () => { if (!dirty() || confirm('Throw away unsaved changes?')) load(); });
  $('add-screen').addEventListener('click', addScreen);
  $('editing').addEventListener('change', (e) => {
    S.editing = e.target.value;
    S.screenId = realScreens()[0]?.id || null;
    S.selected = null;
    render();
  });
  for (const b of document.querySelectorAll('#orient button')) b.addEventListener('click', () => { setOrientation(b.dataset.o); sizePalette(); });
  $('problems-close').addEventListener('click', hideProblems);
  $('open-weather').addEventListener('click', openWeather);
  $('w-search').addEventListener('click', weatherSearch);
  $('w-q').addEventListener('keydown', (e) => { if (e.key === 'Enter') weatherSearch(); });
  $('w-units').addEventListener('change', () => {
    if (S.doc.shared.weather) change(() => { S.doc.shared.weather.units = $('w-units').value; }, { redraw: false });
  });
  $('w-remove').addEventListener('click', () => {
    change(() => { S.doc.shared.weather = null; }, { redraw: false });
    $('w-current').textContent = 'No location set.';
  });
  $('open-phone').addEventListener('click', openPhone);
  $('open-games').addEventListener('click', openGames);
  $('open-discord').addEventListener('click', openDiscord);
  $('dc-connect').addEventListener('click', connectDiscord);
  $('dc-forget').addEventListener('click', forgetDiscord);
  $('g-add-btn').addEventListener('click', addGame);
  $('g-add').addEventListener('keydown', (e) => { if (e.key === 'Enter') addGame(); });
  for (const id of ['p-theme', 'p-rotation', 'p-home', 'p-dim', 'p-from', 'p-to', 'p-bright', 'p-doff', 'p-doff-min', 'p-doff-lux', 'p-heat', 'p-warn', 'p-hotoff', 'p-rem', 'p-unplug', 'p-plug']) $(id).addEventListener('change', phoneChanged);
  $('p-bright').addEventListener('input', () => { $('p-bright-v').textContent = $('p-bright').value; });
  $('open-diag').addEventListener('click', openDiag);
  $('open-pair').addEventListener('click', () => openPair());
  $('dlg-pair').addEventListener('close', () => { clearInterval(pairTimer); pairTimer = null; });
  $('dlg-diag').addEventListener('close', () => { clearInterval(diagTimer); diagTimer = null; });
  for (const d of document.querySelectorAll('dialog')) d.querySelector('.close')?.addEventListener('click', () => d.close());
  $('import').addEventListener('click', () => $('import-file').click());
  $('import-file').addEventListener('change', (e) => { importFile(e.target.files[0]); e.target.value = ''; });
  document.addEventListener('keydown', (e) => {
    const typing = ['INPUT', 'SELECT', 'TEXTAREA'].includes(document.activeElement?.tagName);
    if (!LAYOUT_EDITING) return;
    if ((e.ctrlKey || e.metaKey) && e.key === 's') { e.preventDefault(); save(); }
    else if ((e.ctrlKey || e.metaKey) && e.key === 'z' && !typing) { e.preventDefault(); undo(); }
    else if ((e.key === 'Delete' || e.key === 'Backspace') && !typing && S.selected && !document.querySelector('dialog[open]')) deleteWidget();
    else if (e.key === 'Escape' && S.selected) { S.selected = null; renderSelection(); renderInspector(); }
  });
  window.addEventListener('beforeunload', (e) => { if (S.doc && dirty()) { e.preventDefault(); e.returnValue = ''; } });
  let t;
  window.addEventListener('resize', () => { clearTimeout(t); t = setTimeout(() => { if (S.doc && LAYOUT_EDITING) renderGrid(); }, 150); });
}

installRenderer();
wire();
load();
// The tray's "Pair a phone…" opens the editor at #pair: open pairing straight away.
if (location.hash === '#pair') { history.replaceState(null, '', location.pathname); openPair(true); }
// The tray's "Update to …" opens it at #update.
if (location.hash === '#update') { history.replaceState(null, '', location.pathname); if (!LAYOUT_EDITING) openUpdate(); }
