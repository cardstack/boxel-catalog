// @ts-expect-error esm.sh serves this library without types
import ClipperLib from 'https://esm.sh/clipper-lib@6.4.2';
// @ts-expect-error esm.sh serves this library without types
import * as THREE from 'https://esm.sh/three@0.160.0';
// @ts-expect-error esm.sh serves this library without types
import { SVGLoader } from 'https://esm.sh/three@0.160.0/examples/jsm/loaders/SVGLoader.js';

// Turns an uploaded logo into a one-colour SVG with a single path, in the
// browser. An SVG file keeps its own vector shapes (vectorLogo). Anything
// else — and an SVG that is only text or embedded pixels — is traced: the
// image is drawn to a canvas, split into ink and background, the ink's pixel
// outlines are traced into closed loops, and Clipper unions them and drops
// the pixel staircase. The plaque then extrudes that path like any other
// artwork.

const TRACE_SIZE_PX = 480;
const CLIP_SCALE = 100;
// Paths longer than this make the card heavy to save; trace smaller instead.
const MAX_PATH_CHARS = 90_000;

type ClipPath = Array<{ X: number; Y: number }>;

export interface TracedLogo {
  svg: string;
  width: number;
  height: number;
  inkShare: number;
  // 'vector' when an SVG's own shapes were used, 'trace' when pixels were.
  method: 'vector' | 'trace';
}

function loadImage(file: Blob): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    let url = URL.createObjectURL(file);
    let image = new Image();
    image.onload = () => {
      URL.revokeObjectURL(url);
      resolve(image);
    };
    image.onerror = () => {
      URL.revokeObjectURL(url);
      reject(new Error('That file could not be read as an image.'));
    };
    image.src = url;
  });
}

// Otsu's threshold over 256 luminance bins.
function otsu(histogram: number[], total: number) {
  let sum = 0;
  for (let i = 0; i < 256; i++) sum += i * histogram[i];
  let sumBack = 0;
  let weightBack = 0;
  let best = 0;
  let threshold = 128;
  for (let i = 0; i < 256; i++) {
    weightBack += histogram[i];
    if (!weightBack) continue;
    let weightFore = total - weightBack;
    if (!weightFore) break;
    sumBack += i * histogram[i];
    let meanBack = sumBack / weightBack;
    let meanFore = (sum - sumBack) / weightFore;
    let between = weightBack * weightFore * (meanBack - meanFore) ** 2;
    if (between > best) {
      best = between;
      threshold = i;
    }
  }
  return threshold;
}

// Ink mask, one byte per pixel. Transparent images: ink is whatever is
// opaque. Opaque images: ink is the darker side of the Otsu split, or the
// lighter side when that is the smaller share (a light logo on a dark field).
function inkMask(data: Uint8ClampedArray, count: number) {
  let mask = new Uint8Array(count);
  let clear = 0;
  for (let i = 0; i < count; i++) if (data[i * 4 + 3] < 128) clear++;
  if (clear > count * 0.04) {
    for (let i = 0; i < count; i++) mask[i] = data[i * 4 + 3] >= 128 ? 1 : 0;
    return mask;
  }
  let lum = new Uint8Array(count);
  let histogram = new Array(256).fill(0);
  for (let i = 0; i < count; i++) {
    let value = Math.round(
      0.2126 * data[i * 4] +
        0.7152 * data[i * 4 + 1] +
        0.0722 * data[i * 4 + 2],
    );
    lum[i] = value;
    histogram[value]++;
  }
  let threshold = otsu(histogram, count);
  let dark = 0;
  for (let i = 0; i < count; i++) if (lum[i] <= threshold) dark++;
  let inkIsDark = dark <= count / 2;
  for (let i = 0; i < count; i++) {
    mask[i] = lum[i] <= threshold === inkIsDark ? 1 : 0;
  }
  return mask;
}

