// Home window → Skills marketplace (brief §6): browse (light, dark), detail sheet, empty search,
// loading. Lands in "Home · Skills" on the Screens page.

const SKILLS = [
  // [name, maker, kind, description, icon, colour family, badge, added]
  ['Make a slide deck', 'by Dottie', 'Skill', 'Turns notes, a doc or a chat into a clean Keynote deck.', 'deck', 'violet', 'New', false],
  ['File expenses in Xero', 'by Dottie', 'Skill', 'Reads receipts from Mail and files each one as an expense.', 'receipt', 'teal', 'Premium', false],
  ['Weekly research digest', 'by Dottie', 'Skill', 'Collects what changed on topics you follow into one page.', 'book', 'amber', null, false],
  ['Clean up Downloads', 'by Dottie', 'Skill', 'Sorts files into folders by type and date, and bins duplicates.', 'folder', 'mint', null, true],
  ['Add a patient in OpenEMR', 'by you', 'Skill', 'Fills the new-patient form the way you showed her once.', 'person', 'coral', 'Learned by watching', true],
  ['Notion', 'community', 'Connector', 'Read and write pages and databases in your workspace.', 'link', 'sky', null, false],
  ['GitHub', 'community', 'Connector', 'Issues, pull requests and code search for your repos.', 'code', 'indigo', null, false],
  ['Rename photos by date', 'community', 'Skill', 'Renames photos from when they were taken, in bulk.', 'photo', 'pink', null, false],
  ['ffmpeg', 'community', 'Tool', 'Convert, trim and compress video and audio files.', 'terminal', 'lime', null, false]
];

async function buildSkills() {
  const ctx = await homeContext();
  const section = await freshSection('Screens', 'Home · Skills');
  const frames = [
    await skillsWindow(kitFor(ctx, 'light'), 'browse'),
    await skillsWindow(kitFor(ctx, 'dark'), 'browse'),
    await skillsWindow(kitFor(ctx, 'light'), 'detail'),
    await skillsWindow(kitFor(ctx, 'light'), 'empty'),
    await skillsWindow(kitFor(ctx, 'light'), 'loading'),
    await skillsWindow(kitFor(ctx, 'light'), 'installed'),
    await skillsWindow(kitFor(ctx, 'light'), 'mine'),
    await skillsWindow(kitFor(ctx, 'light'), 'offline'),
    await skillsWindow(kitFor(ctx, 'light'), 'failed')
  ];
  layoutInSection(section, frames, 2);
  return 'Skills marketplace built: browse (light, dark), detail, installed, made by me, empty, loading, offline, install error';
}

