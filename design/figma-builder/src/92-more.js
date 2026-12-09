// Home pages under "More" in the sidebar: Projects, Code, Pictures, Smart Replays, Smart Home, Brain,
// Meetings, Phone, Profile, Admin. Shared helpers live here; the pages are in 93-, 94- and 94b-.

Object.assign(ICONS, {
  grip: '<circle cx="9" cy="6.5" r="1.2" fill="#000" stroke="none"/><circle cx="15" cy="6.5" r="1.2" fill="#000" stroke="none"/><circle cx="9" cy="12" r="1.2" fill="#000" stroke="none"/><circle cx="15" cy="12" r="1.2" fill="#000" stroke="none"/><circle cx="9" cy="17.5" r="1.2" fill="#000" stroke="none"/><circle cx="15" cy="17.5" r="1.2" fill="#000" stroke="none"/>',
  play: '<path d="M8 5.5v13l10.5-6.5z"/>',
  wifi: '<path d="M4 9a12 12 0 0 1 16 0M7 12.5a7.5 7.5 0 0 1 10 0M10 16a3 3 0 0 1 4 0"/><circle cx="12" cy="19" r="0.8" fill="#000"/>',
  tv: '<rect x="3" y="5" width="18" height="12" rx="2"/><path d="M8.5 20.5h7"/>',
  bulb: '<path d="M9 17.5h6M10 20.5h4"/><path d="M12 3.5a6 6 0 0 0-3.5 10.9V16h7v-1.6A6 6 0 0 0 12 3.5z"/>',
  flame: '<path d="M12 3c1 3.5 5 5.5 5 10a5 5 0 0 1-10 0c0-2.5 1.5-3.5 2-5.5 1 1.5 2 2 2 2S11 6 12 3z"/>'
});

async function buildMorePages() {
  const ctx = await homeContext();
  const section = await freshSection('Screens', 'Home · More');
  const L = kitFor(ctx, 'light'), D = kitFor(ctx, 'dark');
  const builders = [projectsPage, codePage, picturesPage, replaysPage, smartHomePage, brainKnowsPage, brainTimelinePage, brainToolsPage,
    meetingsPage, meetingsLivePage, phonePairedPage, phonePairingPage, profilePage, adminPage];
  const frames = [];
  for (const b of builders) { frames.push(await b(L)); frames.push(await b(D)); }
  layoutInSection(section, frames, 2);
  return 'More pages built: ' + frames.length + ' frames (Projects, Code, Pictures, Smart Replays, Smart Home, Brain, Meetings, Phone, Profile, Admin)';
}

// A Home window for one of the More pages, with a scrolling content column of width `width`.
async function morePage(K, frameName, selected, title, width) {
  const H = await K.homeWindow(frameName + ' · ' + (K.isDark ? 'Dark' : 'Light'), selected, title);
  const body = figma.createFrame(); body.name = 'Page'; body.resize(H.MW, 720 - H.top); body.fills = []; body.clipsContent = true;
  H.win.appendChild(body); body.x = H.MX; body.y = H.top;
  const CW = width || H.MW - 48;
  const col = K.box('VERTICAL', 'Content', { itemSpacing: 18, paddingTop: 18, paddingBottom: 24 });
  col.resize(CW, 100); col.counterAxisSizingMode = 'FIXED'; col.primaryAxisSizingMode = 'AUTO'; body.appendChild(col); col.x = (H.MW - CW) / 2;
  return Object.assign(H, { body, col, CW });
}

// A titled group with a rounded list of rows (the native Mac grouped-list look). Returns the rows box.
async function moreGroup(K, parent, title, sub) {
  const g = K.box('VERTICAL', 'Group/' + title, { itemSpacing: 6 }); parent.appendChild(g); g.layoutSizingHorizontal = 'FILL';
  if (title) g.appendChild(await K.txt(title, 'bodyE', K.T.primary));
  if (sub) g.appendChild(await K.txt(sub, 'cap', K.T.tertiary, parent.width - 40));
  const rows = K.box('VERTICAL', 'Rows'); rows.cornerRadius = 10; rows.fills = [K.C('surface1')]; rows.strokes = [K.C('borderSubtle')]; rows.clipsContent = true;
  g.appendChild(rows); rows.layoutSizingHorizontal = 'FILL';
  return rows;
}

