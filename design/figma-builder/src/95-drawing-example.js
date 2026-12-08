// Drawings (brief §3 on-screen layer, Wasee's focus area): a full worked example, frame by frame.
// "Explain this graph" → Dottie opens a white board beside the chart and explains compound interest
// in six steps. Style from the brief: white board, grey pens, colour only for meaning, new strokes in
// the accent that fade to grey, old work faded not erased, rounded all-caps lettering.

const INK = { old: '#8E8E93', fresh: '#0066CC', meaning: '#E15955', mark: '#FF3B30', cursor: '#3380FF' };

// Every board element, tagged with the step that draws it. meaning: keeps the "compound" colour.
const BOARD = [
  { s: 2, path: 'M60 520H470M462 514l8 6-8 6M60 520V100M54 108l6-8 6 8', w: 2.5 },
  { s: 2, text: 'YEARS', x: 410, y: 534, size: 15 }, { s: 2, text: 'MONEY', x: 74, y: 92, size: 15 },
  { s: 2, text: '0', x: 54, y: 530, size: 13 }, { s: 2, text: '10', x: 452, y: 530, size: 13 },
  { s: 3, path: 'M60 470L440 330', w: 3 },
  { s: 3, text: 'SIMPLE', x: 452, y: 318, size: 16 }, { s: 3, text: 'SAME £50 A YEAR', x: 452, y: 340, size: 12 },
  { s: 4, path: 'M60 470C240 455 360 390 440 200', w: 3.5, meaning: true },
  { s: 4, text: 'COMPOUND', x: 452, y: 186, size: 16, meaning: true }, { s: 4, text: 'INTEREST ON INTEREST', x: 452, y: 208, size: 12, meaning: true },
  { s: 5, math: 'A = P', x: 80, y: 590, size: 44 }, { s: 5, math: '(1 + r)ⁿ', x: 196, y: 590, size: 44, meaning: true },
  { s: 5, path: 'M200 662q0 10 10 10h48q10 0 12 10q2-10 12-10h48q10 0 10-10', w: 2.5, meaning: true },
  { s: 5, text: 'GROWS EVERY YEAR', x: 206, y: 690, size: 12, meaning: true },
  { s: 6, path: 'M486 210V320M480 218l6-8 6 8M480 312l6 8 6-8', w: 2.5 },
  { s: 6, text: '£129 MORE', x: 498, y: 256, size: 14 },
  { s: 6, text: 'AFTER 10 YEARS: £1,629, NOT £1,500', x: 80, y: 730, size: 18 }
];
const PEN_AT = { 2: [470, 520], 3: [440, 330], 4: [440, 200], 5: [330, 672], 6: [486, 320] };
const STEPS = [
  ['You ask', 'You: “Explain this graph.”', 'Hold ⌃ ⌥ and circle the chart. The circle traces in cursor blue while you hold.', 'listening'],
  ['The board opens', 'Dottie: “Sure, let’s draw it.”', 'Board slides in from the right in 0.25 s. Axes draw at about 330 px/s; labels wipe in left to right.', 'thinking'],
  ['Simple interest', '“If you only earned interest on your £1,000, you’d get the same £50 every year. That’s a straight line.”', 'New strokes draw in the accent, then fade to grey as soon as the next item starts.', 'closed'],
  ['Compound interest', '“But you also earn interest on the interest, so each year adds a bit more and the line bends up.”', 'The curve and its label share coral: from here on coral means “compound” everywhere on the board.', 'closed'],
  ['The formula', '“That bend comes from this part: one plus the rate, multiplied in once a year.”', 'The equation grows one piece every 1.5 to 3 s, in time with her voice. A red mark circles £1,629 on your chart.', 'closed'],
  ['The takeaway', '“After ten years that’s £1,629 instead of £1,500. Want me to save this to your notes?”', 'Earlier steps fade to 45%, never erased. Save to notes is highlighted.', 'closed']
];

async function loadFirst(cands) {
  for (const f of cands) { try { await figma.loadFontAsync(f); return f; } catch (e) { /* try the next one */ } }
  throw new Error('None of these fonts loaded: ' + cands.map(f => f.family).join(', '));
}

