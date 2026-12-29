// What Reverie's film player and its tutorial share: a Choreo score on a
// fixed 960×540 stage, driven by a play bar. The stage compiles one score
// and then sits still; the play bar owns the clock and every frame is a
// write to `run.time`. Each player keeps its own look and play bar; the
// timing, the stage wiring and the play head live here, once.
import { tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
// @ts-expect-error the host serves this module; the catalog type check has no declarations for it
import { afterSettle } from 'glimmer-motion';
import { STAGE_W, timecode } from '../lib/reverie';

// The run members the clock uses. Declared here because the catalog type
// check cannot resolve @cardstack/choreo's own types.
export interface ChoreoRun {
  readonly duration: number;
  readonly parked: boolean;
  time: number;
  advance(): void;
  pause(): void;
}

// the next animation step, about 30 times a second (a timer, so it stops
// with the page and never drives state from the browser's paint loop)
export const nextFrame = (fn: (now: number) => void) =>
  window.setTimeout(() => fn(performance.now()), 33);

/** Plain, untracked: read from the play bar's frame loop. */
export class ScoreClock {
  c?: { run: ChoreoRun | null };
  get run() {
    return this.c?.run ?? null;
  }
  seek(t: number) {
    let run = this.run;
    if (!run) return;
    // the head gate held the clock at zero; open it once, or every seek parks back on it
    if (run.parked) run.advance();
    run.pause();
    // A run allowed to reach its own end is finished and replays on the next
    // render, so the clock always stops a hair short of it.
    run.time = Math.min(Math.max(0, t), Math.max(0, run.duration - 0.001));
  }
}

/** Scales the fixed 960×540 stage to the screen's width. */
export const fitStage = modifier((el: HTMLElement) => {
  let set = () => el.style.setProperty('--k', String(el.clientWidth / STAGE_W));
  set();
  let ro = new ResizeObserver(set);
  ro.observe(el);
  return () => ro.disconnect();
});

/**
 * The stage side of a player: the clock, plus the two modifiers that get
 * the region to compile one score and then rest.
 *
 * The region compiles a score from a pass, so `mount` bumps `take` once
 * after the first paint. Once it has a score the region sits out render
 * passes (`@idle={{stage.isResting source}}`): since Choreo snapshots every
 * mounted region on any render, the play bar's per-frame update would
 * otherwise replace the run each frame, back at its head, and the picture
 * would never move. A new source wakes it for one pass.
 */
export class ScoreStage {
  clock = new ScoreClock();
  @tracked take = 0;
  @tracked restingFor: unknown = null;

  isResting = (source: unknown) =>
    this.restingFor !== null && this.restingFor === source;

  mount = modifier(() => {
    // a paint callback, as the Choreo gallery's scrubbed demos do: the bump must land after the region's first paint
    let id = nextFrame(() => (this.take = this.take + 1));
    return () => clearTimeout(id);
  });

  wire = modifier(
    (
      _el: Element,
      [c, source]: [{ run: ChoreoRun | null }, unknown, number],
    ) => {
      this.clock.c = c;
      this.clock.seek(0);
      afterSettle(() => {
        this.clock.seek(0);
        if (c.run && this.restingFor !== source) this.restingFor = source;
      });
    },
  );
}

interface PlayHeadOptions {
  clock: () => ScoreClock;
  total: () => number;
  loop?: () => boolean;
  onEnd?: () => void;
}

/**
 * The play bar's state: where the play head is and whether it's playing.
 * A play bar component makes one, reads `t` / `playing` / `done`, and
 * calls `toggle` / `scrub`; `stop` on destroy.
 */
export class PlayHead {
  @tracked t = 0;
  @tracked playing = false;
  private raf = 0;
  private last = 0;
  // resting on a poster frame (restAfter): the first Play starts from 0
  private rested = false;

  private opts: PlayHeadOptions;
  constructor(opts: PlayHeadOptions) {
    this.opts = opts;
  }

  get end() {
    return Math.max(0, this.opts.total() - 0.001);
  }
  get done() {
    return this.t >= this.end - 0.01;
  }
  get timeText() {
    return `${timecode(this.t)} / ${timecode(this.opts.total())}`;
  }

  private frame = (now: number) => {
    let dt = (now - this.last) / 1000;
    this.last = now;
    let next = this.t + dt;
    let finished = false;
    if (next >= this.end) {
      if (this.opts.loop?.()) {
        next = 0;
      } else {
        next = this.end;
        this.playing = false;
        finished = true;
      }
    }
    this.t = next;
    this.opts.clock().seek(next);
    if (finished) {
      this.opts.onEnd?.();
      return;
    }
    // the score's frame loop: a genuine animation clock
    if (this.playing) this.raf = nextFrame(this.frame);
  };

  toggle = () => {
    if (this.playing) {
      this.playing = false;
      clearTimeout(this.raf);
      return;
    }
    if (this.done || this.rested) this.t = 0;
    this.rested = false;
    this.playing = true;
    this.last = performance.now();
    this.raf = nextFrame(this.frame);
  };

  scrub = (value: number) => {
    this.rested = false;
    this.t = Math.min(Math.max(0, value), this.end);
    this.opts.clock().seek(this.t);
  };

  /** Starts playing after `ms`, once the score has had a moment to compile. */
  startAfter(ms: number) {
    let id = setTimeout(() => {
      if (!this.playing) this.toggle();
    }, ms);
    return () => clearTimeout(id);
  }

  /**
   * For a player that doesn't play by itself: after `ms` (once the score
   * has compiled), rest on frame `t` instead of the empty first frame.
   * It's a poster: the first Play still starts from the beginning.
   */
  restAfter(ms: number, t: number) {
    // the score may not have compiled yet: try again until it has (about
    // three seconds at most), since a seek before then moves nothing
    let tries = 0;
    let id = 0;
    let rest = () => {
      if (this.playing || this.t !== 0) return;
      if (this.opts.clock().run) {
        this.scrub(t);
        this.rested = true;
      } else if (tries++ < 30) {
        id = window.setTimeout(rest, 100);
      }
    };
    id = window.setTimeout(rest, ms);
    return () => clearTimeout(id);
  }

  stop() {
    this.playing = false;
    clearTimeout(this.raf);
  }
}
