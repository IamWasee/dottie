// Foundations specimen sheet on the Foundations page: colours, Dot palette, type, space, radii, shadow.
async function buildFoundations() {
  const page = pageNamed('Foundations');
  await figma.setCurrentPageAsync(page);
  for (const s of ['Regular', 'Medium', 'Semi Bold', 'Bold']) await figma.loadFontAsync({ family: 'Inter', style: s });
  const old = page.children.find(n => n.type === 'SECTION' && n.name === 'Foundations sheet');
  if (old) old.remove();

  const vars = await figma.variables.getLocalVariablesAsync();
  const inColl = id => vars.filter(v => v.variableCollectionId === id);
  const byName = (id, name) => vars.find(v => v.variableCollectionId === id && v.name === name);
  const bound = v => figma.variables.setBoundVariableForPaint({ type: 'SOLID', color: { r: 0, g: 0, b: 0 } }, 'color', v);
  const valueOf = v => v.valuesByMode[Object.keys(v.valuesByMode)[0]];
  const hex = c => '#' + [c.r, c.g, c.b].map(x => Math.round(x * 255).toString(16).padStart(2, '0')).join('').toUpperCase() + (c.a !== undefined && c.a < 1 ? ' · ' + Math.round(c.a * 100) + '%' : '');
  async function txt(s, style, fillPaint) {
    const t = figma.createText(); await t.setTextStyleIdAsync(TS[style]); t.characters = s;
    t.fills = [fillPaint]; t.textAutoResize = 'WIDTH_AND_HEIGHT'; return t;
  }
  const lightText = n => bound(byName(LIGHT, 'color/' + n));
  const darkText = n => bound(byName(DARK, 'color/' + n));

  // A titled panel; dark panels use the dark collection for their own text.
  async function panel(title, isDark, width) {
    const p = AL('VERTICAL', { name: title, itemSpacing: 20, paddingTop: 28, paddingBottom: 28, paddingLeft: 28, paddingRight: 28 });
    p.resize(width, 100); p.primaryAxisSizingMode = 'AUTO'; p.counterAxisSizingMode = 'FIXED';
    p.cornerRadius = 16;
    p.fills = [bound(byName(isDark ? DARK : LIGHT, 'color/background'))];
    p.strokes = [bound(byName(isDark ? DARK : LIGHT, 'color/borderSubtle'))];
    p.appendChild(await txt(title, 'head', isDark ? darkText('textPrimary') : lightText('textPrimary')));
    return p;
  }
  async function swatchGrid(p, list, isDark, cols) {
    const grid = AL('HORIZONTAL', { name: 'Swatches', itemSpacing: 16, counterAxisSpacing: 20 });
    grid.layoutWrap = 'WRAP'; p.appendChild(grid); grid.layoutSizingHorizontal = 'FILL';
    const tp = isDark ? darkText : lightText;
    for (const v of list) {
      const cell = AL('VERTICAL', { name: v.name, itemSpacing: 6 });
      const sw = figma.createRectangle(); sw.resize(cols, 48); sw.cornerRadius = 10; sw.fills = [bound(v)];
      sw.strokes = [bound(byName(isDark ? DARK : LIGHT, 'color/borderSubtle'))];
      cell.appendChild(sw);
      cell.appendChild(await txt(v.name.split('/').pop(), 'capE', tp('textPrimary')));
      cell.appendChild(await txt(hex(valueOf(v)), 'cap', tp('textTertiary')));
      grid.appendChild(cell);
    }
  }

  const section = figma.createSection(); section.name = 'Foundations sheet'; section.x = 100; section.y = 100;
  const col = AL('VERTICAL', { name: 'Sheet', itemSpacing: 40, paddingTop: 48, paddingLeft: 48, paddingRight: 48, paddingBottom: 48 });
  section.appendChild(col);

  const pageTitle = await txt('Dottie foundations', 't1', lightText('textPrimary'));
  col.appendChild(pageTitle);
  col.appendChild(await txt('Live specimen: every swatch and sample is bound to the file’s variables and styles, so it updates when they change. Text uses Inter in Figma; the app ships SF Pro.', 'body', lightText('textSecondary')));

  // App colours, light + dark side by side
  const appRow = AL('HORIZONTAL', { name: 'App colours', itemSpacing: 32 }); col.appendChild(appRow);
  const lp = await panel('App colours · Light', false, 760); appRow.appendChild(lp);
  await swatchGrid(lp, inColl(LIGHT), false, 104);
  const dp = await panel('App colours · Dark', true, 760); appRow.appendChild(dp);
  await swatchGrid(dp, inColl(DARK), true, 104);

  // Floating surfaces (always dark)
  const fp = await panel('Floating surfaces (always dark)', true, 1552); col.appendChild(fp);
  await swatchGrid(fp, inColl(FLOAT), true, 104);

  // Dot palette 10 families x 5 tones on the tile colour
  const dotp = await panel('Dot colours — 10 families × 5 tones, on the #1E1E1E tile', true, 1552); col.appendChild(dotp);
  const fams = ['coral', 'amber', 'lemon', 'lime', 'mint', 'teal', 'sky', 'indigo', 'violet', 'pink'];
  const famRow = AL('HORIZONTAL', { name: 'Families', itemSpacing: 16 }); dotp.appendChild(famRow);
  const tileVar = byName(FLOAT, 'float/tile');
  for (const f of fams) {
    const fc = AL('VERTICAL', { name: f, itemSpacing: 6 });
    fc.appendChild(await txt(f[0].toUpperCase() + f.slice(1), 'capE', darkText('textPrimary')));
    const strip = AL('VERTICAL', { name: 'Tones', itemSpacing: 4, paddingTop: 8, paddingBottom: 8, paddingLeft: 8, paddingRight: 8 });
    strip.cornerRadius = 12; strip.fills = [bound(tileVar)];
    for (let i = 1; i <= 5; i++) {
      const v = byName(DOT, 'dot/' + f + '/' + i); if (!v) continue;
      const r = AL('HORIZONTAL', { name: String(i), itemSpacing: 8 }); r.counterAxisAlignItems = 'CENTER';
      const s = figma.createRectangle(); s.resize(28, 28); s.cornerRadius = 8; s.fills = [bound(v)]; r.appendChild(s);
      r.appendChild(await txt(i + ' ' + hex(valueOf(v)).slice(1), 'cap', darkText('textSecondary')));
      strip.appendChild(r);
    }
    fc.appendChild(strip); famRow.appendChild(fc);
  }

  // Type ramp
  const tp = await panel('Type (Inter stand-in for SF Pro)', false, 1552); col.appendChild(tp);
  const styles = await figma.getLocalTextStylesAsync();
  for (const s of styles) {
    const r = AL('HORIZONTAL', { name: s.name, itemSpacing: 24 }); r.counterAxisAlignItems = 'CENTER';
    const label = await txt(s.name + ' · ' + s.fontSize + '/' + s.lineHeight.value + ' · ' + s.fontName.style, 'cap', lightText('textTertiary'));
    label.textAutoResize = 'HEIGHT'; label.resize(220, label.height);
    r.appendChild(label);
    const sample = figma.createText(); await sample.setTextStyleIdAsync(s.id);
    sample.characters = 'Dottie filed 11 of 14 invoices'; sample.fills = [lightText('textPrimary')]; sample.textAutoResize = 'WIDTH_AND_HEIGHT';
    r.appendChild(sample); tp.appendChild(r);
  }

  // Space, radii, shadow
  const sr = AL('HORIZONTAL', { name: 'Space, radii, shadow', itemSpacing: 32 }); col.appendChild(sr);
  const spp = await panel('Space (8 pt grid)', false, 496); sr.appendChild(spp);
  for (const v of inColl(SPACE).filter(v => v.name.startsWith('space/'))) {
    const r = AL('HORIZONTAL', { name: v.name, itemSpacing: 12 }); r.counterAxisAlignItems = 'CENTER';
    const l = await txt(v.name.split('/')[1] + ' · ' + valueOf(v), 'cap', lightText('textSecondary')); l.textAutoResize = 'HEIGHT'; l.resize(72, l.height); r.appendChild(l);
    const bar = figma.createRectangle(); bar.resize(valueOf(v) * 4, 12); bar.cornerRadius = 3; bar.fills = [lightText('accent')];
    r.appendChild(bar); spp.appendChild(r);
  }
  const rp = await panel('Corner radii', false, 496); sr.appendChild(rp);
  const rrow = AL('HORIZONTAL', { name: 'Radii', itemSpacing: 16 }); rp.appendChild(rrow);
  for (const v of inColl(SPACE).filter(v => v.name.startsWith('radius/') && valueOf(v) < 100)) {
    const c = AL('VERTICAL', { name: v.name, itemSpacing: 6 }); c.counterAxisAlignItems = 'CENTER';
    const b = figma.createRectangle(); b.resize(56, 56); b.fills = [lightText('surface2')]; b.strokes = [bound(byName(LIGHT, 'color/borderStrong'))];
    b.setBoundVariable('topLeftRadius', v); b.setBoundVariable('topRightRadius', v); b.setBoundVariable('bottomLeftRadius', v); b.setBoundVariable('bottomRightRadius', v);
    c.appendChild(b); c.appendChild(await txt(v.name.split('/')[1] + ' ' + valueOf(v), 'cap', lightText('textSecondary'))); rrow.appendChild(c);
  }
  const shp = await panel('Floating surface shadow', false, 496); sr.appendChild(shp);
  const eff = (await figma.getLocalEffectStylesAsync()).find(s => s.name === 'Floating surface');
  const demo = figma.createFrame(); demo.name = 'Shadow demo'; demo.resize(200, 96); demo.cornerRadius = 12;
  demo.fills = [bound(byName(FLOAT, 'float/panel'))];
  if (eff) await demo.setEffectStyleIdAsync(eff.id);
  shp.appendChild(demo);
  shp.appendChild(await txt('0 8 24 / 28% + 0 1 3 / 18%. Floating surfaces only; Home stays flat.', 'cap', lightText('textSecondary')));

  section.resizeWithoutConstraints(col.width, col.height);
  figma.viewport.scrollAndZoomIntoView([section]);
  return 'Foundations sheet built';
}
