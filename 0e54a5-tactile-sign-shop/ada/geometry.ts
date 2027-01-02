// The printable sign: a plate, one raised part (tactile characters, braille
// domes, pictogram, border) and an optional flush inlay for visual-only text,
// one color each. World space is millimeters, x right, y up, z out of the
// plate's face; the plate's back sits on the print bed at z = 0.

// @ts-expect-error esm.sh serves this library without types
import * as THREE from 'https://esm.sh/three@0.160.0';
// @ts-expect-error esm.sh serves this library without types
import { SVGLoader } from 'https://esm.sh/three@0.160.0/examples/jsm/loaders/SVGLoader.js';
// @ts-expect-error esm.sh serves this library without types
import { mergeGeometries } from 'https://esm.sh/three@0.160.0/examples/jsm/utils/BufferGeometryUtils.js';
import {
  Brush,
  Evaluator,
  SUBTRACTION,
  // @ts-expect-error esm.sh serves this library without types
} from 'https://esm.sh/three-bvh-csg@0.0.16?deps=three@0.160.0';
import { glyphShapes, intersectPolygons } from './glyphs';
import { BUILD, logoInk } from './rules';
import { pictogramById } from './pictograms';
import type { PlacedGlyph, SignLayout } from './layout';
import type { SignValues } from './templates';
import type { Sign3MFPart } from '../sign-3mf';

function roundedRect(width: number, height: number, radius: number) {
  let r = Math.max(0, Math.min(radius, width / 2, height / 2));
  let x = -width / 2;
  let y = -height / 2;
  let shape = new THREE.Shape();
  shape.moveTo(x + r, y);
  shape.lineTo(x + width - r, y);
  shape.quadraticCurveTo(x + width, y, x + width, y + r);
  shape.lineTo(x + width, y + height - r);
  shape.quadraticCurveTo(x + width, y + height, x + width - r, y + height);
  shape.lineTo(x + r, y + height);
  shape.quadraticCurveTo(x, y + height, x, y + height - r);
  shape.lineTo(x, y + r);
  shape.quadraticCurveTo(x, y, x + r, y);
  return shape;
}

// A negative scale mirrors the triangles; put their winding back so the
// faces still point outward.
function flipWinding(geometry: any) {
  let g = geometry.index ? geometry.toNonIndexed() : geometry;
  for (let name of Object.keys(g.attributes)) {
    let attr = g.attributes[name];
    let size = attr.itemSize;
    let arr = attr.array;
    for (let t = 0; t < attr.count; t += 3) {
      for (let k = 0; k < size; k++) {
        let a = (t + 1) * size + k;
        let b = (t + 2) * size + k;
        let tmp = arr[a];
        arr[a] = arr[b];
        arr[b] = tmp;
      }
    }
    attr.needsUpdate = true;
  }
  g.computeVertexNormals();
  return g;
}

function nonIndexed(geometry: any) {
  let g = geometry.index ? geometry.toNonIndexed() : geometry;
  for (let name of Object.keys(g.attributes)) {
    if (name !== 'position' && name !== 'normal') g.deleteAttribute(name);
  }
  if (!g.attributes.normal) g.computeVertexNormals();
  return g;
}

function glyphGeometries(
  glyphs: PlacedGlyph[],
  layout: SignLayout,
  depth: number,
  z: number,
) {
  let out: any[] = [];
  for (let glyph of glyphs) {
    let shapes = glyphShapes(glyph.char, glyph.size);
    if (!shapes.length) continue;
    let geometry = new THREE.ExtrudeGeometry(shapes, {
      depth,
      bevelEnabled: false,
      curveSegments: 6,
    });
    geometry.translate(
      glyph.x - layout.width / 2,
      layout.height / 2 - glyph.baseline,
      z,
    );
    out.push(geometry);
  }
  return out;
}

