// Conversation sections (Wasee, 4 Dec: nested under Conversation in the sidebar):
// Apps she knows, Notes and drawings, Connections. One command builds all three into
// "Home · Conversation sections" on the Screens page.

async function buildConversationSections() {
  const ctx = await homeContext();
  const section = await freshSection('Screens', 'Home · Conversation sections');
  const L = kitFor(ctx, 'light'), D = kitFor(ctx, 'dark');
  const frames = [
    await appsWindow(L, false), await appsWindow(D, false), await appsWindow(L, true),
    await notesWindow(L), await notesWindow(D),
    await connectionsWindow(L), await connectionsWindow(D)
  ];
  layoutInSection(section, frames, 2);
  return 'Conversation sections built: Apps she knows, Notes and drawings, Connections';
}

const KNOWN_APPS = [
  // [name, where, icon, colour, tasks, last used]
  ['OpenEMR', 'Website', 'person', 'coral', 4, 'Today'],
  ['Xero', 'Website', 'receipt', 'teal', 6, 'Today'],
  ['Notes', 'Mac app', 'notes', 'amber', 3, 'Today'],
  ['Keynote', 'Mac app', 'deck', 'violet', 2, 'Yesterday'],
  ['Finder', 'Mac app', 'folder', 'sky', 5, '2 Dec'],
  ['Shopify admin', 'Website', 'apps', 'lime', 1, '28 Nov']
];

// Coloured rounded tile with a white glyph: stands in for an app's own icon.
function appTile(K, ic, fam, size) {
  const t = figma.createFrame(); t.name = 'App icon (placeholder)'; t.resize(size, size); t.cornerRadius = Math.round(size * 0.24);
  const v = K.dotVar(fam, 4); t.fills = [v ? bindPaint(v) : K.C('accent')];
  const g = K.icon(ic, Math.round(size * 0.55), solid('#FFFFFF')); t.appendChild(g); g.x = (size - g.width) / 2; g.y = (size - g.height) / 2;
  return t;
}

