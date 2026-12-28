import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { array } from '@ember/helper';
import { registerDestructor } from '@ember/destroyable';
import { htmlSafe } from '@ember/template';
import type { SafeString } from '@ember/template';
import Modifier from 'ember-modifier';

// Reveals a winner that was already picked. It picks nothing.

const MAX_PRINTED = 24; // more wedges than this and the labels stop being readable
const MAX_DRAWN = 360; // more entries than this share wedges
const MAX_PEGS = 60;
const STUDS = 24;
const TONES = 4;

// The spin, in three parts: pull back, run, settle.
const WIND_MS = 450;
const RUN_MS = 6200;
const SETTLE_MS = 450;
const SPIN_MS = WIND_MS + RUN_MS + SETTLE_MS;
const TURNS = 5;
const PULL_BACK = 14; // degrees
const OVERSHOOT = 1.2; // degrees past the target before settling back
const FRAMES = 140;

// Where the wheel is `ms` into a spin from `from` to `target` (degrees).
export function angleAt(ms: number, from: number, target: number): number {
  if (ms <= 0) {
    return from;
  }
  if (ms < WIND_MS) {
    let p = ms / WIND_MS;
    return from - PULL_BACK * (1 - (1 - p) ** 2);
  }
  if (ms < WIND_MS + RUN_MS) {
    let p = (ms - WIND_MS) / RUN_MS;
    // Quick start, long crawl to the end.
    let eased = 1 - (1 - p ** 1.25) ** 4;
    let start = from - PULL_BACK;
    return start + (target + OVERSHOOT - start) * eased;
  }
  if (ms < SPIN_MS) {
    let p = (ms - WIND_MS - RUN_MS) / SETTLE_MS;
    return target + OVERSHOOT * (1 - p * p * (3 - 2 * p));
  }
  return target;
}

// The wedge under the pointer when the wheel is turned `angle` degrees.
export function wedgeUnder(angle: number, count: number): number {
  if (!count) {
    return 0;
  }
  let atPointer = (((-angle % 360) + 360) % 360) / (360 / count);
  return Math.min(count - 1, Math.floor(atPointer));
}

function point(angle: number, radius: number): string {
  let rad = ((angle - 90) * Math.PI) / 180;
  return `${(radius * Math.cos(rad)).toFixed(3)} ${(radius * Math.sin(rad)).toFixed(3)}`;
}

function shorten(label: string): string {
  return label.length > 16 ? `${label.slice(0, 15)}…` : label;
}

interface Wedge {
  index: number;
  path: string;
  tone: string;
  label: string;
  textTransform: string;
}

interface Dot {
  x: string;
  y: string;
  kind: string;
}

function ring(count: number, radius: number, offset = 0): Dot[] {
  return Array.from({ length: count }, (_, i) => {
    let [x, y] = point((i + offset) * (360 / count), radius).split(' ');
    return { x, y, kind: i % 2 ? 'odd' : 'even' };
  });
}

// A ring of teeth pointing from `base` to `tip` (radii). `girth` is how much
// of each tooth's share of the circle its base covers.
function teeth(
  count: number,
  base: number,
  tip: number,
  girth: number,
): string[] {
  let half = (360 / count) * girth * 0.5;
  return Array.from({ length: count }, (_, i) => {
    let a = i * (360 / count);
    return `M ${point(a - half, base)} L ${point(a, tip)} L ${point(a + half, base)} Z`;
  });
}

// Confetti: fixed directions, so every burst looks the same and costs nothing.
const CONFETTI: { style: SafeString; tone: string }[] = Array.from(
  { length: 40 },
  (_, i) => {
    let angle = (i * 137.5 * Math.PI) / 180;
    let reach = 22 + ((i * 7) % 26);
    return {
      style: htmlSafe(
        `--dx:${(Math.cos(angle) * reach).toFixed(1)}cqw;--dy:${(Math.sin(angle) * reach).toFixed(1)}cqw;--turn:${(i * 47) % 360}deg;animation-delay:${(i % 5) * 30}ms`,
      ),
      tone: `tone-${i % TONES}`,
    };
  },
);

