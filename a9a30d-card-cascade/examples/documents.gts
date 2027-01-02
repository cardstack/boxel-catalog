// Reading documents in the browser: Word (.docx), Excel (.xlsx), and plain
// text (.md, .txt, .csv, .json). Nothing is sent anywhere to be read: a .docx
// or .xlsx is a zip of XML, unpacked here with the browser's own inflater.
// Used by AI Action's "files to read" and by the Read Document card.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
} from '@cardstack/base/card-api';
import { FileDef } from '@cardstack/base/file-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import FileTextIcon from '@cardstack/boxel-icons/file-text';

const MAX_CHARS = 120000;
const MAX_ROWS = 600;

export const fileNameOf = (f: any) =>
  decodeURIComponent(
    String(f?.name ?? f?.id ?? f?.url ?? 'file')
      .split('/')
      .pop() ?? 'file',
  );
export const extOf = (f: any) =>
  (fileNameOf(f).match(/\.([a-z0-9]+)$/i)?.[1] ?? '').toLowerCase();
export const isPictureFile = (f: any) =>
  ['png', 'jpg', 'jpeg', 'webp', 'gif'].includes(extOf(f));
export const isReadable = (f: any) =>
  ['docx', 'xlsx', 'md', 'markdown', 'txt', 'csv', 'tsv', 'json'].includes(
    extOf(f),
  );

// ---- zip ----------------------------------------------------------------------
async function inflate(bytes: Uint8Array) {
  const stream = new Blob([bytes as BlobPart])
    .stream()
    .pipeThrough(new (globalThis as any).DecompressionStream('deflate-raw'));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}
async function unzip(buf: ArrayBuffer, want: (name: string) => boolean) {
  const v = new DataView(buf);
  const u8 = new Uint8Array(buf);
  let eocd = -1;
  for (
    let i = buf.byteLength - 22;
    i >= Math.max(0, buf.byteLength - 66000);
    i--
  )
    if (v.getUint32(i, true) === 0x06054b50) {
      eocd = i;
      break;
    }
  if (eocd < 0)
    throw new Error('it isn’t a readable .docx/.xlsx (no zip directory)');
  const count = v.getUint16(eocd + 10, true);
  let p = v.getUint32(eocd + 16, true);
  const out = new Map<string, string>();
  const dec = new TextDecoder();
  for (let n = 0; n < count && v.getUint32(p, true) === 0x02014b50; n++) {
    const method = v.getUint16(p + 10, true);
    const size = v.getUint32(p + 20, true);
    const nameLen = v.getUint16(p + 28, true);
    const extraLen = v.getUint16(p + 30, true);
    const commentLen = v.getUint16(p + 32, true);
    const local = v.getUint32(p + 42, true);
    const name = dec.decode(u8.subarray(p + 46, p + 46 + nameLen));
    p += 46 + nameLen + extraLen + commentLen;
    if (!want(name)) continue;
    const start =
      local +
      30 +
      v.getUint16(local + 26, true) +
      v.getUint16(local + 28, true);
    const raw = u8.subarray(start, start + size);
    const data = method === 0 ? raw : method === 8 ? await inflate(raw) : null;
    if (data) out.set(name, dec.decode(data));
  }
  return out;
}
const xml = (s: string) =>
  new DOMParser().parseFromString(s, 'application/xml');
const kids = (el: Element, local: string) =>
  Array.from(el.children).filter((c) => c.localName === local);
const all = (el: Element | Document, local: string) =>
  Array.from(el.getElementsByTagName('*')).filter((c) => c.localName === local);

