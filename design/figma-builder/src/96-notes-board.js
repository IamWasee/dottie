// Notes board: where "Save to notes" lands. A notebook page that scrolls both ways (brief open question:
// white or dark page), so it is built in both and Wasee picks. The saved drawing comes along as a snapshot
// that can be replayed step by step.

Object.assign(ICONS, { close: '<path d="M6 6l12 12M18 6L6 18"/>', share: '<path d="M12 3v12M8 7l4-4 4 4"/><path d="M5 12v7a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2v-7"/>' });

// The step-6 drawing, redrawn small: old work grey, "compound" coral.
function drawingSnapshot(ctx, scale) {
  const c = figma.createFrame(); c.name = 'Drawing'; c.resize(620, 790); c.fills = [];
  for (const el of BOARD) {
    const hex = el.meaning ? INK.meaning : INK.old;
    let n;
    if (el.path) { n = svgNode(620, 790, '<path d="' + el.path + '" stroke="' + hex + '" stroke-width="' + el.w + '" stroke-linecap="round" stroke-linejoin="round"/>', 'Stroke'); c.appendChild(n); n.x = 0; n.y = 0; }
    else { n = letters(ctx, el.math || el.text, el.size, hex, !!el.math); c.appendChild(n); n.x = el.x; n.y = el.y; }
  }
  c.rescale(scale);
  return c;
}

async function bullet(K, s, w) {
  const row = K.box('HORIZONTAL', 'Bullet', { itemSpacing: 10 }); row.counterAxisAlignItems = 'MIN';
  const d = figma.createEllipse(); d.name = 'Dot'; d.resize(5, 5); d.fills = [K.T.secondary];
  const holder = K.fixed(K.box('HORIZONTAL', 'Marker', { paddingTop: 8 }), 5, 18); holder.appendChild(d);
  row.appendChild(holder); row.appendChild(await K.txt(s, 'body', K.T.primary, w - 15));
  return row;
}

