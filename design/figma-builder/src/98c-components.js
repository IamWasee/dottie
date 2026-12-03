// Reusable components (brief §9 "Components to build once") as Figma component sets with variants,
// made from the same kit the screens use. Lands in "Components · Home kit" on the Components page.

async function buildComponents() {
  const ctx = await homeContext();
  const K = kitFor(ctx, 'light');
  const section = await freshSection('Components', 'Components · Home kit');
  const sets = [];
  async function set(name, variants) {
    const comps = [];
    for (const [vname, make] of variants) {
      const n = await make();
      const c = figma.createComponentFromNode(n); c.name = vname; comps.push(c);
    }
    const s = figma.combineAsVariants(comps, section); s.name = name;
    s.layoutMode = 'HORIZONTAL'; s.layoutWrap = 'WRAP'; s.itemSpacing = 16; s.counterAxisSpacing = 16;
    s.paddingLeft = s.paddingRight = s.paddingTop = s.paddingBottom = 20; s.primaryAxisSizingMode = 'FIXED'; s.counterAxisSizingMode = 'AUTO';
    s.resize(Math.min(900, Math.max(200, comps.reduce((w, c) => w + c.width + 16, 40))), s.height);
    s.cornerRadius = 12; s.fills = [K.C('background')]; s.strokes = [K.C('borderSubtle')];
    sets.push(s); return s;
  }

  // Buttons: every kind with hover and pressed.
  const btnVariants = [];
  for (const kind of ['Primary', 'Secondary', 'Destructive', 'Plain']) for (const st of ['Default', 'Hover', 'Pressed']) {
    btnVariants.push(['Kind=' + kind + ', State=' + st, async () => {
      const b = await K.button(kind === 'Destructive' ? 'Delete' : kind === 'Primary' ? 'Continue' : 'Cancel', kind.toLowerCase());
      if (st !== 'Default') {
        if (kind === 'Primary') { b.fills = [K.C('accentHover')]; if (st === 'Pressed') b.opacity = 0.85; }
        else b.fills = [K.C(st === 'Hover' ? 'surface3' : 'surface4')];
      }
      return b;
    }]);
  }
  for (const st of ['Default', 'Hover', 'Pressed']) btnVariants.push(['Kind=Icon only, State=' + st, async () => { const b = K.iconButton('more', 'More'); if (st !== 'Default') b.fills = [K.C(st === 'Hover' ? 'surface3' : 'surface4')]; return b; }]);
  await set('Button', btnVariants);

  await set('Chip', [['Selected=Off', () => K.chip('Working', false)], ['Selected=On', () => K.chip('Working', true)]]);
  await set('Badge', [['Tone=Neutral', () => K.badge('New', null)], ['Tone=Premium', () => K.badge('Premium', 'premium')], ['Tone=Warning', () => K.badge('Needs setup', 'warning')], ['Tone=Success', () => K.badge('Connected', 'success')]]);
  await set('Toggle', [['State=Off', async () => K.toggle(false)], ['State=On', async () => K.toggle(true)]]);

  // Sidebar item: default, hover, selected, with a badge count.
  async function sideItem(label, st, count) {
    const it = K.fixed(K.box('HORIZONTAL', 'Sidebar item', { itemSpacing: 8, paddingLeft: 8, paddingRight: 8 }), 196, 30);
    it.counterAxisAlignItems = 'CENTER'; it.cornerRadius = 6;
    if (st === 'Hover') it.fills = [K.C('surface2')]; if (st === 'Selected') it.fills = [K.C('accentSubtle')];
    it.appendChild(K.icon('dots', 16, st === 'Selected' ? K.C('accentText') : K.T.secondary));
    const t = await K.txt(label, st === 'Selected' ? 'bodyE' : 'body', st === 'Selected' ? K.C('accentText') : K.T.primary); it.appendChild(t); t.layoutGrow = 1;
    if (count) { const b = K.box('HORIZONTAL', 'Count', { paddingLeft: 6, paddingRight: 6 }); b.cornerRadius = 8; b.fills = [K.C('surface3')]; b.appendChild(await K.txt(count, 'capE', K.T.secondary)); it.appendChild(b); }
    return it;
  }
  await set('Sidebar item', [['State=Default', () => sideItem('Dots', 'Default')], ['State=Hover', () => sideItem('Dots', 'Hover')],
    ['State=Selected', () => sideItem('Dots', 'Selected')], ['State=With badge', () => sideItem('Dots', 'Default', '3')]]);

  // Message bubble.
  async function bubble(kind) {
    const b = K.box('VERTICAL', 'Bubble', { itemSpacing: 8, paddingLeft: 12, paddingRight: 12, paddingTop: 8, paddingBottom: 8 }); b.cornerRadius = 14;
    const you = kind === 'User';
    b.fills = [you ? K.C('accent') : K.C('surface2')];
    b.appendChild(await K.txt(you ? 'Open my invoices folder' : 'Opened Documents › Invoices.', 'body', you ? solid('#FFFFFF') : K.T.primary, 260));
    if (kind === 'Dottie with action tag') b.appendChild(await actionTag(K, 'opened', 'Opened Finder'));
    if (kind === 'With picture') { const p = figma.createRectangle(); p.name = 'Picture'; p.resize(200, 120); p.cornerRadius = 8; p.fills = [K.C('surface4')]; b.insertChild(0, p); }
    return b;
  }
  await set('Message bubble', ['User', 'Dottie', 'Dottie with action tag', 'With picture'].map(k => ['Kind=' + k, () => bubble(k)]));

  // Checklist row.
  async function check(st) {
    const r = K.box('HORIZONTAL', 'Checklist row', { itemSpacing: 10 }); r.counterAxisAlignItems = 'CENTER';
    r.appendChild(K.icon(st === 'Done' ? 'doneCircle' : st === 'In progress' ? 'working' : 'todoCircle', 16, st === 'Done' ? K.C('success') : st === 'In progress' ? K.C('accentText') : K.T.tertiary));
    r.appendChild(await K.txt('Match invoices to bank lines', st === 'In progress' ? 'bodyE' : 'body', st === 'Not started' ? K.T.tertiary : K.T.primary));
    if (st === 'Done · expanded') r.appendChild(await K.txt('14 matched · Unmatched.csv', 'cap', K.T.tertiary));
    return r;
  }
  await set('Checklist row', ['Done', 'Done · expanded', 'In progress', 'Not started'].map(s => ['State=' + s, () => check(s)]));

  // Permission row.
  async function perm(st) {
    const r = K.fixed(K.box('HORIZONTAL', 'Permission row', { itemSpacing: 10, paddingLeft: 12, paddingRight: 12 }), 460, 44); r.counterAxisAlignItems = 'CENTER';
    r.cornerRadius = 8; r.fills = [K.C('surface1')];
    const t = await K.txt('Screen Recording', 'body', K.T.primary); r.appendChild(t); t.layoutGrow = 1;
    if (st === 'Granted') { r.appendChild(K.icon('doneCircle', 14, K.C('success'))); r.appendChild(await K.txt('Allowed', 'body', K.T.secondary)); }
    else if (st === 'Missing') { r.appendChild(await K.txt('Off', 'bodyE', K.C('warningText'))); r.appendChild(await K.button('Open System Settings', 'secondary')); }
    else r.appendChild(await K.txt('Not asked yet', 'body', K.T.tertiary));
    return r;
  }
  await set('Permission row', ['Granted', 'Missing', 'Not asked'].map(s => ['State=' + s, () => perm(s)]));

  // Banner.
  async function banner(kind) {
    const b = K.box('HORIZONTAL', 'Banner', { itemSpacing: 8, paddingLeft: 12, paddingRight: 12, paddingTop: 8, paddingBottom: 8 }); b.counterAxisAlignItems = 'CENTER'; b.cornerRadius = 8;
    const [ic, text, paint] = { Offline: ['wifiOff', 'Offline. I can still open apps and control music.', K.T.secondary], Error: ['alert', 'Couldn’t reach the model. Retrying in 10 s.', K.C('destructiveText')], Info: ['info', 'A new version is ready. It installs when you quit.', K.C('accentText')] }[kind];
    b.fills = [K.C('surface2')]; b.appendChild(K.icon(ic, 15, paint)); b.appendChild(await K.txt(text, 'body', paint)); return b;
  }
  await set('Banner', ['Offline', 'Error', 'Info'].map(k => ['Kind=' + k, () => banner(k)]));

  // Plan badge + usage meter.
  async function plan(st) {
    const p = K.box('VERTICAL', 'Plan badge', { itemSpacing: 6, paddingLeft: 10, paddingRight: 10, paddingTop: 8, paddingBottom: 8 }); p.cornerRadius = 8; p.fills = [K.C('surface1')];
    p.appendChild(await K.badge(st === 'Premium' ? 'Premium' : 'Free', st === 'Premium' ? 'premium' : null));
    if (st !== 'Premium') {
      const used = { Free: 0.3, 'Near limit': 0.8, 'At limit': 1 }[st];
      const tr = figma.createFrame(); tr.name = 'Meter'; tr.resize(160, 6); tr.cornerRadius = 3; tr.fills = [K.C('surface3')];
      const f = figma.createRectangle(); f.resize(Math.round(160 * used), 6); f.cornerRadius = 3; f.fills = [st === 'Free' ? K.C('accent') : st === 'Near limit' ? K.C('warning') : K.C('destructive')]; tr.appendChild(f);
      p.appendChild(tr); p.appendChild(await K.txt(st === 'At limit' ? 'Screen jobs used up · resets at midnight' : Math.round(used * 10) + ' of 10 screen jobs today', 'cap', st === 'At limit' ? K.C('destructiveText') : K.T.tertiary));
    }
    return p;
  }
  await set('Plan badge + usage meter', ['Free', 'Premium', 'Near limit', 'At limit'].map(s => ['State=' + s, () => plan(s)]));

  // Dot tile: 6 states at 40 and 24 pt (float colours).
  const FK = kitFor(ctx, 'float');
  const tiles = [];
  for (const size of [40, 24]) for (const st of ['default', 'working', 'needs you', 'done', 'failed', 'paused'])
    tiles.push(['Size=' + size + ', State=' + st, async () => dotTile(FK, 1, st, size)]);
  const ts = await set('Dot tile', tiles); ts.fills = [FK.F('panel')];

  let y = 64;
  for (const s of sets) { s.x = 40; s.y = y; y += s.height + 40; }
  section.resizeWithoutConstraints(980, y + 40);
  return 'Components built: ' + sets.length + ' sets (buttons, chips, badges, toggles, sidebar items, bubbles, checklist rows, permission rows, banners, plan badges, Dot tiles)';
}
