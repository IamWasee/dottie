// More pages, part 3: Meetings (off and taking notes), Phone (paired and pairing), Profile and Admin.
// Built by buildMorePages (92-more.js).

// The big card at the top of Meetings: off, or taking notes with a timer.
async function meetingHero(K, H, live) {
  const { C, T, box, txt, icon } = K;
  const hero = box('HORIZONTAL', 'Meeting mode (' + (live ? 'taking notes' : 'off') + ')', { itemSpacing: 14, paddingLeft: 16, paddingRight: 16, paddingTop: 16, paddingBottom: 16 });
  hero.counterAxisAlignItems = 'CENTER'; hero.cornerRadius = 12; hero.fills = [live ? C('accentSubtle') : C('surface1')]; hero.strokes = [C('borderSubtle')];
  H.col.appendChild(hero); hero.layoutSizingHorizontal = 'FILL';
  hero.appendChild(moreTile(K, live ? 'record' : 'mic', 44, live ? 'coral' : null));
  const t = box('VERTICAL', 'Text', { itemSpacing: 3 }); hero.appendChild(t); t.layoutGrow = 1;
  t.appendChild(await txt(live ? 'Taking notes · 12:48' : 'Meeting notes are off', 'head', T.primary));
  t.appendChild(await txt(live ? 'Listening to your mic and the Mac’s audio. The audio itself is never kept.'
    : 'Dottie writes down what’s said, then saves notes with decisions and action items. Or just say “take notes”.', 'cap', T.secondary, 460));
  hero.appendChild(live ? await K.button('Stop and save', 'secondary', 'stop') : await K.button('Start taking notes', 'primary', 'mic'));
}

async function meetingsPage(K) {
  const H = await morePage(K, 'Meetings', 'Meetings', 'Meetings', 720);
  H.placeTools();
  await meetingHero(K, H, false);
  const help = await moreGroup(K, H.col, 'Live help');
  await moreRow(K, help, 'Setting/Suggest answers', 'Suggest answers during the meeting', 'When someone asks you something, a short answer shows in the notch, never out loud. ⌘⇧Return asks any time.', [K.toggle(true)]);
  const notes = K.box('VERTICAL', 'Notes for Dottie', { itemSpacing: 6 }); H.col.appendChild(notes); notes.layoutSizingHorizontal = 'FILL';
  notes.appendChild(await K.txt('Notes for Dottie', 'bodyE', K.T.primary));
  notes.appendChild(await moreField(K, 'Notes for Dottie', 'The agenda, who you’re meeting, prices, what you want out of it. Live help uses these.', H.CW, 72, true));
  const saved = await moreGroup(K, H.col, 'Saved meetings');
  for (const [name, meta] of [['Weekly design sync', 'Today, 10:00 · 42 min · 3 action items'], ['Call with the café owner', 'Yesterday · 18 min · 2 action items'], ['Sales review with Alex', '2 Dec · 55 min · 5 action items']])
    await moreRow(K, saved, 'Meeting/' + name, name, meta, [await K.button('Open notes', 'secondary')], moreTile(K, 'notes', 32));
  return H.win;
}

