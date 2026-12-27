// Ghostwriter: the code view and its clock.
//
//   <CodePane @text= @cursor= @language= @follow=/>  draws code with colours,
//   line numbers and a blinking caret, and keeps the caret in view.
//
//   ReplayClock plays a Timeline: play, pause, seek, speed, loop. Any card
//   can use the two together (a card maker typing its own code, a tutorial
//   stepping through a file).
import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
// @ts-expect-error the catalog's type check can't resolve glimmer-motion; the host provides it
import { frame as motionFrame } from 'glimmer-motion';
import { LinePainter, type Line } from './code-highlight';
import type { Timeline } from './code-timeline';
import type { Frame } from './code-timeline';

// Motion's shared frame loop: runs a callback on the next frame
const frame = motionFrame as { update(cb: () => void): void };

interface CodePaneSignature {
  Args: {
    text: string;
    cursor?: number;
    language?: string;
    // keep the caret in view as it moves
    follow?: boolean;
  };
  Element: HTMLPreElement;
}

export class CodePane extends GlimmerComponent<CodePaneSignature> {
  // colours and lines only what changed since the last frame
  private painter = new LinePainter();

  get lines(): Line[] {
    return this.painter.paint(
      this.args.text ?? '',
      this.args.language ?? 'gts',
      this.args.cursor ?? -1,
    );
  }

  follow = modifier(
    (el: HTMLElement, [_lines, on]: [Line[], boolean | undefined]) => {
      if (!on) return;
      const caret = el.querySelector('.t-cursor') as HTMLElement | null;
      if (!caret) return;
      // keep the caret about two thirds of the way down, scrolling only this pane
      const top = caret.offsetTop - el.clientHeight * 0.65;
      if (Math.abs(el.scrollTop - top) > 4) el.scrollTop = Math.max(0, top);
    },
  );

  <template>
    <pre
      class='ots-code'
      aria-label='Code'
      {{this.follow this.lines @follow}}
      ...attributes
    ><code>{{#each this.lines key='@identity' as |l|}}<span class='ln'>{{#each
              l.segs
              as |s|
            }}<span class='t-{{s.kind}}'>{{s.text}}</span>{{/each}}</span>
        {{~/each~}}</code></pre>
    <style scoped>
      .ots-code {
        position: relative;
        margin: 0;
        height: 100%;
        overflow: auto;
        padding: 12px 14px 40px 0;
        font:
          var(--ots-code-size, 13px) / 1.55 ui-monospace,
          'SF Mono',
          SFMono-Regular,
          Menlo,
          Consolas,
          monospace;
        color: #c8d3e0;
        counter-reset: ln;
        white-space: pre-wrap;
        word-break: break-word;
        tab-size: 2;
        scrollbar-width: thin;
        scrollbar-color: #2b3647 transparent;
      }
      /* one line per block: the template's own line breaks are trimmed */
      .ln {
        display: block;
      }
      .ln::before {
        counter-increment: ln;
        content: counter(ln);
        display: inline-block;
        width: 3.2em;
        padding-right: 1em;
        text-align: right;
        color: #3d4b5e;
        user-select: none;
      }
      .t-kw {
        color: #c792ea;
      }
      .t-str {
        color: #c3e88d;
      }
      .t-com {
        color: #5f7187;
        font-style: italic;
      }
      .t-num {
        color: #f78c6c;
      }
      .t-tag {
        color: #f07178;
      }
      .t-hb {
        color: #89ddff;
      }
      .t-dec {
        color: #ffcb6b;
      }
      .t-fn {
        color: #82aaff;
      }
      .t-type {
        color: #7fdbca;
      }
      .t-prop {
        color: #b2ccd6;
      }
      .t-punc {
        color: #89a4c7;
      }
      .t-cursor {
        display: inline-block;
        width: 0;
        height: 1.2em;
        vertical-align: text-bottom;
        border-left: 2px solid var(--ots-accent, #6fd3ff);
        margin-right: -2px;
        animation: ots-blink 1s steps(1) infinite;
      }
      @keyframes ots-blink {
        50% {
          border-left-color: transparent;
        }
      }
    </style>
  </template>
}

// plays a Timeline; `t` is tracked, so a view reading `frame` redraws as it plays
export class ReplayClock {
  @tracked t = 0;
  @tracked playing = false;
  @tracked speed = 1;
  // ticks on Motion's shared frame loop (one loop for every clock on the
  // page, no timers); each run of ticks has a number, so a stale one stops
  private run = 0;
  private last = 0;
  private alive = true;
  // false while the view is scrolled out of sight: the clock holds still
  private visible = true;

  timeline: Timeline;
  private opts: { loop?: boolean; loopPause?: number; onEnd?: () => void };

  constructor(
    timeline: Timeline,
    opts: { loop?: boolean; loopPause?: number; onEnd?: () => void } = {},
  ) {
    this.timeline = timeline;
    this.opts = opts;
  }

  get frame(): Frame {
    return this.timeline.frame(this.t);
  }
  get done() {
    return this.t >= this.timeline.duration;
  }
  // only where there's a page to draw on; views decide whether a render is
  // live (not the indexer's prerender) before they call play()
  get canAnimate() {
    return typeof window !== 'undefined';
  }
  play = () => {
    if (!this.alive || !this.canAnimate) return;
    if (this.done) this.t = 0;
    this.playing = true;
    this.tick();
  };
  pause = () => {
    this.playing = false;
    this.run++;
  };
  toggle = () => (this.playing ? this.pause() : this.play());
  restart = () => {
    this.t = 0;
    this.play();
  };
  seek = (t: number) => {
    this.t = Math.max(0, Math.min(this.timeline.duration, Number(t) || 0));
  };
  finish = () => {
    this.pause();
    this.t = this.timeline.duration;
  };
  setSpeed = (s: number) => {
    this.speed = s > 0 ? s : 1;
  };
  // pause the ticking (not the play state) while nobody can see it
  setVisible = (v: boolean) => {
    if (v === this.visible) return;
    this.visible = v;
    this.run++;
    if (v && this.playing && this.alive) this.tick();
  };
  private tick() {
    const run = ++this.run;
    this.last = performance.now();
    const next = () => {
      if (run === this.run && this.step()) frame.update(next);
    };
    frame.update(next);
  }
  // one frame forward; says whether to keep going
  private step(): boolean {
    if (!this.playing || !this.alive || !this.visible) return false;
    const now = performance.now();
    // a slow frame moves on by its real time (up to a quarter second), so
    // the replay keeps to its stated length
    const dt = Math.min(0.25, (now - this.last) / 1000);
    this.last = now;
    const end = this.timeline.duration;
    const t = this.t + dt * this.speed;
    if (t >= end) {
      if (this.opts.loop) {
        // sit on the finished code for a moment, then go again
        this.t = t >= end + (this.opts.loopPause ?? 3) ? 0 : t;
      } else {
        this.t = end;
        this.playing = false;
        this.opts.onEnd?.();
        return false;
      }
    } else this.t = t;
    return true;
  }
  destroy() {
    this.alive = false;
    this.pause();
  }
}
