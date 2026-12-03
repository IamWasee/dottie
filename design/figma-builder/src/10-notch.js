async function buildNotch() {
  const page = pageNamed('Components');
  await figma.setCurrentPageAsync(page);
  for (const s of ['Regular', 'Medium', 'Semi Bold', 'Bold']) await figma.loadFontAsync({ family: 'Inter', style: s });

  const old = page.children.find(n => n.type === 'SECTION' && n.name === 'Notch island');
  if (old) old.remove();

  const vars = await figma.variables.getLocalVariablesAsync();
  const fv = n => {
    const v = vars.find(x => x.name === 'float/' + n && x.variableCollectionId === FLOAT);
    if (!v) throw new Error('Missing variable float/' + n);
    return v;
  };
  const paint = n => figma.variables.setBoundVariableForPaint({ type: 'SOLID', color: { r: 0, g: 0, b: 0 } }, 'color', fv(n));

  async function txt(s, style, color, w) {
    const t = figma.createText();
    await t.setTextStyleIdAsync(TS[style]);
    t.characters = s;
    t.fills = [paint(color)];
    if (w) { t.resize(w, t.height); t.textAutoResize = 'HEIGHT'; } else t.textAutoResize = 'WIDTH_AND_HEIGHT';
    return t;
  }
  function eyes() {
    const e = figma.createFrame(); e.name = 'Dottie eyes'; e.resize(20, 14); e.fills = [];
    for (const x of [3, 11]) { const p = figma.createRectangle(); p.resize(6, 12); p.cornerRadius = 3; p.fills = [paint('textPrimary')]; e.appendChild(p); p.x = x; p.y = 1; }
    return e;
  }
  async function btn(label, kind) {
    const b = AL('HORIZONTAL', { name: 'Button/' + label, paddingLeft: 12, paddingRight: 12 });
    b.resize(10, 32); b.primaryAxisSizingMode = 'AUTO'; b.counterAxisSizingMode = 'FIXED'; b.counterAxisAlignItems = 'CENTER'; b.cornerRadius = 8;
    if (kind === 'primary') { b.fills = [paint('textPrimary')]; b.appendChild(await txt(label, 'bodyE', 'panel')); }
    else if (kind === 'secondary') { b.fills = [paint('hairline')]; b.appendChild(await txt(label, 'bodyE', 'textPrimary')); }
    else if (kind === 'danger') b.appendChild(await txt(label, 'body', 'failed'));
    else b.appendChild(await txt(label, 'body', 'textSecondary'));
    return b;
  }

  const comps = [];
  function base(name, w, h) {
    const c = figma.createComponent(); c.name = 'State=' + name; c.resize(w, h);
    c.fills = [paint('notch')];
    c.topLeftRadius = 0; c.topRightRadius = 0;
    c.bottomLeftRadius = Math.min(h / 2, 22); c.bottomRightRadius = Math.min(h / 2, 22);
    c.clipsContent = true; comps.push(c); return c;
  }

  // Closed
  base('Closed', 204, 33);
  const cu = base('Closed · unread', 204, 33);
  const ud = figma.createEllipse(); ud.resize(6, 6); ud.fills = [paint('progress')]; cu.appendChild(ud); ud.x = 182; ud.y = 14;

  // Wings
  function wings(name, left, right) {
    const c = base(name, 372, 33);
    c.appendChild(left); left.x = 22; left.y = (33 - left.height) / 2;
    c.appendChild(right); right.x = 372 - 22 - right.width; right.y = (33 - right.height) / 2;
  }
  const wave = AL('HORIZONTAL', { name: 'Waveform', itemSpacing: 3 }); wave.counterAxisAlignItems = 'CENTER';
  for (const h of [6, 12, 18, 10, 16, 8, 14, 6, 10]) { const r = figma.createRectangle(); r.resize(3, h); r.cornerRadius = 1.5; r.fills = [paint('textPrimary')]; wave.appendChild(r); }
  wings('Wings · listening', eyes(), wave);
  const dots = AL('HORIZONTAL', { name: 'Thinking dots', itemSpacing: 4 }); dots.counterAxisAlignItems = 'CENTER';
  for (const o of [1, 0.6, 0.3]) { const e = figma.createEllipse(); e.resize(6, 6); e.fills = [paint('textPrimary')]; e.opacity = o; dots.appendChild(e); }
  wings('Wings · thinking', eyes(), dots);
  const rec = AL('HORIZONTAL', { name: 'Recording', itemSpacing: 6 }); rec.counterAxisAlignItems = 'CENTER';
  const rd = figma.createEllipse(); rd.resize(8, 8); rd.fills = [paint('failed')]; rec.appendChild(rd);
  rec.appendChild(await txt('Watching', 'capE', 'textPrimary'));
  wings('Wings · watch me', rec, await txt('12:48 left', 'cap', 'textSecondary'));

  // Cards: content starts under the hardware notch (45 pt top padding)
  const W = 364;
  async function card(name, build) {
    const c = base(name, 400, 100);
    c.layoutMode = 'VERTICAL'; c.primaryAxisSizingMode = 'AUTO'; c.counterAxisSizingMode = 'FIXED';
    c.paddingTop = 45; c.paddingBottom = 16; c.paddingLeft = 18; c.paddingRight = 18; c.itemSpacing = 10;
    await build(c);
  }
  async function header(c, title, sub, subColor) {
    const h = AL('HORIZONTAL', { name: 'Header', itemSpacing: 10 }); h.counterAxisAlignItems = 'CENTER';
    c.appendChild(h); h.layoutSizingHorizontal = 'FILL';
    h.appendChild(eyes());
    const col = AL('VERTICAL', { itemSpacing: 1 }); h.appendChild(col); col.layoutGrow = 1;
    col.appendChild(await txt(title, 'bodyE', 'textPrimary', W - 30));
    if (sub) col.appendChild(await txt(sub, 'cap', subColor || 'textTertiary', W - 30));
  }
  async function actions(c, items) {
    const r = AL('HORIZONTAL', { name: 'Actions', itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER';
    c.appendChild(r); for (const it of items) r.appendChild(it);
  }

  await card('Card · answer', async c => {
    c.appendChild(await txt('What’s 15% of £2,140?', 'cap', 'textTertiary', W));
    c.appendChild(await txt('£321.00', 'head', 'textPrimary', W));
    c.appendChild(await txt('15% of £2,140 is £321. With that taken off, it comes to £1,819.', 'body', 'textSecondary', W));
    await actions(c, [await btn('Copy', 'secondary'), await btn('Follow up', 'plain'), await btn('Mute voice', 'plain')]);
  });
  await card('Card · screen job running', async c => {
    await header(c, 'Adding patients in OpenEMR', 'Round 3 of 10');
    c.appendChild(await txt('Typing the date of birth for Maria Gomez', 'body', 'textSecondary', W));
    const tr = figma.createFrame(); tr.name = 'Progress'; tr.resize(W, 4); tr.cornerRadius = 2; tr.fills = [paint('hairline')];
    const fb = figma.createRectangle(); fb.resize(Math.round(W * 0.27), 4); fb.cornerRadius = 2; fb.fills = [paint('progress')]; tr.appendChild(fb);
    c.appendChild(tr);
    await actions(c, [await btn('Add a hint', 'secondary'), await btn('Stop', 'danger')]);
  });
  await card('Card · approval', async c => {
    await header(c, 'Click Send in Mail?', 'Risky actions always wait for you', 'needsYou');
    c.appendChild(await txt('To billing@acme.example — “Invoice 1042 is 14 days overdue.”', 'body', 'textSecondary', W));
    await actions(c, [await btn('Allow', 'primary'), await btn('Always allow', 'secondary'), await btn('Not now', 'plain')]);
  });
  await card('Card · permission missing', async c => {
    await header(c, 'Screen Recording is off', null);
    c.appendChild(await txt('I need it to see what’s on your screen before I can click for you.', 'body', 'textSecondary', W));
    await actions(c, [await btn('Open System Settings', 'primary')]);
  });
  await card('Card · limit reached', async c => {
    await header(c, 'You’ve used today’s screen jobs', 'Resets at midnight, in 6 h 12 min');
    c.appendChild(await txt('I can still answer questions, open apps and control music.', 'body', 'textSecondary', W));
    await actions(c, [await btn('Upgrade', 'primary'), await btn('Not now', 'plain')]);
  });

  await card('Card · hover peek', async c => {
    c.appendChild(await txt('Last answer', 'cap', 'textTertiary', W));
    c.appendChild(await txt('15% of £2,140 is £321.', 'body', 'textPrimary', W));
    c.appendChild(await txt('New from your Dots', 'cap', 'textTertiary', W));
    const files = AL('HORIZONTAL', { name: 'Files', itemSpacing: 8 });
    for (const n of ['Digest.pdf', 'Invoices.csv', 'Photos']) {
      const f = AL('VERTICAL', { name: 'File/' + n, itemSpacing: 4 }); f.counterAxisAlignItems = 'CENTER';
      const th = figma.createFrame(); th.name = 'Thumbnail'; th.resize(72, 54); th.cornerRadius = 6; th.fills = [paint('tile')];
      f.appendChild(th); f.appendChild(await txt(n, 'cap', 'textSecondary')); files.appendChild(f);
    }
    c.appendChild(files);
  });
  await card('Card · type to ask', async c => {
    const field = AL('HORIZONTAL', { name: 'Text field', paddingLeft: 12, paddingRight: 12 });
    field.resize(W, 36); field.primaryAxisSizingMode = 'FIXED'; field.counterAxisSizingMode = 'FIXED'; field.counterAxisAlignItems = 'CENTER';
    field.cornerRadius = 10; field.fills = [paint('tile')]; field.appendChild(await txt('Ask Dottie anything…', 'body', 'textTertiary'));
    c.appendChild(field);
    c.appendChild(await txt('Return to send · Esc to close · ⌥ Space opens this from any app', 'cap', 'textTertiary', W));
  });
  await card('Card · question', async c => {
    await header(c, 'Which Maria Gomez?', 'Adding patients · round 3 of 10', 'needsYou');
    c.appendChild(await txt('There are two in your list, born 1984 and 1991. Which one should I add?', 'body', 'textSecondary', W));
    await actions(c, [await btn('Born 1984', 'secondary'), await btn('Born 1991', 'secondary'), await btn('Skip her', 'plain')]);
  });
  await card('Card · job done', async c => {
    await header(c, 'Added 10 patients in OpenEMR', 'Done in 4 min 12 s', 'done');
    c.appendChild(await txt('All 10 are saved. Maria Gomez (1991) was already there, so I updated her phone number instead.', 'body', 'textSecondary', W));
    await actions(c, [await btn('Open details', 'secondary'), await btn('Dismiss', 'plain')]);
  });
  await card('Card · job stopped', async c => {
    await header(c, 'Stopped at round 6 of 10', 'OpenEMR signed me out', 'failed');
    c.appendChild(await txt('5 patients are saved. The other 5 are in Remaining.csv on your Desktop.', 'body', 'textSecondary', W));
    await actions(c, [await btn('Retry', 'primary'), await btn('Open details', 'plain')]);
  });
  await card('Card · learning', async c => {
    await header(c, 'Learned 2 tasks in OpenEMR', 'From 6 minutes of watching');
    c.appendChild(await txt('Add a patient · Export as PDF', 'body', 'textSecondary', W));
    await actions(c, [await btn('Open what she learned', 'primary')]);
  });
  await card('Card · level up', async c => {
    await header(c, 'Level 4: Helpful hands', '50 screen jobs done');
    c.appendChild(await txt('Your cursor can now turn into a cat. Turn it on in Settings › General.', 'body', 'textSecondary', W));
    await actions(c, [await btn('Dismiss', 'plain')]);
  });

  const section = figma.createSection(); section.name = 'Notch island'; section.x = 100; section.y = 1460;
  const set = figma.combineAsVariants(comps, section); set.name = 'Notch island';
  set.description = 'One black shape growing out of the hardware notch. Closed hugs the notch (204 × 33 on a 14" MacBook); wings extend left and right; cards drop below with content starting under the notch (45 pt top padding). Spring between sizes, about 0.35 s. On Macs without a notch it becomes a pill at the top centre.';
  let cx = 32;
  for (const c of comps.slice(0, 5)) { c.x = cx; c.y = 40; cx += c.width + 40; }
  const row1 = cx;
  cx = 32; let y = 140, rowH = 0, maxW = row1;
  comps.slice(5).forEach((c, i) => {
    if (i && i % 6 === 0) { y += rowH + 40; cx = 32; rowH = 0; }
    c.x = cx; c.y = y; cx += c.width + 40; rowH = Math.max(rowH, c.height); maxW = Math.max(maxW, cx);
  });
  set.resize(maxW, y + rowH + 40);
  set.fills = [{ type: 'SOLID', color: { r: 0.5, g: 0.53, b: 0.62 } }];
  set.cornerRadius = 16; set.x = 40; set.y = 64;
  section.resizeWithoutConstraints(set.width + 80, set.height + 120);
  figma.viewport.scrollAndZoomIntoView([section]);
  return comps.length;
}
