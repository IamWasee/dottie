// More pages, part 2: Smart Home and the three Brain tabs. Built by buildMorePages (92-more.js).

async function smartHomePage(K) {
  const { C, T, box, txt, icon } = K;
  const H = await morePage(K, 'Smart Home', 'Smart Home', 'Smart Home', 720);
  H.tools.appendChild(await K.button('Find on Wi-Fi', 'primary', 'wifi')); H.placeTools();
  await moreIntro(K, H, 'Dottie runs your house. Try saying:');
  const tries = box('HORIZONTAL', 'Try saying', { itemSpacing: 6 }); H.col.appendChild(tries);
  for (const s of ['put YouTube on the TV', 'dim the living room to 30', 'next episode of Bluey']) tries.appendChild(await K.chip('“' + s + '”', false));

  // Devices already set up, as tiles.
  const g = box('VERTICAL', 'Group/Your devices', { itemSpacing: 8 }); H.col.appendChild(g); g.layoutSizingHorizontal = 'FILL';
  g.appendChild(await txt('Your devices', 'bodyE', T.primary));
  const tiles = box('HORIZONTAL', 'Devices', { itemSpacing: 12 }); g.appendChild(tiles);
  const tw = (H.CW - 24) / 3;
  for (const [name, kind, ic, status, state, action] of [['Living room TV', 'Android TV', 'tv', 'On · YouTube', 'done', 'Remote'],
    ['Hallway lights', 'Philips Hue · 3 lights', 'bulb', 'Off', 'idle', 'Turn on'], ['Movie night', 'Apple Home scene', 'home', 'Runs a Shortcut', 'idle', 'Run']]) {
    const t = box('VERTICAL', 'Device/' + name, { itemSpacing: 8, paddingLeft: 14, paddingRight: 14, paddingTop: 14, paddingBottom: 14 });
    t.resize(tw, 100); t.counterAxisSizingMode = 'FIXED'; t.cornerRadius = 10; t.fills = [C('surface1')]; t.strokes = [C('borderSubtle')]; tiles.appendChild(t);
    t.appendChild(moreTile(K, ic, 32, ic === 'tv' ? 'indigo' : ic === 'bulb' ? 'amber' : 'teal'));
    const tt = box('VERTICAL', 'Text', { itemSpacing: 2 }); t.appendChild(tt);
    tt.appendChild(await txt(name, 'bodyE', T.primary)); tt.appendChild(await txt(kind, 'cap', T.tertiary));
    const st = box('HORIZONTAL', 'Status', { itemSpacing: 6 }); st.counterAxisAlignItems = 'CENTER'; t.appendChild(st); st.layoutSizingHorizontal = 'FILL';
    st.appendChild(K.statusDot(state, 6)); const sl = await txt(status, 'cap', T.secondary); st.appendChild(sl); sl.layoutGrow = 1;
    st.appendChild(await K.button(action, 'plain'));
  }

  // Adding something new: one row per kind, the Home Assistant one open.
  const rows = await moreGroup(K, H.col, 'Add something', 'Pick what you have. Each one shows only the steps it needs.');
  await moreRow(K, rows, 'Add/Android TV', 'Android, Google or Fire TV', 'Turn on network debugging on the TV, then type its address. Needs adb, which Dottie installs.', [await K.button('Set up', 'secondary')], moreTile(K, 'tv', 32, 'indigo'));
  await moreRow(K, rows, 'Add/Roku', 'Roku', 'Works over Wi-Fi with nothing to install.', [await K.button('Set up', 'secondary')], moreTile(K, 'tv', 32, 'violet'));
  await moreRow(K, rows, 'Add/Any other TV', 'Any other TV', 'A USB capture card lets Dottie see it, a keyboard adapter lets her press keys.', [await K.button('Set up', 'secondary')], moreTile(K, 'tv', 32, 'sky'));
  await moreRow(K, rows, 'Add/Philips Hue', 'Philips Hue', 'Press the round button on the bridge, then Connect.', [await K.button('Connect', 'secondary')], moreTile(K, 'bulb', 32, 'amber'));
  await moreRow(K, rows, 'Add/Home Assistant (open)', 'Home Assistant', 'Connects almost any smart device, HomeKit and Matter ones too.', [K.icon('chevronDown', 14, T.tertiary)], moreTile(K, 'home', 32, 'sky'));
  const form = box('VERTICAL', 'Home Assistant form', { itemSpacing: 8, paddingLeft: 56, paddingRight: 12, paddingBottom: 12 }); rows.appendChild(form); form.layoutSizingHorizontal = 'FILL';
  form.appendChild(await moreField(K, 'Address', 'http://homeassistant.local:8123', H.CW - 68, 28, true));
  form.appendChild(await moreField(K, 'Access token', '••••••••••••••••  (pasted, kept in the Keychain)', H.CW - 68, 28));
  form.appendChild(await K.button('Connect', 'primary'));
  await moreRow(K, rows, 'Add/Apple Home', 'Apple Home', 'Make a Shortcut for each scene (“Movie night”) and Dottie runs it by name.', [await K.button('Open Shortcuts', 'plain', 'opened')], moreTile(K, 'home', 32, 'coral'));
  return H.win;
}

