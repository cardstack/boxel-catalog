// Image to 3D: img2threejs's build → render → compare → refine loop, as cards.
// Adapted from https://github.com/img2threejs/img2threejs (Apache-2.0), "The
// Loop": analyse the photo, write a sculpt spec, render it, review it against
// the photo, fix one thing at a time, stop when it passes or after N rounds.
//
// Sculptor   picture (+ last round's critique) → a parts list (JSON shapes)
// Render     parts list → a picture of the model from the photo's angle
// Critic     photo + render → a score, one focus and the fixes; "passed"
// Rounds     every round's render and score, and the best model, spinning
// AdaptedFrom where a process came from, pinned to a commit, with a check
//            for what changed upstream since
//
// The model is a parts list. The side branch (Code Sculptor) is the riskier
// version, closer to img2threejs itself: the AI writes Three.js code. That
// code only ever runs inside a walled-off Web Worker (no page, no storage, no
// network, a time limit), and only the finished scene comes back as data.
// A third branch (Babylon Sculptor) writes Babylon.js code instead, walled off
// the same way; its meshes come back as data and are drawn the same way, so
// all three branches are scored like with like.
// Forge does all three from one card: a Method dropdown (parts list, Three.js
// or Babylon.js code) and an AI dropdown (which model writes it).
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import LLMModelField from '@cardstack/base/llm-model';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import DateField from '@cardstack/base/date';
import BooleanField from '@cardstack/base/boolean';
import ImageDef from '@cardstack/base/image-file-def';
import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { modifier } from 'ember-modifier';
import { eq, formatDateTime } from '@cardstack/boxel-ui/helpers';
import BoxIcon from '@cardstack/boxel-icons/box';
import HammerIcon from '@cardstack/boxel-icons/hammer';
import CameraIcon from '@cardstack/boxel-icons/camera';
import GitIcon from '@cardstack/boxel-icons/git-branch';
import SendRequestViaProxyCommand from '@cardstack/boxel-host/tools/send-request-via-proxy';
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import {
  toDataUrl,
  compressDataUrl,
  parseDataUrl,
} from '@cardstack/catalog/6a076d-ai-image-generator/helpers/image';
// @ts-expect-error the host loads this from esm.sh; the catalog type check can't resolve URL imports
import * as THREE from 'https://esm.sh/three@0.160.0';
// @ts-expect-error the host loads this from esm.sh too
import { GLTFExporter } from 'https://esm.sh/three@0.160.0/examples/jsm/exporters/GLTFExporter.js';

// ---- the parts list ---------------------------------------------------------

export type Part = {
  name: string;
  shape: string;
  size: number[];
  at: number[];
  turn?: number[];
  color?: string;
  shine?: number;
  metal?: number;
};
export type Sculpt = {
  subject?: string;
  view?: { azimuth?: number; elevation?: number };
  parts: Part[];
};

export const SHAPES = [
  'box',
  'sphere',
  'dome',
  'cylinder',
  'cone',
  'torus',
  'capsule',
];

const num = (v: unknown, d = 0) =>
  typeof v === 'number' && Number.isFinite(v) ? v : d;
const vec = (v: unknown, d: number) => {
  const a = Array.isArray(v) ? v : [];
  return [0, 1, 2].map((i) => Math.max(-50, Math.min(50, num(a[i], d))));
};
const hex = (c: unknown) =>
  typeof c === 'string' && /^#[0-9a-f]{3}([0-9a-f]{3})?$/i.test(c.trim())
    ? c.trim()
    : '#9aa0a6';

// read a parts list (tolerant: a model's JSON, a code fence, or nothing)
export function parseSculpt(text: string | null | undefined): Sculpt {
  if (!text) return { parts: [] };
  try {
    const raw = JSON.parse(
      String(text).replace(/^```(?:json)?\s*|\s*```$/g, ''),
    );
    const parts = (Array.isArray(raw?.parts) ? raw.parts : [])
      .slice(0, 80)
      .map((p: any, i: number) => ({
        name: String(p?.name ?? `part ${i + 1}`).slice(0, 40),
        shape: SHAPES.includes(p?.shape) ? p.shape : 'box',
        size: vec(p?.size, 1).map((n) => Math.max(0.01, Math.abs(n))),
        at: vec(p?.at, 0),
        turn: vec(p?.turn, 0),
        color: hex(p?.color),
        shine: Math.max(0, Math.min(1, num(p?.shine, 0.3))),
        metal: Math.max(0, Math.min(1, num(p?.metal, 0))),
      }));
    return {
      subject: typeof raw?.subject === 'string' ? raw.subject : undefined,
      view: {
        azimuth: num(raw?.view?.azimuth, 30),
        elevation: num(raw?.view?.elevation, 15),
      },
      parts,
    };
  } catch {
    return { parts: [] };
  }
}

function geometryFor(shape: string) {
  switch (shape) {
    case 'sphere':
      return new THREE.SphereGeometry(0.5, 32, 20);
    case 'dome':
      return new THREE.SphereGeometry(
        0.5,
        32,
        12,
        0,
        Math.PI * 2,
        0,
        Math.PI / 2,
      );
    case 'cylinder':
      return new THREE.CylinderGeometry(0.5, 0.5, 1, 36);
    case 'cone':
      return new THREE.ConeGeometry(0.5, 1, 36);
    case 'torus':
      return new THREE.TorusGeometry(0.4, 0.1, 16, 48);
    case 'capsule':
      return new THREE.CapsuleGeometry(0.25, 0.5, 8, 20);
    default:
      return new THREE.BoxGeometry(1, 1, 1);
  }
}

// the parts as a Three.js group, centred and scaled to about 2 units
export function buildModel(sculpt: Sculpt) {
  const group = new THREE.Group();
  for (const p of sculpt.parts) {
    const mesh = new THREE.Mesh(
      geometryFor(p.shape),
      new THREE.MeshStandardMaterial({
        color: p.color,
        roughness: 1 - (p.shine ?? 0.3),
        metalness: p.metal ?? 0,
      }),
    );
    const k = p.shape === 'capsule' ? [2, 1, 2] : [1, 1, 1];
    mesh.scale.set(p.size[0] * k[0], p.size[1] * k[1], p.size[2] * k[2]);
    mesh.position.set(p.at[0], p.at[1], p.at[2]);
    const t = (p.turn ?? [0, 0, 0]).map((d) => (d * Math.PI) / 180);
    mesh.rotation.set(t[0], t[1], t[2]);
    mesh.name = p.name;
    group.add(mesh);
  }
  return fitModel(group);
}

// centre a model and scale it to about 2 units, inside a holder
function fitModel(group: THREE.Object3D) {
  const box = new THREE.Box3().setFromObject(group);
  if (!box.isEmpty()) {
    const size = box.getSize(new THREE.Vector3());
    const centre = box.getCenter(new THREE.Vector3());
    const s = 2 / Math.max(size.x, size.y, size.z, 0.001);
    group.scale.setScalar(s);
    group.position.set(-centre.x * s, -centre.y * s, -centre.z * s);
  }
  const holder = new THREE.Group();
  holder.add(group);
  return holder;
}

// ---- the code version ----------------------------------------------------------

// code models start with this line, so every card can tell code from a parts
// list, and Three.js code from Babylon.js code
export const CODE_MARK = '// three.js';
export const BABYLON_MARK = '// babylon.js';
export type CodeLib = 'three' | 'babylon';
export function codeLib(text: string | null | undefined): CodeLib | null {
  const t = (text ?? '').trimStart();
  if (t.startsWith(CODE_MARK)) return 'three';
  if (t.startsWith(BABYLON_MARK)) return 'babylon';
  return null;
}
export const isCode = (text: string | null | undefined) =>
  codeLib(text) !== null;
const MARK_LINE = /^\s*\/\/ (?:three|babylon)\.js[^\n]*\n?/;
export function viewOf(text: string | null | undefined) {
  if (isCode(text)) {
    const m = (text ?? '').match(
      /^\s*\/\/ (?:three|babylon)\.js · view (-?[\d.]+) (-?[\d.]+)/,
    );
    return { azimuth: m ? Number(m[1]) : 30, elevation: m ? Number(m[2]) : 15 };
  }
  const v = parseSculpt(text).view;
  return { azimuth: v?.azimuth ?? 30, elevation: v?.elevation ?? 15 };
}

// The worker: it loads three, then takes away every way out (network,
// storage, other scripts) before it runs anything. It never sees the page.
const SANDBOX = `import * as THREE from 'https://esm.sh/three@0.160.0';
for (const k of ['fetch', 'XMLHttpRequest', 'WebSocket', 'EventSource', 'importScripts', 'indexedDB', 'caches', 'BroadcastChannel', 'Worker', 'SharedWorker', 'navigator', 'location']) {
  try { Object.defineProperty(self, k, { value: undefined, configurable: false, writable: false }); } catch (e) {}
}
self.onmessage = (e) => {
  try {
    const obj = new Function('THREE', e.data)(THREE);
    if (!obj || !obj.isObject3D) throw new Error('the code must return a THREE.Group or THREE.Mesh');
    let n = 0;
    obj.traverse(() => n++);
    if (n > 4000) throw new Error('too many objects (' + n + '); keep it under 4000');
    // work out every part's placement now: toJSON sends each part's matrix,
    // which three only computes when something renders or measures the scene
    obj.updateMatrixWorld(true);
    // send the finished vertices, not the recipe: a recipe rebuilt on the other
    // side forgets anything done to the geometry afterwards (center, translate)
    const flat = new Map();
    obj.traverse((o) => {
      if (!o.geometry || o.geometry.type === 'BufferGeometry') return;
      let g = flat.get(o.geometry.uuid);
      if (!g) {
        g = new THREE.BufferGeometry().copy(o.geometry);
        flat.set(o.geometry.uuid, g);
      }
      o.geometry = g;
    });
    self.postMessage({ ok: true, json: obj.toJSON() });
  } catch (err) {
    self.postMessage({ ok: false, error: String((err && err.message) || err).slice(0, 400) });
  }
};
self.postMessage({ ready: true });`;

