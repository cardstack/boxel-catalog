import {
  CardDef,
  Component,
  contains,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import SvgDef from '@cardstack/base/svg-image-def';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import StickerIcon from '@cardstack/boxel-icons/sticker';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import GlimmerComponent from '@glimmer/component';
import { modifier } from 'ember-modifier';

const PRINT_DPI = 300;
const MAX_PX = 8000; // browsers refuse much bigger canvases for a single sticker

// Paper sizes in mm, portrait.
const PAPERS = [
  { key: 'A5', w: 148, h: 210 },
  { key: 'A4', w: 210, h: 297 },
  { key: 'A3', w: 297, h: 420 },
  { key: 'Letter', w: 215.9, h: 279.4 },
];
const MARGIN = 10; // printer-safe edge, mm
const GAP = 4; // space between stickers for cutting, mm

type Sheet = {
  paper: string;
  pw: number;
  ph: number;
  cols: number;
  rows: number;
  rotated: boolean; // sticker turned 90°
  cellW: number;
  cellH: number;
  x0: number;
  y0: number;
};

// Most stickers per sheet: tries portrait/landscape paper × upright/rotated sticker.
export function bestSheet(paper: string, w: number, h: number): Sheet | null {
  let p = PAPERS.find((x) => x.key === paper) ?? PAPERS[1];
  let fit = (len: number, cell: number) =>
    Math.max(0, Math.floor((len - 2 * MARGIN + GAP) / (cell + GAP)));
  let best: Sheet | null = null;
  for (let [pw, ph] of [
    [p.w, p.h],
    [p.h, p.w],
  ]) {
    for (let rotated of [false, true]) {
      let cellW = rotated ? h : w;
      let cellH = rotated ? w : h;
      let cols = fit(pw, cellW);
      let rows = fit(ph, cellH);
      if (cols * rows > (best ? best.cols * best.rows : 0)) {
        let gridW = cols * cellW + (cols - 1) * GAP;
        let gridH = rows * cellH + (rows - 1) * GAP;
        best = {
          paper: p.key,
          pw,
          ph,
          cols,
          rows,
          rotated,
          cellW,
          cellH,
          x0: (pw - gridW) / 2,
          y0: (ph - gridH) / 2,
        };
      }
    }
  }
  return best;
}

function sheetCells(s: Sheet) {
  let cells = [];
  for (let r = 0; r < s.rows; r++) {
    for (let c = 0; c < s.cols; c++) {
      cells.push({
        x: s.x0 + c * (s.cellW + GAP),
        y: s.y0 + r * (s.cellH + GAP),
      });
    }
  }
  return cells;
}

class Isolated extends Component<typeof Sticker> {
  @tracked busy = '';
  @tracked error = '';
  @tracked widthMm: number | null = null;
  @tracked paper = 'A4';
  @tracked view: 'sticker' | 'sheet' = 'sticker';
  @tracked custom: Item[] | null = null; // null = automatic best-fit layout
  @tracked selected: number | null = null;
  papers = PAPERS;

  get aspect() {
    let { widthMm, heightMm } = this.args.model;
    return widthMm && heightMm ? heightMm / widthMm : 1;
  }
  get page() {
    let s = this.sheet;
    if (s) return { pw: s.pw, ph: s.ph };
    let p = PAPERS.find((x) => x.key === this.paper) ?? PAPERS[1]!;
    return { pw: p.w, ph: p.h };
  }
  get autoItems(): Item[] {
    let s = this.sheet;
    if (!s || !this.perSheetAuto) return [];
    return sheetCells(s).map((c) => ({
      x: c.x + s!.cellW / 2,
      y: c.y + s!.cellH / 2,
      rot: s!.rotated ? 90 : 0,
    }));
  }
  get items() {
    return this.custom ?? this.autoItems;
  }
  // Resizing a sticker on the phone / bottle / laptop sets the one size used everywhere.
  resizeTo = (w: number) => {
    this.widthMm = round1(clamp(w, 5, 1000));
    this.custom = null;
  };
  setItems = (items: Item[]) => {
    this.custom = items;
  };
  select = (i: number | null) => {
    this.selected = i;
  };
  resetLayout = () => {
    this.custom = null;
    this.selected = null;
  };
  addItem = () => {
    let { pw, ph } = this.page;
    this.custom = [...this.items, { x: pw / 2, y: ph / 2, rot: 0 }];
    this.selected = this.custom.length - 1;
    this.view = 'sheet';
  };
  rotateSelected = () => {
    let i = this.selected;
    if (i == null) return;
    this.custom = this.items.map((it, j) =>
      j === i ? { ...it, rot: (it.rot + 90) % 360 } : it,
    );
  };
  removeSelected = () => {
    let i = this.selected;
    if (i == null) return;
    this.custom = this.items.filter((_, j) => j !== i);
    this.selected = null;
  };
  get selectedItem() {
    return this.selected == null ? null : this.items[this.selected];
  }

  get w() {
    return round1(this.widthMm ?? this.args.model.widthMm ?? 0);
  }
  get h() {
    let { widthMm, heightMm } = this.args.model;
    return widthMm && heightMm ? round1((this.w * heightMm) / widthMm) : 0;
  }
  get px() {
    return { w: mmToPx(this.w), h: mmToPx(this.h) };
  }
  get sheet() {
    return this.w && this.h ? bestSheet(this.paper, this.w, this.h) : null;
  }
  get perSheetAuto() {
    let s = this.sheet;
    return s ? s.cols * s.rows : 0;
  }
  get perSheet() {
    return this.items.length;
  }
  get tooBig() {
    return this.px.w > MAX_PX || this.px.h > MAX_PX;
  }

  setWidth = (e: Event) => {
    let v = parseFloat((e.target as HTMLInputElement).value);
    this.widthMm = Number.isFinite(v) && v > 0 ? Math.min(v, 1000) : null;
    this.resetLayout();
  };
  choosePaper = (key: string) => {
    this.paper = key;
    this.view = 'sheet';
    this.resetLayout();
  };
  show = (v: 'sticker' | 'sheet') => {
    this.view = v;
  };

  run = async (what: string, job: () => Promise<void>) => {
    this.busy = what;
    this.error = '';
    try {
      await job();
    } catch (e) {
      this.error = e instanceof Error ? e.message : String(e);
    } finally {
      this.busy = '';
    }
  };
  downloadPng = () =>
    this.run('png', async () => {
      let img = await loadImage(artUrl(this.args.model));
      let { canvas, ctx } = makeCanvas(this.px.w, this.px.h);
      ctx.drawImage(img, 0, 0, this.px.w, this.px.h);
      save(await toBlob(canvas), `${this.name}.png`);
    });
  artworkText = async () => {
    let res = await fetch(artUrl(this.args.model));
    if (!res.ok) throw new Error(`Could not load the artwork (${res.status}).`);
    return res.text();
  };
  downloadCutSvg = () =>
    this.run('cut-svg', async () => {
      let svg = cutFileSvg(await this.artworkText(), this.w, this.h);
      save(new Blob([svg], { type: 'image/svg+xml' }), `${this.name}-cut.svg`);
    });
  downloadCutPdf = () =>
    this.run('cut-pdf', async () => {
      let pdf = await cutFilePdf(await this.artworkText(), this.w, this.h);
      save(
        new Blob([pdf], { type: 'application/pdf' }),
        `${this.name}-cut.pdf`,
      );
    });
  downloadSheet = () =>
    this.run('sheet', async () => {
      if (!this.items.length) throw new Error('No stickers on the sheet.');
      let { pw, ph } = this.page;
      let img = await loadImage(artUrl(this.args.model));
      let k = PRINT_DPI / 25.4;
      let { canvas, ctx } = makeCanvas(Math.round(pw * k), Math.round(ph * k));
      ctx.fillStyle = '#ffffff';
      ctx.fillRect(0, 0, canvas.width, canvas.height);
      let { w, h } = this;
      for (let it of this.items) {
        ctx.save();
        ctx.translate(it.x * k, it.y * k);
        ctx.rotate((it.rot * Math.PI) / 180);
        ctx.drawImage(img, (-w / 2) * k, (-h / 2) * k, w * k, h * k);
        ctx.restore();
      }
      save(await toBlob(canvas), `${this.name}-${this.paper}-sheet.png`);
    });
  get name() {
    return slug(this.args.model.cardTitle ?? 'sticker');
  }

  <template>
    <article class='sticker'>
      <div class='stage'>
        <div class='stage-head'>
          <div class='toggle' role='group' aria-label='Preview'>
            <button
              type='button'
              aria-pressed={{if (eq this.view 'sticker') 'true' 'false'}}
              {{on 'click' (fn this.show 'sticker')}}
            >Sticker</button>
            <button
              type='button'
              aria-pressed={{if (eq this.view 'sheet') 'true' 'false'}}
              {{on 'click' (fn this.show 'sheet')}}
            >{{this.paper}} sheet</button>
          </div>
          {{#if (eq this.view 'sheet')}}
            <div class='tools' role='toolbar' aria-label='Sheet layout'>
              <button type='button' {{on 'click' this.addItem}}>+ Add</button>
              <button
                type='button'
                disabled={{if this.selectedItem false true}}
                {{on 'click' this.rotateSelected}}
              >Rotate</button>
              <button
                type='button'
                disabled={{if this.selectedItem false true}}
                {{on 'click' this.removeSelected}}
              >Remove</button>
              <button
                type='button'
                disabled={{if this.custom false true}}
                {{on 'click' this.resetLayout}}
              >Reset</button>
            </div>
          {{/if}}
        </div>
        <div class='stage-body'>
          {{#if @model.artwork}}
            {{#if (eq this.view 'sheet')}}
              <SheetView
                @src={{artUrl @model}}
                @pw={{this.page.pw}}
                @ph={{this.page.ph}}
                @w={{this.w}}
                @aspect={{this.aspect}}
                @items={{this.items}}
                @selected={{this.selected}}
                @onChange={{this.setItems}}
                @onSelect={{this.select}}
              />
            {{else}}
              <img class='art' src={{artUrl @model}} alt={{@model.cardTitle}} />
            {{/if}}
          {{else}}
            <p class='stage-hint'>Edit this card to link your SVG artwork and
              set its size in mm.</p>
          {{/if}}
        </div>
        {{#if (eq this.view 'sheet')}}
          <p class='stage-hint'>Drag to move · arrows nudge, R rotates, Delete
            removes · resize on the phone, bottle or laptop</p>
        {{/if}}
      </div>
      <div class='info'>
        <h1><@fields.cardTitle /></h1>
        <p class='finish'><@fields.finish /></p>

        <label class='field'>
          <span>Print width</span>
          <input
            type='number'
            min='5'
            max='1000'
            step='1'
            value={{this.w}}
            {{on 'change' this.setWidth}}
          />
          <span>mm × {{this.h}} mm</span>
        </label>

        <div class='field'>
          <span>Paper</span>
          <div class='papers'>
            {{#each this.papers as |p|}}
              <button
                type='button'
                aria-pressed={{if (eq this.paper p.key) 'true' 'false'}}
                {{on 'click' (fn this.choosePaper p.key)}}
              >{{p.key}}</button>
            {{/each}}
          </div>
        </div>
        <p class='summary'>
          {{#if this.custom}}
            <strong>{{this.perSheet}} on this {{this.paper}} sheet</strong>
            (your layout). Red means past the 10 mm margin.
          {{else if this.perSheet}}
            <strong>{{this.perSheet}} per {{this.paper}} sheet</strong>
            ({{this.sheet.cols}}
            ×
            {{this.sheet.rows}}{{if this.sheet.rotated ', turned 90°'}}). 10 mm
            margin, 4 mm gap.
          {{else}}
            Too big for
            {{this.paper}}: try a bigger paper or a smaller width.
          {{/if}}
        </p>

        {{#if @model.artwork}}
          <div class='actions'>
            <button
              type='button'
              class='download'
              disabled={{if this.busy true (if this.perSheet false true)}}
              {{on 'click' this.downloadSheet}}
            >{{if
                (eq this.busy 'sheet')
                'Rendering…'
                'Download sheet PNG'
              }}</button>
            <button
              type='button'
              class='download secondary'
              disabled={{if this.busy true this.tooBig}}
              {{on 'click' this.downloadPng}}
            >{{if (eq this.busy 'png') 'Rendering…' 'Sticker PNG'}}</button>
            <a
              class='download secondary'
              href={{artUrl @model}}
              download
            >SVG</a>
            <button
              type='button'
              class='download secondary'
              disabled={{if this.busy true false}}
              {{on 'click' this.downloadCutPdf}}
            >{{if (eq this.busy 'cut-pdf') 'Building…' 'Cut PDF'}}</button>
            <button
              type='button'
              class='download secondary'
              disabled={{if this.busy true false}}
              {{on 'click' this.downloadCutSvg}}
            >{{if (eq this.busy 'cut-svg') 'Building…' 'Cut SVG'}}</button>
          </div>
          <p class='hint'>{{PRINT_DPI}}
            dpi. Sticker PNG is
            {{this.px.w}}
            ×
            {{this.px.h}}
            px, transparent outside the cut line (<code>#cut</code>). Cut PDF is
            what printers ask for: all vector, with the cut line as a 0.25 pt
            <code>CutContour</code>
            spot colour. Cut SVG is the same in SVG, the cut line plain magenta
            on a
            <code>CutContour</code>
            layer, for Illustrator or Inkscape.</p>
          {{#if this.error}}
            <p class='error' role='alert'>Export failed: {{this.error}}</p>
          {{/if}}
          <section class='scene'>
            <h2>Real size <span>drag the corner to resize</span></h2>
            <StickerScene
              @src={{artUrl @model}}
              @w={{this.w}}
              @h={{this.h}}
              @onResize={{this.resizeTo}}
            />
          </section>
        {{/if}}
      </div>
    </article>
    <style scoped>
      .sticker {
        display: grid;
        grid-template-columns: minmax(0, 1fr) minmax(20rem, 1fr);
        align-items: start;
        gap: var(--boxel-sp-xl);
        padding: var(--boxel-sp-xl);
        min-height: 100%;
        background: var(--background);
        color: var(--foreground);
      }
      .stage {
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-sm);
        height: 38rem;
        padding: var(--boxel-sp);
        border-radius: var(--boxel-border-radius-lg);
        background: var(--muted);
      }
      .stage-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .stage-body {
        flex: 1;
        min-height: 0;
        display: grid;
        grid-template-rows: minmax(0, 1fr); /* so tall artwork stays inside */
        place-items: center;
      }
      .art {
        width: 100%;
        max-height: 100%;
        object-fit: contain;
        filter: drop-shadow(0 0.25rem 0.75rem rgb(0 0 0 / 18%));
      }
      .toggle,
      .papers {
        display: flex;
        gap: var(--boxel-sp-xxxs);
        padding: var(--boxel-sp-xxxs);
        border-radius: var(--boxel-border-radius);
        background: var(--background);
        border: 1px solid var(--border);
      }
      .tools {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xxxs);
      }
      .tools button {
        padding: var(--boxel-sp-xxxs) var(--boxel-sp-xs);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-sm);
        background: var(--background);
        color: var(--foreground);
        font: inherit;
        font-size: var(--boxel-font-size-xs);
        cursor: pointer;
      }
      .tools button:disabled {
        opacity: 0.45;
        cursor: not-allowed;
      }
      .stage-hint {
        margin: 0;
        text-align: center;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .toggle button,
      .papers button {
        padding: var(--boxel-sp-xxxs) var(--boxel-sp-sm);
        border: none;
        border-radius: var(--boxel-border-radius-sm);
        background: none;
        color: var(--muted-foreground);
        font: inherit;
        font-size: var(--boxel-font-size-sm);
        cursor: pointer;
      }
      .toggle button[aria-pressed='true'],
      .papers button[aria-pressed='true'] {
        background: var(--primary);
        color: var(--primary-foreground);
        font-weight: 600;
      }
      h1 {
        margin: 0;
        font-size: var(--boxel-font-size-xl);
      }
      .finish {
        margin: var(--boxel-sp-xxxs) 0 var(--boxel-sp);
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground);
      }
      .field {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-xs);
        margin-top: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-sm);
      }
      .field > span:first-child {
        width: 5.5rem;
        color: var(--muted-foreground);
      }
      .field input {
        width: 5rem;
        padding: var(--boxel-sp-xxxs) var(--boxel-sp-xs);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-sm);
        background: var(--background);
        color: var(--foreground);
        font: inherit;
      }
      .summary {
        margin: var(--boxel-sp-xs) 0 var(--boxel-sp);
        font-size: var(--boxel-font-size-sm);
      }
      .actions {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
      }
      .download {
        display: inline-block;
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        border: 1px solid var(--primary);
        border-radius: var(--boxel-border-radius);
        background: var(--primary);
        color: var(--primary-foreground);
        font: inherit;
        font-weight: 600;
        text-decoration: none;
        cursor: pointer;
      }
      .download.secondary {
        background: none;
        border-color: var(--border);
        color: var(--foreground);
      }
      .download:disabled {
        opacity: 0.5;
        cursor: not-allowed;
      }
      .hint,
      .error {
        margin: var(--boxel-sp-xs) 0 0;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .error {
        color: var(--destructive);
      }
      .scene {
        margin-top: var(--boxel-sp);
      }
      h2 {
        margin: 0 0 var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-sm);
      }
      h2 span {
        margin-left: var(--boxel-sp-xs);
        font-weight: normal;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      @container (max-width: 40rem) {
        .sticker {
          grid-template-columns: 1fr;
        }
      }
    </style>
  </template>
}

// The paper drawn to scale with every sticker placed on it, margin dashed.
// Every sticker is the same size (@w); drag one to move it.
type Item = { x: number; y: number; rot: number }; // centre (mm), degrees
type Drag = {
  i: number;
  mode: 'move' | 'resize';
  start: DOMPoint;
  orig: Item;
  w: number;
};

export function svgPoint(e: PointerEvent) {
  let svg = (e.currentTarget as Element).closest('svg')!;
  return new DOMPoint(e.clientX, e.clientY).matrixTransform(
    svg.getScreenCTM()!.inverse(),
  );
}

// Dragging has to start on pointerdown, so it's wired here rather than with {{on}}.
export const onPointerDown = modifier(
  (el: Element, [handler]: [(e: PointerEvent) => void]) => {
    let listener = (e: Event) => handler(e as PointerEvent);
    el.addEventListener('pointerdown', listener);
    return () => el.removeEventListener('pointerdown', listener);
  },
);

class SheetView extends GlimmerComponent<{
  Args: {
    src: string;
    pw: number;
    ph: number;
    w: number;
    aspect: number; // height / width
    items: Item[];
    selected: number | null;
    onChange: (items: Item[]) => void;
    onSelect: (i: number | null) => void;
  };
}> {
  drag: Drag | null = null;
  margin = MARGIN;

  get viewBox() {
    return `0 0 ${this.args.pw} ${this.args.ph}`;
  }
  get marginW() {
    return this.args.pw - 2 * MARGIN;
  }
  get marginH() {
    return this.args.ph - 2 * MARGIN;
  }
  get views() {
    let { items, aspect, selected, pw, ph, w } = this.args;
    let views = items.map((it, i) => {
      let h = w * aspect;
      let turned = it.rot % 180 !== 0;
      let bw = turned ? h : w;
      let bh = turned ? w : h;
      return {
        i,
        transform: `translate(${it.x} ${it.y}) rotate(${it.rot})`,
        x: -w / 2,
        y: -h / 2,
        w,
        h,
        selected: i === selected,
        outside:
          it.x - bw / 2 < MARGIN ||
          it.y - bh / 2 < MARGIN ||
          it.x + bw / 2 > pw - MARGIN ||
          it.y + bh / 2 > ph - MARGIN,
        label: `Sticker ${i + 1}`,
      };
    });
    // draw the selected sticker last so it (and its resize handle) sits on top
    return views.sort((a, b) => Number(a.selected) - Number(b.selected));
  }

  update(i: number, item: Item) {
    this.args.onChange(this.args.items.map((it, j) => (j === i ? item : it)));
  }
  down = (e: PointerEvent) => {
    let target = e.target as Element;
    let item = target.closest('[data-sheet-item]') as HTMLElement | null;
    if (!item) return this.args.onSelect(null);
    let i = Number(item.dataset.sheetItem);
    e.preventDefault();
    this.args.onSelect(i);
    (e.currentTarget as Element).setPointerCapture(e.pointerId);
    this.drag = {
      i,
      mode: 'move',
      start: svgPoint(e),
      orig: { ...this.args.items[i]! },
      w: this.args.w,
    };
  };
  move = (ev: Event) => {
    let d = this.drag;
    if (!d) return;
    let p = svgPoint(ev as PointerEvent);
    let { pw, ph } = this.args;
    this.update(d.i, {
      ...d.orig,
      x: round1(clamp(d.orig.x + p.x - d.start.x, 0, pw)),
      y: round1(clamp(d.orig.y + p.y - d.start.y, 0, ph)),
    });
  };
  end = () => {
    this.drag = null;
  };
  key = (i: number, ev: Event) => {
    let e = ev as KeyboardEvent;
    let it = this.args.items[i]!;
    let step = e.shiftKey ? 10 : 1;
    let moves: Record<string, [number, number]> = {
      ArrowLeft: [-step, 0],
      ArrowRight: [step, 0],
      ArrowUp: [0, -step],
      ArrowDown: [0, step],
    };
    if (moves[e.key]) {
      let [dx, dy] = moves[e.key]!;
      this.update(i, { ...it, x: it.x + dx, y: it.y + dy });
    } else if (e.key === 'r' || e.key === 'R') {
      this.update(i, { ...it, rot: (it.rot + 90) % 360 });
    } else if (e.key === 'Delete' || e.key === 'Backspace') {
      this.args.onChange(this.args.items.filter((_, j) => j !== i));
      this.args.onSelect(null);
    } else {
      return;
    }
    e.preventDefault();
  };
  focus = (i: number) => {
    this.args.onSelect(i);
  };

  <template>
    <svg
      class='paper'
      viewBox={{this.viewBox}}
      role='group'
      aria-label='Print sheet. Drag stickers to move them.'
      {{onPointerDown this.down}}
      {{on 'pointermove' this.move}}
      {{on 'pointerup' this.end}}
      {{on 'pointercancel' this.end}}
    >
      <rect class='page' width={{@pw}} height={{@ph}} />
      <rect
        class='margin'
        x={{this.margin}}
        y={{this.margin}}
        width={{this.marginW}}
        height={{this.marginH}}
      />
      {{#each this.views key='i' as |v|}}
        <g
          class='item {{if v.selected "selected"}} {{if v.outside "outside"}}'
          transform={{v.transform}}
          data-sheet-item={{v.i}}
          tabindex='0'
          role='button'
          aria-label={{v.label}}
          aria-pressed={{if v.selected 'true' 'false'}}
          {{on 'focus' (fn this.focus v.i)}}
          {{on 'keydown' (fn this.key v.i)}}
        >
          <image
            href={{@src}}
            x={{v.x}}
            y={{v.y}}
            width={{v.w}}
            height={{v.h}}
            role='presentation'
          />
          {{#if v.selected}}
            <rect
              class='frame'
              x={{v.x}}
              y={{v.y}}
              width={{v.w}}
              height={{v.h}}
              role='presentation'
            />

          {{/if}}
        </g>
      {{/each}}
    </svg>
    <style scoped>
      .paper {
        width: 100%;
        height: 100%;
        touch-action: none;
        user-select: none;
        filter: drop-shadow(0 0.25rem 0.75rem rgb(0 0 0 / 18%));
      }
      .page {
        fill: #ffffff; /* paper is white whatever the theme */
      }
      .margin {
        fill: none;
        stroke: var(--border);
        stroke-width: 0.5;
        stroke-dasharray: 3 2;
        pointer-events: none;
      }
      .item {
        outline: none;
      }
      image {
        cursor: grab;
        filter: drop-shadow(0 0 0.6px rgb(0 0 0 / 45%));
      }
      .item:active image {
        cursor: grabbing;
      }
      .frame {
        fill: none;
        stroke: var(--ring, var(--primary));
        stroke-width: 0.8;
        stroke-dasharray: 2 1.5;
        pointer-events: none;
      }
      .outside .frame {
        stroke: var(--destructive);
      }
      .outside image {
        filter: drop-shadow(0 0 1.2px var(--destructive));
      }
      .handle {
        fill: var(--primary);
        stroke: var(--primary-foreground);
        stroke-width: 0.6;
        cursor: nwse-resize;
      }
      .item:focus-visible .frame {
        stroke-width: 1.4;
      }
    </style>
  </template>
}

// Everyday objects drawn to scale (1 unit = 1 mm) with the sticker stuck on each,
// so its real size reads at a glance. Ground line at y = GROUND.
const GROUND = 240;
const PHONE = { x: 0, w: 71.6, h: 147.6 }; // iPhone 15
const BOTTLE = { x: 100, w: 73, h: 205 }; // 750 ml bottle
const LAPTOP = { x: 205, w: 304, h: 212 }; // 13-inch laptop lid

type Spot = { x: number; y: number; rot: number };

class StickerScene extends GlimmerComponent<{
  Args: { src: string; w: number; h: number; onResize: (w: number) => void };
}> {
  @tracked spots: Spot[] = [
    { x: PHONE.x + PHONE.w / 2, y: GROUND - PHONE.h * 0.38, rot: -4 },
    { x: BOTTLE.x + BOTTLE.w / 2, y: GROUND - BOTTLE.h * 0.42, rot: 3 },
    { x: LAPTOP.x + LAPTOP.w * 0.7, y: GROUND - LAPTOP.h * 0.62, rot: -8 },
  ];
  @tracked selected: number | null = null;
  drag: Drag | null = null;

  get views() {
    let { w, h } = this.args;
    let views = this.spots.map((s, i) => ({
      i,
      transform: `translate(${s.x} ${s.y}) rotate(${s.rot})`,
      x: -w / 2,
      y: -h / 2,
      w,
      h,
      selected: i === this.selected,
      label: `Sticker on the ${['iPhone', 'bottle', 'laptop'][i]}`,
    }));
    return views.sort((a, b) => Number(a.selected) - Number(b.selected));
  }
  down = (e: PointerEvent) => {
    let target = e.target as Element;
    let item = target.closest('[data-scene-item]') as HTMLElement | null;
    if (!item) {
      this.selected = null;
      return;
    }
    let i = Number(item.dataset.sceneItem);
    e.preventDefault();
    this.selected = i;
    (e.currentTarget as Element).setPointerCapture(e.pointerId);
    this.drag = {
      i,
      mode: target.closest('[data-resize-handle]') ? 'resize' : 'move',
      start: svgPoint(e),
      orig: { ...this.spots[i]! },
      w: this.args.w,
    };
  };
  move = (ev: Event) => {
    let d = this.drag;
    if (!d) return;
    let p = svgPoint(ev as PointerEvent);
    if (d.mode === 'move') {
      this.spots = this.spots.map((s, j) =>
        j === d!.i
          ? {
              ...s,
              x: d!.orig.x + p.x - d!.start.x,
              y: d!.orig.y + p.y - d!.start.y,
            }
          : s,
      );
    } else {
      let from = Math.hypot(d.start.x - d.orig.x, d.start.y - d.orig.y) || 1;
      let to = Math.hypot(p.x - d.orig.x, p.y - d.orig.y);
      this.args.onResize((d.w * to) / from);
    }
  };
  end = () => {
    this.drag = null;
  };
  key = (i: number, ev: Event) => {
    let e = ev as KeyboardEvent;
    let step = e.shiftKey ? 10 : 1;
    if (e.key === '+' || e.key === '=') this.args.onResize(this.args.w + step);
    else if (e.key === '-') this.args.onResize(this.args.w - step);
    else return;
    e.preventDefault();
    this.selected = i;
  };
  focus = (i: number) => {
    this.selected = i;
  };

  phone = PHONE;
  bottle = BOTTLE;
  laptop = LAPTOP;
  ground = GROUND;
  phoneY = GROUND - PHONE.h;
  bottleY = GROUND - BOTTLE.h;
  capX = BOTTLE.x + BOTTLE.w / 2 - 20;
  capY = GROUND - BOTTLE.h - 26;
  camX = PHONE.x + 6;
  camY = GROUND - PHONE.h + 6;
  lens1 = { x: PHONE.x + 15, y: GROUND - PHONE.h + 15 };
  lens2 = { x: PHONE.x + 27, y: GROUND - PHONE.h + 27 };
  laptopY = GROUND - LAPTOP.h;
  labelY = GROUND + 14;
  handleR = 5;

  <template>
    <svg
      class='scene-art'
      viewBox='-8 0 525 262'
      role='img'
      aria-label='The sticker at real size on an iPhone, a water bottle and a 13-inch laptop. Drag the corner of a sticker to resize it.'
      {{onPointerDown this.down}}
      {{on 'pointermove' this.move}}
      {{on 'pointerup' this.end}}
      {{on 'pointercancel' this.end}}
    >
      <rect
        class='phone'
        x={{this.phone.x}}
        y={{this.phoneY}}
        width={{this.phone.w}}
        height={{this.phone.h}}
        rx='11'
      />
      <rect
        class='detail'
        x={{this.camX}}
        y={{this.camY}}
        width='30'
        height='30'
        rx='8'
      />
      <circle class='lens' cx={{this.lens1.x}} cy={{this.lens1.y}} r='5.5' />
      <circle class='lens' cx={{this.lens2.x}} cy={{this.lens2.y}} r='5.5' />

      <rect
        class='detail'
        x={{this.capX}}
        y={{this.capY}}
        width='40'
        height='30'
        rx='5'
      />
      <rect
        class='bottle'
        x={{this.bottle.x}}
        y={{this.bottleY}}
        width={{this.bottle.w}}
        height={{this.bottle.h}}
        rx='14'
      />

      <rect
        class='laptop'
        x={{this.laptop.x}}
        y={{this.laptopY}}
        width={{this.laptop.w}}
        height={{this.laptop.h}}
        rx='10'
      />

      <line
        class='ground'
        x1='-8'
        x2='517'
        y1={{this.ground}}
        y2={{this.ground}}
      />
      {{#each this.views key='i' as |v|}}
        <g
          class='item {{if v.selected "selected"}}'
          transform={{v.transform}}
          data-scene-item={{v.i}}
          tabindex='0'
          role='button'
          aria-label={{v.label}}
          aria-pressed={{if v.selected 'true' 'false'}}
          {{on 'focus' (fn this.focus v.i)}}
          {{on 'keydown' (fn this.key v.i)}}
        >
          <image
            href={{@src}}
            x={{v.x}}
            y={{v.y}}
            width={{v.w}}
            height={{v.h}}
            role='presentation'
          />
          {{#if v.selected}}
            <rect
              class='frame'
              x={{v.x}}
              y={{v.y}}
              width={{v.w}}
              height={{v.h}}
              role='presentation'
            />
            <circle
              class='handle'
              cx={{half v.w}}
              cy={{half v.h}}
              r={{this.handleR}}
              data-resize-handle
              role='presentation'
            />
          {{/if}}
        </g>
      {{/each}}
      <text class='label' x={{this.phone.x}} y={{this.labelY}}>iPhone 15</text>
      <text class='label' x={{this.bottle.x}} y={{this.labelY}}>Bottle</text>
      <text class='label' x={{this.laptop.x}} y={{this.labelY}}>13-inch laptop</text>
    </svg>
    <style scoped>
      .scene-art {
        display: block;
        width: 100%;
        height: auto;
        padding: var(--boxel-sp-sm);
        border-radius: var(--boxel-border-radius-lg);
        background: var(--muted);
      }
      .phone {
        fill: var(--foreground);
      }
      .bottle {
        fill: var(--primary);
      }
      .laptop {
        fill: var(--muted-foreground);
      }
      .detail {
        fill: var(--border);
      }
      .lens {
        fill: var(--foreground);
      }
      .scene-art {
        touch-action: none;
        user-select: none;
      }
      .item {
        outline: none;
      }
      image {
        cursor: grab;
        filter: drop-shadow(0 1px 1.5px rgb(0 0 0 / 30%));
      }
      .frame {
        fill: none;
        stroke: var(--ring, var(--primary));
        stroke-width: 1.2;
        stroke-dasharray: 3 2;
        pointer-events: none;
      }
      .item:focus-visible .frame {
        stroke-width: 2;
      }
      .handle {
        fill: var(--primary);
        stroke: var(--primary-foreground);
        stroke-width: 1;
        cursor: nwse-resize;
      }
      .ground {
        stroke: var(--border);
        stroke-width: 1;
      }
      .label {
        fill: var(--muted-foreground);
        font-family: var(--boxel-font-family-mono, monospace);
        font-size: 11px;
      }
    </style>
  </template>
}

// A print-ready sticker: one linked SVG whose #cut path is the die-cut line.
export class Sticker extends CardDef {
  static displayName = 'Sticker';
  static icon = StickerIcon;
  @field artwork = linksTo(SvgDef); // a link, so the file installs with the card
  @field widthMm = contains(NumberField);
  @field heightMm = contains(NumberField);
  @field finish = contains(StringField); // e.g. "Kiss-cut matte vinyl"

  static isolated = Isolated;
  static embedded = class Embedded extends Component<typeof Sticker> {
    <template>
      <div class='row'>
        {{#if @model.artwork}}
          <img src={{artUrl @model}} alt='' />
        {{/if}}
        <div>
          <strong><@fields.cardTitle /></strong>
          <span>{{@model.widthMm}}
            ×
            {{@model.heightMm}}
            mm ·
            <@fields.finish /></span>
        </div>
      </div>
      <style scoped>
        .row {
          display: flex;
          align-items: center;
          gap: var(--boxel-sp);
          padding: var(--boxel-sp);
        }
        img {
          width: 4rem;
          height: 4rem;
          object-fit: contain;
          flex-shrink: 0;
        }
        span {
          display: block;
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof Sticker> {
    <template>
      <div class='tile'>
        {{#if @model.artwork}}
          <img src={{artUrl @model}} alt='' />
        {{/if}}
        <strong><@fields.cardTitle /></strong>
      </div>
      <style scoped>
        .tile {
          display: flex;
          flex-direction: column;
          align-items: center;
          justify-content: center;
          gap: var(--boxel-sp-xxs);
          height: 100%;
          padding: var(--boxel-sp-xs);
          background: var(--muted);
          overflow: hidden;
        }
        img {
          flex: 1;
          min-height: 0;
          width: 100%;
          object-fit: contain;
        }
        strong {
          font-size: var(--boxel-font-size-xs);
          text-align: center;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
          max-width: 100%;
        }
        @container (max-height: 4rem) {
          .tile {
            flex-direction: row;
          }
          img {
            width: auto;
            height: 100%;
          }
        }
      </style>
    </template>
  };
}

export function artUrl(model: { artwork?: { url?: string | null } | null }) {
  return model.artwork?.url ?? '';
}

export const round1 = (n: number) => Math.round(n * 10) / 10;
export const clamp = (n: number, lo: number, hi: number) =>
  Math.min(Math.max(n, lo), hi);
export const half = (n: number) => n / 2;
const mmToPx = (mm: number) => Math.round((mm / 25.4) * PRINT_DPI);
export const slug = (s: string) =>
  s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '');

// Loads the SVG the same way the card's <img> does (signed in). Same-origin as
// the host, so the canvas isn't tainted.
export async function loadImage(src: string) {
  let img = new Image();
  img.src = src;
  await img.decode().catch(() => {
    throw new Error('Could not load the artwork.');
  });
  return img;
}

export function makeCanvas(w: number, h: number) {
  let canvas = document.createElement('canvas');
  canvas.width = w;
  canvas.height = h;
  return { canvas, ctx: canvas.getContext('2d')! };
}

export function toBlob(canvas: HTMLCanvasElement) {
  return new Promise<Blob>((resolve, reject) =>
    canvas.toBlob(
      (b) => (b ? resolve(b) : reject(new Error('Canvas export failed.'))),
      'image/png',
    ),
  );
}

const SVG_NS = 'http://www.w3.org/2000/svg';
const CUT_STROKE_MM = 0.25 * (25.4 / 72); // 0.25 pt, the usual hairline cut stroke
const CUT_COLOR = '#ff00ff'; // magenta, so the cut line never blends into artwork

// The artwork plus a copy of #cut drawn as an outline (no fill) in its own
// top-most group named CutContour, the convention sticker cutters look for.
// Sized to w × h mm so it matches the width chosen on the card.
// ponytail: the stroke width ignores scale transforms on #cut's own ancestors;
// fine for the flat SVGs in graphics/stickers/, revisit if artwork nests #cut in a scaled group.
// svg2pdf, Illustrator and most print tools ignore paint-order, so a shape with
// paint-order="stroke" (outline under the fill) would print with the outline on
// top, eating into thin letters. Split each into an outline-only copy underneath
// and a fill-only copy on top, which every tool draws the same way.
// ponytail: only the attribute form; paint-order set in CSS isn't seen.
function flattenPaintOrder(doc: Document) {
  for (let el of Array.from(doc.querySelectorAll('[paint-order^="stroke"]'))) {
    let under = el.cloneNode(true) as Element;
    under.removeAttribute('id');
    under.removeAttribute('paint-order');
    under.setAttribute('fill', 'none');
    el.removeAttribute('paint-order');
    el.setAttribute('stroke', 'none');
    el.before(under);
  }
}

function parseArtwork(svgText: string, w: number, h: number) {
  let doc = new DOMParser().parseFromString(svgText, 'image/svg+xml');
  flattenPaintOrder(doc);
  let svg = doc.documentElement;
  let cut = doc.getElementById('cut');
  if (svg.localName !== 'svg' || !cut) {
    throw new Error('The artwork has no #cut shape to turn into a cut line.');
  }
  let vb = (svg.getAttribute('viewBox') ?? '')
    .trim()
    .split(/[\s,]+/)
    .map(Number);
  if (vb.length !== 4 || !(vb[2] > 0) || !(vb[3] > 0) || !(w > 0) || !(h > 0)) {
    throw new Error('The artwork needs a viewBox and the sticker a size.');
  }
  return { doc, svg, cut, vb };
}

export function cutFileSvg(svgText: string, w: number, h: number) {
  let { doc, svg, cut, vb } = parseArtwork(svgText, w, h);
  let vbW = vb[2];
  svg.setAttribute('width', `${w}mm`);
  svg.setAttribute('height', `${h}mm`);

  let line = cut.cloneNode(true) as Element;
  for (let a of ['id', 'class', 'style']) line.removeAttribute(a);
  line.setAttribute('fill', 'none');
  line.setAttribute('stroke', CUT_COLOR);
  line.setAttribute(
    'stroke-width',
    String(+((CUT_STROKE_MM * vbW) / w).toFixed(4)),
  );

  let layer = doc.createElementNS(SVG_NS, 'g');
  layer.setAttribute('id', 'CutContour');
  let transforms: string[] = [];
  for (let p = cut.parentElement; p && p !== svg; p = p.parentElement) {
    let t = p.getAttribute('transform');
    if (t) transforms.unshift(t);
  }
  if (transforms.length) layer.setAttribute('transform', transforms.join(' '));
  layer.appendChild(line);
  svg.appendChild(layer);
  return new XMLSerializer().serializeToString(doc);
}

// Printer PDF libraries, loaded from the CDN only when someone clicks Cut PDF.
// jspdf is pinned to the exact version svg2pdf.js imports, so both share one copy.
const JSPDF = 'https://cdn.jsdelivr.net/npm/jspdf@2.5.1/+esm';
const SVG2PDF = 'https://cdn.jsdelivr.net/npm/svg2pdf.js@2.2.4/+esm';
const PDFLIB = 'https://cdn.jsdelivr.net/npm/pdf-lib@1.17.1/+esm';

// #cut as SVG path data, so one code path draws every shape.
function cutPathData(el: Element) {
  let n = (a: string) => parseFloat(el.getAttribute(a) ?? '0') || 0;
  switch (el.localName) {
    case 'path':
      return el.getAttribute('d') ?? '';
    case 'polygon':
      return `M${el.getAttribute('points')}Z`;
    case 'rect': {
      let [x, y, w, h] = [n('x'), n('y'), n('width'), n('height')];
      let rx = Math.min(n('rx') || n('ry'), w / 2);
      let ry = Math.min(n('ry') || rx, h / 2);
      if (!rx) return `M${x} ${y}H${x + w}V${y + h}H${x}Z`;
      let arc = (dx: number, dy: number) => `A${rx} ${ry} 0 0 1 ${dx} ${dy}`;
      return (
        `M${x + rx} ${y}H${x + w - rx}${arc(x + w, y + ry)}V${y + h - ry}` +
        `${arc(x + w - rx, y + h)}H${x + rx}${arc(x, y + h - ry)}V${y + ry}${arc(x + rx, y)}Z`
      );
    }
    default:
      throw new Error(
        `Cut PDF can't draw a <${el.localName}> cut shape yet. Use Cut SVG.`,
      );
  }
}

// Vector print PDF: the artwork drawn by svg2pdf, then #cut stroked on top as a
// 0.25 pt CutContour spot colour (100% magenta as its preview), the form
// sticker printers' RIP software reads as the cut path.
export async function cutFilePdf(svgText: string, w: number, h: number) {
  let { svg, cut, vb } = parseArtwork(svgText, w, h);
  for (let el: Element | null = cut; el && el !== svg; el = el.parentElement) {
    if (el.getAttribute('transform')) {
      throw new Error(
        'Cut PDF needs #cut outside transformed groups. Use Cut SVG.',
      );
    }
  }
  let d = cutPathData(cut);
  let [{ jsPDF }, { svg2pdf }, lib] = await Promise.all([
    import(JSPDF),
    import(SVG2PDF),
    import(PDFLIB),
  ]);

  // 1. Artwork. svg2pdf reads computed styles, so the SVG sits in the page while it draws.
  let host = document.createElement('div');
  host.style.cssText = 'position:fixed;left:-10000px;top:0;visibility:hidden';
  host.appendChild(document.importNode(svg, true));
  document.body.appendChild(host);
  let art: ArrayBuffer;
  try {
    let pdf = new jsPDF({
      unit: 'mm',
      format: [w, h],
      orientation: w > h ? 'l' : 'p',
    });
    await svg2pdf(host.firstElementChild!, pdf, {
      x: 0,
      y: 0,
      width: w,
      height: h,
    });
    art = pdf.output('arraybuffer');
  } finally {
    host.remove();
  }

  // 2. Cut line as a spot colour, on top.
  let {
    PDFDocument,
    PDFDict,
    PDFName,
    PDFNumber,
    PDFOperator,
    cmyk,
    drawSvgPath,
  } = lib;
  let doc = await PDFDocument.load(art);
  let page = doc.getPage(0);
  let { width: W, height: H } = page.getSize();
  let k = W / vb[2]; // pt per SVG unit
  let resources = page.node.Resources();
  let spaces = resources.lookupMaybe(PDFName.of('ColorSpace'), PDFDict);
  if (!spaces) {
    spaces = doc.context.obj({});
    resources.set(PDFName.of('ColorSpace'), spaces);
  }
  spaces.set(
    PDFName.of('CutContour'),
    doc.context.obj([
      'Separation',
      'CutContour',
      'DeviceCMYK',
      {
        FunctionType: 2,
        Domain: [0, 1],
        C0: [0, 0, 0, 0],
        C1: [0, 1, 0, 0],
        N: 1,
      },
    ]),
  );
  let ops = drawSvgPath(d, {
    x: -vb[0] * k,
    y: H + vb[1] * k,
    scale: k,
    borderColor: cmyk(0, 1, 0, 0),
    borderWidth: 0.25 / k, // drawn inside the scaled space, so 0.25 pt on the page
  });
  // drawSvgPath can only stroke in plain CMYK: swap that colour for the spot colour.
  let stroked = ops.flatMap((op: any) =>
    op.name === 'K'
      ? [
          PDFOperator.of('CS', [PDFName.of('CutContour')]),
          PDFOperator.of('SCN', [PDFNumber.of(1)]),
        ]
      : [op],
  );
  if (stroked.length === ops.length)
    throw new Error('Could not set the cut colour.');
  page.pushOperators(...stroked);
  return doc.save();
}

export function save(blob: Blob, name: string) {
  let a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = name;
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000);
}
