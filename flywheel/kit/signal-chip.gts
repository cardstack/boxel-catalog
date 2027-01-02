// SignalChip: the one place color appears in Flywheel. A level 0–4 (or unrated) from kit/signal.ts,
// drawn as a filled chip on one hue, pale (weak) to dark (strong), with its name and the reason on
// hover. The levels run gold (weak) to violet (strong). Never color-only: the level's name is always written, and dots repeat it for print.
//
//   <SignalChip @signal={{this.sig}} />                 chip with the level name
//   <SignalChip @signal={{this.sig}} @show='why' />      chip plus the reason, inline
//   <SignalChip @signal={{this.sig}} @size='dot' />      a single colored dot (dense lists, chart keys)
import Component from '@glimmer/component';
import { levelName, type Signal } from './signal';

interface Signature {
  Args: {
    signal: Signal | null | undefined;
    show?: 'name' | 'why';
    size?: 'chip' | 'dot';
  };
  Element: HTMLSpanElement;
}

export class SignalChip extends Component<Signature> {
  get level() {
    return this.args.signal?.level ?? null;
  }
  get cls() {
    return this.level == null ? 'fwsig-none' : `fwsig-${this.level}`;
  }
  get name() {
    return levelName(this.level);
  }
  get dots() {
    let l = this.level ?? 0;
    return [1, 2, 3, 4].map((n) => n <= l);
  }
  get label() {
    return `Signal: ${this.name}${this.args.signal?.why ? `. ${this.args.signal.why}` : ''}`;
  }
  get isDot() {
    return this.args.size === 'dot';
  }
  get showWhy() {
    return this.args.show === 'why' && !!this.args.signal?.why;
  }
  <template>
    {{#if this.isDot}}
      <span
        class='fwsig-dot {{this.cls}}'
        role='img'
        aria-label={{this.label}}
        title={{this.label}}
        ...attributes
      ></span>
    {{else}}
      <span class='fwsig-chip {{this.cls}}' title={{this.label}} ...attributes>
        <span class='fwsig-pips' aria-hidden='true'>{{#each
            this.dots
            as |on|
          }}<i class={{if on 'on'}}></i>{{/each}}</span>
        <span class='fwsig-name' aria-hidden='true'>{{this.name}}</span>
        <span class='fwsig-sr'>{{this.label}}</span>
      </span>
      {{#if this.showWhy}}<span class='fwsig-why'>{{@signal.why}}</span>{{/if}}
    {{/if}}
    <style scoped>
      .fwsig-chip {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        height: 20px;
        padding: 0 8px 0 6px;
        border-radius: 999px;
        font: 600 10px/1 var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        white-space: nowrap;
        vertical-align: middle;
        border: 1px solid transparent;
      }
      .fwsig-pips {
        display: inline-flex;
        gap: 2px;
      }
      .fwsig-pips i {
        width: 4px;
        height: 4px;
        border-radius: 50%;
        background: currentColor;
        opacity: 0.3;
      }
      .fwsig-pips i.on {
        opacity: 1;
      }
      .fwsig-4 {
        background: var(--sig-4, #6142a8);
        color: var(--sig-4-ink, #fff);
      }
      .fwsig-3 {
        background: var(--sig-3, #2a86ba);
        color: var(--sig-3-ink, #fff);
      }
      .fwsig-2 {
        background: var(--sig-2, #47a86e);
        color: var(--sig-2-ink, #2b2b2e);
      }
      .fwsig-1 {
        background: var(--sig-1, #cfa22a);
        color: var(--sig-1-ink, #2b2b2e);
      }
      .fwsig-0 {
        background: transparent;
        color: var(--sig-0-ink, #9a978f);
        border-color: var(--fw-line, #deddd7);
        text-decoration: line-through;
      }
      .fwsig-none {
        background: transparent;
        color: var(--fw-muted, #5f5d57);
        border: 1px dashed var(--sig-none-line, #d2d0c9);
      }
      .fwsig-dot {
        display: inline-block;
        width: 10px;
        height: 10px;
        border-radius: 50%;
        vertical-align: middle;
        flex: none;
      }
      .fwsig-dot.fwsig-4 {
        background: var(--sig-4, #6142a8);
      }
      .fwsig-dot.fwsig-3 {
        background: var(--sig-3, #2a86ba);
      }
      .fwsig-dot.fwsig-2 {
        background: var(--sig-2, #47a86e);
      }
      .fwsig-dot.fwsig-1 {
        background: var(--sig-1, #cfa22a);
      }
      .fwsig-dot.fwsig-0 {
        background: transparent;
        border: 1.5px solid var(--sig-0-ink, #9a978f);
      }
      .fwsig-dot.fwsig-none {
        background: transparent;
        border: 1.5px dashed var(--sig-none-line, #d2d0c9);
      }
      .fwsig-why {
        margin-left: 6px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
        vertical-align: middle;
      }
      .fwsig-sr {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip: rect(0 0 0 0);
        white-space: nowrap;
      }
    </style>
  </template>
}