// Brain has three tabs in the toolbar; each tab is its own frame.
const BRAIN_TABS = ['What she knows', 'Timeline', 'Tools and privacy'];
async function brainPage(K, tab) {
  const frameName = tab === 0 ? 'Brain' : 'Brain · ' + BRAIN_TABS[tab];
  const H = await morePage(K, frameName, 'Brain', 'Brain', tab === 0 ? undefined : 720);
  H.tools.appendChild(await K.segmented(BRAIN_TABS, tab));
  if (tab === 1) H.tools.appendChild(K.iconButton('search', 'Search'));
  H.placeTools();
  return H;
}

const BRAIN_FACTS = [
  ['About you', 'person', ['Sam Rivera, goes by Sam', 'Product designer, works from home', 'Lives in Lisbon']],
  ['How you like answers', 'chat', ['Short and direct', 'Step by step for study topics', 'Work in the open window, don’t open new tabs']],
  ['Projects', 'folder', ['Perfect Brew website, due Friday', 'Q3 sales deck for Alex', 'Spanish lessons, level A2']],
  ['Apps you use', 'apps', ['Safari, Figma, Notes, Spotify', 'Xero for invoices', 'Telegram on the phone']],
  ['People', 'person', ['Alex, teammate (sales)', 'Mum, calls on Sundays']],
  ['Goals', 'star', ['Reach Spanish B1 by June', 'Ship the café site this week']]
];

