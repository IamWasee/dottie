// Shared kit for Home window pages and floating surfaces: icons, text, buttons, chips,
// Dot logos and the Home window chrome (traffic lights, sidebar, toolbar).

const ICONS = {
  chat: '<path d="M4 6.5A2.5 2.5 0 0 1 6.5 4h11A2.5 2.5 0 0 1 20 6.5v7a2.5 2.5 0 0 1-2.5 2.5H10l-4 3.5V16h.5A2.5 2.5 0 0 1 4 13.5z"/>',
  dots: '<circle cx="8" cy="8" r="2.6"/><circle cx="16" cy="8" r="2.6"/><circle cx="8" cy="16" r="2.6"/><circle cx="16" cy="16" r="2.6"/>',
  skills: '<path d="M11 3.5l1.7 4.8 4.8 1.7-4.8 1.7L11 16.5l-1.7-4.8L4.5 10l4.8-1.7z"/><path d="M18 15l.7 1.8 1.8.7-1.8.7L18 20l-.7-1.8-1.8-.7 1.8-.7z"/>',
  apps: '<rect x="3" y="5" width="18" height="14" rx="2.5"/><path d="M3 9h18"/>',
  notes: '<path d="M6 3.5h8.5L19 8v12.5H6z"/><path d="M9.5 12.5h6M9.5 16h4"/>',
  link: '<path d="M10 14a4 4 0 0 0 5.7 0l3-3a4 4 0 0 0-5.7-5.7l-1 1"/><path d="M14 10a4 4 0 0 0-5.7 0l-3 3a4 4 0 0 0 5.7 5.7l1-1"/>',
  usage: '<path d="M5 19.5v-6M10 19.5v-10M15 19.5v-7M20 19.5V5"/>',
  settings: '<path d="M4 7h9M17 7h3M4 17h3M11 17h9"/><circle cx="15" cy="7" r="2"/><circle cx="9" cy="17" r="2"/>',
  // Gear outline after Lucide's "settings" icon (ISC licence).
  gear: '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
  search: '<circle cx="11" cy="11" r="6"/><path d="M15.5 15.5L20 20"/>',
  more: '<circle cx="6" cy="12" r="1.5" fill="#000" stroke="none"/><circle cx="12" cy="12" r="1.5" fill="#000" stroke="none"/><circle cx="18" cy="12" r="1.5" fill="#000" stroke="none"/>',
  photo: '<rect x="3" y="5" width="18" height="14" rx="2.5"/><circle cx="9" cy="10" r="1.6"/><path d="M3.5 17l5-4.5 4 3.5 3-2.5 5 4"/>',
  mic: '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5.5 11a6.5 6.5 0 0 0 13 0M12 17.5V21"/>',
  send: '<path d="M12 19V5M6 11l6-6 6 6"/>',
  trash: '<path d="M4 7h16M9.5 7V4.5h5V7M6.5 7l1 13h9l1-13"/>',
  copy: '<rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V5.5A1.5 1.5 0 0 0 14.5 4h-9A1.5 1.5 0 0 0 4 5.5v9A1.5 1.5 0 0 0 5.5 16H8"/>',
  opened: '<path d="M14 4h6v6M20 4l-8 8"/><path d="M18 14v4.5a1.5 1.5 0 0 1-1.5 1.5h-11A1.5 1.5 0 0 1 4 18.5v-11A1.5 1.5 0 0 1 5.5 6H10"/>',
  cursor: '<path d="M5 3.5l14 7-6.2 1.8L11 18.5z"/>',
  learned: '<circle cx="12" cy="12" r="8.5"/><path d="M8.5 12.3l2.4 2.4 4.6-4.9"/>',
  chevron: '<path d="M9.5 6l6 6-6 6"/>',
  chevronDown: '<path d="M6 9.5l6 6 6-6"/>',
  record: '<circle cx="12" cy="12" r="8.5"/><circle cx="12" cy="12" r="3.2" fill="#000" stroke="none"/>',
  calendar: '<rect x="4" y="5" width="16" height="15" rx="2.5"/><path d="M4 10h16M9 3v4M15 3v4"/>',
  plus: '<path d="M12 5v14M5 12h14"/>',
  lock: '<rect x="5" y="10.5" width="14" height="10" rx="2.5"/><path d="M8.5 10.5V8a3.5 3.5 0 0 1 7 0v2.5"/>',
  pause: '<path d="M9 5.5v13M15 5.5v13"/>',
  stop: '<rect x="6" y="6" width="12" height="12" rx="2"/>',
  check: '<path d="M5.5 12.5l4 4 9-9.5"/>',
  doneCircle: '<circle cx="12" cy="12" r="9" fill="#000" stroke="none"/><path d="M8 12.3l2.7 2.7 5.3-5.6" stroke="#fff" stroke-width="2"/>',
  todoCircle: '<circle cx="12" cy="12" r="8.5"/>',
  working: '<path d="M12 4v4M12 16v4M4 12h4M16 12h4M6.3 6.3l2.8 2.8M14.9 14.9l2.8 2.8M6.3 17.7l2.8-2.8M14.9 9.1l2.8-2.8" stroke-width="2"/>',
  alert: '<path d="M12 4l9 16H3z"/><path d="M12 10v4.5M12 17.2v.3"/>',
  file: '<path d="M6 3.5h8.5L19 8v12.5H6z"/><path d="M14.5 3.5V8H19"/>',
  repeat: '<path d="M17 3.5l3 3-3 3"/><path d="M20 6.5H8a4 4 0 0 0-4 4V12M7 20.5l-3-3 3-3"/><path d="M4 17.5h12a4 4 0 0 0 4-4V12"/>',
  sparkle: '<path d="M12 3l1.9 5.6L19.5 10.5l-5.6 1.9L12 18l-1.9-5.6L4.5 10.5l5.6-1.9z"/>',
  deck: '<rect x="3.5" y="4.5" width="17" height="12" rx="2"/><path d="M12 16.5V20M8.5 20h7"/>',
  receipt: '<path d="M6 3.5h12v17l-2.5-1.5-2 1.5-1.5-1.5-1.5 1.5-2-1.5L6 20.5z"/><path d="M9 8h6M9 11.5h6M9 15h3.5"/>',
  folder: '<path d="M3.5 7a2 2 0 0 1 2-2h4l2 2.5h7a2 2 0 0 1 2 2V17a2 2 0 0 1-2 2h-13a2 2 0 0 1-2-2z"/>',
  book: '<path d="M4 5.5A1.5 1.5 0 0 1 5.5 4H11v16H5.5A1.5 1.5 0 0 1 4 18.5zM13 4h5.5A1.5 1.5 0 0 1 20 5.5v13a1.5 1.5 0 0 1-1.5 1.5H13z"/>',
  code: '<path d="M8.5 7.5L4 12l4.5 4.5M15.5 7.5L20 12l-4.5 4.5M13.5 5l-3 14"/>',
  person: '<circle cx="12" cy="8.5" r="3.5"/><path d="M5 20a7 7 0 0 1 14 0"/>',
  terminal: '<rect x="3" y="4.5" width="18" height="15" rx="2.5"/><path d="M7 10l3 2.5L7 15M12.5 15.5h4.5"/>',
  speaker: '<path d="M4 9.5h3.5L12 5.5v13l-4.5-4H4z"/><path d="M15.5 9a4.5 4.5 0 0 1 0 6M18 6.5a8 8 0 0 1 0 11"/>',
  home: '<path d="M4 11l8-6.5 8 6.5"/><path d="M6 9.5v10h12v-10"/>',
  power: '<path d="M12 3.5V11"/><path d="M7 6.5a7 7 0 1 0 10 0"/>',
  wifiOff: '<path d="M4 9a12 12 0 0 1 16 0M7 12.5a7.5 7.5 0 0 1 10 0M10 16a3 3 0 0 1 4 0M4 4l16 16"/>',
  menubar: '<path d="M6 4l10 5-4.5 1.3L10 15z" fill="#000"/><circle cx="17" cy="16" r="3" fill="#000" stroke="none"/>',
  replay: '<path d="M4 12a8 8 0 1 0 2.4-5.7L4 8.5"/><path d="M4 4v4.5h4.5"/><path d="M10.5 9v6l4.5-3z"/>',
  brain: '<path d="M9 4.5a3 3 0 0 0-3 3 3 3 0 0 0-1.5 5.3A3 3 0 0 0 7.5 18 2.5 2.5 0 0 0 12 19.5V6a2 2 0 0 0-3-1.5z"/><path d="M15 4.5a3 3 0 0 1 3 3 3 3 0 0 1 1.5 5.3 3 3 0 0 1-3 5.2A2.5 2.5 0 0 1 12 19.5"/>',
  wave: '<path d="M4 10v4M8 7v10M12 4v16M16 8v8M20 10.5v3"/>',
  phone: '<rect x="7" y="2.5" width="10" height="19" rx="2.5"/><path d="M11 18.5h2"/>',
  star: '<path d="M12 3.5l2.6 5.3 5.9.9-4.3 4.1 1 5.8-5.2-2.7-5.2 2.7 1-5.8-4.3-4.1 5.9-.9z"/>',
  admin: '<path d="M12 3l7.5 3v5.5c0 4.5-3.2 8-7.5 9.5-4.3-1.5-7.5-5-7.5-9.5V6z"/><path d="M9 12l2 2 4-4"/>'
};

