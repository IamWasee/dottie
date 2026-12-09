// More pages, part 1: Projects, Code, Pictures and Smart Replays. Built by buildMorePages (92-more.js).

const PROJECTS = [
  // [name, what it is, Dot, Dot colour, Dot shape, when, files]
  ['Perfect Brew website', 'One-page site for a cat café, opened in the browser', 'Tester', 'coral', 3, 'Today, 21:22', 6],
  ['Q3 sales deck', 'Twelve slides from the sales sheet, with charts', 'Analyst', 'amber', 7, 'Yesterday', 3],
  ['Desktop cleanup', 'Sorted the Desktop into folders by type', 'Organizer', 'teal', 11, '5 Nov', 41],
  ['Gaming store page', 'Simple web page for a games shop', 'Programmer', 'violet', 15, '19 Oct', 4]
];

async function projectsPage(K) {
  const { C, T, box, txt, icon } = K;
  const H = await morePage(K, 'Projects', 'Projects', 'Projects', 720);
  H.tools.appendChild(K.iconButton('search', 'Search')); H.placeTools();
  await moreIntro(K, H, 'Everything your Dots make lives in a project: its own folder, with a PROJECT.md of what’s done and what’s left. Say “work on the café site again” and the work goes back into the same one.');
  const rows = await moreGroup(K, H.col, null);
  for (const [name, what, dot, fam, shape, when, files] of PROJECTS) {
    const who = box('HORIZONTAL', 'Worked on by', { itemSpacing: 6 }); who.counterAxisAlignItems = 'CENTER';
    who.appendChild(K.dotLogo(18, shape, fam)); who.appendChild(await txt(dot + ' · ' + when, 'cap', T.tertiary));
    const r = await moreRow(K, rows, 'Project/' + name, name, what + ' · ' + files + ' files',
      [who, await K.button('Show files', 'secondary'), K.iconButton('more', 'Open folder, rename, move to Trash')], moreTile(K, 'folder', 32), 300);
    if (name !== 'Perfect Brew website') continue;
    // The first project is open, showing its PROJECT.md checklist.
    r.name += ' (open)';
    const plan = box('VERTICAL', 'PROJECT.md', { itemSpacing: 6, paddingLeft: 56, paddingRight: 12, paddingBottom: 12 });
    rows.appendChild(plan); plan.layoutSizingHorizontal = 'FILL';
    plan.appendChild(await txt('4 done · 2 left', 'capE', T.secondary));
    for (const [done, item] of [[1, 'Page layout and menu'], [1, 'Photos of the cats'], [1, 'Opening hours'], [1, 'Open it in the browser'], [0, 'Booking form'], [0, 'Put it online']]) {
      const it = box('HORIZONTAL', (done ? 'Done/' : 'To do/') + item, { itemSpacing: 8 }); it.counterAxisAlignItems = 'CENTER'; plan.appendChild(it);
      it.appendChild(icon(done ? 'doneCircle' : 'todoCircle', 14, done ? C('success') : T.tertiary));
      it.appendChild(await txt(item, 'body', done ? T.secondary : T.primary));
    }
  }
  return H.win;
}