function brailleDot() {
  let r = BUILD.dotBase / 2;
  let h = BUILD.dotHeight;
  let profile = [
    new THREE.Vector2(0, -BUILD.overlap),
    new THREE.Vector2(r, -BUILD.overlap),
    new THREE.Vector2(r, 0),
  ];
  let steps = 8;
  for (let i = 1; i <= steps; i++) {
    let a = (i / steps) * Math.PI * 0.5;
    profile.push(
      new THREE.Vector2(Math.max(r * Math.cos(a), 0.0001), h * Math.sin(a)),
    );
  }
  profile.push(new THREE.Vector2(0, h));
  let geometry = new THREE.LatheGeometry(profile, 18);
  geometry.rotateX(Math.PI / 2);
  return geometry;
}

function pictogramGeometries(layout: SignLayout, depth: number, z: number) {
  let field = layout.pictogram;
  if (!field) return [];
  let picto = pictogramById(field.id);
  if (!picto) return [];
  let parsed = new SVGLoader().parse(picto.svg);
  let [, , vw, vh] = picto.viewBox;
  let scale = field.size / Math.max(vw, vh);
  let out: any[] = [];
  for (let path of parsed.paths) {
    let shapes = SVGLoader.createShapes(path);
    if (!shapes.length) continue;
    let geometry = new THREE.ExtrudeGeometry(shapes, {
      depth,
      bevelEnabled: false,
      curveSegments: 8,
    });
    geometry.scale(scale, -scale, 1);
    geometry = flipWinding(geometry);
    geometry.translate(
      field.x - layout.width / 2,
      layout.height / 2 - field.y,
      z,
    );
    out.push(geometry);
  }
  return out;
}

// Flush inlay decoration: bands (clipped to the plate's corners), rules and
// free SVG paths, all extruded to the inlay depth from `z`.
function accentGeometries(
  layout: SignLayout,
  values: SignValues,
  depth: number,
  z: number,
) {
  let out: any[] = [];
  let W = layout.width;
  let H = layout.height;
  let plate = roundedRect(W, H, values.cornerRadiusMm).getPoints(10);
  for (let a of layout.accents) {
    if (a.kind === 'rect') {
      let x0 = a.x - W / 2;
      let y0 = H / 2 - a.y - a.h;
      let rect = [
        new THREE.Vector2(x0, y0),
        new THREE.Vector2(x0 + a.w, y0),
        new THREE.Vector2(x0 + a.w, y0 + a.h),
        new THREE.Vector2(x0, y0 + a.h),
      ];
      let shapes = a.clipToPlate
        ? intersectPolygons(rect, plate)
        : [new THREE.Shape(rect)];
      if (!shapes.length) continue;
      let g = new THREE.ExtrudeGeometry(shapes, {
        depth,
        bevelEnabled: false,
        curveSegments: 6,
      });
      g.translate(0, 0, z);
      out.push(g);
    } else {
      let [vx, vy, vw, vh] = a.viewBox;
      let parsed = new SVGLoader().parse(
        `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${vx} ${vy} ${vw} ${vh}"><path d="${a.d.replace(/"/g, '')}"/></svg>`,
      );
      let sx = a.w / vw;
      let sy = a.h / vh;
      for (let path of parsed.paths) {
        let shapes = SVGLoader.createShapes(path);
        if (!shapes.length) continue;
        let g = new THREE.ExtrudeGeometry(shapes, {
          depth,
          bevelEnabled: false,
          curveSegments: 8,
        });
        g.translate(-vx, -vy, 0);
        g.scale(sx, -sy, 1);
        g = flipWinding(g);
        g.translate(a.x - W / 2, H / 2 - a.y, z);
        out.push(g);
      }
    }
  }
  return out;
}

