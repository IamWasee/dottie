// Floating surfaces the brief asks for in every variant (§3, §5, §10):
// the notch on a 14" and 16" MacBook and as a pill on Macs without a notch; the Dots dock with
// 1, 5, 14 and +N tiles, tucked away, every tile state and the card in every state; the on-screen
// layer (pointing label, cursor flight, Watch me frame).

const WALL = '#7D8AA6';

async function buildSurfaces() {
  const ctx = await homeContext();
  ctx.notchSet = pageNamed('Components').findOne(n => n.type === 'COMPONENT_SET' && n.name === 'Notch island');
  const K = kitFor(ctx, 'float');

  const ns = await freshSection('Screens', 'Notch · 14", 16" and no notch');
  const nf = [];
  for (const hw of ['14"', '16"', 'No notch']) for (const st of ['Closed', 'Wings · listening', 'Card · answer']) nf.push(await notchOnMac(ctx, K, hw, st));
  layoutInSection(ns, nf, 3);

  const ds = await freshSection('Components', 'Dots dock + card · all states');
  const df = [await tileSheet(K)];
  for (const n of [1, 5, 14]) df.push(await dockOnEdge(K, n));
  df.push(await dockOnEdge(K, 'more'), await dockOnEdge(K, 'tucked'), await overflowGrid(K));
  for (const st of ['working', 'needs', 'done', 'failed']) df.push(await dotCard(K, st));
  layoutInSection(ds, df, 6);

  const os = await freshSection('Screens', 'On-screen layer');
  layoutInSection(os, [await pointingLabel(K), await watchMeFrame(ctx, K)], 2);
  return 'Surfaces built: notch on 3 Macs, dock and card in every state, pointing label, Watch me frame';
}

function wallFrame(name, w, h) {
  const f = figma.createFrame(); f.name = name; f.resize(w, h); f.cornerRadius = 10; f.clipsContent = true; f.fills = [solid(WALL)]; return f;
}
function notchInstance(ctx, state) {
  const v = ctx.notchSet && ctx.notchSet.children.find(c => c.name === 'State=' + state);
  if (v) return v.createInstance();
  const f = figma.createFrame(); f.name = 'Notch (' + state + ')'; f.fills = [solid('#000000')];
  f.resize(state.startsWith('Card') ? 400 : state.startsWith('Wings') ? 372 : 204, state.startsWith('Card') ? 190 : 33);
  return f;
}

// Starting sizes, to check on real hardware: 14" notch about 204 × 33 pt, 16" about 222 × 38 pt;
// without a notch the island floats 6 pt below the top as a pill.
async function notchOnMac(ctx, K, hw, state) {
  const W = 760, H = 300;
  const f = wallFrame('Notch · ' + hw + ' · ' + state, W, H);
  const pill = hw === 'No notch', big = hw === '16"';
  const barH = big ? 38 : pill ? 24 : 33;
  const bar = figma.createFrame(); bar.name = 'Menu bar'; bar.resize(W, barH); bar.fills = [solid('#1C1C1E')]; bar.opacity = 0.85; f.appendChild(bar);
  for (const [s, x] of [['Finder', 40], ['File', 100], ['Edit', 140], ['View', 180]]) {
    const t = await K.txt(s, s === 'Finder' ? 'bodyE' : 'body', K.T.primary); f.appendChild(t); t.x = x; t.y = (barH - t.height) / 2;
  }
  const n = notchInstance(ctx, state); f.appendChild(n);
  if (big) n.resize(n.width + 18, state.startsWith('Card') ? n.height : 38);
  if (pill) {
    if (state === 'Closed') n.resize(180, 30); else if (state.startsWith('Wings')) n.resize(348, 30);
    n.topLeftRadius = n.topRightRadius = state.startsWith('Card') ? 22 : n.height / 2;
    n.bottomLeftRadius = n.bottomRightRadius = state.startsWith('Card') ? 22 : n.height / 2;
  }
  n.x = (W - n.width) / 2; n.y = pill ? 6 : 0;
  const note = await K.txt((pill ? 'Pill ' + Math.round(n.width) + ' × ' + Math.round(n.height) + ' pt, 6 pt from the top' : hw + ' notch, island ' + Math.round(n.width) + ' × ' + Math.round(n.height) + ' pt') + '. Spring between sizes, about 0.35 s.', 'cap', K.T.primary, 500);
  f.appendChild(note); note.x = 20; note.y = H - 30;
  return f;
}