async function buildDrawings() {
  const ctx = await homeContext();
  // Rounded all-caps lettering and a handwritten face for maths (both open-licence Google fonts in Figma).
  ctx.letter = await loadFirst([{ family: 'Nunito', style: 'ExtraBold' }, { family: 'Nunito', style: 'Bold' }, { family: 'Inter', style: 'Bold' }]);
  ctx.hand = await loadFirst([{ family: 'Caveat', style: 'Bold' }, { family: 'Caveat', style: 'Regular' }, { family: 'Inter', style: 'Medium' }]);
  const comps = pageNamed('Components');
  ctx.notchSet = comps.findOne(n => n.type === 'COMPONENT_SET' && n.name === 'Notch island');
  const section = await freshSection('Screens', 'Drawings · worked example');
  const frames = [];
  for (let i = 0; i < STEPS.length; i++) frames.push(await drawingStep(ctx, i + 1));
  layoutInSection(section, frames, 3);
  const notes = await freshSection('Screens', 'Notes board');
  layoutInSection(notes, [await notesBoard(ctx, 'light'), await notesBoard(ctx, 'dark')], 2);
  return 'Drawing example (6 steps) and notes board (white, dark) built';
}

function svgNode(w, h, inner, name) {
  const n = figma.createNodeFromSvg('<svg width="' + w + '" height="' + h + '" viewBox="0 0 ' + w + ' ' + h + '" fill="none">' + inner + '</svg>');
  n.name = name; n.fills = []; return n;
}
function letters(ctx, s, size, hex, hand) {
  const t = figma.createText(); t.fontName = hand ? ctx.hand : ctx.letter; t.fontSize = size; t.characters = s;
  if (!hand) { t.textCase = 'UPPER'; t.letterSpacing = { unit: 'PERCENT', value: 6 }; }
  t.fills = [solid(hex)]; t.textAutoResize = 'WIDTH_AND_HEIGHT'; return t;
}
function blueCursor() {
  return svgNode(20, 24, '<path d="M2 2v18l5-5 4 8 3-1.5-4-8h7z" fill="' + INK.cursor + '" stroke="#FFFFFF" stroke-width="1.5" stroke-linejoin="round"/>', 'Dottie cursor');
}