interface SpinSignature {
  Args: {
    Positional: [winner: string | undefined, winnerAngle: number];
    Named: {
      wedgeCount: number;
      labelFor: (wedge: number) => string;
      onDone: (winner: string) => void;
    };
  };
  Element: HTMLElement;
}

// Turns the rotor to the winner. Parts are found by their data attributes.
class SpinTo extends Modifier<SpinSignature> {
  last: string | undefined;
  rotation = 0;
  animation: Animation | undefined;
  ticker: ReturnType<typeof setInterval> | undefined;

  constructor(owner: any, args: any) {
    super(owner, args);
    registerDestructor(this, () => this.stop());
  }

  stop() {
    this.animation?.cancel();
    clearInterval(this.ticker);
    this.ticker = undefined;
  }

  modify(
    element: HTMLElement,
    [winner, winnerAngle]: SpinSignature['Args']['Positional'],
    { wedgeCount, labelFor, onDone }: SpinSignature['Args']['Named'],
  ) {
    if (!winner || winner === this.last) {
      return;
    }
    this.last = winner;
    let rotor = element.querySelector('[data-wheel-rotor]');
    if (!rotor) {
      onDone(winner);
      return;
    }
    let flapper = element.querySelector('[data-wheel-flapper]');
    let readout = element.querySelector('[data-wheel-readout]');
    let from = this.rotation;
    let wedge = wedgeCount ? 360 / wedgeCount : 360;
    // Lands inside the winner's wedge, a little off centre, never on a divider.
    let offCentre = (Math.random() - 0.5) * wedge * 0.6;
    let target =
      Math.ceil(from / 360) * 360 +
      TURNS * 360 +
      (360 - winnerAngle) +
      offCentre;
    this.rotation = target;
    this.stop();

    let reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    let turn = (deg: number) => `rotate(${deg.toFixed(3)}deg)`;
    let animation = reduced
      ? rotor.animate(
          [
            { transform: turn(from), opacity: 1 },
            { transform: turn(from), opacity: 0, offset: 0.45 },
            { transform: turn(target), opacity: 0, offset: 0.55 },
            { transform: turn(target), opacity: 1 },
          ],
          { duration: 600, fill: 'forwards' },
        )
      : rotor.animate(
          Array.from({ length: FRAMES + 1 }, (_, i) => ({
            transform: turn(angleAt((i / FRAMES) * SPIN_MS, from, target)),
          })),
          { duration: SPIN_MS, easing: 'linear', fill: 'forwards' },
        );
    this.animation = animation;

    // Cosmetic only: the flapper ticks and the readout follows the pointer.
    // The spin and its ending do not depend on these ticks arriving.
    let under = -1;
    let lastTick = 0;
    let follow = () => {
      if (animation.playState !== 'running') {
        return;
      }
      let ms = Number(animation.currentTime ?? 0);
      let now = wedgeUnder(angleAt(ms, from, target), wedgeCount);
      if (now !== under) {
        under = now;
        if (readout) {
          readout.textContent = labelFor(now);
        }
        if (flapper && ms - lastTick > 70) {
          lastTick = ms;
          flapper.animate(
            [{ transform: 'rotate(-16deg)' }, { transform: 'rotate(0deg)' }],
            { duration: 110, easing: 'ease-out' },
          );
        }
      }
    };
    // About one tick a frame. A timer, not requestAnimationFrame: this loop
    // only paints the flapper and readout, and holds no state.
    let ticker = reduced ? undefined : setInterval(follow, 16);
    this.ticker = ticker;
    let untick = () => clearInterval(ticker);
    animation.finished.then(untick, untick);

    animation.finished.then(
      () => {
        if (readout) {
          readout.textContent = winner;
        }
        onDone(winner);
      },
      () => {},
    );
  }
}

