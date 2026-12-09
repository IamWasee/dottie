// Links every screen on the Screens page into a clickable prototype: sidebar, gear, Settings groups,
// Dot and Skills tabs, flow sequences A to H. Run it after the screen commands; it only adds links
// between frames that exist, and reports how many it made.

async function linkPrototype() {
  const page = pageNamed('Screens');
  await page.loadAsync(); await figma.setCurrentPageAsync(page);
  const frames = page.findAll(n => n.type === 'FRAME' && n.parent && n.parent.type === 'SECTION');
  const byName = {}; for (const f of frames) byName[f.name] = f;
  let links = 0, skipped = 0, firstError = '';
  const go = async (node, dest, trigger) => {
    if (!node || !byName[dest] || node === byName[dest]) return;
    try {
      await node.setReactionsAsync([{ trigger: trigger || { type: 'ON_CLICK' },
        actions: [{ type: 'NODE', destinationId: byName[dest].id, navigation: 'NAVIGATE', transition: { type: 'DISSOLVE', easing: { type: 'EASE_OUT' }, duration: 0.2 }, preserveScrollPosition: false }] }]);
      links++;
    } catch (e) { skipped++; if (!firstError) firstError = e && e.message ? e.message : String(e); }
  };
  const find = (root, name) => root.findOne(n => n.name === name || n.name === name + ' (selected)');

  // Home sidebar and the gear.
  const PAGES = { Conversation: 'Conversation · Light', 'Apps she knows': 'Apps she knows · Light', 'Notes and drawings': 'Notes and drawings · Light',
    Connections: 'Connections · Light', Dots: 'Dots · Light', Skills: 'Skills · Light', More: 'Projects · Light' };
  for (const [, label] of MORE_PAGES) PAGES[label] = label + ' · Light';
  const homes = frames.filter(f => f.findOne(n => n.name && n.name.startsWith('Sidebar item/')));
  for (const f of homes) {
    for (const [label, dest] of Object.entries(PAGES)) await go(find(f, 'Sidebar item/' + label), dest);
    await go(find(f, 'Icon button/Settings'), 'Settings · General · Light');
  }
  // Settings groups.
  for (const f of frames.filter(f => f.name.startsWith('Settings · '))) {
    for (const [label] of SETTINGS_GROUPS) await go(find(f, 'Group/' + label), 'Settings · ' + label + ' · Light');
    await go(find(f, 'Group/Account'), 'Settings · Account · Light');
  }
  // Dot tabs, New Dot, Skills tabs and detail.
  const dotFrames = frames.filter(f => f.name.startsWith('Dots · ') || f.name.startsWith('Dot tab · '));
  for (const f of dotFrames) {
    await go(find(f, 'Segment/Activity'), 'Dots · Light');
    for (const t of ['Chat', 'Files', 'Routines', 'Settings']) await go(find(f, 'Segment/' + t), 'Dot tab · ' + t + ' · Light');
    await go(find(f, 'Button/New Dot'), 'New Dot sheet · Light');
  }
  await go(byName['New Dot sheet · Light'] && find(byName['New Dot sheet · Light'], 'Button/Create Dot'), 'Dots · Light');
  for (const f of frames.filter(f => f.name.startsWith('Skills'))) {
    await go(find(f, 'Segment/Discover'), 'Skills · Light');
    await go(find(f, 'Segment/Installed'), 'Skills · Installed · Light');
    await go(find(f, 'Segment/Made by me'), 'Skills · Made by me · Light');
  }
  // More pages: Brain tabs, Meetings start and stop, Phone pairing.
  for (const f of frames.filter(f => f.name.startsWith('Brain · ') || f.name === 'Brain · Light'))
    for (const [i, t] of BRAIN_TABS.entries()) await go(find(f, 'Segment/' + t), (i ? 'Brain · ' + t : 'Brain') + ' · Light');
  await go(byName['Meetings · Light'] && find(byName['Meetings · Light'], 'Button/Start taking notes'), 'Meetings · Taking notes · Light');
  await go(byName['Meetings · Taking notes · Light'] && find(byName['Meetings · Taking notes · Light'], 'Button/Stop and save'), 'Meetings · Light');
  await go(byName['Phone · Light'] && find(byName['Phone · Light'], 'Button/Unpair'), 'Phone · Pairing · Light');
  // Flow F: browse → detail → Add → installed.
  await go(byName['Skills · Light'] && find(byName['Skills · Light'], 'Featured card/Make a slide deck'), 'Skill detail · Light');
  const detail = byName['Skill detail · Light'];
  if (detail) await go(detail.findOne(n => n.name === 'Button/Add' && n.parent && n.parent.name === 'Header'), 'Skills · Installed · Light');

  // Sequences: click anywhere to go to the next frame.
  const seq = async (names, start) => {
    const have = names.filter(n => byName[n]);
    for (let i = 0; i < have.length - 1; i++) await go(byName[have[i]], have[i + 1]);
    return have.length ? { nodeId: byName[have[0]].id, name: start } : null;
  };
  const flowNames = key => frames.filter(f => new RegExp('^' + key + '\\d+ · ').test(f.name)).sort((a, b) => parseInt(a.name.slice(1)) - parseInt(b.name.slice(1))).map(f => f.name);
  const starts = [];
  starts.push(await seq([...flowNames('A'), 'Conversation empty · Light'], 'A · First run'));
  starts.push(await seq([...flowNames('B')], 'B · Ask by voice or text'));
  starts.push(await seq([...flowNames('C')], 'C · Do a job on screen'));
  starts.push(await seq([...flowNames('D'), 'Apps she knows · Light'], 'D · Teach by showing'));
  starts.push(await seq([...flowNames('E')], 'E · Start a Dot'));
  starts.push(byName['Skills · Light'] ? { nodeId: byName['Skills · Light'].id, name: 'F · Add a skill' } : null);
  starts.push(await seq([...STEPS.map((s, i) => (i + 1) + ' · ' + s[0]), 'Notes board · White', 'Notes and drawings · Light'], 'G · Draw and explain'));
  const h = flowNames('H');
  starts.push(await seq([h[0], 'Settings · Usage and plan · Light', ...h.slice(1)].filter(Boolean), 'H · Hit a limit and upgrade'));
  starts.push(byName['Conversation · Light'] ? { nodeId: byName['Conversation · Light'].id, name: 'Home' } : null);
  let flows = 0;
  try { page.flowStartingPoints = starts.filter(Boolean); flows = page.flowStartingPoints.length; }
  catch (e) { if (!firstError) firstError = 'flow starts: ' + (e && e.message ? e.message : String(e)); }
  return 'Prototype linked: ' + links + ' links, ' + flows + ' flows' + (skipped || firstError ? ' (' + skipped + ' skipped: ' + firstError + ')' : '') + '. Press Present (▶) to try it.';
}
