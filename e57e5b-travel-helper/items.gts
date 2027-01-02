// A thing you own (it outlives any one trip: its photos, where it lives at
// home, notes), one line on a trip's packing list (which points at a thing
// once the camera has found it), a bag, and one photo the phone took. The
// trip card watches them live, so the computer's checklist moves as the
// phone shoots.
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import DateTimeField from '@cardstack/base/datetime';
import ImageDef from '@cardstack/base/image-file-def';
import enumField from '@cardstack/base/enum';
import ShirtIcon from '@cardstack/boxel-icons/shirt';
import CameraIcon from '@cardstack/boxel-icons/camera';
import PackageIcon from '@cardstack/boxel-icons/package';
import LuggageIcon from '@cardstack/boxel-icons/luggage';
import { htmlSafe } from '@ember/template';
import { CATEGORIES, CATEGORY_NAMES, asCategory } from './travel-ai';
import { TripBase } from './trip-base';

export const STATUS_NAMES: Record<string, string> = {
  needed: 'Need',
  have: 'Have it',
  packed: 'Packed',
  leave: 'Leave home?',
  skip: 'Not bringing',
};

// the values each choice can hold ("leave" is how older trips stored a
// suggestion to leave something home; it still reads)
export const STATUSES = ['needed', 'have', 'packed', 'leave', 'skip'] as const;
export const KINDS = ['item', 'task'] as const;
export const SNAP_MODES = ['items', 'packing', 'bag', 'away'] as const;
export const SNAP_STATUSES = ['done', 'failed'] as const;
export const PHOTO_ROLES = ['look', 'stored'] as const;
const CategoryField = enumField(StringField, {
  options: [...CATEGORIES],
  displayName: 'Category',
});
const StatusField = enumField(StringField, {
  options: [...STATUSES],
  displayName: 'Status',
});
const KindField = enumField(StringField, {
  options: [...KINDS],
  displayName: 'Kind',
});
const SnapModeField = enumField(StringField, {
  options: [...SNAP_MODES],
  displayName: 'Mode',
});
const SnapStatusField = enumField(StringField, {
  options: [...SNAP_STATUSES],
  displayName: 'Status',
});
const PhotoRoleField = enumField(StringField, {
  options: [...PHOTO_ROLES],
  displayName: 'Role',
});

// a photo link's address: a linked image file, or (while it loads) nothing
export function src(v: unknown): string {
  if (!v) return '';
  if (typeof v === 'string') return v;
  const f = v as { url?: string; sourceUrl?: string; id?: string };
  return f.url || f.sourceUrl || f.id || '';
}
// a DateTimeField's value, written for people
export const stampText = (v: unknown) => {
  const d = v instanceof Date ? v : v ? new Date(String(v)) : null;
  return d && !isNaN(+d)
    ? d.toLocaleString('en-GB', {
        day: 'numeric',
        month: 'short',
        hour: '2-digit',
        minute: '2-digit',
      })
    : '';
};

// a line shows its thing's photo once it has one
function lineThing(m: any) {
  try {
    return m?.thing ?? null;
  } catch {
    return null;
  }
}

