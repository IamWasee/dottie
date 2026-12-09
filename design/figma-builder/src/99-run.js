// Runs every builder in order, then links the prototype. Each builder replaces only its own section,
// and one that fails is reported without stopping the rest.
async function buildEverything() {
  const parts = [['foundations', buildFoundations], ['notch', buildNotch], ['components', buildComponents], ['conversation', buildConversation],
    ['sections', buildConversationSections], ['more pages', buildMorePages], ['dots', buildDots], ['skills', buildSkills], ['menu bar', buildMenuBar],
    ['settings', buildSettings], ['drawings', buildDrawings], ['surfaces', buildSurfaces], ['states', buildStatesAndAssets], ['flows', buildFlows], ['labels', tidyLabels]];
  const failed = [];
  for (const [name, build] of parts) {
    figma.notify('Dottie builder: ' + name + '…', { timeout: 1500 });
    try { await build(); } catch (e) { failed.push(name + ' (' + (e && e.message ? e.message : String(e)) + ')'); }
  }
  const linked = await linkPrototype();
  return 'Built ' + (parts.length - failed.length) + ' of ' + parts.length + ' parts. ' + linked + (failed.length ? ' Failed: ' + failed.join('; ') : '');
}

// Menu command → builder. Each builder returns the message Figma shows when it closes.
const BUILDERS = { notch: buildNotch, foundations: buildFoundations, labels: tidyLabels, conversation: buildConversation, dots: buildDots, skills: buildSkills, menubar: buildMenuBar, settings: buildSettings, sections: buildConversationSections, drawings: buildDrawings,
  surfaces: buildSurfaces, states: buildStatesAndAssets, components: buildComponents, flows: buildFlows, more: buildMorePages, prototype: linkPrototype, tokens: exportTokens, everything: buildEverything };
const run = BUILDERS[figma.command] || buildNotch;
figma.notify('Dottie builder: working…', { timeout: 2000 });
resolveIds().then(run)
  .then(msg => { if (msg !== KEEP_OPEN) figma.closePlugin(typeof msg === 'number' ? 'Notch island built: ' + msg + ' states' : msg); })
  .catch(e => { console.error('Dottie builder failed', e); figma.closePlugin('Dottie builder failed: ' + (e && e.message ? e.message : String(e))); });
