// Over the Shoulder: watch code being written, like looking over a
// developer's shoulder. Give it the code (and, if you like, the code it
// started from); it types it out at a human pace with colours, line
// numbers and a caret, and can flip to the finished card at the end.
// Pause, scrub, replay or change the speed at any time: every moment is
// worked out from the timeline, so a frame always looks the same.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import CodeIcon from '@cardstack/boxel-icons/code';
import { Timeline } from './code-timeline';
import { CodePane, ReplayClock } from './code-pane';

const SPEEDS = [0.5, 1, 2, 4];
const STAGE: Record<string, string> = {
  hold: 'Reading the code',
  deleting: 'Rewriting',
  typing: 'Writing the code',
  done: 'Done',
};

function seconds(n: number) {
  const s = Math.max(0, Math.floor(n));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}
function reducedMotion() {
  return (
    typeof window !== 'undefined' &&
    !!window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
  );
}

// shared by every format: one clock per view, rebuilt if the code changes
class Replay extends Component<typeof OverTheShoulder> {
  @tracked view: 'code' | 'card' = 'code';
  private clockKey = '';
  private clockMemo: ReplayClock | null = null;
  // set by each format
  loops = false;
  autoplay = true;

  get lang() {
    return this.args.model?.language?.trim() || 'gts';
  }
  get clock(): ReplayClock {
    const m = this.args.model;
    const before = m?.startingCode ?? '';
    const after = m?.code ?? '';
    const secs = Number(m?.typingSeconds) || 0;
    const key = `${secs}\u0001${before}\u0001${after}`;
    if (this.clockMemo && key === this.clockKey) return this.clockMemo;
    this.clockMemo?.destroy();
    const auto = secs || Math.min(40, Math.max(4, after.length / 180));
    const clock = new ReplayClock(new Timeline(before, after, auto), {
      loop: this.loops,
      loopPause: 3,
      onEnd: () => {
        if (this.args.model?.showCardAtEnd && this.args.model?.preview)
          this.view = 'card';
      },
    });
    this.clockKey = key;
    this.clockMemo = clock;
    // no animation while indexing, or for people who asked for less motion
    if (!clock.canAnimate || reducedMotion()) clock.finish();
    else if (this.autoplay) queueMicrotask(() => clock.play());
    return clock;
  }
  get frame() {
    return this.clock.frame;
  }
  get stageLabel() {
    const c = this.clock;
    const label = STAGE[c.frame.phase] ?? '';
    return c.playing
      ? `${label} · ${c.t.toFixed(1)}s`
      : c.done
        ? label
        : `Paused · ${label.toLowerCase()}`;
  }
  get timeLabel() {
    return `${seconds(this.clock.t)} / ${seconds(this.clock.timeline.duration)}`;
  }
  get duration() {
    return this.clock.timeline.duration.toFixed(2);
  }
  get position() {
    return Math.min(this.clock.t, this.clock.timeline.duration).toFixed(2);
  }
  get fileLabel() {
    return this.args.model?.fileName?.trim() || `untitled.${this.lang}`;
  }
  get hasCard() {
    return !!this.args.model?.preview;
  }
  get showingCard() {
    return this.view === 'card' && this.hasCard;
  }
  get speeds() {
    return SPEEDS;
  }
  get lineCount() {
    const code = this.args.model?.code ?? '';
    return code ? code.split('\n').length : 0;
  }
  toggle = () => {
    this.view = 'code';
    this.clock.toggle();
  };
  restart = () => {
    this.view = 'code';
    this.clock.restart();
  };
  scrub = (ev: Event) => {
    this.view = 'code';
    this.clock.pause();
    this.clock.seek(Number((ev.target as HTMLInputElement).value));
  };
  setSpeed = (s: number) => this.clock.setSpeed(s);
  showCode = () => (this.view = 'code');
  showCard = () => {
    this.clock.finish();
    this.view = 'card';
  };
  willDestroy() {
    super.willDestroy();
    this.clockMemo?.destroy();
  }
}