// The Babylon.js worker, walled off the same way. Babylon only ships as one
// classic script, so this worker loads it with importScripts, makes a
// canvas-free engine, and then removes importScripts with everything else.
// It sends back each mesh's finished vertices in world space, with its colour,
// and the page draws them with the same renderer as the other branches, so the
// Critic compares like with like.
const BABYLON_SANDBOX = `importScripts('https://cdn.jsdelivr.net/npm/earcut@2.2.4/dist/earcut.min.js', 'https://cdn.jsdelivr.net/npm/babylonjs@9.40.0/babylon.js');
const engine = new BABYLON.NullEngine();
for (const k of ['fetch', 'XMLHttpRequest', 'WebSocket', 'EventSource', 'importScripts', 'indexedDB', 'caches', 'BroadcastChannel', 'Worker', 'SharedWorker', 'navigator', 'location']) {
  try { Object.defineProperty(self, k, { value: undefined, configurable: false, writable: false }); } catch (e) {}
}
const colorOf = (m) => {
  const c = m && (m.albedoColor || m.baseColor || m.diffuseColor);
  return c ? [c.r, c.g, c.b] : [0.6, 0.62, 0.65];
};
self.onmessage = (e) => {
  let scene;
  try {
    scene = new BABYLON.Scene(engine);
    scene.useRightHandedSystem = true;
    const out = new Function('BABYLON', 'scene', e.data)(BABYLON, scene);
    if (!out || !(out instanceof BABYLON.Node)) throw new Error('the code must return a BABYLON.TransformNode or Mesh');
    const meshes = [out, ...out.getChildMeshes(false)].filter((m) => m instanceof BABYLON.AbstractMesh);
    if (meshes.length > 4000) throw new Error('too many meshes (' + meshes.length + '); keep it under 4000');
    out.computeWorldMatrix(true);
    const parts = [], transfer = [];
    let verts = 0;
    for (const m of meshes) {
      if (!m.isEnabled() || !m.isVisible) continue;
      const wm = m.computeWorldMatrix(true);
      const pos = m.getVerticesData(BABYLON.VertexBuffer.PositionKind);
      if (!pos || !pos.length) continue;
      const idx = m.getIndices();
      const nor = m.getVerticesData(BABYLON.VertexBuffer.NormalKind);
      const col = m.getVerticesData(BABYLON.VertexBuffer.ColorKind);
      verts += pos.length / 3;
      if (verts > 600000) throw new Error('too many vertices; keep the model under 600,000');
      const p = new Float32Array(pos.length), n = nor ? new Float32Array(nor.length) : null;
      const v = BABYLON.Vector3.Zero(), r = BABYLON.Vector3.Zero();
      // normals move with the inverse transpose, so stretched and mirrored parts stay lit right
      const nm = wm.clone().invert().transpose();
      for (let i = 0; i < pos.length; i += 3) {
        BABYLON.Vector3.TransformCoordinatesFromFloatsToRef(pos[i], pos[i + 1], pos[i + 2], wm, r);
        p[i] = r.x; p[i + 1] = r.y; p[i + 2] = r.z;
        if (n) {
          BABYLON.Vector3.TransformNormalFromFloatsToRef(nor[i], nor[i + 1], nor[i + 2], nm, v);
          v.normalize(); n[i] = v.x; n[i + 1] = v.y; n[i + 2] = v.z;
        }
      }
      // Babylon winds triangles the other way round from Three, and mirroring
      // flips them again: turn each triangle so its front agrees with its normals
      const tri = idx && idx.length ? Uint32Array.from(idx) : Uint32Array.from({ length: pos.length / 3 }, (_, k) => k);
      if (n) {
        for (let t = 0; t + 2 < tri.length; t += 3) {
          const a = tri[t] * 3, b = tri[t + 1] * 3, c = tri[t + 2] * 3;
          const ux = p[b] - p[a], uy = p[b + 1] - p[a + 1], uz = p[b + 2] - p[a + 2];
          const wx = p[c] - p[a], wy = p[c + 1] - p[a + 1], wz = p[c + 2] - p[a + 2];
          const fx = uy * wz - uz * wy, fy = uz * wx - ux * wz, fz = ux * wy - uy * wx;
          const sx = n[a] + n[b] + n[c], sy = n[a + 1] + n[b + 1] + n[c + 1], sz = n[a + 2] + n[b + 2] + n[c + 2];
          if (fx * sx + fy * sy + fz * sz < 0) { const k = tri[t + 1]; tri[t + 1] = tri[t + 2]; tri[t + 2] = k; }
        }
      }
      const mat = m.material;
      const em = mat && mat.emissiveColor;
      const part = {
        name: m.name, position: p, normal: n,
        index: tri,
        color: col ? Float32Array.from(col) : null, colorSize: col ? Math.round(col.length / (pos.length / 3)) : 0,
        material: {
          color: colorOf(mat),
          metalness: mat && typeof mat.metallic === 'number' ? mat.metallic : 0,
          roughness: mat && typeof mat.roughness === 'number' ? mat.roughness : 0.6,
          emissive: em ? [em.r, em.g, em.b] : [0, 0, 0],
          opacity: mat && typeof mat.alpha === 'number' ? mat.alpha : 1,
        },
      };
      parts.push(part);
      for (const a of [part.position, part.normal, part.index, part.color]) if (a) transfer.push(a.buffer);
    }
    if (!parts.length) throw new Error('the model has no visible meshes');
    self.postMessage({ ok: true, parts }, transfer);
  } catch (err) {
    self.postMessage({ ok: false, error: String((err && err.message) || err).slice(0, 400) });
  } finally {
    try { scene && scene.dispose(); } catch (e) {}
  }
};
self.postMessage({ ready: true });`;

// the last few models built, newest last: opening the same model again is
// instant, and older ones are let go so their meshes don't pile up
const builtCode = new Map<string, any>();
const BUILT_KEEP = 8;
export function runCode(code: string, timeoutMs = 12000): Promise<any> {
  if (builtCode.has(code)) {
    const hit = builtCode.get(code);
    builtCode.delete(code);
    builtCode.set(code, hit);
    return Promise.resolve(hit);
  }
  const lib = codeLib(code) ?? 'three';
  const allowed = lib === 'babylon' ? 'BABYLON and scene' : 'THREE';
  // network/storage-free code only: a dynamic import could still fetch
  if (/\bimport\s*\(|\beval\b|\bglobalThis\b|\bself\b|postMessage/.test(code)) {
    return Promise.reject(
      new Error(
        `the code reaches outside the model (import, eval, self or postMessage); only ${allowed} are allowed`,
      ),
    );
  }
  return new Promise((resolve, reject) => {
    const src = lib === 'babylon' ? BABYLON_SANDBOX : SANDBOX;
    const blob = URL.createObjectURL(
      new Blob([src], { type: 'text/javascript' }),
    );
    let w: Worker;
    try {
      // the page's own Worker: inside a card module the name can be a stand-in
      const RealWorker = (globalThis as any).Worker as typeof Worker;
      w = new RealWorker(blob, {
        type: lib === 'babylon' ? 'classic' : 'module',
      });
      if (typeof w?.postMessage !== 'function') throw new Error('no worker');
    } catch {
      URL.revokeObjectURL(blob);
      reject(
        new Error('this browser can’t run the code safely, so it won’t run it'),
      );
      return;
    }
    let timer: ReturnType<typeof setTimeout>;
    const done = () => {
      clearTimeout(timer);
      w.terminate();
      URL.revokeObjectURL(blob);
    };
    // loading the library gets its own, longer limit; the code's clock starts
    // once the worker says it's ready
    timer = setTimeout(() => {
      done();
      reject(new Error(`the 3D library didn’t load within 45s`));
    }, 45000);
    w.onerror = (e) => {
      done();
      reject(new Error(e.message || 'the code failed to start'));
    };
    w.onmessage = (e: MessageEvent) => {
      if (e.data?.ready) {
        clearTimeout(timer);
        timer = setTimeout(() => {
          done();
          reject(
            new Error(
              `the code took longer than ${timeoutMs / 1000}s and was stopped`,
            ),
          );
        }, timeoutMs);
        w.postMessage(code.replace(MARK_LINE, ''));
        return;
      }
      done();
      if (!e.data?.ok) {
        reject(
          new Error(`the code failed: ${e.data?.error ?? 'unknown error'}`),
        );
        return;
      }
      const result = lib === 'babylon' ? e.data.parts : e.data.json;
      builtCode.set(code, result);
      while (builtCode.size > BUILT_KEEP)
        builtCode.delete(builtCode.keys().next().value as string);
      resolve(result);
    };
  });
}
// Babylon's meshes, as Three.js meshes. Colours in Babylon code are written as
// sRGB (Color3.FromHexString), so they're read as sRGB here. Both sides of
// every face are drawn: Babylon and Three wind triangles in opposite directions.
function meshesFrom(parts: any[]) {
  const group = new THREE.Group();
  for (const p of parts ?? []) {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(p.position, 3));
    if (p.index) g.setIndex(new THREE.BufferAttribute(p.index, 1));
    if (p.normal)
      g.setAttribute('normal', new THREE.BufferAttribute(p.normal, 3));
    else g.computeVertexNormals();
    const count = p.position.length / 3;
    if (p.color && p.colorSize >= 3) {
      const c = new Float32Array(count * 3);
      const tmp = new THREE.Color();
      for (let i = 0; i < count; i++) {
        tmp.setRGB(
          p.color[i * p.colorSize],
          p.color[i * p.colorSize + 1],
          p.color[i * p.colorSize + 2],
          THREE.SRGBColorSpace,
        );
        c[i * 3] = tmp.r;
        c[i * 3 + 1] = tmp.g;
        c[i * 3 + 2] = tmp.b;
      }
      g.setAttribute('color', new THREE.BufferAttribute(c, 3));
    }
    const m = p.material ?? {};
    const rgb = (a: number[] | undefined, d: number[]) =>
      new THREE.Color().setRGB(
        ...((a ?? d) as [number, number, number]),
        THREE.SRGBColorSpace,
      );
    const opacity = Math.max(0, Math.min(1, m.opacity ?? 1));
    const mesh = new THREE.Mesh(
      g,
      new THREE.MeshStandardMaterial({
        color: rgb(m.color, [0.6, 0.62, 0.65]),
        emissive: rgb(m.emissive, [0, 0, 0]),
        metalness: Math.max(0, Math.min(1, m.metalness ?? 0)),
        roughness: Math.max(0, Math.min(1, m.roughness ?? 0.6)),
        vertexColors: !!g.getAttribute('color'),
        transparent: opacity < 1,
        opacity,
        side: THREE.DoubleSide,
      }),
    );
    mesh.name = String(p.name ?? '');
    group.add(mesh);
  }
  return group;
}
// the scene as data, rebuilt here: pictures are dropped so nothing is fetched
function sceneFrom(json: any) {
  const j = { ...json, images: [], textures: [] };
  j.materials = (json.materials ?? []).map((m: any) => {
    const c: any = {};
    for (const [k, v] of Object.entries(m)) if (!/map$/i.test(k)) c[k] = v;
    return c;
  });
  return new THREE.ObjectLoader().parse(j);
}
// a parts list or code, as a model ready for the stage
export async function modelFor(text: string | null | undefined) {
  const lib = codeLib(text);
  if (lib === 'babylon') return fitModel(meshesFrom(await runCode(text!)));
  if (lib === 'three') return fitModel(sceneFrom(await runCode(text!)));
  return buildModel(parseSculpt(text));
}

