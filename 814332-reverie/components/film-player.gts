// The film: a story played as one Choreo score.
//
// ONE SCORE, NOT ONE PER SCENE. Every image in every scene is on stage from
// the start, and each carries keyframes for the whole running time (see
// imageTrack in ../lib/reverie). The region compiles once, parks at its head
// gate, and the play bar owns the clock from then on: playing, pausing and
// scrubbing are all writes to `run.time`. Nothing inside the region renders
// again, so no pass ever replaces the run while it is being driven.
import Component from '@glimmer/component';
import { cached, tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { modifier } from 'ember-modifier';
// @ts-expect-error the host serves this module; the catalog type check has no declarations for it
import { Choreo } from '@cardstack/choreo';
// @ts-expect-error the host serves this module; the catalog type check has no declarations for it
import { afterSettle, motion } from 'glimmer-motion';
import { isLiveRender } from '@cardstack/base/render-context';
import { Button } from '@cardstack/pretui/components/button';
import { Slider } from '@cardstack/pretui/components/slider';
import {
  STAGE_H,
  STAGE_W,
  imageTrack,
  slotsFor,
  endTrack,
  textTrack,
  timecode,
  titleTrack,
  type MoveSettingsData,
  type Track,
} from '../lib/reverie';

// The run members the clock uses. Declared here because the catalog type
// check cannot resolve @cardstack/choreo's own types.
interface ChoreoRun {
  readonly duration: number;
  readonly parked: boolean;
  time: number;
  advance(): void;
  pause(): void;
}

// the next animation step, about 30 times a second (a timer, so it stops
// with the page and never drives state from the browser's paint loop)
const nextFrame = (fn: (now: number) => void) =>
  window.setTimeout(() => fn(performance.now()), 33);

export interface FilmImage {
  url?: string | null;
  alt?: string | null;
  /** a placeholder frame's label when there is no photo (move previews) */
  label?: string | null;
  tint?: number;
}

export interface FilmScene {
  caption?: string | null;
  images: FilmImage[];
  settings: MoveSettingsData;
  duration: number;
  moveName?: string | null;
}

export interface FilmData {
  title?: string | null;
  subtitle?: string | null;
  endLine?: string | null;
  scenes: FilmScene[];
}

const TITLE_SECS = 2.8;
const END_SECS = 2.4;

interface Participant {
  id: string;
  scene: number;
  url: string | null;
  alt: string;
  label: string;
  tintClass: string;
  slotStyle: ReturnType<typeof htmlSafe>;
  track: Track;
}

interface TextPart {
  id: string;
  kind: 'title' | 'caption' | 'end';
  text: string;
  sub: string;
  track: { times: number[]; opacity: number[]; y: number[] };
}

interface Mark {
  index: number;
  label: string;
  caption: string;
  start: number;
  poster: string | null;
}

/** Plain, untracked: read from the play bar's frame loop. */
class FilmClock {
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

interface Signature {
  Args: {
    film: FilmData;
    /** scopes every participant id, e.g. the story's card id */
    filmId: string;
    /** no title or end card: a bare preview (the Move card) */
    bare?: boolean;
    /** loop when it reaches the end (the Move card) */
    loop?: boolean;
    /** start playing once mounted (the Move card's preview) */
    autoplay?: boolean;
  };
}

export class FilmPlayer extends Component<Signature> {
  clock = new FilmClock();
  @tracked take = 0;

  get live() {
    return isLiveRender();
  }

  get titleSecs() {
    return this.args.bare ? 0 : TITLE_SECS;
  }
  get endSecs() {
    return this.args.bare ? 0.4 : END_SECS;
  }

  get scenes(): FilmScene[] {
    return (this.args.film?.scenes ?? []).filter((s) => s.images.length);
  }

  @cached
  get starts(): number[] {
    let at = this.titleSecs;
    return this.scenes.map((s) => {
      let start = at;
      at += Math.max(2, s.duration || 4);
      return start;
    });
  }

  @cached
  get total(): number {
    let body = this.scenes.reduce(
      (n, s) => n + Math.max(2, s.duration || 4),
      0,
    );
    return this.titleSecs + body + this.endSecs;
  }

  @cached
  get participants(): Participant[] {
    let out: Participant[] = [];
    let starts = this.starts;
    let total = this.total;
    this.scenes.forEach((scene, si) => {
      let images = scene.images.slice(0, 4);
      let slots = slotsFor(images.length);
      let start = starts[si]!;
      let end = start + Math.max(2, scene.duration || 4);
      images.forEach((img, k) => {
        let slot = slots[k]!;
        out.push({
          id: `${this.args.filmId}-s${si}-i${k}`,
          scene: si,
          url: img.url || null,
          alt: img.alt || '',
          label: img.label || '',
          tintClass: `tint-${((img.tint ?? k) % 3) + 1}`,
          slotStyle: htmlSafe(
            `left:${slot.left}px;top:${slot.top}px;width:${slot.width}px;height:${slot.height}px`,
          ),
          track: imageTrack({
            settings: scene.settings ?? {},
            slot,
            index: k,
            count: images.length,
            sceneStart: start,
            sceneEnd: end,
            total,
          }),
        });
      });
    });
    return out;
  }

  @cached
  get texts(): TextPart[] {
    let total = this.total;
    let out: TextPart[] = [];
    if (!this.args.bare) {
      out.push({
        id: `${this.args.filmId}-title`,
        kind: 'title',
        text: this.args.film?.title || 'Untitled film',
        sub: this.args.film?.subtitle || '',
        track: titleTrack(TITLE_SECS, total),
      });
    }
    this.scenes.forEach((scene, si) => {
      if (!scene.caption) return;
      let start = this.starts[si]!;
      let end = start + Math.max(2, scene.duration || 4);
      out.push({
        id: `${this.args.filmId}-cap${si}`,
        kind: 'caption',
        text: scene.caption,
        sub: `SC ${String(si + 1).padStart(2, '0')}${scene.moveName ? ` · ${scene.moveName}` : ''}`,
        track: textTrack(start + 0.4, end, total),
      });
    });
    if (!this.args.bare) {
      out.push({
        id: `${this.args.filmId}-end`,
        kind: 'end',
        text: this.args.film?.endLine || 'Reverie',
        sub: `${this.participants.length} images · ${timecode(total)}`,
        track: endTrack(total - END_SECS + 0.1, total),
      });
    }
    return out;
  }

  @cached
  get marks(): Mark[] {
    return this.scenes.map((scene, i) => ({
      index: i,
      label: `SC ${String(i + 1).padStart(2, '0')}`,
      caption: scene.caption || scene.moveName || '',
      start: this.starts[i]!,
      poster: scene.images.find((im) => im.url)?.url ?? null,
    }));
  }

  get poster() {
    return this.scenes[0]?.images.find((im) => im.url) ?? null;
  }

  get stageStyle() {
    return htmlSafe(`width:${STAGE_W}px;height:${STAGE_H}px`);
  }

  /** The region compiles a score from a pass; one bump after mount makes one. */
  mount = modifier(() => {
    // a paint callback, as the Choreo gallery's scrubbed demos do: the bump must land after the region's first paint
    let id = nextFrame(() => (this.take = this.take + 1));
    return () => clearTimeout(id);
  });

  /**
   * The film whose score the region has compiled. Once it has one the region
   * sits out render passes (`@idle`): since Choreo snapshots every mounted
   * region on any render, the play bar's per-frame update would otherwise
   * replace the run each frame, back at its head, and the picture would never
   * move. A new film wakes it for one pass.
   */
  @tracked restingFor: unknown = null;
  get resting() {
    return this.restingFor !== null && this.restingFor === this.args.film;
  }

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

  /** Scales the fixed 960×540 stage to the screen's width. */
  fit = modifier((el: HTMLElement) => {
    let set = () =>
      el.style.setProperty('--k', String(el.clientWidth / STAGE_W));
    set();
    let ro = new ResizeObserver(set);
    ro.observe(el);
    return () => ro.disconnect();
  });

  <template>
    <div class='film' data-test-film>
      <div class='screen' {{this.fit}}>
        {{#if this.live}}
          <div class='stage' style={{this.stageStyle}} {{this.mount}}>
            <Choreo class='region' @idle={{this.resting}} as |c|>
              <span
                class='wire'
                data-take={{this.take}}
                {{this.wire c @film this.take}}
              ></span>
              {{#each this.participants key='id' as |p|}}
                <div class='slot' style={{p.slotStyle}}>
                  <div class='frame' {{motion id=p.id role='shot'}}>
                    {{#if p.url}}
                      <img src={{p.url}} alt={{p.alt}} draggable='false' />
                    {{else}}
                      <span class='tint {{p.tintClass}}'>{{p.label}}</span>
                    {{/if}}
                  </div>
                </div>
              {{/each}}
              {{#each this.texts key='id' as |t|}}
                <div
                  class='text text--{{t.kind}}'
                  {{motion id=t.id role='text'}}
                >
                  {{#if t.sub}}<span class='text__sub'>{{t.sub}}</span>{{/if}}
                  <span class='text__main'>{{t.text}}</span>
                </div>
              {{/each}}

              <c.Sequence>
                <c.Gate />
                <c.Parallel>
                  {{#each this.participants key='id' as |p|}}
                    <c.Tween
                      @of={{c.id p.id}}
                      @times={{p.track.times}}
                      @opacity={{p.track.opacity}}
                      @x={{p.track.x}}
                      @y={{p.track.y}}
                      @scale={{p.track.scale}}
                      @rotate={{p.track.rotate}}
                      @duration={{this.total}}
                      @ease='linear'
                    />
                  {{/each}}
                  {{#each this.texts key='id' as |t|}}
                    <c.Tween
                      @of={{c.id t.id}}
                      @times={{t.track.times}}
                      @opacity={{t.track.opacity}}
                      @y={{t.track.y}}
                      @duration={{this.total}}
                      @ease='linear'
                    />
                  {{/each}}
                </c.Parallel>
              </c.Sequence>
            </Choreo>
          </div>
        {{else}}
          {{! the prerender does not run motion: show the opening frame as a still }}
          <div class='still'>
            {{#if this.poster.url}}
              <img src={{this.poster.url}} alt={{this.poster.alt}} />
            {{else if @bare}}
              <span class='still__tints'>
                <span class='tint tint-1'>1</span><span
                  class='tint tint-2'
                >2</span><span class='tint tint-3'>3</span>
              </span>
            {{/if}}
            {{#unless @bare}}
              <div class='still__title'>
                <span class='text__sub'>{{@film.subtitle}}</span>
                <span class='text__main'>{{@film.title}}</span>
              </div>
            {{/unless}}
          </div>
        {{/if}}
        <span class='edge edge--l' aria-hidden='true'></span>
        <span class='edge edge--r' aria-hidden='true'></span>
      </div>
      <FilmTransport
        @clock={{this.clock}}
        @total={{this.total}}
        @marks={{this.marks}}
        @loop={{@loop}}
        @bare={{@bare}}
        @autoplay={{@autoplay}}
      />
    </div>
    <style scoped>
      .film {
        display: grid;
        gap: 14px;
      }
      .screen {
        position: relative;
        aspect-ratio: 16 / 9;
        background: var(--canvas);
        overflow: hidden;
        border: 1px solid var(--border);
      }
      .stage {
        position: absolute;
        left: 0;
        top: 0;
        transform: scale(var(--k, 1));
        transform-origin: 0 0;
      }
      .region {
        position: absolute;
        inset: 0;
      }
      .wire {
        position: absolute;
        width: 0;
        height: 0;
      }
      .slot {
        position: absolute;
      }
      .frame {
        width: 100%;
        height: 100%;
        opacity: 0;
        overflow: hidden;
        background: var(--muted);
      }
      .frame img {
        width: 100%;
        height: 100%;
        object-fit: cover;
        display: block;
        user-select: none;
      }
      .tint {
        display: grid;
        place-items: center;
        width: 100%;
        height: 100%;
        font-family: var(--font-mono, monospace);
        font-size: 40px;
        color: var(--background);
      }
      .tint-1 {
        background: var(--chart-1);
      }
      .tint-2 {
        background: var(--chart-2);
      }
      .tint-3 {
        background: var(--chart-3);
      }
      .text {
        position: absolute;
        left: 48px;
        right: 48px;
        display: grid;
        gap: 6px;
        opacity: 0;
        color: var(--foreground);
      }
      .text__sub {
        font-family: var(--font-mono, monospace);
        font-size: 13px;
        letter-spacing: 0.16em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .text__main {
        font-family: var(--font-serif, serif);
      }
      .text--title,
      .text--end {
        top: 0;
        bottom: 0;
        align-content: center;
        justify-items: center;
        text-align: center;
      }
      .text--title .text__main {
        font-size: 88px;
        line-height: 0.95;
        font-style: italic;
      }
      .text--end .text__main {
        font-size: 64px;
        font-style: italic;
      }
      .text--caption {
        left: 0;
        right: 0;
        bottom: 0;
        padding: 64px 48px 30px;
        background: linear-gradient(
          to top,
          color-mix(in oklch, var(--canvas) 82%, transparent),
          transparent
        );
      }
      .text--caption .text__main {
        font-size: 34px;
        line-height: 1.12;
        max-width: 800px;
      }
      .text--end {
        background: color-mix(in oklch, var(--canvas) 72%, transparent);
      }
      .still {
        position: absolute;
        inset: 0;
      }
      .still img {
        width: 100%;
        height: 100%;
        object-fit: cover;
        opacity: 0.45;
      }
      .still__tints {
        position: absolute;
        inset: 18% 12%;
        display: grid;
        grid-template-columns: 1.3fr 1fr;
        grid-template-rows: 1fr 1fr;
        gap: 4%;
      }
      .still__tints .tint {
        font-size: 1.5rem;
      }
      .still__tints .tint-1 {
        grid-row: 1 / 3;
      }
      .still__title {
        position: absolute;
        inset: 0;
        display: grid;
        align-content: center;
        justify-items: center;
        gap: 6px;
        text-align: center;
        padding: 16px;
      }
      .still__title .text__main {
        font-size: clamp(2rem, 6vw, 4.5rem);
        font-style: italic;
        line-height: 1;
      }
      /* sprocket edges: the one film mark, on the screen only */
      .edge {
        position: absolute;
        top: 0;
        bottom: 0;
        width: 10px;
        background-image: repeating-linear-gradient(
          to bottom,
          transparent 0 8px,
          color-mix(in oklch, var(--foreground) 14%, transparent) 8px 16px
        );
        pointer-events: none;
      }
      .edge--l {
        left: 4px;
      }
      .edge--r {
        right: 4px;
      }
    </style>
  </template>
}

interface TransportSignature {
  Args: {
    clock: FilmClock;
    total: number;
    marks: Mark[];
    loop?: boolean;
    bare?: boolean;
    autoplay?: boolean;
  };
}

/** The play bar. Its own component, so its per-frame state never renders the stage. */
class FilmTransport extends Component<TransportSignature> {
  @tracked t = 0;
  @tracked playing = false;
  private raf = 0;
  private last = 0;

  willDestroy() {
    super.willDestroy();
    clearTimeout(this.raf);
  }

  /** A preview starts itself once the score has had a moment to compile. */
  start = modifier(() => {
    if (!this.args.autoplay || !isLiveRender()) return;
    let id = setTimeout(() => {
      if (!this.playing) this.toggle();
    }, 600);
    return () => clearTimeout(id);
  });

  get end() {
    return Math.max(0, this.args.total - 0.001);
  }

  get timeText() {
    return `${timecode(this.t)} / ${timecode(this.args.total)}`;
  }

  get currentMark() {
    let marks = this.args.marks;
    let at = -1;
    marks.forEach((m, i) => {
      if (this.t >= m.start) at = i;
    });
    return at;
  }

  isCurrent = (i: number) => i === this.currentMark;

  /** The caption now playing, at reading size: the frame's own text shrinks with the screen. */
  get nowPlaying() {
    let m = this.args.marks[this.currentMark];
    return m ? `${m.label} · ${m.caption}` : '';
  }

  private frame = (now: number) => {
    let dt = (now - this.last) / 1000;
    this.last = now;
    let next = this.t + dt;
    if (next >= this.end) {
      if (this.args.loop) {
        next = 0;
      } else {
        next = this.end;
        this.playing = false;
      }
    }
    this.t = next;
    this.args.clock.seek(next);
    // the film's frame loop: a genuine animation clock
    if (this.playing) this.raf = nextFrame(this.frame);
  };

  toggle = () => {
    if (this.playing) {
      this.playing = false;
      clearTimeout(this.raf);
      return;
    }
    if (this.t >= this.end - 0.01) this.t = 0;
    this.playing = true;
    this.last = performance.now();
    this.raf = nextFrame(this.frame);
  };

  scrub = (value: number) => {
    this.t = Math.min(Math.max(0, value), this.end);
    this.args.clock.seek(this.t);
  };

  /** A scene jump lands where its images have arrived, never on its empty first frame. */
  jump = (start: number) => {
    this.scrub(start + 1.6);
  };

  <template>
    <div class='bar' {{this.start}}>
      <Button
        class='play'
        @variant='primary'
        @size='l'
        @shape='square'
        {{on 'click' this.toggle}}
        data-test-film-play
      >{{if this.playing 'Pause' 'Play'}}</Button>
      <div class='track'>
        <Slider
          class='scrub'
          @label='Film position'
          @min={{0}}
          @max={{@total}}
          @step={{0.05}}
          @value={{this.t}}
          @onValueChange={{this.scrub}}
        />
        <span class='time'>{{this.timeText}}</span>
      </div>
    </div>
    {{#unless @bare}}
      <p class='now' aria-live='polite'>{{this.nowPlaying}}</p>
      <ol class='marks' aria-label='Scenes'>
        {{#each @marks as |m|}}
          <li>
            <Button
              class='mark {{if (this.isCurrent m.index) "is-on"}}'
              @appearance='plain'
              @size='m'
              {{on 'click' (fn this.jump m.start)}}
            >
              {{#if m.poster}}
                <img class='mark__poster' src={{m.poster}} alt={{m.caption}} />
              {{/if}}
              <span class='mark__label'>{{m.label}}</span>
            </Button>
          </li>
        {{/each}}
      </ol>
    {{/unless}}
    <style scoped>
      .bar {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        gap: 16px;
        align-items: center;
      }
      .play {
        min-width: 96px;
        min-height: 44px;
        font-family: var(--font-mono, monospace);
        letter-spacing: 0.12em;
        text-transform: uppercase;
      }
      .track {
        display: grid;
        gap: 4px;
      }
      .scrub {
        width: 100%;
      }
      .time {
        font-family: var(--font-mono, monospace);
        font-size: 12px;
        letter-spacing: 0.08em;
        color: var(--muted-foreground);
        justify-self: end;
      }
      .now {
        margin: 0;
        min-height: 1.5em;
        font-family: var(--font-serif);
        font-size: 1.25rem;
        font-style: italic;
      }
      .marks {
        list-style: none;
        margin: 0;
        padding: 0;
        display: grid;
        grid-auto-flow: column;
        grid-auto-columns: minmax(72px, 1fr);
        gap: 6px;
        overflow-x: auto;
      }
      .mark {
        width: 100%;
        min-height: 44px;
        padding: 0;
        display: grid;
        gap: 4px;
        justify-items: start;
        border: 0;
        border-top: 2px solid var(--border);
        border-radius: 0;
        text-align: left;
      }
      .mark.is-on {
        border-top-color: var(--primary);
      }
      .mark__poster {
        width: 100%;
        aspect-ratio: 16 / 9;
        object-fit: cover;
        display: block;
        opacity: 0.6;
        transition: opacity 0.2s ease;
      }
      .mark.is-on .mark__poster {
        opacity: 1;
      }
      .mark__label {
        font-family: var(--font-mono, monospace);
        font-size: 12px;
        letter-spacing: 0.12em;
        color: var(--muted-foreground);
        padding-bottom: 2px;
      }
      .mark.is-on .mark__label {
        color: var(--foreground);
      }
      @media (hover: hover) {
        .mark:hover .mark__poster {
          opacity: 1;
        }
      }
    </style>
  </template>
}
