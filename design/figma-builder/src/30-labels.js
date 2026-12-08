// Tidy canvas labels: caption texts that sit just above a frame collide with Figma's own
// frame-name label. Move each caption's words into the frame (name or description) and drop the text.
async function tidyLabels() {
  const page = pageNamed('Components');
  await figma.setCurrentPageAsync(page);
  let fixed = 0;
  for (const sec of page.children.filter(n => n.type === 'SECTION')) {
    const kids = sec.children;
    const texts = kids.filter(n => n.type === 'TEXT');
    const boxes = kids.filter(n => n.type !== 'TEXT');
    for (const t of texts) {
      const tb = t.y + t.height;
      const below = boxes
        .filter(b => b.y >= tb - 4 && b.y - tb <= 40 && b.x < t.x + t.width && b.x + b.width > t.x)
        .sort((a, b) => (a.y - tb) - (b.y - tb))[0];
      if (!below) continue;
      const caption = t.characters.trim();
      if (below.type === 'COMPONENT' || below.type === 'COMPONENT_SET') {
        if (!below.description.startsWith(caption)) below.description = caption + (below.description ? '. ' + below.description : '');
      } else {
        below.name = caption;
      }
      t.remove(); fixed++;
    }
  }
  return 'Tidied ' + fixed + ' overlapping labels';
}
