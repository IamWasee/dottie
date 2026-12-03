// Home window → Conversation page (brief §4), light and dark, filled and empty, at 1100 × 720.
// Lands in a "Home · Conversation" section on the Screens page, below everything already there.

async function buildConversation() {
  const ctx = await homeContext();
  const section = await freshSection('Screens', 'Home · Conversation');
  const frames = [];
  for (const [mode, empty] of [['light', false], ['dark', false], ['light', true], ['dark', true]]) {
    frames.push(await conversationWindow(kitFor(ctx, mode), empty));
  }
  layoutInSection(section, frames, 2);
  return 'Conversation page built: light + dark, filled + empty';
}

// Text box with picture, mic and send, plus the talk hint under it. Shared with other chat surfaces.
async function composer(K, win, x, width, placeholder) {
  const { C, T, box, iconButton, icon, txt } = K;
  const c = box('HORIZONTAL', 'Composer', { itemSpacing: 6, paddingLeft: 8, paddingRight: 8, paddingTop: 10, paddingBottom: 10 });
  c.resize(width, 52); c.primaryAxisSizingMode = 'FIXED'; c.counterAxisSizingMode = 'AUTO'; c.counterAxisAlignItems = 'CENTER';
  c.cornerRadius = 14; c.fills = [C('background')]; c.strokes = [C('borderStrong')];
  c.appendChild(iconButton('photo', 'Add a picture'));
  const ph = await txt(placeholder, 'body', T.tertiary); c.appendChild(ph); ph.layoutGrow = 1;
  c.appendChild(iconButton('mic', 'Talk'));
  const send = K.fixed(box('HORIZONTAL', 'Send'), 28, 28);
  send.primaryAxisAlignItems = 'CENTER'; send.counterAxisAlignItems = 'CENTER'; send.cornerRadius = 14; send.fills = [C('accent')];
  send.appendChild(icon('send', 16, solid('#FFFFFF'))); c.appendChild(send);
  win.appendChild(c); c.x = x; c.y = 720 - 40 - c.height;
  const hint = await txt('Hold ⌃ ⌥ to talk · Return to send', 'cap', T.tertiary);
  win.appendChild(hint); hint.x = x + (width - hint.width) / 2; hint.y = 720 - 28;
  return c;
}

async function actionTag(K, iconName, label) {
  const { C, T, box, icon, txt } = K;
  const t = box('HORIZONTAL', 'Action tag', { itemSpacing: 5, paddingLeft: 7, paddingRight: 8, paddingTop: 3, paddingBottom: 3 });
  t.counterAxisAlignItems = 'CENTER'; t.cornerRadius = 6; t.fills = [C('surface1')]; t.strokes = [C('borderSubtle')];
  if (iconName === 'dot') t.appendChild(K.dotLogo(14, 0, 'coral'));
  else t.appendChild(icon(iconName, 12, T.secondary));
  t.appendChild(await txt(label, 'cap', T.secondary));
  return t;
}

