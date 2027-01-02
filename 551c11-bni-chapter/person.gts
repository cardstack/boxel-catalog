import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { on } from '@ember/modifier';
import {
  CardDef,
  Component,
  FieldDef,
  contains,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import ImageDef from '@cardstack/base/image-file-def';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import UserIcon from '@cardstack/boxel-icons/user';
import CropIcon from '@cardstack/boxel-icons/crop';

// Where a photo sits in its round frame, so a photo of any size or shape can
// be used: x and y are the point to centre on (0-100, 50 = middle), zoom is
// 1 (fills the circle) and up.
export class PhotoFrame extends FieldDef {
  static displayName = 'Photo Frame';
  static icon = CropIcon;
  @field x = contains(NumberField);
  @field y = contains(NumberField);
  @field zoom = contains(NumberField);

  static embedded = class Embedded extends Component<typeof PhotoFrame> {
    <template>
      <span>{{if @model.x @model.x 50}}% ·
        {{if @model.y @model.y 50}}% ·
        {{if @model.zoom @model.zoom 1}}×</span>
    </template>
  };
}

const clamp = (v: number, lo: number, hi: number) =>
  Math.min(hi, Math.max(lo, v));
const round = (v: number, by = 10) => Math.round(v * by) / by;

// A photo in a circle, framed by a PhotoFrame. The caller sets the width.
export class Portrait extends GlimmerComponent<{
  Args: {
    url?: string | null;
    frame?: {
      x?: number | null;
      y?: number | null;
      zoom?: number | null;
    } | null;
    alt?: string;
  };
  Element: HTMLSpanElement;
}> {
  get imgStyle() {
    let f = this.args.frame;
    let x = f?.x ?? 50;
    let y = f?.y ?? 50;
    let zoom = Math.max(f?.zoom ?? 1, 1);
    // 0–100 picks the point of the photo to zoom on; past either edge the
    // photo slides over, so a face can be moved even with no zoom
    let ox = clamp(x, 0, 100);
    let oy = clamp(y, 0, 100);
    return htmlSafe(
      `object-position: ${ox}% ${oy}%; transform-origin: ${ox}% ${oy}%; transform: translate(${round(ox - x)}%, ${round(oy - y)}%) scale(${zoom})`,
    );
  }
  <template>
    <span class='portrait' ...attributes>
      {{#if @url}}
        <img src={{@url}} alt={{if @alt @alt ''}} style={{this.imgStyle}} />
      {{/if}}
    </span>
    <style scoped>
      .portrait {
        display: block;
        aspect-ratio: 1;
        overflow: hidden;
        border-radius: 50%;
        background: var(--muted, var(--boxel-100));
        flex-shrink: 0;
      }
      img {
        display: block;
        width: 100%;
        height: 100%;
        object-fit: cover;
      }
    </style>
  </template>
}

// A round photo you drag to place in its circle; scroll (or the slider) zooms.
// Each finished move saves the person's photoFrame, so every circle that
// shows them follows.
export class PhotoAdjuster extends GlimmerComponent<{
  Args: {
    model: Partial<Pick<BniPerson, 'name' | 'photo' | 'photoFrame'>>;
  };
}> {
  // the frame while a drag is under way, drawn from here until it is saved
  @tracked live: { x: number; y: number; zoom: number } | undefined;

  get frame() {
    let f = this.args.model.photoFrame;
    return this.live ?? { x: f?.x ?? 50, y: f?.y ?? 50, zoom: f?.zoom ?? 1 };
  }
  save = (next: { x: number; y: number; zoom: number }) => {
    let model = this.args.model;
    if (!model.photoFrame) model.photoFrame = new PhotoFrame();
    model.photoFrame!.x = next.x;
    model.photoFrame!.y = next.y;
    model.photoFrame!.zoom = next.zoom;
  };
  drag = (e: Event) => {
    let event = e as PointerEvent;
    if (event.button !== 0) return;
    event.preventDefault();
    let box = (event.currentTarget as HTMLElement).getBoundingClientRect();
    if (!box.width) return;
    let from = this.frame;
    let sx = event.clientX;
    let sy = event.clientY;
    // dragging the photo right shows more of its left side, so x goes down
    let move = (e: PointerEvent) => {
      let k = 100 / box.width / from.zoom;
      this.live = {
        ...from,
        x: clamp(round(from.x - (e.clientX - sx) * k), -50, 150),
        y: clamp(round(from.y - (e.clientY - sy) * k), -50, 150),
      };
    };
    let end = () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', end);
      window.removeEventListener('pointercancel', end);
      if (this.live) this.save(this.live);
      this.live = undefined;
    };
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', end);
    window.addEventListener('pointercancel', end);
  };
  wheel = (e: Event) => {
    let event = e as WheelEvent;
    event.preventDefault();
    let f = this.frame;
    this.save({
      ...f,
      zoom: clamp(round(f.zoom - event.deltaY * 0.002, 100), 1, 4),
    });
  };
  setZoom = (event: Event) => {
    let zoom = Number((event.target as HTMLInputElement).value);
    this.save({ ...this.frame, zoom });
  };
  <template>
    {{#if @model.photo.url}}
      <div class='photo-box'>
        {{! a drag has to begin on pointer down; there is no click to wait for }}
        {{! template-lint-disable no-pointer-down-event-binding }}
        <Portrait
          class='photo'
          title='Drag to move the face, scroll to zoom'
          @url={{@model.photo.url}}
          @frame={{this.frame}}
          @alt={{@model.name}}
          {{on 'pointerdown' this.drag}}
          {{on 'wheel' this.wheel passive=false}}
        />
        <label class='zoom'>Drag the photo to move it · zoom
          <input
            type='range'
            min='1'
            max='4'
            step='0.05'
            value={{this.frame.zoom}}
            {{on 'input' this.setZoom}}
          /></label>
      </div>
    {{/if}}
    <style scoped>
      .photo-box {
        display: grid;
        gap: var(--boxel-sp-xs);
        width: 9rem;
        flex-shrink: 0;
      }
      .photo {
        width: 9rem;
      }
      .photo {
        cursor: grab;
        touch-action: none;
      }
      .photo:active {
        cursor: grabbing;
      }
      .zoom {
        display: grid;
        margin-top: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .zoom input {
        width: 100%;
        accent-color: var(--primary);
      }
    </style>
  </template>
}

// What every person in the chapter's slides has: a name and a round photo.
// Members (ReferralPartner) and directors (Director) both build on it.
export class BniPerson extends CardDef {
  static displayName = 'BNI Person';
  static icon = UserIcon;

  @field name = contains(StringField);
  // Profile photo, a file in this realm's photos/ folder.
  @field photo = linksTo(ImageDef);
  // how the photo sits in its circle (adjust on the person's page)
  @field photoFrame = contains(PhotoFrame);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: BniPerson) {
      return this.name?.length
        ? this.name
        : `Untitled ${this.constructor.displayName}`;
    },
  });

  // the card's thumbnail (search, pickers, links) is the person's photo
  @field cardThumbnailURL = contains(StringField, {
    computeVia: function (this: BniPerson) {
      return (
        this.photo?.url ??
        this.cardInfo?.cardThumbnail?.url ??
        this.cardInfo?.cardThumbnailURL
      );
    },
  });

  static isolated = class Isolated extends Component<typeof BniPerson> {
    <template>
      <article class='person'>
        <PhotoAdjuster @model={{@model}} />
        <h1>{{@model.name}}</h1>
      </article>
      <style scoped>
        .person {
          display: flex;
          align-items: flex-start;
          gap: var(--boxel-sp-lg);
          padding: var(--boxel-sp-xl);
        }
        h1 {
          margin: 0;
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof BniPerson> {
    <template>
      <strong>{{@model.name}}</strong>
    </template>
  };

  static fitted = class Fitted extends Component<typeof BniPerson> {
    <template>
      <strong>{{@model.name}}</strong>
    </template>
  };
}
