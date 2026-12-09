// Smoke test: runs every builder in code.js against a fake `figma` object, to catch
// typos, missing helpers and thrown errors before the user runs it in Figma.
// It does not check Figma's real API or the visual result.
const fs = require('fs'), vm = require('vm'), path = require('path');
const code = fs.readFileSync(path.join(__dirname, '..', 'code.js'), 'utf8');

let idc = 0;
function node(type, extra) {
  const n = { id: 'n' + (++idc), type, name: type, x: 0, y: 0, width: 100, height: 20, children: [], fills: [], strokes: [],
    description: '', characters: '', parent: null, ...extra };
  n.appendChild = c => { if (c.parent) c.parent.children = c.parent.children.filter(k => k !== c); c.parent = n; n.children.push(c); };
  n.resize = (w, h) => { n.width = w; n.height = h; };
  n.resizeWithoutConstraints = n.resize;
  n.rescale = s => { n.width *= s; n.height *= s; };
  n.remove = () => { if (n.parent) n.parent.children = n.parent.children.filter(k => k !== n); };
  n.findAll = f => { const out = []; const walk = k => k.children.forEach(c => { if (!f || f(c)) out.push(c); walk(c); }); walk(n); return out; };
  n.findOne = f => n.findAll(f)[0] || null;
  n.setTextStyleIdAsync = async () => {}; n.setEffectStyleIdAsync = async () => {};
  n.setBoundVariable = () => {};
  n.loadAsync = async () => {};
  n.insertChild = (i, c) => { if (c.parent) c.parent.children = c.parent.children.filter(k => k !== c); c.parent = n; n.children.splice(i, 0, c); };
  n.setReactionsAsync = async r => { n.reactions = r; };
  n.createInstance = () => { const i = node('INSTANCE'); i.appendChild(node('VECTOR', { name: 'Glyph', fills: [{}] })); return i; };
  return n;
}

const coll = name => ({ id: 'c:' + name, name });
const C = { F: coll('Floating surfaces'), L: coll('App colours · Light'), D: coll('App colours · Dark'), Dot: coll('Dot colours'), S: coll('Space + radius') };
const v = (c, name, val) => ({ id: 'v' + (++idc), name, variableCollectionId: c.id, valuesByMode: { m: val } });
const color = { r: 0.2, g: 0.3, b: 0.4, a: 1 };
const appNames = ['accent', 'accentHover', 'accentSubtle', 'accentText', 'background', 'borderStrong', 'borderSubtle', 'destructive',
  'destructiveText', 'info', 'success', 'surface1', 'surface2', 'surface3', 'surface4', 'textPrimary', 'textSecondary', 'textTertiary', 'warning', 'warningText'];
const floatNames = ['notch', 'panel', 'tile', 'tileHover', 'raised', 'hairline', 'textPrimary', 'textSecondary', 'textTertiary', 'needsYou', 'done', 'failed', 'progress', 'needsYouTint', 'needsYouLine'];
const vars = [
  ...appNames.map(n => v(C.L, 'color/' + n, color)), ...appNames.map(n => v(C.D, 'color/' + n, color)),
  ...floatNames.map(n => v(C.F, 'float/' + n, color)), v(C.Dot, 'dot/coral/3', color), v(C.Dot, 'dot/coral/1', { r: 1, g: 0.77, b: 0.74, a: 1 }),
  v(C.S, 'space/md', 12), v(C.S, 'space/2xl', 32), v(C.S, 'radius/medium', 8)
];
const styles = ['Caption', 'Caption emphasised', 'Body', 'Body emphasised', 'Callout', 'Headline', 'Title 3', 'Title 1']
  .map(n => ({ id: 's:' + n, name: n, fontSize: 13, lineHeight: { value: 18 }, fontName: { style: 'Regular' } }));