interface WheelSignature {
  Args: {
    labels: string[];
    // The winner to reveal. Changing it starts a spin.
    winner?: string;
    onDone?: () => void;
    // Short text for the centre hub. The entry count when left out.
    hubText?: string;
    // 'sandworm' draws the wheel as a sandworm's maw. Anything else: a prize wheel.
    look?: string;
  };
  Element: HTMLDivElement;
}

export class Wheel extends GlimmerComponent<WheelSignature> {
  @tracked doneFor: string | undefined;

  studs = ring(STUDS, 104);
  outerTeeth = teeth(40, 101, 91, 0.7);
  innerTeeth = teeth(18, 31, 21, 0.7);

  get isWorm(): boolean {
    return this.args.look === 'sandworm';
  }

  get labels(): string[] {
    return this.args.labels ?? [];
  }

  get drawn(): number {
    return Math.min(this.labels.length, MAX_DRAWN);
  }

  get printed(): boolean {
    return this.labels.length <= MAX_PRINTED;
  }

  get wedges(): Wedge[] {
    let count = this.drawn;
    if (!count) {
      return [];
    }
    let step = 360 / count;
    return Array.from({ length: count }, (_, i) => {
      let start = i * step;
      let end = start + step;
      let path =
        count === 1
          ? 'M 0 -98 A 98 98 0 1 1 0 98 A 98 98 0 1 1 0 -98 Z'
          : `M 0 0 L ${point(start, 98)} A 98 98 0 ${step > 180 ? 1 : 0} 1 ${point(end, 98)} Z`;
      // Neighbours never share a tone, including the last wedge and the first.
      let tone =
        i === count - 1 && i % TONES === 0 && count > 1 ? 2 : i % TONES;
      return {
        index: i,
        path,
        tone: `tone-${tone}`,
        label: this.printed ? shorten(this.labels[i]) : '',
        textTransform: `rotate(${(start + step / 2 - 90).toFixed(3)})`,
      };
    });
  }

  get pegs(): Dot[] {
    let count = this.drawn;
    return count > 1 && count <= MAX_PEGS ? ring(count, 94.5) : [];
  }

  wedgeOf(label: string | undefined): number {
    let index = this.labels.indexOf(label ?? '');
    if (index < 0 || !this.drawn) {
      return -1;
    }
    return Math.floor((index * this.drawn) / this.labels.length);
  }

  // Centre of the winner's wedge, clockwise from 12 o'clock.
  get winnerAngle(): number {
    let wedge = this.wedgeOf(this.args.winner);
    return wedge < 0 ? 0 : (wedge + 0.5) * (360 / this.drawn);
  }

  // The label a wedge stands for (its first, when entries share wedges).
  labelFor = (wedge: number): string => {
    let labels = this.labels;
    return labels[Math.ceil((wedge * labels.length) / (this.drawn || 1))] ?? '';
  };

  get labelSize(): string {
    let count = this.drawn;
    return count <= 8 ? 'size-l' : count <= 16 ? 'size-m' : 'size-s';
  }

  get revealed(): string | undefined {
    return this.args.winner && this.doneFor === this.args.winner
      ? this.args.winner
      : undefined;
  }

  get litWedge(): number {
    return this.wedgeOf(this.revealed);
  }

  get hubText(): string {
    return this.args.hubText ?? String(this.labels.length);
  }

  get idleReadout(): string {
    return `${this.labels.length} entries`;
  }

  stateOf = (wedge: Wedge): string => {
    if (this.litWedge < 0) {
      return '';
    }
    return wedge.index === this.litWedge ? 'is-lit' : 'is-dim';
  };

  done = (winner: string) => {
    this.doneFor = winner;
    this.args.onDone?.();
  };

