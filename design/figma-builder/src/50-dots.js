// Home window → Dots page (brief §4 and §5): list of Dots, a Dot's Activity tab, the Free-plan
// locked state and the New Dot sheet. Lands in "Home · Dots" on the Screens page.

const DOT_LIST = [
  // [name, shape, family, state, last line, time]
  ['Kiki-03', 1, 'coral', 'needs', 'Waiting for your OK to email Acme Ltd', '6 min'],
  ['Bibi-12', 4, 'sky', 'working', 'Reading supplier PDFs, 18 of 40 done', '12 min'],
  ['Momo-7', 9, 'mint', 'working', 'Sorting Downloads into folders', '3 min'],
  ['Zuzu-21', 13, 'violet', 'done', 'Weekly research digest is ready', '9:40'],
  ['Pip-4', 6, 'amber', 'done', 'Renamed 212 photos by date', 'Yesterday'],
  ['Tako-9', 16, 'pink', 'failed', 'Couldn’t sign in to Shopify', 'Yesterday'],
  ['Rara-2', 11, 'teal', 'idle', 'Every Monday at 9:00, next in 3 days', 'Mon'],
  ['Nini-15', 18, 'lime', 'idle', 'Tidies the Desktop when it gets busy', '28 Nov']
];

async function buildDots() {
  const ctx = await homeContext();
  const section = await freshSection('Screens', 'Home · Dots');
  const frames = [
    await dotsWindow(kitFor(ctx, 'light'), 'list'),
    await dotsWindow(kitFor(ctx, 'dark'), 'list'),
    await dotsWindow(kitFor(ctx, 'light'), 'locked'),
    await dotsWindow(kitFor(ctx, 'light'), 'new'),
  ];
  for (const t of DOT_TABS) frames.push(await dotsWindow(kitFor(ctx, 'light'), t));
  layoutInSection(section, frames, 2);
  return 'Dots page built: list + Activity (light, dark), locked, New Dot, and the Chat, Files, Routines, Settings tabs';
}

