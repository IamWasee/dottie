// Conversation sections, part 2: Notes and drawings (cards with previews) and Connections
// (services, Claude account for Dots, phone pairing). Built by buildConversationSections.

// Drawing previews follow the brief's drawing style: white board, grey pens, one colour for meaning.
const PREVIEWS = {
  curve: '<path d="M30 100H170M30 100V20" stroke="#8E8E93" stroke-width="2" stroke-linecap="round"/><path d="M34 96C80 94 120 80 160 28" stroke="#0066CC" stroke-width="3" stroke-linecap="round"/><path d="M34 96C80 92 120 86 160 70" stroke="#8E8E93" stroke-width="2" stroke-dasharray="4 5" stroke-linecap="round"/>',
  cell: '<ellipse cx="100" cy="62" rx="70" ry="44" stroke="#8E8E93" stroke-width="2"/><circle cx="92" cy="60" r="16" stroke="#0066CC" stroke-width="3"/><path d="M128 44c8 4 10 12 4 18M60 80c6-6 14-6 18 0" stroke="#8E8E93" stroke-width="2" stroke-linecap="round"/>',
  leaf: '<path d="M40 96C40 50 80 26 150 26C150 80 110 100 40 96z" stroke="#8E8E93" stroke-width="2"/><path d="M40 96L130 40" stroke="#8E8E93" stroke-width="2"/><path d="M150 10l12 10M168 34l-14 2" stroke="#0066CC" stroke-width="3" stroke-linecap="round"/>',
  triangle: '<path d="M40 100H150V30z" stroke="#8E8E93" stroke-width="2" stroke-linejoin="round"/><path d="M138 100v-12h12" stroke="#8E8E93" stroke-width="2"/><path d="M40 100L150 30" stroke="#0066CC" stroke-width="3" stroke-linecap="round"/>',
  pie: '<circle cx="100" cy="62" r="42" stroke="#8E8E93" stroke-width="2"/><path d="M100 62V20A42 42 0 0 1 142 62z" fill="#0066CC" fill-opacity="0.18" stroke="#0066CC" stroke-width="3" stroke-linejoin="round"/><path d="M100 62H58" stroke="#8E8E93" stroke-width="2"/>'
};

const NOTE_CARDS = [
  // [title, kind, meta, preview (drawing) or null (note), group]
  ['Compound interest', 'Drawing', '6 steps · 11:05', 'curve', 'Today'],
  ['Saturday shopping', 'Note', '3 items · 10:42', null, 'Today'],
  ['How a plant cell works', 'Drawing', '9 steps · 9:20', 'cell', 'Today'],
  ['Photosynthesis', 'Drawing', '7 steps · Yesterday', 'leaf', 'Earlier'],
  ['Q3 sales, rough notes', 'Note', '2 pages · Yesterday', null, 'Earlier'],
  ['Pythagoras’ theorem', 'Drawing', '5 steps · 1 Dec', 'triangle', 'Earlier'],
  ['Team meeting, 2 Dec', 'Note', '1 page · 2 Dec', null, 'Earlier'],
  ['Fractions', 'Drawing', '4 steps · 29 Nov', 'pie', 'Earlier']
];