// Pages under "More" in the sidebar: [icon, label]. Admin shows only once it has been unlocked.
const MORE_PAGES = [['folder', 'Projects'], ['code', 'Code'], ['photo', 'Pictures'], ['replay', 'Smart Replays'], ['home', 'Smart Home'],
  ['brain', 'Brain'], ['wave', 'Meetings'], ['phone', 'Phone'], ['star', 'Profile'], ['admin', 'Admin']];

// Everything a builder needs that does not depend on light or dark.
async function homeContext() {
  for (const s of ['Regular', 'Medium', 'Semi Bold', 'Bold']) await figma.loadFontAsync({ family: 'Inter', style: s });
  const vars = await figma.variables.getLocalVariablesAsync();
  const find = (coll, name) => {
    const v = vars.find(x => x.variableCollectionId === coll && x.name === name);
    if (!v) throw new Error('Missing variable ' + name);
    return v;
  };
  const comps = pageNamed('Components');
  if (comps.loadAsync) await comps.loadAsync();
  const glyphSet = comps.findOne(n => n.type === 'COMPONENT_SET' && n.name === 'Dot glyph');
  const effect = (await figma.getLocalEffectStylesAsync()).find(s => s.name === 'Floating surface');
  return { vars, find, glyphSet, effect };
}

