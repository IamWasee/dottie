// Menu command → builder. Each builder returns the message Figma shows when it closes.
const BUILDERS = { notch: buildNotch, foundations: buildFoundations, labels: tidyLabels, conversation: buildConversation, dots: buildDots, skills: buildSkills, menubar: buildMenuBar, settings: buildSettings, sections: buildConversationSections, drawings: buildDrawings,
  surfaces: buildSurfaces, states: buildStatesAndAssets, components: buildComponents, flows: buildFlows, prototype: linkPrototype, tokens: exportTokens };
const run = BUILDERS[figma.command] || buildNotch;
figma.notify('Dottie builder: working…', { timeout: 2000 });
resolveIds().then(run)
  .then(msg => { if (msg !== KEEP_OPEN) figma.closePlugin(typeof msg === 'number' ? 'Notch island built: ' + msg + ' states' : msg); })
  .catch(e => { console.error('Dottie builder failed', e); figma.closePlugin('Dottie builder failed: ' + (e && e.message ? e.message : String(e))); });