async function meetingsLivePage(K) {
  const { C, T, box, txt } = K;
  const H = await morePage(K, 'Meetings · Taking notes', 'Meetings', 'Meetings', 720);
  H.placeTools();
  await meetingHero(K, H, true);
  const tr = await moreGroup(K, H.col, 'Live transcript');
  for (const [who, said] of [['Them', 'So the launch is Friday. Can you have the booking form ready by then?'], ['You', 'I think so, the page is done, it’s just the form left.'],
    ['Them', 'Great. And what would it cost to add online payments?']]) {
    const r = box('HORIZONTAL', 'Said/' + who, { itemSpacing: 12, paddingLeft: 12, paddingRight: 12, paddingTop: 9, paddingBottom: 9 }); tr.appendChild(r); r.layoutSizingHorizontal = 'FILL';
    const w = K.fixed(box('HORIZONTAL', 'Who'), 44, 18); w.appendChild(await txt(who, 'capE', who === 'You' ? C('accentText') : T.secondary)); r.appendChild(w);
    r.appendChild(await txt(said, 'body', T.primary, H.CW - 90));
  }
  // The suggested answer, as it also appears in the notch.
  const s = box('VERTICAL', 'Suggested answer', { itemSpacing: 6, paddingLeft: 14, paddingRight: 14, paddingTop: 12, paddingBottom: 12 });
  s.cornerRadius = 10; s.fills = [C('surface2')]; s.strokes = [C('borderSubtle')]; H.col.appendChild(s); s.layoutSizingHorizontal = 'FILL';
  const h = box('HORIZONTAL', 'Header', { itemSpacing: 6 }); h.counterAxisAlignItems = 'CENTER'; s.appendChild(h);
  h.appendChild(K.icon('sparkle', 14, C('accentText'))); h.appendChild(await txt('You could say', 'capE', C('accentText')));
  s.appendChild(await txt('Stripe charges about 1.5% + 25p a payment. Setup is a day of work, so after launch.', 'body', T.primary, H.CW - 28));
  s.appendChild(await txt('Shown in the notch too, never spoken.', 'cap', T.tertiary));
  return H.win;
}

async function phonePairedPage(K) {
  const { C, T, box, txt } = K;
  const H = await morePage(K, 'Phone', 'Phone', 'Phone', 640);
  H.placeTools();
  await moreIntro(K, H, 'Text Dottie from your phone with Telegram. A helper called Phone does the job on this Mac and texts you back.');
  const p = await moreGroup(K, H.col, null);
  await moreRow(K, p, 'Paired phone', 'Sam’s phone', 'Telegram · paired · last message 2 min ago', [await K.button('Unpair', 'secondary')], moreTile(K, 'phone', 36, 'sky'));
  const away = await moreGroup(K, H.col, 'While you’re away');
  await moreRow(K, away, 'Setting/Away mode', 'Away mode', 'Questions and risky clicks (pay, send, post, delete) come to your phone with Allow and Deny.', [K.toggle(false)], null, 380);
  await moreRow(K, away, 'Setting/Text results', 'Text me when a job finishes', 'With a screenshot if it failed.', [K.toggle(true)], null, 380);
  const msgs = box('VERTICAL', 'Latest messages', { itemSpacing: 8 }); H.col.appendChild(msgs); msgs.layoutSizingHorizontal = 'FILL';
  msgs.appendChild(await txt('Latest messages', 'bodyE', T.primary));
  for (const [mine, said, when] of [[true, 'is my download done?', '10:41'], [false, 'Yes, “Q3 deck.pdf” finished at 10:42. Want me to send it?', '10:42'], [true, 'send it', '10:43'], [false, 'Sent. 2.4 MB.', '10:43']]) {
    const row = box('HORIZONTAL', 'Message/' + (mine ? 'You' : 'Dottie'), { itemSpacing: 8 }); row.counterAxisAlignItems = 'MAX'; msgs.appendChild(row); row.layoutSizingHorizontal = 'FILL';
    row.primaryAxisAlignItems = mine ? 'MAX' : 'MIN';
    const b = box('VERTICAL', 'Bubble', { itemSpacing: 2, paddingLeft: 12, paddingRight: 12, paddingTop: 7, paddingBottom: 7 }); b.cornerRadius = 14;
    b.fills = [mine ? C('accent') : C('surface2')];
    b.appendChild(await txt(said, 'body', mine ? solid('#FFFFFF') : T.primary));
    row.appendChild(b); row.appendChild(await txt(when, 'cap', T.tertiary));
  }
  return H.win;
}