// the model as a .glb file (binary glTF), for Blender, Unity, Godot, three.js,
// Babylon and 3D viewers: meshes and materials, no lights or floor
export async function glbOf(
  text: string | null | undefined,
): Promise<ArrayBuffer> {
  const model = await modelFor(text);
  const out = await new GLTFExporter().parseAsync(model, { binary: true });
  dispose(model);
  return out as ArrayBuffer;
}
// a file name from the model's first comment line ("// wooden toy robot")
export function glbName(text: string | null | undefined) {
  const line = (text ?? '')
    .split('\n')
    .map((l) => l.trim())
    .find((l) => l.startsWith('//') && !/^\/\/\s*(three|babylon)\.js/i.test(l));
  // a parts list names itself in its "subject"; code in its first comment
  let subject = '';
  if (!line) {
    try {
      subject = String(JSON.parse(text ?? '').subject ?? '');
    } catch {
      subject = '';
    }
  }
  const slug = (line ?? subject)
    .replace(/^\/\/\s*/, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 48);
  return `${slug || 'model'}.glb`;
}

function stageFor(model: THREE.Object3D) {
  const scene = new THREE.Scene();
  scene.add(new THREE.HemisphereLight(0xffffff, 0x6b6257, 1.6));
  const key = new THREE.DirectionalLight(0xffffff, 2.2);
  key.position.set(3, 5, 4);
  scene.add(key);
  const rim = new THREE.DirectionalLight(0xffffff, 0.7);
  rim.position.set(-4, 2, -3);
  scene.add(rim);
  const floor = new THREE.Mesh(
    new THREE.CircleGeometry(1.6, 48),
    new THREE.MeshStandardMaterial({ color: 0xd9d4cc, roughness: 1 }),
  );
  floor.rotation.x = -Math.PI / 2;
  floor.position.y = -1.02;
  scene.add(floor);
  scene.add(model);
  return scene;
}
function aim(cam: THREE.PerspectiveCamera, azimuth: number, elevation: number) {
  const a = (azimuth * Math.PI) / 180;
  const e = (elevation * Math.PI) / 180;
  const d = 5.4;
  cam.position.set(
    Math.sin(a) * Math.cos(e) * d,
    Math.sin(e) * d,
    Math.cos(a) * Math.cos(e) * d,
  );
  cam.lookAt(0, 0, 0);
}
function dispose(scene: THREE.Object3D) {
  scene.traverse((o: any) => {
    o.geometry?.dispose?.();
    o.material?.dispose?.();
  });
}

// one picture of the model from the photo's angle (or another), as a data URL
export function snapshot(
  sculpt: Sculpt,
  azimuth?: number,
  elevation?: number,
  size = 640,
) {
  return snapshotOf(
    buildModel(sculpt),
    azimuth ?? sculpt.view?.azimuth ?? 30,
    elevation ?? sculpt.view?.elevation ?? 15,
    size,
  );
}
// the same, for a parts list or code
export async function snapshotText(text: string, size = 640) {
  const v = viewOf(text);
  return snapshotOf(await modelFor(text), v.azimuth, v.elevation, size);
}
function snapshotOf(
  model: THREE.Object3D,
  azimuth: number,
  elevation: number,
  size: number,
) {
  const canvas = document.createElement('canvas');
  canvas.width = size;
  canvas.height = size;
  const renderer = new THREE.WebGLRenderer({
    canvas,
    antialias: true,
    preserveDrawingBuffer: true,
  });
  renderer.setClearColor(0xeceae6, 1);
  const scene = stageFor(model);
  const cam = new THREE.PerspectiveCamera(32, 1, 0.1, 100);
  aim(cam, azimuth, elevation);
  renderer.render(scene, cam);
  const url = canvas.toDataURL('image/png');
  dispose(scene);
  renderer.dispose();
  return url;
}

