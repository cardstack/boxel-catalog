// @ts-expect-error esm.sh serves this library without types
import * as THREE from 'https://esm.sh/three@0.160.0';
// @ts-expect-error esm.sh serves this library without types
import JSZip from 'https://esm.sh/jszip@3.10.1';
import P2S_PROJECT_SETTINGS from './assets/p2s-project-settings';

// A Bambu Studio project: several plates, each holding one or more objects
// that are already positioned, with every part pre-assigned to an extruder
// (AMS slot). Opens ready to slice; nothing needs arranging.

export interface ProjectPart {
  name: string;
  // Geometry in object-local millimetres: centred on x/y, resting on z = 0.
  root: any;
  extruder: number;
}

export interface ProjectObject {
  name: string;
  parts: ProjectPart[];
  // Centre of the object on its plate, in plate millimetres.
  at: [number, number];
}

export interface ProjectPlate {
  name: string;
  objects: ProjectObject[];
}

interface MeshData {
  vertices: Array<[number, number, number]>;
  triangles: Array<[number, number, number]>;
}

function modelNumber(value: number) {
  return Number(value.toFixed(5)).toString();
}

function xmlEscape(value: string) {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
}

function meshDataFor(root: any): MeshData {
  let vertices: Array<[number, number, number]> = [];
  let triangles: Array<[number, number, number]> = [];
  let point = new THREE.Vector3();
  let index = new Map<string, number>();
  root.updateMatrixWorld(true);
  let weld = (object: any, position: any, i: number) => {
    point
      .set(position.getX(i), position.getY(i), position.getZ(i))
      .applyMatrix4(object.matrixWorld);
    let key = `${Math.round(point.x * 1e5)},${Math.round(point.y * 1e5)},${Math.round(point.z * 1e5)}`;
    let found = index.get(key);
    if (found !== undefined) return found;
    vertices.push([point.x, point.y, point.z]);
    index.set(key, vertices.length - 1);
    return vertices.length - 1;
  };
  root.traverse((object: any) => {
    if (!object.isMesh || !object.geometry) return;
    let position = object.geometry.getAttribute('position');
    if (!position) return;
    let indices = object.geometry.index;
    let count = indices?.count ?? position.count;
    for (let i = 0; i < count; i += 3) {
      let at = (k: number) => indices?.getX(i + k) ?? i + k;
      let tri: [number, number, number] = [
        weld(object, position, at(0)),
        weld(object, position, at(1)),
        weld(object, position, at(2)),
      ];
      if (tri[0] !== tri[1] && tri[1] !== tri[2] && tri[2] !== tri[0]) {
        triangles.push(tri);
      }
    }
  });
  return { vertices, triangles };
}

// Bambu Studio lays plates out in a grid: columns = ceil-ish sqrt(count),
// stride = bed size × 1.2, rows going toward −y.
function plateOrigin(index: number, count: number, bed: [number, number]) {
  let root = Math.sqrt(count);
  let rounded = Math.round(root);
  let columns = root > rounded ? rounded + 1 : rounded;
  let row = Math.floor(index / columns);
  let column = index % columns;
  return [column * bed[0] * 1.2, -row * bed[1] * 1.2] as const;
}

