// Ghostwriter: watch code being written by an unseen hand. Point it at a
// card and it types out the code that card is made from; or give it any
// code (and, if you like, the code it started from). It types it out at a human pace with colours, line
// numbers and a caret, and can flip to the finished card at the end. Side by
// side, the code runs: the card re-renders as it is typed, and as you edit it.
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
import { isLiveRender } from '@cardstack/base/render-context';
import { inView as motionInView } from 'glimmer-motion';
import CodeIcon from '@cardstack/boxel-icons/code';
import PlayIcon from '@cardstack/boxel-icons/play';
import PauseIcon from '@cardstack/boxel-icons/pause';
import RotateCcwIcon from '@cardstack/boxel-icons/rotate-ccw';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { Slider } from '@cardstack/pretui/components/slider';
import { Chip } from '@cardstack/pretui/components/chip';
import { Button } from '@cardstack/pretui/components/button';
import { CodeBlock } from '@cardstack/pretui/components/code-block';
import { CodeEditor } from '@cardstack/pretui/components/code-editor';
import { Timeline } from './code-timeline';
import { CodePane, ReplayClock } from './code-pane';
import { LiveCard } from './live-card';
import {
  lookupSource,
  releaseSource,
  type CardSource,
  type SourceLookup,
} from './card-source';

// Motion's inView: calls back when the element enters the viewport; that
// callback's return value runs when it leaves. Returns a stop function.
const inView = motionInView as (
  el: Element,
  onEnter: () => () => void,
) => () => void;

const SPEEDS = [0.5, 1, 2, 4];
const SPEED_OPTIONS = SPEEDS.map((s) => ({ value: String(s), label: `${s}×` }));
type View = 'code' | 'both' | 'card';
const VIEW_OPTIONS: { value: View; label: string }[] = [
  { value: 'code', label: 'Code' },
  { value: 'both', label: 'Side by side' },
  { value: 'card', label: 'Card' },
];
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
class Replay extends Component<typeof Ghostwriter> {
  @tracked view: View = 'code';
  // side by side, the code as the reader has edited it; null until they do.
  // It is a scratch copy: never saved to this card or the linked one's code
  @tracked draft: string | null = null;
  // what the clock was built from, compared value by value (no big strings)
  private clockFrom: { before: string; after: string; secs: number } | null =
    null;
  private clockMemo: ReplayClock | null = null;
  // set by each format
  loops = false;
  autoplay = true;

  // the linked card's own code, read when no code was pasted in. Every view
  // of the same linked card shares one lookup (see card-source), started by
  // the watchSource modifier once the view is on the page, never in a getter
  @tracked lookup: SourceLookup | null = null;
  private lookupFor = '';

