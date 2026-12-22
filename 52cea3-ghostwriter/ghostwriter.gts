// Ghostwriter: watch code being written by an unseen hand. Point it at a
// card and it types out the code that card is made from; or give it any
// code (and, if you like, the code it started from). It types it out at a human pace with colours, line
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
import type { TemplateOnlyComponent as TOC } from '@ember/component/template-only';
import { tracked } from '@glimmer/tracking';
import { modifier } from 'ember-modifier';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { isLiveRender } from '@cardstack/base/render-context';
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

type CardSource =
  | { status: 'loading' }
  | { status: 'failed'; message: string }
  | { status: 'ready'; code: string; fileName: string; language: string };

const SOURCE = { headers: { Accept: 'application/vnd.card+source' } };
const EXTS = ['.gts', '.ts', '.gjs', '.js'];

// a reference (module path) resolved against the file it appears in; card
// ids aren't always web addresses (catalog cards are "@cardstack/catalog/…"),
// and fetch understands those prefixes, so keep them in the same form
function resolveRef(ref: string, base: string) {
  if (/^https?:/.test(ref) || (!ref.startsWith('.') && !ref.startsWith('/')))
    return ref;
  if (/^https?:/.test(base)) return new URL(ref, base).href;
  return new URL(ref, `https://prefix.invalid/${base}`).pathname.slice(1);
}
const BUILT_IN = /^(@cardstack\/base\/|https:\/\/cardstack\.com\/base\/)/;

// the code a card is made from: read the card's file to see which module it
// adopts from, then read that module as written (never the compiled one)
export async function sourceOfCard(cardId: string): Promise<CardSource> {
  const res = await fetch(`${cardId}.json`, SOURCE);
  if (!res.ok)
    return {
      status: 'failed',
      message: `Couldn’t read that card (${res.status}).`,
    };
  const doc: any = await res.json().catch(() => null);
  const mod = doc?.data?.meta?.adoptsFrom?.module;
  if (typeof mod !== 'string')
    return {
      status: 'failed',
      message: 'That card doesn’t say what code it’s made from.',
    };
  const base = resolveRef(mod, cardId);
  if (BUILT_IN.test(base))
    return {
      status: 'failed',
      message:
        'That card is one of Boxel’s own types, so its code isn’t in a workspace to replay.',
    };
  const tries = /\.[a-z]+$/i.test(base) ? [base] : EXTS.map((e) => base + e);
  for (const url of tries) {
    const r = await fetch(url, SOURCE).catch(() => null);
    if (!r?.ok) continue;
    const code = await r.text();
    const fileName = url.split('/').pop() ?? '';
    return {
      status: 'ready',
      code,
      fileName,
      language: fileName.split('.').pop() || 'gts',
    };
  }
  return {
    status: 'failed',
    message: 'Couldn’t find the code that card is made from.',
  };
}

// shared by every format: one clock per view, rebuilt if the code changes
class Replay extends Component<typeof Ghostwriter> {
  @tracked view: 'code' | 'card' = 'code';
  private clockKey = '';
  private clockMemo: ReplayClock | null = null;
  // set by each format
  loops = false;
  autoplay = true;

  // the linked card's own code, fetched when no code was pasted in
  @tracked fetched: CardSource | null = null;
  private fetchedFor = '';

