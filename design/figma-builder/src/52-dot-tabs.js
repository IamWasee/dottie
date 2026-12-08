// Dot page tabs beyond Activity (brief §4 Dots): Chat, Files, Routines, Settings.
// Called by dotsWindow with the page column; W is the column's inner width.

const DOT_TABS = ['chat', 'files', 'routines', 'settings'];

async function dotTab(K, col, tab, W) {
  const { C, T, box, txt, icon } = K;
  const add = n => { col.appendChild(n); n.layoutSizingHorizontal = 'FILL'; return n; };

  if (tab === 'chat') {
    async function bubble(who, text, tools) {
      const row = add(box('HORIZONTAL', 'Message/' + who, { itemSpacing: 8 }));
      if (who === 'You') { const sp = box('HORIZONTAL', 'Spacer'); row.appendChild(sp); sp.layoutGrow = 1; }
      else row.appendChild(K.dotLogo(24, 1, 'coral'));
      const b = box('VERTICAL', 'Bubble', { itemSpacing: 6, paddingLeft: 12, paddingRight: 12, paddingTop: 8, paddingBottom: 8 });
      b.cornerRadius = 12; b.fills = [who === 'You' ? C('accent') : C('surface2')]; row.appendChild(b);
      b.appendChild(await txt(text, 'body', who === 'You' ? solid('#FFFFFF') : T.primary, 340));
      for (const [ic, line] of tools || []) {
        const t = box('HORIZONTAL', 'Tool activity', { itemSpacing: 6 }); t.counterAxisAlignItems = 'CENTER'; b.appendChild(t);
        t.appendChild(icon(ic, 12, T.tertiary)); t.appendChild(await txt(line, 'cap', T.tertiary));
      }
    }
    await bubble('Kiki-03', 'Filed 11 of 14 invoices. Three have no matching payment, so I left them in Unmatched.csv.', [['file', 'Opened Xero · 2 s'], ['check', 'Matched 14 bank lines'], ['file', 'Wrote Unmatched.csv']]);
    await bubble('You', 'Skip Acme for now and do the rest.');
    await bubble('Kiki-03', 'OK. I’ll leave invoice 1042 for later and carry on with the summary.', [['working', 'Writing summary.md']]);
    const comp = add(K.fixed(box('HORIZONTAL', 'Composer', { itemSpacing: 8, paddingLeft: 12, paddingRight: 6 }), W, 40));
    comp.counterAxisAlignItems = 'CENTER'; comp.cornerRadius = 10; comp.fills = [C('surface1')]; comp.strokes = [C('borderSubtle')];
    const ph = await txt('Message Kiki-03…', 'body', T.tertiary); comp.appendChild(ph); ph.layoutGrow = 1;
    comp.appendChild(K.iconButton('send', 'Send', C('accentText')));
  } else if (tab === 'files') {
    col.appendChild(await txt('What Kiki-03 made · newest first', 'cap', T.tertiary));
    const grid = add(box('HORIZONTAL', 'Files', { itemSpacing: 14, counterAxisSpacing: 14 })); grid.layoutWrap = 'WRAP';
    const w = Math.floor((W - 28) / 3);
    for (const [name, meta, kind] of [['Unmatched.csv', 'Today 10:02 · 3 rows', 'sheet'], ['summary.md', 'Today 10:05 · draft', 'doc'], ['Invoice-1042.pdf', 'Today 9:58', 'pdf'],
      ['October summary.md', '2 Nov', 'doc'], ['October.csv', '2 Nov · 32 rows', 'sheet'], ['September summary.md', '3 Oct', 'doc']]) {
      const f = box('VERTICAL', 'File/' + name, { itemSpacing: 6 }); grid.appendChild(f);
      const th = figma.createFrame(); th.name = 'Quick Look thumbnail'; th.resize(w, Math.round(w * 0.66)); th.cornerRadius = 8; th.fills = [C('surface1')]; th.strokes = [C('borderSubtle')];
      for (let i = 0; i < 4; i++) { const l = figma.createRectangle(); l.resize(w - 40 - (i % 2) * 30, 5); l.cornerRadius = 2; l.fills = [kind === 'sheet' && i === 0 ? C('success') : C('surface3')]; th.appendChild(l); l.x = 20; l.y = 20 + i * 14; }
      f.appendChild(th); f.appendChild(await txt(name, 'bodyE', T.primary)); f.appendChild(await txt(meta, 'cap', T.tertiary));
    }
  } else if (tab === 'routines') {
    const head = add(box('HORIZONTAL', 'Header', { itemSpacing: 8 })); head.counterAxisAlignItems = 'CENTER';
    const ht = await txt('Jobs that repeat. Each run shows up in Activity.', 'body', T.secondary); head.appendChild(ht); ht.layoutGrow = 1;
    head.appendChild(await K.button('New routine', 'secondary', 'plus'));
    for (const [when, what, paused, next] of [['Every Friday at 9:00', 'File this week’s receipts from Mail', false, 'Next: Fri 6 Dec'],
      ['1st of each month', 'Chase invoices more than 14 days overdue', false, 'Next: 1 Jan'], ['Every hour', 'Check Xero for new bank lines', true, 'Paused since 2 Dec']]) {
      const r = add(box('HORIZONTAL', 'Routine/' + what + (paused ? ' (paused)' : ''), { itemSpacing: 12, paddingLeft: 14, paddingRight: 10, paddingTop: 12, paddingBottom: 12 }));
      r.counterAxisAlignItems = 'CENTER'; r.cornerRadius = 10; r.fills = [C('surface1')]; r.strokes = [C('borderSubtle')];
      r.appendChild(icon('repeat', 16, paused ? T.tertiary : C('accentText')));
      const tc = box('VERTICAL', 'Text', { itemSpacing: 2 }); r.appendChild(tc); tc.layoutGrow = 1;
      tc.appendChild(await txt(what, 'bodyE', paused ? T.secondary : T.primary));
      tc.appendChild(await txt(when + ' · ' + next, 'cap', T.tertiary));
      r.appendChild(await K.button(paused ? 'Resume' : 'Pause', 'plain', paused ? 'play' : 'pause'));
      r.appendChild(await K.button('Run now', 'plain'));
      r.appendChild(K.iconButton('trash', 'Delete'));
    }
  } else if (tab === 'settings') {
    async function field(label, control) {
      const r = add(box('HORIZONTAL', 'Setting/' + label, { itemSpacing: 12, paddingTop: 4, paddingBottom: 4 })); r.counterAxisAlignItems = 'CENTER';
      const l = await txt(label, 'body', T.primary, 170); r.appendChild(l);
      const c = await control(); r.appendChild(c); return r;
    }
    await field('Name', async () => {
      const f = K.fixed(box('HORIZONTAL', 'Text field', { paddingLeft: 10 }), 240, 28); f.counterAxisAlignItems = 'CENTER';
      f.cornerRadius = 6; f.fills = [C('background')]; f.strokes = [C('borderStrong')]; f.appendChild(await txt('Kiki-03', 'body', T.primary)); return f;
    });
    await field('Logo', async () => {
      const l = box('HORIZONTAL', 'Logo', { itemSpacing: 10 }); l.counterAxisAlignItems = 'CENTER';
      l.appendChild(K.dotLogo(40, 1, 'coral')); l.appendChild(await K.button('Change shape and colour', 'secondary')); return l;
    });
    await field('Allowed to use the computer', async () => K.segmented(['Ask', 'Always', 'Never'], 0));
    add(K.rule(W, 1));
    col.appendChild(await txt('Skills', 'bodyE', T.primary));
    for (const [s, on] of [['File expenses in Xero', true], ['Mail', true], ['Spreadsheets', true], ['Make a slide deck', false]]) {
      const r = add(box('HORIZONTAL', 'Skill toggle/' + s, { itemSpacing: 10 })); r.counterAxisAlignItems = 'CENTER';
      const n = await txt(s, 'body', T.primary); r.appendChild(n); n.layoutGrow = 1; r.appendChild(K.toggle(on));
    }
    add(K.rule(W, 1));
    col.appendChild(await txt('Folders it may read', 'bodyE', T.primary));
    for (const p of ['~/Documents/Invoices', '~/Downloads']) {
      const r = add(box('HORIZONTAL', 'Folder/' + p, { itemSpacing: 10 })); r.counterAxisAlignItems = 'CENTER';
      r.appendChild(icon('folder', 16, T.secondary));
      const n = await txt(p, 'body', T.primary); r.appendChild(n); n.layoutGrow = 1;
      r.appendChild(await K.button('Remove', 'plain'));
    }
    col.appendChild(await K.button('Add a folder', 'secondary', 'plus'));
    add(K.rule(W, 1));
    col.appendChild(await K.button('Delete Kiki-03', 'destructive', 'trash'));
  }
}