// Code: file tree, an open file with coloured text, and the run / ask boxes along the bottom.
const CODE_LINES = [
  [['<!doctype ', 'tag'], ['html', 'tag'], ['>', 'tag']],
  [['<html ', 'tag'], ['lang', 'attr'], ['=', 'plain'], ['"en"', 'str'], ['>', 'tag']],
  [['  <head>', 'tag']],
  [['    <title>', 'tag'], ['Perfect Brew · Cat café', 'plain'], ['</title>', 'tag']],
  [['    <link ', 'tag'], ['rel', 'attr'], ['=', 'plain'], ['"stylesheet"', 'str'], [' href', 'attr'], ['=', 'plain'], ['"style.css"', 'str'], ['>', 'tag']],
  [['  </head>', 'tag']],
  [['  <body>', 'tag']],
  [['    <header ', 'tag'], ['class', 'attr'], ['=', 'plain'], ['"hero"', 'str'], ['>', 'tag']],
  [['      <h1>', 'tag'], ['Coffee, cake and twelve cats', 'plain'], ['</h1>', 'tag']],
  [['      <a ', 'tag'], ['href', 'attr'], ['=', 'plain'], ['"#book"', 'str'], ['>', 'tag'], ['Book a table', 'plain'], ['</a>', 'tag']],
  [['    </header>', 'tag']],
  [['    <!-- Opening hours -->', 'note']],
  [['    <section ', 'tag'], ['id', 'attr'], ['=', 'plain'], ['"hours"', 'str'], ['>', 'tag']],
  [['      <p>', 'tag'], ['Every day, 9:00 to 19:00', 'plain'], ['</p>', 'tag']],
  [['    </section>', 'tag']],
  [['  </body>', 'tag']],
  [['</html>', 'tag']]
];

async function codePage(K) {
  const { C, T, box, txt, icon } = K;
  const H = await K.homeWindow('Code · ' + (K.isDark ? 'Dark' : 'Light'), 'Code', 'Code');
  H.tools.appendChild(K.iconButton('repeat', 'Reload')); H.tools.appendChild(await K.button('Open a folder…', 'secondary', 'folder')); H.placeTools();
  const { win, MX, MW, top } = H, PH = 720 - top, TW = 230;
  const tree = box('VERTICAL', 'File tree', { itemSpacing: 1, paddingLeft: 8, paddingRight: 8, paddingTop: 10 });
  K.fixed(tree, TW, PH); tree.fills = [C('surface1')]; win.appendChild(tree); tree.x = MX; tree.y = top;
  const tr = K.rule(1, PH); win.appendChild(tr); tr.x = MX + TW; tr.y = top;
  const entries = [[0, 'Projects', 'folder', 'open'], [1, 'desktop-cleanup', 'folder'], [1, 'gaming-store-page', 'folder'], [1, 'perfect-brew-website', 'folder', 'open'],
    [2, 'images', 'folder'], [2, 'index.html', 'file', 'selected'], [2, 'PROJECT.md', 'file'], [2, 'style.css', 'file'], [0, 'Dots', 'folder', 'open'],
    [1, 'analyst', 'folder'], [1, 'organizer', 'folder'], [1, 'tester', 'folder']];
  for (const [depth, name, ic, state] of entries) {
    const on = state === 'selected';
    const it = K.fixed(box('HORIZONTAL', 'Tree item/' + name + (on ? ' (selected)' : ''), { itemSpacing: 6, paddingLeft: 6 + depth * 14 }), TW - 16, 26);
    it.counterAxisAlignItems = 'CENTER'; it.cornerRadius = 5; if (on) it.fills = [C('accentSubtle')];
    it.appendChild(icon(ic === 'folder' ? (state === 'open' ? 'chevronDown' : 'chevron') : 'file', 12, T.tertiary));
    if (ic === 'folder') it.appendChild(icon('folder', 14, T.secondary));
    it.appendChild(await txt(name, on ? 'bodyE' : 'body', on ? C('accentText') : T.primary)); tree.appendChild(it);
  }
  const EX = MX + TW + 1, EW = MW - TW - 1;
  const tab = K.fixed(box('HORIZONTAL', 'Open file', { itemSpacing: 8, paddingLeft: 16, paddingRight: 12 }), EW, 40);
  tab.counterAxisAlignItems = 'CENTER'; win.appendChild(tab); tab.x = EX; tab.y = top;
  tab.appendChild(icon('file', 14, T.secondary));
  const path = await txt('perfect-brew-website / index.html', 'bodyE', T.primary); tab.appendChild(path); path.layoutGrow = 1;
  tab.appendChild(K.statusDot('needs', 7)); tab.appendChild(await txt('Edited', 'cap', T.tertiary)); tab.appendChild(await K.button('Save', 'primary'));
  const tabRule = K.rule(EW, 1); win.appendChild(tabRule); tabRule.x = EX; tabRule.y = top + 40;
  const paints = { tag: C('accentText'), attr: C('warningText'), str: C('success'), note: T.tertiary, plain: T.primary };
  const lines = box('VERTICAL', 'Lines (SF Mono in the app)', { itemSpacing: 3, paddingLeft: 12, paddingTop: 12 }); win.appendChild(lines); lines.x = EX; lines.y = top + 41;
  for (let i = 0; i < CODE_LINES.length; i++) {
    const ln = box('HORIZONTAL', 'Line ' + (i + 1), { itemSpacing: 0 }); lines.appendChild(ln);
    const num = K.fixed(box('HORIZONTAL', 'Number'), 34, 18); num.counterAxisAlignItems = 'CENTER'; num.appendChild(await txt(String(i + 1), 'cap', T.tertiary)); ln.appendChild(num);
    for (const [s, kind] of CODE_LINES[i]) ln.appendChild(await txt(s, 'body', paints[kind]));
  }
  // Bottom bar: run a command in this folder, or ask the Coder Dot to change the file.
  const bar = K.fixed(box('HORIZONTAL', 'Run and ask', { itemSpacing: 8, paddingLeft: 12, paddingRight: 12 }), EW, 52);
  bar.counterAxisAlignItems = 'CENTER'; bar.fills = [C('surface1')]; win.appendChild(bar); bar.x = EX; bar.y = 720 - 52;
  const barRule = K.rule(EW, 1); win.appendChild(barRule); barRule.x = EX; barRule.y = 720 - 52;
  const fw = (EW - 24 - 8 * 5 - 28 * 2 - 100) / 2;
  bar.appendChild(icon('terminal', 16, T.secondary)); bar.appendChild(await moreField(K, 'Run', 'Run in this folder, like npm start', fw, 30, true));
  bar.appendChild(await K.button('Run', 'secondary'));
  bar.appendChild(icon('sparkle', 16, C('accentText'))); bar.appendChild(await moreField(K, 'Ask Coder', 'Ask Coder to change it', fw, 30, true));
  bar.appendChild(await K.button('Ask', 'primary'));
  return win;
}