class ItemFitted extends Component<typeof PackItem> {
  get photo() {
    return src(lineThing(this.args.model)?.photo);
  }
  get cat() {
    return CATEGORY_NAMES[asCategory(this.args.model.itemCategory)];
  }
  get status() {
    return STATUS_NAMES[this.args.model.status ?? ''] ?? '';
  }
  <template>
    <div class='pi'>
      {{#if this.photo}}<img src={{this.photo}} alt='' />{{else}}<span
          class='ph'
        ></span>{{/if}}
      <div class='t'>
        <b>{{@model.itemName}}{{#if @model.qty}}{{#if (this.many @model.qty)}}
              ×{{@model.qty}}{{/if}}{{/if}}</b>
        <span>{{this.cat}} · {{this.status}}</span>
      </div>
    </div>
    <style scoped>
      .pi {
        height: 100%;
        box-sizing: border-box;
        padding: 8px 10px;
        display: flex;
        gap: 10px;
        align-items: center;
        overflow: hidden;
        background: #fbfaf7;
        color: #1d1c1a;
        font-family:
          ui-sans-serif,
          -apple-system,
          'Segoe UI',
          system-ui,
          sans-serif;
      }
      img,
      .ph {
        flex: none;
        width: 44px;
        height: 44px;
        border-radius: 8px;
        object-fit: cover;
        background: #ece8df;
      }
      .t {
        display: grid;
        min-width: 0;
      }
      b {
        font-size: 14px;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      span {
        font-size: 12px;
        color: #6b675f;
      }
    </style>
  </template>
  many = (n: number) => n > 1;
}

// the thing big, and where the camera saw it
export function boxStyle(raw: string | null | undefined) {
  try {
    const b = JSON.parse(raw ?? '');
    if (!Array.isArray(b) || b.length !== 4) return null;
    const [y0, x0, y1, x1] = b.map(
      (n: any) => Math.max(0, Math.min(1000, Number(n))) / 10,
    );
    return htmlSafe(
      `top:${y0}%;left:${x0}%;width:${x1 - x0}%;height:${y1 - y0}%`,
    );
  } catch {
    return null;
  }
}

class ItemView extends Component<typeof PackItem> {
  get thing() {
    return lineThing(this.args.model);
  }
  get photo() {
    return src(this.thing?.photo);
  }
  get snapPhoto() {
    return src(this.thing?.snapPhoto);
  }
  get cat() {
    return CATEGORY_NAMES[asCategory(this.args.model.itemCategory)];
  }
  get status() {
    return STATUS_NAMES[this.args.model.status ?? ''] ?? '';
  }
  get boxStyle() {
    return boxStyle(this.thing?.box);
  }
  <template>
    <article class='iv'>
      <div class='big'>{{#if this.photo}}<img
            src={{this.photo}}
            alt={{@model.itemName}}
          />{{else}}<span class='ph'>No photo yet: it fills in when the camera
            finds it.</span>{{/if}}</div>
      <div class='txt'>
        <h1>{{@model.itemName}}</h1>
        <p class='k'>{{this.cat}}
          ·
          {{this.status}}{{#if @model.need}} · bring {{@model.need}}{{/if}}{{#if
            @model.fromList
          }} · from {{@model.fromList}}{{/if}}</p>
        {{#if @model.why}}<p>{{@model.why}}</p>{{/if}}
        {{#if @model.note}}<p class='k'>{{@model.note}}</p>{{/if}}
        {{#if this.thing.storedAt}}<p class='k'>Lives:
            {{this.thing.storedAt}}</p>{{/if}}
        {{#if this.snapPhoto}}
          <p class='k'>Where the camera saw it</p>
          <div class='scan'><img
              src={{this.snapPhoto}}
              alt='Everything in that shot'
            />{{#if this.boxStyle}}<span
                class='box'
                style={{this.boxStyle}}
              ></span>{{/if}}</div>
        {{/if}}
      </div>
    </article>
    <style scoped>
      .iv {
        padding: 24px;
        display: grid;
        grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
        gap: 24px;
        max-width: 980px;
        margin: 0 auto;
        font-family:
          ui-sans-serif,
          -apple-system,
          'Segoe UI',
          system-ui,
          sans-serif;
        color: #1d1c1a;
      }
      @container (max-width: 640px) {
        .iv {
          grid-template-columns: 1fr;
        }
      }
      .big img {
        width: 100%;
        aspect-ratio: 1;
        object-fit: contain;
        border-radius: 14px;
        background: #f4f1ea;
      }
      .ph {
        display: grid;
        place-items: center;
        aspect-ratio: 1;
        border-radius: 14px;
        background: #ece8df;
        color: #6b675f;
        padding: 24px;
        text-align: center;
        font-size: 14px;
      }
      h1 {
        margin: 0 0 4px;
        font-size: 24px;
      }
      .k {
        color: #6b675f;
        font-size: 13px;
        margin: 8px 0 4px;
      }
      .scan {
        position: relative;
        border-radius: 10px;
        overflow: hidden;
      }
      .scan img {
        width: 100%;
        display: block;
      }
      .box {
        position: absolute;
        border: 2px solid #ffcf3f;
        border-radius: 6px;
        box-shadow: 0 0 0 9999px rgba(0, 0, 0, 0.35);
      }
    </style>
  </template>
}

// ─── a thing you own ───────────────────────────────────────────────────────
// the plain shapes the trip screen works with; the cards keep them as fields
export interface ThingPhoto {
  url: string;
  role: 'look' | 'stored'; // what it looks like, or where it was put away
  at: string;
  trip?: string;
  snap?: string; // the whole photo a cutout came from
  box?: string; // JSON box in that photo
  note?: string; // for "stored": the spot
}
export interface AiNote {
  text: string;
  at: string;
  photo?: string;
}

// one photo of a thing: what it looks like, or the spot it was put away in
export class ThingPhotoField extends FieldDef {
  static displayName = 'Thing photo';
  @field photo = linksTo(() => ImageDef);
  @field role = contains(PhotoRoleField);
  @field at = contains(DateTimeField);
  @field trip = linksTo(() => TripBase); // the trip it was taken on
  @field snap = linksTo(() => ImageDef); // the whole photo a cutout came from
  @field box = contains(StringField); // JSON [ymin, xmin, ymax, xmax], 0-1000, in that photo
  @field note = contains(StringField); // for "stored": the spot
}
// one remark the camera made about a thing, from one photo
export class CameraNoteField extends FieldDef {
  static displayName = 'Camera note';
  @field text = contains(StringField);
  @field at = contains(DateTimeField);
  @field photo = linksTo(() => ImageDef);
}

const isoOf = (v: unknown) => {
  const d = v instanceof Date ? v : v ? new Date(String(v)) : null;
  return d && !isNaN(+d) ? d.toISOString() : '';
};
const read = (get: () => any) => {
  try {
    return get();
  } catch {
    return undefined;
  }
};
export const photosOf = (t: any): ThingPhoto[] =>
  ((read(() => t?.photos) ?? []) as any[]).filter(Boolean).map((p) => ({
    url: src(read(() => p.photo)),
    role: p.role === 'stored' ? 'stored' : 'look',
    at: isoOf(p.at),
    trip: read(() => p.trip?.id) ?? undefined,
    snap: src(read(() => p.snap)) || undefined,
    box: p.box ?? undefined,
    note: p.note ?? undefined,
  }));
export const aiNotesOf = (t: any): AiNote[] =>
  ((read(() => t?.aiNotes) ?? []) as any[]).filter(Boolean).map((n) => ({
    text: n.text ?? '',
    at: isoOf(n.at),
    photo: src(read(() => n.photo)) || undefined,
  }));

// one Thing folded into another (the same thing, made twice): what the kept
// one takes from the other. Every photo and note joins it (a photo it already
// has isn't added twice), the user's notes are joined, and a fact the kept
// one lacks (size, weight, where it lives) comes over. Merging the same two
// again (a merge that stopped part way) adds nothing twice.
export function mergedThing(keep: any, gone: any): Record<string, any> {
  const ps = photosOf(keep);
  const seen = new Set(ps.map((p) => p.url));
  const ns = aiNotesOf(keep);
  const noteKey = (n: AiNote) => `${n.text}|${n.at ?? ''}`;
  const had = new Set(ns.map(noteKey));
  const mine = String(keep?.myNotes ?? '').trim();
  const theirs = String(gone?.myNotes ?? '').trim();
  const attrs: Record<string, any> = {
    photos: [...ps, ...photosOf(gone).filter((p) => !seen.has(p.url))],
    aiNotes: [...ns, ...aiNotesOf(gone).filter((n) => !had.has(noteKey(n)))],
    myNotes:
      [mine, theirs && !`\n${mine}\n`.includes(`\n${theirs}\n`) ? theirs : '']
        .filter(Boolean)
        .join('\n') || null,
  };
  const get = (t: any, k: string) => read(() => t?.[k]);
  if (!get(keep, 'photo') && get(gone, 'photo'))
    Object.assign(attrs, {
      photo: src(get(gone, 'photo')),
      snapPhoto: src(get(gone, 'snapPhoto')) || null,
      box: get(gone, 'box') ?? null,
    });
  for (const k of ['litres', 'kg', 'storedAt', 'storedBox', 'storedOn'])
    if (!get(keep, k) && get(gone, k)) attrs[k] = get(gone, k);
  if (!get(keep, 'storedPhoto') && get(gone, 'storedPhoto'))
    attrs.storedPhoto = src(get(gone, 'storedPhoto'));
  return attrs;
}
// how far along a line is: a merged line keeps the further of the two
export const statusRank = (status: unknown): number =>
  ({ packed: 3, have: 2, needed: 1, leave: 1 })[String(status)] ?? 0;

// what a card write needs: plain values become attributes, links become
// relationships (photos are image files, bags and trips are cards), and the
// photo and note lists become their fields with a link per entry
const FILE_LINKS = ['photo', 'snapPhoto', 'storedPhoto'];
const CARD_LINKS = ['trip', 'thing', 'bag', 'inherited', 'snap'];
const self = (v: unknown) => ({
  links: { self: v ? String((v as any)?.id ?? v) : null },
});
export function toDoc(values: Record<string, any>) {
  const attributes: Record<string, any> = {};
  const relationships: Record<string, any> = {};
  for (const [k, v] of Object.entries(values)) {
    if (FILE_LINKS.includes(k)) relationships[k] = self(src(v));
    else if (CARD_LINKS.includes(k)) relationships[k] = self(v);
    else if (k === 'photos' && Array.isArray(v)) {
      attributes.photos = (v as ThingPhoto[]).map((p) => ({
        role: p.role,
        at: p.at || null,
        box: p.box ?? null,
        note: p.note ?? null,
      }));
      // an entry's link is only written when known: one still loading keeps
      // the link it already has
      (v as ThingPhoto[]).forEach((p, i) => {
        if (p.url) relationships[`photos.${i}.photo`] = self(p.url);
        if (p.snap) relationships[`photos.${i}.snap`] = self(p.snap);
        if (p.trip) relationships[`photos.${i}.trip`] = self(p.trip);
      });
    } else if (k === 'aiNotes' && Array.isArray(v)) {
      attributes.aiNotes = (v as AiNote[]).map((n) => ({
        text: n.text,
        at: n.at || null,
      }));
      (v as AiNote[]).forEach((n, i) => {
        if (n.photo) relationships[`aiNotes.${i}.photo`] = self(n.photo);
      });
    } else attributes[k] = v instanceof Date ? v.toISOString() : v;
  }
  return { attributes, relationships };
}
export const LINK_KEYS = [...FILE_LINKS, ...CARD_LINKS, 'photos', 'aiNotes'];

export const day = (iso: unknown) => {
  const d = iso instanceof Date ? iso : iso ? new Date(String(iso)) : null;
  return d && !isNaN(+d)
    ? d.toLocaleDateString('en-GB', {
        day: 'numeric',
        month: 'short',
        year: 'numeric',
      })
    : '';
};

class ThingFitted extends Component<typeof Thing> {
  <template>
    <div class='th'>
      {{#if @model.photo}}<img src={{src @model.photo}} alt='' />{{else}}<span
          class='ph'
        ></span>{{/if}}
      <div class='t'>
        <b>{{@model.name}}</b>
        <span>{{if
            @model.storedAt
            @model.storedAt
            'Where it lives: not recorded'
          }}</span>
      </div>
    </div>
    <style scoped>
      .th {
        height: 100%;
        box-sizing: border-box;
        padding: 8px 10px;
        display: flex;
        gap: 10px;
        align-items: center;
        overflow: hidden;
        background: #fbfaf7;
        color: #1d1c1a;
        font-family:
          ui-sans-serif,
          -apple-system,
          'Segoe UI',
          system-ui,
          sans-serif;
      }
      img,
      .ph {
        flex: none;
        width: 44px;
        height: 44px;
        border-radius: 8px;
        object-fit: cover;
        background: #ece8df;
      }
      .t {
        display: grid;
        min-width: 0;
      }
      b,
      span {
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      b {
        font-size: 14px;
      }
      span {
        font-size: 12px;
        color: #6b675f;
      }
    </style>
  </template>
}

class ThingView extends Component<typeof Thing> {
  get cat() {
    return CATEGORY_NAMES[asCategory(this.args.model.category)];
  }
  get photos() {
    return photosOf(this.args.model).map((p) => ({
      ...p,
      label: p.role === 'stored' ? 'Where it lives' : 'Look',
      when: day(p.at),
    }));
  }
  get ai() {
    return aiNotesOf(this.args.model).map((n) => ({ ...n, when: day(n.at) }));
  }
  get stored() {
    return boxStyle(this.args.model.storedBox);
  }
  get storedOn() {
    return day(this.args.model.storedOn);
  }
  <template>
    <article class='tv'>
      <div class='big'>{{#if @model.photo}}<img
            src={{src @model.photo}}
            alt={{@model.name}}
          />{{else}}<span class='ph'>No photo yet: it fills in when the camera
            finds it.</span>{{/if}}</div>
      <div class='txt'>
        <p class='k'>{{this.cat}}</p>
        <h1>{{@model.name}}</h1>
        <section>
          <h2>Where it lives</h2>
          {{#if @model.storedAt}}
            <p class='spot'>{{@model.storedAt}}</p>
            {{#if this.storedOn}}<p class='k'>Put away
                {{this.storedOn}}</p>{{/if}}
            {{#if @model.storedPhoto}}<div class='scan'><img
                  src={{src @model.storedPhoto}}
                  alt='The spot it was put away in'
                />{{#if this.stored}}<span
                    class='box'
                    style={{this.stored}}
                  ></span>{{/if}}</div>{{/if}}
          {{else}}
            <p class='k'>Not recorded yet. After a trip, photograph it going
              back in “Put away” mode.</p>
          {{/if}}
        </section>
        {{#if @model.myNotes}}<section><h2>Your notes</h2><p
              class='pre'
            >{{@model.myNotes}}</p></section>{{/if}}
        {{#if this.ai.length}}
          <section>
            <h2>What the camera noticed</h2>
            <ul class='ai'>{{#each this.ai as |n|}}<li>{{n.text}}
                  <span class='k'>{{n.when}}</span></li>{{/each}}</ul>
          </section>
        {{/if}}
        {{#if this.photos.length}}
          <section>
            <h2>Photos</h2>
            <div class='gal'>{{#each this.photos as |p|}}<figure><img
                    src={{p.url}}
                    alt=''
                  /><figcaption>{{p.label}}
                    ·
                    {{p.when}}</figcaption></figure>{{/each}}</div>
          </section>
        {{/if}}
      </div>
    </article>
    <style scoped>
      .tv {
        padding: 24px;
        display: grid;
        grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
        gap: 24px;
        max-width: 980px;
        margin: 0 auto;
        font-family:
          ui-sans-serif,
          -apple-system,
          'Segoe UI',
          system-ui,
          sans-serif;
        color: #1d1c1a;
      }
      @container (max-width: 640px) {
        .tv {
          grid-template-columns: 1fr;
        }
      }
      .big img {
        width: 100%;
        aspect-ratio: 1;
        object-fit: contain;
        border-radius: 14px;
        background: #f4f1ea;
      }
      .ph {
        display: grid;
        place-items: center;
        aspect-ratio: 1;
        border-radius: 14px;
        background: #ece8df;
        color: #6b675f;
        padding: 24px;
        text-align: center;
        font-size: 14px;
      }
      .txt {
        display: grid;
        gap: 16px;
        align-content: start;
      }
      h1 {
        margin: 0;
        font-size: 24px;
      }
      h2 {
        margin: 0 0 6px;
        font-size: 12px;
        font-weight: 650;
        text-transform: uppercase;
        letter-spacing: 0.06em;
        color: #6b675f;
      }
      .k {
        color: #6b675f;
        font-size: 13px;
        margin: 0;
      }
      .spot {
        margin: 0 0 4px;
        font-size: 16px;
        font-weight: 600;
      }
      .pre {
        margin: 0;
        white-space: pre-wrap;
        font-size: 14px;
        line-height: 1.5;
      }
      .ai {
        margin: 0;
        padding-left: 16px;
        display: grid;
        gap: 4px;
        font-size: 14px;
      }
      .scan {
        position: relative;
        margin-top: 8px;
        border-radius: 10px;
        overflow: hidden;
      }
      .scan img {
        width: 100%;
        display: block;
      }
      .box {
        position: absolute;
        border: 2px solid #ffcf3f;
        border-radius: 6px;
        box-shadow: 0 0 0 9999px rgba(0, 0, 0, 0.35);
      }
      .gal {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(96px, 1fr));
        gap: 8px;
      }
      figure {
        margin: 0;
      }
      .gal img {
        width: 100%;
        aspect-ratio: 1;
        object-fit: cover;
        border-radius: 8px;
        display: block;
        background: #ece8df;
      }
      figcaption {
        font-size: 11px;
        color: #6b675f;
        margin-top: 3px;
      }
    </style>
  </template>
}

export class Thing extends CardDef {
  static displayName = 'Thing';
  static icon = PackageIcon;
  // the facts about it live here; a Pack Item linked to it shows these
  @field name = contains(StringField);
  @field category = contains(CategoryField);
  @field photo = linksTo(() => ImageDef); // the main "what it looks like" photo
  @field snapPhoto = linksTo(() => ImageDef); // the whole photo the main one was cut from
  @field box = contains(StringField); // where it was in that photo
  @field photos = containsMany(ThingPhotoField); // every photo of it
  @field litres = contains(NumberField); // packed volume of one
  @field kg = contains(NumberField); // weight of one
  @field seenAt = contains(DateTimeField);
  @field storedAt = contains(StringField); // where it lives, in words: "grey vacuum bag, top of the wardrobe"
  @field storedPhoto = linksTo(() => ImageDef); // the photo of it going there
  @field storedBox = contains(StringField);
  @field storedOn = contains(DateTimeField);
  @field myNotes = contains(TextAreaField); // theirs only: the AI never writes here
  @field aiNotes = containsMany(CameraNoteField); // what the camera noticed, each from one photo
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Thing) {
      return this.name ?? 'Thing';
    },
  });
  static isolated = ThingView;
  static embedded = ThingFitted;
  static fitted = ThingFitted;
}

class BagFitted extends Component<typeof Bag> {
  get photo() {
    return src(this.args.model.photo);
  }
  <template>
    <div class='bg'>
      {{#if this.photo}}<img src={{this.photo}} alt='' />{{else}}<span
          class='ph'
        ></span>{{/if}}
      <div class='t'>
        <b>{{if @model.name @model.name 'Bag'}}</b>
        <span>{{#if @model.litres}}{{@model.litres}} L{{/if}}{{#if
            @model.limitKg
          }} · up to {{@model.limitKg}} kg{{/if}}{{#if @model.removed}}
            · removed{{/if}}</span>
      </div>
    </div>
    <style scoped>
      .bg {
        height: 100%;
        box-sizing: border-box;
        padding: 8px 10px;
        display: flex;
        gap: 10px;
        align-items: center;
        overflow: hidden;
        background: #fbfaf7;
        color: #1d1c1a;
        font-family:
          ui-sans-serif,
          -apple-system,
          'Segoe UI',
          system-ui,
          sans-serif;
      }
      img,
      .ph {
        flex: none;
        width: 44px;
        height: 44px;
        border-radius: 8px;
        object-fit: cover;
        background: #ece8df;
      }
      .t {
        display: grid;
        min-width: 0;
      }
      b,
      span {
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      b {
        font-size: 14px;
      }
      span {
        font-size: 12px;
        color: #6b675f;
      }
    </style>
  </template>
}

// a bag for one trip: what the camera made of it, and the limit it holds
export class Bag extends CardDef {
  static displayName = 'Bag';
  static icon = LuggageIcon;
  @field trip = linksTo(() => TripBase);
  @field name = contains(StringField); // "Bag 1", or theirs
  @field type = contains(StringField); // what the camera called it: "cabin roller"
  @field colour = contains(StringField); // its main colour, as the camera saw it: tells two bags of one kind apart
  @field litres = contains(NumberField); // capacity
  @field kg = contains(NumberField); // its own empty weight
  @field carryOn = contains(BooleanField);
  @field note = contains(StringField);
  @field limitKg = contains(NumberField); // its weight limit; the trip's allowance stands in until set
  @field removed = contains(BooleanField); // not a bag of theirs after all
  @field photo = linksTo(() => ImageDef);
  @field snap = linksTo(() => Snap); // the photo that sized it
  @field addedAt = contains(DateTimeField); // bags are numbered in this order
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Bag) {
      return this.name || this.type || 'Bag';
    },
  });
  static isolated = BagFitted;
  static embedded = BagFitted;
  static fitted = BagFitted;
}

// a linked Thing's value, read safely (a link still loading reads as none)
function fromThing(item: PackItem, key: 'name' | 'category' | 'litres' | 'kg') {
  try {
    const t: any = item.thing;
    return t ? t[key] : undefined;
  } catch {
    return undefined;
  }
}

export class PackItem extends CardDef {
  static displayName = 'Pack Item';
  static icon = ShirtIcon;
  @field trip = linksTo(() => TripBase);
  @field thing = linksTo(() => Thing); // the thing it is, once the camera has found it (a need until then)
  // its own name, category and size stand until it is linked to a Thing,
  // which then holds them (a line from their own checklist keeps its name)
  @field name = contains(StringField);
  @field category = contains(CategoryField);
  @field status = contains(StatusField);
  @field qty = contains(NumberField); // how many the camera saw
  @field need = contains(NumberField); // how many the plan says to bring
  @field why = contains(StringField); // the plan's reason, or why to leave it
  @field leaveWhy = contains(StringField); // the AI suggests leaving it home, and why: theirs to take or not
  @field kept = contains(BooleanField); // they said keep it: not suggested again
  @field litres = contains(NumberField); // the plan's estimate, packed volume of one
  @field kg = contains(NumberField); // the plan's estimate, weight of one
  @field note = contains(StringField);
  @field bag = linksTo(() => Bag); // the bag it's packed in
  @field seenAt = contains(DateTimeField);
  @field fromList = contains(StringField); // the imported checklist it came from: keeps its wording, the planner leaves it alone
  @field kind = contains(KindField); // item (default) | task: something to do, not to pack; the camera ignores it
  @field inherited = linksTo(() => TripBase); // the earlier trip this line was copied from
  // what the line shows: the Thing's facts once linked, its own until then
  @field itemName = contains(StringField, {
    computeVia: function (this: PackItem) {
      return (this.fromList ? undefined : fromThing(this, 'name')) || this.name;
    },
  });
  @field itemCategory = contains(StringField, {
    computeVia: function (this: PackItem) {
      return fromThing(this, 'category') || this.category;
    },
  });
  @field itemLitres = contains(NumberField, {
    computeVia: function (this: PackItem) {
      return fromThing(this, 'litres') ?? this.litres;
    },
  });
  @field itemKg = contains(NumberField, {
    computeVia: function (this: PackItem) {
      return fromThing(this, 'kg') ?? this.kg;
    },
  });
  @field cardTitle = contains(StringField, {
    computeVia: function (this: PackItem) {
      return this.itemName ?? 'Pack Item';
    },
  });
  static isolated = ItemView;
  static embedded = ItemFitted;
  static fitted = ItemFitted;
}

class SnapFitted extends Component<typeof Snap> {
  <template>
    <div class='sn'>
      {{#if @model.photo}}<img src={{src @model.photo}} alt='' />{{/if}}
      <span class='m'>{{@model.mode}}</span>
    </div>
    <style scoped>
      .sn {
        position: relative;
        height: 100%;
        overflow: hidden;
        background: #1d1c1a;
      }
      img {
        width: 100%;
        height: 100%;
        object-fit: cover;
        display: block;
      }
      .m {
        position: absolute;
        left: 6px;
        bottom: 6px;
        padding: 3px 6px;
        border-radius: 5px;
        background: rgba(0, 0, 0, 0.6);
        color: #fff;
        font:
          600 10px/1 ui-sans-serif,
          system-ui,
          sans-serif;
        text-transform: uppercase;
        letter-spacing: 0.05em;
      }
    </style>
  </template>
}

class SnapView extends Component<typeof Snap> {
  <template>
    <article class='sv'>
      {{#if @model.photo}}<img
          src={{src @model.photo}}
          alt='What the camera saw'
        />{{/if}}
      <div class='txt'>
        <p class='k'>{{@model.mode}}
          ·
          {{stampText @model.takenAt}}
          ·
          {{@model.status}}</p>
        <pre>{{@model.found}}</pre>
        {{#if @model.notes}}<p>{{@model.notes}}</p>{{/if}}
      </div>
    </article>
    <style scoped>
      .sv {
        padding: 24px;
        display: grid;
        gap: 16px;
        max-width: 820px;
        margin: 0 auto;
        font-family:
          ui-sans-serif,
          -apple-system,
          'Segoe UI',
          system-ui,
          sans-serif;
        color: #1d1c1a;
      }
      img {
        width: 100%;
        border-radius: 12px;
      }
      .k {
        margin: 0;
        color: #6b675f;
        font-size: 13px;
      }
      pre {
        white-space: pre-wrap;
        font:
          13px/1.5 ui-monospace,
          monospace;
        margin: 8px 0 0;
      }
    </style>
  </template>
}

export class Snap extends CardDef {
  static displayName = 'Snap';
  static icon = CameraIcon;
  @field trip = linksTo(() => TripBase);
  @field photo = linksTo(() => ImageDef);
  @field mode = contains(SnapModeField);
  @field takenAt = contains(DateTimeField);
  @field status = contains(SnapStatusField);
  @field found = contains(TextAreaField); // what it saw, a line per thing
  @field notes = contains(TextAreaField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Snap) {
      return `${this.mode ?? 'photo'} · ${stampText(this.takenAt)}`;
    },
  });
  static isolated = SnapView;
  static embedded = SnapFitted;
  static fitted = SnapFitted;
}