async function drawingStep(ctx, step) {
  const K = kitFor(ctx, 'light');
  const [title, voice, motion, notchState] = STEPS[step - 1];
  const wrap = figma.createFrame(); wrap.name = step + ' · ' + title; wrap.fills = []; wrap.clipsContent = false; wrap.resize(1512, 1100);
  const scr = figma.createFrame(); scr.name = 'Screen'; scr.resize(1512, 982); scr.cornerRadius = 10; scr.clipsContent = true;
  scr.fills = [solid('#7D8AA6')]; wrap.appendChild(scr);
  const bar = figma.createFrame(); bar.name = 'Menu bar'; bar.resize(1512, 32); bar.fills = [solid('#1C1C1E')]; bar.opacity = 0.9; scr.appendChild(bar);

  // The user's chart on the left (a light app window).
  const app = figma.createFrame(); app.name = 'App window: Savings plan'; app.resize(720, 520); app.cornerRadius = 12;
  app.fills = [solid('#FFFFFF')]; app.strokes = [solid('#D8D8DE')]; scr.appendChild(app); app.x = 48; app.y = 120;
  if (ctx.effect) await app.setEffectStyleIdAsync(ctx.effect.id);
  ['#FF5F57', '#FEBC2E', '#28C840'].forEach((hex, i) => { const l = figma.createEllipse(); l.resize(12, 12); l.fills = [solid(hex)]; app.appendChild(l); l.x = 18 + i * 20; l.y = 16; });
  const at = await K.txt('Savings plan', 'bodyE', solid('#1D1D1F')); app.appendChild(at); at.x = (720 - at.width) / 2; at.y = 14;
  const ct = await K.txt('£1,000 at 5% a year', 'head', solid('#1D1D1F')); app.appendChild(ct); ct.x = 40; ct.y = 60;
  const chart = svgNode(640, 360,
    '<path d="M40 320H620M40 40V320" stroke="#C7C7CC" stroke-width="1.5"/>' +
    [100, 180, 260].map(y => '<path d="M40 ' + y + 'H620" stroke="#EDEDF0" stroke-width="1"/>').join('') +
    '<path d="M40 300C220 290 420 240 600 90" stroke="#0066CC" stroke-width="3" stroke-linecap="round"/><circle cx="600" cy="90" r="5" fill="#0066CC"/>', 'Chart');
  app.appendChild(chart); chart.x = 40; chart.y = 100;
  for (const [s, x, y] of [['£1,000', 30, 392], ['£1,629', 600, 160], ['Year 0', 70, 430], ['Year 10', 610, 430]]) {
    const t = await K.txt(s, 'cap', solid('#6E6E73')); app.appendChild(t); t.x = x; t.y = y;
  }
  if (step === 1) {
    const circle = svgNode(820, 520, '<path d="M60 250C50 120 220 40 420 42C640 44 780 120 770 260C760 400 600 480 400 476C200 472 70 390 62 262" stroke="' + INK.cursor + '" stroke-width="4" stroke-linecap="round"/>', 'Your circle');
    scr.appendChild(circle); circle.x = 0; circle.y = 140;
  }
  if (step >= 5) {
    const mark = svgNode(120, 60, '<path d="M14 32C10 14 50 8 80 10C108 12 116 30 104 44C90 56 40 56 22 46" stroke="' + INK.mark + '" stroke-width="3" stroke-linecap="round"/>', 'Red mark on £1,629');
    if (step === 6) mark.opacity = 0.45;
    scr.appendChild(mark); mark.x = 48 + 580; mark.y = 120 + 146;
  }

  // The notch, using the real component when it is there.
  let notch = null;
  if (ctx.notchSet) {
    const key = { listening: 'listening', thinking: 'thinking', closed: 'closed' }[notchState];
    const v = ctx.notchSet.children.find(c => c.name.toLowerCase().includes(key) && !c.name.toLowerCase().includes('unread'));
    if (v) notch = v.createInstance();
  }
  if (!notch) { notch = figma.createFrame(); notch.name = 'Notch'; notch.resize(204, 33); notch.cornerRadius = 16; notch.fills = [solid('#000000')]; }
  scr.appendChild(notch); notch.x = (1512 - notch.width) / 2; notch.y = 0;

  // The board beside the chart.
  if (step >= 2) {
    const board = figma.createFrame(); board.name = 'Board'; board.resize(660, 860); board.cornerRadius = 14; board.clipsContent = true;
    board.fills = [solid('#FFFFFF')]; board.strokes = [solid('#E0E0E5')]; scr.appendChild(board); board.x = 812; board.y = 72;
    if (ctx.effect) await board.setEffectStyleIdAsync(ctx.effect.id);
    const bt = await K.txt('Compound interest', 'bodyE', solid('#1D1D1F')); board.appendChild(bt); bt.x = 20; bt.y = 16;
    const close = K.iconButton('close', 'Close'); board.appendChild(close); close.x = 660 - 12 - 28; close.y = 10;
    const save = await K.button('Save to notes', step === 6 ? 'primary' : 'secondary', 'notes'); board.appendChild(save); save.x = close.x - 8 - save.width; save.y = 10;
    const rule = figma.createRectangle(); rule.resize(660, 1); rule.fills = [solid('#EDEDF0')]; board.appendChild(rule); rule.y = 48;
    const canvas = figma.createFrame(); canvas.name = 'Drawing'; canvas.resize(620, 790); canvas.fills = []; board.appendChild(canvas); canvas.x = 20; canvas.y = 60;
    for (const el of BOARD) {
      if (el.s > step) continue;
      const hex = el.meaning ? INK.meaning : el.s === step ? INK.fresh : INK.old;
      let n;
      if (el.path) n = svgNode(620, 790, '<path d="' + el.path + '" stroke="' + hex + '" stroke-width="' + el.w + '" stroke-linecap="round" stroke-linejoin="round"/>', 'Stroke · step ' + el.s);
      else if (el.math) { n = letters(ctx, el.math, el.size, hex, true); n.x = el.x; n.y = el.y; n.name = 'Maths · step ' + el.s; }
      else { n = letters(ctx, el.text, el.size, hex, false); n.x = el.x; n.y = el.y; n.name = 'Label · step ' + el.s; }
      canvas.appendChild(n); if (el.path) { n.x = 0; n.y = 0; } else { n.x = el.x; n.y = el.y; }
      if (step === 6 && el.s < 6) n.opacity = 0.45;
    }
    const cur = blueCursor(); canvas.appendChild(cur); cur.x = PEN_AT[step][0] - 2; cur.y = PEN_AT[step][1] - 2;
  }

  // Notes under the frame: what she says and how it moves.
  const notes = K.box('VERTICAL', 'Step notes', { itemSpacing: 6 }); wrap.appendChild(notes); notes.x = 0; notes.y = 1006;
  notes.appendChild(await K.txt(voice, 'body', solid('#1D1D1F'), 1100));
  notes.appendChild(await K.txt(motion, 'body', solid('#6E6E73'), 1100));
  return wrap;
}
