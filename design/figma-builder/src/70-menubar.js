// Menu bar panel (brief §3): the small dark panel under Dottie's menu bar icon. A component set
// with four states, plus one frame showing it open under a menu bar. Lands in "Menu bar panel"
// on the Components page.

async function buildMenuBar() {
  const ctx = await homeContext();
  const section = await freshSection('Components', 'Menu bar panel');
  const K = kitFor(ctx, 'float');
  const { F, T, box, txt, icon } = K;

  async function row(name, iconName, label, right) {
    const r = K.fixed(box('HORIZONTAL', 'Row/' + name, { itemSpacing: 10, paddingLeft: 8, paddingRight: 8 }), 256, 30);
    r.counterAxisAlignItems = 'CENTER'; r.cornerRadius = 6;
    if (iconName) r.appendChild(icon(iconName, 16, T.secondary));
    const l = await txt(label, 'body', T.primary); r.appendChild(l); l.layoutGrow = 1;
    if (right) r.appendChild(await right());
    return r;
  }
  function keycap(k) {
    const c = box('HORIZONTAL', 'Key/' + k, { paddingLeft: 5, paddingRight: 5, paddingTop: 1, paddingBottom: 1 });
    c.cornerRadius = 4; c.fills = [F('raised')]; c.strokes = [F('hairline')];
    return txt(k, 'capE', T.secondary).then(t => { c.appendChild(t); return c; });
  }

  async function panel(state) {
    const c = figma.createComponent(); c.name = 'State=' + state;
    c.layoutMode = 'VERTICAL'; c.primaryAxisSizingMode = 'AUTO'; c.counterAxisSizingMode = 'FIXED'; c.resize(272, 100);
    c.primaryAxisSizingMode = 'AUTO';
    c.paddingTop = 12; c.paddingBottom = 8; c.paddingLeft = 8; c.paddingRight = 8; c.itemSpacing = 2;
    c.cornerRadius = 12; c.fills = [F('panel')]; c.strokes = [F('hairline')];
    if (ctx.effect) await c.setEffectStyleIdAsync(ctx.effect.id);

    // Who and how she is
    const head = box('HORIZONTAL', 'Header', { itemSpacing: 10, paddingLeft: 8, paddingRight: 8, paddingBottom: 8 });
    head.counterAxisAlignItems = 'CENTER'; c.appendChild(head); head.layoutSizingHorizontal = 'FILL';
    head.appendChild(K.eyes(32, 9));
    const hc = box('VERTICAL', 'Name', { itemSpacing: 2 }); head.appendChild(hc); hc.layoutGrow = 1;
    hc.appendChild(await txt('Dottie', 'bodyE', T.primary));
    const st = box('HORIZONTAL', 'Status', { itemSpacing: 5 }); st.counterAxisAlignItems = 'CENTER'; hc.appendChild(st);
    const s = { Ready: ['done', 'Ready'], Listening: ['working', 'Listening…'], Offline: ['idle', 'Offline'], 'Permission missing': ['needs', 'Ready, with one thing off'] }[state];
    st.appendChild(K.statusDot(s[0], 6)); st.appendChild(await txt(s[1], 'cap', T.secondary));
    if (state === 'Listening') {
      const wave = box('HORIZONTAL', 'Waveform', { itemSpacing: 2 }); wave.counterAxisAlignItems = 'CENTER'; head.appendChild(wave);
      for (const h of [5, 10, 14, 8, 12, 6]) { const r = figma.createRectangle(); r.resize(2, h); r.cornerRadius = 1; r.fills = [F('progress')]; wave.appendChild(r); }
    }

    // Talk hint
    const hint = box('HORIZONTAL', 'Talk hint', { itemSpacing: 4, paddingLeft: 8, paddingRight: 8, paddingBottom: 8 });
    hint.counterAxisAlignItems = 'CENTER'; c.appendChild(hint);
    hint.appendChild(await txt('Hold', 'cap', T.tertiary));
    hint.appendChild(await keycap('⌃')); hint.appendChild(await keycap('⌥'));
    hint.appendChild(await txt('to talk, or press ⌘ ⌥ Space to type', 'cap', T.tertiary));

    if (state === 'Offline') {
      const b = box('HORIZONTAL', 'Banner/Offline', { itemSpacing: 8, paddingLeft: 10, paddingRight: 10, paddingTop: 8, paddingBottom: 8 });
      b.cornerRadius = 8; b.fills = [F('raised')]; c.appendChild(b); b.layoutSizingHorizontal = 'FILL';
      b.appendChild(icon('wifiOff', 16, T.secondary));
      const t = await txt('Offline. I can still open apps and control music.', 'cap', T.secondary, 200); b.appendChild(t); t.layoutGrow = 1;
    }
    if (state === 'Permission missing') {
      const b = box('HORIZONTAL', 'Banner/Permission', { itemSpacing: 8, paddingLeft: 10, paddingRight: 10, paddingTop: 8, paddingBottom: 8 });
      b.counterAxisAlignItems = 'CENTER'; b.cornerRadius = 8; b.fills = [F('needsYouTint')]; b.strokes = [F('needsYouLine')];
      c.appendChild(b); b.layoutSizingHorizontal = 'FILL';
      b.appendChild(icon('alert', 16, F('needsYou')));
      const tc = box('VERTICAL', 'Text', { itemSpacing: 1 }); b.appendChild(tc); tc.layoutGrow = 1;
      tc.appendChild(await txt('Screen Recording is off', 'capE', T.primary));
      tc.appendChild(await txt('I can’t see your screen to help with it.', 'cap', T.secondary));
      b.appendChild(await K.button('Fix', 'plain'));
    }

    const r1 = K.rule(256, 1); c.appendChild(r1); r1.layoutSizingHorizontal = 'FILL';
    c.appendChild(await row('Voice', 'speaker', 'Voice', async () => K.toggle(state !== 'Offline', F('progress'))));
    const picker = await row('Voice picker', null, 'Jarvis', async () => icon('chevron', 12, T.tertiary));
    picker.paddingLeft = 34; c.appendChild(picker);
    c.appendChild(await row('Dots', 'dots', '3 Dots working', async () => {
      const g = box('HORIZONTAL', 'Dots', { itemSpacing: -4 });
      for (const [sh, fam] of [[1, 'coral'], [4, 'sky'], [9, 'mint']]) { const l = K.dotLogo(18, sh, fam); l.strokes = [F('panel')]; l.strokeWeight = 1.5; g.appendChild(l); }
      return g;
    }));
    const r2 = K.rule(256, 1); c.appendChild(r2); r2.layoutSizingHorizontal = 'FILL';
    const open = await row('Open Home', 'home', 'Open Home', async () => txt('⌘ ⌥ H', 'cap', T.tertiary));
    if (state === 'Ready') { open.fills = [F('raised')]; open.name = 'Row/Open Home (hover)'; }
    c.appendChild(open);
    c.appendChild(await row('Quit', 'power', 'Quit Dottie', async () => txt('⌘ Q', 'cap', T.tertiary)));
    return c;
  }

  const comps = [];
  for (const st of ['Ready', 'Listening', 'Offline', 'Permission missing']) comps.push(await panel(st));
  const set = figma.combineAsVariants(comps, section); set.name = 'Menu bar panel';
  set.description = 'Opens under Dottie’s menu bar icon. Never takes focus; closes on an outside click. Always dark. The Ready state shows the hover on Open Home.';
  set.layoutMode = 'HORIZONTAL'; set.itemSpacing = 40; set.counterAxisAlignItems = 'MIN';
  set.paddingTop = 32; set.paddingBottom = 32; set.paddingLeft = 32; set.paddingRight = 32;
  set.primaryAxisSizingMode = 'AUTO'; set.counterAxisSizingMode = 'AUTO';
  set.fills = [solid('#7F879E')]; set.cornerRadius = 16;

  // In context: a strip of menu bar with the icon, and the panel open under it.
  const scene = figma.createFrame(); scene.name = 'Menu bar panel · in context'; scene.resize(720, 520); scene.clipsContent = true;
  scene.fills = [solid('#6E7A96')]; scene.cornerRadius = 12;
  const bar = figma.createFrame(); bar.name = 'Menu bar'; bar.resize(720, 28); bar.fills = [solid('#1C1C1E')]; bar.opacity = 0.92; scene.appendChild(bar);
  const sel = figma.createRectangle(); sel.name = 'Icon highlight'; sel.resize(30, 22); sel.cornerRadius = 5; sel.fills = [solid('#FFFFFF')]; sel.opacity = 0.18;
  bar.appendChild(sel); sel.x = 514; sel.y = 3;
  const mb = icon('menubar', 18, solid('#FFFFFF')); mb.name = 'Menu bar icon (template, 18 pt)'; bar.appendChild(mb); mb.x = 520; mb.y = 5;
  for (const x of [566, 594, 622, 660]) {
    const r = figma.createRectangle(); r.name = 'System item'; r.resize(16, 12); r.cornerRadius = 3; r.fills = [solid('#FFFFFF')]; r.opacity = 0.7; bar.appendChild(r); r.x = x; r.y = 8;
  }
  const inst = comps[0].createInstance(); scene.appendChild(inst); inst.x = 529 - 136; inst.y = 34;

  section.appendChild(scene);
  set.x = 80; set.y = 100; scene.x = 80; scene.y = set.y + set.height + 120;
  section.resizeWithoutConstraints(Math.max(set.width, scene.width) + 160, scene.y + scene.height + 80);
  figma.viewport.scrollAndZoomIntoView([section]);
  return 'Menu bar panel built: 4 states + in context';
}
