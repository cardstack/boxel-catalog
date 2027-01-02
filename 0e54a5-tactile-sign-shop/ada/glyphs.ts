// Glyph outlines as clean shapes. Inter's outlines overlap (a stroke drawn
// over a stem, a contour that crosses itself) and rely on the non-zero fill
// rule; three.js's shape builder assumes non-overlapping contours and fills
// them wrongly (an N with a wedge cut out). So each glyph's contours are
// unioned under non-zero with Clipper first, then rebuilt as outers + holes.

// @ts-expect-error esm.sh serves this library without types
import * as THREE from 'https://esm.sh/three@0.160.0';
// @ts-expect-error esm.sh serves this library without types
import ClipperLib from 'https://esm.sh/clipper-lib@6.4.2';
import INTER from '../assets/inter-medium.typeface';

const FONT = INTER as any;
const RES: number = FONT.resolution ?? 1000;
const SCALE = 10; // Clipper works in integers: a tenth of a font unit
const STEPS = 8; // segments per curve

type IntPoint = { X: number; Y: number };

function contours(char: string): IntPoint[][] {
  let glyph = FONT.glyphs?.[char];
  if (!glyph?.o) return [];
  let t: string[] = glyph.o.trim().split(/\s+/);
  let out: IntPoint[][] = [];
  let cur: IntPoint[] = [];
  let px = 0;
  let py = 0;
  let push = (x: number, y: number) => {
    cur.push({ X: Math.round(x * SCALE), Y: Math.round(y * SCALE) });
    px = x;
    py = y;
  };
  for (let i = 0; i < t.length; ) {
    let c = t[i++];
    if (c === 'm') {
      if (cur.length > 2) out.push(cur);
      cur = [];
      push(+t[i++], +t[i++]);
    } else if (c === 'l') {
      push(+t[i++], +t[i++]);
    } else if (c === 'q') {
      let x = +t[i++],
        y = +t[i++],
        cx = +t[i++],
        cy = +t[i++];
      let x0 = px,
        y0 = py;
      for (let s = 1; s <= STEPS; s++) {
        let u = s / STEPS,
          v = 1 - u;
        push(
          v * v * x0 + 2 * v * u * cx + u * u * x,
          v * v * y0 + 2 * v * u * cy + u * u * y,
        );
      }
    } else if (c === 'b') {
      let x = +t[i++],
        y = +t[i++],
        c1x = +t[i++],
        c1y = +t[i++],
        c2x = +t[i++],
        c2y = +t[i++];
      let x0 = px,
        y0 = py;
      for (let s = 1; s <= STEPS; s++) {
        let u = s / STEPS,
          v = 1 - u;
        push(
          v * v * v * x0 +
            3 * v * v * u * c1x +
            3 * v * u * u * c2x +
            u * u * u * x,
          v * v * v * y0 +
            3 * v * v * u * c1y +
            3 * v * u * u * c2y +
            u * u * u * y,
        );
      }
    }
  }
  if (cur.length > 2) out.push(cur);
  return out;
}

const cache = new Map<string, IntPoint[][][]>();

// [outer, ...holes] rings in Clipper units, cached per character.
function unioned(char: string): IntPoint[][][] {
  let hit = cache.get(char);
  if (hit) return hit;
  let paths = contours(char);
  let result: IntPoint[][][] = [];
  if (paths.length) {
    let clipper = new ClipperLib.Clipper();
    clipper.AddPaths(paths, ClipperLib.PolyType.ptSubject, true);
    let tree = new ClipperLib.PolyTree();
    clipper.Execute(
      ClipperLib.ClipType.ctUnion,
      tree,
      ClipperLib.PolyFillType.pftNonZero,
      ClipperLib.PolyFillType.pftNonZero,
    );
    let visit = (node: any) => {
      for (let child of node.Childs()) {
        // an outer ring: its children are its holes, their children islands
        let rings = [
          child.Contour(),
          ...child.Childs().map((h: any) => h.Contour()),
        ];
        result.push(rings);
        for (let hole of child.Childs()) visit(hole);
      }
    };
    visit(tree);
  }
  cache.set(char, result);
  return result;
}

// THREE shapes for one glyph at `size` mm per em, origin at the pen.
export function glyphShapes(char: string, size: number): any[] {
  let k = size / RES / SCALE;
  let toPoints = (ring: IntPoint[]) =>
    ring.map((p) => new THREE.Vector2(p.X * k, p.Y * k));
  return unioned(char).map(([outer, ...holes]) => {
    let pts = toPoints(outer);
    if (THREE.ShapeUtils.isClockWise(pts)) pts.reverse();
    let shape = new THREE.Shape(pts);
    for (let hole of holes) {
      let h = toPoints(hole);
      if (!THREE.ShapeUtils.isClockWise(h)) h.reverse();
      shape.holes.push(new THREE.Path(h));
    }
    return shape;
  });
}

// The part of polygon `a` inside polygon `b`, as shapes (a band clipped to
// the plate's rounded corners). Points in millimeters.
export function intersectPolygons(a: any[], b: any[]): any[] {
  let toInt = (pts: any[]) =>
    pts.map((p) => ({ X: Math.round(p.x * 1000), Y: Math.round(p.y * 1000) }));
  let clipper = new ClipperLib.Clipper();
  clipper.AddPath(toInt(a), ClipperLib.PolyType.ptSubject, true);
  clipper.AddPath(toInt(b), ClipperLib.PolyType.ptClip, true);
  let tree = new ClipperLib.PolyTree();
  clipper.Execute(
    ClipperLib.ClipType.ctIntersection,
    tree,
    ClipperLib.PolyFillType.pftNonZero,
    ClipperLib.PolyFillType.pftNonZero,
  );
  let shapes: any[] = [];
  let toPts = (ring: IntPoint[]) =>
    ring.map((p) => new THREE.Vector2(p.X / 1000, p.Y / 1000));
  let visit = (node: any) => {
    for (let child of node.Childs()) {
      let pts = toPts(child.Contour());
      if (THREE.ShapeUtils.isClockWise(pts)) pts.reverse();
      let shape = new THREE.Shape(pts);
      for (let hole of child.Childs()) {
        let h = toPts(hole.Contour());
        if (!THREE.ShapeUtils.isClockWise(h)) h.reverse();
        shape.holes.push(new THREE.Path(h));
        visit(hole);
      }
      shapes.push(shape);
    }
  };
  visit(tree);
  return shapes;
}
