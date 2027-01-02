import { FieldDef, Component, contains, field } from '@cardstack/base/card-api';
import NumberField from '@cardstack/base/number';
import StringField from '@cardstack/base/string';
import RulerIcon from '@cardstack/boxel-icons/ruler';
import { on } from '@ember/modifier';

// Millimetres per unit. A LengthField keeps the number as typed plus its unit;
// code that measures reads it in mm with lengthMm().
export const UNITS = { mm: 1, cm: 10, in: 25.4, ft: 304.8 } as const;
export type Unit = keyof typeof UNITS;
const STEP: Record<Unit, number> = { mm: 1, cm: 0.5, in: 0.25, ft: 0.05 };
const DIGITS: Record<Unit, number> = { mm: 0, cm: 1, in: 2, ft: 3 };

export const isUnit = (u: unknown): u is Unit =>
  typeof u === 'string' && u in UNITS;

export function inUnit(mm: number, u: Unit) {
  let f = 10 ** DIGITS[u];
  return Math.round((mm / UNITS[u]) * f) / f;
}
// Unrounded, for the number that is stored; inUnit() is for showing it.
export const exactInUnit = (mm: number, u: Unit) => mm / UNITS[u];
export const showLength = (mm: number, u: Unit) => `${inUnit(mm, u)} ${u}`;
// "61 × 183 cm", or "2 ft × 183 cm" when the two sides use different units
export function showSize(w: number, uw: Unit, h: number, uh: Unit) {
  return uw === uh
    ? `${inUnit(w, uw)} × ${inUnit(h, uh)} ${uw}`
    : `${showLength(w, uw)} × ${showLength(h, uh)}`;
}

type LengthLike =
  | { value?: number | null; unit?: string | null }
  | null
  | undefined;

export function unitOf(len: LengthLike, fallback: Unit = 'cm'): Unit {
  return isUnit(len?.unit) ? len!.unit : fallback;
}
// the length in mm, or null when no number has been entered
export function lengthMm(len: LengthLike): number | null {
  let v = len?.value;
  return typeof v === 'number' && Number.isFinite(v)
    ? v * UNITS[unitOf(len)]
    : null;
}

class LengthEdit extends Component<typeof LengthField> {
  get unit() {
    return unitOf(this.args.model);
  }
  get units() {
    return (Object.keys(UNITS) as Unit[]).map((u) => ({
      u,
      selected: u === this.unit,
    }));
  }
  get step() {
    return STEP[this.unit];
  }
  get shown() {
    let mm = lengthMm(this.args.model);
    return mm === null ? '' : inUnit(mm, this.unit);
  }
  setValue = (e: Event) => {
    let v = parseFloat((e.target as HTMLInputElement).value);
    this.args.model.value = Number.isFinite(v) ? v : undefined;
    this.args.model.unit = this.unit;
  };
  // switching unit keeps the exact length: 61 cm shows as 24.02 in, not 61 in
  setUnit = (e: Event) => {
    let u = (e.target as HTMLSelectElement).value;
    if (!isUnit(u)) return;
    let mm = lengthMm(this.args.model);
    this.args.model.unit = u;
    if (mm !== null) this.args.model.value = exactInUnit(mm, u);
  };

  <template>
    <span class='length'>
      <input
        type='number'
        min='0'
        step={{this.step}}
        value={{this.shown}}
        aria-label='Amount'
        {{on 'change' this.setValue}}
      />
      <select aria-label='Unit' {{on 'change' this.setUnit}}>
        {{#each this.units as |x|}}
          <option value={{x.u}} selected={{x.selected}}>{{x.u}}</option>
        {{/each}}
      </select>
    </span>
    <style scoped>
      .length {
        display: inline-flex;
        align-items: stretch;
      }
      input,
      select {
        padding: var(--boxel-sp-xxxs) var(--boxel-sp-xs);
        border: 1px solid var(--border);
        background: var(--background);
        color: var(--foreground);
        font: inherit;
      }
      input {
        width: 5.5rem;
        border-radius: var(--boxel-border-radius-sm) 0 0
          var(--boxel-border-radius-sm);
      }
      select {
        border-left: none;
        border-radius: 0 var(--boxel-border-radius-sm)
          var(--boxel-border-radius-sm) 0;
        cursor: pointer;
      }
    </style>
  </template>
}

class LengthView extends Component<typeof LengthField> {
  get text() {
    let mm = lengthMm(this.args.model);
    return mm === null ? '' : showLength(mm, unitOf(this.args.model));
  }
  <template>{{this.text}}</template>
}

// A length with its own unit (mm, cm, in or ft), e.g. a banner's width in ft
// and its bleed in mm.
export class LengthField extends FieldDef {
  static displayName = 'Length';
  static icon = RulerIcon;
  @field value = contains(NumberField);
  @field unit = contains(StringField); // mm | cm | in | ft; cm when unset

  static edit = LengthEdit;
  static embedded = LengthView;
  static atom = LengthView;
}
