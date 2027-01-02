// @ts-expect-error esm.sh serves this library without types
import * as THREE from 'https://esm.sh/three@0.160.0';
// @ts-expect-error esm.sh serves this library without types
import JSZip from 'https://esm.sh/jszip@3.10.1';

export interface Sign3MFPart {
  name: string;
  root: any;
  color: string;
}

interface MeshData {
  vertices: Array<[number, number, number]>;
  triangles: Array<[number, number, number]>;
}

function modelNumber(value: number) {
  return Number(value.toFixed(6)).toString();
}

function xmlEscape(value: string) {
  return value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&apos;');
}

function colorFor3MF(value: string) {
  return `#${new THREE.Color(value).getHexString().toUpperCase()}FF`;
}

function meshDataFor(root: any): MeshData {
  let vertices: Array<[number, number, number]> = [];
  let triangles: Array<[number, number, number]> = [];
  let transformed = new THREE.Vector3();
  let vertexIndices = new Map<string, number>();
  root.updateMatrixWorld(true);

  let weldedVertex = (object: any, position: any, index: number) => {
    transformed
      .set(position.getX(index), position.getY(index), position.getZ(index))
      .applyMatrix4(object.matrixWorld);
    let key = `${Math.round(transformed.x * 1_000_000)},${Math.round(transformed.y * 1_000_000)},${Math.round(transformed.z * 1_000_000)}`;
    let existing = vertexIndices.get(key);
    if (existing !== undefined) return existing;
    let next = vertices.length;
    vertices.push([transformed.x, transformed.y, transformed.z]);
    vertexIndices.set(key, next);
    return next;
  };

  root.traverse((object: any) => {
    if (!object.isMesh || !object.geometry) return;
    let position = object.geometry.getAttribute('position');
    if (!position) return;
    let geometryIndex = object.geometry.index;
    let triangleIndexCount = geometryIndex?.count ?? position.count;
    for (let index = 0; index < triangleIndexCount; index += 3) {
      let sourceIndex = (offset: number) =>
        geometryIndex?.getX(index + offset) ?? index + offset;
      let triangle: [number, number, number] = [
        weldedVertex(object, position, sourceIndex(0)),
        weldedVertex(object, position, sourceIndex(1)),
        weldedVertex(object, position, sourceIndex(2)),
      ];
      if (
        triangle[0] !== triangle[1] &&
        triangle[1] !== triangle[2] &&
        triangle[2] !== triangle[0]
      ) {
        triangles.push(triangle);
      }
    }
  });
  return { vertices, triangles };
}

function meshObjectXml(
  id: number,
  name: string,
  meshData: MeshData,
  materialIndex: number,
) {
  let vertexXml = meshData.vertices
    .map(
      ([x, y, z]) =>
        `<vertex x="${modelNumber(x)}" y="${modelNumber(y)}" z="${modelNumber(z)}"/>`,
    )
    .join('');
  let triangleXml = meshData.triangles
    .map(([v1, v2, v3]) => `<triangle v1="${v1}" v2="${v2}" v3="${v3}"/>`)
    .join('');
  return `<object id="${id}" type="model" name="${xmlEscape(name)}" pid="100" pindex="${materialIndex}"><mesh><vertices>${vertexXml}</vertices><triangles>${triangleXml}</triangles></mesh></object>`;
}

function bambuModelSettings(
  title: string,
  parts: Array<{
    id: number;
    name: string;
    meshData: MeshData;
    extruder: number;
  }>,
  objectSettings: Record<string, string> = {},
) {
  let settingsXml = Object.entries(objectSettings)
    .map(
      ([key, value]) =>
        `<metadata key="${xmlEscape(key)}" value="${xmlEscape(value)}"/>`,
    )
    .join('');
  let faceCount = parts.reduce(
    (total, part) => total + part.meshData.triangles.length,
    0,
  );
  let partsXml = parts
    .map(
      (part, index) =>
        `<part id="${part.id}" subtype="normal_part"><metadata key="name" value="${xmlEscape(part.name)}"/><metadata key="matrix" value="1 0 0 0 0 1 0 0 0 0 1 0 0 0 0 1"/><metadata key="source_file" value="${xmlEscape(title)}.3mf"/><metadata key="source_object_id" value="0"/><metadata key="source_volume_id" value="${index}"/><metadata key="source_offset_x" value="0"/><metadata key="source_offset_y" value="0"/><metadata key="source_offset_z" value="0"/><metadata key="extruder" value="${part.extruder}"/><mesh_stat face_count="${part.meshData.triangles.length}" edges_fixed="0" degenerate_facets="0" facets_removed="0" facets_reversed="0" backwards_edges="0"/></part>`,
    )
    .join('');
  return `<?xml version="1.0" encoding="UTF-8"?><config><object id="10"><metadata key="name" value="${xmlEscape(title)}"/><metadata key="extruder" value="1"/>${settingsXml}<metadata face_count="${faceCount}"/>${partsXml}</object><plate><metadata key="plater_id" value="1"/><metadata key="plater_name" value=""/><metadata key="locked" value="false"/><model_instance><metadata key="object_id" value="10"/><metadata key="instance_id" value="0"/></model_instance></plate><assemble><assemble_item object_id="10" instance_id="0" transform="1 0 0 0 1 0 0 0 1 0 0 0" offset="0 0 0"/></assemble></config>`;
}