  get pasted() {
    return (this.args.model?.code ?? '').trim() ? this.args.model!.code! : '';
  }
  get previewId() {
    return String((this.args.model?.preview as any)?.id ?? '');
  }
  watchSource = modifier((_el: HTMLElement, [id, pasted]: [string, string]) => {
    const want = pasted ? '' : id;
    if (want === this.lookupFor) return;
    this.lookupFor = want;
    queueMicrotask(() => {
      if (this.lookupFor !== want || this.isDestroying) return;
      // give back the old card's lookup before taking the new one
      if (this.lookup) releaseSource(this.lookup);
      this.lookup = want ? lookupSource(want) : null;
    });
  });
  get source(): CardSource | null {
    if (this.pasted) return null;
    const id = this.previewId;
    if (!id) return null;
    return this.lookup && this.lookupFor === id
      ? this.lookup.result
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
    const was = this.clockFrom;
    if (
      this.clockMemo &&
      was &&
      was.secs === secs &&
      was.before === before &&
      was.after === after
    )
      return this.clockMemo;
    this.clockMemo?.destroy();
    const auto = secs || Math.min(40, Math.max(4, after.length / 180));
    const clock = new ReplayClock(new Timeline(before, after, auto), {
      loop: this.loops,
      loopPause: 3,
      onEnd: () => {
        // side by side, the card is already in view
        if (
          after &&
          this.view === 'code' &&
          this.args.model?.showCardAtEnd &&
          this.args.model?.preview
        )
          this.view = 'card';
      },
    });
    this.clockFrom = { before, after, secs };
    this.clockMemo = clock;
    return clock;
  }
  // starts a view's clock once it is on the page. A render nobody watches
  // (the indexer's prerender, a screenshot) and people who asked for less
  // motion get the finished code, still. Otherwise it plays, and pauses while
  // the view is scrolled out of sight, so a grid of tiles costs nothing.
  // While the linked card's code is still being read there is nothing to
  // play: the clock waits, and the one built once the code arrives starts.
  runClock = modifier((el: HTMLElement, [clock]: [ReplayClock]) => {
    let stopWatching: (() => void) | undefined;
    queueMicrotask(() => {
      if (!isLiveRender(el) || reducedMotion()) {
        clock.finish();
        return;
      }
      if (!this.code) return;
      // looping views open on the finished code, sit on it, then type again
      if (this.loops) clock.seek(clock.timeline.duration * 0.999);
      // someone who already flipped to the card isn't made to watch the code
      if (this.autoplay && this.view !== 'card') clock.play();
      // hold still while scrolled out of sight (Motion's inView)
      clock.setVisible(false);
      stopWatching = inView(el, () => {
        clock.setVisible(true);
        return () => clock.setVisible(false);
      });
    });
    return () => stopWatching?.();
  });
  get frame() {
    return this.clock.frame;
  }
  get stageLabel() {
    if (this.edited) return 'Edited · not saved';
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
  // replay over (or a still render): the finished code, to read and copy
  get showStill() {
    return this.clock.done && !this.clock.playing && !!this.code;
  }
  get hasCard() {
    return !!this.args.model?.preview;
  }
  // which sides are on screen: the code, the card, or both
  get showsCard() {
    return this.view === 'card' ? this.hasCard : this.showsBoth;
  }
  get showsCode() {
    return !this.showsCard || this.showsBoth;
  }
  get showsBoth() {
    return this.view === 'both' && (this.runsCode || this.hasCard);
  }
  // side by side, card code runs as it stands on screen. Other languages, and
  // a card whose code couldn't be read, show the linked card as it is
  get runsCode() {
    return (
      ['gts', 'gjs', 'ts', 'js'].includes(this.lang) &&
      (!!this.code || this.source?.status === 'loading')
    );
  }
  get liveCode() {
    if (this.noCode) return '';
    return this.draft ?? this.frame.text;
  }
  get moduleURL() {
    return this.source?.status === 'ready' ? this.source.url : undefined;
  }
  get cardName() {
    return this.source?.status === 'ready' ? this.source.cardName : undefined;
  }
  get runsLive() {
    return this.showsBoth && this.runsCode;
  }
  get hasViews() {
    return this.viewOptions.length > 1;
  }
  // tall enough for the whole file, so only the pane around it scrolls
  get editorLines() {
    return this.liveCode.split('\n').length + 2;
  }
  // stopped, side by side: the code can be typed into
  get editing() {
    return this.runsLive && !this.clock.playing;
  }
  get edited() {
    return this.showsBoth && this.draft !== null;
  }
  editCode = (code: string) => {
    this.clock.pause();
    this.draft = code;
  };
  discardEdits = () => (this.draft = null);
  // no replaying over someone's edits; they discard them first
  get locked() {
    return this.noCode || this.edited;
  }
  get speedOptions() {
    return SPEED_OPTIONS;
  }
  get viewOptions() {
    return VIEW_OPTIONS.filter(
      (o) =>
        o.value === 'code' ||
        this.hasCard ||
        (o.value === 'both' && this.runsCode),
    );
  }
  get speedValue() {
    return String(this.clock.speed);
  }
  get viewValue() {
    return this.showsBoth ? 'both' : this.showsCard ? 'card' : 'code';
  }
  get stageTone() {
    if (this.edited) return 'info';
    const c = this.clock;
    return c.done ? 'success' : c.playing ? 'info' : 'neutral';
  }
  formatPosition = (v: number) =>
    `${seconds(v)} of ${seconds(this.clock.timeline.duration)}`;
  get maxPosition() {
    return Number(this.duration);
  }
  get positionValue() {
    return Number(this.position);
  }
  pickSpeed = (v: string) => this.clock.setSpeed(Number(v));
  pickView = (v: string) => {
    if (v === 'card') return this.showCard();
    // back to an edit: the clock may have been started from the code view, and
    // would play the saved code beside a card that runs the edit
    if (v === 'both' && this.draft !== null) this.clock.pause();
    this.view = v as View;
  };
  // playing or scrubbing from the card alone goes back to the code
  leaveCard() {
    if (this.view === 'card') this.view = 'code';
  }
  // nothing to play until there is code; showing the card still works
  get noCode() {
    return !this.code;
  }
  seekTo = (v: number) => {
    if (this.locked) return;
    this.leaveCard();
    this.clock.pause();
    // the slider's end is rounded, so take it as the real end
    this.clock.seek(v >= this.maxPosition ? this.clock.timeline.duration : v);
  };
  get lineCount() {
    const code = this.code;
    return code ? code.split('\n').length : 0;
  }
  toggle = () => {
    if (this.locked) return;
    this.leaveCard();
    this.clock.toggle();
  };
  restart = () => {
    if (this.locked) return;
    this.leaveCard();
    this.clock.restart();
  };
  showCard = () => {
    this.clock.finish();
    this.view = 'card';
  };
  willDestroy() {
    super.willDestroy();
    this.clockMemo?.destroy();
    if (this.lookup) releaseSource(this.lookup);
    this.lookup = null;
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
      --ots-code-keyword: #c792ea;
      --ots-code-string: #c3e88d;
      --ots-code-comment: #5f7187;
      --ots-code-number: #f78c6c;
      --ots-code-name: #82aaff;
      --ots-code-digits: #3d4b5e;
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
      <article
        class='ots'
        {{this.runClock this.clock}}
        {{this.watchSource this.previewId this.pasted}}
      >
        <header class='bar'>
          <Dots />
          <span class='file'>{{this.fileLabel}}</span>
          <Chip
            class='chip'
            @label={{this.stageLabel}}
            @tone={{this.stageTone}}
            @appearance='soft'
            data-ots-stage={{this.frame.phase}}
          />
        </header>
        {{#if @model.request}}<p class='asked'><span>Asked for</span>
            “{{@model.request}}”</p>{{/if}}
        <div class='panes {{if this.showsBoth "both"}}'>
          {{#if this.showsCode}}
            <div class='pane'>
              {{#if this.waitingNote}}
                <p class='waiting' data-ots-waiting>{{this.waitingNote}}</p>
              {{else if this.editing}}
                <div class='still' data-ots-editor>
                  <CodeEditor
                    class='editor'
                    @value={{this.liveCode}}
                    @onInput={{this.editCode}}
                    @language={{this.lang}}
                    @label='Code: edit it to change the card'
                    @maxLines={{this.editorLines}}
                  />
                </div>
              {{else if this.showStill}}
                <div class='still' data-ots-still>
                  <CodeBlock
                    @code={{this.code}}
                    @language={{this.lang}}
                    @label={{this.fileLabel}}
                    @lineNumbers={{true}}
                    @wrap={{true}}
                    @maxLines={{this.lineCount}}
                  />
                </div>
              {{else}}
                <CodePane
                  @text={{this.frame.text}}
                  @cursor={{this.frame.cursor}}
                  @language={{this.lang}}
                  @follow={{true}}
                />
              {{/if}}
            </div>
          {{/if}}
          {{#if this.showsCard}}
            <div class='pane card-pane'>
              {{#if this.runsLive}}
                <LiveCard
                  @source={{this.liveCode}}
                  @moduleURL={{this.moduleURL}}
                  @cardName={{this.cardName}}
                  @like={{@model.preview}}
                  @quiet={{this.clock.playing}}
                />
              {{else}}
                <div class='preview' data-ots-preview><@fields.preview
                    @format='isolated'
                  /></div>
              {{/if}}
            </div>
          {{/if}}
        </div>
        <footer class='controls'>
          <IconButton
            class='play'
            @label={{if this.clock.playing 'Pause' 'Play'}}
            @icon={{if this.clock.playing PauseIcon PlayIcon}}
            @tone='primary'
            @appearance='accent'
            @shape='pill'
            @disabled={{this.locked}}
            data-ots-play
            {{on 'click' this.toggle}}
          />
          <IconButton
            @label='Replay from the start'
            @icon={{RotateCcwIcon}}
            @tone='neutral'
            @appearance='outlined'
            @shape='pill'
            @disabled={{this.locked}}
            data-ots-replay
            {{on 'click' this.restart}}
          />
          <Slider
            class='scrub'
            @label='Position'
            @min={{0}}
            @max={{this.maxPosition}}
            @step={{0.01}}
            @value={{this.positionValue}}
            @formatValue={{this.formatPosition}}
            @onValueChange={{this.seekTo}}
            inert={{this.locked}}
            data-ots-scrub
          />
          <span class='time'>{{this.timeLabel}}</span>
          <SegmentedControl
            @label='Speed'
            @options={{this.speedOptions}}
            @value={{this.speedValue}}
            @onValueChange={{this.pickSpeed}}
            @disabled={{this.locked}}
          />
          {{#if this.edited}}
            <Button
              @tone='neutral'
              @appearance='outlined'
              data-ots-discard
              {{on 'click' this.discardEdits}}
            >Discard edits</Button>
          {{/if}}
          {{#if this.hasViews}}
            <SegmentedControl
              @label='Show'
              @options={{this.viewOptions}}
              @value={{this.viewValue}}
              @onValueChange={{this.pickView}}
              data-ots-show
            />
          {{/if}}
        </footer>
      </article>
    </OtsFrame>
    <style scoped>
      .ots {
        --ots-code-size: 13.5px;
        container: ghostwriter / inline-size;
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
        font-variant-numeric: tabular-nums;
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
      .panes {
        min-height: 0;
        display: grid;
        grid-template: minmax(0, 1fr) / minmax(0, 1fr);
        gap: var(--ots-gap);
      }
      .both {
        grid-template-columns: repeat(2, minmax(0, 1fr));
      }
      /* too narrow for two columns: the code above, the card below */
      @container ghostwriter (width < 720px) {
        .both {
          grid-template: repeat(2, minmax(0, 1fr)) / minmax(0, 1fr);
        }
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
      /* Pret UI controls inside the fixed dark editor: point the theme
         values they read at the editor's own */
      .controls,
      .chip {
        --background: var(--ots-raised);
        --foreground: var(--ots-ink);
        --card: var(--ots-raised);
        --card-foreground: var(--ots-ink);
        --muted: var(--ots-chip);
        --muted-foreground: var(--ots-muted);
        --border: var(--ots-line-strong);
        --line-strong: var(--ots-line-strong);
        --inset: var(--ots-well);
        --primary: var(--ots-accent);
        --primary-foreground: var(--ots-accent-ink);
        --primary-ink: var(--ots-accent);
        --ring: var(--ots-accent);
        --accent: var(--ots-accent);
        --accent-foreground: var(--ots-accent-ink);
        --info: var(--ots-accent);
        --info-ink: var(--ots-live-ink);
        --success: var(--ots-done-ink);
        --success-ink: var(--ots-done-ink);
        --pretui-seg-active-ink: var(--ots-bright);
      }
      .scrub {
        flex: 1;
        min-width: 120px;
      }
      /* the finished code in Pret UI's CodeBlock, in the editor's colours */
      .still {
        height: 100%;
        overflow: auto;
        --card: var(--ots-well);
        --muted: var(--ots-well);
        --foreground: var(--ots-ink-soft);
        --card-foreground: var(--ots-ink-soft);
        color: var(--ots-ink-soft);
        --muted-foreground: var(--ots-muted);
        --border: var(--ots-line);
        --ring: var(--ots-accent);
        --primary: var(--ots-accent);
        --font-mono: var(--ots-font-mono);
        --pretui-code-size: var(--ots-code-size);
        --pretui-code-keyword: var(--ots-code-keyword);
        --pretui-code-string: var(--ots-code-string);
        --pretui-code-comment: var(--ots-code-comment);
        --pretui-code-number: var(--ots-code-number);
        --pretui-code-name: var(--ots-code-name);
        --pretui-code-digits: var(--ots-code-digits);
      }
      /* long lines scroll inside the editor, so its line numbers stay put */
      .editor {
        grid-template-columns: minmax(0, 1fr);
      }
      .time {
        font-family: var(--ots-font-mono);
        font-size: var(--ots-text-xs);
        line-height: 1;
        color: var(--ots-dim);
        font-variant-numeric: tabular-nums;
      }
    </style>
  </template>
}

// embedded: the editor window, playing on a loop, click to pause
class Embedded extends Replay {
  loops = true;
  <template>
    <OtsFrame>
      <article
        class='ots-e'
        {{this.runClock this.clock}}
        {{this.watchSource this.previewId this.pasted}}
      >
        <header class='bar'>
          <Dots />
          <span class='file'>{{this.fileLabel}}</span>
          <button
            type='button'
            class='chip {{this.frame.phase}}'
            aria-label={{if this.clock.playing 'Pause' 'Play'}}
            disabled={{this.noCode}}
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
      <article
        class='fit'
        {{this.runClock this.clock}}
        {{this.watchSource this.previewId this.pasted}}
      >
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
          <span class='sub'>{{#if this.code}}{{this.lineCount}}
              lines ·
            {{/if}}{{this.lang}}</span>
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
      .win .mini {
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
      // the card's own name wins, so renaming it in Card Info renames it
      return (
        this.cardInfo?.name?.trim() ||
        this.title?.trim() ||
        this.fileName?.trim() ||
        'Ghostwriter'
      );
    },
  });

  static isolated = Isolated;
  static embedded = Embedded;
  static fitted = Fitted;
}