// A dock tile in one state. Sizes 40 (dock) and 24 (small lists).
const TILE_DOTS = [[1, 'coral'], [4, 'sky'], [9, 'mint'], [13, 'violet'], [6, 'amber'], [16, 'pink'], [11, 'teal'], [18, 'lime'], [2, 'indigo'], [7, 'lemon'], [3, 'sky'], [14, 'coral'], [5, 'mint'], [10, 'violet']];
function dotTile(K, i, state, size) {
  size = size || 40;
  const [shape, fam] = TILE_DOTS[i % TILE_DOTS.length];
  const w = figma.createFrame(); w.name = 'Dot tile/' + state; w.resize(size, size); w.fills = []; w.clipsContent = false;
  const logo = K.dotLogo(size, shape, fam); w.appendChild(logo);
  const r = Math.round(size * 0.25);
  if (state === 'working') {
    const ring = svgNode(size + 6, size + 6, '<rect x="1.5" y="1.5" width="' + (size + 3) + '" height="' + (size + 3) + '" rx="' + (r + 3) + '" stroke="#555" stroke-width="2"/>' +
      '<path d="M' + (size / 2 + 3) + ' 1.5H' + (size + 4.5 - r - 3) + 'Q' + (size + 4.5) + ' 1.5 ' + (size + 4.5) + ' ' + (r + 4.5) + 'V' + (size + 4.5 - r - 3) + '" stroke="#38f" stroke-width="2" stroke-linecap="round"/>', 'Progress ring');
    const vs = ring.findAll(n => 'strokes' in n && n.strokes.length);
    if (vs[0]) vs[0].strokes = [K.F('hairline')]; if (vs[1]) vs[1].strokes = [K.F('progress')];
    w.appendChild(ring); ring.x = -3; ring.y = -3;
  } else if (state === 'needs you' || state === 'done' || state === 'failed') {
    const bs = Math.round(size * 0.36);
    const b = figma.createFrame(); b.name = 'Badge'; b.resize(bs, bs); b.cornerRadius = bs / 2; b.strokes = [K.F('panel')]; b.strokeWeight = 2;
    b.fills = [K.F(state === 'needs you' ? 'needsYou' : state === 'done' ? 'done' : 'failed')];
    if (state !== 'needs you') { const g = K.icon(state === 'done' ? 'check' : 'close', bs - 4, solid('#FFFFFF')); b.appendChild(g); g.x = 2; g.y = 2; }
    w.appendChild(b); b.x = size - bs + 3; b.y = -3;
  } else if (state === 'paused') {
    logo.opacity = 0.35;
  }
  return w;
}