class Isolated extends Replay {
  <template>
    <article class='ots'>
      <header class='bar'>
        <span class='dots' aria-hidden='true'><i></i><i></i><i></i></span>
        <span class='file'>{{this.fileLabel}}</span>
        <span
          class='chip {{this.frame.phase}} {{if this.clock.playing "on"}}'
          data-ots-stage={{this.frame.phase}}
        >{{this.stageLabel}}</span>
      </header>
      {{#if @model.request}}<p class='asked'><span>Asked for</span>
          “{{@model.request}}”</p>{{/if}}
      <div class='pane'>
        {{#if this.showingCard}}
          <div class='preview' data-ots-preview><@fields.preview
              @format='isolated'
            /></div>
        {{else}}
          <CodePane
            @text={{this.frame.text}}
            @cursor={{this.frame.cursor}}
            @language={{this.lang}}
            @follow={{true}}
          />
        {{/if}}
      </div>
      <footer class='controls'>
        <button
          type='button'
          class='btn main'
          data-ots-play
          aria-label={{if this.clock.playing 'Pause' 'Play'}}
          {{on 'click' this.toggle}}
        >{{if this.clock.playing '❚❚' '▶'}}</button>
        <button
          type='button'
          class='btn'
          data-ots-replay
          aria-label='Replay from the start'
          {{on 'click' this.restart}}
        >↺</button>
        <input
          class='scrub'
          type='range'
          min='0'
          max={{this.duration}}
          step='0.01'
          value={{this.position}}
          aria-label='Position'
          {{on 'input' this.scrub}}
        />
        <span class='time'>{{this.timeLabel}}</span>
        <span class='speeds' role='group' aria-label='Speed'>
          {{#each this.speeds as |s|}}
            <button
              type='button'
              class='spd {{if (eq s this.clock.speed) "on"}}'
              {{on 'click' (fn this.setSpeed s)}}
            >{{s}}×</button>
          {{/each}}
        </span>
        {{#if this.hasCard}}
          <span class='flip' role='group' aria-label='Show'>
            <button
              type='button'
              class='spd {{unless this.showingCard "on"}}'
              {{on 'click' this.showCode}}
            >Code</button>
            <button
              type='button'
              class='spd {{if this.showingCard "on"}}'
              data-ots-show-card
              {{on 'click' this.showCard}}
            >Card</button>
          </span>
        {{/if}}
      </footer>
    </article>
    <style scoped>
      .ots {
        --ots-accent: #6fd3ff;
        --ots-code-size: 13.5px;
        height: 100%;
        min-height: 520px;
        display: grid;
        grid-template-rows: auto auto minmax(0, 1fr) auto;
        gap: 10px;
        padding: 16px;
        background: #10141b;
        color: #dfe6f0;
        font-family:
          system-ui,
          -apple-system,
          'Segoe UI',
          sans-serif;
      }
      .bar {
        display: flex;
        align-items: center;
        gap: 12px;
        min-width: 0;
      }
      .dots {
        display: flex;
        gap: 6px;
      }
      .dots i {
        width: 11px;
        height: 11px;
        border-radius: 50%;
        background: #ff5f57;
      }
      .dots i:nth-child(2) {
        background: #febc2e;
      }
      .dots i:nth-child(3) {
        background: #28c840;
      }
      .file {
        font:
          600 13px/1 ui-monospace,
          Menlo,
          monospace;
        color: #9fb0c6;
        padding: 6px 10px;
        border-radius: 6px 6px 0 0;
        background: #0a0d12;
        border: 1px solid #222b38;
        border-bottom: 0;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        min-width: 0;
      }
      .chip {
        margin-left: auto;
        flex: none;
        font-size: 12px;
        padding: 4px 10px;
        border-radius: 999px;
        background: #1d2430;
        color: #9fb0c6;
        font-variant-numeric: tabular-nums;
      }
      .chip.on {
        background: #12384a;
        color: #a9e6ff;
      }
      .chip.done {
        background: #173d26;
        color: #9ff0b9;
      }
      .asked {
        margin: 0;
        font-size: 14px;
        line-height: 1.4;
        color: #c4cfdd;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .asked span {
        font: 600 10.5px/1 system-ui;
        letter-spacing: 0.14em;
        text-transform: uppercase;
        color: var(--ots-accent);
        margin-right: 6px;
      }
      .pane {
        min-height: 0;
        border-radius: 10px;
        background: #0a0d12;
        border: 1px solid #222b38;
        overflow: hidden;
      }
      .preview {
        height: 100%;
        overflow: auto;
        background: var(--background, #fff);
        color: var(--foreground, #111);
      }
      .controls {
        display: flex;
        align-items: center;
        gap: 10px;
        flex-wrap: wrap;
      }
      .btn {
        width: 36px;
        height: 36px;
        border-radius: 50%;
        border: 1px solid #2b3647;
        background: #161c26;
        color: #dfe6f0;
        font-size: 14px;
        cursor: pointer;
      }
      .btn.main {
        background: var(--ots-accent);
        border-color: var(--ots-accent);
        color: #06202c;
      }
      .scrub {
        flex: 1;
        min-width: 120px;
        accent-color: var(--ots-accent);
      }
      .time {
        font:
          12px/1 ui-monospace,
          Menlo,
          monospace;
        color: #8796aa;
        font-variant-numeric: tabular-nums;
      }
      .speeds,
      .flip {
        display: inline-flex;
        border: 1px solid #2b3647;
        border-radius: 8px;
        overflow: hidden;
      }
      .spd {
        border: 0;
        background: none;
        color: #9fb0c6;
        font: 600 12px/1 system-ui;
        padding: 8px 10px;
        cursor: pointer;
      }
      .spd.on {
        background: #1d2b3b;
        color: #fff;
      }
      button:focus-visible,
      .scrub:focus-visible {
        outline: 2px solid var(--ots-accent);
        outline-offset: 2px;
      }
    </style>
  </template>
}

// embedded: the editor window, playing on a loop, click to pause
class Embedded extends Replay {
  loops = true;
  <template>
    <article class='ots-e'>
      <header class='bar'>
        <span class='dots' aria-hidden='true'><i></i><i></i><i></i></span>
        <span class='file'>{{this.fileLabel}}</span>
        <button
          type='button'
          class='chip {{this.frame.phase}}'
          aria-label={{if this.clock.playing 'Pause' 'Play'}}
          {{on 'click' this.toggle}}
        >{{if this.clock.playing '❚❚' '▶'}} {{this.stageLabel}}</button>
      </header>
      <div class='pane'>
        <CodePane
          @text={{this.frame.text}}
          @cursor={{this.frame.cursor}}
          @language={{this.lang}}
          @follow={{true}}
        />
      </div>
    </article>
    <style scoped>
      .ots-e {
        --ots-code-size: 12px;
        height: 340px;
        display: grid;
        grid-template-rows: auto minmax(0, 1fr);
        gap: 8px;
        padding: 12px;
        background: #10141b;
        color: #dfe6f0;
        font-family: system-ui, sans-serif;
      }
      .bar {
        display: flex;
        align-items: center;
        gap: 10px;
        min-width: 0;
      }
      .dots {
        display: flex;
        gap: 5px;
      }
      .dots i {
        width: 9px;
        height: 9px;
        border-radius: 50%;
        background: #ff5f57;
      }
      .dots i:nth-child(2) {
        background: #febc2e;
      }
      .dots i:nth-child(3) {
        background: #28c840;
      }
      .file {
        font:
          600 12px/1 ui-monospace,
          Menlo,
          monospace;
        color: #9fb0c6;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        min-width: 0;
      }
      .chip {
        margin-left: auto;
        flex: none;
        border: 0;
        font: 12px/1 system-ui;
        padding: 5px 10px;
        border-radius: 999px;
        background: #1d2430;
        color: #9fb0c6;
        cursor: pointer;
        font-variant-numeric: tabular-nums;
      }
      .chip.done {
        background: #173d26;
        color: #9ff0b9;
      }
      .pane {
        min-height: 0;
        border-radius: 8px;
        background: #0a0d12;
        border: 1px solid #222b38;
        overflow: hidden;
      }
    </style>
  </template>
}

// fitted: the code typing on a loop, the title along the bottom
class Fitted extends Replay {
  loops = true;
  <template>
    <article class='fit'>
      <div class='win' aria-hidden='true'>
        <span class='dots'><i></i><i></i><i></i></span>
        <CodePane
          class='mini'
          @text={{this.frame.text}}
          @cursor={{this.frame.cursor}}
          @language={{this.lang}}
          @follow={{true}}
        />
      </div>
      <div class='meta'>
        <span class='icon'><CodeIcon width='16' height='16' /></span>
        <span class='title'>{{@model.cardTitle}}</span>
        <span class='sub'>{{this.lineCount}} lines · {{this.lang}}</span>
      </div>
    </article>
    <style scoped>
      .fit {
        --ots-code-size: 9px;
        width: 100%;
        height: 100%;
        display: grid;
        grid-template-rows: minmax(0, 1fr) auto;
        overflow: hidden;
        background: #10141b;
        color: #dfe6f0;
        font-family: system-ui, sans-serif;
      }
      .win {
        position: relative;
        min-height: 0;
        overflow: hidden;
        margin: 8px 8px 0;
        border-radius: 6px;
        background: #0a0d12;
        border: 1px solid #222b38;
        padding-top: 16px;
      }
      .dots {
        position: absolute;
        top: 5px;
        left: 7px;
        display: flex;
        gap: 4px;
      }
      .dots i {
        width: 6px;
        height: 6px;
        border-radius: 50%;
        background: #ff5f57;
      }
      .dots i:nth-child(2) {
        background: #febc2e;
      }
      .dots i:nth-child(3) {
        background: #28c840;
      }
      .win :deep(.ots-code) {
        overflow: hidden;
        padding-bottom: 8px;
      }
      .meta {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        grid-template-areas: 'icon title' 'icon sub';
        column-gap: 8px;
        align-items: center;
        padding: 8px 10px 10px;
        overflow: hidden;
      }
      .icon {
        grid-area: icon;
        display: grid;
        place-items: center;
        width: 28px;
        height: 28px;
        border-radius: 7px;
        background: #12384a;
        color: #6fd3ff;
      }
      .title {
        grid-area: title;
        font: 700 13px/1.25 system-ui;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .sub {
        grid-area: sub;
        font:
          11px/1.3 ui-monospace,
          Menlo,
          monospace;
        color: #8796aa;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      /* tiny: just the title strip */
      @container fitted-card (height <= 80px) {
        .fit {
          grid-template-rows: minmax(0, 1fr);
        }
        .win {
          display: none;
        }
        .meta {
          padding: 6px 8px;
        }
      }
      @container fitted-card (height <= 50px) {
        .sub {
          display: none;
        }
        .meta {
          grid-template-areas: 'icon title';
        }
      }
      @container fitted-card (width <= 170px) {
        .icon {
          display: none;
        }
        .meta {
          grid-template-columns: minmax(0, 1fr);
          grid-template-areas: 'title' 'sub';
        }
      }
      @container fitted-card (width >= 400px) and (height >= 300px) {
        .fit {
          --ots-code-size: 11px;
        }
      }
    </style>
  </template>
}

export class OverTheShoulder extends CardDef {
  static displayName = 'Over the Shoulder';
  static icon = CodeIcon;
  static prefersWideFormat = true;

  @field title = contains(StringField);
  // what was asked for, shown above the code (optional)
  @field request = contains(StringField);
  // shown on the editor tab, e.g. mortgage-calculator.gts
  @field fileName = contains(StringField);
  // gts, ts, js, json, css, html, python…
  @field language = contains(StringField);
  // optional: the code on screen first, which then gets rewritten
  @field startingCode = contains(TextAreaField);
  @field code = contains(TextAreaField);
  // how long the typing takes; blank picks a pace from the code's length
  @field typingSeconds = contains(NumberField);
  // optional: the finished card, one click away (or shown at the end)
  @field preview = linksTo(CardDef);
  @field showCardAtEnd = contains(BooleanField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: OverTheShoulder) {
      return this.title?.trim() || this.fileName?.trim() || 'Over the Shoulder';
    },
  });

  static isolated = Isolated;
  static embedded = Embedded;
  static fitted = Fitted;
}