// One row in a group: optional leading node, title and subtitle, then trailing nodes on the right.
async function moreRow(K, rows, name, title, sub, trailing, leading, subWidth) {
  if (rows.children.length) { const d = K.rule(10, 1); rows.appendChild(d); d.layoutSizingHorizontal = 'FILL'; }
  const r = K.box('HORIZONTAL', name, { itemSpacing: 12, paddingLeft: 12, paddingRight: 12, paddingTop: 10, paddingBottom: 10 });
  r.counterAxisAlignItems = 'CENTER'; rows.appendChild(r); r.layoutSizingHorizontal = 'FILL';
  if (leading) r.appendChild(leading);
  const tc = K.box('VERTICAL', 'Text', { itemSpacing: 2 }); r.appendChild(tc); tc.layoutGrow = 1;
  tc.appendChild(await K.txt(title, 'bodyE', K.T.primary));
  if (sub) tc.appendChild(await K.txt(sub, 'cap', K.T.tertiary, subWidth || 420));
  for (const t of trailing || []) r.appendChild(t);
  return r;
}

// Rounded square with an icon: the leading picture of a row.
function moreTile(K, ic, size, fam) {
  const t = K.fixed(K.box('HORIZONTAL', 'Icon tile'), size, size); t.cornerRadius = Math.round(size * 0.25);
  t.primaryAxisAlignItems = 'CENTER'; t.counterAxisAlignItems = 'CENTER';
  const v = fam && K.dotVar(fam, 4);
  t.fills = [v ? bindPaint(v) : K.C('surface2')];
  t.appendChild(K.icon(ic, Math.round(size * 0.55), v ? solid('#FFFFFF') : K.T.secondary));
  return t;
}

// A text field: value in primary text, or a placeholder in tertiary text when `placeholder` is true.
async function moreField(K, name, text, w, h, placeholder) {
  const f = K.fixed(K.box('HORIZONTAL', 'Field/' + name, { paddingLeft: 10, paddingRight: 10, paddingTop: h > 40 ? 9 : 0 }), w, h || 28);
  f.counterAxisAlignItems = h > 40 ? 'MIN' : 'CENTER'; f.cornerRadius = 6;
  f.fills = [K.C('background')]; f.strokes = [K.C('borderStrong')];
  f.appendChild(await K.txt(text, 'body', placeholder ? K.T.tertiary : K.T.primary, h > 40 ? w - 20 : undefined));
  return f;
}

// A slider with its label and current value above the track.
async function moreSlider(K, label, valueText, fraction, w) {
  const s = K.box('VERTICAL', 'Slider/' + label, { itemSpacing: 8 });
  const head = K.fixed(K.box('HORIZONTAL', 'Label'), w, 18); head.counterAxisAlignItems = 'CENTER'; s.appendChild(head);
  const l = await K.txt(label, 'body', K.T.primary); head.appendChild(l); l.layoutGrow = 1;
  head.appendChild(await K.txt(valueText, 'cap', K.T.tertiary));
  const track = figma.createFrame(); track.name = 'Track'; track.resize(w, 16); track.fills = []; s.appendChild(track);
  const bg = figma.createRectangle(); bg.resize(w, 4); bg.cornerRadius = 2; bg.fills = [K.C('surface3')]; track.appendChild(bg); bg.y = 6;
  const on = figma.createRectangle(); on.resize(Math.round(w * fraction), 4); on.cornerRadius = 2; on.fills = [K.C('accent')]; track.appendChild(on); on.y = 6;
  const knob = figma.createEllipse(); knob.name = 'Knob'; knob.resize(16, 16); knob.fills = [solid('#FFFFFF')]; knob.strokes = [K.C('borderStrong')];
  track.appendChild(knob); knob.x = Math.round(w * fraction) - 8;
  return s;
}

// A small uppercase-free caption used above blocks that are not grouped lists.
async function moreIntro(K, H, text) {
  const t = await K.txt(text, 'cap', K.T.secondary, H.CW); H.col.appendChild(t);
  return t;
}