function makeFigma(command, done) {
  const pages = ['Foundations', 'Components', 'Screens'].map(name => node('PAGE', { name }));
  const sec = node('SECTION', { name: 'Dots dock + card' }); pages[1].appendChild(sec);
  sec.appendChild(node('TEXT', { characters: 'Expanded dock', y: 64, height: 14, x: 40, width: 80 }));
  const dock = node('FRAME', { name: 'Dots dock', y: 90, x: 40, width: 52, height: 400 }); sec.appendChild(dock);
  pages[2].appendChild(node('FRAME', { name: 'Desktop scene', y: 0, height: 982 }));
  const glyphs = node('COMPONENT_SET', { name: 'Dot glyph', y: 600 }); for (let i = 0; i < 20; i++) glyphs.appendChild(node('COMPONENT', { name: 'Shape=' + i })); pages[1].appendChild(glyphs);
  const root = node('DOCUMENT'); pages.forEach(p => root.appendChild(p));
  const figma = {
    command, root, dock, sec, pages,
    currentPage: pages[0],
    setCurrentPageAsync: async p => { figma.currentPage = p; }, loadFontAsync: async () => {}, notify: () => {},
    closePlugin: msg => done({ msg, figma }),
    showUI: html => { figma.uiHtml = html; done({ msg: 'UI shown', figma }); }, ui: {},
    viewport: { scrollAndZoomIntoView: () => {} },
    variables: {
      getLocalVariableCollectionsAsync: async () => Object.values(C),
      getLocalVariablesAsync: async () => vars,
      setBoundVariableForPaint: (p, f, va) => { if (!va) throw new Error('bound to an undefined variable'); return p; }
    },
    getLocalTextStylesAsync: async () => styles,
    getLocalEffectStylesAsync: async () => [{ id: 'e1', name: 'Floating surface' }],
    // Like Figma, every new node starts on the current page.
    createFrame: () => onPage(node('FRAME')), createRectangle: () => onPage(node('RECTANGLE')), createEllipse: () => onPage(node('ELLIPSE')),
    createText: () => onPage(node('TEXT')), createComponent: () => onPage(node('COMPONENT')), createSection: () => onPage(node('SECTION')),
    createNodeFromSvg: () => { const f = onPage(node('FRAME')); f.appendChild(node('VECTOR', { strokes: [{}] })); return f; },
    createComponentFromNode: n => { n.type = 'COMPONENT'; return n; },
    combineAsVariants: (comps, parent) => { const s = node('COMPONENT_SET'); comps.forEach(c => s.appendChild(c)); parent.appendChild(s); return s; }
  };
  const onPage = n => { figma.currentPage.appendChild(n); return n; };
  return figma;
}

