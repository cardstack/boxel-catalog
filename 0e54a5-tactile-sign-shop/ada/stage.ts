// The 3D stage: one renderer per canvas, rendered on demand, lit with a low
// raking light so the braille domes and raised strokes read the way a hand
// finds them.

// @ts-expect-error esm.sh serves this library without types
import * as THREE from 'https://esm.sh/three@0.160.0';
// @ts-expect-error esm.sh serves this library without types
import { OrbitControls } from 'https://esm.sh/three@0.160.0/examples/jsm/controls/OrbitControls.js';
import { disposeGroup } from './geometry';

export type StageView = 'front' | 'angle';

export interface Stage {
  setSign(group: any, size: { width: number; height: number }): void;
  setView(view: StageView): void;
  resize(): void;
  dispose(): void;
}

export function createStage(canvas: HTMLCanvasElement): Stage {
  let renderer = new THREE.WebGLRenderer({
    canvas,
    antialias: true,
    alpha: true,
    preserveDrawingBuffer: true,
  });
  renderer.setPixelRatio(Math.min(2, globalThis.devicePixelRatio || 1));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = THREE.PCFSoftShadowMap;

  let scene = new THREE.Scene();
  let camera = new THREE.PerspectiveCamera(30, 1, 1, 5000);
  scene.add(new THREE.HemisphereLight(0xffffff, 0x8a8a8a, 1.15));
  let rake = new THREE.DirectionalLight(0xffffff, 2.1);
  rake.castShadow = true;
  rake.shadow.mapSize.set(2048, 2048);
  rake.shadow.bias = -0.0004;
  scene.add(rake);
  scene.add(rake.target);

  let controls = new OrbitControls(camera, canvas);
  controls.enableDamping = false;
  controls.minPolarAngle = 0.2;
  controls.maxPolarAngle = Math.PI - 0.2;
  // OrbitControls sets touch-action: none; let a vertical swipe scroll the page, a sideways drag still turns the sign
  canvas.style.touchAction = 'pan-y';

  let current: any = null;
  let size = { width: 200, height: 100 };
  let view: StageView = 'angle';
  let disposed = false;

  let render = () => {
    if (!disposed) renderer.render(scene, camera);
  };
  controls.addEventListener('change', render);

  let place = () => {
    let span = Math.max(size.width, size.height);
    let aspect = camera.aspect || 1;
    let half = THREE.MathUtils.degToRad(camera.fov / 2);
    let fit = Math.max(size.height, size.width / aspect) * 0.5;
    let distance = (fit / Math.tan(half)) * 1.25;
    if (view === 'front') {
      camera.position.set(0, 0, distance);
    } else {
      // seen at an angle: fit the sign's bounding sphere to the narrower of the two fields of view
      let radius = Math.hypot(size.width, size.height) / 2;
      let narrow = Math.min(half, Math.atan(Math.tan(half) * aspect));
      distance = (radius / Math.sin(narrow)) * 1.08;
      let dir = new THREE.Vector3(-0.42, -0.5, 1).normalize();
      camera.position.copy(dir.multiplyScalar(distance));
    }
    camera.near = Math.max(1, distance / 50);
    camera.far = distance * 10;
    camera.updateProjectionMatrix();
    controls.target.set(0, 0, 2);
    controls.update();
    // raking light from the upper left, low across the face
    rake.position.set(-span, span * 0.8, span * 0.55);
    let s = span * 0.75;
    Object.assign(rake.shadow.camera, {
      left: -s,
      right: s,
      top: s,
      bottom: -s,
      near: 1,
      far: span * 4,
    });
    rake.shadow.camera.updateProjectionMatrix();
    render();
  };

  let resize = () => {
    let w = canvas.clientWidth || 1;
    let h = canvas.clientHeight || 1;
    renderer.setSize(w, h, false);
    camera.aspect = w / h;
    place();
  };

  let observer = new ResizeObserver(resize);
  observer.observe(canvas);

  return {
    setSign(group, next) {
      if (current) {
        scene.remove(current);
        disposeGroup(current);
      }
      current = group;
      group.traverse((o: any) => {
        if (o.isMesh) {
          o.castShadow = true;
          o.receiveShadow = true;
        }
      });
      scene.add(group);
      let changed = next.width !== size.width || next.height !== size.height;
      size = next;
      if (changed) place();
      else render();
    },
    setView(next) {
      if (next === view) return;
      view = next;
      place();
    },
    resize,
    dispose() {
      disposed = true;
      observer.disconnect();
      controls.dispose();
      if (current) disposeGroup(current);
      renderer.dispose();
    },
  };
}
