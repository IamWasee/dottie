// Skills marketplace tabs and states beyond Discover (brief §6): Installed, Made by me,
// and the card states offline, install failed and Premium-locked.

async function skillsTab(K, col, variant, skillIcon, PW) {
  const { C, T, box, txt, icon } = K;
  const add = n => { col.appendChild(n); n.layoutSizingHorizontal = 'FILL'; return n; };
  async function listRow(name, sub, ic, fam, right) {
    const r = add(box('HORIZONTAL', 'Skill row/' + name, { itemSpacing: 12, paddingLeft: 12, paddingRight: 12, paddingTop: 10, paddingBottom: 10 }));
    r.counterAxisAlignItems = 'CENTER'; r.cornerRadius = 10; r.strokes = [C('borderSubtle')];
    r.appendChild(skillIcon(ic, fam, 36));
    const tc = box('VERTICAL', 'Text', { itemSpacing: 2 }); r.appendChild(tc); tc.layoutGrow = 1;
    tc.appendChild(await txt(name, 'bodyE', T.primary)); tc.appendChild(await txt(sub, 'cap', T.tertiary));
    for (const n of await right()) r.appendChild(n);
    return r;
  }

  if (variant === 'installed') {
    col.appendChild(await txt('5 added · 1 update available', 'cap', T.tertiary));
    const DOTS = [[1, 'coral'], [4, 'sky'], [13, 'violet'], [9, 'mint']];
    for (const [name, maker, ic, fam, has, update] of [['File expenses in Xero', 'by Dottie', 'receipt', 'teal', [1, 0, 0, 0], true],
      ['Clean up Downloads', 'by Dottie', 'folder', 'mint', [0, 0, 0, 1], false], ['Add a patient in OpenEMR', 'by you · learned by watching', 'person', 'coral', [0, 0, 0, 0], false],
      ['Weekly research digest', 'by Dottie', 'book', 'amber', [0, 0, 1, 0], false], ['GitHub', 'community · Connector', 'code', 'indigo', [0, 1, 0, 0], false]]) {
      await listRow(name, maker, ic, fam, async () => {
        const out = [];
        const dots = box('HORIZONTAL', 'Dots with it', { itemSpacing: 4 });
        DOTS.forEach(([sh, f], i) => { const d = K.dotLogo(22, sh, f); if (!has[i]) d.opacity = 0.25; dots.appendChild(d); });
        out.push(dots);
        if (update) out.push(await K.button('Update', 'secondary', 'download'));
        const on = box('HORIZONTAL', 'On for Dottie', { itemSpacing: 6 }); on.counterAxisAlignItems = 'CENTER';
        on.appendChild(await txt('Dottie', 'cap', T.tertiary)); on.appendChild(K.toggle(true)); out.push(on);
        out.push(K.iconButton('more', 'More: Remove'));
        return out;
      });
    }
    col.appendChild(await txt('Click a Dot’s logo to give it the skill or take it away.', 'cap', T.tertiary));
  } else if (variant === 'mine') {
    const b = box('HORIZONTAL', 'Buttons', { itemSpacing: 8 }); col.appendChild(b);
    b.appendChild(await K.button('New skill', 'primary', 'plus')); b.appendChild(await K.button('Let Dottie write one', 'secondary', 'sparkle'));
    b.appendChild(await K.button('Add a skill folder', 'plain', 'folder'));
    col.appendChild(await txt('Learned by watching', 'head', T.primary));
    for (const [n, sub] of [['Add a patient in OpenEMR', 'Learned 3 Dec from 6 minutes of watching · used 14 times'], ['Export a report in OpenEMR', 'Learned 3 Dec · used twice']])
      await listRow(n, sub, 'person', 'coral', async () => [await K.button('Edit', 'plain'), K.iconButton('more', 'More')]);
    col.appendChild(await txt('Made by you', 'head', T.primary));
    await listRow('Weekly team update', 'Steps in plain words · edited 1 Dec', 'deck', 'violet', async () => {
      const share = await K.button('Share', 'plain'); share.opacity = 0.4; share.name = 'Button/Share (later)';
      return [await K.button('Edit', 'plain'), share, K.iconButton('more', 'More')];
    });
  }
}

async function skillCardState(K, card, state) {
  const { C, T, box, txt, icon } = K;
  const foot = card.findOne(n => n.name === 'Footer');
  for (const c of foot.children.slice()) c.remove();
  if (state === 'failed') {
    card.name += ' (install failed)'; card.strokes = [C('destructive')];
    const m = box('HORIZONTAL', 'Error', { itemSpacing: 6 }); m.counterAxisAlignItems = 'CENTER';
    m.appendChild(icon('alert', 13, C('destructiveText'))); m.appendChild(await txt('Couldn’t install', 'cap', C('destructiveText')));
    foot.appendChild(m); foot.appendChild(await K.button('Retry', 'secondary', 'repeat'));
  } else if (state === 'locked') {
    card.name += ' (Premium-locked)';
    foot.appendChild(await K.badge('Premium', 'premium')); foot.appendChild(await K.button('Upgrade', 'plain', 'lock'));
  }
}