async function tileSheet(K) {
  const f = K.box('VERTICAL', 'Dot tile · all states', { itemSpacing: 22, paddingLeft: 28, paddingRight: 28, paddingTop: 24, paddingBottom: 28 });
  f.cornerRadius = 14; f.fills = [K.F('panel')];
  f.appendChild(await K.txt('Dot tile · 40 pt in the dock, 24 pt in small lists', 'bodyE', K.T.primary));
  const states = ['default', 'working', 'needs you', 'done', 'failed', 'paused'];
  for (const size of [40, 24]) {
    const row = K.box('HORIZONTAL', 'Tiles ' + size, { itemSpacing: size === 40 ? 36 : 52 }); f.appendChild(row);
    for (let i = 0; i < states.length; i++) {
      const c = K.box('VERTICAL', 'State/' + states[i], { itemSpacing: 10 }); c.counterAxisAlignItems = 'CENTER'; row.appendChild(c);
      c.appendChild(dotTile(K, i, states[i], size));
      if (size === 40) c.appendChild(await K.txt(states[i], 'cap', K.T.secondary));
    }
  }
  // Hover: tooltip with the name and current step.
  const hov = K.box('HORIZONTAL', 'Hover tooltip', { itemSpacing: 10 }); hov.counterAxisAlignItems = 'CENTER'; f.appendChild(hov);
  const tip = K.box('VERTICAL', 'Tooltip', { itemSpacing: 1, paddingLeft: 10, paddingRight: 10, paddingTop: 6, paddingBottom: 6 });
  tip.cornerRadius = 8; tip.fills = [K.F('raised')];
  tip.appendChild(await K.txt('Bibi-12', 'capE', K.T.primary)); tip.appendChild(await K.txt('Reading supplier PDFs, 18 of 40', 'cap', K.T.secondary));
  hov.appendChild(tip); hov.appendChild(dotTile(K, 1, 'working'));
  f.appendChild(await K.txt('Motion: a new tile pops in (scale 0.6 → 1, small bounce); done tiles hop once; needs you pulses once.', 'cap', K.T.tertiary, 420));
  return f;
}

async function dockOnEdge(K, n) {
  const tucked = n === 'tucked', more = n === 'more';
  const count = more ? 14 : tucked ? 0 : n;
  const H = more || count === 14 ? 760 : 420;
  const f = wallFrame('Dock · ' + (more ? '+N (overflow)' : tucked ? 'tucked away' : n + (n === 1 ? ' Dot' : ' Dots')), 140, H);
  f.cornerRadius = 0;
  if (tucked) {
    const tab = figma.createFrame(); tab.name = 'Tucked tab'; tab.resize(6, 72); tab.cornerRadius = 3; tab.fills = [K.F('panel')]; f.appendChild(tab); tab.x = 140 - 6; tab.y = (H - 72) / 2;
    const c = K.box('HORIZONTAL', 'Count', { paddingLeft: 6, paddingRight: 6, paddingTop: 2, paddingBottom: 2 }); c.cornerRadius = 9; c.fills = [K.F('needsYou')];
    c.appendChild(await K.txt('5', 'capE', solid('#FFFFFF'))); f.appendChild(c); c.x = 140 - 6 - 6 - 22; c.y = (H - 20) / 2;
    const note = await K.txt('Hover the tab to slide the dock back out', 'cap', K.T.primary, 110); f.appendChild(note); note.x = 8; note.y = H / 2 + 50;
    return f;
  }
  const dock = K.box('VERTICAL', 'Dots dock', { itemSpacing: 8, paddingLeft: 8, paddingRight: 8, paddingTop: 8, paddingBottom: 8 });
  dock.cornerRadius = 14; dock.fills = [K.F('panel')]; if (K.effect) await dock.setEffectStyleIdAsync(K.effect.id);
  // Order: needs you first, then working, then done-but-unseen.
  const states = ['needs you', 'working', 'working', 'done', 'working', 'failed', 'working', 'done', 'working', 'working', 'paused', 'working', 'done', 'working'];
  const shown = more ? 13 : count;
  for (let i = 0; i < shown; i++) dock.appendChild(dotTile(K, i, count === 1 ? 'working' : states[i]));
  if (more) {
    const m = K.fixed(K.box('HORIZONTAL', 'More tile', {}), 40, 40); m.cornerRadius = 10; m.fills = [K.F('tile')];
    m.primaryAxisAlignItems = 'CENTER'; m.counterAxisAlignItems = 'CENTER'; m.appendChild(await K.txt('+986', 'capE', K.T.primary)); dock.appendChild(m);
  }
  f.appendChild(dock); dock.x = 140 - dock.width - 6; dock.y = (H - dock.height) / 2;
  return f;
}