const PICTURES = [
  // [name, description, colour, saved by Dottie]
  ['Golden sword', 'The sword from the game Build a Golem, top shelf in the forge', 'amber', false],
  ['Guardian core', 'Glowing blue cube from Build a Golem, drops after the boss', 'sky', false],
  ['“Book now” button', 'The blue booking button on the clinic’s website', 'indigo', true],
  ['Office router', 'White box with four green lights, under the desk', 'mint', false],
  ['Mum’s handwriting', 'How Mum writes her 7s and 1s, for reading her notes', 'pink', false],
  ['Spotify shuffle', 'The shuffle button in Spotify’s player bar', 'lime', true]
];

async function picturesPage(K) {
  const { C, T, box, txt, icon } = K;
  const H = await morePage(K, 'Pictures', 'Pictures', 'Pictures');
  H.tools.appendChild(K.iconButton('search', 'Search')); H.tools.appendChild(await K.button('Add a picture', 'primary', 'plus')); H.placeTools();
  await moreIntro(K, H, 'Pictures Dottie remembers by name. Say what each one is and where it’s from, and when you ask her to “grab the golden sword” she knows what to look for on the screen.');
  const drop = K.fixed(box('HORIZONTAL', 'Drop zone', { itemSpacing: 8 }), H.CW, 56); drop.primaryAxisAlignItems = 'CENTER'; drop.counterAxisAlignItems = 'CENTER';
  drop.cornerRadius = 10; drop.strokes = [C('borderStrong')]; drop.dashPattern = [5, 4]; H.col.appendChild(drop);
  drop.appendChild(icon('photo', 16, T.tertiary)); drop.appendChild(await txt('Drop a picture here, or paste one with ⌘V in Conversation', 'body', T.secondary));
  const gap = 16, cw = (H.CW - gap * 3) / 4;
  const grid = box('HORIZONTAL', 'Grid', { itemSpacing: gap, counterAxisSpacing: 20 }); grid.layoutWrap = 'WRAP'; H.col.appendChild(grid); grid.layoutSizingHorizontal = 'FILL';
  for (const [name, desc, fam, byDottie] of PICTURES) {
    const c = box('VERTICAL', 'Picture/' + name, { itemSpacing: 6 }); c.resize(cw, 100); c.counterAxisSizingMode = 'FIXED'; c.primaryAxisSizingMode = 'AUTO';
    const pv = K.fixed(box('HORIZONTAL', 'Picture (placeholder)'), cw, 120); pv.cornerRadius = 10; pv.primaryAxisAlignItems = 'CENTER'; pv.counterAxisAlignItems = 'CENTER';
    const v = K.dotVar(fam, 2); pv.fills = [v ? bindPaint(v) : C('surface2')]; pv.appendChild(icon('photo', 28, solid('#FFFFFF'))); c.appendChild(pv);
    const nm = box('HORIZONTAL', 'Name', { itemSpacing: 6 }); nm.counterAxisAlignItems = 'CENTER'; c.appendChild(nm);
    nm.appendChild(await txt(name, 'bodyE', T.primary)); if (byDottie) nm.appendChild(await K.badge('Saved by Dottie'));
    c.appendChild(await txt(desc, 'cap', T.secondary, cw));
    grid.appendChild(c);
  }
  return H.win;
}

