// States every screen needs (brief §8), one pattern card each, plus the hand-over assets (§10):
// the 18 pt template menu bar icon and the Dot logo size sheet (16 / 24 / 40 / 64 pt).

async function buildStatesAndAssets() {
  const ctx = await homeContext();
  const K = kitFor(ctx, 'light');
  const ss = await freshSection('Screens', 'States · patterns');
  const cards = [];
  for (const [name, when, build] of STATE_PATTERNS) cards.push(await stateCard(K, name, when, build));
  layoutInSection(ss, cards, 4);

  const as = await freshSection('Components', 'Assets');
  layoutInSection(as, [await menuBarIcon(K), await logoSizeSheet(kitFor(ctx, 'float'))], 2);
  return 'States (' + cards.length + ' patterns) and assets (menu bar icon, logo sizes) built';
}

async function stateCard(K, name, when, build) {
  const { C, T, box, txt } = K;
  const f = box('VERTICAL', 'State/' + name, { itemSpacing: 14, paddingLeft: 20, paddingRight: 20, paddingTop: 18, paddingBottom: 20 });
  f.resize(420, 100); f.counterAxisSizingMode = 'FIXED'; f.cornerRadius = 12; f.fills = [C('background')]; f.strokes = [C('borderSubtle')];
  const h = box('VERTICAL', 'Heading', { itemSpacing: 2 }); f.appendChild(h);
  h.appendChild(await txt(name, 'head', T.primary)); h.appendChild(await txt(when, 'cap', T.tertiary, 380));
  const demo = box('VERTICAL', 'Pattern', { itemSpacing: 10, paddingLeft: 14, paddingRight: 14, paddingTop: 14, paddingBottom: 14 });
  demo.cornerRadius = 10; demo.fills = [C('surface1')]; f.appendChild(demo); demo.layoutSizingHorizontal = 'FILL';
  await build(K, demo);
  return f;
}
async function rowOf(K, parent, nodes, name) {
  const r = K.box('HORIZONTAL', name || 'Row', { itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER'; parent.appendChild(r);
  for (const n of nodes) r.appendChild(await n); return r;
}
function redButton(K, label) {
  return (async () => { const b = await K.button(label, 'primary'); b.name = 'Button/' + label + ' (destructive)'; b.fills = [K.C('destructive')]; return b; })();
}

const STATE_PATTERNS = [
  ['Empty', 'New user, nothing yet', async (K, d) => {
    d.counterAxisAlignItems = 'CENTER'; d.appendChild(K.eyes(40, 12));
    d.appendChild(await K.txt('Show me how you do something and I’ll remember it.', 'body', K.T.primary, 300));
    await rowOf(K, d, [K.button('Watch me', 'primary', 'record')]);
    await rowOf(K, d, [K.chip('Export as PDF', false), K.chip('Add a patient', false), K.chip('Book a room', false)]);
  }],
  ['Loading', 'Waiting on a model or the network', async (K, d) => {
    for (const w of [300, 240, 270]) { const r = figma.createRectangle(); r.name = 'Placeholder'; r.resize(w, 10); r.cornerRadius = 4; r.fills = [K.C('surface3')]; d.appendChild(r); }
    d.appendChild(await K.txt('Thinking dots in the notch; grey placeholders in Home; a spinner only on the ✱ checklist step.', 'cap', K.T.tertiary, 340));
  }],
  ['Long-running', 'Screen jobs and Dots that take minutes', async (K, d) => {
    d.appendChild(await K.txt('Filing invoices · step 4 of 7 · 6 min', 'bodyE', K.T.primary));
    const tr = figma.createFrame(); tr.name = 'Progress'; tr.resize(340, 6); tr.cornerRadius = 3; tr.fills = [K.C('surface3')];
    const fl = figma.createRectangle(); fl.resize(194, 6); fl.cornerRadius = 3; fl.fills = [K.C('accent')]; tr.appendChild(fl); d.appendChild(tr);
    await rowOf(K, d, [K.button('Stop', 'secondary', 'stop')]);
  }],
  ['Needs you', 'A question or an approval', async (K, d) => {
    d.strokes = [K.C('warning')];
    d.appendChild(await K.txt('Send this email from Mail?', 'bodyE', K.T.primary));
    d.appendChild(await K.txt('On the dock: an orange badge. In another app: a Mac notification.', 'cap', K.T.tertiary, 340));
    await rowOf(K, d, [K.button('Allow', 'primary'), K.button('Always allow', 'secondary'), K.button('Not now', 'plain')]);
  }],
  ['Error', 'Network down, model failed, a job stopped', async (K, d) => {
    await rowOf(K, d, [Promise.resolve(K.icon('alert', 16, K.C('destructiveText'))), K.txt('Couldn’t finish adding patients', 'bodyE', K.T.primary)]);
    d.appendChild(await K.txt('OpenEMR signed me out. 5 of 10 are saved; the rest are in Remaining.csv.', 'body', K.T.secondary, 340));
    await rowOf(K, d, [K.button('Retry', 'primary', 'repeat')]);
  }],
  ['Offline', 'No internet', async (K, d) => {
    await rowOf(K, d, [Promise.resolve(K.icon('wifiOff', 15, K.T.secondary)), K.txt('Offline. I can still open apps and control music.', 'body', K.T.secondary, 300)], 'Banner/Offline');
  }],
  ['Permission missing', 'A macOS permission is off', async (K, d) => {
    await rowOf(K, d, [Promise.resolve(K.icon('lock', 16, K.C('warningText'))), K.txt('Screen Recording is off', 'bodyE', K.T.primary)]);
    d.appendChild(await K.txt('I need it to see your screen. If Accessibility or Screen Recording is off, this becomes a blocking screen.', 'cap', K.T.tertiary, 340));
    await rowOf(K, d, [K.button('Open System Settings', 'secondary')]);
  }],
  ['Limit reached', 'A Free plan cap is hit', async (K, d) => {
    d.appendChild(await K.txt('You’ve used today’s screen jobs', 'bodyE', K.T.primary));
    d.appendChild(await K.txt('Resets at midnight, in 6 h 12 min.', 'body', K.T.secondary));
    await rowOf(K, d, [K.button('Upgrade', 'primary'), K.button('Not now', 'plain')]);
  }],
  ['Locked (Premium)', 'A Free user taps a Premium feature', async (K, d) => {
    d.counterAxisAlignItems = 'CENTER';
    for (const w of [320, 280]) { const r = figma.createRectangle(); r.name = 'Faded preview'; r.resize(w, 12); r.cornerRadius = 4; r.fills = [K.C('surface3')]; r.opacity = 0.5; d.appendChild(r); }
    d.appendChild(K.icon('lock', 22, K.C('accentText')));
    d.appendChild(await K.txt('Dots are part of Premium', 'bodyE', K.T.primary));
    await rowOf(K, d, [K.button('Upgrade to Premium', 'primary')]);
  }],
  ['Screen locked', 'The Mac locks during a job', async (K, d) => {
    await rowOf(K, d, [Promise.resolve(K.icon('lock', 16, K.T.secondary)), K.txt('Waiting for you to unlock', 'bodyE', K.T.primary)]);
    d.appendChild(await K.txt('Adding patients · paused at round 4 of 10. I’ll carry on when you’re back.', 'cap', K.T.tertiary, 340));
  }],
  ['Risky action', 'Buy, send, post, delete', async (K, d) => {
    d.appendChild(await K.txt('Click “Pay £48.00” in Safari?', 'bodyE', K.T.primary));
    d.appendChild(await K.txt('Names the exact button and app. Always stops, even with Always allow.', 'cap', K.T.tertiary, 340));
    await rowOf(K, d, [K.button('Allow', 'primary'), K.button('Deny', 'secondary')]);
  }],
  ['Private field', 'A password or card number', async (K, d) => {
    d.appendChild(await K.txt('You type this part', 'bodyE', K.T.primary));
    const fld = K.fixed(K.box('HORIZONTAL', 'Secure field', { paddingLeft: 10 }), 260, 28); fld.counterAxisAlignItems = 'CENTER'; fld.cornerRadius = 6;
    fld.fills = [K.C('background')]; fld.strokes = [K.C('accent')]; fld.appendChild(await K.txt('••••••••', 'body', K.T.primary)); d.appendChild(fld);
    d.appendChild(await K.txt('Dottie never types passwords or card numbers. She waits, then carries on.', 'cap', K.T.tertiary, 340));
  }],
  ['Destructive confirm', 'Forget an app, delete a Dot, clear history', async (K, d) => {
    d.counterAxisAlignItems = 'CENTER'; d.fills = [K.C('background')]; d.cornerRadius = 12;
    d.appendChild(K.icon('alert', 28, K.C('warningText')));
    d.appendChild(await K.txt('Forget OpenEMR?', 'bodyE', K.T.primary));
    d.appendChild(await K.txt('Dottie forgets the 12 tasks she learned in it. This can’t be undone.', 'cap', K.T.secondary, 260));
    await rowOf(K, d, [K.button('Cancel', 'secondary'), redButton(K, 'Forget')]);
  }],
  ['Update required', 'An old version after launch', async (K, d) => {
    d.counterAxisAlignItems = 'CENTER'; d.appendChild(K.eyes(40, 12));
    d.appendChild(await K.txt('Update Dottie to keep going', 'bodyE', K.T.primary));
    d.appendChild(await K.txt('This version no longer works. It takes about a minute.', 'cap', K.T.secondary));
    await rowOf(K, d, [K.button('Update Dottie', 'primary', 'download')]);
  }]
];

// Template image: one colour, macOS tints it for light and dark menu bars.
const MENUBAR_SVG = '<path d="M3 2v12.5l3.3-3.1 2.4 5.1 2.1-1-2.4-5H13z" fill="#000"/><circle cx="14.6" cy="13.8" r="2.6" fill="#000"/>';
async function menuBarIcon(K) {
  const f = K.box('VERTICAL', 'Menu bar icon · template', { itemSpacing: 18, paddingLeft: 28, paddingRight: 28, paddingTop: 24, paddingBottom: 24 });
  f.cornerRadius = 12; f.fills = [K.C('background')]; f.strokes = [K.C('borderSubtle')];
  f.appendChild(await K.txt('Menu bar icon · 18 pt template (cursor + dot)', 'head', K.T.primary));
  const comp = figma.createComponent(); comp.name = 'Menu bar icon'; comp.resize(18, 18); comp.fills = [];
  const g = svgNode(18, 18, MENUBAR_SVG, 'Glyph'); comp.appendChild(g);
  comp.description = 'Export as a template PDF or SVG at 18 pt (and @2x). Pure black on transparent; macOS tints it.';
  const big = K.box('HORIZONTAL', 'Preview', { itemSpacing: 24 }); big.counterAxisAlignItems = 'CENTER'; f.appendChild(big);
  big.appendChild(comp);
  const x8 = svgNode(144, 144, '<g transform="scale(8)">' + MENUBAR_SVG + '</g>', 'Preview 8×'); big.appendChild(x8);
  for (const dark of [false, true]) {
    const bar = K.fixed(K.box('HORIZONTAL', 'Menu bar ' + (dark ? 'dark' : 'light'), { itemSpacing: 14, paddingLeft: 14 }), 360, 24);
    bar.counterAxisAlignItems = 'CENTER'; bar.fills = [solid(dark ? '#1C1C1E' : '#ECECEC')];
    const ic = svgNode(18, 18, MENUBAR_SVG.replace(/#000/g, dark ? '#FFFFFF' : '#000000'), 'Icon'); bar.appendChild(ic);
    for (const s of ['Wi-Fi', '100%', 'Wed 4 Dec 9:41']) bar.appendChild(await K.txt(s, 'cap', solid(dark ? '#FFFFFF' : '#1D1D1F')));
    f.appendChild(bar);
  }
  return f;
}

async function logoSizeSheet(K) {
  const f = K.box('VERTICAL', 'Dot logos · size sheet', { itemSpacing: 20, paddingLeft: 28, paddingRight: 28, paddingTop: 24, paddingBottom: 28 });
  f.cornerRadius = 14; f.fills = [K.F('panel')];
  f.appendChild(await K.txt('Dot logos at 16, 24, 40 and 64 pt', 'head', K.T.primary));
  const combos = [[0, 'coral'], [4, 'sky'], [9, 'mint'], [13, 'violet'], [6, 'amber'], [16, 'pink'], [11, 'teal'], [18, 'lime']];
  for (const size of [64, 40, 24, 16]) {
    const r = K.box('HORIZONTAL', 'Size ' + size, { itemSpacing: Math.max(10, size / 2) }); r.counterAxisAlignItems = 'CENTER'; f.appendChild(r);
    const l = await K.txt(size + ' pt', 'cap', K.T.secondary, 44); r.appendChild(l);
    for (const [sh, fam] of combos) r.appendChild(K.dotLogo(size, sh, fam));
  }
  f.appendChild(await K.txt('Below 24 pt the glyph keeps its shape but loses fine detail; check each shape at 16 pt before shipping.', 'cap', K.T.tertiary, 520));
  return f;
}