const bindPaint = v => figma.variables.setBoundVariableForPaint({ type: 'SOLID', color: { r: 0, g: 0, b: 0 } }, 'color', v);
const solid = hex => ({ type: 'SOLID', color: { r: parseInt(hex.slice(1, 3), 16) / 255, g: parseInt(hex.slice(3, 5), 16) / 255, b: parseInt(hex.slice(5, 7), 16) / 255 } });

// Removes a builder's old section and returns a new one placed below everything else on the page.
async function freshSection(pageName, sectionName) {
  const page = pageNamed(pageName);
  await figma.setCurrentPageAsync(page);
  const old = page.children.find(n => n.type === 'SECTION' && n.name === sectionName);
  if (old) old.remove();
  const section = figma.createSection(); section.name = sectionName;
  const bottom = page.children.filter(n => n !== section).reduce((m, n) => Math.max(m, n.y + n.height), 0);
  section.x = 100; section.y = bottom + 240;
  return section;
}

// Grid of frames inside a section: `cols` per row, fixed gaps, section sized to fit.
function layoutInSection(section, frames, cols) {
  let rowY = 100, x = 80, rowH = 0, maxW = 0;
  frames.forEach((f, i) => {
    if (i && i % cols === 0) { rowY += rowH + 140; x = 80; rowH = 0; }
    section.appendChild(f); f.x = x; f.y = rowY;
    x += f.width + 120; rowH = Math.max(rowH, f.height); maxW = Math.max(maxW, x);
  });
  section.resizeWithoutConstraints(maxW - 120 + 80, rowY + rowH + 80);
  figma.viewport.scrollAndZoomIntoView([section]);
}