// Every ink pixel edge that borders background, directed so ink is always on
// the same side, chained into closed loops (pixel-corner coordinates).
function pixelLoops(mask: Uint8Array, width: number, height: number) {
  let ink = (x: number, y: number) =>
    x >= 0 && y >= 0 && x < width && y < height && mask[y * width + x] === 1;
  let key = (x: number, y: number) => y * (width + 1) + x;
  let next = new Map<number, number[]>();
  let add = (x0: number, y0: number, x1: number, y1: number) => {
    let from = key(x0, y0);
    let list = next.get(from);
    if (list) list.push(key(x1, y1));
    else next.set(from, [key(x1, y1)]);
  };
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) {
      if (!ink(x, y)) continue;
      if (!ink(x, y - 1)) add(x + 1, y, x, y);
      if (!ink(x - 1, y)) add(x, y, x, y + 1);
      if (!ink(x, y + 1)) add(x, y + 1, x + 1, y + 1);
      if (!ink(x + 1, y)) add(x + 1, y + 1, x + 1, y);
    }
  }
  let loops: ClipPath[] = [];
  for (let [start, list] of next) {
    while (list.length) {
      let loop: ClipPath = [];
      let at = start;
      let guard = 0;
      do {
        loop.push({
          X: (at % (width + 1)) * CLIP_SCALE,
          Y: Math.floor(at / (width + 1)) * CLIP_SCALE,
        });
        let outs = next.get(at);
        let to = outs?.pop();
        if (to === undefined) break;
        at = to;
      } while (at !== start && ++guard < 4_000_000);
      if (loop.length >= 4) loops.push(loop);
    }
  }
  return loops;
}

// Douglas–Peucker on an open run of points.
function simplifyRun(points: ClipPath, epsilon: number): ClipPath {
  if (points.length < 3) return points;
  let first = points[0];
  let last = points[points.length - 1];
  let dx = last.X - first.X;
  let dy = last.Y - first.Y;
  let length = Math.hypot(dx, dy) || 1;
  let farthest = 0;
  let index = 0;
  for (let i = 1; i < points.length - 1; i++) {
    let distance =
      Math.abs(
        dy * points[i].X -
          dx * points[i].Y +
          last.X * first.Y -
          last.Y * first.X,
      ) / length;
    if (distance > farthest) {
      farthest = distance;
      index = i;
    }
  }
  if (farthest <= epsilon) return [first, last];
  let head = simplifyRun(points.slice(0, index + 1), epsilon);
  let tail = simplifyRun(points.slice(index), epsilon);
  return [...head.slice(0, -1), ...tail];
}

// A closed ring is split at the vertex farthest from its first one, so each
// half is an open run (plain Douglas–Peucker on a ring collapses it).
function simplifyRing(ring: ClipPath, epsilon: number): ClipPath {
  if (ring.length < 4) return ring;
  let start = ring[0];
  let far = 0;
  let best = 0;
  ring.forEach((point, i) => {
    let distance = Math.hypot(point.X - start.X, point.Y - start.Y);
    if (distance > best) {
      best = distance;
      far = i;
    }
  });
  let a = simplifyRun(ring.slice(0, far + 1), epsilon);
  let b = simplifyRun([...ring.slice(far), start], epsilon);
  return [...a.slice(0, -1), ...b.slice(0, -1)];
}

function traceAt(image: HTMLImageElement, size: number) {
  let longest = Math.max(
    image.naturalWidth || image.width,
    image.naturalHeight || image.height,
    1,
  );
  let scale = Math.min(1, size / longest) || 1;
  // SVGs without intrinsic size report 0: draw them at the trace size.
  if (!image.naturalWidth) scale = size / longest;
  let width = Math.max(8, Math.round((image.naturalWidth || size) * scale));
  let height = Math.max(8, Math.round((image.naturalHeight || size) * scale));
  let canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  let context = canvas.getContext('2d', { willReadFrequently: true });
  if (!context) throw new Error('This browser cannot read images.');
  context.drawImage(image, 0, 0, width, height);
  let { data } = context.getImageData(0, 0, width, height);
  let mask = inkMask(data, width * height);
  let inkCount = mask.reduce((sum, value) => sum + value, 0);
  if (inkCount < 20) throw new Error('No logo shapes found in that image.');

  let clipper = new ClipperLib.Clipper();
  clipper.AddPaths(
    pixelLoops(mask, width, height),
    ClipperLib.PolyType.ptSubject,
    true,
  );
  let merged: ClipPath[] = [];
  clipper.Execute(
    ClipperLib.ClipType.ctUnion,
    merged,
    ClipperLib.PolyFillType.pftNonZero,
    ClipperLib.PolyFillType.pftNonZero,
  );
  // Pixel staircases become straight runs (within 0.75 px of the pixel
  // edge, so curves keep their shape); specks under ~3 px² are dropped.
  let cleaned: ClipPath[] = merged
    .filter(
      (path: ClipPath) =>
        Math.abs(ClipperLib.Clipper.Area(path)) > 3 * CLIP_SCALE * CLIP_SCALE,
    )
    .map((path: ClipPath) => simplifyRing(path, 0.75 * CLIP_SCALE))
    .filter((path: ClipPath) => path.length >= 3);
  let d = cleaned
    .map(
      (path) =>
        'M' +
        path
          .map(
            (point) =>
              `${(point.X / CLIP_SCALE).toFixed(1)} ${(point.Y / CLIP_SCALE).toFixed(1)}`,
          )
          .join('L') +
        'Z',
    )
    .join('');
  return { d, width, height, inkShare: inkCount / (width * height) };
}

