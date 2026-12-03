// Dottie builder — runs inside Figma desktop (Plugins > Development), no MCP call limit.
// Each menu command builds one part of "Dottie — App revamp" (see src/99-run.js).
// Safe to re-run: every builder replaces only its own section.

// Everything is looked up by name, so this also works on a duplicate of the file.
let FLOAT, LIGHT, DARK, DOT, SPACE;
const TS = {};
const STYLE_NAMES = { cap: 'Caption', capE: 'Caption emphasised', body: 'Body', bodyE: 'Body emphasised', head: 'Headline', t1: 'Title 1', t3: 'Title 3' };
async function resolveIds() {
  const cols = await figma.variables.getLocalVariableCollectionsAsync();
  const cid = name => { const c = cols.find(x => x.name === name); if (!c) throw new Error('Missing variable collection "' + name + '"'); return c.id; };
  FLOAT = cid('Floating surfaces'); LIGHT = cid('App colours · Light'); DARK = cid('App colours · Dark');
  DOT = cid('Dot colours'); SPACE = cid('Space + radius');
  const styles = await figma.getLocalTextStylesAsync();
  for (const k in STYLE_NAMES) { const st = styles.find(x => x.name === STYLE_NAMES[k]); if (!st) throw new Error('Missing text style "' + STYLE_NAMES[k] + '"'); TS[k] = st.id; }
}
function pageNamed(name) {
  const p = figma.root.children.find(x => x.name === name);
  if (!p) throw new Error('No page named "' + name + '" — is this the Dottie file?');
  return p;
}

// Auto-layout frame. Uses figma.createAutoLayout when this Figma has it, else builds one by hand.
function AL(dir, props) {
  props = props || {};
  let f;
  if (typeof figma.createAutoLayout === 'function') f = figma.createAutoLayout(dir, props);
  else {
    f = figma.createFrame(); f.layoutMode = dir;
    f.primaryAxisSizingMode = 'AUTO'; f.counterAxisSizingMode = 'AUTO';
    for (const k in props) f[k] = props[k];
  }
  f.fills = []; return f;
}
