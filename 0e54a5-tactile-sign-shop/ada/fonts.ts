import Modifier from 'ember-modifier';

// Tactile's type: Bricolage Grotesque titles, Inter text, IBM Plex Mono
// labels. Loaded once into the page by whichever shop page renders first.
export const TACTILE_FONTS =
  'https://fonts.googleapis.com/css2?family=Bricolage+Grotesque:opsz,wght@12..96,500;12..96,700;12..96,800&family=Inter:wght@400;500;600;700&family=IBM+Plex+Mono:wght@500;600&display=swap';

export class LoadFonts extends Modifier {
  modify() {
    let doc = globalThis.document;
    if (!doc || doc.querySelector(`link[href="${TACTILE_FONTS}"]`)) return;
    let link = doc.createElement('link');
    link.rel = 'stylesheet';
    link.href = TACTILE_FONTS;
    doc.head.append(link);
  }
}