async function floatChip(K, label, on) {
  const c = K.box('HORIZONTAL', 'Chip/' + label + (on ? ' (selected)' : ''), { paddingLeft: 10, paddingRight: 10, paddingTop: 4, paddingBottom: 4 });
  c.cornerRadius = 12; c.fills = [on ? K.F('raised') : K.F('tile')]; c.appendChild(await K.txt(label, on ? 'capE' : 'cap', on ? K.T.primary : K.T.secondary)); return c;
}

async function overflowGrid(K) {
  const g = K.box('VERTICAL', 'Dock · +N grid', { itemSpacing: 14, paddingLeft: 18, paddingRight: 18, paddingTop: 16, paddingBottom: 18 });
  g.resize(420, 100); g.counterAxisSizingMode = 'FIXED'; g.cornerRadius = 14; g.fills = [K.F('panel')];
  if (K.effect) await g.setEffectStyleIdAsync(K.effect.id);
  g.appendChild(await K.txt('1,000 Dots running', 'bodyE', K.T.primary));
  const s = K.box('HORIZONTAL', 'Search field', { itemSpacing: 6, paddingLeft: 10 }); s.resize(384, 30); s.primaryAxisSizingMode = 'FIXED'; s.counterAxisSizingMode = 'FIXED';
  s.counterAxisAlignItems = 'CENTER'; s.cornerRadius = 8; s.fills = [K.F('tile')]; g.appendChild(s);
  s.appendChild(K.icon('search', 14, K.T.tertiary)); s.appendChild(await K.txt('Search Dots', 'body', K.T.tertiary));
  const ch = K.box('HORIZONTAL', 'Filters', { itemSpacing: 6 }); g.appendChild(ch);
  for (const [l, on] of [['All', true], ['Needs me', false], ['Working', false], ['Done', false]]) ch.appendChild(await floatChip(K, l, on));
  const grid = K.box('HORIZONTAL', 'Grid', { itemSpacing: 12, counterAxisSpacing: 12 }); grid.layoutWrap = 'WRAP'; grid.resize(384, 100); grid.primaryAxisSizingMode = 'FIXED'; g.appendChild(grid);
  const st = ['needs you', 'needs you', 'working', 'working', 'working', 'done', 'working', 'failed', 'working', 'working', 'done', 'working', 'paused', 'working', 'working', 'working', 'done', 'working', 'working', 'working', 'working', 'working', 'done', 'working'];
  for (let i = 0; i < st.length; i++) grid.appendChild(dotTile(K, i, st[i]));
  return g;
}