async function phonePairingPage(K) {
  const { C, T, box, txt } = K;
  const H = await morePage(K, 'Phone · Pairing', 'Phone', 'Phone', 640);
  H.placeTools();
  await moreIntro(K, H, 'Text Dottie from your phone with Telegram. Only your paired phone can use it, and the Mac has to be awake with Dottie running.');
  const pair = box('HORIZONTAL', 'Telegram pairing', { itemSpacing: 24, paddingLeft: 20, paddingRight: 20, paddingTop: 20, paddingBottom: 20 });
  pair.cornerRadius = 12; pair.fills = [C('surface1')]; pair.strokes = [C('borderSubtle')]; H.col.appendChild(pair); pair.layoutSizingHorizontal = 'FILL';
  const qr = K.fixed(box('HORIZONTAL', 'Code'), 168, 168); qr.cornerRadius = 10; qr.fills = [solid('#FFFFFF')];
  qr.primaryAxisAlignItems = 'CENTER'; qr.counterAxisAlignItems = 'CENTER'; qr.appendChild(fakeQR(144)); pair.appendChild(qr);
  const steps = box('VERTICAL', 'Steps', { itemSpacing: 10 }); pair.appendChild(steps); steps.layoutGrow = 1;
  for (const [i, s] of [['1', 'Point your phone’s camera at the code'], ['2', 'Open it in Telegram'], ['3', 'Tap Start. That’s all.']]) {
    const r = box('HORIZONTAL', 'Step ' + i, { itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER'; steps.appendChild(r);
    const n = K.fixed(box('HORIZONTAL', 'Number'), 20, 20); n.cornerRadius = 10; n.fills = [C('surface3')]; n.primaryAxisAlignItems = 'CENTER'; n.counterAxisAlignItems = 'CENTER';
    n.appendChild(await txt(i, 'capE', T.secondary)); r.appendChild(n); r.appendChild(await txt(s, 'body', T.primary));
  }
  const acts = box('HORIZONTAL', 'Actions', { itemSpacing: 8, paddingTop: 6 }); steps.appendChild(acts);
  acts.appendChild(await K.button('Copy link', 'secondary', 'copy')); acts.appendChild(await K.button('Open Telegram on this Mac', 'plain', 'opened'));
  const wait = box('HORIZONTAL', 'Waiting', { itemSpacing: 6 }); wait.counterAxisAlignItems = 'CENTER'; steps.appendChild(wait);
  wait.appendChild(K.icon('working', 14, C('accentText'))); wait.appendChild(await txt('Waiting for your phone · code works for 14 more minutes', 'cap', T.secondary));
  H.col.appendChild(await K.button('Use my own Telegram bot instead', 'plain'));
  return H.win;
}

const UNLOCKS = [
  // [name, kind, icon, level needed (0 = unlocked), worn]
  ['Sparkles', 'Cursor', 'sparkle', 0, true], ['Disco ball', 'Cursor', 'star', 0], ['Comet', 'Cursor', 'cursor', 0], ['Rainbow glow', 'Notch', 'menubar', 0],
  ['Galaxy', 'Cursor', 'sparkle', 0], ['Trophy', 'Cursor', 'learned', 0], ['Aurora', 'Notch', 'wave', 0], ['Ringed planet', 'Cursor', 'record', 40], ['Firework', 'Notch', 'flame', 45]
];

async function profilePage(K) {
  const { C, T, box, txt, icon } = K;
  const H = await morePage(K, 'Profile', 'Profile', 'Profile');
  H.placeTools();
  const lv = box('HORIZONTAL', 'Level', { itemSpacing: 16, paddingLeft: 16, paddingRight: 16, paddingTop: 14, paddingBottom: 14 });
  lv.counterAxisAlignItems = 'CENTER'; lv.cornerRadius = 12; lv.fills = [C('surface1')]; lv.strokes = [C('borderSubtle')]; H.col.appendChild(lv); lv.layoutSizingHorizontal = 'FILL';
  const badgeCircle = K.fixed(box('HORIZONTAL', 'Level 35'), 56, 56); badgeCircle.cornerRadius = 28; badgeCircle.fills = [C('accent')];
  badgeCircle.primaryAxisAlignItems = 'CENTER'; badgeCircle.counterAxisAlignItems = 'CENTER'; badgeCircle.appendChild(await txt('35', 't3', solid('#FFFFFF'))); lv.appendChild(badgeCircle);
  const mid = box('VERTICAL', 'Progress', { itemSpacing: 6 }); lv.appendChild(mid); mid.layoutGrow = 1;
  mid.appendChild(await txt('Cosmic Dot', 'head', T.primary));
  const barW = H.CW - 230; const bar = figma.createFrame(); bar.name = 'XP bar'; bar.resize(barW, 6); bar.cornerRadius = 3; bar.fills = [C('surface3')]; mid.appendChild(bar);
  const fill = figma.createRectangle(); fill.resize(Math.round(barW * 0.62), 6); fill.cornerRadius = 3; fill.fills = [C('accent')]; bar.appendChild(fill);
  mid.appendChild(await txt('37,030 XP · 770 to level 36', 'cap', T.tertiary));
  const streak = box('VERTICAL', 'Streak', { itemSpacing: 1 }); streak.counterAxisAlignItems = 'CENTER'; lv.appendChild(streak);
  streak.appendChild(icon('flame', 20, C('warning'))); streak.appendChild(await txt('1 day', 'capE', T.primary)); streak.appendChild(await txt('best 4', 'cap', T.tertiary));

  const stats = box('HORIZONTAL', 'Stats', { itemSpacing: 12 }); H.col.appendChild(stats); stats.layoutSizingHorizontal = 'FILL';
  const sw = (H.CW - 36) / 4;
  for (const [n, l] of [['44', 'Screen jobs'], ['64', 'Dot tasks'], ['3', 'Guides'], ['0', 'Games won']]) {
    const s = box('VERTICAL', 'Stat/' + l, { itemSpacing: 2, paddingLeft: 14, paddingTop: 10, paddingBottom: 10 }); s.resize(sw, 60); s.counterAxisSizingMode = 'FIXED';
    s.cornerRadius = 10; s.fills = [C('surface1')]; s.strokes = [C('borderSubtle')]; stats.appendChild(s);
    s.appendChild(await txt(n, 't3', T.primary)); s.appendChild(await txt(l, 'cap', T.tertiary));
  }

  const ul = box('VERTICAL', 'Unlocks', { itemSpacing: 8 }); H.col.appendChild(ul); ul.layoutSizingHorizontal = 'FILL';
  ul.appendChild(await txt('Unlocks', 'bodyE', T.primary));
  const grid = box('HORIZONTAL', 'Grid', { itemSpacing: 8, counterAxisSpacing: 8 }); grid.layoutWrap = 'WRAP'; ul.appendChild(grid); grid.layoutSizingHorizontal = 'FILL';
  const uw = (H.CW - 8 * 4) / 5;
  for (const [name, kind, ic, need, worn] of UNLOCKS) {
    const u = K.fixed(box('HORIZONTAL', 'Unlock/' + name + (worn ? ' (wearing)' : need ? ' (locked)' : ''), { itemSpacing: 8, paddingLeft: 10 }), uw, 44);
    u.counterAxisAlignItems = 'CENTER'; u.cornerRadius = 8; u.fills = [need ? C('surface2') : C('surface1')];
    u.strokes = [worn ? C('accent') : C('borderSubtle')]; if (worn) u.strokeWeight = 2; grid.appendChild(u);
    u.appendChild(icon(need ? 'lock' : ic, 16, need ? T.tertiary : C('accentText')));
    const tt = box('VERTICAL', 'Text', { itemSpacing: 0 }); u.appendChild(tt);
    tt.appendChild(await txt(name, 'capE', need ? T.tertiary : T.primary)); tt.appendChild(await txt(need ? 'Level ' + need : worn ? 'Wearing' : kind, 'cap', T.tertiary));
  }
  ul.appendChild(await txt('Click one to wear it, or tell Dottie “wear the disco ball”.', 'cap', T.tertiary));

  const forms = await moreGroup(K, H.col, 'Form details', 'Filled in for you on forms, only on this Mac. Passwords, card, bank and ID numbers are never saved.');
  await moreRow(K, forms, 'Setting/Remember form details', 'Remember my details for forms', null, [K.toggle(true)]);
  for (const [f, val] of [['Name', 'Sam Rivera'], ['Email', 'sam@example.com'], ['City', 'Lisbon']])
    await moreRow(K, forms, 'Form detail/' + f, f, null, [await txt(val, 'body', T.secondary), K.iconButton('more', 'Edit or forget')]);
  return H.win;
}

async function adminPage(K) {
  const { C, T, box, txt } = K;
  const H = await morePage(K, 'Admin', 'Admin', 'Admin', 720);
  const beta = await K.badge('Beta', 'premium'); H.win.appendChild(beta); beta.x = H.titleNode.x + H.titleNode.width + 8; beta.y = H.titleNode.y + 2;
  H.tools.appendChild(await txt('You found the secret tab.', 'cap', T.tertiary)); H.placeTools();
  const un = await moreGroup(K, H.col, 'Admin unlocks');
  await moreRow(K, un, 'Setting/Unlock every cosmetic', 'Unlock every profile cosmetic', 'Every cursor shape and notch effect, whatever Dottie’s level.', [K.toggle(false)]);
  await moreRow(K, un, 'Setting/Skip a level', 'Level 35 · Cosmic Dot', null, [await K.button('Skip to level 36', 'secondary')]);

  const at = box('VERTICAL', 'Group/Human auto typer', { itemSpacing: 12, paddingLeft: 16, paddingRight: 16, paddingTop: 14, paddingBottom: 16 });
  at.cornerRadius = 10; at.fills = [C('surface1')]; at.strokes = [C('borderSubtle')]; H.col.appendChild(at); at.layoutSizingHorizontal = 'FILL';
  const W = H.CW - 32;
  const h = box('HORIZONTAL', 'Header', { itemSpacing: 8 }); h.counterAxisAlignItems = 'CENTER'; at.appendChild(h);
  h.appendChild(await txt('Human auto typer', 'bodyE', T.primary)); h.appendChild(await K.badge('Beta', 'premium'));
  at.appendChild(await txt('Types into the app you were using, one real key press at a time, with uneven speed, pauses and typos it fixes. Esc stops it.', 'cap', T.secondary, W));
  at.appendChild(await moreField(K, 'Text to type', 'Paste a paragraph or code…', W, 84, true));
  const go = K.fixed(box('HORIZONTAL', 'Start', { itemSpacing: 8 }), W, 28); go.counterAxisAlignItems = 'CENTER'; at.appendChild(go);
  go.appendChild(await K.button('Start typing', 'primary', 'play')); go.appendChild(await K.button('Paste from clipboard', 'secondary', 'copy'));
  const sp = box('HORIZONTAL', 'Spacer'); go.appendChild(sp); sp.layoutGrow = 1; go.appendChild(await txt('0 characters', 'cap', T.tertiary));
  const sliders = box('HORIZONTAL', 'Sliders', { itemSpacing: 24, counterAxisSpacing: 14 }); sliders.layoutWrap = 'WRAP'; at.appendChild(sliders); sliders.layoutSizingHorizontal = 'FILL';
  const sw = (W - 24) / 2;
  for (const [l, v, f] of [['Speed', '120 words a minute', 0.72], ['Typos', 'about 8 in 100 letters', 0.66], ['Unevenness', 'very uneven', 0.6], ['Wait before typing', '4 s', 0.33]])
    sliders.appendChild(await moreSlider(K, l, v, f, sw));
  for (const [l, on] of [['Stop to think now and then', true], ['Typing a new file in a code editor', true]]) {
    const r = K.fixed(box('HORIZONTAL', 'Setting/' + l), W, 24); r.counterAxisAlignItems = 'CENTER'; at.appendChild(r);
    const lt = await txt(l, 'body', T.primary); r.appendChild(lt); lt.layoutGrow = 1; r.appendChild(K.toggle(on));
  }

  const trial = await moreGroup(K, H.col, 'App memory trial', 'Random runs each screen job with or without app memory, so the two can be compared.');
  await moreRow(K, trial, 'Trial', 'Memory on: 11 jobs, 8 finished', '103.5 s when finished · $0.02 each', [await K.segmented(['On', 'Off', 'Random'], 0)]);
  return H.win;
}