// The customer's logo: one traced SVG path fitted into its box.
function logoGeometries(layout: SignLayout, depth: number, z: number) {
  let logo = layout.logo;
  // a logo with no room is left off; the page says why
  if (!logo?.fits) return [];
  let [vx, vy, vw, vh] = logo.viewBox;
  let parsed = new SVGLoader().parse(
    `<svg xmlns="http://www.w3.org/2000/svg" viewBox="${vx} ${vy} ${vw} ${vh}"><path d="${logo.d.replace(/"/g, '')}"/></svg>`,
  );
  let scale = Math.min(logo.w / vw, logo.h / vh);
  let offsetX = logo.x + (logo.w - vw * scale) / 2;
  let offsetY = logo.y + (logo.h - vh * scale) / 2;
  let out: any[] = [];
  for (let path of parsed.paths) {
    let shapes = SVGLoader.createShapes(path);
    if (!shapes.length) continue;
    let g = new THREE.ExtrudeGeometry(shapes, {
      depth,
      bevelEnabled: false,
      curveSegments: 6,
    });
    g.translate(-vx, -vy, 0);
    g.scale(scale, -scale, 1);
    g = flipWinding(g);
    g.translate(offsetX - layout.width / 2, layout.height / 2 - offsetY, z);
    out.push(g);
  }
  return out;
}

function borderGeometry(
  layout: SignLayout,
  values: SignValues,
  depth: number,
  z: number,
) {
  if (!layout.border) return null;
  let { inset, width } = layout.border;
  let r = Math.max(0, values.cornerRadiusMm - inset);
  let outer = roundedRect(
    layout.width - 2 * inset,
    layout.height - 2 * inset,
    r,
  );
  let hole = roundedRect(
    layout.width - 2 * (inset + width),
    layout.height - 2 * (inset + width),
    Math.max(0, r - width),
  );
  outer.holes.push(new THREE.Path(hole.getPoints(8).reverse()));
  let geometry = new THREE.ExtrudeGeometry(outer, {
    depth,
    bevelEnabled: false,
    curveSegments: 8,
  });
  geometry.translate(0, 0, z);
  return geometry;
}

export interface BuiltSign {
  group: any;
  parts: Sign3MFPart[];
  triangles: number;
}

function material(color: string, roughness = 0.8) {
  return new THREE.MeshStandardMaterial({
    color: new THREE.Color(color),
    roughness,
    metalness: 0.02,
  });
}

// preview: skip the CSG cavity cuts (seconds of work) and sit the inlay just
// proud of the face, which looks the same; the print file is built in full.
const PREVIEW_LIFT = 0.02;