async function notesBoard(ctx, mode) {
  const K = kitFor(ctx, mode);
  const W = 760, H = 900, PAGE = 600, LEFT = 64;
  const win = figma.createFrame(); win.name = 'Notes board · ' + (mode === 'dark' ? 'Dark' : 'White');
  win.resize(W, H); win.cornerRadius = 12; win.clipsContent = true; win.fills = [K.C('background')]; win.strokes = [K.C('borderSubtle')];
  if (ctx.effect) await win.setEffectStyleIdAsync(ctx.effect.id);

  // Title bar.
  ['#FF5F57', '#FEBC2E', '#28C840'].forEach((hex, i) => { const l = figma.createEllipse(); l.name = 'Traffic light'; l.resize(12, 12); l.fills = [solid(hex)]; win.appendChild(l); l.x = 18 + i * 20; l.y = 20; });
  const tt = await K.txt('Compound interest', 'bodyE', K.T.primary); win.appendChild(tt); tt.x = (W - tt.width) / 2; tt.y = 17;
  const tools = K.box('HORIZONTAL', 'Toolbar', { itemSpacing: 8 }); tools.counterAxisAlignItems = 'CENTER';
  const saved = K.box('HORIZONTAL', 'Saved status', { itemSpacing: 4 }); saved.counterAxisAlignItems = 'CENTER';
  saved.appendChild(K.icon('check', 13, K.T.tertiary)); saved.appendChild(await K.txt('Saved to Notes', 'cap', K.T.tertiary));
  tools.appendChild(saved); tools.appendChild(K.iconButton('share', 'Share')); tools.appendChild(K.iconButton('more', 'More'));
  win.appendChild(tools); tools.x = W - 16 - tools.width; tools.y = 12;
  const bar = K.rule(W, 1); win.appendChild(bar); bar.y = 52;

  // The page.
  const page = K.box('VERTICAL', 'Page', { itemSpacing: 16 }); win.appendChild(page); page.x = LEFT; page.y = 88;
  page.appendChild(await K.txt('Compound interest', 't1', K.T.primary));
  page.appendChild(await K.txt('From a drawing on 4 Dec · saved by Dottie', 'cap', K.T.tertiary));
  page.appendChild(await K.txt('Compound interest means you earn interest on your interest too. Each year the amount grows by a little more than the year before, so over time the line bends upwards instead of rising straight.', 'body', K.T.primary, PAGE));
  const list = K.box('VERTICAL', 'List', { itemSpacing: 6 });
  for (const s of ['Simple: £50 every year on £1,000 at 5%.', 'Compound: £50, then £52.50, then £55.13, and so on.', 'After 10 years: £1,629 instead of £1,500.'])
    list.appendChild(await bullet(K, s, PAGE));
  page.appendChild(list);

  const eq = K.box('HORIZONTAL', 'Equation', { itemSpacing: 6 }); eq.counterAxisAlignItems = 'MAX';
  const a = letters(ctx, 'A = P', 40, '#1D1D1F', true); a.fills = [K.T.primary]; eq.appendChild(a);
  eq.appendChild(letters(ctx, '(1 + r)ⁿ', 40, INK.meaning, true));
  page.appendChild(eq);
  page.appendChild(await K.txt('A is what you end up with, P is what you put in, r is the yearly rate and n is the number of years.', 'cap', K.T.secondary, PAGE));
  page.appendChild(K.rule(PAGE, 1));

  // The saved drawing. The board stays white in both themes, like the live board.
  const snap = figma.createFrame(); snap.name = 'Drawing snapshot'; snap.resize(PAGE, 300); snap.cornerRadius = 10; snap.clipsContent = true;
  snap.fills = [solid('#FFFFFF')]; snap.strokes = [K.C('borderSubtle')];
  const d = drawingSnapshot(ctx, 0.36); snap.appendChild(d); d.x = (PAGE - d.width) / 2; d.y = (300 - d.height) / 2;
  page.appendChild(snap);
  const cap = K.box('HORIZONTAL', 'Snapshot caption', { itemSpacing: 8 }); cap.counterAxisAlignItems = 'CENTER';
  cap.appendChild(await K.txt('Drawing from 4 Dec · 6 steps', 'cap', K.T.tertiary));
  cap.appendChild(await K.button('Replay', 'plain', 'play'));
  page.appendChild(cap);

  // The page keeps going to the right: a second column, cut off by the window edge.
  const next = K.box('VERTICAL', 'Next column', { itemSpacing: 16 }); win.appendChild(next); next.x = LEFT + PAGE + 64; next.y = 88;
  next.appendChild(await K.txt('Try it', 't3', K.T.primary));
  next.appendChild(await K.txt('What if you added £100 every year as well? Ask Dottie to draw it.', 'body', K.T.primary, PAGE));
  for (const [y, v] of [['Year 1', '£1,150'], ['Year 5', '£1,857'], ['Year 10', '£2,887']]) {
    const r = K.box('HORIZONTAL', 'Row/' + y, { itemSpacing: 24 });
    r.appendChild(await K.txt(y, 'body', K.T.secondary, 80)); r.appendChild(await K.txt(v, 'bodyE', K.T.primary));
    next.appendChild(r);
  }

  // Scrollbars: it scrolls both ways.
  const vt = figma.createRectangle(); vt.name = 'Scrollbar/vertical'; vt.resize(6, 240); vt.cornerRadius = 3; vt.fills = [K.C('borderStrong')]; win.appendChild(vt); vt.x = W - 10; vt.y = 64;
  const ht = figma.createRectangle(); ht.name = 'Scrollbar/horizontal'; ht.resize(420, 6); ht.cornerRadius = 3; ht.fills = [K.C('borderStrong')]; win.appendChild(ht); ht.x = 12; ht.y = H - 10;
  return win;
}