// objectSettings become Bambu Studio per-object process overrides
// (layer_height, wall_loops, sparse_infill_density, ironing_type, …).
export async function createMultiColor3MF(
  parts: Sign3MFPart[],
  title: string,
  objectSettings: Record<string, string> = {},
  plateCenterMm?: [number, number],
) {
  let buildTransform = plateCenterMm
    ? ` transform="1 0 0 0 1 0 0 0 1 ${modelNumber(plateCenterMm[0])} ${modelNumber(plateCenterMm[1])} 0"`
    : '';
  let extruderByColor = new Map<string, number>();
  let preparedParts = parts.map((part, index) => {
    let materialColor = colorFor3MF(part.color);
    let extruder = extruderByColor.get(materialColor);
    if (extruder === undefined) {
      extruder = extruderByColor.size + 1;
      extruderByColor.set(materialColor, extruder);
    }
    return {
      ...part,
      id: index + 1,
      materialColor,
      extruder,
      meshData: meshDataFor(part.root),
    };
  });
  let materialsXml = preparedParts
    .map(
      (part) =>
        `<base name="${xmlEscape(part.name)}" displaycolor="${part.materialColor}"/>`,
    )
    .join('');
  let objectsXml = preparedParts
    .map((part, index) =>
      meshObjectXml(part.id, part.name, part.meshData, index),
    )
    .join('');
  let componentsXml = preparedParts
    .map(
      (part, index) =>
        `<component p:path="/3D/Objects/object_1.model" objectid="${part.id}" p:UUID="0001000${index}-b206-40ff-9872-83e8017abed1"/>`,
    )
    .join('');
  let objectModelXml = `<?xml version="1.0" encoding="UTF-8"?><model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" xmlns:BambuStudio="http://schemas.bambulab.com/package/2021"><metadata name="BambuStudio:3mfVersion">1</metadata><resources><basematerials id="100">${materialsXml}</basematerials>${objectsXml}</resources></model>`;
  let modelXml = `<?xml version="1.0" encoding="UTF-8"?><model unit="millimeter" xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" xmlns:BambuStudio="http://schemas.bambulab.com/package/2021" xmlns:p="http://schemas.microsoft.com/3dmanufacturing/production/2015/06" requiredextensions="p"><metadata name="Application">BambuStudio-02.07.01.62</metadata><metadata name="BambuStudio:3mfVersion">1</metadata><metadata name="Description">Generated by Boxel Sign Maker for Bambu Studio</metadata><metadata name="Title">${xmlEscape(title)}</metadata><resources><object id="10" p:UUID="00000001-61cb-4c03-9d28-80fed5dfa1dc" type="model" name="${xmlEscape(title)}"><components>${componentsXml}</components></object></resources><build p:UUID="2c7c17d8-22b5-4d84-8835-1976022ea369"><item objectid="10" p:UUID="0000000a-b1ec-4553-aec9-835e5b724bb4"${buildTransform} printable="1"/></build></model>`;
  let zip = new JSZip();
  zip.file(
    '[Content_Types].xml',
    `<?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="model" ContentType="application/vnd.ms-package.3dmanufacturing-3dmodel+xml"/></Types>`,
  );
  zip.file(
    '_rels/.rels',
    `<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/3dmodel.model" Id="rel-1" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>`,
  );
  zip.file('3D/3dmodel.model', modelXml);
  zip.file('3D/Objects/object_1.model', objectModelXml);
  zip.file(
    '3D/_rels/3dmodel.model.rels',
    `<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Target="/3D/Objects/object_1.model" Id="rel-1" Type="http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel"/></Relationships>`,
  );
  zip.file(
    'Metadata/model_settings.config',
    bambuModelSettings(title, preparedParts, objectSettings),
  );
  return zip.generateAsync({
    type: 'blob',
    mimeType: 'model/3mf',
    compression: 'DEFLATE',
  });
}