export function buildSign(
  values: SignValues,
  layout: SignLayout,
  preview = false,
): BuiltSign {
  let thickness = Math.max(2, values.plateThicknessMm);
  let raised = Math.max(0.8, values.raisedDepthMm);

  // plate, with the visual text's cavity cut out of its face
  let plate: any = new THREE.ExtrudeGeometry(
    roundedRect(layout.width, layout.height, values.cornerRadiusMm),
    { depth: thickness, bevelEnabled: false, curveSegments: 10 },
  );
  // a flush logo is cut into the face like the inlay, in its own color
  let logoPart: any = null;
  let flushLogo = layout.logo?.mode === 'flush';
  let logoDepth = Math.min(BUILD.inlayDepth, thickness - 1);
  let logoCut = flushLogo
    ? logoGeometries(
        layout,
        logoDepth + BUILD.cavityOvertravel * 2,
        thickness - logoDepth,
      )
    : [];

  let inlay: any = null;
  if (logoCut.length && preview) {
    let fill = logoGeometries(
      layout,
      logoDepth,
      thickness - logoDepth + PREVIEW_LIFT,
    );
    if (fill.length) logoPart = mergeGeometries(fill.map(nonIndexed));
  } else if (logoCut.length) {
    let evaluator = new Evaluator();
    evaluator.attributes = ['position', 'normal'];
    let brush = new Brush(nonIndexed(plate));
    brush.updateMatrixWorld();
    let cut = new Brush(mergeGeometries(logoCut.map(nonIndexed)));
    cut.updateMatrixWorld();
    plate = evaluator.evaluate(brush, cut, SUBTRACTION).geometry;
    let fill = logoGeometries(layout, logoDepth, thickness - logoDepth);
    if (fill.length) logoPart = mergeGeometries(fill.map(nonIndexed));
  }
  if (layout.visual.glyphs.length || layout.accents.length) {
    let depth = Math.min(BUILD.inlayDepth, thickness - 1);
    let cavities = [
      ...glyphGeometries(
        layout.visual.glyphs,
        layout,
        depth + BUILD.cavityOvertravel * 2,
        thickness - depth,
      ),
      ...accentGeometries(
        layout,
        values,
        depth + BUILD.cavityOvertravel * 2,
        thickness - depth,
      ),
    ];
    let fills = [
      ...glyphGeometries(
        layout.visual.glyphs,
        layout,
        depth,
        thickness - depth,
      ),
      ...accentGeometries(layout, values, depth, thickness - depth),
    ];
    if (cavities.length && preview) {
      inlay = mergeGeometries(fills.map(nonIndexed));
      inlay.translate(0, 0, PREVIEW_LIFT);
    } else if (cavities.length) {
      let evaluator = new Evaluator();
      evaluator.attributes = ['position', 'normal'];
      let brush = new Brush(nonIndexed(plate));
      brush.updateMatrixWorld();
      let cut = new Brush(mergeGeometries(cavities.map(nonIndexed)));
      cut.updateMatrixWorld();
      plate = evaluator.evaluate(brush, cut, SUBTRACTION).geometry;
      inlay = mergeGeometries(fills.map(nonIndexed));
    }
  }

  // everything tactile is one part, in the raised color
  let z = thickness - BUILD.overlap;
  let raisedParts: any[] = [
    ...glyphGeometries(
      layout.tactile.glyphs,
      layout,
      raised + BUILD.overlap,
      z,
    ),
    ...pictogramGeometries(layout, raised + BUILD.overlap, z),
  ];
  if (layout.logo?.mode === 'raised') {
    let raisedLogo = logoGeometries(layout, raised + BUILD.overlap, z);
    if (raisedLogo.length)
      logoPart = mergeGeometries(raisedLogo.map(nonIndexed));
  }
  let border = borderGeometry(layout, values, raised + BUILD.overlap, z);
  if (border) raisedParts.push(border);
  let dot = nonIndexed(brailleDot());
  for (let d of layout.braille.dots) {
    let g = dot.clone();
    g.translate(d.x - layout.width / 2, layout.height / 2 - d.y, thickness);
    raisedParts.push(g);
  }
  let raisedGeometry = raisedParts.length
    ? mergeGeometries(raisedParts.map(nonIndexed))
    : null;

  let group = new THREE.Group();
  let parts: Sign3MFPart[] = [];
  let add = (
    name: string,
    geometry: any,
    color: string,
    roughness?: number,
  ) => {
    geometry.computeVertexNormals();
    let mesh = new THREE.Mesh(geometry, material(color, roughness));
    mesh.name = name;
    group.add(mesh);
    let root = new THREE.Group();
    root.add(new THREE.Mesh(geometry));
    parts.push({ name, root, color });
  };
  add('Plate', plate, values.backingColor, 0.88);
  if (raisedGeometry) add('Tactile', raisedGeometry, values.raisedColor, 0.72);
  if (inlay) add('Inlay', inlay, values.inlayColor, 0.85);
  if (logoPart) add('Logo', logoPart, logoInk(values), 0.8);

  let triangles = 0;
  group.traverse((o: any) => {
    if (o.isMesh)
      triangles +=
        (o.geometry.index?.count ?? o.geometry.attributes.position.count) / 3;
  });
  return { group, parts, triangles };
}

export function disposeGroup(group: any) {
  group?.traverse((o: any) => {
    if (o.isMesh) {
      o.geometry?.dispose();
      o.material?.dispose?.();
    }
  });
}
