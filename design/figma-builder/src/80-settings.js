// Settings window (brief §4 Settings + Usage and plan, opened from the gear beside the account
// row). Native Mac settings layout: groups on the left, grouped form rows on the right.
// Lands in "Settings" on the Screens page.

Object.assign(ICONS, {
  keyboard: '<rect x="3" y="6" width="18" height="12" rx="2"/><path d="M7 10h.01M11 10h.01M15 10h.01M7 14h10"/>',
  shield: '<path d="M12 3.5l7 3v5.5c0 4.2-3 7.4-7 8.5-4-1.1-7-4.3-7-8.5V6.5z"/>',
  download: '<path d="M12 4v11M7 10.5l5 5 5-5M5 20h14"/>',
  info: '<circle cx="12" cy="12" r="8.5"/><path d="M12 11v5.5M12 7.8v.2"/>',
  play: '<path d="M8 5.5v13l10-6.5z"/>',
  updown: '<path d="M8 9.5l4-4 4 4M8 14.5l4 4 4-4"/>'
});

const SETTINGS_GROUPS = [
  // [label, icon, Dot colour family]
  ['Usage and plan', 'usage', 'teal'], ['General', 'settings', 'indigo'], ['Voice', 'speaker', 'pink'], ['Shortcuts', 'keyboard', 'violet'],
  ['Permissions', 'lock', 'coral'], ['Privacy and memory', 'shield', 'sky'], ['Working on its own', 'repeat', 'amber'],
  ['Updates', 'download', 'mint'], ['Check everything', 'check', 'lime'], ['About', 'info', 'lemon']
];

async function buildSettings() {
  const ctx = await homeContext();
  const section = await freshSection('Screens', 'Settings');
  const frames = [];
  for (const [page, mode] of [['Usage and plan', 'light'], ['Usage and plan', 'dark'], ['General', 'light'], ['Voice', 'light'], ['Permissions', 'light'], ['Account', 'light'],
    ['Shortcuts', 'light'], ['Privacy and memory', 'light'], ['Working on its own', 'light'], ['Updates', 'light'], ['Check everything', 'light'], ['About', 'light']]) {
    frames.push(await settingsWindow(kitFor(ctx, mode), page));
  }
  layoutInSection(section, frames, 2);
  return 'Settings built: all 10 groups plus Account';
}