async function appsWindow(K, empty) {
  const { C, T, box, txt, icon } = K;
  const H = await K.homeWindow('Apps she knows' + (empty ? ' empty' : '') + ' · ' + (K.isDark ? 'Dark' : 'Light'), 'Apps she knows', 'Apps she knows');
  const { win, MX, MW } = H;
  H.tools.appendChild(await K.button('Watch me teach', 'primary', 'record')); H.placeTools();
  const body = figma.createFrame(); body.name = 'Page'; body.resize(MW, 720 - H.top); body.fills = []; body.clipsContent = true;
  win.appendChild(body); body.x = MX; body.y = H.top;

  if (empty) {
    const e = box('VERTICAL', 'Empty state', { itemSpacing: 12 }); e.counterAxisAlignItems = 'CENTER'; body.appendChild(e);
    e.appendChild(K.eyes(64, 18));
    e.appendChild(await txt('Show me how you do something', 't3', T.primary));
    const s = await txt('Do a task once while I watch, and I’ll remember how it works in that app. You can correct me any time.', 'body', T.secondary, 380);
    s.textAlignHorizontal = 'CENTER'; e.appendChild(s);
    const b = box('HORIZONTAL', 'Buttons', { paddingTop: 6 }); e.appendChild(b); b.appendChild(await K.button('Watch me', 'primary', 'record'));
    e.x = (MW - e.width) / 2; e.y = (body.height - e.height) / 2 - 20;
    return win;
  }

  // Left: search + apps
  const LW = 280;
  const list = figma.createFrame(); list.name = 'App list'; list.resize(LW, body.height); list.fills = []; body.appendChild(list);
  const lr = K.rule(1, body.height); body.appendChild(lr); lr.x = LW;
  const search = K.fixed(box('HORIZONTAL', 'Search field', { itemSpacing: 6, paddingLeft: 8 }), LW - 32, 28);
  search.counterAxisAlignItems = 'CENTER'; search.cornerRadius = 7; search.fills = [C('surface1')]; search.strokes = [C('borderSubtle')];
  list.appendChild(search); search.x = 16; search.y = 14;
  search.appendChild(icon('search', 14, T.tertiary)); search.appendChild(await txt('Search apps and sites', 'body', T.tertiary));
  const rows = box('VERTICAL', 'Rows', { itemSpacing: 2 }); list.appendChild(rows); rows.x = 8; rows.y = 54;
  for (const [name, where, ic, fam, tasks, last] of KNOWN_APPS) {
    const sel = name === 'OpenEMR';
    const r = K.fixed(box('HORIZONTAL', 'App row/' + name + (sel ? ' (selected)' : ''), { itemSpacing: 10, paddingLeft: 8, paddingRight: 10 }), LW - 16, 50);
    r.counterAxisAlignItems = 'CENTER'; r.cornerRadius = 8; if (sel) r.fills = [C('surface2')];
    r.appendChild(appTile(K, ic, fam, 32));
    const tc = box('VERTICAL', 'Text', { itemSpacing: 1 }); r.appendChild(tc); tc.layoutGrow = 1;
    tc.appendChild(await txt(name, 'bodyE', T.primary));
    tc.appendChild(await txt(tasks + (tasks === 1 ? ' task' : ' tasks') + ' · ' + where + ' · ' + last, 'cap', T.tertiary));
    rows.appendChild(r);
  }

  // Right: what she knows about OpenEMR
  const DX = LW + 1, DW = MW - DX;
  const det = figma.createFrame(); det.name = 'App page/OpenEMR'; det.resize(DW, body.height); det.fills = []; det.clipsContent = true; body.appendChild(det); det.x = DX;
  const col = box('VERTICAL', 'Content', { itemSpacing: 18, paddingLeft: 28, paddingRight: 28, paddingTop: 22, paddingBottom: 24 });
  col.resize(DW, 100); col.counterAxisSizingMode = 'FIXED'; col.primaryAxisSizingMode = 'AUTO'; det.appendChild(col);
  const head = box('HORIZONTAL', 'Header', { itemSpacing: 14 }); head.counterAxisAlignItems = 'CENTER'; col.appendChild(head); head.layoutSizingHorizontal = 'FILL';
  head.appendChild(appTile(K, 'person', 'coral', 52));
  const hc = box('VERTICAL', 'Name', { itemSpacing: 2 }); head.appendChild(hc); hc.layoutGrow = 1;
  hc.appendChild(await txt('OpenEMR', 't3', T.primary)); hc.appendChild(await txt('Website · clinic.example.org · learned 3 Dec', 'cap', T.tertiary));
  head.appendChild(await K.button('Teach a task', 'secondary', 'record'));

  const how = box('VERTICAL', 'How this app works', { itemSpacing: 6, paddingLeft: 14, paddingRight: 14, paddingTop: 12, paddingBottom: 12 });
  how.cornerRadius = 10; how.fills = [C('surface1')]; how.strokes = [C('borderSubtle')]; col.appendChild(how); how.layoutSizingHorizontal = 'FILL';
  const hh = box('HORIZONTAL', 'Title row', { itemSpacing: 8 }); hh.counterAxisAlignItems = 'CENTER'; hh.primaryAxisAlignItems = 'SPACE_BETWEEN';
  how.appendChild(hh); hh.layoutSizingHorizontal = 'FILL';
  hh.appendChild(await txt('How OpenEMR works', 'bodyE', T.primary)); hh.appendChild(await K.button('Edit', 'plain'));
  const ht = await txt('Patients live under Patient › New/Search. Forms save with the Save button at the bottom, not on Enter. Dates are DD/MM/YYYY. The session signs out after 15 minutes idle.', 'body', T.secondary, 400);
  how.appendChild(ht); ht.layoutSizingHorizontal = 'FILL';
  how.appendChild(await txt('Written by Dottie from watching you · updated yesterday', 'cap', T.tertiary));

  col.appendChild(await txt('Tasks she knows', 'bodyE', T.primary));
  const tasks = box('VERTICAL', 'Tasks', { itemSpacing: 0 }); tasks.cornerRadius = 10; tasks.strokes = [C('borderSubtle')]; tasks.clipsContent = true;
  col.appendChild(tasks); tasks.layoutSizingHorizontal = 'FILL';
  const list2 = [['Add a patient', '9 steps · done 46 times · 96% right', true], ['Book an appointment', '7 steps · done 12 times · 100% right'],
    ['Print a visit summary', '4 steps · done 5 times · 80% right'], ['Find a patient', '3 steps · done 31 times · 100% right']];
  for (const [name, meta, open] of list2) {
    if (tasks.children.length) { const d = K.rule(10, 1); tasks.appendChild(d); d.layoutSizingHorizontal = 'FILL'; }
    const r = box('VERTICAL', 'Task/' + name + (open ? ' (open)' : ''), { itemSpacing: 8, paddingLeft: 14, paddingRight: 14, paddingTop: 10, paddingBottom: 10 });
    tasks.appendChild(r); r.layoutSizingHorizontal = 'FILL';
    const top = box('HORIZONTAL', 'Row', { itemSpacing: 8 }); top.counterAxisAlignItems = 'CENTER'; r.appendChild(top); top.layoutSizingHorizontal = 'FILL';
    const n = await txt(name, 'bodyE', T.primary); top.appendChild(n); n.layoutGrow = 1;
    top.appendChild(await txt(meta, 'cap', T.tertiary)); top.appendChild(icon(open ? 'chevronDown' : 'chevron', 14, T.tertiary));
    if (open) {
      const steps = ['Open Patient › New/Search', 'Type first and last name', 'Type date of birth as DD/MM/YYYY', 'Pick sex and provider', '… 5 more steps'];
      for (let i = 0; i < steps.length; i++) {
        const s = box('HORIZONTAL', 'Step', { itemSpacing: 8 }); r.appendChild(s);
        const num = await txt(i < 4 ? String(i + 1) : '', 'cap', T.tertiary); num.resize(14, num.height); num.textAutoResize = 'HEIGHT'; s.appendChild(num);
        s.appendChild(await txt(steps[i], 'body', i < 4 ? T.secondary : T.tertiary));
      }
      const fix = box('HORIZONTAL', 'Problem and fix', { itemSpacing: 8, paddingLeft: 10, paddingRight: 10, paddingTop: 8, paddingBottom: 8 });
      fix.cornerRadius = 8; fix.fills = [C('surface1')]; r.appendChild(fix); fix.layoutSizingHorizontal = 'FILL';
      fix.appendChild(icon('learned', 14, C('success')));
      const ft = await txt('Fixed on 3 Dec: the date field rejected MM/DD/YYYY, so she now types DD/MM/YYYY.', 'cap', T.secondary, 360); fix.appendChild(ft); ft.layoutGrow = 1;
    }
  }

  col.appendChild(await txt('Shortcuts she uses here', 'bodyE', T.primary));
  const sc = box('HORIZONTAL', 'Shortcuts', { itemSpacing: 16 }); col.appendChild(sc);
  for (const [k, what] of [[['⌘', 'S'], 'Save the form'], [['⌘', 'F'], 'Find a patient'], [['Tab'], 'Next field']]) {
    const s = box('HORIZONTAL', 'Shortcut/' + what, { itemSpacing: 6 }); s.counterAxisAlignItems = 'CENTER'; sc.appendChild(s);
    for (const key of k) {
      const cap = box('HORIZONTAL', 'Key/' + key, { paddingLeft: 6, paddingRight: 6, paddingTop: 2, paddingBottom: 2 });
      cap.cornerRadius = 5; cap.strokes = [C('borderStrong')]; cap.appendChild(await txt(key, 'capE', T.primary)); s.appendChild(cap);
    }
    s.appendChild(await txt(what, 'cap', T.secondary));
  }

  col.appendChild(await txt('Your notes', 'bodyE', T.primary));
  const note = box('HORIZONTAL', 'Teach by typing', { paddingLeft: 12, paddingRight: 12, paddingTop: 10, paddingBottom: 10 });
  note.cornerRadius = 8; note.strokes = [C('borderStrong')]; col.appendChild(note); note.layoutSizingHorizontal = 'FILL';
  const nt = await txt('Always pick “Primary care” as the provider unless I say otherwise.', 'body', T.primary, 400); note.appendChild(nt); nt.layoutSizingHorizontal = 'FILL';
  const foot = box('HORIZONTAL', 'Forget', { paddingTop: 4 }); col.appendChild(foot);
  foot.appendChild(await K.button('Forget this app', 'destructive', 'trash'));
  return win;
}