// a live, slowly turning view of a parts list
interface ViewerSig {
  Args: { parts?: string | null; still?: boolean };
}
export class ModelViewer extends GlimmerComponent<ViewerSig> {
  @tracked noGl = false;
  @tracked failed = '';
  mount = modifier(
    (
      el: HTMLCanvasElement,
      [parts, still]: [string | null | undefined, boolean | undefined],
    ) => {
      let renderer: THREE.WebGLRenderer;
      try {
        renderer = new THREE.WebGLRenderer({
          canvas: el,
          antialias: true,
          alpha: true,
        });
      } catch {
        this.noGl = true;
        return;
      }
      let scene: THREE.Scene | null = null;
      const cam = new THREE.PerspectiveCamera(32, 1, 0.1, 100);
      const { azimuth: az0, elevation: el0 } = viewOf(parts);
      const t0 = performance.now();
      let raf = 0;
      let stopped = false;
      // a code model is built in the worker first, so it arrives a moment later
      modelFor(parts).then(
        (m) => {
          if (stopped) return;
          scene = stageFor(m);
          raf = requestAnimationFrame(frame);
        },
        (e) => {
          if (!stopped) this.failed = String(e?.message ?? e);
        },
      );
      const frame = () => {
        if (stopped || !scene) return;
        const w = el.clientWidth || 300;
        const h = el.clientHeight || 300;
        if (el.width !== Math.round(w * devicePixelRatio)) {
          renderer.setPixelRatio(devicePixelRatio);
          renderer.setSize(w, h, false);
          cam.aspect = w / h;
          cam.updateProjectionMatrix();
        }
        aim(
          cam,
          still ? az0 : az0 + ((performance.now() - t0) / 1000) * 24,
          el0,
        );
        renderer.render(scene, cam);
        if (!still) raf = requestAnimationFrame(frame);
      };
      return () => {
        stopped = true;
        cancelAnimationFrame(raf);
        if (scene) dispose(scene);
        renderer.dispose();
      };
    },
  );
  get count() {
    return isCode(this.args.parts)
      ? 1
      : parseSculpt(this.args.parts).parts.length;
  }
  @tracked exporting = false;
  exportGlb = async (ev: Event) => {
    ev.stopPropagation();
    this.exporting = true;
    this.failed = '';
    try {
      const buf = await glbOf(this.args.parts);
      const url = URL.createObjectURL(
        new Blob([buf], { type: 'model/gltf-binary' }),
      );
      const a = document.createElement('a');
      a.href = url;
      a.download = glbName(this.args.parts);
      a.click();
      setTimeout(() => URL.revokeObjectURL(url), 4000);
    } catch (e: any) {
      this.failed = `Couldn’t export: ${String(e?.message ?? e).slice(0, 120)}`;
    } finally {
      this.exporting = false;
    }
  };
  <template>
    <div class='viewer'>
      {{#if this.count}}
        <canvas class='viewer-canvas' {{this.mount @parts @still}}></canvas>
        {{#if this.noGl}}<p class='viewer-empty'>This browser can’t show 3D
            here.</p>{{/if}}
        {{#if this.failed}}<p class='viewer-empty'>{{this.failed}}</p>{{/if}}
        {{#unless @still}}
          <button
            type='button'
            class='viewer-export'
            title='Download the model as a .glb file (opens in Blender, Unity, Godot, three.js, Babylon)'
            disabled={{this.exporting}}
            data-model-export
            {{on 'click' this.exportGlb}}
          >{{if this.exporting 'Exporting…' '⤓ .glb'}}</button>
        {{/unless}}
      {{else}}
        <p class='viewer-empty'>No model yet</p>
      {{/if}}
    </div>
    <style scoped>
      .viewer {
        position: relative;
        width: 100%;
        aspect-ratio: 1;
        border-radius: 10px;
        background: radial-gradient(circle at 50% 40%, #f6f4f0, #d9d4cc);
        overflow: hidden;
      }
      .viewer-canvas {
        width: 100%;
        height: 100%;
        display: block;
      }
      .viewer-export {
        position: absolute;
        top: 8px;
        right: 8px;
        padding: 3px 9px;
        border: 1px solid rgba(43, 38, 34, 0.25);
        border-radius: 999px;
        background: rgba(255, 255, 255, 0.85);
        color: #2b2622;
        font:
          600 11px Inter,
          system-ui,
          sans-serif;
        cursor: pointer;
      }
      .viewer-export:hover {
        background: #fff;
      }
      .viewer-export:disabled {
        opacity: 0.6;
        cursor: progress;
      }
      .viewer-empty {
        position: absolute;
        inset: 0;
        display: grid;
        place-items: center;
        margin: 0;
        color: #6b6257;
        font-size: 13px;
      }
    </style>
  </template>
}

// ---- talking to the AI --------------------------------------------------------

type Env = {
  commandContext: any;
  store: any;
  round?: number;
  rounds?: number;
  say?: (t: string) => void;
};

const VISION_MODELS = [
  'google/gemini-3.8-flash',
  'anthropic/claude-haiku-5.5',
  'google/gemini-3.5-flash-lite',
];

// meta, if given, gets the model that actually answered (a backup may stand in)
async function askJson(
  env: Env,
  system: string,
  content: any[],
  model?: string,
  meta?: { model?: string },
) {
  const models = model
    ? [model, ...VISION_MODELS.filter((m) => m !== model)].slice(0, 3)
    : VISION_MODELS;
  if (!env.commandContext)
    throw new Error('this view can’t reach the AI; run it from its workspace');
  const result: any = await new SendRequestViaProxyCommand(
    env.commandContext,
  ).execute({
    url: 'https://openrouter.ai/api/v1/chat/completions',
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Title': 'Card Cascade Image to 3D',
    },
    requestBody: JSON.stringify({
      model: models[0],
      models,
      response_format: { type: 'json_object' },
      temperature: 0.4,
      messages: [
        { role: 'system', content: system },
        { role: 'user', content },
      ],
    }),
  } as any);
  const res = result?.response ?? result;
  if (!(res?.ok ?? true)) throw new Error(`the AI said ${res?.status ?? '?'}`);
  const data =
    typeof res.json === 'function' ? await res.json() : JSON.parse(result.body);
  // the board counts this step's tokens and cost from the reply
  (env as any)?.usage?.(data);
  if (meta) meta.model = String(data?.model ?? models[0]);
  const text = String(data?.choices?.[0]?.message?.content ?? '');
  const json = text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1);
  try {
    return JSON.parse(json);
  } catch {
    throw new Error(data?.error?.message ?? 'the AI’s answer wasn’t readable');
  }
}

// a picture the AI can see: the image's file, as a small data URL
const seen = new Map<string, string>();
async function pictureOf(img: any) {
  const url: string = img?.url ?? img?.id ?? '';
  if (!url) return '';
  if (seen.has(url)) return seen.get(url)!;
  const data = await toDataUrl(url);
  const small = (await compressDataUrl(data, 400 * 1024)) ?? data;
  seen.set(url, small);
  return small;
}

async function saveImage(
  card: CardDef,
  env: Env,
  path: string,
  dataUrl: string,
) {
  // @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
  const here = import.meta.url;
  const realm = (card as any)[realmURL]?.href ?? new URL('../', here).href;
  const { base64Content } = parseDataUrl(dataUrl);
  const file: any = await new WriteBinaryFileCommand(
    env.commandContext,
  ).execute({
    path,
    realm,
    base64Content,
    useNonConflictingFilename: true,
  } as any);
  const href: string = file?.fileIdentifier ?? '';
  let img: any;
  for (let i = 0; i < 8 && (!img || img.type === 'error'); i++) {
    img = await env.store?.get?.(href);
    if (!img || img.type === 'error')
      await new Promise((r) => setTimeout(r, 900));
  }
  if (!img || img.type === 'error')
    throw new Error('the picture was saved but wouldn’t load');
  seen.set(img.url ?? href, dataUrl);
  return img;
}

async function saveCard(card: CardDef, commandContext: any) {
  const realm = (card as any)[realmURL]?.href;
  if (commandContext && realm)
    await new SaveCardCommand(commandContext).execute({ card, realm } as any);
}

const slug = (s: string) =>
  (s ?? '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 32) || 'model';

// ---- Sculptor -------------------------------------------------------------------

const SCULPT_RULES = `You rebuild objects from a photo as a list of simple 3D shapes (img2threejs-style procedural modelling).
Work macro → meso → micro: first the big masses that make the silhouette, then the parts that give it identity, then a few small details.
Units: the whole object is about 2 units tall or wide. y is up, the object's front faces +z. Parts may overlap.
Shapes: box, sphere (an ellipsoid when sizes differ), dome (the top half of a sphere), cylinder (upright), cone (point up), torus (a ring in the x-y plane), capsule (upright).
Each part: {"name": short and stable, "shape", "size": [x,y,z] full extents, "at": [x,y,z] centre, "turn": [x,y,z] degrees, "color": "#rrggbb", "shine": 0-1, "metal": 0-1}.
Also give "view": {"azimuth", "elevation"} in degrees: where the camera was for the photo (azimuth 0 = straight at the front, 90 = from the object's right side).
Use 8 to 40 parts. Answer with JSON only: {"subject": "...", "view": {...}, "parts": [...], "notes": "one sentence: what you built or changed"}.`;

export class Sculptor extends CardDef {
  static displayName = 'Sculptor';
  static icon = BoxIcon;
  static prefersWideFormat = true;

  // what the object is (the prompt that made the picture)
  @field subject = contains(TextAreaField);
  // the picture to rebuild
  @field reference = linksTo(ImageDef);
  // last round's critique (a loop brings it back)
  @field feedback = contains(TextAreaField);
  // the model: a parts list (JSON)
  @field parts = contains(TextAreaField);
  // what this round built or changed
  @field notes = contains(StringField);
  @field round = contains(NumberField);
  // who wrote the parts: the AI, or the agent taking a round by hand
  @field by = contains(StringField);
  // the agent wrote these parts: use them for the next round instead of asking the AI
  @field agentTurn = contains(BooleanField);
  static cascadeHide = ['round', 'by', 'agentTurn'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['subject', 'reference'];
  // what round 2 on goes on from (in a "for each" frame, kept per thing)
  static cascadeCarries = ['parts'];

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Sculptor) {
      return 'Sculptor';
    },
  });

  get partCount() {
    return parseSculpt(this.parts).parts.length;
  }

  cascadeSummary() {
    return this.partCount
      ? `${this.partCount} parts${this.by === 'agent' ? ' (by the agent)' : ''}`
      : '';
  }

  async cascadeRun(env: Env) {
    const round = env.round ?? 1;
    this.round = round;
    if (this.agentTurn && this.partCount) {
      this.agentTurn = false;
      this.by = 'agent';
      env.say?.('Using the parts the agent wrote for this round.');
      return;
    }
    if (!this.reference) throw new Error('there’s no picture to rebuild');
    const photo = await pictureOf(this.reference);
    const fresh = round === 1 || !this.partCount;
    const text = fresh
      ? `Rebuild this object as parts. It is: ${this.subject || 'the object in the photo'}.`
      : `Here is the current model and a critique of it, compared with the photo. Make the changes the critique asks for, in its focus area only (one correction group per round). Keep the other parts and their names as they are. Return the whole list.\n\nCRITIQUE:\n${this.feedback || '(none)'}\n\nCURRENT MODEL:\n${this.parts}`;
    const content: any[] = [
      {
        type: 'text',
        text: fresh
          ? text
          : `${text}\n\nFirst image: the PHOTO. Second image: the CURRENT MODEL, rendered from the same angle. Compare them yourself too.`,
      },
      { type: 'image_url', image_url: { url: photo } },
    ];
    // from round 2 on, it also sees what it built (as img2threejs's review sheet does)
    if (!fresh) {
      try {
        content.push({
          type: 'image_url',
          image_url: {
            url: snapshot(parseSculpt(this.parts), undefined, undefined, 512),
          },
        });
      } catch {
        /* no WebGL here: the critique alone will do */
      }
    }
    const out = await askJson(env, SCULPT_RULES, content);
    const sculpt = parseSculpt(JSON.stringify(out));
    if (!sculpt.parts.length) throw new Error('the AI gave back no parts');
    this.parts = JSON.stringify(
      { subject: sculpt.subject, view: sculpt.view, parts: sculpt.parts },
      null,
      1,
    );
    this.notes = String(out?.notes ?? '').slice(0, 240);
    this.by = 'AI';
  }

  static embedded = class Embedded extends Component<typeof Sculptor> {
    <template>
      <div class='sculptor'>
        <ModelViewer @parts={{@model.parts}} />
        <div class='meta'>
          {{#if @model.round}}<span class='pill'>Round
              {{@model.round}}</span>{{/if}}
          {{#if @model.partCount}}<span class='pill'>{{@model.partCount}}
              parts</span>{{/if}}
          {{#if (eq @model.by 'agent')}}<span class='pill agent'>by the agent</span>{{/if}}
          {{#if @model.agentTurn}}<span class='pill agent'>agent’s parts wait
              for the next Run</span>{{/if}}
        </div>
        {{#if @model.notes}}<p class='notes'>{{@model.notes}}</p>{{/if}}
      </div>
      <style scoped>
        .sculptor {
          display: grid;
          gap: 8px;
          padding: 10px;
          font-size: 13px;
        }
        .meta {
          display: flex;
          flex-wrap: wrap;
          gap: 6px;
        }
        .pill {
          padding: 2px 8px;
          border-radius: 999px;
          background: #ece9e3;
          color: #3b352d;
          font-size: 12px;
        }
        .pill.agent {
          background: #e6dcff;
          color: #3a2470;
        }
        .notes {
          margin: 0;
          color: #4b443b;
          line-height: 1.4;
        }
      </style>
    </template>
  };
  static isolated = this.embedded;
  static fitted = class Fitted extends Component<typeof Sculptor> {
    <template>
      <div class='fit'><ModelViewer
          @parts={{@model.parts}}
          @still={{true}}
        /></div>
      <style scoped>
        .fit {
          height: 100%;
          display: grid;
          place-items: center;
        }
      </style>
    </template>
  };
}

// ---- Code Sculptor (the riskier side branch) --------------------------------------

const CODE_RULES = `You rebuild objects from a photo as Three.js code (img2threejs-style procedural modelling).
Write the BODY of a JavaScript function that is given THREE (three.js r160) and returns a THREE.Group.
Work macro → meso → micro: the big masses that make the silhouette first, then the parts that give it identity, then a few small details.
Units: the whole object is about 2 units tall or wide. y is up, the object's front faces +z.
Use whatever geometry fits: LatheGeometry for turned or round profiles (heads, vases, bottles, bodies), ExtrudeGeometry with a THREE.Shape for flat outlines, TubeGeometry along a CatmullRomCurve3 for limbs, handles and cables, scaled SphereGeometry for organic masses, and boxes, cylinders, cones, tori and capsules. Group related meshes and name them.
Materials: MeshStandardMaterial or MeshPhysicalMaterial with color, roughness and metalness only. No textures, images, loaders, canvas, DOM, network, timers, randomness or animation. Under 250 lines and 4000 objects.
Also give "view": {"azimuth", "elevation"} in degrees: where the camera was for the photo (azimuth 0 = straight at the front, 90 = from the object's right side).
Answer with JSON only: {"subject": "...", "view": {...}, "code": "the function body", "notes": "one sentence: what you built or changed"}.`;

const BABYLON_RULES = `You rebuild objects from a photo as Babylon.js code (img2threejs-style procedural modelling, written for Babylon.js instead of Three.js).
Write the BODY of a JavaScript function that is given BABYLON (Babylon.js 9) and scene (a BABYLON.Scene, right-handed) and returns a BABYLON.TransformNode that every mesh hangs from (set mesh.parent; nesting is fine).
Work macro → meso → micro: the big masses that make the silhouette first, then the parts that give it identity, then a few small details.
Units: the whole object is about 2 units tall or wide. y is up, the object's front faces +z.
Build with BABYLON.MeshBuilder and pass scene as the last argument: CreateLathe for turned or round profiles (shape: Vector3 points in the XY plane, x = radius, y = height), ExtrudePolygon for flat outlines (shape: Vector3 points in the XZ plane; it extrudes downwards by depth, so rotate it as needed), CreateTube along a path (BABYLON.Curve3.CreateCatmullRomSpline(points, 12).getPoints()) for limbs, handles and cables, CreateSphere with diameterX/Y/Z for organic masses, and CreateBox, CreateCylinder (diameterTop, diameterBottom), CreateTorus and CreateCapsule. Name every mesh and group related ones under their own TransformNode.
Materials: BABYLON.PBRMaterial with albedoColor = BABYLON.Color3.FromHexString('#rrggbb'), metallic and roughness only (or StandardMaterial with diffuseColor). No textures, images, loaders, GUI, cameras, lights, CSG, thin instances, animation, timers, randomness or anything async. Under 250 lines and 4000 meshes.
Also give "view": {"azimuth", "elevation"} in degrees: where the camera was for the photo (azimuth 0 = straight at the front, 90 = from the object's right side).
Answer with JSON only: {"subject": "...", "view": {...}, "code": "the function body", "notes": "one sentence: what you built or changed"}.`;

// which library a code sculptor writes for
type SculptLib = { mark: string; name: string; rules: string };

export class CodeSculptor extends CardDef {
  static displayName = 'Code Sculptor';
  static icon = BoxIcon;
  static prefersWideFormat = true;

  // what the object is
  @field subject = contains(TextAreaField);
  // the picture to rebuild
  @field reference = linksTo(ImageDef);
  // last round's critique (a loop brings it back)
  @field feedback = contains(TextAreaField);
  // the model: Three.js code, run only in a walled-off worker
  @field code = contains(TextAreaField);
  // what this round built or changed
  @field notes = contains(StringField);
  @field round = contains(NumberField);
  // the last error the code hit, if the one repair didn't fix it
  @field error = contains(StringField);
  // rounds where the first code failed and the AI fixed it
  @field repairs = contains(NumberField);
  static cascadeHide = ['round', 'error', 'repairs'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['subject', 'reference'];
  // what round 2 on goes on from (in a "for each" frame, kept per thing)
  static cascadeCarries = ['code'];

  // the library this sculptor writes for; Babylon Sculptor swaps it
  static lib: SculptLib = {
    mark: CODE_MARK,
    name: 'Three.js',
    rules: CODE_RULES,
  };
  get lib(): SculptLib {
    return (this.constructor as typeof CodeSculptor).lib;
  }
  get libName() {
    return this.lib.name;
  }

  @field cardTitle = contains(StringField, {
    computeVia: function (this: CodeSculptor) {
      return (this.constructor as typeof CodeSculptor).displayName;
    },
  });

  get lines() {
    return (this.code ?? '').split('\n').length;
  }

  cascadeSummary() {
    return this.code
      ? `${this.lines} lines of code${this.repairs ? ` · ${this.repairs} fixed after an error` : ''}`
      : '';
  }

  private wrap(out: any) {
    const v = out?.view ?? {};
    const az = Math.round(Number(v.azimuth) || 30);
    const el = Math.round(Number(v.elevation) || 15);
    const subject = String(out?.subject ?? this.subject ?? 'model')
      .replace(/\s+/g, ' ')
      .slice(0, 80);
    return `${this.lib.mark} · view ${az} ${el}\n// ${subject}\n${String(out?.code ?? '').trim()}\n`;
  }

  async cascadeRun(env: Env) {
    const round = env.round ?? 1;
    this.round = round;
    if (round === 1) this.repairs = 0;
    if (!this.reference) throw new Error('there’s no picture to rebuild');
    const photo = await pictureOf(this.reference);
    const fresh = round === 1 || codeLib(this.code) !== codeLib(this.lib.mark);
    const content: any[] = [
      {
        type: 'text',
        text: fresh
          ? `Rebuild this object in ${this.lib.name} code. It is: ${this.subject || 'the object in the photo'}.`
          : `Here is the current code and a critique of the model it makes, compared with the photo. Make the changes the critique asks for, in its focus area only (one correction group per round). Keep everything else as it is. Return the whole function body.\n\nCRITIQUE:\n${this.feedback || '(none)'}\n\nCURRENT CODE:\n${this.code}\n\nFirst image: the PHOTO. Second image: the CURRENT MODEL, rendered from the same angle. Compare them yourself too.`,
      },
      { type: 'image_url', image_url: { url: photo } },
    ];
    if (!fresh) {
      try {
        content.push({
          type: 'image_url',
          image_url: { url: await snapshotText(this.code ?? '', 512) },
        });
      } catch {
        /* the current code doesn't build or there's no WebGL: the critique alone will do */
      }
    }
    let out = await askJson(env, this.lib.rules, content);
    let code = this.wrap(out);
    // test it in the worker; if it fails, the AI gets one go at fixing it
    try {
      await runCode(code);
      this.error = '';
    } catch (e: any) {
      const problem = String(e?.message ?? e);
      env.say?.(
        `The code failed (${problem.slice(0, 120)}); asking for a fix.`,
      );
      out = await askJson(env, this.lib.rules, [
        {
          type: 'text',
          text: `This code fails with: ${problem}\nFix it and return the whole function body.\n\nCODE:\n${String(out?.code ?? '')}`,
        },
        { type: 'image_url', image_url: { url: photo } },
      ]);
      code = this.wrap(out);
      try {
        await runCode(code);
        this.error = '';
        this.repairs = (this.repairs ?? 0) + 1;
      } catch (e2: any) {
        this.error = String(e2?.message ?? e2).slice(0, 300);
        throw new Error(`the code still fails after one fix: ${this.error}`);
      }
    }
    this.code = code;
    this.notes = String(out?.notes ?? '').slice(0, 240);
  }

  static embedded = class Embedded extends Component<typeof CodeSculptor> {
    <template>
      <div class='sculptor'>
        <ModelViewer @parts={{@model.code}} />
        <div class='meta'>
          <span class='pill risky'>{{@model.libName}}
            code · runs walled off</span>
          {{#if @model.round}}<span class='pill'>Round
              {{@model.round}}</span>{{/if}}
          {{#if @model.code}}<span class='pill'>{{@model.lines}}
              lines</span>{{/if}}
          {{#if @model.repairs}}<span class='pill'>{{@model.repairs}}
              fixed after an error</span>{{/if}}
        </div>
        {{#if @model.error}}<p class='err'>{{@model.error}}</p>{{/if}}
        {{#if @model.notes}}<p class='notes'>{{@model.notes}}</p>{{/if}}
        {{#if @model.code}}
          <details class='src'>
            <summary>See the code</summary>
            <pre>{{@model.code}}</pre>
          </details>
        {{/if}}
      </div>
      <style scoped>
        .sculptor {
          display: grid;
          gap: 8px;
          padding: 10px;
          font-size: 13px;
        }
        .meta {
          display: flex;
          flex-wrap: wrap;
          gap: 6px;
        }
        .pill {
          padding: 2px 8px;
          border-radius: 999px;
          background: #ece9e3;
          color: #3b352d;
          font-size: 12px;
        }
        .pill.risky {
          background: #fff0d6;
          color: #7a4b00;
        }
        .notes {
          margin: 0;
          color: #4b443b;
          line-height: 1.4;
        }
        .err {
          margin: 0;
          padding: 6px 8px;
          border-radius: 6px;
          background: #fde8e8;
          color: #8a1f1f;
        }
        .src summary {
          cursor: pointer;
          color: #4b443b;
        }
        .src pre {
          max-height: 260px;
          overflow: auto;
          margin: 6px 0 0;
          padding: 8px;
          border-radius: 6px;
          background: #1d1b18;
          color: #e9e4da;
          font-size: 11px;
          line-height: 1.45;
          white-space: pre;
        }
      </style>
    </template>
  };
  static isolated = this.embedded;
  static fitted = class Fitted extends Component<typeof CodeSculptor> {
    <template>
      <div class='fit'><ModelViewer
          @parts={{@model.code}}
          @still={{true}}
        /></div>
      <style scoped>
        .fit {
          height: 100%;
          display: grid;
          place-items: center;
        }
      </style>
    </template>
  };
}

// The same sculptor, writing Babylon.js instead of Three.js. Everything after
// it on the board (Render, Critic, Rounds) is unchanged.
export class BabylonSculptor extends CodeSculptor {
  static displayName = 'Babylon Sculptor';
  static lib: SculptLib = {
    mark: BABYLON_MARK,
    name: 'Babylon.js',
    rules: BABYLON_RULES,
  };
}

// ---- Forge: one card, every method ----------------------------------------------
// Sculptor, Code Sculptor and Babylon Sculptor do the same job in different
// ways, so Forge does all three, picked from a dropdown, the way a ComfyUI
// loader node picks its model. A second dropdown picks the AI that writes it.
// The older single-method cards stay for boards that still use them.

export const FORGE_METHODS = [
  { id: 'parts', label: 'Parts list', note: 'simple shapes; no code runs' },
  {
    id: 'three',
    label: 'Three.js code',
    note: 'lathes, extrusions, tubes; runs walled off',
  },
  {
    id: 'babylon',
    label: 'Babylon.js code',
    note: 'the same, written for Babylon; runs walled off',
  },
];
export const FORGE_MODELS = [
  {
    id: 'google/gemini-3.8-flash',
    label: 'Gemini 3.8 Flash',
    note: 'fast · default',
  },
  {
    id: 'anthropic/claude-haiku-5.5',
    label: 'Claude Haiku 5.5',
    note: 'cheapest',
  },
  { id: 'qwen/qwen3.8-flash', label: 'Qwen 3.8 Flash', note: 'cheap' },
  { id: 'openai/gpt-5.6-terra', label: 'GPT-5.6 Terra', note: 'mid-price' },
  {
    id: 'anthropic/claude-sonnet-5.6',
    label: 'Claude Sonnet 5.6',
    note: 'stronger code',
  },
  {
    id: 'anthropic/claude-opus-5.6',
    label: 'Claude Opus 5.6',
    note: 'strongest · priciest',
  },
];
const LIBS: Record<string, SculptLib> = {
  three: { mark: CODE_MARK, name: 'Three.js', rules: CODE_RULES },
  babylon: { mark: BABYLON_MARK, name: 'Babylon.js', rules: BABYLON_RULES },
};
const modelLabel = (id: string | null | undefined) =>
  FORGE_MODELS.find((m) => m.id === id)?.label ?? id ?? '';

export class Forge extends CardDef {
  static displayName = 'Forge';
  static icon = HammerIcon;
  static cascadeKind = 'ai';
  static cascadeLabels = {
    subject: 'what to build',
    reference: 'a picture to copy (optional)',
    feedback: 'what to fix',
    startFrom: 'a model to keep working on (optional)',
    shape: 'the 3D shape',
  };
  static prefersWideFormat = true;

  // what the object is (the prompt that made the picture)
  @field subject = contains(TextAreaField);
  // the picture to rebuild
  @field reference = linksTo(ImageDef);
  // last round's critique (a loop brings it back)
  @field feedback = contains(TextAreaField);
  // a model made before (a Forged Model's shape, wired in): round 1 keeps
  // working on it instead of starting over, so a good run can be continued
  @field startFrom = contains(TextAreaField);
  // how to build it: parts | three | babylon
  @field method = contains(StringField);
  // which AI writes it (an OpenRouter model id)
  @field aiModel = contains(LLMModelField);
  // the model it made: a parts list (JSON) or code starting with its library line
  @field shape = contains(TextAreaField);
  // what this round built or changed
  @field notes = contains(StringField);
  @field round = contains(NumberField);
  // who wrote the shape: the AI (by model), or the agent taking a round by hand
  @field by = contains(StringField);
  // the agent wrote the shape: use it for the next round instead of asking the AI
  @field agentTurn = contains(BooleanField);
  // the last error the code hit, if the one repair didn't fix it
  @field error = contains(StringField);
  // rounds where the first code failed and the AI fixed it
  @field repairs = contains(NumberField);
  static cascadeHide = [
    'round',
    'by',
    'agentTurn',
    'error',
    'repairs',
    'method',
    'aiModel',
  ];
  // what round 2 on goes on from (in a "for each" frame, kept per thing)
  static cascadeCarries = ['shape'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = [
    'subject',
    'reference',
    'startFrom',
    'method',
    'aiModel',
  ];

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Forge) {
      return 'Forge';
    },
  });

  get methodId() {
    return FORGE_METHODS.some((m) => m.id === this.method)
      ? this.method!
      : 'parts';
  }
  get methodInfo() {
    return FORGE_METHODS.find((m) => m.id === this.methodId)!;
  }
  get modelId() {
    return this.aiModel || FORGE_MODELS[0].id;
  }
  get isCodeMethod() {
    return this.methodId !== 'parts';
  }
  get partCount() {
    return parseSculpt(this.shape).parts.length;
  }
  get lines() {
    return (this.shape ?? '').split('\n').length;
  }
  // the shape on the card was made by the method that's picked now
  get shapeMatches() {
    return this.fits(this.shape);
  }
  // a shape this method can keep working on (same library, or a parts list)
  fits(text: string | null | undefined) {
    const lib = codeLib(text);
    return this.isCodeMethod
      ? lib === this.methodId
      : !lib && parseSculpt(text).parts.length > 0;
  }
  get shapeLabel() {
    if (!this.shape) return '';
    const lib = codeLib(this.shape);
    if (lib) return `${this.lines} lines of ${LIBS[lib].name}`;
    return this.partCount ? `${this.partCount} parts` : '';
  }

  cascadeSummary() {
    const l = this.shapeLabel;
    return l
      ? `${l}${this.by === 'agent' ? ' (by the agent)' : ''}${this.repairs ? ` · ${this.repairs} fixed after an error` : ''}`
      : '';
  }

  private wrapCode(lib: SculptLib, out: any) {
    const v = out?.view ?? {};
    const az = Math.round(Number(v.azimuth) || 30);
    const el = Math.round(Number(v.elevation) || 15);
    const subject = String(out?.subject ?? this.subject ?? 'model')
      .replace(/\s+/g, ' ')
      .slice(0, 80);
    return `${lib.mark} · view ${az} ${el}\n// ${subject}\n${String(out?.code ?? '').trim()}\n`;
  }

  async cascadeRun(env: Env) {
    const round = env.round ?? 1;
    this.round = round;
    if (round === 1) this.repairs = 0;
    if (this.agentTurn && this.shape) {
      this.agentTurn = false;
      this.by = 'agent';
      env.say?.('Using the shape the agent wrote for this round.');
      return;
    }
    // round 1 starts over, unless a model was wired in to keep working on
    let continuing = false;
    if (round === 1 && this.startFrom?.trim()) {
      if (this.fits(this.startFrom)) {
        this.shape = this.startFrom;
        continuing = true;
        env.say?.(
          'Keeping on with the model wired in, instead of starting over.',
        );
      } else
        env.say?.(
          `The model wired in isn’t ${this.methodInfo.label}, so this run starts over.`,
        );
    }
    // a picture to copy is optional: without one it builds from the words;
    // a kept model wired in is enough on its own
    const keeping = continuing || (round > 1 && this.shapeMatches);
    if (!keeping && !this.reference && !this.subject?.trim())
      throw new Error(
        'give it something to build: words in “what to build”, a picture to copy, or a model to keep working on',
      );
    const photo = this.reference ? await pictureOf(this.reference) : '';
    const fromWords = photo
      ? ''
      : ' There is no photo: build it from the description, and pick a flattering three-quarter view for "view".';
    // a new method starts over; otherwise round 2 on refines what's there
    const fresh = (round === 1 && !continuing) || !this.shapeMatches;
    // a continued run's first round may have no critique yet
    const critique =
      this.feedback?.trim() ||
      (continuing
        ? 'No critique yet: compare the model with the photo and fix the one biggest difference.'
        : '(none)');
    const meta: { model?: string } = {};
    const content: any[] = [];
    const lib = this.isCodeMethod ? LIBS[this.methodId] : null;
    if (fresh) {
      content.push({
        type: 'text',
        text:
          (lib
            ? `Rebuild this object in ${lib.name} code. It is: ${this.subject || 'the object in the photo'}.`
            : `Rebuild this object as parts. It is: ${this.subject || 'the object in the photo'}.`) +
          fromWords,
      });
    } else {
      const what = lib ? 'code' : 'model';
      const keep = lib
        ? 'Keep everything else as it is. Return the whole function body.'
        : 'Keep the other parts and their names as they are. Return the whole list.';
      content.push({
        type: 'text',
        text: `Here is the current ${what} and a critique of the model it makes, compared with the photo. Make the changes the critique asks for, in its focus area only (one correction group per round). ${keep}\n\nCRITIQUE:\n${critique}\n\nCURRENT ${what.toUpperCase()}:\n${this.shape}\n\n${photo ? 'First image: the PHOTO. Second image: the CURRENT MODEL, rendered from the same angle. Compare them yourself too.' : `The image is the CURRENT MODEL. It should be: ${this.subject}.`}`,
      });
    }
    if (photo) content.push({ type: 'image_url', image_url: { url: photo } });
    // from round 2 on, it also sees what it built (as img2threejs's review sheet does)
    if (!fresh) {
      try {
        content.push({
          type: 'image_url',
          image_url: { url: await snapshotText(this.shape ?? '', 512) },
        });
      } catch {
        /* the current shape doesn't build or there's no WebGL: the critique alone will do */
      }
    }

    if (!lib) {
      const out = await askJson(env, SCULPT_RULES, content, this.modelId, meta);
      const sculpt = parseSculpt(JSON.stringify(out));
      if (!sculpt.parts.length) throw new Error('the AI gave back no parts');
      this.shape = JSON.stringify(
        { subject: sculpt.subject, view: sculpt.view, parts: sculpt.parts },
        null,
        1,
      );
      this.notes = String(out?.notes ?? '').slice(0, 240);
      this.error = '';
    } else {
      let out = await askJson(env, lib.rules, content, this.modelId, meta);
      let code = this.wrapCode(lib, out);
      // test it in the worker; if it fails, the AI gets one go at fixing it
      try {
        await runCode(code);
        this.error = '';
      } catch (e: any) {
        const problem = String(e?.message ?? e);
        env.say?.(
          `The code failed (${problem.slice(0, 120)}); asking for a fix.`,
        );
        out = await askJson(
          env,
          lib.rules,
          [
            {
              type: 'text',
              text: `This code fails with: ${problem}\nFix it and return the whole function body.\n\nCODE:\n${String(out?.code ?? '')}`,
            },
            ...(photo
              ? [{ type: 'image_url', image_url: { url: photo } }]
              : []),
          ],
          this.modelId,
          meta,
        );
        code = this.wrapCode(lib, out);
        try {
          await runCode(code);
          this.error = '';
          this.repairs = (this.repairs ?? 0) + 1;
        } catch (e2: any) {
          this.error = String(e2?.message ?? e2).slice(0, 300);
          throw new Error(`the code still fails after one fix: ${this.error}`);
        }
      }
      this.shape = code;
      this.notes = String(out?.notes ?? '').slice(0, 240);
    }
    this.by = modelLabel(meta.model) || 'AI';
    if (meta.model && meta.model !== this.modelId)
      env.say?.(
        `${modelLabel(this.modelId)} didn’t answer, so ${modelLabel(meta.model)} stood in.`,
      );
  }

  static embedded = class Embedded extends Component<typeof Forge> {
    methods = FORGE_METHODS;
    models = FORGE_MODELS;
    private saveTimer = 0;
    get m() {
      return this.args.model as Forge;
    }
    // settings changed: save soon (on a board, the host only saves the board itself)
    private persist() {
      clearTimeout(this.saveTimer);
      this.saveTimer = window.setTimeout(() => {
        saveCard(this.m, (this.args.context as any)?.commandContext).catch(
          () => {
            /* the host saves it when it's the open card */
          },
        );
      }, 700);
    }
    setChoice = (name: 'method' | 'aiModel', e: Event) => {
      (this.m as any)[name] = (e.target as HTMLSelectElement).value;
      this.persist();
    };
    <template>
      <div class='forge'>
        <ModelViewer @parts={{@model.shape}} />
        <div class='settings'>
          <label>
            <span>Method</span>
            <select
              data-forge-method
              {{on 'change' (fn this.setChoice 'method')}}
            >
              {{#each this.methods as |o|}}
                <option
                  value={{o.id}}
                  selected={{eq o.id @model.methodId}}
                >{{o.label}}</option>
              {{/each}}
            </select>
          </label>
          <label>
            <span>AI</span>
            <select
              data-forge-model
              {{on 'change' (fn this.setChoice 'aiModel')}}
            >
              {{#each this.models as |o|}}
                <option
                  value={{o.id}}
                  selected={{eq o.id @model.modelId}}
                >{{o.label}} · {{o.note}}</option>
              {{/each}}
            </select>
          </label>
        </div>
        <p class='hint'>{{@model.methodInfo.note}}{{#if @model.shape}}{{#unless
              @model.shapeMatches
            }} · the next Run starts over with this method{{/unless}}{{/if}}</p>
        <div class='meta'>
          {{#if @model.isCodeMethod}}<span class='pill risky'>code · runs walled
              off</span>{{/if}}
          {{#if @model.round}}<span class='pill'>Round
              {{@model.round}}</span>{{/if}}
          {{#if @model.shapeLabel}}<span
              class='pill'
            >{{@model.shapeLabel}}</span>{{/if}}
          {{#if @model.by}}<span
              class='pill {{if (eq @model.by "agent") "agent"}}'
            >by
              {{if (eq @model.by 'agent') 'the agent' @model.by}}</span>{{/if}}
          {{#if @model.repairs}}<span class='pill'>{{@model.repairs}}
              fixed after an error</span>{{/if}}
          {{#if @model.agentTurn}}<span class='pill agent'>agent’s shape waits
              for the next Run</span>{{/if}}
        </div>
        {{#if @model.error}}<p class='err'>{{@model.error}}</p>{{/if}}
        {{#if @model.notes}}<p class='notes'>{{@model.notes}}</p>{{/if}}
        {{#if @model.shape}}
          <details class='src'>
            <summary>{{if
                @model.isCodeMethod
                'See the code'
                'See the parts list'
              }}</summary>
            <pre>{{@model.shape}}</pre>
          </details>
        {{/if}}
      </div>
      <style scoped>
        .forge {
          display: grid;
          gap: 8px;
          padding: 10px;
          font-size: 13px;
        }
        .settings {
          display: grid;
          grid-template-columns: minmax(0, 1fr) minmax(0, 1.4fr);
          gap: 6px;
        }
        .settings label {
          display: grid;
          gap: 2px;
          min-width: 0;
        }
        .settings span {
          font-size: 11px;
          font-weight: 600;
          letter-spacing: 0.04em;
          text-transform: uppercase;
          color: #6b6257;
        }
        .settings select {
          width: 100%;
          min-width: 0;
          padding: 4px 6px;
          border: 1px solid #d6d0c6;
          border-radius: 6px;
          background: #fff;
          color: #2b2620;
          font: inherit;
          font-size: 12px;
        }
        .hint {
          margin: 0;
          color: #6b6257;
          font-size: 12px;
        }
        .meta {
          display: flex;
          flex-wrap: wrap;
          gap: 6px;
        }
        .pill {
          padding: 2px 8px;
          border-radius: 999px;
          background: #ece9e3;
          color: #3b352d;
          font-size: 12px;
        }
        .pill.risky {
          background: #fff0d6;
          color: #7a4b00;
        }
        .pill.agent {
          background: #e6dcff;
          color: #3a2470;
        }
        .notes {
          margin: 0;
          color: #4b443b;
          line-height: 1.4;
        }
        .err {
          margin: 0;
          padding: 6px 8px;
          border-radius: 6px;
          background: #fde8e8;
          color: #8a1f1f;
        }
        .src summary {
          cursor: pointer;
          color: #4b443b;
        }
        .src pre {
          max-height: 260px;
          overflow: auto;
          margin: 6px 0 0;
          padding: 8px;
          border-radius: 6px;
          background: #1d1b18;
          color: #e9e4da;
          font-size: 11px;
          line-height: 1.45;
          white-space: pre;
        }
      </style>
    </template>
  };
  static isolated = this.embedded;
  static fitted = class Fitted extends Component<typeof Forge> {
    <template>
      <div class='fit'><ModelViewer
          @parts={{@model.shape}}
          @still={{true}}
        /></div>
      <style scoped>
        .fit {
          height: 100%;
          display: grid;
          place-items: center;
        }
      </style>
    </template>
  };
}

// ---- Forged Model --------------------------------------------------------------
// A finished model kept as a card: the shape (code or parts list), the picture
// of it and its score. Put it on a board and wire its shape into a Forge's
// "a model to keep working on", and the next run carries on from it, the way
// a picture made by one flow can be loaded into the next. Rounds makes these
// ("Keep the best as a model").

export class ForgedModel extends CardDef {
  static displayName = 'Forged Model';
  static icon = BoxIcon;
  static cascadeLabels = {
    shape: 'the 3D shape',
    picture: 'a picture of it',
    subject: 'what it is',
  };
  static cascadeHide = ['score', 'madeBy'];
  @field subject = contains(TextAreaField);
  @field shape = contains(TextAreaField);
  @field picture = linksTo(ImageDef);
  @field score = contains(NumberField);
  // where it came from, e.g. "round 4 of a run, kept 2026-12-28"
  @field madeBy = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: ForgedModel) {
      const lib = codeLib(this.shape);
      return `Forged model${lib ? ` · ${lib === 'babylon' ? 'Babylon.js' : 'Three.js'}` : ''}`;
    },
  });

  static embedded = class Embedded extends Component<typeof ForgedModel> {
    get scoreText() {
      const s = this.args.model.score;
      return typeof s === 'number'
        ? s > 1
          ? s.toFixed(1)
          : `${Math.round(s * 100)}`
        : '';
    }
    <template>
      <div class='fm'>
        {{#if @model.shape}}
          <ModelViewer @parts={{@model.shape}} />
        {{else if @model.picture}}
          <img class='still' src={{@model.picture.url}} alt='The kept model' />
        {{else}}
          <ModelViewer @parts={{@model.shape}} />
        {{/if}}
        <p class='cap'>
          <b>{{@model.cardTitle}}</b>
          {{#if this.scoreText}}<span>score {{this.scoreText}}</span>{{/if}}
          {{#if @model.madeBy}}<span>{{@model.madeBy}}</span>{{/if}}
        </p>
      </div>
      <style scoped>
        .fm {
          height: 100%;
          display: grid;
          grid-template-rows: minmax(0, 1fr) auto;
          gap: 6px;
          padding: 8px;
          box-sizing: border-box;
          background: var(--cc-surface, #16181d);
          color: #e6e8ec;
          font:
            12px/1.4 Inter,
            system-ui,
            sans-serif;
        }
        .cap {
          margin: 0;
          display: flex;
          flex-wrap: wrap;
          gap: 4px 10px;
        }
        .cap span {
          color: #9aa3b2;
        }
        .still {
          width: 100%;
          height: 100%;
          min-height: 0;
          object-fit: contain;
          border-radius: 10px;
        }
      </style>
    </template>
  };
  static isolated = ForgedModel.embedded;
  static fitted = ForgedModel.embedded;
}

// ---- Render ----------------------------------------------------------------------

export class ModelRender extends CardDef {
  static displayName = 'Render';
  static cascadeKind = 'step';
  static cascadeLabels = {
    parts: 'the 3D shape',
    render: 'the picture',
  };
  // what it leaves behind besides its own fields (Break down and the run log show it)
  static cascadeMakes = ['a picture of the model in renders/, one per round'];
  static icon = CameraIcon;

  // the model to photograph
  @field parts = contains(TextAreaField);
  // the picture, from the angle the photo was taken from
  @field render = linksTo(ImageDef);
  @field shots = contains(NumberField);
  static cascadeHide = ['shots'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs: string[] = [];

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ModelRender) {
      return 'Render';
    },
  });

  async cascadeRun(env: Env) {
    const code = isCode(this.parts);
    const sculpt = code ? null : parseSculpt(this.parts);
    if (!code && !sculpt?.parts.length)
      throw new Error('there’s no model to render');
    const url = await snapshotText(this.parts ?? '');
    this.shots = (this.shots ?? 0) + 1;
    const lib = codeLib(this.parts);
    const subject = (this.parts ?? '').match(
      /^\s*\/\/ (?:three|babylon)\.js[^\n]*\n\/\/ ([^\n]*)/,
    )?.[1];
    const name = code
      ? `${slug(subject ?? 'model')}-${lib === 'babylon' ? 'babylon' : 'code'}`
      : slug(sculpt?.subject ?? 'model');
    this.render = await saveImage(
      this,
      env,
      `renders/${name}-round-${env.round ?? 1}.png`,
      url,
    );
  }

  static embedded = class Embedded extends Component<typeof ModelRender> {
    <template>
      <div class='render'>
        <div class='shot'>
          {{#if @model.render}}<img
              src={{@model.render.url}}
              alt='The model, from the photo’s angle'
            />{{else}}<p>The picture appears when the run reaches this card.</p>{{/if}}
        </div>
        <ModelViewer @parts={{@model.parts}} />
      </div>
      <style scoped>
        .render {
          display: grid;
          grid-template-columns: 1fr 1fr;
          gap: 8px;
          padding: 10px;
          font-size: 13px;
        }
        .shot {
          aspect-ratio: 1;
          border-radius: 10px;
          overflow: hidden;
          background: #ece9e3;
          display: grid;
          place-items: center;
          color: #6b6257;
          text-align: center;
        }
        .shot img {
          width: 100%;
          height: 100%;
          object-fit: cover;
        }
      </style>
    </template>
  };
  static isolated = this.embedded;
  static fitted = class Fitted extends Component<typeof ModelRender> {
    <template>
      <div class='fit'>{{#if @model.render}}<img
            src={{@model.render.url}}
            alt=''
          />{{/if}}</div>
      <style scoped>
        .fit {
          height: 100%;
          overflow: hidden;
        }
        .fit img {
          width: 100%;
          height: 100%;
          object-fit: cover;
        }
      </style>
    </template>
  };
}

// ---- Adapted From -------------------------------------------------------------------------

// the AdaptedFrom card's embedded view (a named class: decorators can't
// sit in a class expression)
class AdaptedFromEmbedded extends Component<typeof AdaptedFrom> {
  @tracked checking = false;
  @tracked error = '';
  get m() {
    return this.args.model as AdaptedFrom;
  }
  get short() {
    return (this.m.pinned ?? '').slice(0, 7);
  }
  get repoUrl() {
    return `https://github.com/${this.m.repo ?? ''}`;
  }
  get compareUrl() {
    return `https://github.com/${this.m.repo ?? ''}/compare/${this.m.pinned ?? ''}...HEAD`;
  }
  check = async () => {
    if (!this.m.repo || !this.m.pinned) return;
    this.checking = true;
    this.error = '';
    try {
      const res = await fetch(
        `https://api.github.com/repos/${this.m.repo}/compare/${this.m.pinned}...HEAD`,
        { headers: { Accept: 'application/vnd.github+json' } },
      );
      if (!res.ok) throw new Error(`GitHub said ${res.status}`);
      const data = await res.json();
      const commits = Array.isArray(data?.commits) ? data.commits : [];
      this.m.behind = Number(data?.ahead_by ?? commits.length) || 0;
      this.m.latest = commits.length
        ? commits[commits.length - 1].sha
        : this.m.pinned;
      this.m.whatsNew = commits
        .slice(-8)
        .reverse()
        .map(
          (c: any) =>
            `- ${String(c?.commit?.message ?? '')
              .split('\n')[0]
              .slice(0, 110)}`,
        )
        .join('\n');
      this.m.checkedAt = new Date();
      await saveCard(this.m, (this.args.context as any)?.commandContext).catch(
        () => undefined,
      );
    } catch (e: any) {
      this.error = `Couldn’t check: ${e?.message ?? e}`;
    } finally {
      this.checking = false;
    }
  };
  pin = async () => {
    if (!this.m.latest) return;
    this.m.pinned = this.m.latest;
    this.m.behind = 0;
    this.m.whatsNew = '';
    this.m.version = '';
    await saveCard(this.m, (this.args.context as any)?.commandContext).catch(
      () => undefined,
    );
  };
  <template>
    <div class='src'>
      <div class='line'>
        <a
          href={{this.repoUrl}}
          target='_blank'
          rel='noopener noreferrer'
          class='repo'
        >{{@model.repo}}</a>
        {{#if @model.licence}}<span
            class='pill'
          >{{@model.licence}}</span>{{/if}}
      </div>
      <div class='line small'>
        Pinned at
        <code>{{this.short}}</code>{{#if @model.version}}
          ({{@model.version}}){{/if}}
        {{#if @model.checkedAt}}
          · checked
          {{formatDateTime @model.checkedAt kind='date' size='medium'}}:
          {{#if @model.behind}}
            <a
              href={{this.compareUrl}}
              target='_blank'
              rel='noopener noreferrer'
            ><strong>{{@model.behind}} new commits</strong></a>
          {{else}}
            up to date
          {{/if}}
        {{/if}}
      </div>
      <div class='line'>
        <button
          type='button'
          {{on 'click' this.check}}
          disabled={{this.checking}}
        >{{if this.checking 'Checking…' 'Check for updates'}}</button>
        {{#if @model.behind}}<button type='button' {{on 'click' this.pin}}>Pin
            to latest</button>{{/if}}
      </div>
      {{#if this.error}}<p class='err'>{{this.error}}</p>{{/if}}
      {{#if @model.whatsNew}}<pre class='news'>{{@model.whatsNew}}</pre>{{/if}}
      {{#if @model.adapted}}<pre class='adapted'>{{@model.adapted}}</pre>{{/if}}
    </div>
    <style scoped>
      .src {
        display: grid;
        gap: 8px;
        padding: 10px;
        font-size: 13px;
      }
      .line {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
        align-items: center;
      }
      .small {
        color: #4b443b;
      }
      .repo {
        font-weight: 700;
        color: inherit;
      }
      .pill {
        padding: 1px 8px;
        border-radius: 999px;
        background: #ece9e3;
        font-size: 12px;
      }
      button {
        font: inherit;
        padding: 4px 10px;
        border-radius: 6px;
        border: 1px solid #c9c2b8;
        background: #fff;
        cursor: pointer;
      }
      .err {
        margin: 0;
        color: #b91c1c;
      }
      pre {
        margin: 0;
        white-space: pre-wrap;
        font: inherit;
        line-height: 1.45;
      }
      .news {
        padding: 6px 8px;
        border-left: 3px solid #f59e0b;
        background: #fff8eb;
      }
      .adapted {
        color: #3b352d;
      }
    </style>
  </template>
}

// where a process on the board came from: a public repository, pinned to the
// commit it was adapted from, with a check for what has changed since
export class AdaptedFrom extends CardDef {
  static displayName = 'Adapted From';
  static icon = GitIcon;

  // owner/name on GitHub
  @field repo = contains(StringField);
  @field pinned = contains(StringField);
  @field version = contains(StringField);
  @field licence = contains(StringField);
  // which of its steps became which cards, and what was left out
  @field adapted = contains(TextAreaField);
  @field checkedAt = contains(DateField);
  @field behind = contains(NumberField);
  @field latest = contains(StringField);
  @field whatsNew = contains(TextAreaField);
  static cascadeHide = [
    'repo',
    'pinned',
    'version',
    'licence',
    'adapted',
    'checkedAt',
    'behind',
    'latest',
    'whatsNew',
  ];

  @field cardTitle = contains(StringField, {
    computeVia: function (this: AdaptedFrom) {
      return this.repo
        ? `Adapted from ${this.repo.split('/').pop()}`
        : 'Adapted From';
    },
  });

  static embedded = AdaptedFromEmbedded;
  static isolated = this.embedded;
  static fitted = class Fitted extends Component<typeof AdaptedFrom> {
    <template>
      <div class='fit'>{{@model.repo}}</div>
      <style scoped>
        .fit {
          padding: 8px;
          font-weight: 600;
        }
      </style>
    </template>
  };
}
