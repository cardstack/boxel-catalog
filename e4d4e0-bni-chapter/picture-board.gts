import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { FieldDef, Component, contains, field } from '@cardstack/base/card-api';
import NumberField from '@cardstack/base/number';
import LayoutIcon from '@cardstack/boxel-icons/layout-dashboard';

// Where one picture sits on a board, in percent of the board's width/height,
// so the same layout looks the same at any size (member page, slide, PDF).
export class PicturePlacement extends FieldDef {
  static displayName = 'Picture Placement';
  static icon = LayoutIcon;
  @field x = contains(NumberField);
  @field y = contains(NumberField);
  @field w = contains(NumberField);
  @field h = contains(NumberField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span>{{@model.x}}%, {{@model.y}}% · {{@model.w}}×{{@model.h}}%</span>
    </template>
  };
}

export interface Place {
  x: number;
  y: number;
  w: number;
  h: number;
}

interface Signature {
  Element: HTMLDivElement;
  Args: {
    pictures: { url?: string }[];
    // same order as pictures; a missing entry falls back to a grid slot
    layout?: (Partial<Place> | undefined)[];
    editable?: boolean;
    onMove?: (index: number, place: Place) => void;
    onAdd?: () => void;
  };
}

const clamp = (v: number, lo: number, hi: number) =>
  Math.min(hi, Math.max(lo, v));
const round = (v: number) => Math.round(v * 10) / 10;

// The starting grid: 3 across up to six pictures, then 4 across.
export function gridPlace(i: number, count: number): Place {
  let cols = count > 6 ? 4 : 3;
  let rows = Math.max(Math.ceil(count / cols), 1);
  let cw = 100 / cols;
  let rh = Math.min(100 / rows, cw);
  return {
    x: round((i % cols) * cw + 1),
    y: round(Math.floor(i / cols) * rh + 1),
    w: round(cw - 2),
    h: round(rh - 2),
  };
}

// A board of pictures you drag to move and pull by the corner to resize.
// It only draws and reports: the caller saves each finished move.
export class PictureBoard extends GlimmerComponent<Signature> {
  // the one picture being dragged, drawn from here until the caller saves
  @tracked live: { index: number; place: Place } | undefined;
  @tracked top: number | undefined;

  get items() {
    let n = this.args.pictures.length;
    return this.args.pictures.map((p, i) => {
      let saved = this.args.layout?.[i];
      let place =
        this.live?.index === i
          ? this.live.place
          : saved?.x != null && saved?.y != null && saved?.w && saved?.h
            ? { x: saved.x, y: saved.y, w: saved.w, h: saved.h }
            : gridPlace(i, n);
      return {
        url: p.url,
        index: i,
        place,
        style: htmlSafe(
          `left:${place.x}%;top:${place.y}%;width:${place.w}%;height:${place.h}%;z-index:${this.top === i ? 2 : 1}`,
        ),
      };
    });
  }

  start = (index: number, mode: 'move' | 'size', e: Event) => {
    let event = e as PointerEvent;
    if (!this.args.editable || event.button !== 0) {
      return;
    }
    event.preventDefault();
    event.stopPropagation();
    let board = (event.currentTarget as HTMLElement).closest(
      '[data-picture-board]',
    ) as HTMLElement;
    let rect = board.getBoundingClientRect();
    if (!rect.width || !rect.height) {
      return;
    }
    let from = this.items[index].place;
    let sx = event.clientX;
    let sy = event.clientY;
    this.top = index;
    this.live = { index, place: from };

    let move = (e: PointerEvent) => {
      let dx = ((e.clientX - sx) / rect.width) * 100;
      let dy = ((e.clientY - sy) / rect.height) * 100;
      let place =
        mode === 'move'
          ? {
              ...from,
              x: round(clamp(from.x + dx, 0, 100 - from.w)),
              y: round(clamp(from.y + dy, 0, 100 - from.h)),
            }
          : {
              ...from,
              w: round(clamp(from.w + dx, 8, 100 - from.x)),
              h: round(clamp(from.h + dy, 8, 100 - from.y)),
            };
      this.live = { index, place };
    };
    let end = () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', end);
      window.removeEventListener('pointercancel', end);
      let done = this.live;
      this.live = undefined;
      if (done && done.place !== from) {
        this.args.onMove?.(index, done.place);
      }
    };
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', end);
    window.addEventListener('pointercancel', end);
  };

  add = () => this.args.onAdd?.();

  <template>
    {{! a drag has to begin on pointer down; there is no click to wait for }}
    {{! template-lint-disable no-pointer-down-event-binding }}
    <div
      class='board {{if @editable "editable"}}'
      data-picture-board
      ...attributes
    >
      {{#each this.items as |item|}}
        {{#if item.url}}<figure
            class='picture'
            style={{item.style}}
            {{on 'pointerdown' (fn this.start item.index 'move')}}
          >
            <img src={{item.url}} alt='' draggable='false' />
            {{#if @editable}}
              <span
                class='handle'
                role='presentation'
                {{on 'pointerdown' (fn this.start item.index 'size')}}
              ></span>
            {{/if}}
          </figure>{{/if}}
      {{/each}}
      {{#if @editable}}
        {{#if @onAdd}}
          <button type='button' class='add' {{on 'click' this.add}}>+ Add
            picture</button>
        {{/if}}
      {{/if}}
    </div>
    <style scoped>
      .board {
        position: relative;
        width: 100%;
        aspect-ratio: 1;
        container-type: inline-size;
      }
      .picture {
        position: absolute;
        margin: 0;
        touch-action: none;
      }
      .picture img {
        width: 100%;
        height: 100%;
        object-fit: contain;
        user-select: none;
        pointer-events: none;
      }
      .editable .picture {
        cursor: grab;
      }
      .editable .picture:active {
        cursor: grabbing;
      }
      .editable:hover {
        outline: 1px dashed var(--border, var(--boxel-border-color));
      }
      .editable .picture:hover {
        outline: 1px solid var(--ring, var(--boxel-highlight));
      }
      .handle {
        position: absolute;
        right: -0.375rem;
        bottom: -0.375rem;
        width: 0.75rem;
        height: 0.75rem;
        border-radius: 50%;
        background: var(--ring, var(--boxel-highlight));
        border: 2px solid var(--background, var(--boxel-light));
        cursor: nwse-resize;
        opacity: 0;
      }
      .picture:hover .handle {
        opacity: 1;
      }
      .add {
        position: absolute;
        right: 0.5rem;
        bottom: 0.5rem;
        z-index: 3;
        padding: 0.25rem 0.75rem;
        border: 1px solid var(--border, var(--boxel-border-color));
        border-radius: 999px;
        background: var(--background, var(--boxel-light));
        color: var(--foreground, var(--boxel-dark));
        font: inherit;
        font-size: 0.75rem;
        cursor: pointer;
        opacity: 0;
      }
      .board:hover .add,
      .add:focus-visible {
        opacity: 1;
      }
    </style>
  </template>
}