async function skillsWindow(K, variant) {
  const { C, T, box, txt, icon } = K;
  const label = { browse: 'Skills', detail: 'Skill detail', empty: 'Skills empty search', loading: 'Skills loading', installed: 'Skills · Installed', mine: 'Skills · Made by me', offline: 'Skills offline', failed: 'Skills install failed' }[variant];
  const H = await K.homeWindow(label + ' · ' + (K.isDark ? 'Dark' : 'Light'), 'Skills', 'Skills', 'premium');
  const { win, MX, MW } = H;
  const tabs = await K.segmented(['Discover', 'Installed', 'Made by me'], variant === 'installed' ? 1 : variant === 'mine' ? 2 : 0);
  win.appendChild(tabs); tabs.x = H.titleNode.x + H.titleNode.width + 20; tabs.y = (52 - tabs.height) / 2;
  const sort = await K.button('Popular', 'secondary'); sort.appendChild(icon('chevronDown', 12, T.secondary)); sort.name = 'Sort: Popular';
  H.tools.appendChild(sort); H.placeTools();

  const page = figma.createFrame(); page.name = 'Page'; page.resize(MW, 720 - H.top); page.fills = []; page.clipsContent = true;
  win.appendChild(page); page.x = MX; page.y = H.top;
  const PW = MW - 48;
  const col = box('VERTICAL', 'Content', { itemSpacing: 14, paddingLeft: 24, paddingRight: 24, paddingTop: 20, paddingBottom: 24 });
  col.resize(MW, 100); col.counterAxisSizingMode = 'FIXED'; col.primaryAxisSizingMode = 'AUTO'; page.appendChild(col);

  const query = variant === 'empty' ? 'pitch karaoke' : null;
  const search = box('HORIZONTAL', 'Search field', { itemSpacing: 8, paddingLeft: 10, paddingRight: 10 });
  search.resize(PW, 32); search.primaryAxisSizingMode = 'FIXED'; search.counterAxisSizingMode = 'FIXED'; search.counterAxisAlignItems = 'CENTER';
  search.cornerRadius = 8; search.fills = [C('surface1')]; search.strokes = [query ? C('accent') : C('borderSubtle')];
  col.appendChild(search); search.layoutSizingHorizontal = 'FILL';
  search.appendChild(icon('search', 15, T.tertiary));
  search.appendChild(await txt(query || 'Search skills, connectors and tools', 'body', query ? T.primary : T.tertiary));

  const types = box('HORIZONTAL', 'Type', { itemSpacing: 6 }); col.appendChild(types);
  for (const [t, on] of [['All', true], ['Skills', false], ['Connectors', false], ['Tools', false]]) types.appendChild(await K.chip(t, on));
  const cats = box('HORIZONTAL', 'Categories', { itemSpacing: 14 }); col.appendChild(cats);
  for (const c of ['Work & office', 'Data entry', 'Writing', 'Research', 'Files', 'Coding', 'Design', 'Study', 'Fun']) cats.appendChild(await txt(c, 'body', T.secondary));
  if (variant === 'installed' || variant === 'mine') { types.remove(); cats.remove(); if (variant === 'mine') search.remove(); await skillsTab(K, col, variant, skillIcon, PW); return win; }
  if (variant === 'offline') {
    types.remove(); cats.remove();
    const ban = box('HORIZONTAL', 'Banner/Offline', { itemSpacing: 8, paddingLeft: 12, paddingRight: 12, paddingTop: 8, paddingBottom: 8 });
    ban.counterAxisAlignItems = 'CENTER'; ban.cornerRadius = 8; ban.fills = [C('surface2')]; col.insertChild(0, ban); ban.layoutSizingHorizontal = 'FILL';
    ban.appendChild(icon('wifiOff', 15, T.secondary)); ban.appendChild(await txt('Offline. Showing the skills you’ve added; the rest come back when you’re online.', 'body', T.secondary));
  }

  function skillIcon(ic, fam, size) {
    const t = figma.createFrame(); t.name = 'Skill icon'; t.resize(size, size); t.cornerRadius = Math.round(size * 0.24);
    const v = K.dotVar(fam, 4); t.fills = [v ? bindPaint(v) : C('accent')];
    const g = icon(ic, Math.round(size * 0.55), solid('#FFFFFF')); t.appendChild(g); g.x = (size - g.width) / 2; g.y = (size - g.height) / 2;
    return t;
  }
  async function addButton(added) {
    if (added) {
      const b = await K.button('Added', 'plain', 'check'); b.name = 'Button/Added'; return b;
    }
    return K.button('Add', 'secondary', 'plus');
  }
  async function card(s, w, featured) {
    const [name, maker, kind, desc, ic, fam, badgeText, added] = s;
    const c = box('VERTICAL', (featured ? 'Featured card/' : 'Skill card/') + name, { itemSpacing: 10, paddingLeft: 14, paddingRight: 14, paddingTop: 14, paddingBottom: 14 });
    c.resize(w, 100); c.counterAxisSizingMode = 'FIXED'; c.primaryAxisSizingMode = 'AUTO';
    c.cornerRadius = 12; c.fills = [featured ? C('surface1') : C('background')]; c.strokes = [C('borderSubtle')];
    const top = box('HORIZONTAL', 'Top', { itemSpacing: 12 }); top.counterAxisAlignItems = 'MIN'; c.appendChild(top); top.layoutSizingHorizontal = 'FILL';
    top.appendChild(skillIcon(ic, fam, featured ? 48 : 40));
    const nm = box('VERTICAL', 'Name', { itemSpacing: 2 }); top.appendChild(nm); nm.layoutGrow = 1;
    const n = await txt(name, featured ? 'head' : 'bodyE', T.primary, 140); nm.appendChild(n); n.layoutSizingHorizontal = 'FILL';
    nm.appendChild(await txt(maker + (kind !== 'Skill' ? ' · ' + kind : ''), 'cap', T.tertiary));
    const d = await txt(desc, 'body', T.secondary, w - 28); c.appendChild(d); d.layoutSizingHorizontal = 'FILL';
    const foot = box('HORIZONTAL', 'Footer', { itemSpacing: 8 }); foot.counterAxisAlignItems = 'CENTER'; foot.primaryAxisAlignItems = 'SPACE_BETWEEN';
    c.appendChild(foot); foot.layoutSizingHorizontal = 'FILL';
    if (badgeText) foot.appendChild(await K.badge(badgeText, badgeText === 'Premium' ? 'premium' : null));
    else foot.appendChild(box('HORIZONTAL', 'No badge'));
    foot.appendChild(await addButton(added));
    return c;
  }

  if (variant === 'empty') {
    const e = box('VERTICAL', 'Empty search', { itemSpacing: 10, paddingTop: 80 }); e.counterAxisAlignItems = 'CENTER';
    col.appendChild(e); e.layoutSizingHorizontal = 'FILL';
    e.appendChild(K.eyes(48, 14));
    e.appendChild(await txt('No skills match “pitch karaoke”', 'head', T.primary));
    e.appendChild(await txt('Dottie can write a skill for it from a short description.', 'body', T.secondary));
    e.appendChild(await K.button('Ask Dottie to make one', 'primary', 'sparkle'));
    return win;
  }

  const gap = 16, w3 = (PW - gap * 2) / 3;
  const featH = await txt('Featured', 'head', T.primary); col.appendChild(featH);
  const feat = box('HORIZONTAL', 'Featured', { itemSpacing: gap }); col.appendChild(feat);
  const grH = await txt('All skills', 'head', T.primary); col.appendChild(grH);
  const grid = box('HORIZONTAL', 'Grid', { itemSpacing: gap, counterAxisSpacing: gap }); grid.layoutWrap = 'WRAP';
  col.appendChild(grid); grid.layoutSizingHorizontal = 'FILL';

  if (variant === 'loading') {
    // Grey placeholders in the shape of the cards they replace.
    function ph(w, h) { const r = figma.createRectangle(); r.name = 'Placeholder'; r.resize(w, h); r.cornerRadius = 4; r.fills = [C('surface2')]; return r; }
    function ghost(w, h) {
      const g = box('VERTICAL', 'Loading card', { itemSpacing: 10, paddingLeft: 14, paddingRight: 14, paddingTop: 14, paddingBottom: 14 });
      g.resize(w, h); g.primaryAxisSizingMode = 'FIXED'; g.counterAxisSizingMode = 'FIXED'; g.cornerRadius = 12; g.strokes = [C('borderSubtle')];
      const top = box('HORIZONTAL', 'Top', { itemSpacing: 12 }); g.appendChild(top);
      const ic = ph(40, 40); ic.cornerRadius = 10; top.appendChild(ic);
      const lines = box('VERTICAL', 'Lines', { itemSpacing: 8, paddingTop: 4 }); top.appendChild(lines);
      lines.appendChild(ph(110, 10)); lines.appendChild(ph(64, 8));
      g.appendChild(ph(w - 28, 8)); g.appendChild(ph(w - 80, 8));
      return g;
    }
    for (let i = 0; i < 3; i++) feat.appendChild(ghost(w3, 136));
    for (let i = 0; i < 6; i++) grid.appendChild(ghost(w3, 120));
    return win;
  }

  if (variant === 'offline') {
    featH.remove(); feat.remove(); grH.remove();
    for (const s of SKILLS.filter(x => x[7])) grid.appendChild(await card(s, w3, false));
    return win;
  }
  for (const s of SKILLS.slice(0, 3)) feat.appendChild(await card(s, w3, true));
  for (const s of SKILLS.slice(3)) grid.appendChild(await card(s, w3, false));
  if (variant === 'failed') {
    await skillCardState(K, grid.children.find(c => c.name === 'Skill card/Notion'), 'failed');
    await skillCardState(K, grid.children.find(c => c.name === 'Skill card/Rename photos by date'), 'locked');
  }

  if (variant === 'detail') {
    const dim = figma.createRectangle(); dim.name = 'Sheet backdrop'; dim.resize(1100, 720 - 28); dim.fills = [solid('#000000')]; dim.opacity = 0.18;
    win.appendChild(dim); dim.y = 28;
    const sh = box('VERTICAL', 'Sheet/Make a slide deck', { itemSpacing: 18, paddingLeft: 28, paddingRight: 28, paddingTop: 24, paddingBottom: 22 });
    sh.resize(600, 100); sh.counterAxisSizingMode = 'FIXED'; sh.primaryAxisSizingMode = 'AUTO';
    sh.cornerRadius = 12; sh.fills = [C('background')]; sh.strokes = [C('borderSubtle')];
    if (K.effect) await sh.setEffectStyleIdAsync(K.effect.id);
    win.appendChild(sh);
    const hd = box('HORIZONTAL', 'Header', { itemSpacing: 16 }); hd.counterAxisAlignItems = 'CENTER'; sh.appendChild(hd); hd.layoutSizingHorizontal = 'FILL';
    hd.appendChild(skillIcon('deck', 'violet', 56));
    const hn = box('VERTICAL', 'Name', { itemSpacing: 3 }); hd.appendChild(hn); hn.layoutGrow = 1;
    hn.appendChild(await txt('Make a slide deck', 't3', T.primary));
    hn.appendChild(await txt('by Dottie · Writing', 'cap', T.tertiary));
    hd.appendChild(await K.button('Add', 'primary', 'plus'));
    const ds = await txt('Give Dottie your notes, a document or a chat, and she builds a clean Keynote deck: one idea per slide, real charts from your numbers, speaker notes underneath.', 'body', T.secondary, 540);
    sh.appendChild(ds); ds.layoutSizingHorizontal = 'FILL';
    async function group(title) { const g = box('VERTICAL', title, { itemSpacing: 8 }); sh.appendChild(g); g.layoutSizingHorizontal = 'FILL'; g.appendChild(await txt(title, 'bodyE', T.primary)); return g; }
    const can = await group('What it can do');
    for (const line of ['Outline a deck from rough notes', 'Turn a spreadsheet into charts', 'Match your existing template', 'Write speaker notes for each slide']) {
      const r = box('HORIZONTAL', 'Can/' + line, { itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER'; can.appendChild(r);
      r.appendChild(icon('check', 14, C('success'))); r.appendChild(await txt(line, 'body', T.primary));
    }
    const tr = await group('Try asking');
    const ex = box('HORIZONTAL', 'Examples', { itemSpacing: 8 }); tr.appendChild(ex);
    for (const q of ['“Make a pitch deck from my notes”', '“Ten slides on Q3 sales”']) {
      const p = box('HORIZONTAL', 'Example', { paddingLeft: 10, paddingRight: 10, paddingTop: 6, paddingBottom: 6 }); p.cornerRadius = 8; p.fills = [C('surface1')];
      p.appendChild(await txt(q, 'body', T.primary)); ex.appendChild(p);
    }
    const nd = await group('Needs');
    const nr = box('HORIZONTAL', 'Needs row', { itemSpacing: 8 }); nd.appendChild(nr);
    nr.appendChild(await K.badge('Keynote', null)); nr.appendChild(await K.badge('Automation permission', 'warning'));
    const du = await group('Dots that can use it');
    for (const [name, shape, fam, on] of [['Kiki-03', 1, 'coral', false], ['Zuzu-21', 13, 'violet', true], ['Bibi-12', 4, 'sky', false]]) {
      const r = box('HORIZONTAL', 'Dot toggle/' + name, { itemSpacing: 10 }); r.counterAxisAlignItems = 'CENTER'; du.appendChild(r); r.layoutSizingHorizontal = 'FILL';
      r.appendChild(K.dotLogo(24, shape, fam));
      const n = await txt(name, 'body', T.primary); r.appendChild(n); n.layoutGrow = 1;
      r.appendChild(K.toggle(on));
    }
    sh.appendChild(await txt('Version 1.2 · Updated 28 Nov', 'cap', T.tertiary));
    sh.x = (1100 - sh.width) / 2; sh.y = 28;
  }
  return win;
}