// Vector logos are scaled so their longest side is this many units, which
// keeps one decimal place well under the printer's resolution.
const VECTOR_SIZE = 480;
// Light fills (white bands, a white page) are the paper the logo is printed
// on: they knock out whatever ink is painted under them.
const PAPER_LUMINANCE = 0.82;

function isSvgFile(file: Blob) {
  return (
    file.type === 'image/svg+xml' || /\.svgz?$/i.test((file as File).name ?? '')
  );
}

// 'ink', 'paper', or undefined for no paint. Gradients, patterns and
// currentColor count as ink.
function paintOf(
  paint: string | undefined,
  opacity: number,
): 'ink' | 'paper' | undefined {
  if (!paint || paint === 'none' || paint === 'transparent' || opacity <= 0.05)
    return undefined;
  if (/^url\(|currentcolor/i.test(paint)) return 'ink';
  let color = new THREE.Color();
  try {
    color.setStyle(paint);
  } catch {
    return 'ink';
  }
  // three keeps colors in linear RGB; the paper threshold is for the sRGB value the file wrote
  let { r, g, b } = color.getRGB({ r: 0, g: 0, b: 0 }, THREE.SRGBColorSpace);
  let luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b;
  return luminance >= PAPER_LUMINANCE ? 'paper' : 'ink';
}

// self-check: a yellow or white fill is paper that cuts the ink; a brand blue is ink
console.assert(
  paintOf('#FFDA1A', 1) === 'paper' && paintOf('#ffffff', 1) === 'paper',
  'paintOf: light fills must be paper',
);
console.assert(
  paintOf('#0051BA', 1) === 'ink' && paintOf('#000', 1) === 'ink',
  'paintOf: dark fills must be ink',
);

const CURVE_STEPS = 12;
const clipPoints = (points: Array<{ x: number; y: number }>): ClipPath =>
  points.map((point) => ({
    X: Math.round(point.x * CLIP_SCALE),
    Y: Math.round(point.y * CLIP_SCALE),
  }));

function clipperRun(
  subject: ClipPath[],
  clip: ClipPath[],
  type: number,
): ClipPath[] {
  let clipper = new ClipperLib.Clipper();
  clipper.AddPaths(subject, ClipperLib.PolyType.ptSubject, true);
  if (clip.length) clipper.AddPaths(clip, ClipperLib.PolyType.ptClip, true);
  let out: ClipPath[] = [];
  clipper.Execute(
    type,
    out,
    ClipperLib.PolyFillType.pftNonZero,
    ClipperLib.PolyFillType.pftNonZero,
  );
  return out;
}

// The filled area of one SVGLoader path, as Clipper paths (outer rings with
// their holes already cut).
function fillArea(path: any): ClipPath[] {
  let area: ClipPath[] = [];
  for (let shape of SVGLoader.createShapes(path)) {
    let outer = clipPoints(shape.getPoints(CURVE_STEPS));
    let holes = shape.holes.map((hole: any) =>
      clipPoints(hole.getPoints(CURVE_STEPS)),
    );
    // Orientation varies between files; union first so it doesn't matter.
    let solid = clipperRun([outer], [], ClipperLib.ClipType.ctUnion);
    area.push(
      ...(holes.length
        ? clipperRun(solid, holes, ClipperLib.ClipType.ctDifference)
        : solid),
    );
  }
  return area;
}

// The stroked outline of one SVGLoader path (round joins and caps).
function strokeArea(path: any, width: number): ClipPath[] {
  let offset = new ClipperLib.ClipperOffset();
  for (let subPath of path.subPaths) {
    let points = clipPoints(subPath.getPoints(CURVE_STEPS));
    if (points.length < 2) continue;
    offset.AddPath(
      points,
      ClipperLib.JoinType.jtRound,
      subPath.autoClose
        ? ClipperLib.EndType.etClosedLine
        : ClipperLib.EndType.etOpenRound,
    );
  }
  let out: ClipPath[] = [];
  offset.Execute(out, (width / 2) * CLIP_SCALE);
  return out;
}

// An SVG's own shapes, flattened to one colour with the painter's algorithm:
// each dark fill or stroke adds ink, each light one (white letters, a white
// band) cuts the ink beneath it. A logo drawn only in light colours (made
// for dark backgrounds) is taken whole. Returns undefined when the file has
// no usable shapes — text that was never converted to outlines, or an
// embedded bitmap — so the caller traces it instead.
export function vectorLogo(svgText: string): TracedLogo | undefined {
  // Live text and bitmaps aren't shapes SVGLoader can read; the canvas
  // trace sees them as drawn.
  if (/<(text|image|foreignObject)[\s>]/i.test(svgText)) return undefined;
  let data: any;
  try {
    data = new SVGLoader().parse(svgText);
  } catch {
    return undefined;
  }
  let ink: ClipPath[] = [];
  let everything: ClipPath[] = [];
  for (let path of data.paths) {
    let style = path.userData?.style ?? {};
    if (style.display === 'none' || style.visibility === 'hidden') continue;
    let opacity = Number(style.opacity ?? 1);
    let layers: Array<['ink' | 'paper' | undefined, () => ClipPath[]]> = [
      [
        paintOf(style.fill, opacity * Number(style.fillOpacity ?? 1)),
        () => fillArea(path),
      ],
    ];
    let strokeWidth = Number(style.strokeWidth ?? 1);
    if (strokeWidth > 0)
      layers.push([
        paintOf(style.stroke, opacity * Number(style.strokeOpacity ?? 1)),
        () => strokeArea(path, strokeWidth),
      ]);
    for (let [paint, area] of layers) {
      if (!paint) continue;
      let shape = area();
      if (!shape.length) continue;
      everything.push(...shape);
      ink = clipperRun(
        ink,
        shape,
        paint === 'ink'
          ? ClipperLib.ClipType.ctUnion
          : ClipperLib.ClipType.ctDifference,
      );
    }
  }
  if (!everything.length) return undefined;
  if (!ink.length)
    ink = clipperRun(everything, [], ClipperLib.ClipType.ctUnion);
  let bounds = ClipperLib.Clipper.GetBounds(ink);
  let width = (bounds.right - bounds.left) / CLIP_SCALE;
  let height = (bounds.bottom - bounds.top) / CLIP_SCALE;
  if (width <= 0 || height <= 0) return undefined;
  let scale = VECTOR_SIZE / Math.max(width, height);
  let placed = ink.map((path) =>
    path.map((point) => ({
      X: Math.round((point.X - bounds.left) * scale),
      Y: Math.round((point.Y - bounds.top) * scale),
    })),
  );
  // Specks under ~1 unit² at the plaque scale can't print. Curves keep their
  // sampled shape to 0.15 units; a very detailed logo is simplified harder
  // until its path is light enough to save on the card.
  let d = '';
  let area = 0;
  for (let epsilon of [0.15, 0.4, 1]) {
    let rings = placed
      .filter(
        (path) =>
          Math.abs(ClipperLib.Clipper.Area(path)) > CLIP_SCALE * CLIP_SCALE,
      )
      .map((path) => simplifyRing(path, epsilon * CLIP_SCALE))
      .filter((path) => path.length >= 3);
    area =
      rings.reduce((sum, ring) => sum + ClipperLib.Clipper.Area(ring), 0) /
      (CLIP_SCALE * CLIP_SCALE);
    d = rings
      .map(
        (path) =>
          'M' +
          path
            .map(
              (point) =>
                `${(point.X / CLIP_SCALE).toFixed(1)} ${(point.Y / CLIP_SCALE).toFixed(1)}`,
            )
            .join('L') +
          'Z',
      )
      .join('');
    if (d.length <= MAX_PATH_CHARS) break;
  }
  if (!d || d.length > MAX_PATH_CHARS) return undefined;
  let w = Math.max(1, Math.round(width * scale));
  let h = Math.max(1, Math.round(height * scale));
  return {
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${w} ${h}"><path fill-rule="nonzero" d="${d}"/></svg>`,
    width: w,
    height: h,
    inkShare: Math.min(1, Math.abs(area) / (w * h)),
    method: 'vector',
  };
}

export async function traceLogo(file: Blob): Promise<TracedLogo> {
  if (isSvgFile(file)) {
    let vector = vectorLogo(await file.text());
    if (vector) return vector;
  }
  let image = await loadImage(file);
  let traced = traceAt(image, TRACE_SIZE_PX);
  for (let size of [360, 260]) {
    if (traced.d.length <= MAX_PATH_CHARS) break;
    traced = traceAt(image, size);
  }
  if (!traced.d) throw new Error('No logo shapes found in that image.');
  return {
    svg: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${traced.width} ${traced.height}"><path fill-rule="nonzero" d="${traced.d}"/></svg>`,
    width: traced.width,
    height: traced.height,
    inkShare: traced.inkShare,
    method: 'trace',
  };
}