// ---- Word ---------------------------------------------------------------------
function paraText(p: Element) {
  let s = '';
  for (const el of Array.from(p.getElementsByTagName('*'))) {
    if (el.localName === 't') s += el.textContent ?? '';
    else if (el.localName === 'tab') s += '\t';
    else if (el.localName === 'br' || el.localName === 'cr') s += '\n';
  }
  return s;
}
function blockText(el: Element, out: string[]) {
  for (const c of Array.from(el.children)) {
    if (c.localName === 'p') {
      const t = paraText(c).trim();
      const style = c.getElementsByTagName('*');
      const head =
        Array.from(style)
          .find((s) => s.localName === 'pStyle')
          ?.getAttribute('w:val') ?? '';
      const level = head.match(/heading\s*(\d)/i)?.[1];
      if (t)
        out.push(
          level ? `${'#'.repeat(Math.min(6, Number(level) + 1))} ${t}` : t,
        );
    } else if (c.localName === 'tbl') {
      const rows = kids(c, 'tr').map((tr) =>
        kids(tr, 'tc').map((tc) =>
          all(tc, 'p')
            .map(paraText)
            .join(' ')
            .replace(/\s+/g, ' ')
            .replace(/\|/g, '/')
            .trim(),
        ),
      );
      if (rows.length) {
        out.push(rows.map((r) => `| ${r.join(' | ')} |`).join('\n'));
      }
    } else if (
      c.localName === 'sdt' ||
      c.localName === 'sdtContent' ||
      c.localName === 'customXml'
    ) {
      blockText(c, out);
    }
  }
}
async function docxText(buf: ArrayBuffer) {
  const files = await unzip(buf, (n) => n === 'word/document.xml');
  const doc = files.get('word/document.xml');
  if (!doc) throw new Error('no document text inside this .docx');
  const body = all(xml(doc), 'body')[0];
  const out: string[] = [];
  if (body) blockText(body, out);
  return out.join('\n\n');
}

// ---- Excel --------------------------------------------------------------------
const colIndex = (ref: string) => {
  const letters = ref.replace(/[^A-Z]/gi, '').toUpperCase();
  let n = 0;
  for (const ch of letters) n = n * 26 + (ch.charCodeAt(0) - 64);
  return n - 1;
};
async function xlsxText(buf: ArrayBuffer) {
  const files = await unzip(
    buf,
    (n) => (n.startsWith('xl/') && n.endsWith('.xml')) || n.endsWith('.rels'),
  );
  const shared = files.has('xl/sharedStrings.xml')
    ? all(xml(files.get('xl/sharedStrings.xml')!), 'si').map((si) =>
        all(si, 't')
          .map((t) => t.textContent ?? '')
          .join(''),
      )
    : [];
  const rels = new Map<string, string>();
  const relXml = files.get('xl/_rels/workbook.xml.rels');
  if (relXml)
    for (const r of all(xml(relXml), 'Relationship'))
      rels.set(r.getAttribute('Id') ?? '', r.getAttribute('Target') ?? '');
  const book = files.get('xl/workbook.xml');
  const sheets = book
    ? all(xml(book), 'sheet').map((s) => {
        const id =
          s.getAttribute('r:id') ??
          Array.from(s.attributes).find((a) => a.localName === 'id')?.value ??
          '';
        let target = rels.get(id) ?? '';
        target = target.startsWith('/')
          ? target.slice(1)
          : `xl/${target.replace(/^\.\//, '')}`;
        return { name: s.getAttribute('name') ?? 'Sheet', path: target };
      })
    : [];
  const parts: string[] = [];
  for (const s of sheets) {
    const src = files.get(s.path);
    if (!src) continue;
    const rows: string[] = [];
    let cut = 0;
    for (const row of all(xml(src), 'row')) {
      const cells: string[] = [];
      for (const c of kids(row, 'c')) {
        const t = c.getAttribute('t');
        const v = kids(c, 'v')[0]?.textContent ?? '';
        const val =
          t === 's'
            ? (shared[Number(v)] ?? '')
            : t === 'inlineStr'
              ? all(c, 't')
                  .map((x) => x.textContent ?? '')
                  .join('')
              : v;
        cells[colIndex(c.getAttribute('r') ?? 'A')] = String(val)
          .replace(/[\t\n\r]+/g, ' ')
          .trim();
      }
      const line = Array.from(cells, (x) => x ?? '')
        .join('\t')
        .replace(/\t+$/, '');
      if (!line.trim()) continue;
      if (rows.length >= MAX_ROWS) {
        cut++;
        continue;
      }
      rows.push(line);
    }
    if (rows.length)
      parts.push(
        `## Sheet: ${s.name}\n${rows.join('\n')}${cut ? `\n…(${cut} more rows not shown)` : ''}`,
      );
  }
  if (!parts.length) throw new Error('no cells with values in this .xlsx');
  return parts.join('\n\n');
}