// Light/dark-specific helpers. `mode` is 'light', 'dark' or 'float' (floating surfaces are always dark).
function kitFor(ctx, mode) {
  const isDark = mode !== 'light';
  const C = n => bindPaint(ctx.find(mode === 'dark' ? DARK : LIGHT, 'color/' + n));
  const F = n => bindPaint(ctx.find(FLOAT, 'float/' + n));
  const T = mode === 'float'
    ? { primary: F('textPrimary'), secondary: F('textSecondary'), tertiary: F('textTertiary') }
    : { primary: C('textPrimary'), secondary: C('textSecondary'), tertiary: C('textTertiary') };
  const dotVar = (fam, tone) => ctx.vars.find(x => x.variableCollectionId === DOT && x.name === 'dot/' + fam + '/' + tone);

  function icon(name, size, paint) {
    const n = figma.createNodeFromSvg('<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round">' + ICONS[name] + '</svg>');
    n.name = 'Icon/' + name; n.fills = [];
    for (const v of n.findAll(x => 'strokes' in x)) {
      const white = v.strokes.length && v.strokes[0].color && v.strokes[0].color.r > 0.9;
      if (v.strokes.length && !white) v.strokes = [paint];
      if (v.fills && v.fills.length) v.fills = [paint];
    }
    n.rescale(size / 24);
    return n;
  }
  async function txt(s, style, paint, w) {
    const t = figma.createText(); await t.setTextStyleIdAsync(TS[style]);
    t.characters = s; t.fills = [paint || T.primary];
    if (w) { t.resize(w, t.height); t.textAutoResize = 'HEIGHT'; } else t.textAutoResize = 'WIDTH_AND_HEIGHT';
    return t;
  }
  function box(dir, name, props) { const f = AL(dir, Object.assign({ name }, props || {})); return f; }
  function fixed(f, w, h) { f.resize(w, h); f.primaryAxisSizingMode = 'FIXED'; f.counterAxisSizingMode = 'FIXED'; return f; }
  function hug(f) { f.primaryAxisSizingMode = 'AUTO'; f.counterAxisSizingMode = 'AUTO'; return f; }
  function eyes(size, radius) {
    const e = figma.createFrame(); e.name = 'Dottie eyes'; e.resize(size, size); e.cornerRadius = radius; e.fills = [F('notch')];
    const pw = Math.round(size * 0.15), ph = Math.round(size * 0.3);
    for (const dx of [-1, 1]) {
      const p = figma.createRectangle(); p.resize(pw, ph); p.cornerRadius = pw / 2; p.fills = [F('textPrimary')];
      e.appendChild(p); p.x = size / 2 + dx * pw * 0.9 - pw / 2; p.y = (size - ph) / 2;
    }
    return e;
  }
  function iconButton(name, label, paint) {
    const b = fixed(box('HORIZONTAL', 'Icon button/' + label), 28, 28);
    b.primaryAxisAlignItems = 'CENTER'; b.counterAxisAlignItems = 'CENTER'; b.cornerRadius = 6;
    b.appendChild(icon(name, 16, paint || T.secondary));
    return b;
  }
  async function button(label, kind, iconName) {
    const b = box('HORIZONTAL', 'Button/' + label, { itemSpacing: 6, paddingLeft: 12, paddingRight: 12 });
    b.resize(10, 28); b.primaryAxisSizingMode = 'AUTO'; b.counterAxisSizingMode = 'FIXED'; b.counterAxisAlignItems = 'CENTER'; b.cornerRadius = 6;
    let paint;
    if (kind === 'primary') { b.fills = [mode === 'float' ? F('textPrimary') : C('accent')]; paint = mode === 'float' ? F('panel') : solid('#FFFFFF'); }
    else if (kind === 'secondary') { b.fills = [mode === 'float' ? F('hairline') : C('background')]; if (mode !== 'float') b.strokes = [C('borderStrong')]; paint = T.primary; }
    else if (kind === 'destructive') { paint = mode === 'float' ? F('failed') : C('destructiveText'); }
    else { paint = mode === 'float' ? F('progress') : C('accentText'); b.paddingLeft = 6; b.paddingRight = 6; }
    if (iconName) b.appendChild(icon(iconName, 14, paint));
    b.appendChild(await txt(label, kind === 'primary' ? 'bodyE' : 'body', paint));
    return b;
  }
  async function chip(label, on, iconName) {
    const c = box('HORIZONTAL', 'Chip/' + label + (on ? ' (selected)' : ''), { itemSpacing: 6, paddingLeft: 10, paddingRight: 10 });
    c.resize(10, 26); c.primaryAxisSizingMode = 'AUTO'; c.counterAxisSizingMode = 'FIXED'; c.counterAxisAlignItems = 'CENTER'; c.cornerRadius = 13;
    if (on) c.fills = [C('accentSubtle')]; else c.strokes = [C('borderSubtle')];
    if (iconName) c.appendChild(icon(iconName, 13, on ? C('accentText') : T.secondary));
    c.appendChild(await txt(label, on ? 'capE' : 'cap', on ? C('accentText') : T.secondary));
    return c;
  }
  async function badge(label, tone) {
    const b = box('HORIZONTAL', 'Badge/' + label, { paddingLeft: 6, paddingRight: 6, paddingTop: 1, paddingBottom: 1 });
    b.cornerRadius = 5;
    const map = { premium: ['accentSubtle', 'accentText'], warning: ['surface2', 'warningText'], success: ['surface2', 'success'] };
    const [bg, fg] = map[tone] || ['surface3', 'textSecondary'];
    b.fills = [C(bg)]; b.appendChild(await txt(label, 'capE', C(fg)));
    return b;
  }
  async function segmented(labels, onIndex) {
    const s = box('HORIZONTAL', 'Segmented control', { itemSpacing: 2, paddingLeft: 2, paddingRight: 2, paddingTop: 2, paddingBottom: 2 });
    s.cornerRadius = 7; s.fills = [C('surface2')];
    for (let i = 0; i < labels.length; i++) {
      const seg = box('HORIZONTAL', 'Segment/' + labels[i], { paddingLeft: 12, paddingRight: 12 });
      seg.resize(10, 24); seg.primaryAxisSizingMode = 'AUTO'; seg.counterAxisSizingMode = 'FIXED'; seg.counterAxisAlignItems = 'CENTER'; seg.cornerRadius = 5;
      if (i === onIndex) { seg.fills = [C('background')]; seg.strokes = [C('borderSubtle')]; }
      seg.appendChild(await txt(labels[i], i === onIndex ? 'bodyE' : 'body', i === onIndex ? T.primary : T.secondary));
      s.appendChild(seg);
    }
    return s;
  }
  function toggle(on, paintOn) {
    const t = figma.createFrame(); t.name = 'Toggle/' + (on ? 'On' : 'Off'); t.resize(26, 15); t.cornerRadius = 7.5;
    t.fills = [on ? (paintOn || C('accent')) : (mode === 'float' ? F('raised') : C('surface4'))];
    const k = figma.createEllipse(); k.name = 'Knob'; k.resize(13, 13); k.fills = [solid('#FFFFFF')]; t.appendChild(k); k.x = on ? 12 : 1; k.y = 1;
    return t;
  }
  // A Dot logo: one of the 20 glyphs on the dark tile, coloured from the Dot palette.
  function dotLogo(size, shape, fam, tone) {
    const tile = figma.createFrame(); tile.name = 'Dot logo'; tile.resize(size, size); tile.cornerRadius = Math.round(size * 0.25);
    tile.fills = [F('tile')];
    const v = dotVar(fam, tone || 3);
    const variants = ctx.glyphSet ? ctx.glyphSet.children : [];
    if (variants.length) {
      const inst = variants[shape % variants.length].createInstance();
      const g = Math.round(size * 0.62); inst.resize(g, g);
      const glyph = inst.findOne(n => n.name === 'Glyph') || inst;
      if (v && 'fills' in glyph) glyph.fills = [bindPaint(v)];
      tile.appendChild(inst); inst.x = (size - g) / 2; inst.y = (size - g) / 2;
    } else {
      const e = figma.createEllipse(); const g = Math.round(size * 0.5); e.resize(g, g); e.fills = [v ? bindPaint(v) : C('accent')];
      tile.appendChild(e); e.x = (size - g) / 2; e.y = (size - g) / 2;
    }
    return tile;
  }
  function statusDot(state, size) {
    const d = figma.createEllipse(); d.name = 'Status/' + state; d.resize(size || 7, size || 7);
    const map = { working: 'accent', needs: 'warning', done: 'success', failed: 'destructive', idle: 'textTertiary' };
    d.fills = [mode === 'float' ? F({ working: 'progress', needs: 'needsYou', done: 'done', failed: 'failed', idle: 'textTertiary' }[state]) : C(map[state])];
    return d;
  }
  function rule(w, h) { const r = figma.createRectangle(); r.name = 'Divider'; r.resize(w, h); r.fills = [mode === 'float' ? F('hairline') : C('borderSubtle')]; return r; }

  // Home window chrome. Returns the window and the geometry of the page area.
  async function homeWindow(name, selected, title, plan) {
    const win = figma.createFrame(); win.name = name;
    win.resize(1100, 720); win.cornerRadius = 12; win.clipsContent = true;
    win.fills = [C('background')]; win.strokes = [C('borderSubtle')];
    const side = figma.createFrame(); side.name = 'Sidebar'; side.resize(220, 720); side.fills = [C('surface1')]; win.appendChild(side);
    const sr = rule(1, 720); side.appendChild(sr); sr.x = 219;
    ['#FF5F57', '#FEBC2E', '#28C840'].forEach((hex, i) => {
      const l = figma.createEllipse(); l.name = 'Window control'; l.resize(12, 12); l.fills = [solid(hex)]; side.appendChild(l); l.x = 20 + i * 20; l.y = 20;
    });
    const who = box('HORIZONTAL', 'Dottie', { itemSpacing: 10 }); who.counterAxisAlignItems = 'CENTER';
    side.appendChild(who); who.x = 18; who.y = 56;
    who.appendChild(eyes(28, 8));
    const whoText = box('VERTICAL', 'Name', { itemSpacing: 1 }); who.appendChild(whoText);
    whoText.appendChild(await txt('Dottie', 'bodyE', T.primary));
    const status = box('HORIZONTAL', 'Status', { itemSpacing: 5 }); status.counterAxisAlignItems = 'CENTER'; whoText.appendChild(status);
    status.appendChild(statusDot('done', 6)); status.appendChild(await txt('Ready', 'cap', T.tertiary));

    // Sidebar: Conversation with its nested sections, then Dots and Skills (Wasee's layout, 4 Dec).
    const nav = box('VERTICAL', 'Pages', { itemSpacing: 2 }); side.appendChild(nav); nav.x = 10; nav.y = 108;
    // "More" holds the pages people use less often; it opens only while one of them is showing.
    const moreOpen = MORE_PAGES.some(([, label]) => label === selected);
    const pages = [['chat', 'Conversation', null, 0, 'open'], ['apps', 'Apps she knows', null, 1], ['notes', 'Notes and drawings', null, 1],
      ['link', 'Connections', null, 1], ['dots', 'Dots', '3', 0], ['skills', 'Skills', null, 0], ['more', 'More', null, 0, moreOpen ? 'open' : 'closed'],
      ...(moreOpen ? MORE_PAGES.map(([ic, label]) => [ic, label, null, 1]) : [])];
    for (const [ic, label, count, depth, parent] of pages) {
      const on = label === selected;
      const it = fixed(box('HORIZONTAL', 'Sidebar item/' + label + (on ? ' (selected)' : ''), { itemSpacing: 8, paddingLeft: depth ? 30 : 8, paddingRight: 8 }), 200, depth ? 28 : 30);
      it.counterAxisAlignItems = 'CENTER'; it.cornerRadius = 6;
      if (on) it.fills = [C('accentSubtle')];
      it.appendChild(icon(ic, depth ? 14 : 16, on ? C('accentText') : T.secondary));
      const lt = await txt(label, on ? 'bodyE' : 'body', on ? C('accentText') : T.primary); it.appendChild(lt); lt.layoutGrow = 1;
      if (count) {
        const b = box('HORIZONTAL', 'Count', { paddingLeft: 6, paddingRight: 6, paddingTop: 1, paddingBottom: 1 });
        b.cornerRadius = 8; b.fills = [C('surface3')]; b.appendChild(await txt(count, 'capE', T.secondary)); it.appendChild(b);
      }
      if (parent) it.appendChild(icon(parent === 'open' ? 'chevronDown' : 'chevron', 12, T.tertiary));
      nav.appendChild(it);
      if (label === 'Connections' || label === 'Skills') { const gap = box('VERTICAL', 'Group gap'); gap.resize(10, 8); gap.primaryAxisSizingMode = 'FIXED'; nav.appendChild(gap); }
    }

    // Account row at the bottom, with Settings (gear) beside it. Usage and plan live in Settings.
    const premium = plan === 'premium';
    const ar = rule(196, 1); side.appendChild(ar); ar.x = 12; ar.y = 720 - 64;
    const acct = fixed(box('HORIZONTAL', 'Account', { itemSpacing: 10, paddingLeft: 8, paddingRight: 4 }), 200, 44);
    acct.counterAxisAlignItems = 'CENTER'; side.appendChild(acct); acct.x = 10; acct.y = 720 - 56;
    const av = fixed(box('HORIZONTAL', 'Avatar'), 28, 28); av.cornerRadius = 14; av.fills = [C('accentSubtle')];
    av.primaryAxisAlignItems = 'CENTER'; av.counterAxisAlignItems = 'CENTER'; av.appendChild(await txt('S', 'bodyE', C('accentText'))); acct.appendChild(av);
    const at = box('VERTICAL', 'Who', { itemSpacing: 1 }); acct.appendChild(at); at.layoutGrow = 1;
    at.appendChild(await txt('Sam Rivera', 'bodyE', T.primary));
    const pr = box('HORIZONTAL', 'Plan', { itemSpacing: 6 }); pr.counterAxisAlignItems = 'CENTER'; at.appendChild(pr);
    pr.appendChild(await txt(premium ? 'Premium' : 'Free plan', 'cap', T.tertiary));
    if (!premium) pr.appendChild(await txt('Upgrade', 'capE', C('accentText')));
    acct.appendChild(iconButton('gear', 'Settings'));

    const MX = 220, MW = 880;
    const tt = await txt(title, 'head', T.primary); win.appendChild(tt); tt.x = MX + 24; tt.y = (52 - tt.height) / 2;
    const tools = box('HORIZONTAL', 'Toolbar', { itemSpacing: 8 }); tools.counterAxisAlignItems = 'CENTER'; win.appendChild(tools);
    const bar = rule(MW, 1); win.appendChild(bar); bar.x = MX; bar.y = 52;
    // Call after adding toolbar items so it sits flush right.
    const placeTools = () => { tools.x = 1100 - 16 - tools.width; tools.y = (52 - tools.height) / 2; };
    return { win, side, tools, placeTools, titleNode: tt, MX, MW, top: 53 };
  }

  return { isDark, effect: ctx.effect, C, F, T, dotVar, icon, txt, box, fixed, hug, eyes, iconButton, button, chip, badge, segmented, toggle, dotLogo, statusDot, rule, homeWindow };
}