async function dotCard(K, state) {
  const { F, T, box, txt, icon } = K;
  const c = box('VERTICAL', 'Dot card · ' + (state === 'needs' ? 'needs you' : state), { itemSpacing: 12, paddingLeft: 16, paddingRight: 16, paddingTop: 16, paddingBottom: 16 });
  c.resize(320, 100); c.counterAxisSizingMode = 'FIXED'; c.cornerRadius = 12; c.fills = [F('panel')];
  if (K.effect) await c.setEffectStyleIdAsync(K.effect.id);
  const add = n => { c.appendChild(n); n.layoutSizingHorizontal = 'FILL'; return n; };
  const head = add(box('HORIZONTAL', 'Header', { itemSpacing: 10 })); head.counterAxisAlignItems = 'CENTER';
  head.appendChild(K.dotLogo(32, 1, 'coral'));
  const hc = box('VERTICAL', 'Who', { itemSpacing: 1 }); head.appendChild(hc); hc.layoutGrow = 1;
  hc.appendChild(await txt('Kiki-03', 'bodyE', T.primary));
  const status = { working: ['Working · step 4 of 7', 'progress'], needs: ['Needs you · step 4 of 7', 'needsYou'], done: ['Done · 7 of 7', 'done'], failed: ['Stopped at step 2 of 7', 'failed'] }[state];
  hc.appendChild(await txt(status[0], 'cap', F(status[1])));
  head.appendChild(await txt(state === 'done' ? '14 min' : '6 min', 'cap', T.tertiary));
  const now = { working: 'Matching invoice 12 of 14 to a bank line', needs: 'Waiting for your OK to email Acme Ltd', done: 'Filed 14 invoices and wrote a summary', failed: 'Xero asked for a code from your phone' }[state];
  add(await txt(now, 'bodyE', T.primary, 288));
  if (state !== 'failed') add(await txt('Matched 11 invoices to bank lines. Three had no payment, so they’re in Unmatched.csv.', 'cap', T.secondary, 288));
  const list = add(box('VERTICAL', 'Checklist', { itemSpacing: 6 }));
  const steps = ['Open Xero and sign in', 'Match invoices to bank lines', 'File the matched ones', 'Email Acme Ltd', 'Save a summary'];
  const at = { working: 1, needs: 3, done: 5, failed: 0 }[state];
  for (let i = 0; i < steps.length; i++) {
    const s = i < at ? 'done' : i === at ? (state === 'failed' ? 'failed' : 'active') : 'todo';
    const r = box('HORIZONTAL', 'Checklist row/' + s, { itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER'; list.appendChild(r);
    r.appendChild(icon(s === 'done' ? 'doneCircle' : s === 'active' ? 'working' : s === 'failed' ? 'alert' : 'todoCircle', 14,
      s === 'done' ? F('done') : s === 'active' ? F(state === 'needs' ? 'needsYou' : 'progress') : s === 'failed' ? F('failed') : T.tertiary));
    r.appendChild(await txt(steps[i], s === 'active' ? 'capE' : 'cap', s === 'todo' ? T.tertiary : T.primary));
  }
  if (state === 'needs') {
    const q = add(box('VERTICAL', 'Waiting on you', { itemSpacing: 8, paddingLeft: 12, paddingRight: 12, paddingTop: 10, paddingBottom: 10 }));
    q.cornerRadius = 10; q.fills = [F('needsYouTint')]; q.strokes = [F('needsYouLine')];
    q.appendChild(await txt('Send this email from Mail?', 'capE', T.primary));
    q.appendChild(await txt('To billing@acme.example: “Invoice 1042 is 14 days overdue.”', 'cap', T.secondary, 264));
    const b = box('HORIZONTAL', 'Buttons', { itemSpacing: 6 }); q.appendChild(b);
    b.appendChild(await K.button('Allow', 'primary')); b.appendChild(await K.button('Always', 'secondary')); b.appendChild(await K.button('Not now', 'plain'));
  }
  if (state === 'done') {
    const files = add(box('HORIZONTAL', 'Results', { itemSpacing: 8 }));
    for (const n of ['summary.md', 'Unmatched.csv']) {
      const fl = box('VERTICAL', 'File/' + n, { itemSpacing: 4 }); files.appendChild(fl);
      const th = figma.createFrame(); th.name = 'Thumbnail'; th.resize(88, 60); th.cornerRadius = 6; th.fills = [F('tile')]; fl.appendChild(th);
      fl.appendChild(await txt(n, 'cap', T.secondary));
    }
  }
  if (state === 'failed') add(await txt('I can’t type that code for you. Sign in to Xero once, then Retry and I’ll carry on from step 2.', 'cap', T.secondary, 288));
  const acts = add(box('HORIZONTAL', 'Actions', { itemSpacing: 4 }));
  if (state === 'failed') acts.appendChild(await K.button('Retry', 'primary'));
  acts.appendChild(await K.button('Open in Home', 'plain')); acts.appendChild(await K.button('Message', 'plain'));
  if (state === 'working' || state === 'needs') { acts.appendChild(await K.button('Pause', 'plain')); acts.appendChild(await K.button('Stop', 'destructive')); }
  return c;
}

async function pointingLabel(K) {
  const f = wallFrame('Pointing label + cursor flight', 900, 520);
  const app = figma.createFrame(); app.name = 'App window'; app.resize(620, 400); app.cornerRadius = 12; app.fills = [solid('#FFFFFF')]; app.strokes = [solid('#D8D8DE')];
  f.appendChild(app); app.x = 40; app.y = 60;
  const tb = figma.createRectangle(); tb.name = 'Toolbar'; tb.resize(620, 44); tb.fills = [solid('#F5F5F7')]; app.appendChild(tb);
  for (const [s, x] of [['Share', 420], ['Export', 500]]) {
    const b = figma.createFrame(); b.name = 'Toolbar button/' + s; b.resize(64, 26); b.cornerRadius = 6; b.fills = [solid('#FFFFFF')]; b.strokes = [solid('#C7C7CC')];
    app.appendChild(b); b.x = x; b.y = 9;
    const t = await K.txt(s, 'body', solid('#1D1D1F')); b.appendChild(t); t.x = (64 - t.width) / 2; t.y = (26 - t.height) / 2;
  }
  const arc = svgNode(900, 520, '<path d="M760 430C720 250 640 120 572 104" stroke="' + INK.cursor + '" stroke-width="2" stroke-dasharray="4 6" stroke-linecap="round"/>', 'Flight path');
  f.appendChild(arc); arc.x = 0; arc.y = 0;
  const ghost = blueCursor(); ghost.opacity = 0.35; f.appendChild(ghost); ghost.x = 752; ghost.y = 424;
  const cur = blueCursor(); f.appendChild(cur); cur.x = 566; cur.y = 96;
  const bub = K.box('HORIZONTAL', 'Pointing bubble', { paddingLeft: 10, paddingRight: 10, paddingTop: 5, paddingBottom: 5 }); bub.cornerRadius = 8; bub.fills = [K.F('panel')];
  bub.appendChild(await K.txt('Export as PDF', 'capE', K.T.primary)); f.appendChild(bub); bub.x = 590; bub.y = 118;
  const note = await K.txt('Her cursor flies on a curved arc (0.3 s) and points with a short dark label. With Reduce Motion it fades to the target instead.', 'cap', K.T.primary, 420);
  f.appendChild(note); note.x = 40; note.y = 480;
  return f;
}

async function watchMeFrame(ctx, K) {
  const f = wallFrame('Watch me frame', 900, 520);
  const border = figma.createRectangle(); border.name = 'Watch me border'; border.resize(900, 520); border.fills = []; border.strokes = [K.F('failed')]; border.strokeWeight = 4;
  border.strokeAlign = 'INSIDE'; border.cornerRadius = 10; f.appendChild(border);
  const n = notchInstance(ctx, 'Wings · watch me'); f.appendChild(n); n.x = (900 - n.width) / 2; n.y = 0;
  const app = figma.createFrame(); app.name = 'App window'; app.resize(560, 340); app.cornerRadius = 12; app.fills = [solid('#FFFFFF')]; f.appendChild(app); app.x = 170; app.y = 90;
  const tip = K.box('HORIZONTAL', 'Note field', { itemSpacing: 8, paddingLeft: 12, paddingRight: 12, paddingTop: 8, paddingBottom: 8 }); tip.cornerRadius = 10; tip.fills = [K.F('panel')];
  tip.appendChild(await K.txt('NOTE: pick the clinic first, then the doctor', 'body', K.T.primary)); f.appendChild(tip); tip.x = 250; tip.y = 450;
  const note = await K.txt('A thin red border around the whole screen while she watches (max 15 min). Typed text is never recorded.', 'cap', K.T.primary, 360);
  f.appendChild(note); note.x = 24; note.y = 40;
  return f;
}