async function notesWindow(K) {
  const { C, T, box, txt, icon } = K;
  const H = await K.homeWindow('Notes and drawings · ' + (K.isDark ? 'Dark' : 'Light'), 'Notes and drawings', 'Notes and drawings');
  const { win, MX, MW } = H;
  H.tools.appendChild(await K.segmented(['All', 'Notes', 'Drawings'], 0));
  H.tools.appendChild(K.iconButton('search', 'Search')); H.placeTools();
  const body = figma.createFrame(); body.name = 'Page'; body.resize(MW, 720 - H.top); body.fills = []; body.clipsContent = true;
  win.appendChild(body); body.x = MX; body.y = H.top;
  const col = box('VERTICAL', 'Content', { itemSpacing: 14, paddingLeft: 24, paddingRight: 24, paddingTop: 18, paddingBottom: 24 });
  col.resize(MW, 100); col.counterAxisSizingMode = 'FIXED'; col.primaryAxisSizingMode = 'AUTO'; body.appendChild(col);
  const gap = 16, cw = (MW - 48 - gap * 3) / 4;

  async function card(title, kind, meta, preview, hovered) {
    const c = box('VERTICAL', (kind === 'Drawing' ? 'Drawing card/' : 'Note card/') + title + (hovered ? ' (hover)' : ''), { itemSpacing: 8 });
    c.resize(cw, 100); c.counterAxisSizingMode = 'FIXED'; c.primaryAxisSizingMode = 'AUTO';
    const pv = figma.createFrame(); pv.name = 'Preview'; pv.resize(cw, 124); pv.cornerRadius = 10; pv.clipsContent = true;
    pv.strokes = [hovered ? C('accent') : C('borderSubtle')]; if (hovered) pv.strokeWeight = 2;
    if (preview) {
      pv.fills = [solid('#FFFFFF')];
      const art = figma.createNodeFromSvg('<svg width="200" height="124" viewBox="0 0 200 124" fill="none">' + PREVIEWS[preview] + '</svg>');
      art.fills = []; pv.appendChild(art); art.x = (cw - 200) / 2;
    } else {
      pv.fills = [C('surface1')];
      const lines = box('VERTICAL', 'Note lines', { itemSpacing: 7, paddingLeft: 14, paddingTop: 16 }); pv.appendChild(lines);
      const t = await txt(title, 'capE', T.primary); lines.appendChild(t);
      for (const w of [0.7, 0.85, 0.55, 0.75]) { const r = figma.createRectangle(); r.resize(Math.round((cw - 28) * w), 5); r.cornerRadius = 2.5; r.fills = [C('surface3')]; lines.appendChild(r); }
    }
    if (hovered) {
      const more = box('HORIZONTAL', 'Hover actions'); more.cornerRadius = 7; more.fills = [C('background')]; more.strokes = [C('borderSubtle')];
      more.appendChild(K.iconButton('more', 'Rename, export, delete')); pv.appendChild(more); more.x = cw - 36; more.y = 8;
    }
    c.appendChild(pv);
    const tt = await txt(title, 'bodyE', T.primary, cw); c.appendChild(tt);
    const m = box('HORIZONTAL', 'Meta', { itemSpacing: 6 }); m.counterAxisAlignItems = 'CENTER'; c.appendChild(m);
    m.appendChild(icon(kind === 'Drawing' ? 'sparkle' : 'notes', 12, T.tertiary));
    m.appendChild(await txt(kind + ' · ' + meta, 'cap', T.tertiary));
    return c;
  }
  for (const g of ['Today', 'Earlier']) {
    col.appendChild(await txt(g, 'bodyE', T.primary));
    const grid = box('HORIZONTAL', 'Grid/' + g, { itemSpacing: gap, counterAxisSpacing: 20 }); grid.layoutWrap = 'WRAP';
    col.appendChild(grid); grid.layoutSizingHorizontal = 'FILL';
    for (const [title, kind, meta, preview, group] of NOTE_CARDS) {
      if (group === g) grid.appendChild(await card(title, kind, meta, preview, title === 'How a plant cell works'));
    }
  }
  return win;
}

// A made-up QR-style pattern for the phone pairing card (not a scannable code).
function fakeQR(size) {
  const n = 25, cell = size / n; let seed = 7; const rand = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
  const finder = (r, c) => [[0, 0], [0, n - 7], [n - 7, 0]].some(([fr, fc]) => r >= fr && r < fr + 7 && c >= fc && c < fc + 7);
  let d = '';
  for (let r = 0; r < n; r++) for (let c = 0; c < n; c++) {
    if (finder(r, c)) continue;
    if (rand() > 0.52) d += 'M' + (c * cell) + ' ' + (r * cell) + 'h' + cell + 'v' + cell + 'h-' + cell + 'z';
  }
  for (const [fr, fc] of [[0, 0], [0, n - 7], [n - 7, 0]]) {
    const x = fc * cell, y = fr * cell, s7 = 7 * cell, s5 = 5 * cell, s3 = 3 * cell;
    d += 'M' + x + ' ' + y + 'h' + s7 + 'v' + s7 + 'h-' + s7 + 'z' + 'M' + (x + cell) + ' ' + (y + cell) + 'v' + s5 + 'h' + s5 + 'v-' + s5 + 'z';
    d += 'M' + (x + 2 * cell) + ' ' + (y + 2 * cell) + 'h' + s3 + 'v' + s3 + 'h-' + s3 + 'z';
  }
  const q = figma.createNodeFromSvg('<svg width="' + size + '" height="' + size + '" viewBox="0 0 ' + size + ' ' + size + '"><path fill-rule="evenodd" d="' + d + '" fill="#111111"/></svg>');
  q.name = 'Pairing code (illustration)'; q.fills = [];
  return q;
}