(async () => {
  let failed = 0;
  const check = (ok, label) => { if (!ok) failed++; console.log((ok ? 'ok   ' : 'FAIL ') + label); };
  // Per-command checks on the fake document after the builder ran.
  const sectionOn = (figma, page, name) => figma.pages[page].children.find(n => n.name === name);
  const frameNames = s => (s ? s.children.map(c => c.name) : []);
  const count = (win, f) => (win ? win.findAll(f).length : 0);
  const named = prefix => n => n.name && n.name.startsWith(prefix);
  const CHECKS = {
    labels(figma) {
      check(figma.dock.name === 'Expanded dock', 'labels: caption moved into the frame name');
      check(!figma.sec.children.some(c => c.type === 'TEXT'), 'labels: caption text removed');
    },
    conversation(figma) {
      const s = sectionOn(figma, 2, 'Home · Conversation');
      for (const n of ['Conversation · Light', 'Conversation · Dark', 'Conversation empty · Light', 'Conversation empty · Dark'])
        check(frameNames(s).includes(n), 'conversation: frame "' + n + '"');
      check(s && s.y > 982, 'conversation: section placed below existing frames');
      const win = s && s.children[0];
      check(count(win, named('Sidebar item/')) === 7, 'conversation: sidebar has Conversation + 3 nested sections, Dots, Skills, More (closed)');
      check(count(win, n => n.name === 'Icon button/Settings') === 1, 'conversation: gear beside the account row');
      check(count(win, n => n.name === 'Sidebar item/Usage and plan' || n.name === 'Sidebar item/Settings') === 0, 'conversation: Usage and Settings are not sidebar pages');
      check(count(win, n => n.name === 'Message/You') === 4, 'conversation: 4 user messages');
      check(count(win, named('Message/Dottie')) === 4, 'conversation: 4 Dottie messages');
    },
    dots(figma) {
      const s = sectionOn(figma, 2, 'Home · Dots');
      for (const n of ['Dots · Light', 'Dots · Dark', 'Dots locked (Free) · Light', 'New Dot sheet · Light'])
        check(frameNames(s).includes(n), 'dots: frame "' + n + '"');
      const win = s && s.children[0];
      check(count(win, named('Dot row/')) === 8, 'dots: 8 Dots in the list');
      check(count(win, named('Checklist row/')) === 7, 'dots: 7 checklist steps');
      check(count(win, n => n.type === 'INSTANCE') > 0, 'dots: logos use the Dot glyph components');
      check(count(win, n => n.name === 'Sidebar item/Dots (selected)') === 1, 'dots: Dots selected in the sidebar');
      for (const t of ['Chat', 'Files', 'Routines', 'Settings']) check(frameNames(s).includes('Dot tab · ' + t + ' · Light'), 'dots: ' + t + ' tab');
      const tab = n => s && s.children.find(c => c.name === 'Dot tab · ' + n + ' · Light');
      check(count(tab('Chat'), named('Message/')) === 3 && count(tab('Chat'), named('Checklist row/')) === 0, 'dots: Chat tab replaces Activity');
      check(count(tab('Files'), named('File/')) === 6, 'dots: Files tab has 6 files');
      check(count(tab('Routines'), named('Routine/')) === 3, 'dots: Routines tab has 3 routines');
      check(count(tab('Settings'), named('Folder/')) === 2, 'dots: Settings tab lists folders');
    },
    skills(figma) {
      const s = sectionOn(figma, 2, 'Home · Skills');
      for (const n of ['Skills · Light', 'Skills · Dark', 'Skill detail · Light', 'Skills empty search · Light', 'Skills loading · Light'])
        check(frameNames(s).includes(n), 'skills: frame "' + n + '"');
      const win = s && s.children[0];
      check(count(win, named('Featured card/')) === 3, 'skills: 3 featured cards');
      check(count(win, named('Skill card/')) === 6, 'skills: 6 cards in the grid');
      const detail = s && s.children.find(c => c.name === 'Skill detail · Light');
      check(count(detail, named('Dot toggle/')) === 3, 'skills: detail lists Dots with toggles');
      const loading = s && s.children.find(c => c.name === 'Skills loading · Light');
      check(count(loading, n => n.name === 'Loading card') === 9, 'skills: loading shows 9 placeholder cards');
      for (const n of ['Skills · Installed · Light', 'Skills · Made by me · Light', 'Skills offline · Light', 'Skills install failed · Light'])
        check(frameNames(s).includes(n), 'skills: frame "' + n + '"');
      const inst = s && s.children.find(c => c.name === 'Skills · Installed · Light');
      check(count(inst, named('Skill row/')) === 5, 'skills: 5 installed rows');
      const off = s && s.children.find(c => c.name === 'Skills offline · Light');
      check(count(off, named('Skill card/')) === 2 && count(off, n => n.name === 'Banner/Offline') === 1, 'skills: offline shows only added skills and a banner');
      const fail = s && s.children.find(c => c.name === 'Skills install failed · Light');
      check(count(fail, n => / \(install failed\)$/.test(n.name)) === 1 && count(fail, n => / \(Premium-locked\)$/.test(n.name)) === 1, 'skills: install failed and Premium-locked cards');
    },
    menubar(figma) {
      const s = sectionOn(figma, 1, 'Menu bar panel');
      const set = s && s.children.find(c => c.type === 'COMPONENT_SET');
      check(set && set.children.length === 4, 'menubar: component set with 4 states');
      check(set && !set.children.some(c => c.name.includes(',')), 'menubar: no commas in variant names');
      check(set && count(set, n => n.name === 'Banner/Permission') === 1, 'menubar: permission banner only in its state');
      check(frameNames(s).includes('Menu bar panel · in context'), 'menubar: in-context frame');
    },
    settings(figma) {
      const s = sectionOn(figma, 2, 'Settings');
      for (const p of ['Usage and plan · Light', 'Usage and plan · Dark', 'General · Light', 'Voice · Light', 'Permissions · Light', 'Account · Light',
        'Shortcuts · Light', 'Privacy and memory · Light', 'Working on its own · Light', 'Updates · Light', 'Check everything · Light', 'About · Light'])
        check(frameNames(s).includes('Settings · ' + p), 'settings: frame "' + p + '"');
      const perms = s && s.children.find(c => c.name === 'Settings · Permissions · Light');
      check(count(perms, named('Row/')) === 12, 'settings: all 12 permission rows');
      const voice = s && s.children.find(c => c.name === 'Settings · Voice · Light');
      check(count(voice, named('Radio/On')) === 1, 'settings: one voice selected');
      const usage = s && s.children[0];
      check(count(usage, n => n.name === 'Group/Usage and plan (selected)') === 1, 'settings: Usage and plan selected');
    },
    sections(figma) {
      const s = sectionOn(figma, 2, 'Home · Conversation sections');
      for (const n of ['Apps she knows · Light', 'Apps she knows · Dark', 'Apps she knows empty · Light', 'Notes and drawings · Light',
        'Notes and drawings · Dark', 'Connections · Light', 'Connections · Dark'])
        check(frameNames(s).includes(n), 'sections: frame "' + n + '"');
      const apps = s && s.children[0];
      check(count(apps, named('App row/')) === 6, 'sections: 6 apps in the list');
      check(count(apps, n => n.name === 'Sidebar item/Apps she knows (selected)') === 1, 'sections: nested item selected');
      const notes = s && s.children.find(c => c.name === 'Notes and drawings · Light');
      check(count(notes, named('Drawing card/')) + count(notes, named('Note card/')) === 8, 'sections: 8 note and drawing cards');
      const conn = s && s.children.find(c => c.name === 'Connections · Light');
      check(count(conn, named('Connection/')) === 5, 'sections: 5 connections');
      check(count(conn, n => n.name === 'Telegram pairing') === 1, 'sections: phone pairing card');
    },
    drawings(figma) {
      const s = sectionOn(figma, 2, 'Drawings · worked example');
      check(s && s.children.length === 6, 'drawings: 6 step frames');
      check(frameNames(s)[0] === '1 · You ask' && frameNames(s)[5] === '6 · The takeaway', 'drawings: steps in order');
      check(s && s.children.filter(f => count(f, n => n.name === 'Board') === 1).length === 5, 'drawings: board open from step 2');
      check(count(s && s.children[0], n => n.name === 'Your circle') === 1, 'drawings: step 1 shows your circle');
      check(count(s && s.children[5], n => n.name === 'Red mark on £1,629') === 1, 'drawings: step 6 keeps the red mark');
      check(count(s && s.children[5], n => (n.opacity || 1) < 0.5 && /step [2-5]/.test(n.name)) > 0, 'drawings: earlier steps faded in step 6');
      const nb = sectionOn(figma, 2, 'Notes board');
      check(frameNames(nb).join('|') === 'Notes board · White|Notes board · Dark', 'drawings: notes board in white and dark');
      check(count(nb && nb.children[0], n => n.name === 'Drawing snapshot') === 1, 'drawings: notes keep the drawing snapshot');
      check(count(nb && nb.children[0], named('Scrollbar/')) === 2, 'drawings: scrolls both ways');
    }
  };
  Object.assign(CHECKS, {
    surfaces(figma) {
      check(frameNames(sectionOn(figma, 2, 'Notch · 14", 16" and no notch')).length === 9, 'surfaces: notch on 3 Macs × 3 sizes');
      const d = sectionOn(figma, 1, 'Dots dock + card · all states');
      for (const n of ['Dock · 1 Dot', 'Dock · 5 Dots', 'Dock · 14 Dots', 'Dock · +N (overflow)', 'Dock · tucked away', 'Dock · +N grid',
        'Dot card · working', 'Dot card · needs you', 'Dot card · done', 'Dot card · failed', 'Dot tile · all states'])
        check(frameNames(d).includes(n), 'surfaces: "' + n + '"');
      const fourteen = d && d.children.find(c => c.name === 'Dock · 14 Dots');
      check(count(fourteen, named('Dot tile/')) === 14, 'surfaces: 14 tiles in the 14 Dots dock');
      check(frameNames(sectionOn(figma, 2, 'On-screen layer')).length === 2, 'surfaces: pointing label and Watch me frame');
    },
    states(figma) {
      check(frameNames(sectionOn(figma, 2, 'States · patterns')).length === 14, 'states: all 14 patterns from the brief');
      const a = sectionOn(figma, 1, 'Assets');
      check(count(a, n => n.type === 'COMPONENT' && n.name === 'Menu bar icon') === 1, 'states: menu bar icon component');
      check(frameNames(a).includes('Dot logos · size sheet'), 'states: logo size sheet');
    },
    components(figma) {
      const s = sectionOn(figma, 1, 'Components · Home kit');
      check(s && s.children.filter(c => c.type === 'COMPONENT_SET').length === 11, 'components: 11 component sets');
      const btn = s && s.children.find(c => c.name === 'Button');
      check(btn && btn.children.length === 15, 'components: buttons in 5 kinds × default, hover, pressed');
    },
    tokens(figma) {
      const h = figma.uiHtml || '';
      check(/static let floatNotch = Color\(hex: &quot;|static let floatNotch = Color\(hex: "/.test(h), 'tokens: float colours as Swift');
      check(/enum DotPalette/.test(h) && /static let coral: \[Color\] = \[Color\(hex: "#FFC4BD"\)/.test(h), 'tokens: Dot palette, lightest tone first');
      check(/enum DSSpace[\s\S]*static let md: CGFloat = 12/.test(h) && /enum DSRadius[\s\S]*static let medium: CGFloat = 8/.test(h), 'tokens: spacing and radii');
      check(/static let xxl: CGFloat = 32/.test(h) && !/static let \d/.test(h), 'tokens: no Swift names starting with a digit');
      check(!/<script/i.test(h.split('<textarea')[1] || ''), 'tokens: code is escaped inside the text box');
    },
    more(figma) {
      const s = sectionOn(figma, 2, 'Home · More');
      const names = ['Projects', 'Code', 'Pictures', 'Smart Replays', 'Smart Home', 'Brain', 'Brain · Timeline', 'Brain · Tools and privacy',
        'Meetings', 'Meetings · Taking notes', 'Phone', 'Phone · Pairing', 'Profile', 'Admin'];
      for (const n of names) for (const m of ['Light', 'Dark']) check(frameNames(s).includes(n + ' · ' + m), 'more: frame "' + n + ' · ' + m + '"');
      const projects = s && s.children.find(c => c.name === 'Projects · Light');
      check(count(projects, named('Sidebar item/')) === 17, 'more: sidebar shows More open with its 10 pages');
      check(count(projects, n => n.name === 'Sidebar item/Projects (selected)') === 1, 'more: Projects selected in the sidebar');
      check(count(projects, named('Project/')) === 4, 'more: 4 projects');
      check(count(s && s.children.find(c => c.name === 'Smart Replays · Light'), named('Replay/')) === 4, 'more: 4 replays in the list');
      check(count(s && s.children.find(c => c.name === 'Brain · Light'), named('Fact card/')) === 6, 'more: 6 brain fact cards');
      const texts = s ? s.findAll(n => n.type === 'TEXT').map(n => n.characters) : [];
      check(!texts.some(t => /KGAT_|Bearer /.test(t)), 'more: no keys or tokens shown on any page');
    },
    flows(figma) {
      for (const [k, n] of [['A', 7], ['B', 4], ['C', 4], ['D', 2], ['E', 4], ['H', 4]]) {
        const s = figma.pages[2].children.find(c => c.name && c.name.startsWith('Flow ' + k + ' · '));
        check(s && s.children.length === n, 'flows: flow ' + k + ' has ' + n + ' steps');
      }
    }
  });
  for (const cmd of ['foundations', 'notch', 'labels', 'conversation', 'dots', 'skills', 'menubar', 'settings', 'sections', 'drawings', 'surfaces', 'states', 'components', 'flows', 'more', 'tokens', 'everything']) {
    const { msg, figma } = await new Promise(res => vm.runInNewContext(code, { figma: makeFigma(cmd, res), console }));
    check(!/failed/i.test(msg), cmd + ': ' + msg);
    if (CHECKS[cmd]) CHECKS[cmd](figma);
    if (cmd === 'everything') {
      check(/Built 15 of 15 parts/.test(msg), 'everything: every part built');
      check(figma.pages[2].findAll(n => n.reactions && n.reactions.length).length > 80, 'everything: prototype linked at the end');
    }
  }
  // Every builder on one document, then the prototype links them.
  {
    let figma; const runOn = cmd => new Promise(res => { if (!figma) figma = makeFigma(cmd, res); figma.command = cmd; figma.closePlugin = msg => res(msg); vm.runInNewContext(code, { figma, console }); });
    for (const cmd of ['notch', 'conversation', 'sections', 'more', 'dots', 'skills', 'settings', 'drawings', 'flows']) await runOn(cmd);
    const msg = await runOn('prototype');
    check(!/failed/i.test(msg), 'prototype: ' + msg);
    const links = figma.pages[2].findAll(n => n.reactions && n.reactions.length).length;
    check(links > 80, 'prototype: ' + links + ' clickable links');
    check(figma.pages[2].flowStartingPoints && figma.pages[2].flowStartingPoints.length === 9, 'prototype: 9 flow starting points (A–H + Home)');
    const conv = figma.pages[2].findOne(n => n.name === 'Conversation · Light');
    const dotsItem = conv && conv.findOne(n => n.name === 'Sidebar item/Dots');
    const dotsFrame = figma.pages[2].findOne(n => n.name === 'Dots · Light');
    check(dotsItem && dotsItem.reactions && dotsItem.reactions[0].actions[0].destinationId === dotsFrame.id, 'prototype: sidebar Dots opens the Dots page');
    const brain = figma.pages[2].findOne(n => n.name === 'Brain · Light');
    const projItem = brain && brain.findOne(n => n.name === 'Sidebar item/Projects');
    const projFrame = figma.pages[2].findOne(n => n.name === 'Projects · Light');
    check(projItem && projItem.reactions && projItem.reactions[0].actions[0].destinationId === projFrame.id, 'prototype: More › Projects opens the Projects page');
    const tl = brain && brain.findOne(n => n.name === 'Segment/Timeline');
    check(tl && tl.reactions && tl.reactions[0].actions[0].destinationId === figma.pages[2].findOne(n => n.name === 'Brain · Timeline · Light').id, 'prototype: Brain tabs switch pages');
  }
  // Unknown command falls back to the notch builder instead of crashing.
  const { msg } = await new Promise(res => vm.runInNewContext(code, { figma: makeFigma(undefined, res), console }));
  check(/Notch island built/.test(msg), 'no command: falls back to notch');
  console.log(failed ? failed + ' failed' : 'all passed');
  process.exit(failed ? 1 : 0);
})();