async function settingsWindow(K, pageName) {
  const { C, T, box, txt, icon, fixed } = K;
  const W = 820, HGT = 620, SW = 210;
  const win = figma.createFrame(); win.name = 'Settings · ' + pageName + ' · ' + (K.isDark ? 'Dark' : 'Light');
  win.resize(W, HGT); win.cornerRadius = 12; win.clipsContent = true; win.fills = [C('background')]; win.strokes = [C('borderSubtle')];

  // Left: account, search, groups
  const side = figma.createFrame(); side.name = 'Sidebar'; side.resize(SW, HGT); side.fills = [C('surface1')]; win.appendChild(side);
  const sr = K.rule(1, HGT); side.appendChild(sr); sr.x = SW - 1;
  ['#FF5F57', '#FEBC2E', '#28C840'].forEach((hex, i) => {
    const l = figma.createEllipse(); l.name = 'Window control'; l.resize(12, 12); l.fills = [solid(hex)]; side.appendChild(l); l.x = 20 + i * 20; l.y = 20;
  });
  const search = fixed(box('HORIZONTAL', 'Search field', { itemSpacing: 6, paddingLeft: 8 }), SW - 24, 28);
  search.counterAxisAlignItems = 'CENTER'; search.cornerRadius = 7; search.fills = [C('surface2')];
  side.appendChild(search); search.x = 12; search.y = 50;
  search.appendChild(icon('search', 14, T.tertiary)); search.appendChild(await txt('Search', 'body', T.tertiary));
  const list = box('VERTICAL', 'Groups', { itemSpacing: 2 }); side.appendChild(list); list.x = 8; list.y = 90;
  const acc = fixed(box('HORIZONTAL', 'Group/Account' + (pageName === 'Account' ? ' (selected)' : ''), { itemSpacing: 10, paddingLeft: 8 }), SW - 16, 48);
  acc.counterAxisAlignItems = 'CENTER'; acc.cornerRadius = 8; if (pageName === 'Account') acc.fills = [C('accentSubtle')];
  const av = fixed(box('HORIZONTAL', 'Avatar'), 32, 32); av.cornerRadius = 16; av.fills = [C('accentSubtle')];
  av.primaryAxisAlignItems = 'CENTER'; av.counterAxisAlignItems = 'CENTER'; av.appendChild(await txt('S', 'bodyE', C('accentText'))); acc.appendChild(av);
  const an = box('VERTICAL', 'Who', { itemSpacing: 1 }); acc.appendChild(an);
  an.appendChild(await txt('Sam Rivera', 'bodyE', T.primary)); an.appendChild(await txt('Free plan', 'cap', T.tertiary));
  list.appendChild(acc);
  const gap = box('VERTICAL', 'Gap'); gap.resize(10, 6); gap.primaryAxisSizingMode = 'FIXED'; list.appendChild(gap);
  for (const [label, ic, fam] of SETTINGS_GROUPS) {
    const on = label === pageName;
    const it = fixed(box('HORIZONTAL', 'Group/' + label + (on ? ' (selected)' : ''), { itemSpacing: 8, paddingLeft: 8 }), SW - 16, 28);
    it.counterAxisAlignItems = 'CENTER'; it.cornerRadius = 6; if (on) it.fills = [C('accentSubtle')];
    const tile = fixed(box('HORIZONTAL', 'Icon tile'), 20, 20); tile.cornerRadius = 5; tile.primaryAxisAlignItems = 'CENTER'; tile.counterAxisAlignItems = 'CENTER';
    const v = K.dotVar(fam, 4); tile.fills = [v ? bindPaint(v) : C('accent')]; tile.appendChild(icon(ic, 13, solid('#FFFFFF'))); it.appendChild(tile);
    it.appendChild(await txt(label, on ? 'bodyE' : 'body', on ? C('accentText') : T.primary));
    list.appendChild(it);
  }

  // Right: title and grouped forms
  const MX = SW, MW = W - SW, CW = MW - 56;
  const title = await txt(pageName, 'head', T.primary); win.appendChild(title); title.x = MX + 28; title.y = (52 - title.height) / 2;
  const pane = figma.createFrame(); pane.name = 'Page'; pane.resize(MW, HGT - 52); pane.fills = []; pane.clipsContent = true; win.appendChild(pane); pane.x = MX; pane.y = 52;
  const col = box('VERTICAL', 'Content', { itemSpacing: 20, paddingLeft: 28, paddingRight: 28, paddingTop: 8, paddingBottom: 24 });
  col.resize(MW, 100); col.counterAxisSizingMode = 'FIXED'; col.primaryAxisSizingMode = 'AUTO'; pane.appendChild(col);

  async function group(heading) {
    const g = box('VERTICAL', 'Form group' + (heading ? '/' + heading : ''), { itemSpacing: 6 }); col.appendChild(g); g.layoutSizingHorizontal = 'FILL';
    if (heading) g.appendChild(await txt(heading, 'bodyE', T.primary));
    const card = box('VERTICAL', 'Rows'); card.cornerRadius = 10; card.fills = [C('surface1')]; card.strokes = [C('borderSubtle')]; card.clipsContent = true;
    g.appendChild(card); card.layoutSizingHorizontal = 'FILL';
    return card;
  }
  async function row(card, label, sub, control, labelStyle) {
    if (card.children.length) { const d = K.rule(CW - 12, 1); card.appendChild(d); d.layoutSizingHorizontal = 'FILL'; }
    const r = box('HORIZONTAL', 'Row/' + label, { itemSpacing: 12, paddingLeft: 12, paddingRight: 12, paddingTop: 10, paddingBottom: 10 });
    r.counterAxisAlignItems = 'CENTER'; card.appendChild(r); r.layoutSizingHorizontal = 'FILL';
    const tc = box('VERTICAL', 'Label', { itemSpacing: 2 }); r.appendChild(tc); tc.layoutGrow = 1;
    tc.appendChild(await txt(label, labelStyle || 'body', T.primary));
    if (sub) { const s = await txt(sub, 'cap', T.tertiary, 320); tc.appendChild(s); s.layoutSizingHorizontal = 'FILL'; }
    if (control) r.appendChild(await control());
    return r;
  }
  const toggle = on => async () => K.toggle(on);
  const picker = value => async () => {
    const p = box('HORIZONTAL', 'Picker/' + value, { itemSpacing: 6, paddingLeft: 10, paddingRight: 6, paddingTop: 3, paddingBottom: 3 });
    p.counterAxisAlignItems = 'CENTER'; p.cornerRadius = 6; p.fills = [C('background')]; p.strokes = [C('borderStrong')];
    p.appendChild(await txt(value, 'body', T.primary)); p.appendChild(icon('updown', 12, T.secondary)); return p;
  };
  const meter = (used, cap, warn) => async () => {
    const m = box('HORIZONTAL', 'Meter row', { itemSpacing: 10 }); m.counterAxisAlignItems = 'CENTER';
    const tr = figma.createFrame(); tr.name = 'Meter'; tr.resize(160, 6); tr.cornerRadius = 3; tr.fills = [C('surface3')];
    const f = figma.createRectangle(); f.resize(Math.max(6, Math.round(160 * used / cap)), 6); f.cornerRadius = 3; f.fills = [warn ? C('warning') : C('accent')]; tr.appendChild(f);
    m.appendChild(tr);
    const t = await txt(used + ' of ' + cap, 'cap', warn ? C('warningText') : T.secondary); t.textAlignHorizontal = 'RIGHT'; t.resize(56, t.height); t.textAutoResize = 'HEIGHT';
    m.appendChild(t); return m;
  };
  const value = (v, paint) => async () => txt(v, 'body', paint || T.secondary);
  const keys = combo => async () => {
    const k = box('HORIZONTAL', 'Shortcut', { itemSpacing: 4 });
    for (const c of combo) {
      const cap = box('HORIZONTAL', 'Key/' + c, { paddingLeft: 6, paddingRight: 6, paddingTop: 2, paddingBottom: 2 });
      cap.cornerRadius = 5; cap.fills = [C('background')]; cap.strokes = [C('borderStrong')]; cap.appendChild(await txt(c, 'capE', T.primary)); k.appendChild(cap);
    }
    return k;
  };
  function status(state) {
    return async () => {
      const s = box('HORIZONTAL', 'Status/' + state, { itemSpacing: 8 }); s.counterAxisAlignItems = 'CENTER';
      if (state === 'allowed') { s.appendChild(icon('doneCircle', 14, C('success'))); s.appendChild(await txt('Allowed', 'body', T.secondary)); }
      else if (state === 'off') { s.appendChild(await txt('Off', 'bodyE', C('warningText'))); s.appendChild(await K.button('Open System Settings', 'secondary')); }
      else s.appendChild(await txt('Not asked yet', 'body', T.tertiary));
      return s;
    };
  }

  if (pageName === 'Usage and plan') {
    const plan = await group(null);
    await row(plan, 'Free plan', 'Voice asks and screen jobs reset every day at midnight. Dots need Premium.', async () => K.button('Upgrade to Premium', 'primary'), 'head');
    const today = await group('Today');
    await row(today, 'Voice asks', null, meter(23, 50));
    await row(today, 'Screen jobs', 'Resets in 6 h 12 min', meter(7, 10, true));
    await row(today, 'Dot tasks', null, async () => K.badge('Premium', 'premium'));
    const month = await group('This month');
    await row(month, 'Voice asks', null, value('412'));
    await row(month, 'Screen jobs', null, value('96'));
    await row(month, 'Drawings', null, value('31'));
    const bill = await group('Billing history');
    await row(bill, 'No payments yet', 'Receipts appear here after your first payment.', null);
  } else if (pageName === 'General') {
    const g = await group(null);
    await row(g, 'Open Dottie at login', null, toggle(true));
    await row(g, 'Show Dottie’s cursor', 'The blue pointer she uses to show and click things.', toggle(true));
    await row(g, 'Live in the notch', 'On Macs without a notch she sits in a small pill at the top centre.', toggle(true));
    await row(g, 'Show the menu bar icon', null, toggle(true));
    const a = await group('Appearance');
    await row(a, 'Home window', null, picker('Match the system'));
    await row(a, 'Celebrations', 'A small burst of confetti when a Dot finishes a big job.', toggle(false));
  } else if (pageName === 'Voice') {
    const v = await group('Her voice');
    const voices = [['Jarvis', 'Calm and clear', true], ['Butler', 'Polite and a little formal'], ['Heart', 'Warm and friendly'], ['Bella', 'Bright and upbeat'], ['Emma', 'Soft and gentle']];
    for (const [name, desc, on] of voices) {
      const r = await row(v, name, desc, async () => K.iconButton('play', 'Preview ' + name, C('accentText')));
      const radio = figma.createFrame(); radio.name = 'Radio/' + (on ? 'On' : 'Off'); radio.resize(16, 16); radio.cornerRadius = 8;
      if (on) { radio.fills = [C('accent')]; const d = figma.createEllipse(); d.resize(6, 6); d.fills = [solid('#FFFFFF')]; radio.appendChild(d); d.x = 5; d.y = 5; }
      else { radio.fills = [C('background')]; radio.strokes = [C('borderStrong')]; }
      r.insertChild(0, radio);
    }
    const t = await group('Talking');
    await row(t, 'Speak answers out loud', 'When off, answers show in the notch as text only.', toggle(true));
    await row(t, 'How much she talks', null, async () => K.segmented(['Less', 'Normal', 'More'], 0));
    await row(t, 'Personality', null, picker('Friendly'));
  } else if (pageName === 'Permissions') {
    const intro = box('HORIZONTAL', 'Intro', { itemSpacing: 12 }); intro.counterAxisAlignItems = 'CENTER'; col.appendChild(intro); intro.layoutSizingHorizontal = 'FILL';
    const it = await txt('Dottie needs these to see, hear and click for you. macOS asks you to confirm each one.', 'body', T.secondary, 360); intro.appendChild(it); it.layoutGrow = 1;
    intro.appendChild(await K.button('Allow everything', 'secondary'));
    const p = await group(null);
    const perms = [['Accessibility', 'To click and type in other apps', 'allowed'], ['Screen Recording', 'To see what’s on your screen', 'off'],
      ['Microphone', 'To hear you when you hold ⌃ ⌥', 'allowed'], ['Speech Recognition', 'To turn your voice into text', 'allowed'],
      ['Input Monitoring', 'For the talk shortcut', 'allowed'], ['Notifications', 'Asked when your first Dot starts', 'ask'],
      ['Automation', 'Asked the first time she uses Finder or a browser', 'ask'], ['Calendars', 'To answer questions about your day', 'allowed'],
      ['Reminders', 'Asked the first time you mention one', 'ask'], ['Contacts', 'Asked the first time you mention someone', 'ask'],
      ['Camera', 'Asked the first time you show her something', 'ask'], ['Local Network', 'To find your phone and smart home devices', 'allowed']];
    for (const [name, why, st] of perms) await row(p, name, why, status(st));
  } else if (pageName === 'Shortcuts') {
    const g = await group(null);
    await row(g, 'Talk to Dottie', 'Hold, speak, let go.', keys(['⌃', '⌥']));
    await row(g, 'Dictation', 'Types what you say into any text field.', keys(['⌃', '⌥', 'D']));
    await row(g, 'Type to ask', null, keys(['⌥', 'Space']));
    await row(g, 'Fix my text', 'Fixes spelling and grammar in the selected text.', keys(['⌃', '⌥', 'F']));
    await row(g, 'Tuck the Dots dock away', null, keys(['⌃', '⌥', '.']));
    const r = await group(null);
    await row(r, 'Restore the default shortcuts', null, async () => K.button('Restore', 'secondary'));
  } else if (pageName === 'Privacy and memory') {
    const g = await group('Memory');
    await row(g, 'Remember what’s on screen', 'Lets her answer “what was that page I had open yesterday?”. Stays on this Mac.', toggle(true));
    await row(g, 'Keep typed text out of Watch me', 'Recordings never include what you type.', toggle(true));
    await row(g, 'Keep for', null, picker('30 days'));
    const f = await group(null);
    await row(f, 'Forget everything', 'Deletes her memory, recordings and learned apps. Notes and Dots stay.', async () => K.button('Forget everything', 'destructive'));
  } else if (pageName === 'Working on its own') {
    const g = await group('Away mode');
    await row(g, 'Keep working when I’m away', 'Dots carry on while the Mac is locked. Risky actions still wait for you.', toggle(true));
    await row(g, 'Ask me on my phone', 'Questions and approvals go to Telegram while you’re away.', toggle(true));
    await row(g, 'Phone', 'Paired in Connections.', value('Sam’s iPhone'));
    const l = await group('Limits');
    await row(l, 'Dots running at once', null, picker('Up to 20'));
    await row(l, 'Stop a screen job after', null, picker('30 minutes'));
  } else if (pageName === 'Updates') {
    const g = await group(null);
    await row(g, 'Dottie 2.4.1', 'You have the latest version. Checked today at 9:12.', async () => K.button('Check now', 'secondary'), 'bodyE');
    await row(g, 'Update automatically', null, toggle(true));
    await row(g, 'Get beta updates', 'Earlier features, a few more bugs.', toggle(false));
    const n = await group('What’s new in 2.4');
    await row(n, 'Notes board', 'Save any drawing to your notes and replay it step by step.', null);
    await row(n, 'Faster screen jobs', 'Repeated jobs skip steps she already knows.', null);
  } else if (pageName === 'Check everything') {
    const intro = box('HORIZONTAL', 'Intro', { itemSpacing: 12 }); intro.counterAxisAlignItems = 'CENTER'; col.appendChild(intro); intro.layoutSizingHorizontal = 'FILL';
    const it = await txt('Runs a quick test of everything Dottie needs, and says how to fix anything that fails.', 'body', T.secondary, 360); intro.appendChild(it); it.layoutGrow = 1;
    intro.appendChild(await K.button('Run again', 'secondary', 'repeat'));
    const g = await group('Last run · today 9:14 · 11 of 12 passed');
    const res = (ok, note) => async () => {
      const s = box('HORIZONTAL', 'Result/' + (ok ? 'Passed' : 'Failed'), { itemSpacing: 6 }); s.counterAxisAlignItems = 'CENTER';
      s.appendChild(icon(ok ? 'doneCircle' : 'alert', 14, ok ? C('success') : C('destructiveText')));
      s.appendChild(await txt(note, 'body', ok ? T.secondary : C('destructiveText'))); return s;
    };
    await row(g, 'Microphone', null, res(true, 'Hears you'));
    await row(g, 'Speech to text', null, res(true, '0.4 s'));
    await row(g, 'Her voice', null, res(true, 'Kokoro ready'));
    await row(g, 'Seeing the screen', 'Screen Recording is off.', res(false, 'Failed'));
    await row(g, 'Clicking and typing', null, res(true, 'Works'));
    await row(g, 'Internet', null, res(true, 'Connected'));
    await row(g, 'Dots runtime', null, res(true, 'Installed'));
  } else if (pageName === 'About') {
    const head = box('VERTICAL', 'App', { itemSpacing: 8, paddingTop: 16 }); head.counterAxisAlignItems = 'CENTER'; col.appendChild(head); head.layoutSizingHorizontal = 'FILL';
    head.appendChild(K.eyes(64, 18));
    head.appendChild(await txt('Dottie', 't3', T.primary));
    head.appendChild(await txt('Version 2.4.1 (812)', 'body', T.secondary));
    const g = await group(null);
    await row(g, 'Help and guides', null, async () => icon('chevron', 14, T.tertiary));
    await row(g, 'Send feedback', null, async () => icon('chevron', 14, T.tertiary));
    await row(g, 'Privacy policy', null, async () => icon('chevron', 14, T.tertiary));
    await row(g, 'Open-source licences', 'Kokoro voices, fonts and libraries Dottie uses.', async () => icon('chevron', 14, T.tertiary));
  } else if (pageName === 'Account') {
    const head = box('HORIZONTAL', 'Profile', { itemSpacing: 14 }); head.counterAxisAlignItems = 'CENTER'; col.appendChild(head);
    const big = fixed(box('HORIZONTAL', 'Avatar'), 56, 56); big.cornerRadius = 28; big.fills = [C('accentSubtle')];
    big.primaryAxisAlignItems = 'CENTER'; big.counterAxisAlignItems = 'CENTER'; big.appendChild(await txt('S', 't3', C('accentText'))); head.appendChild(big);
    const hn = box('VERTICAL', 'Name', { itemSpacing: 2 }); head.appendChild(hn);
    hn.appendChild(await txt('Sam Rivera', 't3', T.primary)); hn.appendChild(await txt('sam@example.com · Free plan', 'body', T.secondary));
    const a = await group(null);
    await row(a, 'Name', null, value('Sam Rivera'));
    await row(a, 'Email', null, value('sam@example.com'));
    await row(a, 'Plan', 'Usage and billing are in Usage and plan.', value('Free'));
    const d = await group('Claude account for Dots');
    await row(d, 'Connected', 'Dots run on this account. Its usage counts against its own limits.', async () => K.button('Change', 'secondary'));
    const s = await group(null);
    await row(s, 'Sign out of Dottie', 'Your Dots stop and your notes stay on this Mac.', async () => K.button('Sign out', 'secondary'));
  }
  return win;
}
