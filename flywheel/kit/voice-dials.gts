// VoiceDials: a voice as four rails, each a 1–5 axis between two words (careful↔bold, …).
// A solid knob is the voice; pass @base and a dashed ghost marks where the base voice sits, with
// the stretch between them drawn in ink: what this voice asks you to change. See voice-dials.md.
import Component from '@glimmer/component';
import { htmlSafe } from '@ember/template';

export interface Dial {
  left?: string | null;
  right?: string | null;
  value?: number | null;
}

interface Signature {
  Args: {
    dials: (Dial | null | undefined)[] | null | undefined;
    /** The voice to compare against (same axes, matched by the right-hand word). */
    base?: (Dial | null | undefined)[] | null;
    /** 'full' prints both words; 'initial' one letter; 'none' draws rails only. */
    labels?: 'full' | 'initial' | 'none';
    size?: 'xs' | 's' | 'm' | 'l';
  };
  Element: HTMLDivElement;
}

const MIN = 1;
const MAX = 5;
const pct = (v: number) =>
  `${(((Math.max(MIN, Math.min(MAX, v)) - MIN) / (MAX - MIN)) * 100).toFixed(1)}%`;
const TICKS = Array.from({ length: MAX - MIN + 1 }, (_v, i) =>
  htmlSafe(`left:${pct(MIN + i)}`),
);

/** "raw +2, playful +1, long −1": how far a voice sits from a base, axis by axis. */
export function voiceShift(
  dials: Dial[] | null | undefined,
  base: Dial[] | null | undefined,
): string {
  let out: string[] = [];
  for (let d of (dials ?? []).filter(Boolean)) {
    let b = (base ?? []).find((x) => x && x.right === d.right);
    if (!b) continue;
    let delta = (d.value ?? 3) - (b.value ?? 3);
    if (!delta) continue;
    out.push(`${d.right} ${delta > 0 ? '+' : '−'}${Math.abs(delta)}`);
  }
  return out.join(', ');
}

export class VoiceDials extends Component<Signature> {
  get labels() {
    return this.args.labels ?? 'full';
  }
  get full() {
    return this.labels === 'full';
  }
  get initial() {
    return this.labels === 'initial';
  }
  get rows() {
    let base = (this.args.base ?? []).filter(Boolean) as Dial[];
    return ((this.args.dials ?? []).filter(Boolean) as Dial[]).map((d) => {
      let v = d.value ?? 3;
      let b = base.find((x) => x.right === d.right);
      let bv = b ? (b.value ?? 3) : null;
      let moved = bv != null && bv !== v;
      let lo = Math.min(v, bv ?? v);
      let hi = Math.max(v, bv ?? v);
      return {
        left: d.left ?? '',
        right: d.right ?? '',
        letter: (d.right ?? '?').slice(0, 1).toUpperCase(),
        knob: htmlSafe(`left:${pct(v)}`),
        moved,
        ghost: htmlSafe(`left:${pct(bv ?? v)}`),
        shift: htmlSafe(
          `left:${pct(lo)};width:${(((hi - lo) / (MAX - MIN)) * 100).toFixed(1)}%`,
        ),
        label: `${d.left ?? ''} to ${d.right ?? ''}: ${v} of ${MAX}${moved ? `, from ${bv}` : ''}`,
      };
    });
  }
  ticks = TICKS;

  <template>
    <div
      class='dials size-{{if @size @size "m"}}'
      role='img'
      aria-label={{this.ariaLabel}}
      ...attributes
    >
      {{#each this.rows as |r|}}
        <div class='row'>
          {{#if this.full}}<span class='lo'>{{r.left}}</span>{{else if
            this.initial
          }}<span class='ini'>{{r.letter}}</span>{{/if}}
          <span class='rail'>
            <span class='track'></span>
            {{#each this.ticks as |t|}}<span
                class='tick'
                style={{t}}
              ></span>{{/each}}
            {{#if r.moved}}<span class='shift' style={{r.shift}}></span><span
                class='ghost'
                style={{r.ghost}}
              ></span>{{/if}}
            <span class='knob' style={{r.knob}}></span>
          </span>
          {{#if this.full}}<span class='hi'>{{r.right}}</span>{{/if}}
        </div>
      {{/each}}
    </div>
    <style scoped>
      .dials {
        --kn: 10px;
        --tk: 2px;
        --gap: 8px;
        display: flex;
        flex-direction: column;
        gap: var(--gap);
        min-width: 0;
      }
      .size-xs {
        --kn: 4px;
        --tk: 2px;
        --gap: 2px;
      }
      .size-s {
        --kn: 7px;
        --tk: 2px;
        --gap: 4px;
      }
      .size-l {
        --kn: 16px;
        --tk: 3px;
        --gap: 16px;
      }
      .row {
        display: flex;
        align-items: center;
        gap: 8px;
        min-width: 0;
      }
      .lo,
      .hi {
        flex: none;
        width: 58px;
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .lo {
        text-align: right;
      }
      .hi {
        width: 50px;
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      .ini {
        flex: none;
        width: 10px;
        font: 600 9px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .rail {
        position: relative;
        flex: 1;
        min-width: 24px;
        height: var(--kn);
      }
      .track {
        position: absolute;
        left: 0;
        right: 0;
        top: 50%;
        height: var(--tk);
        margin-top: calc(var(--tk) / -2);
        border-radius: 2px;
        background: var(--fw-track, #e6e5e0);
      }
      .tick {
        position: absolute;
        top: 50%;
        width: 1px;
        height: calc(var(--kn) * 0.5);
        transform: translate(-0.5px, -50%);
        background: var(--fw-line-strong, #c9c8c1);
      }
      .size-xs .rail {
        min-width: 0;
      }
      .size-xs .track {
        background: var(--fw-line-strong, #c9c8c1);
      }
      .size-xs .tick {
        display: none;
      }
      .shift {
        position: absolute;
        top: 50%;
        height: var(--tk);
        margin-top: calc(var(--tk) / -2);
        background: var(--fw-ink, #131416);
      }
      .ghost,
      .knob {
        position: absolute;
        top: 0;
        width: var(--kn);
        height: var(--kn);
        margin-left: calc(var(--kn) / -2);
        border-radius: 50%;
        box-sizing: border-box;
      }
      .ghost {
        border: 1.5px dashed var(--fw-ink, #131416);
        background: var(--fw-panel, #fff);
      }
      .knob {
        background: var(--fw-ink, #131416);
        box-shadow: 0 0 0 2px var(--fw-panel, #fff);
      }
      .size-xs .knob {
        box-shadow: none;
      }
    </style>
  </template>

  get ariaLabel() {
    return this.rows.map((r) => r.label).join('; ');
  }
}