async function conversationWindow(K, empty) {
  const { C, T, box, txt, eyes, icon, iconButton } = K;
  const H = await K.homeWindow('Conversation' + (empty ? ' empty' : '') + ' · ' + (K.isDark ? 'Dark' : 'Light'), 'Conversation', 'Conversation');
  const { win, MX, MW } = H;
  H.tools.appendChild(iconButton('search', 'Search')); H.tools.appendChild(iconButton('more', 'More (clear history)')); H.placeTools();

  const COL = 680;
  const comp = await composer(K, win, MX + (MW - COL) / 2, COL, 'Ask Dottie anything, or tell her what to do');
  const listH = comp.y - 12 - H.top;
  const list = figma.createFrame(); list.name = 'Messages'; list.resize(MW, listH); list.fills = []; list.clipsContent = true;
  win.appendChild(list); list.x = MX; list.y = H.top;

  if (empty) {
    const hello = box('VERTICAL', 'Empty state', { itemSpacing: 12 }); hello.counterAxisAlignItems = 'CENTER';
    list.appendChild(hello);
    hello.appendChild(eyes(64, 18));
    hello.appendChild(await txt('Hi, I’m Dottie', 't3', T.primary));
    hello.appendChild(await txt('Ask me anything, or tell me what to do on your screen.', 'body', T.secondary));
    const tries = box('VERTICAL', 'Try asking', { itemSpacing: 8, paddingTop: 12 }); tries.counterAxisAlignItems = 'CENTER'; hello.appendChild(tries);
    for (const [ic, ask] of [['calendar', 'What’s on my calendar today?'], ['opened', 'Open Notes and start a shopping list'], ['record', 'Watch me add a patient in OpenEMR']]) {
      const r = box('HORIZONTAL', 'Try: ' + ask, { itemSpacing: 8, paddingLeft: 12, paddingRight: 14, paddingTop: 8, paddingBottom: 8 });
      r.counterAxisAlignItems = 'CENTER'; r.cornerRadius = 10; r.strokes = [C('borderSubtle')];
      r.appendChild(icon(ic, 16, C('accentText'))); r.appendChild(await txt(ask, 'body', T.primary));
      tries.appendChild(r);
    }
    hello.x = (MW - hello.width) / 2; hello.y = Math.max(24, (listH - hello.height) / 2 - 16);
    return win;
  }

  // Newest at the bottom; older messages scroll off the top.
  const col = box('VERTICAL', 'Thread', { itemSpacing: 22 }); col.resize(COL, 100);
  col.counterAxisSizingMode = 'FIXED'; col.primaryAxisSizingMode = 'AUTO';
  list.appendChild(col);
  async function user(text, meta, picture) {
    const row = box('VERTICAL', 'Message/You', { itemSpacing: 4 }); row.counterAxisAlignItems = 'MAX';
    col.appendChild(row); row.layoutSizingHorizontal = 'FILL';
    if (picture) {
      const pic = figma.createFrame(); pic.name = 'Picture/' + picture; pic.resize(220, 124); pic.cornerRadius = 10;
      pic.fills = [C('surface2')]; pic.strokes = [C('borderSubtle')]; pic.clipsContent = true;
      const head = figma.createRectangle(); head.resize(220, 22); head.fills = [C('surface3')]; pic.appendChild(head);
      for (let i = 0; i < 4; i++) {
        const ln = figma.createRectangle(); ln.resize(188, 1); ln.fills = [C('borderStrong')]; pic.appendChild(ln); ln.x = 16; ln.y = 44 + i * 20;
        const cell = figma.createRectangle(); cell.resize(60 + (i % 2) * 24, 6); cell.cornerRadius = 3; cell.fills = [C('borderStrong')]; pic.appendChild(cell); cell.x = 16; cell.y = 32 + i * 20;
      }
      row.appendChild(pic);
      row.appendChild(await txt(picture, 'cap', T.tertiary));
    }
    const b = box('HORIZONTAL', 'Bubble', { paddingLeft: 14, paddingRight: 14, paddingTop: 9, paddingBottom: 9 });
    b.cornerRadius = 14; b.fills = [C('surface2')];
    const t = await txt(text, 'body', T.primary); b.appendChild(t);
    if (t.width > 420) { t.resize(420, t.height); t.textAutoResize = 'HEIGHT'; }
    row.appendChild(b);
    row.appendChild(await txt(meta, 'cap', T.tertiary));
  }
  async function dottie(text, tags, extra, hovered) {
    const row = box('HORIZONTAL', 'Message/Dottie' + (hovered ? ' (hover)' : ''), { itemSpacing: 12, paddingTop: 8, paddingBottom: 8, paddingLeft: 8, paddingRight: 8 });
    col.appendChild(row); row.layoutSizingHorizontal = 'FILL'; row.cornerRadius = 10;
    if (hovered) row.fills = [C('surface1')];
    row.appendChild(eyes(24, 7));
    const body = box('VERTICAL', 'Content', { itemSpacing: 8 }); row.appendChild(body); body.layoutGrow = 1;
    const t = await txt(text, 'body', T.primary, 520); body.appendChild(t); t.layoutSizingHorizontal = 'FILL';
    if (tags && tags.length) {
      const tr = box('HORIZONTAL', 'Tags', { itemSpacing: 6 }); body.appendChild(tr);
      for (const [ic, label] of tags) tr.appendChild(await actionTag(K, ic, label));
    }
    if (extra) body.appendChild(await extra());
    if (hovered) {
      const ht = box('HORIZONTAL', 'Hover actions', { paddingLeft: 2, paddingRight: 2, paddingTop: 2, paddingBottom: 2 });
      ht.cornerRadius = 8; ht.fills = [C('background')]; ht.strokes = [C('borderSubtle')];
      ht.appendChild(iconButton('copy', 'Copy')); ht.appendChild(iconButton('trash', 'Delete message'));
      row.appendChild(ht);
    }
  }
  async function drawingCard() {
    const c = box('HORIZONTAL', 'Drawing link', { itemSpacing: 12, paddingLeft: 8, paddingRight: 12, paddingTop: 8, paddingBottom: 8 });
    c.counterAxisAlignItems = 'CENTER'; c.cornerRadius = 10; c.fills = [C('surface1')]; c.strokes = [C('borderSubtle')];
    const th = figma.createFrame(); th.name = 'Drawing preview'; th.resize(72, 48); th.cornerRadius = 6; th.fills = [solid('#FFFFFF')]; th.strokes = [C('borderSubtle')];
    const curve = figma.createNodeFromSvg('<svg width="72" height="48" viewBox="0 0 72 48" fill="none"><path d="M10 40H64M10 40V8" stroke="#8E8E93" stroke-width="1.5" stroke-linecap="round"/><path d="M12 38C30 37 44 32 60 12" stroke="#0066CC" stroke-width="2" stroke-linecap="round"/></svg>');
    curve.fills = []; th.appendChild(curve); c.appendChild(th);
    const tc = box('VERTICAL', 'Text', { itemSpacing: 2 }); c.appendChild(tc);
    tc.appendChild(await txt('Compound interest', 'bodyE', T.primary));
    tc.appendChild(await txt('Drawing · 6 steps · saved to Notes', 'cap', T.tertiary));
    c.appendChild(icon('chevron', 14, T.tertiary));
    return c;
  }

  const day = box('HORIZONTAL', 'Day divider'); day.primaryAxisAlignItems = 'CENTER';
  col.appendChild(day); day.layoutSizingHorizontal = 'FILL'; day.appendChild(await txt('Today', 'capE', T.tertiary));
  await user('Open Notes and start a shopping list for Saturday', 'Voice · 10:42');
  await dottie('Done. “Saturday shopping” is in Notes with milk, eggs and bread. Want anything else on it?', [['opened', 'Opened Notes']]);
  await user('Add these 3 patients in OpenEMR', 'Typed · 10:44', 'patients-list.png');
  await dottie('All 3 are in. Maria Gomez’s date of birth took a second try because OpenEMR wants DD/MM/YYYY, so I’ll use that from now on.',
    [['cursor', 'Screen job · 12 steps · 2 min'], ['learned', 'Learned the date format']], null, true);
  await user('Have a Dot file this month’s invoices', 'Voice · 10:51');
  await dottie('Kiki-03 is on it, matching invoices to bank lines in Xero. I’ll check with you before it emails anyone.', [['dot', 'Started Dot Kiki-03']]);
  await user('Explain how compound interest works', 'Voice · 11:05');
  await dottie('I drew it out step by step. The curve bends upward because each year’s interest starts earning interest too.', null, drawingCard);
  col.x = (MW - COL) / 2; col.y = listH - col.height - 8;
  return win;
}