async function connectionsWindow(K) {
  const { C, T, box, txt, icon } = K;
  const H = await K.homeWindow('Connections · ' + (K.isDark ? 'Dark' : 'Light'), 'Connections', 'Connections');
  const { win, MX, MW } = H;
  H.tools.appendChild(await K.button('Find more in Skills', 'plain', 'skills')); H.placeTools();
  const body = figma.createFrame(); body.name = 'Page'; body.resize(MW, 720 - H.top); body.fills = []; body.clipsContent = true;
  win.appendChild(body); body.x = MX; body.y = H.top;
  const CW = 640;
  const col = box('VERTICAL', 'Content', { itemSpacing: 20, paddingTop: 20, paddingBottom: 24 });
  col.resize(CW, 100); col.counterAxisSizingMode = 'FIXED'; col.primaryAxisSizingMode = 'AUTO'; body.appendChild(col); col.x = (MW - CW) / 2;

  async function group(title, sub) {
    const g = box('VERTICAL', 'Group/' + title, { itemSpacing: 6 }); col.appendChild(g); g.layoutSizingHorizontal = 'FILL';
    g.appendChild(await txt(title, 'bodyE', T.primary));
    if (sub) g.appendChild(await txt(sub, 'cap', T.tertiary));
    const rows = box('VERTICAL', 'Rows'); rows.cornerRadius = 10; rows.fills = [C('surface1')]; rows.strokes = [C('borderSubtle')]; rows.clipsContent = true;
    g.appendChild(rows); rows.layoutSizingHorizontal = 'FILL';
    return rows;
  }
  async function service(rows, name, fam, connected, detail) {
    if (rows.children.length) { const d = K.rule(10, 1); rows.appendChild(d); d.layoutSizingHorizontal = 'FILL'; }
    const r = box('HORIZONTAL', 'Connection/' + name, { itemSpacing: 12, paddingLeft: 12, paddingRight: 12, paddingTop: 10, paddingBottom: 10 });
    r.counterAxisAlignItems = 'CENTER'; rows.appendChild(r); r.layoutSizingHorizontal = 'FILL';
    const logo = K.fixed(box('HORIZONTAL', 'Logo (placeholder)'), 32, 32); logo.cornerRadius = 8; logo.primaryAxisAlignItems = 'CENTER'; logo.counterAxisAlignItems = 'CENTER';
    const v = K.dotVar(fam, 4); logo.fills = [v ? bindPaint(v) : C('accent')]; logo.appendChild(await txt(name[0], 'bodyE', solid('#FFFFFF'))); r.appendChild(logo);
    const tc = box('VERTICAL', 'Text', { itemSpacing: 2 }); r.appendChild(tc); tc.layoutGrow = 1;
    tc.appendChild(await txt(name, 'bodyE', T.primary));
    const st = box('HORIZONTAL', 'Status', { itemSpacing: 5 }); st.counterAxisAlignItems = 'CENTER'; tc.appendChild(st);
    st.appendChild(K.statusDot(connected ? 'done' : 'idle', 6)); st.appendChild(await txt(connected ? detail : 'Not connected', 'cap', T.tertiary));
    r.appendChild(await K.button(connected ? 'Disconnect' : 'Connect', connected ? 'secondary' : 'primary'));
  }

  const apps = await group('Apps and services', 'Dottie and your Dots can read and act in these. You sign in on the service’s own page.');
  await service(apps, 'Notion', 'sky', true, 'Connected · Sam’s workspace');
  await service(apps, 'Google Drive', 'amber', true, 'Connected · sam@example.com');
  await service(apps, 'GitHub', 'indigo', false);
  await service(apps, 'Slack', 'violet', false);

  const claude = await group('Claude account for Dots');
  await service(claude, 'Claude', 'coral', true, 'Connected · Dots run on this account');

  const ph = box('VERTICAL', 'Group/Phone', { itemSpacing: 6 }); col.appendChild(ph); ph.layoutSizingHorizontal = 'FILL';
  ph.appendChild(await txt('Phone', 'bodyE', T.primary));
  ph.appendChild(await txt('Pair Telegram to ask Dottie things and answer her questions when you’re away from the Mac.', 'cap', T.tertiary));
  const pair = box('HORIZONTAL', 'Telegram pairing', { itemSpacing: 20, paddingLeft: 16, paddingRight: 16, paddingTop: 16, paddingBottom: 16 });
  pair.cornerRadius = 10; pair.fills = [C('surface1')]; pair.strokes = [C('borderSubtle')]; ph.appendChild(pair); pair.layoutSizingHorizontal = 'FILL';
  const qrBox = K.fixed(box('HORIZONTAL', 'Code'), 132, 132); qrBox.cornerRadius = 8; qrBox.fills = [solid('#FFFFFF')];
  qrBox.primaryAxisAlignItems = 'CENTER'; qrBox.counterAxisAlignItems = 'CENTER'; qrBox.appendChild(fakeQR(112)); pair.appendChild(qrBox);
  const steps = box('VERTICAL', 'Steps', { itemSpacing: 8 }); pair.appendChild(steps); steps.layoutGrow = 1;
  for (const [i, s] of [['1', 'Open Telegram on your phone'], ['2', 'Scan this code with the camera'], ['3', 'Send “hi” to Dottie']]) {
    const r = box('HORIZONTAL', 'Step ' + i, { itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER'; steps.appendChild(r);
    const n = K.fixed(box('HORIZONTAL', 'Number'), 20, 20); n.cornerRadius = 10; n.fills = [C('surface3')]; n.primaryAxisAlignItems = 'CENTER'; n.counterAxisAlignItems = 'CENTER';
    n.appendChild(await txt(i, 'capE', T.secondary)); r.appendChild(n); r.appendChild(await txt(s, 'body', T.primary));
  }
  const wait = box('HORIZONTAL', 'Waiting', { itemSpacing: 6, paddingTop: 4 }); wait.counterAxisAlignItems = 'CENTER'; steps.appendChild(wait);
  wait.appendChild(icon('working', 14, C('accentText'))); wait.appendChild(await txt('Waiting for your phone…', 'cap', T.secondary));
  return win;
}