// any readable file → its text, cut to a size a prompt can hold
export async function fileText(file: any): Promise<string> {
  const url = String(file?.url ?? file?.id ?? '');
  if (!url) throw new Error('the file has no address');
  const ext = extOf(file);
  if (!isReadable(file))
    throw new Error(
      `${fileNameOf(file)}: .${ext || '?'} files can’t be read as text`,
    );
  const res = await fetch(url);
  if (!res.ok)
    throw new Error(`couldn’t open ${fileNameOf(file)} (${res.status})`);
  let text =
    ext === 'docx'
      ? await docxText(await res.arrayBuffer())
      : ext === 'xlsx'
        ? await xlsxText(await res.arrayBuffer())
        : await res.text();
  if (text.length > MAX_CHARS)
    text = `${text.slice(0, MAX_CHARS)}\n…(cut short)`;
  return text;
}

class ReadView extends Component<typeof ReadDocument> {
  <template>
    <article class='rd' data-read-document>
      <header><span class='mark'>¶</span><strong>Read Document</strong><span
          class='what'
        >{{@model.fileName}}</span></header>
      <section class='out'>
        {{#if @model.text}}
          <pre>{{@model.preview}}</pre>
        {{else}}
          <p class='wait'>Wire in a .docx, .xlsx or text file; its text appears
            here after a run.</p>
        {{/if}}
      </section>
      <footer>{{#if @model.chars}}{{@model.chars}} characters{{/if}}</footer>
    </article>
    <style scoped>
      .rd {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #e7ebf0;
        font:
          13px/1.4 Inter,
          system-ui,
          sans-serif;
        overflow: hidden;
      }
      header {
        display: flex;
        align-items: baseline;
        gap: 8px;
      }
      .mark {
        color: #93c5fd;
      }
      .what {
        color: #9aa6b5;
        font-size: 12px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .out {
        flex: 1;
        min-height: 0;
        overflow: auto;
        background: var(--cc-well, #0d0f12);
        border-radius: 6px;
        padding: 8px 10px;
      }
      pre {
        margin: 0;
        white-space: pre-wrap;
        font:
          11px/1.45 ui-monospace,
          monospace;
      }
      .wait {
        margin: 0;
        color: #7d8896;
      }
      footer {
        color: #7d8896;
        font-size: 11px;
      }
    </style>
  </template>
}

export class ReadDocument extends CardDef {
  static displayName = 'Read Document';
  static icon = FileTextIcon;
  static cascadeKind = 'step';
  static cascadeHide = ['chars'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['file'];
  static cascadeLabels = {
    file: 'the document (.docx, .xlsx, .md, .txt, .csv)',
    text: 'its text',
  };

  @field file = linksTo(FileDef);
  @field text = contains(TextAreaField);
  @field chars = contains(NumberField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: ReadDocument) {
      return this.file ? `Read ${fileNameOf(this.file)}` : 'Read Document';
    },
  });
  get fileName() {
    return this.file ? fileNameOf(this.file) : '';
  }
  get preview() {
    const t = this.text ?? '';
    return t.length > 4000 ? `${t.slice(0, 4000)}\n…` : t;
  }
  cascadeSummary() {
    return this.chars ? `${Math.round(this.chars / 1000)}k characters` : '';
  }
  async cascadeRun(env: { say?: (t: string) => void }) {
    if (!this.file) throw new Error('wire in a document to read');
    this.text = await fileText(this.file);
    this.chars = this.text.length;
    env.say?.(`Read ${fileNameOf(this.file)} (${this.chars} characters)`);
  }

  static isolated = ReadView;
  static embedded = ReadView;
  static fitted = ReadView;
}
