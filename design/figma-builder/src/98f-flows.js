// Key flows (brief §7) as frame sequences on a desktop. Flows F (add a skill) and G (draw and explain)
// reuse the Skills and Drawings screens; the prototype command links every flow end to end.

async function buildFlows() {
  const ctx = await homeContext();
  ctx.notchSet = pageNamed('Components').findOne(n => n.type === 'COMPONENT_SET' && n.name === 'Notch island');
  const K = kitFor(ctx, 'light'), FK = kitFor(ctx, 'float');
  let n = 0;
  for (const [key, title, steps] of FLOW_STEPS) {
    const section = await freshSection('Screens', 'Flow ' + key + ' · ' + title);
    const frames = [];
    for (let i = 0; i < steps.length; i++) frames.push(await flowStep(ctx, K, FK, key, i + 1, steps[i]));
    layoutInSection(section, frames, 4);
    n += frames.length;
  }
  return 'Flows A, B, C, D, E and H built (' + n + ' frames). Run "Link the prototype" next.';
}

async function flowStep(ctx, K, FK, key, i, [title, caption, notch, build]) {
  const wrap = figma.createFrame(); wrap.name = key + i + ' · ' + title; wrap.resize(960, 690); wrap.fills = []; wrap.clipsContent = false;
  const scr = wallFrame('Screen', 960, 600); wrap.appendChild(scr);
  const bar = figma.createFrame(); bar.name = 'Menu bar'; bar.resize(960, 24); bar.fills = [solid('#1C1C1E')]; bar.opacity = 0.85; scr.appendChild(bar);
  const icon = svgNode(18, 18, MENUBAR_SVG.replace(/#000/g, '#FFFFFF'), 'Dottie menu bar icon'); scr.appendChild(icon); icon.x = 960 - 140; icon.y = 3;
  if (notch) { const nn = notchInstance(ctx, notch); scr.appendChild(nn); nn.x = (960 - nn.width) / 2; nn.y = 0; }
  if (build) await build({ ctx, K, FK, scr });
  const cap = await K.txt(caption, 'body', solid('#1D1D1F'), 900); wrap.appendChild(cap); cap.x = 0; cap.y = 614;
  return wrap;
}

// A plain light window in the middle of the screen; returns its content column.
async function flowWindow(K, scr, w, h, title) {
  const win = figma.createFrame(); win.name = 'Window/' + title; win.resize(w, h); win.cornerRadius = 12; win.clipsContent = true;
  win.fills = [K.C('background')]; win.strokes = [K.C('borderSubtle')]; scr.appendChild(win); win.x = (960 - w) / 2; win.y = 60 + (520 - h) / 2;
  if (K.effect) await win.setEffectStyleIdAsync(K.effect.id);
  ['#FF5F57', '#FEBC2E', '#28C840'].forEach((hex, j) => { const l = figma.createEllipse(); l.resize(12, 12); l.fills = [solid(hex)]; win.appendChild(l); l.x = 16 + j * 20; l.y = 16; });
  const col = K.box('VERTICAL', 'Content', { itemSpacing: 14, paddingLeft: 32, paddingRight: 32, paddingTop: 48, paddingBottom: 28 });
  col.resize(w, 100); col.counterAxisSizingMode = 'FIXED'; col.counterAxisAlignItems = 'CENTER'; win.appendChild(col);
  return col;
}
async function centred(K, col, s, style, paint, w) { const t = await K.txt(s, style, paint || K.T.primary, w || 420); t.textAlignHorizontal = 'CENTER'; col.appendChild(t); return t; }
async function lightApp(scr, title) {
  const app = figma.createFrame(); app.name = 'App window: ' + title; app.resize(620, 400); app.cornerRadius = 12; app.fills = [solid('#FFFFFF')]; app.strokes = [solid('#D8D8DE')];
  scr.appendChild(app); app.x = 60; app.y = 150; return app;
}
async function permissionList(K, col, granted) {
  const list = K.box('VERTICAL', 'Permissions', { itemSpacing: 6 }); col.appendChild(list); list.layoutSizingHorizontal = 'FILL';
  const rows = [['Accessibility', 'To click and type for you'], ['Screen Recording', 'To see what you see'], ['Microphone', 'To hear you'], ['Speech Recognition', 'To turn speech into text'], ['Input Monitoring', 'For the talk shortcut']];
  for (let j = 0; j < rows.length; j++) {
    const r = K.box('HORIZONTAL', 'Permission row/' + rows[j][0], { itemSpacing: 10, paddingLeft: 12, paddingRight: 12, paddingTop: 8, paddingBottom: 8 });
    r.counterAxisAlignItems = 'CENTER'; r.cornerRadius = 8; r.fills = [K.C('surface1')]; list.appendChild(r); r.layoutSizingHorizontal = 'FILL';
    const tc = K.box('VERTICAL', 'Text', { itemSpacing: 1 }); r.appendChild(tc); tc.layoutGrow = 1;
    tc.appendChild(await K.txt(rows[j][0], 'bodyE', K.T.primary)); tc.appendChild(await K.txt(rows[j][1], 'cap', K.T.tertiary));
    r.appendChild(j < granted ? K.icon('doneCircle', 16, K.C('success')) : K.icon('todoCircle', 16, K.T.tertiary));
  }
}
async function dockAt(FK, scr, states) {
  const d = FK.box('VERTICAL', 'Dots dock', { itemSpacing: 8, paddingLeft: 8, paddingRight: 8, paddingTop: 8, paddingBottom: 8 }); d.cornerRadius = 14; d.fills = [FK.F('panel')];
  states.forEach((s, j) => d.appendChild(dotTile(FK, j, s)));
  scr.appendChild(d); d.x = 960 - d.width - 6; d.y = (600 - d.height) / 2; return d;
}

const FLOW_STEPS = [
  ['A', 'First run', [
    ['Welcome', 'Open Dottie from the DMG. Her eyes appear in the notch and blink; one line on what she is.', 'Closed', async ({ K, scr }) => {
      const c = await flowWindow(K, scr, 520, 360, 'Welcome'); c.appendChild(K.eyes(72, 20));
      await centred(K, c, 'Hi, I’m Dottie', 't1');
      await centred(K, c, 'I can see your screen, hear you and click for you, only when you ask.', 'body', K.T.secondary, 380);
      c.appendChild(await K.button('Let’s go', 'primary'));
    }],
    ['Let me see and help', 'One screen for the 5 must-have permissions, each with a reason. One Allow button walks through them; rows turn green as they’re granted.', 'Closed', async ({ K, scr }) => {
      const c = await flowWindow(K, scr, 520, 470, 'Permissions'); await centred(K, c, 'Let me see and help', 't3');
      await permissionList(K, c, 2); c.appendChild(await K.button('Allow the next one', 'primary'));
    }],
    ['Dottie will reopen', 'macOS asks to quit and reopen after Screen Recording. Say so before it happens.', 'Closed', async ({ K, scr }) => {
      const c = await flowWindow(K, scr, 460, 300, 'Reopen'); c.appendChild(K.icon('repeat', 32, K.C('accentText')));
      await centred(K, c, 'Dottie will reopen', 't3');
      await centred(K, c, 'macOS needs to restart Dottie after Screen Recording. You’ll land right back here.', 'body', K.T.secondary, 360);
      c.appendChild(await K.button('Quit and reopen', 'primary'));
    }],
    ['Pick a voice', 'Five voices with play buttons, and how much she talks.', 'Closed', async ({ K, scr }) => {
      const c = await flowWindow(K, scr, 640, 380, 'Voice'); await centred(K, c, 'Pick a voice', 't3');
      const row = K.box('HORIZONTAL', 'Voices', { itemSpacing: 10 }); c.appendChild(row);
      for (const [v, on] of [['Jarvis', true], ['Butler'], ['Heart'], ['Bella'], ['Emma']]) {
        const card = K.box('VERTICAL', 'Voice card/' + v + (on ? ' (selected)' : ''), { itemSpacing: 8, paddingLeft: 12, paddingRight: 12, paddingTop: 12, paddingBottom: 12 });
        card.counterAxisAlignItems = 'CENTER'; card.cornerRadius = 10; card.strokes = [on ? K.C('accent') : K.C('borderSubtle')]; if (on) card.strokeWeight = 2;
        card.appendChild(K.iconButton('play', 'Play ' + v, K.C('accentText'))); card.appendChild(await K.txt(v, 'bodyE', K.T.primary)); row.appendChild(card);
      }
      c.appendChild(await K.segmented(['Less', 'Normal', 'More'], 0)); c.appendChild(await K.button('Continue', 'primary'));
    }],
    ['Say hi', '“Hold ctrl + option and say hi.” The notch shows listening, then she answers.', 'Wings · listening', async ({ K, scr }) => {
      const c = await flowWindow(K, scr, 460, 260, 'Say hi'); await centred(K, c, 'Hold these and say hi', 't3');
      const keys = K.box('HORIZONTAL', 'Keys', { itemSpacing: 8 }); c.appendChild(keys);
      for (const k of ['⌃ control', '⌥ option']) { const b = K.box('HORIZONTAL', 'Key/' + k, { paddingLeft: 14, paddingRight: 14, paddingTop: 8, paddingBottom: 8 }); b.cornerRadius = 8; b.strokes = [K.C('borderStrong')]; b.appendChild(await K.txt(k, 'head', K.T.primary)); keys.appendChild(b); }
    }],
    ['Demo', 'Her blue cursor flies to something on screen and names it.', 'Card · answer', async ({ K, FK, scr }) => {
      const app = await lightApp(scr, 'Finder');
      const cur = blueCursor(); scr.appendChild(cur); cur.x = 300; cur.y = 260;
      const bub = FK.box('HORIZONTAL', 'Pointing bubble', { paddingLeft: 10, paddingRight: 10, paddingTop: 5, paddingBottom: 5 }); bub.cornerRadius = 8; bub.fills = [FK.F('panel')];
      bub.appendChild(await FK.txt('Your Downloads folder', 'capE', FK.T.primary)); scr.appendChild(bub); bub.x = 324; bub.y = 282;
    }],
    ['You’re set', 'Done: Home opens on Conversation with tap-to-try asks.', 'Closed', async ({ K, scr }) => {
      const c = await flowWindow(K, scr, 460, 280, 'Done'); c.appendChild(K.eyes(56, 16));
      await centred(K, c, 'You’re all set', 't3'); await centred(K, c, 'Hold ⌃ ⌥ any time, or try one of these.', 'body', K.T.secondary);
      c.appendChild(await K.button('Open Home', 'primary'));
    }]
  ]],
  ['B', 'Ask by voice or text', [
    ['Hold the shortcut', 'Hold ⌃ ⌥: the notch grows wings with her eyes and a live waveform.', 'Wings · listening'],
    ['Thinking', 'Let go: thinking dots. Esc stops her.', 'Wings · thinking'],
    ['Answer', 'The answer card drops down while Kokoro speaks (or text only). If she did something, the card says so in one line.', 'Card · answer'],
    ['Hides', 'After a few seconds the card springs back into the notch.', 'Closed']
  ]],
  ['C', 'Do a job on screen', [
    ['Working', '“Add these 3 patients in OpenEMR.” The card shows the round and the current step while her cursor clicks in the app.', 'Card · screen job running', async ({ scr }) => {
      await lightApp(scr, 'OpenEMR'); const c = blueCursor(); scr.appendChild(c); c.x = 340; c.y = 330;
    }],
    ['She asks', 'Stuck? She asks in the card. Answer by voice or typing.', 'Card · question', async ({ scr }) => { await lightApp(scr, 'OpenEMR'); }],
    ['Risky click', 'Send, pay and delete always stop for Allow.', 'Card · approval', async ({ scr }) => { await lightApp(scr, 'Mail'); }],
    ['Done', 'Done card with the result and the time it took.', 'Card · job done', async ({ scr }) => { await lightApp(scr, 'OpenEMR'); }]
  ]],
  ['D', 'Teach by showing', [
    ['Watch me', '“Watch me”: a red frame around the screen and wings with a timer. Type “NOTE: …” to narrate.', 'Wings · watch me', async ({ FK, scr }) => {
      await lightApp(scr, 'OpenEMR');
      const b = figma.createRectangle(); b.name = 'Watch me border'; b.resize(960, 600); b.fills = []; b.strokes = [FK.F('failed')]; b.strokeWeight = 4; b.strokeAlign = 'INSIDE'; b.cornerRadius = 10; scr.appendChild(b);
    }],
    ['Learning', 'Say “done”: “Learning how you did it…”, then “Learned ‘Add a patient’ in OpenEMR” with Open, which goes to Apps she knows.', 'Card · learning', async ({ scr }) => { await lightApp(scr, 'OpenEMR'); }]
  ]],
  ['E', 'Start a Dot and watch it', [
    ['A new tile', '“Have a Dot file this month’s invoices.” A tile pops into the dock (scale 0.6 → 1, small bounce).', 'Closed', async ({ FK, scr }) => { await dockAt(FK, scr, ['working', 'working', 'done']); }],
    ['Needs you', 'Orange badge when it needs approval; click the tile for the card.', 'Closed', async ({ FK, scr }) => {
      const d = await dockAt(FK, scr, ['needs you', 'working', 'done']);
      const c = await dotCard(FK, 'needs'); scr.appendChild(c); c.x = d.x - c.width - 10; c.y = Math.max(40, d.y - 120);
    }],
    ['Back to work', 'Allow: it carries on, the ring shows progress.', 'Closed', async ({ FK, scr }) => {
      const d = await dockAt(FK, scr, ['working', 'working', 'done']);
      const c = await dotCard(FK, 'working'); scr.appendChild(c); c.x = d.x - c.width - 10; c.y = Math.max(40, d.y - 120);
    }],
    ['Done', 'Green check when done (a notification if you’re away). Click for the summary, checklist and files.', 'Closed', async ({ FK, scr }) => {
      const d = await dockAt(FK, scr, ['done', 'working', 'done']);
      const c = await dotCard(FK, 'done'); scr.appendChild(c); c.x = d.x - c.width - 10; c.y = Math.max(40, d.y - 120);
    }]
  ]],
  ['H', 'Hit a limit and upgrade', [
    ['Limit card', 'The limit card in the notch. Upgrade opens Usage and plan in Settings.', 'Card · limit reached'],
    ['Free vs Premium', 'Plans side by side. The price is a placeholder until it’s set.', null, async ({ K, scr }) => {
      const c = await flowWindow(K, scr, 640, 440, 'Plans'); await centred(K, c, 'Choose your plan', 't3');
      const row = K.box('HORIZONTAL', 'Plans', { itemSpacing: 14 }); c.appendChild(row);
      for (const [name, price, lines, on] of [['Free', '£0', ['50 voice asks a day', '10 screen jobs a day', 'No Dots']], ['Premium', '[PRICE] a month', ['Unlimited voice asks', 'Unlimited screen jobs', 'Up to 1,000 Dots'], true]]) {
        const p = K.box('VERTICAL', 'Plan/' + name, { itemSpacing: 8, paddingLeft: 18, paddingRight: 18, paddingTop: 16, paddingBottom: 16 }); p.resize(260, 100); p.counterAxisSizingMode = 'FIXED';
        p.cornerRadius = 12; p.strokes = [on ? K.C('accent') : K.C('borderSubtle')]; if (on) p.strokeWeight = 2;
        p.appendChild(await K.txt(name, 'head', K.T.primary)); p.appendChild(await K.txt(price, 't3', K.T.primary));
        for (const l of lines) p.appendChild(await K.txt('· ' + l, 'body', K.T.secondary));
        p.appendChild(await K.button(on ? 'Upgrade' : 'Current plan', on ? 'primary' : 'secondary')); row.appendChild(p);
      }
    }],
    ['Checkout', 'Checkout opens in the browser (provider not chosen yet).', null, async ({ K, scr }) => {
      const c = await flowWindow(K, scr, 560, 300, 'Browser'); await centred(K, c, 'Finish in your browser', 't3');
      await centred(K, c, 'We opened checkout in Safari. Come back here when you’re done.', 'body', K.T.secondary);
    }],
    ['Premium', 'Back in Dottie with the Premium badge.', 'Closed', async ({ K, scr }) => {
      const c = await flowWindow(K, scr, 420, 240, 'Welcome to Premium'); c.appendChild(await K.badge('Premium', 'premium'));
      await centred(K, c, 'You’re on Premium', 't3'); await centred(K, c, 'Dots are unlocked. Start one from Home.', 'body', K.T.secondary);
    }]
  ]]
];