async function brainKnowsPage(K) {
  const { C, T, box, txt, icon } = K;
  const H = await brainPage(K, 0);
  await moreIntro(K, H, 'Everything here stays on this Mac. Dottie reads it in every conversation, and you can change or remove any of it.');
  const gap = 16, cw = (H.CW - gap) / 2;
  const grid = box('HORIZONTAL', 'Facts', { itemSpacing: gap, counterAxisSpacing: gap }); grid.layoutWrap = 'WRAP'; H.col.appendChild(grid); grid.layoutSizingHorizontal = 'FILL';
  for (const [title, ic, lines] of BRAIN_FACTS) {
    const c = box('VERTICAL', 'Fact card/' + title, { itemSpacing: 8, paddingLeft: 14, paddingRight: 10, paddingTop: 10, paddingBottom: 14 });
    c.resize(cw, 100); c.counterAxisSizingMode = 'FIXED'; c.cornerRadius = 10; c.fills = [C('surface1')]; c.strokes = [C('borderSubtle')]; grid.appendChild(c);
    const h = box('HORIZONTAL', 'Header', { itemSpacing: 8 }); h.counterAxisAlignItems = 'CENTER'; c.appendChild(h); h.layoutSizingHorizontal = 'FILL';
    h.appendChild(icon(ic, 15, T.secondary)); const ht = await txt(title, 'bodyE', T.primary); h.appendChild(ht); ht.layoutGrow = 1;
    h.appendChild(K.iconButton('more', 'Edit or forget'));
    for (const l of lines) {
      const r = box('HORIZONTAL', 'Fact/' + l, { itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER'; c.appendChild(r);
      const dot = figma.createEllipse(); dot.resize(4, 4); dot.fills = [T.tertiary]; r.appendChild(dot);
      r.appendChild(await txt(l, 'body', T.primary));
    }
  }
  const add = box('HORIZONTAL', 'Add', { itemSpacing: 8 }); H.col.appendChild(add);
  add.appendChild(await K.button('Tell Dottie something', 'secondary', 'plus'));
  add.appendChild(await txt('Or just say “remember that I’m vegetarian”.', 'cap', T.tertiary));
  return H.win;
}

const TIMELINE = [
  ['Today', [['Searched Facebook for a café', '15:17 · screen job · Safari', 'opened', 'sky', true], ['Booked a table at Perfect Brew', '14:02 · talk · Safari', 'chat', 'sky']]],
  ['Yesterday', [['Opened the Q3 sales folder', '08:07 · talk · Finder', 'folder', 'indigo'], ['Moved the folder to the Desktop', '06:26 · talk · Finder', 'folder', 'indigo']]],
  ['Monday, 7 Dec', [['Standing waves, nodes and antinodes', '20:49 · talk · Safari', 'notes', 'amber'], ['Drew skydiver velocity on screen', '21:07 · drawing · Safari', 'sparkle', 'violet'],
    ['Watched a cooking video', '01:32 · on screen · Safari', 'photo', 'coral']]]
];

async function brainTimelinePage(K) {
  const { C, T, box, txt } = K;
  const H = await brainPage(K, 1);
  for (const [day, items] of TIMELINE) {
    const rows = await moreGroup(K, H.col, day);
    for (const [title, meta, ic, fam, open] of items) {
      await moreRow(K, rows, 'Moment/' + title + (open ? ' (open)' : ''), title, meta, [K.icon(open ? 'chevronDown' : 'chevron', 14, T.tertiary)], appTile(K, ic, fam, 28));
      if (!open) continue;
      const more = box('VERTICAL', 'What happened', { itemSpacing: 6, paddingLeft: 52, paddingRight: 12, paddingBottom: 12 }); rows.appendChild(more); more.layoutSizingHorizontal = 'FILL';
      more.appendChild(await txt('In the open Safari window, went to facebook.com and searched “Perfect Brew”. Found the café’s page first.', 'body', T.secondary, H.CW - 80));
      const acts = box('HORIZONTAL', 'Actions', { itemSpacing: 8 }); more.appendChild(acts);
      acts.appendChild(await K.badge('Finished', 'success')); acts.appendChild(await K.button('Forget this', 'destructive'));
    }
  }
  H.col.appendChild(await K.button('Show older', 'secondary'));
  return H.win;
}

async function brainToolsPage(K) {
  const { C, T, box, txt, icon } = K;
  const H = await brainPage(K, 2);
  const sees = await moreGroup(K, H.col, 'What Dottie sees');
  await moreRow(K, sees, 'Setting/Remember what’s on my screen', 'Remember what’s on my screen', 'Every few minutes, the app, window and a little of its text, read on this Mac. No screenshots kept.', [K.toggle(false)]);
  await moreRow(K, sees, 'Setting/App memory', 'Learn my apps as I use them', 'A memory of each app’s pages and buttons, so screen jobs find things faster. Never what you type.', [K.toggle(true)]);
  await moreRow(K, sees, 'Setting/Notice my routines', 'Notice my routines', 'App names only. After about a week she spots what you do at the same time most days.', [K.toggle(true)]);

  const nl = box('VERTICAL', 'Group/Never look at', { itemSpacing: 8 }); H.col.appendChild(nl); nl.layoutSizingHorizontal = 'FILL';
  nl.appendChild(await txt('Never look at', 'bodyE', T.primary));
  const chips = box('HORIZONTAL', 'Apps', { itemSpacing: 6, counterAxisSpacing: 6 }); chips.layoutWrap = 'WRAP'; nl.appendChild(chips); chips.layoutSizingHorizontal = 'FILL';
  for (const a of ['1Password', 'Bitwarden', 'Keychain Access', 'Passwords', 'Messages', 'WhatsApp', 'Signal']) {
    const c = await K.chip(a, false); c.appendChild(icon('close', 11, T.tertiary)); chips.appendChild(c);
  }
  chips.appendChild(await K.chip('Add app', true, 'plus'));

  const folders = await moreGroup(K, H.col, 'Folders the brain can read');
  await moreRow(K, folders, 'Folder/Brain notes', '~/Documents/Brain notes', null, [K.iconButton('close', 'Remove folder', T.tertiary)], moreTile(K, 'folder', 28));
  await moreRow(K, folders, 'Folder/Add', 'Add a folder…', null, [], moreTile(K, 'plus', 28));

  // Tools: keys and tokens are never shown, only that one is set.
  const tools = await moreGroup(K, H.col, 'Tools (MCP servers)', 'The brain and every Dot can use these on their next task. Keys stay hidden and live in the Keychain.');
  await moreRow(K, tools, 'Tool/Kaggle', 'Kaggle', 'npx mcp-remote kaggle.com/mcp · key set ••••', [await K.badge('Running', 'success'), await K.button('Edit', 'secondary')], appTile(K, 'code', 'sky', 28));
  await moreRow(K, tools, 'Tool/GitHub', 'GitHub', 'Signed in with GitHub · token set ••••', [await K.badge('Running', 'success'), await K.button('Edit', 'secondary')], appTile(K, 'code', 'indigo', 28));
  const add = box('HORIZONTAL', 'Tool actions', { itemSpacing: 8 }); H.col.appendChild(add);
  add.appendChild(await K.button('Add a tool', 'secondary', 'plus')); add.appendChild(await K.button('Paste JSON', 'plain'));
  const sp = box('HORIZONTAL', 'Spacer'); add.appendChild(sp); sp.layoutGrow = 1;
  add.appendChild(await K.button('Forget everything…', 'destructive'));
  return H.win;
}
