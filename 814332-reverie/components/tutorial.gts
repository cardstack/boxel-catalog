// "Watch how it works": a tutorial in chapters, played on a staged copy of a
// board. Each staged chapter is one Choreo score (see ../lib/tutorial), driven
// by its own play bar, the same way Reverie's films are. The last chapter
// plays the real film. Nothing in here writes to a card.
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
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button } from '@cardstack/pretui/components/button';
import { Input } from '@cardstack/pretui/components/input';
import { Slider } from '@cardstack/pretui/components/slider';
import { ColourBar } from '../board-image';
import { FilmPlayer } from './film-player';
import { filmOf } from '../story';
import type { Story } from '../story';
import { STAGE_H, STAGE_W, timecode } from '../lib/reverie';
import {
  CHAPTERS,
  buildChapters,
  type Pic,
  type Script,
  type TutorialData,
} from '../lib/tutorial';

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

/** Plain, untracked: read from the play bar's frame loop. */
class ScriptClock {
  c?: { run: ChoreoRun | null };
  get run() {
    return this.c?.run ?? null;
  }
  seek(t: number) {
    let run = this.run;
    if (!run) return;
    if (run.parked) run.advance();
    run.pause();
    run.time = Math.min(Math.max(0, t), Math.max(0, run.duration - 0.001));
  }
}

interface TransportSignature {
  Args: {
    clock: ScriptClock;
    total: number;
    autoplay?: boolean;
    onEnd?: () => void;
  };
}

class ScriptTransport extends Component<TransportSignature> {
  @tracked t = 0;
  @tracked playing = false;
  private raf = 0;
  private last = 0;

  willDestroy() {
    super.willDestroy();
    clearTimeout(this.raf);
  }

  start = modifier(() => {
    if (!this.args.autoplay || !isLiveRender()) return;
    let id = setTimeout(() => {
      if (!this.playing) this.toggle();
    }, 700);
    return () => clearTimeout(id);
  });

  get end() {
    return Math.max(0, this.args.total - 0.001);
  }
  get done() {
    return this.t >= this.end - 0.01;
  }
  get label() {
    return this.playing ? 'Pause' : this.done ? 'Replay' : 'Play';
  }
  get timeText() {
    return timecode(this.t) + ' / ' + timecode(this.args.total);
  }

  private frame = (now: number) => {
    let dt = (now - this.last) / 1000;
    this.last = now;
    let next = this.t + dt;
    let finished = false;
    if (next >= this.end) {
      next = this.end;
      this.playing = false;
      finished = true;
    }
    this.t = next;
    this.args.clock.seek(next);
    if (finished) {
      this.args.onEnd?.();
      return;
    }
    // the chapter's frame loop: a genuine animation clock
    if (this.playing) this.raf = nextFrame(this.frame);
  };

  toggle = () => {
    if (this.playing) {
      this.playing = false;
      clearTimeout(this.raf);
      return;
    }
    if (this.done) this.t = 0;
    this.playing = true;
    this.last = performance.now();
    this.raf = nextFrame(this.frame);
  };

  scrub = (value: number) => {
    this.t = Math.min(Math.max(0, value), this.end);
    this.args.clock.seek(this.t);
  };