export async function createProject3MF(
  plates: ProjectPlate[],
  title: string,
  bed: [number, number],
  objectSettings: Record<string, string> = {},
  // Hex colours of AMS slots 1–4. Bambu Studio only restores plates and
  // per-part filaments when the 3MF carries project settings.
  filamentColours: string[] = [],
) {
  let meshXml: string[] = [];
  let resourcesXml: string[] = [];
  let buildXml: string[] = [];
  let settingsXml: string[] = [];
  let plateXml: string[] = [];
  let assembleXml: string[] = [];
  let nextId = 1;
  let uuid = (n: number, tag: string) =>
    `${tag}${n.toString(16).padStart(6, '0')}-b206-40ff-9872-83e8017abed1`;

  plates.forEach((plate, plateIndex) => {
    let [ox, oy] = plateOrigin(plateIndex, plates.length, bed);
    let instances: string[] = [];
    for (let object of plate.objects) {
      let parts = object.parts
        .map((part) => ({ ...part, mesh: meshDataFor(part.root) }))
        .filter((part) => part.mesh.triangles.length);
      if (!parts.length) continue;
      let partIds = parts.map(() => nextId++);
      let objectId = nextId++;
      parts.forEach((part, k) => {
        let vertices = part.mesh.vertices
          .map(
            ([x, y, z]) =>
              `<vertex x="${modelNumber(x)}" y="${modelNumber(y)}" z="${modelNumber(z)}"/>`,
          )
          .join('');
        let triangles = part.mesh.triangles
          .map(([a, b, c]) => `<triangle v1="${a}" v2="${b}" v3="${c}"/>`)
          .join('');
        meshXml.push(
          `<object id="${partIds[k]}" p:UUID="${uuid(partIds[k], '0002')}" type="model"><mesh><vertices>${vertices}</vertices><triangles>${triangles}</triangles></mesh></object>`,
        );
      });
      let components = partIds
        .map(
          (id) =>
            `<component p:path="/3D/Objects/object_1.model" objectid="${id}" p:UUID="${uuid(id, '0003')}" transform="1 0 0 0 1 0 0 0 1 0 0 0"/>`,
        )
        .join('');
      resourcesXml.push(
        `<object id="${objectId}" p:UUID="${uuid(objectId, '0001')}" type="model" name="${xmlEscape(object.name)}"><components>${components}</components></object>`,
      );
      let tx = ox + object.at[0];
      let ty = oy + object.at[1];
      let transform = `1 0 0 0 1 0 0 0 1 ${modelNumber(tx)} ${modelNumber(ty)} 0`;
      buildXml.push(
        `<item objectid="${objectId}" p:UUID="${uuid(objectId, '0004')}" transform="${transform}" printable="1"/>`,
      );
      let extraSettings = Object.entries(objectSettings)
        .map(
          ([key, value]) =>
            `<metadata key="${xmlEscape(key)}" value="${xmlEscape(value)}"/>`,
        )
        .join('');
      let partSettings = parts
        .map(
          (part, k) =>
            `<part id="${partIds[k]}" subtype="normal_part"><metadata key="name" value="${xmlEscape(part.name)}"/><metadata key="matrix" value="1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1"/><metadata key="extruder" value="${part.extruder}"/><mesh_stat face_count="${part.mesh.triangles.length}" edges_fixed="0" degenerate_facets="0" facets_removed="0" facets_reversed="0" backwards_edges="0"/></part>`,
        )
        .join('');
      settingsXml.push(
        `<object id="${objectId}"><metadata key="name" value="${xmlEscape(object.name)}"/><metadata key="extruder" value="${parts[0].extruder}"/>${extraSettings}${partSettings}</object>`,
      );
      instances.push(
        `<model_instance><metadata key="object_id" value="${objectId}"/><metadata key="instance_id" value="0"/><metadata key="identify_id" value="${objectId}"/></model_instance>`,
      );
      assembleXml.push(
        `<assemble_item object_id="${objectId}" instance_id="0" transform="${transform}" offset="0 0 0"/>`,
      );
    }
    plateXml.push(
      `<plate><metadata key="plater_id" value="${plateIndex + 1}"/><metadata key="plater_name" value="${xmlEscape(plate.name)}"/><metadata key="locked" value="false"/>${instances.join('')}</plate>`,
    );
  });

  let ns =
    'unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" xmlns:BambuStudio="http://schemas.bambulab.com/package/2021" xmlns:p="http://schemas.microsoft.com/3dmanufacturing/production/2015/06"';
  let objectsModel = `<?xml version="1.0" encoding="UTF-8"?><model ${ns} requiredextensions="p"><metadata name="BambuStudio:3mfVersion">1</metadata><resources>${meshXml.join('')}</resources><build/></model>`;
  let mainModel = `<?xml version="1.0" encoding="UTF-8"?><model ${ns} requiredextensions="p"><metadata name="Application">BambuStudio-02.07.01.62</metadata><metadata name="BambuStudio:3mfVersion">1</metadata><metadata name="Title">${xmlEscape(title)}</metadata><resources>${resourcesXml.join('')}</resources><build p:UUID="2c7c17d8-22b5-4d84-8835-1976022ea369">${buildXml.join('')}</build></model>`;
  let modelSettings = `<?xml version="1.0" encoding="UTF-8"?><config>${settingsXml.join('')}${plateXml.join('')}<assemble>${assembleXml.join('')}</assemble></config>`;

  let zip = new JSZip();
  zip.file(
    '[Content_Types].xml',
    `<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>`,
  );
  zip.file(
    '_rels/.rels',
    `<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel-1" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>`,
  );
  zip.file('3D/3dmodel.model', mainModel);
  zip.file('3D/Objects/object_1.model', objectsModel);
  zip.file(
    '3D/_rels/3dmodel.model.rels',
    `<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/Objects/object_1.model" Id="rel-1" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>`,
  );
  zip.file('Metadata/model_settings.config', modelSettings);
  let settings = JSON.parse(JSON.stringify(P2S_PROJECT_SETTINGS));
  let slots = settings.filament_colour.length;
  let colours = settings.filament_colour.map(
    (fallback: string, index: number) =>
      (filamentColours[index] ?? fallback).toUpperCase(),
  );
  if (colours.length === slots) {
    settings.filament_colour = colours;
    settings.filament_multi_colour = colours;
  }
  zip.file(
    'Metadata/project_settings.config',
    JSON.stringify(settings, null, 4),
  );
  return zip.generateAsync({
    type: 'blob',
    mimeType: 'model/3mf',
    compression: 'DEFLATE',
  });
}
