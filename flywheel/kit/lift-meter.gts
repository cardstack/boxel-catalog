// LiftMeter: one value against its own baseline, on a log axis. A hollow tick for the usual
// (an author's median views), a solid dot for this one, and the multiple between them.
// See lift-meter.md for the contract.
import Component from '@glimmer/component';
import { htmlSafe } from '@ember/template';

interface Signature {
  Args: {
    value: number | null | undefined;
    baseline?: number | null;
    min?: number;
    max?: number;
    valueLabel?: string;
    baselineLabel?: string;
    /** Compact draws the axis only: no captions. */
    compact?: boolean;
  };
  Element: HTMLDivElement;
}

const fmt = (n: number) =>
  n >= 1e6
    ? `${(n / 1e6).toFixed(1)}M`
    : n >= 1e3
      ? `${Math.round(n / 1e3)}K`
      : String(Math.round(n));

export class LiftMeter extends Component<Signature> {
  pos = (v: number) => {
    let lo = Math.log10(this.args.min ?? 1000);
    let hi = Math.log10(this.args.max ?? 4_000_000);
    return Math.max(
      0,
      Math.min(100, ((Math.log10(Math.max(v, 1)) - lo) / (hi - lo)) * 100),
    );
  };
  get has() {
    return this.args.value != null;
  }
  get hasBase() {
    return !!this.args.baseline;
  }
  get dot() {
    return htmlSafe(`left:${this.pos(this.args.value ?? 0).toFixed(1)}%`);
  }
  get base() {
    return htmlSafe(`left:${this.pos(this.args.baseline ?? 0).toFixed(1)}%`);
  }
  get span() {
    if (!this.hasBase || !this.has) return htmlSafe('display:none');
    let a = this.pos(this.args.baseline ?? 0);
    let b = this.pos(this.args.value ?? 0);
    return htmlSafe(
      `left:${Math.min(a, b).toFixed(1)}%;width:${Math.abs(b - a).toFixed(1)}%`,
    );
  }
  get multiple() {
    let v = this.args.value,
      b = this.args.baseline;
    if (!v || !b) return null;
    let m = v / b;
    return m >= 10 ? `${Math.round(m)}×` : `${m.toFixed(1)}×`;
  }
  get valueText() {
    return (
      this.args.valueLabel ??
      (this.args.value != null ? `${fmt(this.args.value)} views` : '—')
    );
  }
  get baseText() {
    return (
      this.args.baselineLabel ??
      (this.args.baseline ? `usual ${fmt(this.args.baseline)}` : 'no baseline')
    );
  }
  get aria() {
    return `${this.valueText}; ${this.baseText}${this.multiple ? `; ${this.multiple} the usual` : ''}`;
  }

  <template>
    <div class='lift-meter {{if @compact "is-compact"}}' ...attributes>
      <div class='track' role='img' aria-label={{this.aria}}>
        <span class='span' style={{this.span}}></span>
        {{#if this.hasBase}}<span
            class='base'
            style={{this.base}}
          ></span>{{/if}}
        {{#if this.has}}<span class='dot' style={{this.dot}}></span>{{/if}}
      </div>
      {{#unless @compact}}
        <div class='caps' aria-hidden='true'>
          <span>{{this.baseText}}</span>
          {{#if this.multiple}}<b>{{this.multiple}}</b>{{/if}}
          <span>{{this.valueText}}</span>
        </div>
      {{/unless}}
    </div>
    <style scoped>
      .lift-meter {
        --lm-ink: var(--fw-ink, var(--foreground, #131416));
        --lm-track: var(--fw-track, #e6e5e0);
        --lm-muted: var(--fw-muted, var(--muted-foreground, #5f5d57));
        display: flex;
        flex-direction: column;
        gap: 6px;
        min-width: 0;
      }
      .track {
        position: relative;
        height: 14px;
      }
      .track::before {
        content: '';
        position: absolute;
        left: 0;
        right: 0;
        top: 6px;
        height: 2px;
        border-radius: 2px;
        background: var(--lm-track);
      }
      .span {
        position: absolute;
        top: 6px;
        height: 2px;
        background: var(--lm-ink);
      }
      .base,
      .dot {
        position: absolute;
        top: 7px;
        transform: translate(-50%, -50%);
        border-radius: 50%;
      }
      .base {
        width: 10px;
        height: 10px;
        background: var(--fw-panel, #fff);
        box-shadow: inset 0 0 0 2px var(--lm-muted);
      }
      .dot {
        width: 12px;
        height: 12px;
        background: var(--lm-ink);
        box-shadow: 0 0 0 2px var(--fw-panel, #fff);
      }
      .caps {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
        gap: 8px;
        font: 11px var(--fw-mono, monospace);
        color: var(--lm-muted);
      }
      .caps b {
        font: 600 15px var(--fw-display, sans-serif);
        color: var(--lm-ink);
        letter-spacing: -0.02em;
      }
    </style>
  </template>
}