  <template>
    <div class='bar' {{this.start}}>
      <Button
        class='play'
        @variant='primary'
        @size='l'
        {{on 'click' this.toggle}}
      >{{this.label}}</Button>
      <div class='track'>
        <Slider
          class='scrub'
          @label='Chapter position'
          @min={{0}}
          @max={{@total}}
          @step={{0.05}}
          @value={{this.t}}
          @onValueChange={{this.scrub}}
        />
        <span class='time'>{{this.timeText}}</span>
      </div>
    </div>
    <style scoped>
      .bar {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        gap: 16px;
        align-items: center;
      }
      .play {
        min-width: 104px;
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
        justify-self: end;
        font-family: var(--font-mono, monospace);
        font-size: 12px;
        letter-spacing: 0.08em;
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

interface PlayerSignature {
  Args: {
    script: Script;
    autoplay?: boolean;
    onEnd?: () => void;
    poster?: Pic | null;
  };
}

class ScriptPlayer extends Component<PlayerSignature> {
  clock = new ScriptClock();
  @tracked take = 0;

  get live() {
    return isLiveRender();
  }

  @cached
  get parts() {
    return this.args.script.parts.map((p) => ({
      ...p,
      slotStyle: htmlSafe('width:' + p.w + 'px;height:' + p.h + 'px'),
      dotStyle: htmlSafe(p.colour ? 'background:' + p.colour : ''),
    }));
  }

  get stageStyle() {
    return htmlSafe('width:' + STAGE_W + 'px;height:' + STAGE_H + 'px');
  }

  noop = () => {};

  /** The region compiles a score from a pass; one bump after mount makes one. */
  mount = modifier(() => {
    let id = nextFrame(() => (this.take = this.take + 1));
    return () => clearTimeout(id);
  });

  /**
   * The script whose score the region has compiled. Once it has one the region
   * sits out render passes (`@idle`): since Choreo snapshots every mounted
   * region on any render, the play bar's per-frame update would otherwise
   * replace the run each frame, back at its head, and the picture would never
   * move. A new script wakes it for one pass.
   */
  @tracked restingFor: unknown = null;
  get resting() {
    return this.restingFor !== null && this.restingFor === this.args.script;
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

  /** Scales the fixed 960x540 stage to the screen's width. */
  fit = modifier((el: HTMLElement) => {
    let set = () =>
      el.style.setProperty('--k', String(el.clientWidth / STAGE_W));
    set();
    let ro = new ResizeObserver(set);
    ro.observe(el);
    return () => ro.disconnect();
  });

  <template>
    <div class='player'>
      <div class='screen' inert aria-hidden='true' {{this.fit}}>
        {{#if this.live}}
          <div class='stage' style={{this.stageStyle}} {{this.mount}}>
            <Choreo class='region' @idle={{this.resting}} as |c|>
              <span
                class='wire'
                data-take={{this.take}}
                {{this.wire c @script this.take}}
              ></span>
              {{#each this.parts key='id' as |p|}}
                <div class='slot' style={{p.slotStyle}}>
                  <div
                    class='part part--{{p.kind}} {{p.cls}}'
                    {{motion id=p.id role='part'}}
                  >
                    {{#if (eq p.kind 'tile')}}
                      <span class='tile__photo'>
                        {{#if p.pic.url}}<img
                            src={{p.pic.url}}
                            alt=''
                            draggable='false'
                          />{{/if}}
                      </span>
                      <ColourBar @colours={{p.pic.colours}} />
                      <span class='tile__title'>{{p.pic.title}}</span>
                    {{else if (eq p.kind 'column')}}
                      <span class='col__head'>
                        {{#if p.colour}}<span
                            class='col__dot'
                            style={{p.dotStyle}}
                          ></span>{{/if}}
                        {{p.text}}
                      </span>
                    {{else if (eq p.kind 'cursor')}}
                      <svg
                        viewBox='0 0 24 24'
                        width='28'
                        height='28'
                        aria-hidden='true'
                      >
                        <path
                          d='M3 2 L3 19 L8 14.5 L11.5 22 L14.5 20.6 L11 13.3 L17.5 13.3 Z'
                        />
                      </svg>
                    {{else if (eq p.kind 'input')}}
                      <Input
                        class='fill'
                        @controlId={{p.id}}
                        @type='url'
                        @value={{p.text}}
                        @placeholder='Paste a link to an image'
                        @onInput={{this.noop}}
                      />
                    {{else if (eq p.kind 'button')}}
                      {{#if (eq p.cls 'primary')}}
                        <Button
                          class='fill'
                          @variant='primary'
                          @size='l'
                        >{{p.text}}</Button>
                      {{else}}
                        <Button
                          class='fill'
                          @appearance='outlined'
                          @size='l'
                        >{{p.text}}</Button>
                      {{/if}}
                    {{else if (eq p.kind 'panel')}}
                      <span class='panel__head'>{{p.text}}</span>
                    {{else if (eq p.kind 'chat')}}
                      <span class='chat__head'>{{p.text}}</span>
                      <span class='chat__compose'>Message the agent</span>
                    {{else if (eq p.kind 'story')}}
                      <span class='sc__poster'>
                        {{#if p.pic.url}}<img src={{p.pic.url}} alt='' />{{/if}}
                      </span>
                      <span class='sc__body'>
                        <span class='sub'>{{p.sub}}</span>
                        <span class='sc__title'>{{p.text}}</span>
                        <span class='sc__thumbs'>
                          {{#each p.pics as |q|}}
                            {{#if q.url}}<img src={{q.url}} alt='' />{{/if}}
                          {{/each}}
                        </span>
                      </span>
                    {{else if (eq p.kind 'ripple')}}{{else if
                      (eq p.kind 'drop')
                    }}{{else}}
                      {{#if p.sub}}<span class='sub'>{{p.sub}}</span>{{/if}}
                      <span class='main'>{{p.text}}</span>
                    {{/if}}
                  </div>
                </div>
              {{/each}}

              <c.Sequence>
                <c.Gate />
                <c.Parallel>
                  {{#each this.parts key='id' as |p|}}
                    <c.Tween
                      @of={{c.id p.id}}
                      @times={{p.track.times}}
                      @opacity={{p.track.opacity}}
                      @x={{p.track.x}}
                      @y={{p.track.y}}
                      @scale={{p.track.scale}}
                      @rotate={{p.track.rotate}}
                      @duration={{@script.total}}
                      @ease='linear'
                    />
                  {{/each}}
                </c.Parallel>
              </c.Sequence>
            </Choreo>
          </div>
        {{else}}
          <div class='still'>
            {{#if @poster.url}}<img src={{@poster.url}} alt='' />{{/if}}
          </div>
        {{/if}}
      </div>
      <ScriptTransport
        @clock={{this.clock}}
        @total={{@script.total}}
        @autoplay={{@autoplay}}
        @onEnd={{@onEnd}}
      />
    </div>
    <style scoped>
      .player {
        display: grid;
        gap: 14px;
      }
      .screen {
        position: relative;
        aspect-ratio: 16 / 9;
        background: var(--background);
        border: 1px solid var(--border);
        overflow: hidden;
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
        left: 0;
        top: 0;
      }
      .part {
        width: 100%;
        height: 100%;
        box-sizing: border-box;
        opacity: 0;
      }
      .fill {
        width: 100%;
        height: 100%;
        --control-h: 44px;
      }
      /* the board */
      .part--column {
        background: color-mix(in oklch, var(--muted) 55%, transparent);
      }
      .part--column.is-new {
        background: transparent;
        border: 1px dashed var(--muted-foreground);
      }
      .col__head {
        display: flex;
        gap: 8px;
        align-items: center;
        padding: 10px 12px;
        font-family: var(--font-mono);
        font-size: 13px;
        letter-spacing: 0.12em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .col__dot {
        width: 10px;
        height: 10px;
        border-radius: 50%;
      }
      .part--tile {
        display: grid;
        grid-template-rows: 104px auto minmax(0, 1fr);
        background: var(--background);
        border: 1px solid var(--border);
        box-shadow: 0 8px 24px
          color-mix(in oklch, var(--foreground) 10%, transparent);
      }
      .tile__photo {
        overflow: hidden;
        background: var(--canvas);
      }
      .tile__photo img {
        width: 100%;
        height: 100%;
        object-fit: cover;
        display: block;
      }
      .tile__title {
        padding: 8px 10px;
        font-size: 15px;
        line-height: 1.2;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .part--drop {
        border: 2px dashed var(--primary);
      }
      /* words on the stage */
      .part--text {
        display: grid;
        align-content: start;
        gap: 4px;
      }
      .eyebrow-t .main {
        font-family: var(--font-mono);
        font-size: 13px;
        letter-spacing: 0.16em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .h .main {
        font-family: var(--font-serif);
        font-style: italic;
        font-size: 40px;
        line-height: 1.1;
      }
      .status .main {
        font-size: 17px;
        color: var(--muted-foreground);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .hint .main {
        font-family: var(--font-serif);
        font-style: italic;
        font-size: 24px;
        line-height: 1.2;
      }
      .dots .main {
        font-family: var(--font-mono);
        font-size: 13px;
        letter-spacing: 0.1em;
        color: var(--muted-foreground);
      }
      .sub {
        font-family: var(--font-mono);
        font-size: 11px;
        letter-spacing: 0.1em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      /* the rules panel */
      .part--panel {
        background: var(--background);
        border-left: 1px solid var(--border);
      }
      .panel__head {
        display: block;
        padding: 12px;
        font-family: var(--font-mono);
        font-size: 13px;
        letter-spacing: 0.12em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .part--rule {
        display: grid;
        align-content: start;
        gap: 6px;
        padding: 10px 12px;
        border-top: 1px solid var(--border);
      }
      .part--rule .main {
        font-size: 16px;
        line-height: 1.3;
      }
      .part--rule.new {
        background: color-mix(in oklch, var(--primary) 16%, var(--background));
        border-top: 2px solid var(--primary);
      }
      /* the agent */
      .part--chat {
        display: flex;
        flex-direction: column;
        background: var(--muted);
        border-left: 1px solid var(--border);
      }
      .chat__head {
        padding: 16px 24px;
        font-family: var(--font-mono);
        font-size: 13px;
        letter-spacing: 0.1em;
        text-transform: uppercase;
        color: var(--muted-foreground);
        border-bottom: 1px solid var(--border);
      }
      .chat__compose {
        margin: auto 24px 24px;
        padding: 12px 14px;
        border: 1px solid var(--border);
        background: var(--background);
        font-size: 15px;
        color: var(--muted-foreground);
      }
      .part--bubble {
        display: grid;
        align-content: start;
        gap: 6px;
        padding: 12px 16px;
      }
      .part--bubble .main {
        font-size: 17px;
        line-height: 1.35;
      }
      .part--bubble.me {
        background: color-mix(in oklch, var(--primary) 22%, var(--background));
      }
      .part--bubble.agent {
        background: var(--background);
      }
      .part--story {
        display: grid;
        grid-template-columns: 170px minmax(0, 1fr);
        gap: 16px;
        padding: 12px;
        background: var(--background);
        border: 1px solid var(--border);
        box-shadow: 0 10px 30px
          color-mix(in oklch, var(--foreground) 12%, transparent);
      }
      .sc__poster {
        overflow: hidden;
        background: var(--canvas);
      }
      .sc__poster img {
        width: 100%;
        height: 100%;
        object-fit: cover;
        display: block;
      }
      .sc__body {
        display: grid;
        align-content: start;
        gap: 8px;
        min-width: 0;
      }
      .sc__title {
        font-family: var(--font-serif);
        font-style: italic;
        font-size: 34px;
        line-height: 1;
      }
      .sc__thumbs {
        display: grid;
        grid-template-columns: repeat(3, 1fr);
        gap: 4px;
        margin-top: 6px;
      }
      .sc__thumbs img {
        width: 100%;
        aspect-ratio: 1;
        object-fit: cover;
        display: block;
      }
      /* the hand */
      .part--cursor svg {
        display: block;
        fill: var(--foreground);
        stroke: var(--background);
        stroke-width: 1.5;
        filter: drop-shadow(
          0 2px 3px color-mix(in oklch, var(--background) 60%, transparent)
        );
      }
      .part--ripple {
        border-radius: 50%;
        border: 2px solid var(--primary);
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
    </style>
  </template>
}

interface TutorialSignature {
  Args: {
    story: Story | null | undefined;
    cardId: string;
  };
}

export class Tutorial extends Component<TutorialSignature> {
  @tracked index = 0;
  @tracked started = false;
  @tracked endedAt = -1;

  get chapters() {
    return CHAPTERS;
  }
  get count() {
    return CHAPTERS.length;
  }
  get chapter() {
    return CHAPTERS[this.index]!;
  }
  get isLast() {
    return this.index === CHAPTERS.length - 1;
  }
  get isFirst() {
    return this.index === 0;
  }
  get nextLabel() {
    return this.isLast
      ? 'Start again'
      : 'Next: ' + CHAPTERS[this.index + 1]!.title;
  }
  get justEnded() {
    return this.endedAt === this.index;
  }

  @cached
  get data(): TutorialData | null {
    let st = this.args.story;
    if (!st) return null;
    let pics: Record<string, Pic> = {};
    let scenePics: Pic[] = [];
    let scenes = [...(st.scenes ?? [])].sort(
      (a, b) => (a.order ?? 0) - (b.order ?? 0),
    );
    for (let sc of scenes) {
      for (let im of sc.images ?? []) {
        if (!im) continue;
        let slug =
          String(im.id ?? '')
            .split('/')
            .pop() ?? '';
        let p: Pic = {
          url: im.imageUrl || null,
          title: im.title || '',
          colours: [...(im.mainColours ?? [])],
          reason: im.reason || '',
        };
        pics[slug] = p;
        scenePics.push(p);
      }
    }
    let groups: Record<string, string | null> = {};
    for (let g of st.board?.groups ?? []) {
      if (g?.name) groups[g.name] = (g as any).colour ?? null;
    }
    return {
      id: this.args.cardId,
      boardTitle: st.board?.title || 'Your board',
      pics,
      groups,
      instruction: st.instruction || '',
      summary: st.summary || '',
      storyTitle: st.title || 'Untitled film',
      sceneCount: scenes.length,
      scenePics,
    };
  }

  @cached
  get scripts(): Script[] {
    return this.data ? buildChapters(this.data) : [];
  }

  /** A one-item list, so a new chapter mounts a fresh player and score. */
  get current(): Script[] {
    let s = this.scripts[this.index];
    return s ? [s] : [];
  }

  get poster(): Pic | null {
    return this.data?.scenePics[0] ?? null;
  }

  @cached
  get film() {
    return this.args.story ? filmOf(this.args.story) : null;
  }

  get filmId() {
    return this.args.cardId + '-tutorial-film';
  }

  stepNo = (i: number) => String(i + 1);
  isOn = (i: number) => i === this.index;

  go = (i: number) => {
    this.index = Math.min(Math.max(0, i), CHAPTERS.length - 1);
    this.started = true;
    this.endedAt = -1;
  };
  next = () => this.go(this.isLast ? 0 : this.index + 1);
  back = () => this.go(this.index - 1);
  ended = () => (this.endedAt = this.index);

  <template>
    <div class='tut'>
      <ol class='steps' aria-label='Chapters'>
        {{#each this.chapters as |ch i|}}
          <li>
            <Button
              class='step {{if (this.isOn i) "is-on"}}'
              @appearance='plain'
              @size='m'
              aria-current={{if (this.isOn i) 'step'}}
              {{on 'click' (fn this.go i)}}
            >
              <span class='step__no'>{{this.stepNo i}}</span>
              <span class='step__t'>{{ch.title}}</span>
            </Button>
          </li>
        {{/each}}
      </ol>

      <div class='tut__body'>
        <div class='tut__copy'>
          <p class='eyebrow'>Chapter
            {{this.stepNo this.index}}
            of
            {{this.count}}</p>
          <h3 class='tut__title'>{{this.chapter.title}}</h3>
          <p class='tut__line'>{{this.chapter.line}}</p>
          <div class='tut__nav'>
            <Button
              class='nav'
              @variant={{if this.justEnded 'primary' 'default'}}
              @size='l'
              {{on 'click' this.next}}
            >{{this.nextLabel}}</Button>
            {{#unless this.isFirst}}
              <Button
                class='nav'
                @appearance='outlined'
                @size='l'
                {{on 'click' this.back}}
              >Back</Button>
            {{/unless}}
          </div>
          <p class='tut__note'>Staged on a copy of the board. Nothing you see
            here changes your cards.</p>
        </div>

        <div class='tut__screen'>
          {{#if this.data}}
            {{#if this.isLast}}
              {{#if this.film}}
                <FilmPlayer
                  @film={{this.film}}
                  @filmId={{this.filmId}}
                  @autoplay={{this.started}}
                />
              {{/if}}
            {{else}}
              {{#each this.current key='id' as |script|}}
                <ScriptPlayer
                  @script={{script}}
                  @autoplay={{this.started}}
                  @onEnd={{this.ended}}
                  @poster={{this.poster}}
                />
              {{/each}}
            {{/if}}
          {{else}}
            <p class='tut__line'>The tutorial needs a film to play. Link one in
              this card's Tutorial film field.</p>
          {{/if}}
        </div>
      </div>
    </div>
    <style scoped>
      .tut {
        display: grid;
        gap: 20px;
      }
      .steps {
        list-style: none;
        margin: 0;
        padding: 0;
        display: grid;
        grid-template-columns: repeat(6, minmax(0, 1fr));
        gap: 8px;
      }
      .step {
        width: 100%;
        min-height: 52px;
        padding: 8px 0 0;
        display: grid;
        gap: 2px;
        justify-items: start;
        align-content: start;
        text-align: left;
        border: 0;
        border-top: 2px solid var(--border);
        border-radius: 0;
      }
      .step.is-on {
        border-top-color: var(--primary);
      }
      .step__no {
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.12em;
        color: var(--muted-foreground);
      }
      .step__t {
        font-size: 0.9375rem;
        line-height: 1.25;
        white-space: normal;
      }
      .step.is-on .step__t {
        color: var(--foreground);
        font-weight: 600;
      }
      .tut__body {
        display: grid;
        grid-template-columns: minmax(0, 17rem) minmax(0, 1fr);
        gap: 32px;
        align-items: start;
      }
      .tut__copy {
        display: grid;
        gap: 12px;
        align-content: start;
      }
      .eyebrow {
        margin: 0;
        font-family: var(--font-mono);
        font-size: 12px;
        letter-spacing: 0.16em;
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .tut__title {
        margin: 0;
        font-size: 2.25rem;
        font-style: italic;
        line-height: 1.05;
      }
      .tut__line {
        margin: 0;
        font-size: 1.0625rem;
        max-width: 34ch;
      }
      .tut__nav {
        display: flex;
        gap: 10px;
        flex-wrap: wrap;
        margin-top: 6px;
      }
      .nav {
        min-height: 44px;
      }
      .tut__note {
        margin: 6px 0 0;
        font-size: 0.8125rem;
        color: var(--muted-foreground);
      }
      .tut__screen {
        min-width: 0;
      }
      @container (max-width: 820px) {
        .tut__body {
          grid-template-columns: minmax(0, 1fr);
          gap: 18px;
        }
        .steps {
          grid-template-columns: none;
          grid-auto-flow: column;
          grid-auto-columns: minmax(120px, 1fr);
          overflow-x: auto;
        }
      }
    </style>
  </template>
}