async function dotsWindow(K, variant) {
  const { C, T, box, txt, icon } = K;
  const label = { list: 'Dots', locked: 'Dots locked (Free)', new: 'New Dot sheet', chat: 'Dot tab · Chat', files: 'Dot tab · Files', routines: 'Dot tab · Routines', settings: 'Dot tab · Settings' }[variant];
  const H = await K.homeWindow(label + ' · ' + (K.isDark ? 'Dark' : 'Light'), 'Dots', 'Dots', variant === 'locked' ? 'free' : 'premium');
  const { win, MX, MW } = H;
  H.tools.appendChild(await K.button('New Dot', 'primary', 'plus')); H.placeTools();

  // Everything under the toolbar lives in one frame so the locked state can fade it.
  const body = figma.createFrame(); body.name = 'Page'; body.resize(MW, 720 - H.top); body.fills = []; body.clipsContent = true;
  win.appendChild(body); body.x = MX; body.y = H.top;

  // Left: filters + list
  const LW = 300;
  const list = figma.createFrame(); list.name = 'Dot list'; list.resize(LW, body.height); list.fills = []; body.appendChild(list);
  const lr = K.rule(1, body.height); body.appendChild(lr); lr.x = LW;
  const filters = box('HORIZONTAL', 'Filters', { itemSpacing: 6 }); list.appendChild(filters); filters.x = 16; filters.y = 14;
  for (const [f, on] of [['All', true], ['Working', false], ['Needs me', false], ['Done', false]]) filters.appendChild(await K.chip(f, on));
  const rows = box('VERTICAL', 'Rows', { itemSpacing: 2 }); list.appendChild(rows); rows.x = 8; rows.y = 52;
  for (const [name, shape, fam, state, last, time] of DOT_LIST) {
    const sel = name === 'Kiki-03';
    const r = K.fixed(box('HORIZONTAL', 'Dot row/' + name + (sel ? ' (selected)' : ''), { itemSpacing: 10, paddingLeft: 8, paddingRight: 10 }), LW - 16, 56);
    r.counterAxisAlignItems = 'CENTER'; r.cornerRadius = 8;
    if (sel) r.fills = [C('surface2')];
    const logo = K.dotLogo(36, shape, fam); if (state === 'idle') logo.opacity = 0.55; r.appendChild(logo);
    const tc = box('VERTICAL', 'Text', { itemSpacing: 2 }); r.appendChild(tc); tc.layoutGrow = 1;
    const top = box('HORIZONTAL', 'Name row', { itemSpacing: 6 }); top.counterAxisAlignItems = 'CENTER'; tc.appendChild(top); top.layoutSizingHorizontal = 'FILL';
    top.appendChild(await txt(name, 'bodyE', T.primary)); top.appendChild(K.statusDot(state));
    const sp = box('HORIZONTAL', 'Spacer'); top.appendChild(sp); sp.layoutGrow = 1;
    top.appendChild(await txt(time, 'cap', T.tertiary));
    const ll = await txt(last, 'cap', state === 'needs' ? C('warningText') : state === 'failed' ? C('destructiveText') : T.secondary, 200);
    tc.appendChild(ll); ll.layoutSizingHorizontal = 'FILL';
    rows.appendChild(r);
  }

  // Right: the selected Dot
  const DX = LW + 1, DW = MW - DX;
  const det = figma.createFrame(); det.name = 'Dot page/Kiki-03'; det.resize(DW, body.height); det.fills = []; det.clipsContent = true;
  body.appendChild(det); det.x = DX;
  const col = box('VERTICAL', 'Content', { itemSpacing: 18, paddingLeft: 28, paddingRight: 28, paddingTop: 24, paddingBottom: 24 });
  col.resize(DW, 100); col.counterAxisSizingMode = 'FIXED'; col.primaryAxisSizingMode = 'AUTO'; det.appendChild(col);
  const head = box('HORIZONTAL', 'Header', { itemSpacing: 16 }); col.appendChild(head); head.layoutSizingHorizontal = 'FILL';
  head.appendChild(K.dotLogo(56, 1, 'coral'));
  const hc = box('VERTICAL', 'Who', { itemSpacing: 4 }); head.appendChild(hc); hc.layoutGrow = 1;
  hc.appendChild(await txt('Kiki-03', 't3', T.primary));
  const purpose = await txt('Files this month’s invoices in Xero and chases the overdue ones.', 'body', T.secondary, 300);
  hc.appendChild(purpose); purpose.layoutSizingHorizontal = 'FILL';
  const st = box('HORIZONTAL', 'Status', { itemSpacing: 6 }); st.counterAxisAlignItems = 'CENTER'; hc.appendChild(st);
  st.appendChild(K.statusDot('needs')); st.appendChild(await txt('Needs you · step 4 of 7 · 6 min', 'capE', C('warningText')));
  const acts = box('HORIZONTAL', 'Actions', { itemSpacing: 6 }); head.appendChild(acts);
  acts.appendChild(await K.button('Pause', 'secondary', 'pause')); acts.appendChild(await K.button('Stop', 'destructive', 'stop'));
  const skills = box('HORIZONTAL', 'Skills', { itemSpacing: 6 }); col.appendChild(skills);
  for (const s of ['File expenses in Xero', 'Mail', 'Spreadsheets']) skills.appendChild(await K.chip(s, false, 'skills'));
  col.appendChild(await K.segmented(['Activity', 'Chat', 'Files', 'Routines', 'Settings'], DOT_TABS.indexOf(variant) + 1));
  if (DOT_TABS.includes(variant)) await dotTab(K, col, variant, DW - 56);
  else {

  // Activity tab: now, so far, checklist with the approval block, earlier runs.
  const nl = await txt('Waiting for you before it emails Acme Ltd about invoice 1042.', 'bodyE', T.primary, 400); col.appendChild(nl); nl.layoutSizingHorizontal = 'FILL';
  const sum = await txt('Matched 14 invoices to bank lines and filed 11. Three had no matching payment and are flagged in Unmatched.csv.', 'body', T.secondary, 400);
  col.appendChild(sum); sum.layoutSizingHorizontal = 'FILL';
  const list2 = box('VERTICAL', 'Checklist', { itemSpacing: 8 }); col.appendChild(list2); list2.layoutSizingHorizontal = 'FILL';
  const steps = [['done', 'Open Xero and sign in'], ['done', 'Match 14 invoices to bank lines'], ['done', 'File 11 invoices', '3 had no matching payment'],
    ['active', 'Email Acme Ltd the overdue invoice'], ['todo', 'Save a summary to Documents › Invoices'], ['todo', 'Archive the bank export'], ['todo', 'Tell you what changed']];
  for (const [s, text, detail] of steps) {
    const r = box('HORIZONTAL', 'Checklist row/' + s, { itemSpacing: 10 }); list2.appendChild(r); r.layoutSizingHorizontal = 'FILL';
    r.appendChild(icon(s === 'done' ? 'doneCircle' : s === 'active' ? 'working' : 'todoCircle', 16, s === 'done' ? C('success') : s === 'active' ? C('warningText') : T.tertiary));
    const tc = box('VERTICAL', 'Text', { itemSpacing: 1 }); r.appendChild(tc);
    tc.appendChild(await txt(text, s === 'active' ? 'bodyE' : 'body', s === 'todo' ? T.tertiary : T.primary));
    if (detail) tc.appendChild(await txt(detail, 'cap', T.tertiary));
    if (s === 'active') {
      const ask = box('VERTICAL', 'Waiting on you', { itemSpacing: 8, paddingLeft: 14, paddingRight: 14, paddingTop: 12, paddingBottom: 12 });
      ask.cornerRadius = 10; ask.fills = [C('surface1')]; ask.strokes = [C('warning')];
      list2.appendChild(ask); ask.layoutSizingHorizontal = 'FILL';
      ask.appendChild(await txt('Send this email from Mail?', 'bodyE', T.primary));
      const q = await txt('To billing@acme.example: “Invoice 1042 is 14 days overdue. A copy is attached.”', 'body', T.secondary, 400);
      ask.appendChild(q); q.layoutSizingHorizontal = 'FILL';
      const b = box('HORIZONTAL', 'Buttons', { itemSpacing: 8 }); ask.appendChild(b);
      b.appendChild(await K.button('Allow', 'primary')); b.appendChild(await K.button('Always allow', 'secondary')); b.appendChild(await K.button('Not now', 'plain'));
    }
  }
  const runs = box('VERTICAL', 'Earlier runs', { itemSpacing: 0 }); col.appendChild(runs); runs.layoutSizingHorizontal = 'FILL';
  runs.appendChild(await txt('Earlier runs', 'bodyE', T.primary));
  for (const [what, meta] of [['October invoices', '32 filed · 14 min · 2 Nov'], ['September invoices', '27 filed · 11 min · 3 Oct']]) {
    const r = K.fixed(box('HORIZONTAL', 'Run/' + what, { itemSpacing: 8 }), 100, 36); runs.appendChild(r); r.layoutSizingHorizontal = 'FILL';
    r.counterAxisAlignItems = 'CENTER';
    const w = await txt(what, 'body', T.primary); r.appendChild(w); w.layoutGrow = 1;
    r.appendChild(await txt(meta, 'cap', T.tertiary)); r.appendChild(icon('chevron', 14, T.tertiary));
  }

  }

  if (variant === 'locked') {
    body.opacity = 0.3;
    H.tools.children[0].opacity = 0.3;
    const lock = box('VERTICAL', 'Locked (Premium)', { itemSpacing: 10, paddingLeft: 28, paddingRight: 28, paddingTop: 24, paddingBottom: 24 });
    lock.counterAxisAlignItems = 'CENTER'; lock.cornerRadius = 14; lock.fills = [C('background')]; lock.strokes = [C('borderSubtle')];
    win.appendChild(lock);
    lock.appendChild(icon('lock', 28, C('accentText')));
    lock.appendChild(await txt('Dots are part of Premium', 't3', T.primary));
    const why = await txt('Dots are helpers that work in the background while you do other things: research, files, data entry and jobs that repeat.', 'body', T.secondary, 340);
    why.textAlignHorizontal = 'CENTER'; lock.appendChild(why);
    const b = box('HORIZONTAL', 'Buttons', { itemSpacing: 8, paddingTop: 6 }); lock.appendChild(b);
    b.appendChild(await K.button('Upgrade to Premium', 'primary')); b.appendChild(await K.button('Compare plans', 'plain'));
    lock.x = MX + (MW - lock.width) / 2; lock.y = H.top + (720 - H.top - lock.height) / 2;
  }

  if (variant === 'new') {
    const dim = figma.createRectangle(); dim.name = 'Sheet backdrop'; dim.resize(1100, 720 - 28); dim.fills = [solid('#000000')]; dim.opacity = 0.18;
    win.appendChild(dim); dim.y = 28;
    const sh = box('VERTICAL', 'Sheet/New Dot', { itemSpacing: 16, paddingLeft: 24, paddingRight: 24, paddingTop: 22, paddingBottom: 20 });
    sh.resize(500, 100); sh.counterAxisSizingMode = 'FIXED'; sh.primaryAxisSizingMode = 'AUTO';
    sh.cornerRadius = 12; sh.fills = [C('background')]; sh.strokes = [C('borderSubtle')];
    if (K.effect) await sh.setEffectStyleIdAsync(K.effect.id);
    win.appendChild(sh);
    sh.appendChild(await txt('New Dot', 'head', T.primary));
    async function field(lbl, value, h) {
      const f = box('VERTICAL', 'Field/' + lbl, { itemSpacing: 6 }); sh.appendChild(f); f.layoutSizingHorizontal = 'FILL';
      f.appendChild(await txt(lbl, 'capE', T.secondary));
      const inp = box('HORIZONTAL', 'Text field', { paddingLeft: 10, paddingRight: 10, paddingTop: 7, paddingBottom: 7 });
      inp.cornerRadius = 6; inp.fills = [C('background')]; inp.strokes = [C('borderStrong')]; f.appendChild(inp); inp.layoutSizingHorizontal = 'FILL';
      const v = await txt(value, 'body', T.primary, 420); inp.appendChild(v); v.layoutSizingHorizontal = 'FILL';
      if (h) { inp.counterAxisSizingMode = 'FIXED'; inp.resize(inp.width, h); inp.counterAxisAlignItems = 'MIN'; }
      return f;
    }
    await field('Name', 'Kiki-04');
    await field('What’s its job?', 'Every Friday, collect receipts from Mail and file them as expenses in Xero.', 58);
    const lg = box('VERTICAL', 'Field/Logo', { itemSpacing: 8 }); sh.appendChild(lg); lg.layoutSizingHorizontal = 'FILL';
    const lgh = box('HORIZONTAL', 'Label row'); lgh.primaryAxisAlignItems = 'SPACE_BETWEEN'; lgh.counterAxisAlignItems = 'CENTER'; lg.appendChild(lgh); lgh.layoutSizingHorizontal = 'FILL';
    lgh.appendChild(await txt('Logo', 'capE', T.secondary)); lgh.appendChild(await K.button('Random', 'plain', 'repeat'));
    const lrow = box('HORIZONTAL', 'Logo picker', { itemSpacing: 14 }); lrow.counterAxisAlignItems = 'CENTER'; lg.appendChild(lrow);
    lrow.appendChild(K.dotLogo(56, 7, 'indigo'));
    const pick = box('VERTICAL', 'Shapes and colours', { itemSpacing: 8 }); lrow.appendChild(pick);
    const shapes = box('HORIZONTAL', 'Shapes', { itemSpacing: 6 }); pick.appendChild(shapes);
    for (let i = 0; i < 10; i++) { const d = K.dotLogo(28, i, 'indigo', i === 7 ? 3 : 2); if (i === 7) { d.strokes = [C('accent')]; d.strokeWeight = 2; } shapes.appendChild(d); }
    const sw = box('HORIZONTAL', 'Colours', { itemSpacing: 8 }); sw.counterAxisAlignItems = 'CENTER'; pick.appendChild(sw);
    for (const fam of ['coral', 'amber', 'lemon', 'lime', 'mint', 'teal', 'sky', 'indigo', 'violet', 'pink']) {
      const e = figma.createEllipse(); e.name = 'Colour/' + fam; e.resize(18, 18);
      const v = K.dotVar(fam, 3); e.fills = [v ? bindPaint(v) : C('accent')];
      if (fam === 'indigo') { e.strokes = [C('textPrimary')]; e.strokeWeight = 2; }
      sw.appendChild(e);
    }
    const sk = box('VERTICAL', 'Field/Skills', { itemSpacing: 6 }); sh.appendChild(sk); sk.layoutSizingHorizontal = 'FILL';
    sk.appendChild(await txt('Skills it can use', 'capE', T.secondary));
    for (const [s, on] of [['File expenses in Xero', true], ['Mail', true], ['Spreadsheets', false], ['Make a slide deck', false]]) {
      const r = box('HORIZONTAL', 'Checkbox/' + s, { itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER'; sk.appendChild(r);
      const cb = K.fixed(box('HORIZONTAL', 'Box'), 16, 16); cb.cornerRadius = 4; cb.primaryAxisAlignItems = 'CENTER'; cb.counterAxisAlignItems = 'CENTER';
      if (on) { cb.fills = [C('accent')]; cb.appendChild(icon('check', 12, solid('#FFFFFF'))); } else cb.strokes = [C('borderStrong')];
      r.appendChild(cb); r.appendChild(await txt(s, 'body', T.primary));
    }
    const foot = box('HORIZONTAL', 'Footer', { itemSpacing: 8 }); foot.primaryAxisAlignItems = 'MAX'; sh.appendChild(foot); foot.layoutSizingHorizontal = 'FILL';
    foot.appendChild(await K.button('Cancel', 'secondary')); foot.appendChild(await K.button('Create Dot', 'primary'));
    sh.x = (1100 - sh.width) / 2; sh.y = 28;
  }
  return win;
}