// Smart Replays: the list on the left, the selected replay open for editing on the right.
const REPLAYS = [
  // [name, kind, steps, last run]
  ['New note in Notes', 'Smart', 4, '1 run · 2 weeks ago'],
  ['Move a meeting to Friday', 'Smart', 1, 'Never run'],
  ['Café promo', 'Commercial', 4, '2 runs · 3 days ago'],
  ['Weekly sales export', 'Smart', 6, '9 runs · Monday']
];

async function replaysPage(K) {
  const { C, T, box, txt, icon } = K;
  const H = await K.homeWindow('Smart Replays · ' + (K.isDark ? 'Dark' : 'Light'), 'Smart Replays', 'Smart Replays');
  H.tools.appendChild(await K.button('Record a replay', 'primary', 'record')); H.placeTools();
  const { win, MX, MW, top } = H, PH = 720 - top, LW = 290;
  const list = box('VERTICAL', 'Replays', { itemSpacing: 2, paddingLeft: 8, paddingRight: 8, paddingTop: 10 });
  K.fixed(list, LW, PH); list.fills = [C('surface1')]; win.appendChild(list); list.x = MX; list.y = top;
  const lr = K.rule(1, PH); win.appendChild(lr); lr.x = MX + LW; lr.y = top;
  for (const [name, kind, steps, last] of REPLAYS) {
    const on = name === 'Café promo';
    const it = K.fixed(box('VERTICAL', 'Replay/' + name + (on ? ' (selected)' : ''), { itemSpacing: 3, paddingLeft: 10, paddingRight: 10, paddingTop: 8 }), LW - 16, 56);
    it.cornerRadius = 7; if (on) it.fills = [C('accentSubtle')]; list.appendChild(it);
    const t = box('HORIZONTAL', 'Title', { itemSpacing: 6 }); t.counterAxisAlignItems = 'CENTER'; it.appendChild(t);
    t.appendChild(await txt(name, 'bodyE', on ? C('accentText') : T.primary)); t.appendChild(await K.badge(kind, kind === 'Commercial' ? 'premium' : null));
    it.appendChild(await txt(steps + ' steps · ' + last, 'cap', T.tertiary));
  }
  // Privacy switch for "watch me", at the foot of the list.
  const priv = K.fixed(box('HORIZONTAL', 'Watch me reads what I type', { itemSpacing: 8, paddingLeft: 12, paddingRight: 12 }), LW, 64);
  priv.counterAxisAlignItems = 'CENTER'; win.appendChild(priv); priv.x = MX; priv.y = 720 - 64;
  const pr = K.rule(LW, 1); win.appendChild(pr); pr.x = MX; pr.y = 720 - 64;
  const pt = box('VERTICAL', 'Text', { itemSpacing: 1 }); priv.appendChild(pt); pt.layoutGrow = 1;
  pt.appendChild(await txt('Watch me reads what I type', 'capE', T.primary));
  pt.appendChild(await txt('Passwords and private values are never sent.', 'cap', T.tertiary, 200));
  priv.appendChild(K.toggle(true));

  const DW = MW - LW - 1, FW = DW - 48;
  const d = box('VERTICAL', 'Replay editor', { itemSpacing: 14, paddingLeft: 24, paddingRight: 24, paddingTop: 18 });
  d.resize(DW, 100); d.counterAxisSizingMode = 'FIXED'; win.appendChild(d); d.x = MX + LW + 1; d.y = top;
  const head = box('HORIZONTAL', 'Name and kind', { itemSpacing: 10 }); head.counterAxisAlignItems = 'CENTER'; d.appendChild(head);
  head.appendChild(await moreField(K, 'Name', 'Café promo', FW - 210, 30)); head.appendChild(await K.segmented(['Smart', 'Commercial'], 1));
  d.appendChild(await txt('Commercial replays are for filming: exactly these steps, at a calm pace, nothing extra.', 'cap', T.tertiary, FW));
  d.appendChild(await txt('Steps', 'bodyE', T.primary));
  const steps = box('VERTICAL', 'Steps', { itemSpacing: 6 }); d.appendChild(steps);
  for (const [i, s] of ['Go to instagram.com', 'Click Search', 'Search for “perfectbrew”', 'Open the account “perfectbrew.cafe”'].entries()) {
    const r = box('HORIZONTAL', 'Step ' + (i + 1), { itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER'; steps.appendChild(r);
    r.appendChild(icon('grip', 14, T.tertiary));
    r.appendChild(await txt((i + 1) + '.', 'body', T.tertiary));
    r.appendChild(await moreField(K, 'Step ' + (i + 1), s, FW - 90, 30));
    r.appendChild(K.iconButton('close', 'Remove step', T.tertiary));
  }
  d.appendChild(await K.button('Add a step', 'plain', 'plus'));
  d.appendChild(await txt('Say at the end of every run', 'bodyE', T.primary));
  d.appendChild(await moreField(K, 'Closing line', 'Here’s Perfect Brew: coffee, cake and twelve cats. Open every day from 9.', FW, 30));
  d.appendChild(await txt('Phrases that start it', 'bodyE', T.primary));
  const ph = box('HORIZONTAL', 'Phrases', { itemSpacing: 6 }); ph.counterAxisAlignItems = 'CENTER'; d.appendChild(ph);
  ph.appendChild(await K.chip('find me a fun café', true)); ph.appendChild(await K.chip('show the café promo', true)); ph.appendChild(await K.chip('Add a phrase', false, 'plus'));
  d.appendChild(await txt('Anything that means the same works too.', 'cap', T.tertiary));
  const foot = K.fixed(box('HORIZONTAL', 'Actions', { itemSpacing: 8 }), FW, 32); foot.counterAxisAlignItems = 'CENTER'; d.appendChild(foot);
  foot.appendChild(await K.button('Save', 'primary')); foot.appendChild(await K.button('Run', 'secondary', 'play'));
  const sp = box('HORIZONTAL', 'Spacer'); foot.appendChild(sp); sp.layoutGrow = 1;
  foot.appendChild(await K.button('Delete', 'destructive'));
  return win;
}