  get pasted() {
    return (this.args.model?.code ?? '').trim() ? this.args.model!.code! : '';
  }
  get source(): CardSource | null {
    if (this.pasted) return null;
    const id = String((this.args.model?.preview as any)?.id ?? '');
    if (!id) return null;
    if (id !== this.fetchedFor) {
      // (state only changes once the fetch answers: never during render)
      this.fetchedFor = id;
      sourceOfCard(id).then(
        (r) => {
          if (this.fetchedFor === id) this.fetched = r;
        },
        (e) => {
          if (this.fetchedFor === id)
            this.fetched = {
              status: 'failed',
              message: String(e?.message ?? e),
            };
        },
      );
    }
    return this.fetched && this.fetchedFor === id
      ? this.fetched
      : { status: 'loading' };
  }
  get code() {
    return (
      this.pasted || (this.source?.status === 'ready' ? this.source.code : '')
    );
  }
  get waitingNote() {
    const s = this.source;
    if (this.pasted) return '';
    if (!this.args.model?.preview)
      return 'Link a card to replay the code it’s made from, or paste some code in.';
    if (!s || s.status === 'loading') return 'Fetching the card’s code…';
    if (s.status === 'failed') return s.message;
    return '';
  }
  // until the linked card's code has arrived (and in the pictures taken while
  // indexing, which don't wait for it), say what will be replayed
  get shownText() {
    if (this.code) return this.frame.text;
    const p: any = this.args.model?.preview;
    if (!p) return '';
    return `// replays the code behind\n// “${p.cardTitle ?? p.title ?? 'a card'}”\n`;
  }
  get lang() {
    return (
      this.args.model?.language?.trim() ||
      (this.source?.status === 'ready' ? this.source.language : '') ||
      'gts'
    );
  }
  get clock(): ReplayClock {
    const m = this.args.model;
    const before = m?.startingCode ?? '';
    const after = this.code;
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
    return clock;
  }
  // starts a view's clock once it is on the page. A render nobody watches
  // (the indexer's prerender, a screenshot) and people who asked for less
  // motion get the finished code, still. Otherwise it plays, and pauses while
  // the view is scrolled out of sight, so a grid of tiles costs nothing.
  runClock = modifier((el: HTMLElement, [clock]: [ReplayClock]) => {
    let observer: IntersectionObserver | undefined;
    queueMicrotask(() => {
      if (!isLiveRender(el) || reducedMotion()) {
        clock.finish();
        return;
      }
      // looping views open on the finished code, sit on it, then type again
      if (this.loops) clock.seek(clock.timeline.duration * 0.999);
      if (this.autoplay) clock.play();
      if ('IntersectionObserver' in window) {
        observer = new IntersectionObserver((entries) =>
          clock.setVisible(entries.some((e) => e.isIntersecting)),
        );
        observer.observe(el);
      }
    });
    return () => observer?.disconnect();
  });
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
    return (
      this.args.model?.fileName?.trim() ||
      (this.source?.status === 'ready' ? this.source.fileName : '') ||
      `untitled.${this.lang}`
    );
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
    const code = this.code;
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

// The editor look is fixed on purpose (a dark code window whatever the
// theme), so its colours and sizes are pinned here, once, as --ots-* values
// that every format reads. The finished card shown inside uses its own theme.
const OtsFrame: TOC<{ Blocks: { default: [] } }> = <template>
  <div class='ots-frame'>{{yield}}</div>
  <style scoped>
    .ots-frame {
      display: contents;
      --ots-bg: #10141b;
      --ots-well: #0a0d12;
      --ots-raised: #161c26;
      --ots-chip: #1d2430;
      --ots-selected: #1d2b3b;
      --ots-line: #222b38;
      --ots-line-strong: #2b3647;
      --ots-ink: #dfe6f0;
      --ots-ink-soft: #c4cfdd;
      --ots-muted: #9fb0c6;
      --ots-dim: #8796aa;
      --ots-bright: #fff;
      --ots-accent: #6fd3ff;
      --ots-accent-ink: #06202c;
      --ots-live-bg: #12384a;
      --ots-live-ink: #a9e6ff;
      --ots-done-bg: #173d26;
      --ots-done-ink: #9ff0b9;
      --ots-dot-red: #ff5f57;
      --ots-dot-amber: #febc2e;
      --ots-dot-green: #28c840;
      --ots-font-ui: system-ui, -apple-system, 'Segoe UI', sans-serif;
      --ots-font-mono: ui-monospace, 'SF Mono', Menlo, Consolas, monospace;
      --ots-text: 14px;
      --ots-text-sm: 13px;
      --ots-text-xs: 12px;
      --ots-text-2xs: 11px;
      --ots-label: 10.5px;
      --ots-gap: var(--boxel-sp-xs);
      --ots-gap-sm: calc(var(--boxel-sp) * 0.5);
      --ots-gap-xs: calc(var(--boxel-sp) * 0.375);
      --ots-radius: 10px;
      --ots-radius-sm: 6px;
      --ots-button: 36px;
    }
  </style>
</template>;

// the three window dots; their size comes from --ots-dot
const Dots = <template>
  <span class='dots' aria-hidden='true'><i></i><i></i><i></i></span>
  <style scoped>
    .dots {
      display: flex;
      gap: calc(var(--ots-dot, 11px) * 0.5);
    }
    .dots i {
      width: var(--ots-dot, 11px);
      height: var(--ots-dot, 11px);
      border-radius: 50%;
      background: var(--ots-dot-red);
    }
    .dots i:nth-child(2) {
      background: var(--ots-dot-amber);
    }
    .dots i:nth-child(3) {
      background: var(--ots-dot-green);
    }
  </style>
</template>;

class Isolated extends Replay {
  <template>
    <OtsFrame>
      <article class='ots' {{this.runClock this.clock}}>
        <header class='bar'>
          <Dots />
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
          {{else if this.waitingNote}}
            <p class='waiting' data-ots-waiting>{{this.waitingNote}}</p>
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
                aria-pressed={{if (eq s this.clock.speed) 'true' 'false'}}
                {{on 'click' (fn this.setSpeed s)}}
              >{{s}}×</button>
            {{/each}}
          </span>
          {{#if this.hasCard}}
            <span class='flip' role='group' aria-label='Show'>
              <button
                type='button'
                class='spd {{unless this.showingCard "on"}}'
                aria-pressed={{if this.showingCard 'false' 'true'}}
                {{on 'click' this.showCode}}
              >Code</button>
              <button
                type='button'
                class='spd {{if this.showingCard "on"}}'
                aria-pressed={{if this.showingCard 'true' 'false'}}
                data-ots-show-card
                {{on 'click' this.showCard}}
              >Card</button>
            </span>
          {{/if}}
        </footer>
      </article>
    </OtsFrame>
    <style scoped>
      .ots {
        --ots-code-size: 13.5px;
        height: 100%;
        min-height: 520px;
        display: grid;
        grid-template-rows: auto auto minmax(0, 1fr) auto;
        gap: var(--ots-gap);
        padding: var(--boxel-sp);
        background: var(--ots-bg);
        color: var(--ots-ink);
        font-family: var(--ots-font-ui);
      }
      .bar {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-sm);
        min-width: 0;
      }
      .file {
        font-family: var(--ots-font-mono);
        font-size: var(--ots-text-sm);
        font-weight: 600;
        line-height: 1;
        color: var(--ots-muted);
        padding: var(--ots-gap-xs) var(--ots-gap);
        border-radius: var(--ots-radius-sm) var(--ots-radius-sm) 0 0;
        background: var(--ots-well);
        border: 1px solid var(--ots-line);
        border-bottom: 0;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        min-width: 0;
      }
      .chip {
        margin-left: auto;
        flex: none;
        font-size: var(--ots-text-xs);
        padding: calc(var(--ots-gap-sm) * 0.5) var(--ots-gap);
        border-radius: 999px;
        background: var(--ots-chip);
        color: var(--ots-muted);
        font-variant-numeric: tabular-nums;
      }
      .chip.on {
        background: var(--ots-live-bg);
        color: var(--ots-live-ink);
      }
      .chip.done {
        background: var(--ots-done-bg);
        color: var(--ots-done-ink);
      }
      .asked {
        margin: 0;
        font-size: var(--ots-text);
        line-height: 1.4;
        color: var(--ots-ink-soft);
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .asked span {
        font-size: var(--ots-label);
        font-weight: 600;
        line-height: 1;
        letter-spacing: 0.14em;
        text-transform: uppercase;
        color: var(--ots-accent);
        margin-right: var(--ots-gap-xs);
      }
      .pane {
        min-height: 0;
        border-radius: var(--ots-radius);
        background: var(--ots-well);
        border: 1px solid var(--ots-line);
        overflow: hidden;
      }
      .waiting {
        margin: 0;
        height: 100%;
        display: grid;
        place-items: center;
        padding: var(--boxel-sp-lg);
        text-align: center;
        font-size: var(--ots-text);
        line-height: 1.5;
        color: var(--ots-dim);
      }
      /* the finished card, in its own theme */
      .preview {
        height: 100%;
        overflow: auto;
        background: var(--background);
        color: var(--foreground);
      }
      .controls {
        display: flex;
        align-items: center;
        gap: var(--ots-gap);
        flex-wrap: wrap;
      }
      .btn {
        width: var(--ots-button);
        height: var(--ots-button);
        border-radius: 50%;
        border: 1px solid var(--ots-line-strong);
        background: var(--ots-raised);
        color: var(--ots-ink);
        font-size: var(--ots-text);
        cursor: pointer;
      }
      .btn.main {
        background: var(--ots-accent);
        border-color: var(--ots-accent);
        color: var(--ots-accent-ink);
      }
      .scrub {
        flex: 1;
        min-width: 120px;
        accent-color: var(--ots-accent);
      }
      .time {
        font-family: var(--ots-font-mono);
        font-size: var(--ots-text-xs);
        line-height: 1;
        color: var(--ots-dim);
        font-variant-numeric: tabular-nums;
      }
      .speeds,
      .flip {
        display: inline-flex;
        border: 1px solid var(--ots-line-strong);
        border-radius: var(--ots-radius-sm);
        overflow: hidden;
      }
      .spd {
        border: 0;
        background: none;
        color: var(--ots-muted);
        font-family: var(--ots-font-ui);
        font-size: var(--ots-text-xs);
        font-weight: 600;
        line-height: 1;
        padding: var(--ots-gap-sm) var(--ots-gap);
        cursor: pointer;
      }
      .spd.on {
        background: var(--ots-selected);
        color: var(--ots-bright);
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
    <OtsFrame>
      <article class='ots-e' {{this.runClock this.clock}}>
        <header class='bar'>
          <Dots />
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
            @text={{this.shownText}}
            @cursor={{this.frame.cursor}}
            @language={{this.lang}}
            @follow={{true}}
          />
        </div>
      </article>
    </OtsFrame>
    <style scoped>
      .ots-e {
        --ots-code-size: 12px;
        --ots-dot: 9px;
        height: 340px;
        display: grid;
        grid-template-rows: auto minmax(0, 1fr);
        gap: var(--ots-gap-sm);
        padding: var(--boxel-sp-sm);
        background: var(--ots-bg);
        color: var(--ots-ink);
        font-family: var(--ots-font-ui);
      }
      .bar {
        display: flex;
        align-items: center;
        gap: var(--ots-gap);
        min-width: 0;
      }
      .file {
        font-family: var(--ots-font-mono);
        font-size: var(--ots-text-xs);
        font-weight: 600;
        line-height: 1;
        color: var(--ots-muted);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        min-width: 0;
      }
      .chip {
        margin-left: auto;
        flex: none;
        border: 0;
        font-family: var(--ots-font-ui);
        font-size: var(--ots-text-xs);
        line-height: 1;
        padding: calc(var(--ots-gap-sm) * 0.625) var(--ots-gap);
        border-radius: 999px;
        background: var(--ots-chip);
        color: var(--ots-muted);
        cursor: pointer;
        font-variant-numeric: tabular-nums;
      }
      .chip.done {
        background: var(--ots-done-bg);
        color: var(--ots-done-ink);
      }
      .pane {
        min-height: 0;
        border-radius: var(--ots-gap-sm);
        background: var(--ots-well);
        border: 1px solid var(--ots-line);
        overflow: hidden;
      }
    </style>
  </template>
}

// fitted: the code typing on a loop, the title along the bottom
class Fitted extends Replay {
  loops = true;
  <template>
    <OtsFrame>
      <article class='fit' {{this.runClock this.clock}}>
        <div class='win' aria-hidden='true'>
          <span class='win-dots'><Dots /></span>
          <CodePane
            class='mini'
            @text={{this.shownText}}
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
    </OtsFrame>
    <style scoped>
      .fit {
        --ots-code-size: 9px;
        --ots-dot: 6px;
        width: 100%;
        height: 100%;
        display: grid;
        grid-template-rows: minmax(0, 1fr) auto;
        overflow: hidden;
        background: var(--ots-bg);
        color: var(--ots-ink);
        font-family: var(--ots-font-ui);
      }
      .win {
        position: relative;
        min-height: 0;
        overflow: hidden;
        margin: var(--ots-gap-sm) var(--ots-gap-sm) 0;
        border-radius: var(--ots-radius-sm);
        background: var(--ots-well);
        border: 1px solid var(--ots-line);
        padding-top: var(--boxel-sp);
      }
      .win-dots {
        position: absolute;
        top: 5px;
        left: 7px;
      }
      .win :deep(.ots-code) {
        overflow: hidden;
        padding-bottom: var(--ots-gap-sm);
      }
      .meta {
        display: grid;
        grid-template-columns: auto minmax(0, 1fr);
        grid-template-areas: 'icon title' 'icon sub';
        column-gap: var(--ots-gap-sm);
        align-items: center;
        padding: var(--ots-gap-sm) var(--ots-gap) var(--ots-gap);
        overflow: hidden;
      }
      .icon {
        grid-area: icon;
        display: grid;
        place-items: center;
        width: 28px;
        height: 28px;
        border-radius: 7px;
        background: var(--ots-live-bg);
        color: var(--ots-accent);
      }
      .title {
        grid-area: title;
        font-size: var(--ots-text-sm);
        font-weight: 700;
        line-height: 1.25;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .sub {
        grid-area: sub;
        font-family: var(--ots-font-mono);
        font-size: var(--ots-text-2xs);
        line-height: 1.3;
        color: var(--ots-dim);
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
          padding: var(--ots-gap-xs) var(--ots-gap-sm);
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

export class Ghostwriter extends CardDef {
  static displayName = 'Ghostwriter';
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
    computeVia: function (this: Ghostwriter) {
      return this.title?.trim() || this.fileName?.trim() || 'Ghostwriter';
    },
  });

  static isolated = Isolated;
  static embedded = Embedded;
  static fitted = Fitted;
}