  <template>
    <div
      class='wheel {{if this.isWorm "is-sandworm"}}'
      data-lucky-wheel
      {{SpinTo
        @winner
        this.winnerAngle
        wedgeCount=this.drawn
        labelFor=this.labelFor
        onDone=this.done
      }}
      ...attributes
    >
      <div class='stage'>
        <svg
          viewBox='-110 -116 220 228'
          role='img'
          aria-label={{if this.isWorm 'Sandworm prize wheel' 'Prize wheel'}}
        >
          <circle class='rim' r='109' />
          {{#if this.isWorm}}
            {{! The worm's ringed body. Its teeth are drawn over the rotor. }}
            <circle class='plates' r='105' />
          {{else}}
            <circle class='rim-edge' r='100' />
            {{#each this.studs as |stud|}}
              <circle
                class='stud {{stud.kind}}'
                cx={{stud.x}}
                cy={{stud.y}}
                r='2.3'
              />
            {{/each}}
          {{/if}}
          <g class='rotor' data-wheel-rotor>
            {{#each this.wedges as |wedge|}}
              <g class='slice {{this.stateOf wedge}}'>
                <path class='wedge {{wedge.tone}}' d={{wedge.path}} />
                {{#if wedge.label}}
                  <text
                    class='label {{wedge.tone}} {{this.labelSize}}'
                    transform={{wedge.textTransform}}
                    x='90'
                    y='0'
                  >{{wedge.label}}</text>
                {{/if}}
              </g>
            {{else}}
              <circle class='empty' r='98' />
            {{/each}}
            {{#each this.pegs as |peg|}}
              <circle class='peg' cx={{peg.x}} cy={{peg.y}} r='1.4' />
            {{/each}}
          </g>
          {{#if this.isWorm}}
            <g class='teeth outer'>
              {{#each this.outerTeeth as |tooth|}}
                <path d={{tooth}} />
              {{/each}}
            </g>
            <circle class='hub' r='31' />
            <circle class='throat' r='20' />
            <g class='teeth inner'>
              {{#each this.innerTeeth as |tooth|}}
                <path d={{tooth}} />
              {{/each}}
            </g>
          {{else}}
            <circle class='hub' r='24' />
          {{/if}}
          <g class='flapper' data-wheel-flapper>
            <path d='M -9 -116 L 9 -116 L 0 -92 Z' />
            <circle cy='-110' r='2.4' />
          </g>
        </svg>

        {{#if this.printed}}
          <p class='hub-text' aria-hidden='true'>{{this.hubText}}</p>
        {{else}}
          {{! Too many wedges to print on: the label under the pointer shows
              here instead. The spin writes into it, so it holds no template
              content of its own. }}
          <p
            class='readout'
            data-wheel-readout
            data-idle={{this.idleReadout}}
            aria-hidden='true'
          ></p>
        {{/if}}

        {{#each (array this.revealed) key='@identity' as |winner|}}
          {{#if winner}}
            <div class='burst' aria-hidden='true'>
              {{#each CONFETTI as |piece|}}
                <i class='{{piece.tone}}' style={{piece.style}}></i>
              {{/each}}
            </div>
            <output class='banner' aria-live='polite'>{{winner}}</output>
          {{/if}}
        {{/each}}

        {{#unless this.wedges.length}}
          <p class='waiting'>Waiting for entries</p>
        {{/unless}}
      </div>
    </div>

    <style scoped>
      /* Every colour, font, radius and shadow here is a theme token. The
         fallbacks are system colours, for a wheel rendered outside any theme. */
      .wheel {
        --_wheel-ink: var(--foreground, CanvasText);
        --_wheel-paper: var(--background, Canvas);
        --_wheel-tone-0: var(--primary, Highlight);
        --_wheel-on-0: var(--primary-foreground, HighlightText);
        --_wheel-tone-1: var(--secondary, ButtonFace);
        --_wheel-on-1: var(--secondary-foreground, ButtonText);
        --_wheel-tone-2: var(--accent, Mark);
        --_wheel-on-2: var(--accent-foreground, MarkText);
        --_wheel-tone-3: var(--_wheel-ink);
        --_wheel-on-3: var(--_wheel-paper);
        container-type: inline-size;
        font-family: inherit;
      }
      .stage {
        position: relative;
        display: grid;
        place-items: center;
      }
      svg {
        grid-area: 1 / 1;
        width: 100%;
        height: auto;
        overflow: visible;
      }
      .rotor,
      .flapper {
        transform-box: view-box;
      }
      .rotor {
        transform-origin: 0 0;
      }
      .flapper {
        transform-origin: 0 -110px;
        fill: var(--_wheel-tone-0);
        stroke: var(--_wheel-ink);
        stroke-width: 1.5;
        stroke-linejoin: round;
      }
      .flapper circle {
        fill: var(--_wheel-paper);
        stroke-width: 1;
      }
      .rim {
        fill: var(--_wheel-ink);
      }
      .rim-edge {
        fill: none;
        stroke: var(--_wheel-tone-0);
        stroke-width: 1;
      }
      .stud {
        fill: var(--_wheel-tone-0);
        animation: wheel-stud 1.2s ease-in-out infinite alternate;
      }
      .stud.odd {
        fill: var(--_wheel-tone-2);
        animation-delay: -1.2s;
      }
      .wedge {
        stroke: var(--_wheel-ink);
        stroke-width: 0.35;
      }
      .wedge.tone-0 {
        fill: var(--_wheel-tone-0);
      }
      .wedge.tone-1 {
        fill: var(--_wheel-tone-1);
      }
      .wedge.tone-2 {
        fill: var(--_wheel-tone-2);
      }
      .wedge.tone-3 {
        fill: var(--_wheel-tone-3);
      }
      .label {
        font-weight: 700;
        text-anchor: end;
        dominant-baseline: central;
      }
      .label.tone-0 {
        fill: var(--_wheel-on-0);
      }
      .label.tone-1 {
        fill: var(--_wheel-on-1);
      }
      .label.tone-2 {
        fill: var(--_wheel-on-2);
      }
      .label.tone-3 {
        fill: var(--_wheel-on-3);
      }
      /* SVG user units, not screen pixels: these scale with the wheel. */
      .size-l {
        font-size: 7px;
      }
      .size-m {
        font-size: 6px;
      }
      .size-s {
        font-size: 4.6px;
      }
      .slice {
        transition: opacity var(--boxel-transition, 0.3s ease);
      }
      .slice.is-dim {
        opacity: 0.3;
      }
      .slice.is-lit .wedge {
        stroke: var(--ring, var(--_wheel-tone-0));
        stroke-width: 2.5;
        animation: wheel-lit 0.5s ease-in-out 3 alternate;
      }
      .empty {
        fill: var(--muted, ButtonFace);
      }
      .peg {
        fill: var(--_wheel-paper);
        stroke: var(--_wheel-ink);
        stroke-width: 0.4;
      }
      .hub {
        fill: var(--card, Canvas);
        stroke: var(--_wheel-ink);
        stroke-width: 3;
      }
      .hub-text {
        grid-area: 1 / 1;
        width: 17cqw;
        max-height: 17cqw;
        margin: 0;
        overflow: hidden;
        color: var(--card-foreground, CanvasText);
        font-size: 2.7cqw;
        font-weight: 800;
        line-height: 1.1;
        text-align: center;
        text-wrap: balance;
        overflow-wrap: anywhere;
      }
      .readout {
        grid-area: 1 / 1;
        z-index: 1;
        box-sizing: border-box;
        min-width: 45%;
        max-width: 86%;
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        border: 1px solid var(--border, CanvasText);
        border-radius: var(--boxel-border-radius, 0.5rem);
        background-color: var(--card, Canvas);
        color: var(--card-foreground, CanvasText);
        font-size: clamp(1.125rem, 7cqw, 2.75rem);
        font-weight: 800;
        line-height: 1.2;
        text-align: center;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        box-shadow: var(--shadow-lg, var(--boxel-box-shadow));
      }
      .readout:empty::before {
        content: attr(data-idle);
      }
      .banner,
      .waiting {
        grid-area: 1 / 1;
        z-index: 2;
        box-sizing: border-box;
        max-width: 96%;
        min-width: 0;
        margin: 0;
        border-radius: var(--boxel-border-radius-lg, 0.75rem);
        text-align: center;
        overflow-wrap: anywhere;
        box-shadow: var(--shadow-xl, var(--boxel-box-shadow-lg));
      }
      .banner {
        padding: 0.25em 0.6em;
        border: 0.08em solid var(--_wheel-ink);
        background-color: var(--_wheel-tone-0);
        color: var(--_wheel-on-0);
        font-size: clamp(1.5rem, 10cqw, 4.5rem);
        font-weight: 800;
        line-height: 1.1;
        animation: wheel-pop 0.45s cubic-bezier(0.2, 1.4, 0.4, 1);
      }
      .waiting {
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        background-color: var(--card, Canvas);
        color: var(--card-foreground, CanvasText);
        font-weight: 600;
      }
      .burst {
        grid-area: 1 / 1;
        z-index: 1;
        position: relative;
        width: 0;
        height: 0;
      }
      .burst i {
        position: absolute;
        width: 2cqw;
        height: 1.1cqw;
        border-radius: var(--boxel-border-radius-xxs, 2px);
        opacity: 0;
        animation: wheel-confetti 1.6s cubic-bezier(0.1, 0.7, 0.3, 1) forwards;
      }
      .burst .tone-0 {
        background-color: var(--_wheel-tone-0);
      }
      .burst .tone-1 {
        background-color: var(--_wheel-tone-1);
      }
      .burst .tone-2 {
        background-color: var(--_wheel-tone-2);
      }
      .burst .tone-3 {
        background-color: var(--_wheel-tone-3);
      }
      /* Sandworm: the theme's ink is the worm, its background the teeth. */
      .is-sandworm .plates {
        fill: none;
        stroke: var(--_wheel-tone-1);
        stroke-width: 7;
        stroke-dasharray: 11 2.2;
        opacity: 0.85;
      }
      .is-sandworm .hub {
        fill: var(--_wheel-ink);
        stroke: var(--_wheel-tone-1);
        stroke-width: 2;
      }
      .is-sandworm .throat {
        fill: var(--_wheel-ink);
        stroke: var(--_wheel-tone-1);
        stroke-width: 0.6;
        stroke-dasharray: 1.5 2.5;
      }
      .is-sandworm .teeth {
        fill: var(--_wheel-paper);
        stroke: var(--_wheel-ink);
        stroke-width: 0.5;
        stroke-linejoin: round;
        transform-box: view-box;
        transform-origin: 0 0;
      }
      /* The maw flexes: outer teeth close in as the inner ones open. */
      .is-sandworm .teeth.outer {
        animation: worm-breathe 2.8s ease-in-out infinite alternate;
      }
      .is-sandworm .teeth.inner {
        animation: worm-breathe 2.8s ease-in-out infinite alternate-reverse;
      }
      .is-sandworm .hub-text {
        width: 22cqw;
        max-height: 22cqw;
        color: var(--_wheel-paper);
      }
      @keyframes worm-breathe {
        to {
          transform: scale(0.975);
        }
      }
      @keyframes wheel-stud {
        from {
          opacity: 0.35;
        }
      }
      @keyframes wheel-lit {
        to {
          filter: brightness(1.25);
        }
      }
      @keyframes wheel-pop {
        from {
          transform: scale(0.5);
          opacity: 0;
        }
      }
      @keyframes wheel-confetti {
        0% {
          transform: translate(0, 0) rotate(0deg);
          opacity: 1;
        }
        70% {
          opacity: 1;
        }
        100% {
          transform: translate(var(--dx), calc(var(--dy) + 14cqw))
            rotate(var(--turn));
          opacity: 0;
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .stud,
        .teeth,
        .banner,
        .slice.is-lit .wedge {
          animation: none;
        }
        .burst {
          display: none;
        }
      }
    </style>
  </template>
}
