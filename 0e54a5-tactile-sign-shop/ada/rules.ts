// ADA 2010 Standards for Accessible Design, §703 (signs), in millimeters.
// The sign builder clamps to these and the checks report against them, so a
// program or a slider can move the layout but never take a sign out of spec.

const IN = 25.4;

export const ADA = {
  // 703.2.1 raised characters: 1/32 in minimum
  raisedDepthMin: IN / 32,
  // 703.2.5 character height, measured on the uppercase "I": 5/8 in – 2 in
  capHeightMin: (5 / 8) * IN,
  capHeightMax: 2 * IN,
  // 703.2.6 stroke thickness: 15 % of the "I" height at most
  strokeRatioMax: 0.15,
  // 703.2.4 width of the uppercase "O": 55 – 110 % of the "I" height
  oWidthRatioMin: 0.55,
  oWidthRatioMax: 1.1,
  // 703.2.7 character spacing: 1/8 in minimum, 4 × stroke width maximum
  charGapMin: IN / 8,
  charGapMaxStrokes: 4,
  // 703.2.8 line spacing: 135 – 170 % of the character height
  lineSpacingMin: 1.35,
  lineSpacingMax: 1.7,
  // 703.3.1 braille dimensions
  dotBaseMin: 0.059 * IN,
  dotBaseMax: 0.063 * IN,
  dotHeightMin: 0.025 * IN,
  dotHeightMax: 0.037 * IN,
  dotSpacingMin: 0.09 * IN,
  dotSpacingMax: 0.1 * IN,
  cellSpacingMin: 0.241 * IN,
  cellSpacingMax: 0.3 * IN,
  brailleLineMin: 0.395 * IN,
  brailleLineMax: 0.4 * IN,
  // 703.3.2 braille sits below its text, 3/8 in from other tactile
  // characters and from raised borders or decoration
  brailleSeparationMin: (3 / 8) * IN,
  // 703.6.1 pictogram field: 6 in high minimum
  pictogramFieldMin: 6 * IN,
} as const;

// The values the builder uses: inside every range, with room for print
// tolerance on a 0.4 mm nozzle.
export const BUILD = {
  dotBase: 1.55,
  dotHeight: 0.76,
  dotSpacing: 2.4,
  cellSpacing: 6.6,
  brailleLine: 10.1,
  brailleSeparation: 10,
  borderClearance: 10,
  edgeMargin: 9.5,
  overlap: 0.08,
  inlayDepth: 0.6,
  cavityOvertravel: 0.02,
} as const;

export function clamp(value: number, min: number, max: number) {
  return Math.min(max, Math.max(min, value));
}

// Light reflectance from a hex color (relative luminance as the proxy), and
// the contrast formula sign makers use: (B1 − B2) / B1 ≥ 70 %.
export function luminance(hex: string) {
  let m = /^#?([0-9a-f]{6})$/i.exec(hex.trim());
  if (!m) return 0;
  let n = parseInt(m[1], 16);
  let channel = (v: number) => {
    let c = v / 255;
    return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  };
  return (
    0.2126 * channel((n >> 16) & 255) +
    0.7152 * channel((n >> 8) & 255) +
    0.0722 * channel(n & 255)
  );
}

export function signContrast(a: string, b: string) {
  let la = luminance(a);
  let lb = luminance(b);
  let hi = Math.max(la, lb);
  let lo = Math.min(la, lb);
  return hi === 0 ? 0 : (hi - lo) / hi;
}

export const CONTRAST_MIN = 0.7;

// The logo's ink: a logo is a graphic, so it needs 3:1 against the plate
// (WCAG 1.4.11). A brand color closer to the plate than that would vanish,
// so the logo takes the lettering color instead.
export function logoInk(v: {
  logoColor?: string;
  inlayColor: string;
  backingColor: string;
  raisedColor: string;
}) {
  let ink = v.logoColor || v.inlayColor;
  let [a, b] = [luminance(ink), luminance(v.backingColor)];
  return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05) >= 3
    ? ink
    : v.raisedColor;
}
