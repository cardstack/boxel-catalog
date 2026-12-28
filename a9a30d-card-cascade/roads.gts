// Roads for Card Cascade: how a wire is drawn when the board's wire style is
// 'road', and the truck that drives along a goods wire.

type Pt = { x: number; y: number };

// a road leaves an output going right, turns once (rounded corners) and
// arrives at the input going right. A road that has to go backwards falls
// back to a curve.
export function roadPath(a: Pt, b: Pt) {
  const dx = b.x - a.x;
  const dy = b.y - a.y;
  if (dx < 60) {
    const c = Math.max(80, Math.abs(dx) / 2 + 60);
    return `M${a.x},${a.y} C${a.x + c},${a.y} ${b.x - c},${b.y} ${b.x},${b.y}`;
  }
  if (Math.abs(dy) < 2) return `M${a.x},${a.y} H${b.x}`;
  const mx = a.x + dx / 2;
  const s = Math.sign(dy);
  const r = Math.min(22, Math.abs(dy) / 2, dx / 2 - 4);
  return [
    `M${a.x},${a.y}`,
    `H${mx - r}`,
    `Q${mx},${a.y} ${mx},${a.y + s * r}`,
    `V${b.y - s * r}`,
    `Q${mx},${b.y} ${mx + r},${b.y}`,
    `H${b.x}`,
  ].join(' ');
}

const HEX = /^#[0-9a-f]{3,8}$/i;

// a truck seen from above, facing right, centred on the road: the trailer is
// the colour of what it carries
export function TRUCK_SVG(colour: string, amount: number) {
  const c = HEX.test(colour) ? colour : '#e0a458';
  return `
    <title>${Math.round(amount)} crates</title>
    <rect x="-15" y="-7" width="32" height="14" rx="3" fill="rgba(0,0,0,0.35)" transform="translate(1.5,2)"/>
    <rect x="-15" y="-6.5" width="21" height="13" rx="2" fill="${c}" stroke="rgba(0,0,0,0.45)" stroke-width="1"/>
    <path d="M-12 -3.5 H3 M-12 0 H3 M-12 3.5 H3" stroke="rgba(0,0,0,0.22)" stroke-width="1"/>
    <rect x="7" y="-5.5" width="9" height="11" rx="2.5" fill="#f4f1ea" stroke="rgba(0,0,0,0.45)" stroke-width="1"/>
    <rect x="12.5" y="-4" width="2.5" height="8" rx="1" fill="#3a4a5c"/>
    <circle cx="16.5" cy="-4" r="1" fill="#fff6c4"/>
    <circle cx="16.5" cy="4" r="1" fill="#fff6c4"/>`;
}
