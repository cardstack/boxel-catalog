// Flywheel plan: ideas worth acting on, and the post drafts that come from them.
//
// Agents propose and revise drafts; only a person approves one. An approval records the exact
// text it approved, so any later edit (inline, or an agent's revise) makes it stale on its own.
// Nothing here posts to X. "Posted" is a record a person makes after posting by hand.
import { XPost } from './kit/x-post';
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
  containsMany,
  getComponent,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import BooleanField from '@cardstack/base/boolean';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import DateTimeField from '@cardstack/base/datetime';
import UrlField from '@cardstack/base/url';
import {
  operation,
  operations,
  params,
  linkTo,
  card,
  bxl,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { htmlSafe } from '@ember/template';
import { realmURL, codeRef } from '@cardstack/runtime-common';
import { Input } from '@cardstack/pretui/components/input';
import { Textarea } from '@cardstack/pretui/components/textarea';
import { on } from '@ember/modifier';
import { fn, get } from '@ember/helper';
import { Button } from '@cardstack/pretui/components/button';
import { StatusChip } from '@cardstack/pretui/components/status-chip';
import { Callout } from '@cardstack/pretui/components/callout';
import * as sig from './kit/signal';
import { SignalChip } from './kit/signal-chip';
import { Account } from './network';
import { Conversation, Interpretation } from './research';
import { Play } from './playbook';
import { Voice } from './network';
import { Format, Series, MediaAsset } from './craft';
import { PostSample } from './research';
import {
  IdeaSourceField,
  IdeaStatusField,
  ShapeField,
  DraftStatusField,
  dayTime,
  dayKey,
  timeOnly,
  shortDate,
  ago,
  compact,
  liftText,
  threadParts,
  initials,
} from './shared';

const NOW_ISO = bxl`. + { at: TEXT(NOW(); "yyyy-mm-dd") + "T" + TEXT(NOW(); "hh:mm:ss") + "Z" }`;

// ════════════════════════════════════════════════════════════════════════════
// Idea
// ════════════════════════════════════════════════════════════════════════════

class IdeaBase extends Component<typeof Idea> {
  @tracked busy = false;
  @tracked error = '';
  get signal() {
    let m = this.args.model;
    return sig.idea({
      status: m.status,
      source: m.source,
      heardFrom: m.heardFrom,
    });
  }
  get status() {
    return this.args.model.status ?? 'Heard';
  }
  get isOpen() {
    return this.status === 'Heard';
  }
  decide = async (name: 'accept' | 'skip' | 'reopen', e?: Event) => {
    e?.stopPropagation();
    this.busy = true;
    this.error = '';
    try {
      await (operations(this.args.model) as any)[name]({ note: '' });
    } catch (err: any) {
      this.error = err?.message ?? String(err);
    } finally {
      this.busy = false;
    }
  };
}

class IdeaEmbedded extends IdeaBase {
  <template>
    <article class='idea is-{{this.status}}'>
      <span class='q' aria-hidden='true'>“</span>
      <div class='body'>
        <p class='quote'>{{@model.quote}}</p>
        <span class='src'>{{@model.source}}{{#if @model.heardFrom}}
            ·
            {{@model.heardFrom}}{{/if}}
          ·
          {{shortDate @model.heardAt}}</span>
        {{#if @model.proposal}}<p class='prop'><b>→</b>
            {{@model.proposal}}</p>{{/if}}
        <div class='foot'>
          <span class='chips'><SignalChip @signal={{this.signal}} /><StatusChip
              @value={{this.status}}
            /></span>
          {{#if this.isOpen}}
            <span class='acts'>
              <Button
                @size='xs'
                @appearance='outlined'
                @busy={{this.busy}}
                {{on 'click' (fn this.decide 'skip')}}
              >Skip</Button>
              <Button
                @size='xs'
                @appearance='accent'
                @tone='primary'
                @busy={{this.busy}}
                {{on 'click' (fn this.decide 'accept')}}
              >Accept</Button>
            </span>
          {{/if}}
        </div>
        {{#if this.error}}<Callout
            @tone='danger'
          >{{this.error}}</Callout>{{/if}}
      </div>
      <span class='fold' aria-hidden='true'></span>
    </article>
    <style scoped>
      .idea {
        position: relative;
        display: grid;
        grid-template-columns: 30px minmax(0, 1fr);
        gap: 6px;
        padding: 14px 18px 14px 12px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        clip-path: polygon(
          0 0,
          calc(100% - 18px) 0,
          100% 18px,
          100% 100%,
          0 100%
        );
      }
      .fold {
        position: absolute;
        top: 0;
        right: 0;
        width: 18px;
        height: 18px;
        background: linear-gradient(
          225deg,
          transparent 50%,
          var(--fw-line, #deddd7) 50%
        );
      }
      .q {
        font: 600 40px/0.9 var(--fw-display, serif);
        color: var(--fw-ink, #131416);
      }
      .body {
        display: flex;
        flex-direction: column;
        gap: 6px;
        min-width: 0;
      }
      .quote {
        margin: 0;
        font-size: 15px;
        line-height: 1.4;
        font-weight: 500;
      }
      .src {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .prop {
        margin: 0;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .foot {
        display: flex;
        justify-content: space-between;
        align-items: center;
        gap: 8px;
        margin-top: 2px;
      }
      .acts {
        display: flex;
        gap: 6px;
      }
      .chips {
        display: inline-flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 6px;
      }
      .is-Skipped {
        opacity: 0.6;
      }
    </style>
  </template>
}

class IdeaFitted extends IdeaBase {
  <template>
    <div class='fit'>
      <span class='q' aria-hidden='true'>“</span>
      <p class='quote'>{{@model.quote}}</p>
      <span class='st'><SignalChip @signal={{this.signal}} @size='dot' />
        {{this.status}}</span>
    </div>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: grid;
        grid-template-columns: 22px minmax(0, 1fr);
        grid-template-rows: minmax(0, 1fr) auto;
        gap: 2px 6px;
        padding: 10px 14px 10px 10px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .q {
        font: 600 28px/0.9 var(--fw-display, serif);
      }
      .quote {
        margin: 0;
        font-size: 13px;
        line-height: 1.35;
        font-weight: 500;
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 4;
        -webkit-box-orient: vertical;
        align-self: start;
      }
      .st {
        grid-column: 2;
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

class IdeaIsolated extends IdeaBase {
  cmp = (c: CardDef) => getComponent(c);
  get drafts(): PostDraft[] {
    return ((this.args.model.drafts ?? []) as PostDraft[]).filter(Boolean);
  }
  <template>
    <article class='sheet'>
      <span class='q' aria-hidden='true'>“</span>
      <blockquote>{{@model.quote}}</blockquote>
      <span class='src'>{{@model.source}}{{#if @model.heardFrom}}
          ·
          {{@model.heardFrom}}{{/if}}
        ·
        {{dayTime @model.heardAt}}</span>
      <section class='change'>
        <span class='eyebrow'>What it changes</span>
        <p class='prop'>{{@model.proposal}}</p>
        {{#if @model.target}}<p class='target'>Touches:
            {{@model.target}}</p>{{/if}}
        {{#if @model.evidenceNote}}<p
            class='ev'
          >{{@model.evidenceNote}}</p>{{/if}}
      </section>
      <div class='decision'>
        <SignalChip @signal={{this.signal}} @show='why' />
        <StatusChip @value={{this.status}} />
        {{#if @model.decidedBy}}<span class='by'>{{@model.decidedBy}}
            ·
            {{ago @model.decidedAt}}</span>{{/if}}
        <span class='grow'></span>
        {{#if this.isOpen}}
          <Button
            @size='s'
            @appearance='outlined'
            @busy={{this.busy}}
            {{on 'click' (fn this.decide 'skip')}}
          >Skip</Button>
          <Button
            @size='s'
            @appearance='accent'
            @tone='primary'
            @busy={{this.busy}}
            {{on 'click' (fn this.decide 'accept')}}
          >Accept</Button>
        {{else}}
          <Button
            @size='s'
            @appearance='plain'
            @busy={{this.busy}}
            {{on 'click' (fn this.decide 'reopen')}}
          >Reopen</Button>
        {{/if}}
      </div>
      {{#if this.error}}<Callout @tone='danger'>{{this.error}}</Callout>{{/if}}
      {{#if @model.conversation}}<section><span
            class='eyebrow'
          >Conversation</span><@fields.conversation
            @format='embedded'
          /></section>{{/if}}
      {{#if this.drafts.length}}
        <section class='drafts'>
          <span class='eyebrow'>Drafts from this idea</span>
          {{#each this.drafts key='id' as |d|}}<div class='cell'>{{#let
                (this.cmp d)
                as |C|
              }}<C
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}</div>{{/each}}
        </section>
      {{/if}}
    </article>
    <style scoped>
      .sheet {
        max-width: 720px;
        margin: 0 auto;
        padding: 30px 32px 40px;
        display: flex;
        flex-direction: column;
        gap: 16px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .q {
        font: 600 72px/0.6 var(--fw-display, serif);
        height: 34px;
      }
      blockquote {
        margin: 0;
        font: 500 24px/1.3 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
        text-wrap: pretty;
      }
      .src,
      .by {
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .change {
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding: 14px 16px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        border-radius: 12px;
      }
      .change p {
        margin: 0;
      }
      .prop {
        font-size: 16px;
      }
      .target,
      .ev {
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .decision {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 8px;
      }
      .grow {
        flex: 1;
      }
      section {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .cell {
        border-radius: 12px;
        overflow: hidden;
        border: 1px solid var(--fw-line, #deddd7);
      }
    </style>
  </template>
}

export class Idea extends CardDef {
  static displayName = 'Idea';

  /** What was said, in the speaker's words. */
  @field quote = contains(TextAreaField);
  @field source = contains(IdeaSourceField);
  @field heardFrom = contains(StringField);
  @field heardAt = contains(DateTimeField);
  /** The concrete change it proposes to the plan. */
  @field proposal = contains(TextAreaField);
  @field target = contains(StringField);
  @field evidenceNote = contains(TextAreaField);
  @field status = contains(IdeaStatusField);
  @field decidedBy = contains(StringField);
  @field decidedAt = contains(DateTimeField);
  @field decisionNote = contains(StringField);
  /** Where in a ramble it was said, in seconds. */
  @field atSecond = contains(NumberField);
  /** Revise, Add or Replace: what it does to the plan. */
  @field changeKind = contains(StringField);
  @field targetDraft = linksTo(() => PostDraft);
  @field conversation = linksTo(() => Conversation);
  @field interpretation = linksTo(() => Interpretation);
  @field drafts = linksToMany(() => PostDraft, {
    query: { filter: { eq: { 'idea.id': '$this.id' } }, page: { size: 20 } },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Idea) {
      let q = String(this.quote ?? '')
        .replace(/\s+/g, ' ')
        .trim();
      return q.length > 70 ? `${q.slice(0, 67)}…` : q || 'Idea';
    },
  });

  @operation static accept = {
    base: 'transform',
    params: { note: StringField, at: StringField },
    input: NOW_ISO,
    transformations: bxl`
      .status = "Accepted";
      .decidedBy = actor();
      .decidedAt = params("at");
      .decisionNote = params("note");
    `,
  } satisfies OperationDeclaration;

  @operation static skip = {
    base: 'transform',
    params: { note: StringField, at: StringField },
    input: NOW_ISO,
    transformations: bxl`
      .status = "Skipped";
      .decidedBy = actor();
      .decidedAt = params("at");
      .decisionNote = params("note");
    `,
  } satisfies OperationDeclaration;

  /** Put an idea's change on the board (Ramble's Apply). The draft side is takeIdea / draftFromIdea in the same batch. */
  @operation static applyChange = {
    base: 'transform',
    params: { note: StringField, at: StringField },
    input: NOW_ISO,
    transformations: bxl`
      assert(.status != "Skipped"; "A skipped idea isn't applied. Reopen it first.");
      .status = "Applied";
      .decidedBy = actor();
      .decidedAt = params("at");
      .decisionNote = params("note");
    `,
  } satisfies OperationDeclaration;

  @operation static reopen = {
    base: 'transform',
    params: { note: StringField },
    transformations: bxl`
      .status = "Heard";
      .decidedBy = null;
      .decidedAt = null;
      .decisionNote = params("note");
    `,
  } satisfies OperationDeclaration;

  static embedded = IdeaEmbedded;
  static fitted = IdeaFitted;
  static isolated = IdeaIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// PostDraft
// ════════════════════════════════════════════════════════════════════════════

// ── Copy helpers, shared by the draft's templates and the Studio section ────
// `[[fill: what is missing]]` marks a detail only a person can supply.
const BLANK_SRC = '\\[\\[\\s*fill\\s*:?\\s*([^\\]]*?)\\s*\\]\\]';
const blankRe = () => new RegExp(BLANK_SRC, 'gi');
const TZ_NY = 'America/New_York';

/** Code-point length: what a person would count. */
export function charLen(s: string | null | undefined): number {
  return [...String(s ?? '')].length;
}

/** Every blank in the copy, in order: its prompt ("which subscription"). */
export function blanksIn(text: string | null | undefined): string[] {
  return [...String(text ?? '').matchAll(blankRe())].map(
    (m) => (m[1] ?? '').trim() || 'the missing detail',
  );
}

/** Replaces blank i with values[i] wherever a value was typed; other blanks stay. */
export function fillBlanks(
  text: string | null | undefined,
  values: Record<number, string>,
): string {
  let i = -1;
  return String(text ?? '').replace(blankRe(), (m) => {
    i++;
    let v = (values[i] ?? '').trim();
    return v ? v : m;
  });
}

/** Minutes after midnight in New York time. */
export function etMinutes(d: Date | string | null | undefined): number | null {
  if (!d) return null;
  let v = d instanceof Date ? d : new Date(d);
  if (Number.isNaN(v.getTime())) return null;
  let p = new Intl.DateTimeFormat('en-US', {
    timeZone: TZ_NY,
    hour: 'numeric',
    minute: 'numeric',
    hourCycle: 'h23',
  }).formatToParts(v);
  let get = (t: string) => Number(p.find((x) => x.type === t)?.value ?? 0);
  return (get('hour') % 24) * 60 + get('minute');
}

export interface PreviewSeg {
  text: string;
  blank: boolean;
  filled: boolean;
}
export interface PreviewPart {
  segs: PreviewSeg[];
  options: string[];
  meta: string;
  chars: number;
  over: boolean;
}

/** The thread as it would read: one entry per post, blanks marked, typed fills shown in place. */
export function previewParts(
  text: string | null | undefined,
  fills: Record<number, string> = {},
): PreviewPart[] {
  let parts = threadParts(text);
  let k = 0;
  return parts.map((part, i) => {
    let at = part.indexOf('[poll]');
    let body = at >= 0 ? part.slice(0, at).trim() : part;
    let options =
      at >= 0
        ? part
            .slice(at + 6)
            .split('\n')
            .map((s) => s.trim())
            .filter(Boolean)
        : [];
    let segs: PreviewSeg[] = [];
    let last = 0;
    let posted = '';
    for (let m of body.matchAll(blankRe())) {
      let before = body.slice(last, m.index);
      if (before) segs.push({ text: before, blank: false, filled: false });
      let v = (fills[k] ?? '').trim();
      segs.push({
        text: v || `[${(m[1] ?? '').trim() || 'fill'}]`,
        blank: true,
        filled: !!v,
      });
      posted += before + (v || m[0]);
      last = (m.index ?? 0) + m[0].length;
      k++;
    }
    let rest = body.slice(last);
    if (rest) segs.push({ text: rest, blank: false, filled: false });
    posted += rest;
    for (let o of options) k += [...o.matchAll(blankRe())].length;
    let chars = charLen(posted);
    let n = parts.length;
    return {
      segs,
      options,
      chars,
      over: chars > 280,
      meta: `${n > 1 ? `${i + 1}/${n} · ` : ''}${chars} chars${options.length ? ` · poll, ${options.length} options` : ''}`,
    };
  });
}

export interface DraftCheck {
  ok: boolean;
  label: string;
}

/** The checks a person reads before approving: hook (T01), blanks, length, launch window (T03). */
export function draftChecks(
  text: string | null | undefined,
  at: Date | string | null | undefined,
  launch: Date | null | undefined,
): DraftCheck[] {
  let parts = previewParts(text);
  let firstPart = threadParts(text)[0] ?? '';
  let hook = (firstPart.split('[poll]')[0] ?? '').split('\n')[0]?.trim() ?? '';
  let hookLen = charLen(hook);
  let blanks = blanksIn(text).length;
  let checks: DraftCheck[] = [
    {
      ok: hookLen > 0 && hookLen <= 90,
      label: hookLen
        ? `Hook is ${hookLen} characters (T01: under 90)`
        : 'No hook line yet (T01)',
    },
    {
      ok: blanks === 0,
      label:
        blanks === 0
          ? 'No blanks left'
          : blanks === 1
            ? 'A blank is still unfilled'
            : `${blanks} blanks are still unfilled`,
    },
  ];
  let over = parts.findIndex((p) => p.over);
  if (parts.length > 1) {
    checks.push({
      ok: over < 0,
      label:
        over < 0
          ? 'Every post in the thread fits 280'
          : `Post ${over + 1} of ${parts.length} is ${parts[over]?.chars} characters (over 280)`,
    });
  } else {
    checks.push({
      ok: over < 0,
      label:
        over < 0
          ? 'Fits in one post'
          : `${parts[0]?.chars ?? 0} characters: over 280 for one post`,
    });
  }
  if (launch && at && dayKey(at) === dayKey(launch)) {
    let m = etMinutes(at) ?? 0;
    let inside = m >= 9 * 60 && m <= 13 * 60;
    checks.push({
      ok: inside,
      label: inside
        ? 'Inside the 9 AM–1 PM ET launch window (T03)'
        : `Outside the 9 AM–1 PM ET launch window: ${timeOnly(at)} (T03)`,
    });
  }
  return checks;
}

export type DraftState =
  | 'needs'
  | 'stale'
  | 'drafting'
  | 'back'
  | 'approved'
  | 'posted'
  | 'dropped';

/** Where a draft stands for a person. `stale` = approved once, edited since. */
export function draftState(d: PostDraft): DraftState {
  let s = d.status ?? 'Drafting';
  if (s === 'Posted') return 'posted';
  if (s === 'Dropped') return 'dropped';
  if (d.isApproved) return 'approved';
  if (d.approvedBy) return 'stale';
  if (s === 'Changes requested') return 'back';
  if (s === 'Drafting') return 'drafting';
  return 'needs';
}
export const STATE_LABEL: Record<DraftState, string> = {
  needs: 'Needs you',
  stale: 'Edited · approve again',
  drafting: 'Drafting',
  back: 'Sent back',
  approved: 'Approved',
  posted: 'Posted',
  dropped: 'Dropped',
};

/** An account's avatar grey: ink for the founder, dark grey for company accounts, mid grey for the rest. Never a hue. */
export function accountTone(a: Account | null | undefined): string {
  switch (a?.role) {
    case 'Founder anchor':
      return 'var(--fw-ink, #131416)';
    case 'Company':
      return 'var(--fw-ink-2, #3e3d39)';
    default:
      return 'var(--fw-muted, #5f5d57)';
  }
}

/** A draft's signal: the strongest of the evidence behind it (its conversation, play and format). */
export function draftSignal(d: PostDraft): sig.Signal {
  let parts: { from: string; signal: sig.Signal }[] = [];
  let c = d.conversation as Conversation | undefined;
  if (c)
    parts.push({
      from: `conversation “${c.name ?? 'untitled'}”`,
      signal: sig.conversation({
        stage: c.stage,
        rank: c.rank,
        evidenceCount: c.postCount,
      }),
    });
  let p = d.play as Play | undefined;
  if (p)
    parts.push({
      from: `play ${p.code ?? ''}`.trim(),
      signal: sig.play({
        verdict: p.verdict,
        evidenceCount:
          p.evidenceCount ??
          ((p.evidence ?? []) as PostSample[]).filter(Boolean).length,
      }),
    });
  let f = d.format as Format | undefined;
  if (f)
    parts.push({
      from: `format “${f.name ?? 'untitled'}”`,
      signal: sig.format({ liftMedian: f.liftMedian, postsN: f.postsN }),
    });
  return sig.draft(parts);
}

export function longWhen(d: Date | string | null | undefined): string {
  return d ? `${dayTime(d)} ET` : 'Not scheduled';
}

const opsOf = (d: PostDraft) => operations(d) as any;

/**
 * The one way a person approves. It sends the copy they read (`seen`) with the copy they sign
 * (`text`, which may carry their own edits), so the realm refuses when the draft has moved on.
 */
export const approveDraft = (
  d: PostDraft,
  text: string = d.text ?? '',
  seen: string = d.text ?? '',
) => opsOf(d).approve({ text, seen });

// ── DraftEditor: the approval desk's editor, also the draft's own page ─────
// Text bound to the draft's `text` through the `revise` operation on blur (so an agent and a
// person write the same way). Approval stores `approvedText`, so any later edit reopens review.
export interface DraftEditorSignature {
  Args: {
    draft: PostDraft;
    launch?: Date | null;
    /** The app's write wrapper (busy key, error banner, notice). Falls back to local handling. */
    run?: (
      key: string,
      fn: () => Promise<unknown>,
      done?: string,
    ) => Promise<void>;
    isBusy?: (key: string) => boolean;
    open?: (card: CardDef) => void;
    extraChecks?: DraftCheck[];
  };
}

export class DraftEditor extends GlimmerComponent<DraftEditorSignature> {
  @tracked buffer: string | null = null;
  @tracked bufferFor = '';
  /** The stored copy when the edit began; once the stored copy moves on, the box follows it. */
  @tracked bufferBase: string | null = null;
  @tracked fills: Record<string, string> = {};
  @tracked sendingFor = '';
  @tracked note = '';
  @tracked localBusy = '';
  @tracked localError = '';

  get d() {
    return this.args.draft;
  }
  get id() {
    return this.d.id ?? 'new';
  }
  get textId() {
    return `fw-draft-text-${this.id}`;
  }
  get noteId() {
    return `fw-draft-note-${this.id}`;
  }
  get stored() {
    return this.d.text ?? '';
  }
  get editing() {
    return (
      this.bufferFor === this.id &&
      this.buffer != null &&
      this.stored === this.bufferBase
    );
  }
  /** What the box shows: an unsaved (or failed) edit for this draft, or the stored copy. */
  get text() {
    return this.editing ? (this.buffer ?? '') : this.stored;
  }
  get sendingBack() {
    return this.sendingFor === this.id;
  }
  get fillValues(): Record<number, string> {
    let out: Record<number, string> = {};
    let pre = `${this.id}#`;
    for (let [k, v] of Object.entries(this.fills))
      if (k.startsWith(pre)) out[Number(k.slice(pre.length))] = v;
    return out;
  }
  /** The copy with any typed fills applied: what a save or an approval sends. */
  get pending() {
    return fillBlanks(this.text, this.fillValues);
  }
  get dirty() {
    return this.pending !== this.stored;
  }
  get state() {
    return draftState(this.d);
  }
  get closed() {
    return this.state === 'posted' || this.state === 'dropped';
  }
  get account() {
    return this.d.account as Account | undefined;
  }
  get handle() {
    return this.account?.handle ? `@${this.account.handle}` : 'No account';
  }
  get name() {
    return this.account?.displayName ?? this.handle;
  }
  get initials() {
    return initials(this.account?.displayName ?? this.account?.handle);
  }
  get toneStyle() {
    return htmlSafe(`--tone: ${accountTone(this.account)}`);
  }
  get shapeLabel() {
    let n = threadParts(this.text).length;
    return `${this.d.shape ?? 'Single'}${n > 1 ? ` · ${n} posts` : ''}`;
  }
  get whenLong() {
    return longWhen(this.d.scheduledFor);
  }
  get byline() {
    return this.d.draftedBy ? `drafted by ${this.d.draftedBy}` : 'draft';
  }
  get editNote() {
    if (this.closed) return `${STATE_LABEL[this.state]}: the copy is locked`;
    if (this.state === 'approved')
      return this.dirty
        ? 'Unsaved edit: saving it reopens review'
        : `Approved by ${this.d.approvedBy}`;
    if (this.state === 'stale') return 'Edited after approval: approve again';
    return this.dirty
      ? 'Unsaved: saves when you leave the box'
      : 'Saves when you leave the box';
  }
  get warnNote() {
    return this.state === 'stale' || (this.state === 'approved' && this.dirty);
  }
  get blanks() {
    let vals = this.fillValues;
    return blanksIn(this.text).map((prompt, index) => ({
      prompt,
      index,
      value: vals[index] ?? '',
      inputId: `fw-fill-${this.id}-${index}`,
    }));
  }
  get openBlanks() {
    return blanksIn(this.pending).length;
  }
  get blankLead() {
    let n = blanksIn(this.text).length;
    return n === 1 ? '1 blank to fill.' : `${n} blanks to fill.`;
  }
  get parts() {
    return previewParts(this.text, this.fillValues);
  }
  /** Our company accounts show X's verified badge; the founder's account doesn't claim one. */
  get xVerified() {
    return this.account?.role === 'Company';
  }
  get xTime() {
    return this.d.scheduledFor ? shortDate(this.d.scheduledFor as any) : 'now';
  }
  get partLabel() {
    let n = this.parts.length;
    if (n > 1) return `${n}-post thread`;
    return this.parts[0]?.options.length ? 'Poll' : 'Single post';
  }
  get checks() {
    return [
      ...draftChecks(this.pending, this.d.scheduledFor, this.args.launch),
      ...(this.args.extraChecks ?? []),
    ];
  }
  get approveLabel() {
    if (this.state === 'approved' && !this.dirty) return 'Approved';
    if (this.openBlanks) return 'Fill the blank first';
    return this.state === 'stale' || this.dirty
      ? 'Approve revision'
      : 'Approve';
  }
  get cannotApprove() {
    return (
      this.closed ||
      this.openBlanks > 0 ||
      !this.pending.trim() ||
      (this.state === 'approved' && !this.dirty)
    );
  }
  get evidence() {
    let own = ((this.d.evidence ?? []) as PostSample[]).filter(Boolean);
    let play = this.d.play as Play | undefined;
    let posts = own.length
      ? own
      : ((play?.evidence ?? []) as PostSample[]).filter(Boolean);
    return {
      from:
        own.length || !posts.length ? '' : `Behind ${play?.code ?? 'the play'}`,
      rows: posts.slice(0, 4).map((p) => ({
        card: p,
        big: p.lift != null ? liftText(p.lift) : compact(p.impressions),
        unit: p.lift != null ? '× their median' : 'views',
        text: String(p.text ?? '')
          .replace(/\s+/g, ' ')
          .trim(),
        who: `@${p.authorHandle ?? '?'}${p.authorFollowers ? ` · ${compact(p.authorFollowers)} followers` : ''}`,
      })),
    };
  }
  get tags() {
    let out: { card: CardDef; code: string; label: string }[] = [];
    let play = this.d.play as Play | undefined;
    if (play)
      out.push({
        card: play,
        code: play.code ?? 'Play',
        label: play.name ?? play.cardTitle ?? '',
      });
    let conv = this.d.conversation as Conversation | undefined;
    if (conv)
      out.push({
        card: conv,
        code: 'Pulse',
        label: conv.name ?? conv.cardTitle ?? '',
      });
    let series = this.d.series as CardDef | undefined;
    if (series)
      out.push({
        card: series,
        code: 'Series',
        label: (series as any).cardTitle ?? '',
      });
    let format = this.d.format as CardDef | undefined;
    if (format)
      out.push({
        card: format,
        code: 'Format',
        label: (format as any).cardTitle ?? '',
      });
    return out;
  }
  get canOpen() {
    return !!this.args.open;
  }
  get signal() {
    return draftSignal(this.d);
  }

  // ── busy and errors: the app's wrapper when given, otherwise local ──
  busy = (key: string) =>
    this.args.isBusy ? this.args.isBusy(key) : this.localBusy === key;
  exec = async (key: string, fn: () => Promise<unknown>, done?: string) => {
    if (this.args.run) return this.args.run(key, fn, done);
    this.localBusy = key;
    this.localError = '';
    try {
      await fn();
    } catch (e: any) {
      this.localError = e?.message ?? String(e);
    } finally {
      this.localBusy = '';
    }
  };
  get approving() {
    return this.busy(`approve-${this.id}`);
  }
  get saving() {
    return this.busy(`save-${this.id}`);
  }
  get sending() {
    return this.busy(`back-${this.id}`);
  }

  // ── edits ──
  /** Folds typed fills into the box before a write, so blank numbering never shifts under them. */
  stage = () => {
    let text = this.pending;
    if (text !== this.stored) {
      if (!this.editing) this.bufferBase = this.stored;
      this.buffer = text;
      this.bufferFor = this.id;
    }
    let pre = `${this.id}#`;
    this.fills = Object.fromEntries(
      Object.entries(this.fills).filter(([k]) => !k.startsWith(pre)),
    );
    return text;
  };
  onInput = (e: Event) => {
    if (!this.editing) this.bufferBase = this.stored;
    this.buffer = (e.target as HTMLTextAreaElement).value;
    this.bufferFor = this.id;
  };
  setFill = (index: number, e: Event) => {
    this.fills = {
      ...this.fills,
      [`${this.id}#${index}`]: (e.target as HTMLInputElement).value,
    };
  };
  /** Clicking a button blurs the box, which saves it: the click's own write waits for that save. */
  lastSave: Promise<unknown> = Promise.resolve();
  /** Writes the box (and any typed fills) to the draft through `revise`. */
  save = async () => {
    if (!this.dirty || this.closed) return;
    let d = this.d;
    let wasApproved = this.state === 'approved';
    let text = this.stage();
    this.lastSave = this.exec(
      `save-${this.id}`,
      () => opsOf(d).revise({ text, note: d.reviewNotes ?? null }),
      wasApproved
        ? 'Saved. The edit reopened review: approve it again.'
        : undefined,
    );
    await this.lastSave;
  };
  approve = async () => {
    if (this.cannotApprove) return;
    let d = this.d;
    let seen = this.stored;
    let text = this.stage();
    await this.exec(
      `approve-${this.id}`,
      async () => {
        await this.lastSave;
        await approveDraft(d, text, seen);
      },
      'Approved. It waits in the run of show; post it by hand when its time comes.',
    );
  };
  toggleSendBack = () => {
    this.sendingFor = this.sendingBack ? '' : this.id;
  };
  setNote = (e: Event) => {
    this.note = (e.target as HTMLTextAreaElement).value;
  };
  sendBack = async () => {
    let d = this.d;
    let edited = this.dirty;
    let text = this.stage();
    let note = this.note.trim() || null;
    await this.exec(
      `back-${this.id}`,
      async () => {
        await this.lastSave;
        if (edited)
          await opsOf(d).revise({ text, note: d.reviewNotes ?? null });
        await opsOf(d).requestChanges({ note });
      },
      'Sent back to Claude with your note.',
    );
    this.note = '';
    this.sendingFor = '';
  };
  openCard = (c: CardDef) => this.args.open?.(c);

  <template>
    <div class='ed-wrap'>
      <section class='ed' aria-label='Draft'>
        <div class='who'>
          <span class='sq' style={{this.toneStyle}}></span>
          <b>{{this.handle}}</b>
          <span class='meta'>{{this.shapeLabel}} · {{this.whenLong}}</span>
          <span class='by'>{{this.byline}}</span>
        </div>

        <div class='field'>
          <div class='lab'>
            <label for={{this.textId}}>Text · a line of
              <code>---</code>
              splits the thread</label>
            <span class='note {{if this.warnNote "warn"}}'>{{if
                this.saving
                'Saving…'
                this.editNote
              }}</span>
          </div>
          <Textarea
            @controlId={{this.textId}}
            rows='10'
            @value={{this.text}}
            @readonly={{this.closed}}
            {{on 'input' this.onInput}}
            {{on 'blur' this.save}}
          />
        </div>

        {{#if this.blanks.length}}
          <div class='blanks'>
            <p><b>⚠ {{this.blankLead}}</b>
              Type the real detail; it replaces the
              <code>[[fill: …]]</code>
              marker when you leave the field. Nothing with a blank can be
              approved.</p>
            {{#each this.blanks key='inputId' as |b|}}
              <div class='blank'>
                <label for={{b.inputId}}>{{b.prompt}}</label>
                <Input
                  @controlId={{b.inputId}}
                  @type='text'
                  @value={{b.value}}
                  @placeholder='The real detail'
                  @readonly={{this.closed}}
                  data-test-draft-blank={{b.index}}
                  {{on 'input' (fn this.setFill b.index)}}
                  {{on 'change' this.save}}
                />
              </div>
            {{/each}}
          </div>
        {{/if}}

        <div class='preview'>
          <span class='eyebrow'>Preview · {{this.partLabel}}</span>
          {{#if this.parts.length}}
            <XPost
              @name={{this.name}}
              @handle={{this.account.handle}}
              @verified={{this.xVerified}}
              @time={{this.xTime}}
              @parts={{this.parts}}
              @quoteOf={{this.d.quoteOfUrl}}
            />
            <ul class='xmeta'>
              {{#each this.parts as |part|}}<li
                  class={{if part.over 'over'}}
                >{{part.meta}}{{#if part.over}}
                    · ⚠ over 280{{/if}}</li>{{/each}}
            </ul>
          {{else}}
            <p class='quiet'>No copy yet.</p>
          {{/if}}
        </div>

        {{#if this.sendingBack}}
          <div class='back'>
            <label for={{this.noteId}}>What should Claude change? (optional)</label>
            <Textarea
              @controlId={{this.noteId}}
              rows='3'
              @value={{this.note}}
              @placeholder='e.g. Use the WHOOP story, and drop the last line.'
              {{on 'input' this.setNote}}
            />
            <div class='row'>
              <Button
                @size='s'
                @appearance='accent'
                @tone='primary'
                @busy={{this.sending}}
                {{on 'click' this.sendBack}}
              >Send back</Button>
              <Button
                @size='s'
                @appearance='plain'
                {{on 'click' this.toggleSendBack}}
              >Cancel</Button>
            </div>
          </div>
        {{/if}}

        <div class='acts'>
          <Button
            @size='l'
            @appearance='accent'
            @tone='primary'
            @disabled={{this.cannotApprove}}
            @busy={{this.approving}}
            data-test-draft-approve
            {{on 'click' this.approve}}
          >{{this.approveLabel}}</Button>
          {{#unless this.closed}}
            {{#unless this.sendingBack}}
              <Button
                @size='l'
                @appearance='outlined'
                {{on 'click' this.toggleSendBack}}
              >Send back to Claude</Button>
            {{/unless}}
          {{/unless}}
          <span class='sign'>Approval signs this exact text. Any edit after it
            reopens review.</span>
        </div>
        {{#if this.localError}}<Callout
            @tone='danger'
          >{{this.localError}}</Callout>{{/if}}
      </section>

      <aside class='rail' aria-label='Why this draft'>
        <div class='blk'>
          <span class='eyebrow'>Evidence strength</span>
          <span class='sigrow'><SignalChip
              @signal={{this.signal}}
              @show='why'
            /></span>
        </div>
        <div class='blk'>
          <span class='eyebrow'>Why Claude wrote this</span>
          {{#if @draft.rationale}}<p
              class='rat'
            >{{@draft.rationale}}</p>{{else}}<p class='quiet'>Claude left no
              reasoning on this draft.</p>{{/if}}
        </div>
        {{#if @draft.reviewNotes}}
          <div class='blk'>
            <span class='eyebrow'>Review notes</span>
            <p class='rat'>{{@draft.reviewNotes}}</p>
          </div>
        {{/if}}
        <div class='blk'>
          <span class='eyebrow'>Evidence{{#if this.evidence.from}}
              ·
              {{this.evidence.from}}{{/if}}</span>
          {{#each this.evidence.rows as |e|}}
            {{#if this.canOpen}}
              <button
                type='button'
                class='ev'
                {{on 'click' (fn this.openCard e.card)}}
              >
                <span class='lift'><b>{{e.big}}</b><span
                  >{{e.unit}}</span></span>
                <span class='evt'><span class='evq'>{{e.text}}</span><span
                    class='evw'
                  >{{e.who}}</span></span>
              </button>
            {{else}}
              <div class='ev'>
                <span class='lift'><b>{{e.big}}</b><span
                  >{{e.unit}}</span></span>
                <span class='evt'><span class='evq'>{{e.text}}</span><span
                    class='evw'
                  >{{e.who}}</span></span>
              </div>
            {{/if}}
          {{else}}
            <p class='quiet'>No evidence posts linked yet.</p>
          {{/each}}
        </div>
        {{#if this.tags.length}}
          <div class='blk'>
            <span class='eyebrow'>Plays and pulse</span>
            <div class='tags'>
              {{#each this.tags as |t|}}
                {{#if this.canOpen}}
                  <button
                    type='button'
                    class='tag'
                    {{on 'click' (fn this.openCard t.card)}}
                  ><span class='code'>{{t.code}}</span>{{t.label}}</button>
                {{else}}
                  <span class='tag'><span
                      class='code'
                    >{{t.code}}</span>{{t.label}}</span>
                {{/if}}
              {{/each}}
            </div>
          </div>
        {{/if}}
        <div class='blk'>
          <span class='eyebrow'>Checks</span>
          <ul class='checks'>
            {{#each this.checks as |c|}}
              <li class='{{if c.ok "ok" "bad"}}'><span
                  class='ic'
                  aria-hidden='true'
                >{{if c.ok '✓' '⚠'}}</span><span>{{c.label}}</span></li>
            {{/each}}
          </ul>
        </div>
      </aside>
    </div>
    <style scoped>
      .ed-wrap {
        flex: 1;
        display: flex;
        flex-wrap: wrap;
        align-items: stretch;
        min-width: 0;
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .ed {
        flex: 999 1 460px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 18px;
        padding: 24px 28px;
      }
      .rail {
        flex: 1 1 300px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 18px;
        padding: 24px 24px 32px;
        background: var(--fw-sunk, #fafaf8);
        border-left: 1px solid var(--fw-line, #deddd7);
      }
      .who {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 6px 10px;
        font-size: 15px;
      }
      .who b {
        font-weight: 600;
      }
      .sq {
        width: 12px;
        height: 12px;
        border-radius: 3px;
        background: var(--tone);
      }
      .meta {
        color: var(--fw-muted, #5f5d57);
      }
      .by {
        margin-left: auto;
        padding: 3px 10px;
        border-radius: 999px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .field {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .lab {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        gap: 4px 12px;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .note.warn {
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      code {
        font-family: var(--fw-mono, monospace);
      }
      .blanks {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 12px 14px;
        border-radius: 10px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
        font-size: 14px;
      }
      .blanks p {
        margin: 0;
      }
      .blank {
        display: grid;
        grid-template-columns: minmax(120px, auto) minmax(0, 1fr);
        gap: 6px 12px;
        align-items: center;
      }
      .blank label {
        font: 500 12px var(--fw-mono, monospace);
      }
      .xmeta {
        list-style: none;
        margin: 8px 0 0;
        padding: 0;
        display: flex;
        flex-wrap: wrap;
        gap: 2px 14px;
        font: 500 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #76736b);
      }
      .xmeta .over {
        color: var(--fw-ink, #2b2b2e);
        font-weight: 700;
      }
      .preview {
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .eyebrow {
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .posts {
        display: flex;
        flex-direction: column;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        overflow: hidden;
      }
      .post {
        display: flex;
        gap: 12px;
        padding: 14px 16px;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .post:last-child {
        border-bottom: 0;
      }
      .av {
        flex: none;
        width: 40px;
        height: 40px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--tone);
        color: #fff;
        font: 600 14px var(--fw-sans, sans-serif);
      }
      .pbody {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .nm {
        font-size: 13px;
      }
      .nm span {
        color: var(--fw-muted, #5f5d57);
      }
      .ptext {
        white-space: pre-line;
        font-size: 15px;
        overflow-wrap: anywhere;
      }
      mark {
        padding: 0 3px;
        border-radius: 4px;
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
        outline: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      mark.filled {
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
        outline: 1px solid var(--fw-line-strong, #c9c8c1);
      }
      .poll {
        margin: 4px 0 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .poll li {
        padding: 6px 12px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font-size: 14px;
      }
      .pmeta {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .pmeta.over {
        color: var(--fw-ink, #131416);
      }
      .back {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 14px;
        border-radius: 12px;
        border: 1px solid var(--fw-line, #deddd7);
        background: var(--fw-panel, #fff);
        font-size: 13px;
      }
      .row {
        display: flex;
        gap: 8px;
      }
      .acts {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 10px;
      }
      .sign {
        margin-left: auto;
        max-width: 320px;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .blk {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .sigrow {
        display: block;
        line-height: 1.6;
      }
      .rat {
        margin: 0;
        font-size: 14px;
        color: var(--fw-ink-2, #3e3d39);
        white-space: pre-line;
      }
      .quiet {
        margin: 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .ev {
        all: unset;
        box-sizing: border-box;
        display: grid;
        grid-template-columns: 84px minmax(0, 1fr);
        gap: 12px;
        align-items: center;
        padding: 10px 12px;
        border-radius: 10px;
        background: var(--fw-panel, #fff);
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      button.ev {
        cursor: pointer;
      }
      button.ev:hover {
        border-style: solid;
      }
      button.ev:focus-visible,
      button.tag:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .lift {
        display: flex;
        flex-direction: column;
        padding-right: 10px;
        border-right: 1.5px solid var(--fw-ink, #131416);
      }
      .lift b {
        font: 500 22px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.03em;
      }
      .lift span {
        margin-top: 4px;
        font: 9px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .evt {
        display: flex;
        flex-direction: column;
        gap: 3px;
        min-width: 0;
      }
      .evq {
        font-size: 13px;
        line-height: 1.35;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .evw {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .tags {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
      }
      .tag {
        all: unset;
        display: inline-flex;
        align-items: center;
        gap: 6px;
        padding: 2px 10px 2px 3px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel, #fff);
        font-size: 13px;
        font-weight: 600;
      }
      button.tag {
        cursor: pointer;
      }
      .code {
        padding: 1px 6px;
        border-radius: 999px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 600 10px var(--fw-mono, monospace);
      }
      .checks {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
        gap: 6px;
        font-size: 13px;
      }
      .checks li {
        display: flex;
        gap: 8px;
        align-items: baseline;
      }
      .ic {
        width: 16px;
        flex: none;
        font-weight: 700;
      }
      .ok .ic {
        color: var(--fw-ink, #131416);
      }
      .bad .ic {
        color: var(--fw-ink, #131416);
      }
      @container (max-width: 760px) {
        .rail {
          border-left: 0;
          border-top: 1px solid var(--fw-line, #deddd7);
        }
        .ed {
          padding: 18px 16px;
        }
        .rail {
          padding: 18px 16px 24px;
        }
        .sign {
          margin-left: 0;
        }
      }
    </style>
  </template>
}

// ── PostDraft formats ───────────────────────────────────────────────────────

class DraftBase extends Component<typeof PostDraft> {
  @tracked busy = false;
  @tracked error = '';
  get m() {
    return this.args.model;
  }
  get status() {
    return this.m.status ?? 'Drafting';
  }
  get state() {
    return draftState(this.m as unknown as PostDraft);
  }
  get stateLabel() {
    return STATE_LABEL[this.state];
  }
  get approved() {
    return this.state === 'approved';
  }
  get needsYou() {
    return this.state === 'needs' || this.state === 'stale';
  }
  get account(): Account | undefined {
    return this.m.account as Account | undefined;
  }
  get handle() {
    return this.account?.handle ? `@${this.account.handle}` : '@—';
  }
  get name() {
    return this.account?.displayName ?? 'No account';
  }
  get initials() {
    return initials(this.account?.displayName ?? this.account?.handle);
  }
  get toneStyle() {
    return htmlSafe(`--tone: ${accountTone(this.account)}`);
  }
  get signal() {
    return draftSignal(this.m as unknown as PostDraft);
  }
  get parts() {
    return threadParts(this.m.text);
  }
  get first() {
    return this.parts[0] ?? '';
  }
  get more() {
    return Math.max(0, this.parts.length - 1);
  }
  get hasFill() {
    return blanksIn(this.m.text).length > 0;
  }
  get when() {
    return this.m.scheduledFor ? dayTime(this.m.scheduledFor) : 'unscheduled';
  }
  get stateLine() {
    if (this.status === 'Posted') return `posted ${ago(this.m.postedAt)}`;
    if (this.status === 'Dropped') return 'dropped';
    if (this.approved)
      return `approved by ${this.m.approvedBy} · ${ago(this.m.approvedAt)}`;
    if (this.state === 'stale') return 'edited after approval: approve again';
    if (this.state === 'back') return 'sent back to Claude';
    return `drafted by ${this.m.draftedBy ?? 'someone'} · ${ago(this.m.draftedAt)}`;
  }
  run = async (name: string, payload: Record<string, unknown> = {}) => {
    this.busy = true;
    this.error = '';
    try {
      await (operations(this.args.model) as any)[name](payload);
    } catch (err: any) {
      this.error = err?.message ?? String(err);
    } finally {
      this.busy = false;
    }
  };
  approve = (e?: Event) => {
    e?.stopPropagation();
    let text = this.m.text ?? '';
    return this.run('approve', { text, seen: text });
  };
}

class DraftEmbedded extends DraftBase {
  <template>
    <article
      class='x
        {{if this.needsYou "needs-you"}}
        {{if this.approved "is-approved"}}
        is-{{this.state}}'
      style={{this.toneStyle}}
    >
      <header>
        <span class='av' aria-hidden='true'>{{this.initials}}</span>
        <span class='names'><b>{{this.name}}</b><span>{{this.handle}}
            ·
            {{this.when}}</span></span>
        <span class='stchip'>{{this.stateLabel}}</span>
      </header>
      <p class='text'>{{this.first}}</p>
      <span class='sigline'><SignalChip
          @signal={{this.signal}}
          @show='why'
        /></span>
      {{#if this.more}}<span class='more'>+
          {{this.more}}
          more in the thread</span>{{/if}}
      <footer>
        <span class='state'>{{if @model.shape @model.shape 'Single'}}
          ·
          {{this.stateLine}}</span>
        {{#if this.needsYou}}
          <Button
            @size='xs'
            @appearance='accent'
            @tone='primary'
            @busy={{this.busy}}
            @disabled={{this.hasFill}}
            {{on 'click' this.approve}}
          >{{if this.hasFill 'Fill the blank first' 'Approve'}}</Button>
        {{/if}}
      </footer>
      {{#if this.error}}<Callout @tone='danger'>{{this.error}}</Callout>{{/if}}
    </article>
    <style scoped>
      .x {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 14px 16px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        border: 1.5px dashed var(--fw-line-strong, #c9c8c1);
        border-radius: inherit;
      }
      .x.needs-you {
        border: 1.5px solid var(--fw-ink, #131416);
      }
      .x.is-approved {
        border-style: solid;
        border-color: var(--fw-ink, #131416);
      }
      .x.is-dropped {
        opacity: 0.55;
      }
      header {
        display: flex;
        align-items: center;
        gap: 8px;
        min-width: 0;
      }
      .av {
        flex: none;
        width: 28px;
        height: 28px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--tone);
        color: #fff;
        font: 600 10px var(--fw-sans, sans-serif);
      }
      .names {
        flex: 1;
        display: flex;
        flex-direction: column;
        min-width: 0;
      }
      .names b {
        font-size: 13px;
      }
      .names span {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .stchip {
        flex: none;
        padding: 2px 8px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
      }
      .needs-you .stchip {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
      }
      .is-approved .stchip {
        border-color: var(--fw-ink, #131416);
        color: var(--fw-ink, #131416);
      }
      .text {
        margin: 0;
        font-size: 14px;
        line-height: 1.45;
        white-space: pre-line;
        display: -webkit-box;
        -webkit-line-clamp: 6;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .sigline {
        display: block;
        min-width: 0;
        overflow: hidden;
        white-space: nowrap;
        text-overflow: ellipsis;
      }
      .more {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      footer {
        display: flex;
        justify-content: space-between;
        align-items: center;
        gap: 8px;
      }
      .state {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

class DraftFitted extends DraftBase {
  <template>
    <div class='fit {{if this.needsYou "needs-you"}}' style={{this.toneStyle}}>
      <span class='top'><SignalChip @signal={{this.signal}} @size='dot' />
        <b>{{this.handle}}</b>
        ·
        {{this.when}}</span>
      <p class='text'>{{this.first}}</p>
      <span class='st'>{{this.stateLabel}}</span>
    </div>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: grid;
        grid-template-rows: auto minmax(0, 1fr) auto;
        gap: 4px;
        padding: 10px 12px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .top,
      .st {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .sq {
        display: inline-block;
        width: 8px;
        height: 8px;
        margin-right: 5px;
        border-radius: 2px;
        background: var(--tone);
      }
      .top b {
        color: var(--fw-ink, #131416);
        font-weight: 500;
      }
      .st {
        justify-self: start;
        text-transform: uppercase;
        letter-spacing: 0.06em;
      }
      .needs-you .st {
        padding: 0 6px;
        border-radius: 999px;
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
      }
      .text {
        margin: 0;
        font-size: 13px;
        line-height: 1.35;
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 4;
        -webkit-box-orient: vertical;
        align-self: start;
      }
      @container fitted-card (height < 70px) {
        .fit {
          grid-template-rows: auto minmax(0, 1fr);
        }
        .st {
          display: none;
        }
        .text {
          -webkit-line-clamp: 1;
        }
      }
    </style>
  </template>
}

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const appRef = codeRef(import.meta.url, './app', 'FlywheelApp');

class DraftIsolated extends DraftBase {
  // The launch day comes from the app card in this realm, so the window check works here too.
  appData = this.args.context?.getCards(
    this,
    () => ({ filter: { type: appRef }, page: { size: 1 } }) as never,
    () => {
      let r = (this.args.model as any)?.[realmURL]?.href;
      return r ? [r] : [];
    },
    { isLive: true },
  );
  get launch(): Date | null {
    let a = ((this.appData as any)?.instances ?? [])[0];
    return a?.launchAt ? new Date(a.launchAt) : null;
  }
  get closed() {
    return this.state === 'posted' || this.state === 'dropped';
  }
  get facts() {
    let m = this.m;
    return [
      ['When', longWhen(m.scheduledFor)],
      ['Posts as', this.handle],
      [
        'Shape',
        `${m.shape ?? 'Single'}${this.parts.length > 1 ? `, ${this.parts.length} posts` : ''}`,
      ],
      ['Move', m.move ?? '—'],
      ['Media', m.mediaNote ?? '—'],
    ];
  }
  get draft() {
    return this.args.model as unknown as PostDraft;
  }
  openCard = (c: CardDef) => (this.args as any).viewCard?.(c, 'isolated');
  drop = () => this.run('drop', { note: this.m.reviewNotes ?? null });
  <template>
    <article class='page'>
      <div class='top'>
        <span class='eyebrow'>Post draft · {{this.stateLabel}}</span>
        <h1>{{if @model.title @model.title @model.cardTitle}}</h1>
        <dl>
          {{#each this.facts as |f|}}<div><dt>{{get f 0}}</dt><dd>{{get
                  f
                  1
                }}</dd></div>{{/each}}
        </dl>
      </div>
      <div class='editor'>
        <DraftEditor
          @draft={{this.draft}}
          @launch={{this.launch}}
          @open={{this.openCard}}
        />
      </div>
      <div class='foot'>
        {{#if @model.postedUrl}}
          <span>Posted by hand
            {{ago @model.postedAt}}:
            <a
              href={{@model.postedUrl}}
              target='_blank'
              rel='noopener noreferrer'
            >{{@model.postedUrl}}</a></span>
        {{else}}
          <span>Sandbox: Flywheel never posts. After approval, post it yourself,
            then record the link.</span>
        {{/if}}
        {{#unless this.closed}}
          <Button
            @size='s'
            @appearance='plain'
            @busy={{this.busy}}
            {{on 'click' this.drop}}
          >Drop this draft</Button>
        {{/unless}}
      </div>
      {{#if this.error}}<Callout @tone='danger'>{{this.error}}</Callout>{{/if}}
    </article>
    <style scoped>
      .page {
        container-type: inline-size;
        max-width: 1180px;
        margin: 0 auto;
        padding: 28px 28px 36px;
        display: flex;
        flex-direction: column;
        gap: 18px;
        background: var(--fw-paper, #f4f4f1);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .top {
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h1 {
        margin: 0;
        font: 500 26px/1.2 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      dl {
        margin: 0;
        display: flex;
        flex-wrap: wrap;
        gap: 6px 24px;
      }
      dl div {
        display: flex;
        gap: 8px;
        align-items: baseline;
        min-width: 0;
      }
      dt {
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      dd {
        margin: 0;
        font-size: 13px;
      }
      .editor {
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        overflow: hidden;
      }
      .foot {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: center;
        gap: 10px;
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .foot a {
        color: var(--fw-ink, #131416);
        overflow-wrap: anywhere;
      }
      @container (max-width: 620px) {
        .page {
          padding: 16px;
        }
      }
    </style>
  </template>
}

export class PostDraft extends CardDef {
  static displayName = 'Post draft';

  @field title = contains(StringField);
  @field account = linksTo(() => Account);
  /** The copy. A line of exactly `---` splits thread posts. */
  @field text = contains(TextAreaField);
  @field shape = contains(ShapeField);
  @field scheduledFor = contains(DateTimeField);
  @field replyToUrl = contains(UrlField);
  @field quoteOfUrl = contains(UrlField);
  @field mediaNote = contains(StringField);
  /** Claude's one paragraph on why this post, now. */
  @field rationale = contains(TextAreaField);
  @field conversation = linksTo(() => Conversation);
  @field play = linksTo(() => Play);
  @field idea = linksTo(() => Idea);
  @field status = contains(DraftStatusField);
  @field draftedBy = contains(StringField);
  @field draftedAt = contains(DateTimeField);
  @field reviewNotes = contains(TextAreaField);
  // Set only by the approve operation, which a person triggers.
  @field approvedBy = contains(StringField);
  @field approvedAt = contains(DateTimeField);
  @field approvedText = contains(TextAreaField);
  @field postedUrl = contains(UrlField);
  @field postedAt = contains(DateTimeField);
  // How it was made.
  @field series = linksTo(() => Series);
  /** The move this post makes in its series, e.g. "Counter-thesis", "Answer the doubter". */
  @field move = contains(StringField);
  @field format = linksTo(() => Format);
  @field voice = linksTo(() => Voice);
  @field media = linksTo(() => MediaAsset);
  /** The posts that justify it: what Claude saw. */
  @field evidence = linksToMany(() => PostSample);
  @field channels = containsMany(StringField);

  // The status counts too: copy edited away from what was approved and back again has been through
  // `revise`, which reopened review.
  @field isApproved = contains(BooleanField, {
    computeVia: function (this: PostDraft) {
      return (
        ['Approved', 'Posted'].includes(this.status ?? '') &&
        !!this.approvedBy &&
        (this.approvedText ?? '') === (this.text ?? '')
      );
    },
  });
  @field partCount = contains(NumberField, {
    computeVia: function (this: PostDraft) {
      return threadParts(this.text).length;
    },
  });
  @field cardTitle = contains(StringField, {
    computeVia: function (this: PostDraft) {
      if (this.title) return this.title;
      let t = threadParts(this.text)[0] ?? '';
      return t.length > 60 ? `${t.slice(0, 57)}…` : t || 'Post draft';
    },
  });

  /** Agent or person: new copy. Any approval no longer matches, so it goes back to review. */
  @operation static revise = {
    base: 'transform',
    params: { text: StringField, note: StringField },
    transformations: bxl`
      assert([.status != "Posted", .status != "Dropped"] | all; "A posted or dropped draft can't be revised.");
      .text = params("text");
      .reviewNotes = params("note");
      .status = "Needs review";
    `,
  } satisfies OperationDeclaration;

  /**
   * A person's click. Agents never call this. `seen` is the stored copy the person read and `text`
   * the copy they sign. Stored copy that is neither means someone revised it since, so nothing is
   * approved.
   */
  @operation static approve = {
    base: 'transform',
    params: { text: StringField, seen: StringField, at: StringField },
    input: NOW_ISO,
    transformations: bxl`
      assert([.status != "Posted", .status != "Dropped"] | all; "This draft is closed.");
      assert([(.text // "") == params("seen"), (.text // "") == params("text")] | any; "The copy changed since you read it. Read the new version, then approve.");
      assert((params("text") // "") != ""; "There is no copy to approve.");
      assert([params("text") | contains("[[fill")] | all(. == false); "Replace every [[fill: …]] before approving.");
      .text = params("text");
      .approvedBy = actor();
      .approvedAt = params("at");
      .approvedText = params("text");
      .status = "Approved";
    `,
  } satisfies OperationDeclaration;

  @operation static requestChanges = {
    base: 'transform',
    params: { note: StringField },
    transformations: bxl`
      assert([.status != "Posted", .status != "Dropped"] | all; "This draft is closed.");
      .status = "Changes requested";
      .reviewNotes = params("note");
      .approvedBy = null;
      .approvedText = null;
    `,
  } satisfies OperationDeclaration;

  /** An applied idea changes this draft: link it and send the draft back for a revision. */
  @operation static takeIdea = {
    base: 'transform',
    params: { idea: linkTo(Idea), note: StringField },
    // A link write needs the set clause (a program can't hold a card identity), so the
    // closed-draft check lives with the caller: Ramble only sends open drafts.
    set: {
      idea: card(params('idea')),
      status: 'Changes requested',
      reviewNotes: params('note'),
      approvedBy: null,
      approvedText: null,
    },
  } satisfies OperationDeclaration;

  // What the draft is built on, one link to an operation: a link param can't be null, so an
  // optional link can't ride in `proposeDraft`. Each says the same thing when sent twice.
  @operation static linkConversation = {
    base: 'transform',
    params: { conversation: linkTo(Conversation) },
    transformations: bxl`
      assert([.status != "Posted", .status != "Dropped"] | all; "This draft is closed.");
      .conversation = card(params("conversation"));
    `,
  } satisfies OperationDeclaration;

  @operation static linkPlay = {
    base: 'transform',
    params: { play: linkTo(Play) },
    transformations: bxl`
      assert([.status != "Posted", .status != "Dropped"] | all; "This draft is closed.");
      .play = card(params("play"));
    `,
  } satisfies OperationDeclaration;

  @operation static linkIdea = {
    base: 'transform',
    params: { idea: linkTo(Idea) },
    transformations: bxl`
      assert([.status != "Posted", .status != "Dropped"] | all; "This draft is closed.");
      .idea = card(params("idea"));
    `,
  } satisfies OperationDeclaration;

  @operation static linkSeries = {
    base: 'transform',
    params: { series: linkTo(Series) },
    transformations: bxl`
      assert([.status != "Posted", .status != "Dropped"] | all; "This draft is closed.");
      .series = card(params("series"));
    `,
  } satisfies OperationDeclaration;

  @operation static linkFormat = {
    base: 'transform',
    params: { format: linkTo(Format) },
    transformations: bxl`
      assert([.status != "Posted", .status != "Dropped"] | all; "This draft is closed.");
      .format = card(params("format"));
    `,
  } satisfies OperationDeclaration;

  @operation static addEvidence = {
    base: 'transform',
    params: { post: linkTo(PostSample) },
    assert: {
      unique: 'evidence',
      by: params('post'),
      snapshot: true,
      message: 'That post is already evidence for this draft.',
    },
    append: { to: 'evidence', value: card(params('post')) },
  } satisfies OperationDeclaration;

  @operation static schedule = {
    base: 'transform',
    params: { at: StringField },
    transformations: bxl`
      assert([.status != "Posted", .status != "Dropped"] | all; "This draft is closed.");
      .scheduledFor = params("at");
    `,
  } satisfies OperationDeclaration;

  @operation static drop = {
    base: 'transform',
    params: { note: StringField },
    transformations: bxl`
      assert(.status != "Posted"; "A posted draft can't be dropped.");
      .status = "Dropped";
      .reviewNotes = params("note");
    `,
  } satisfies OperationDeclaration;

  /** A person records that they posted it by hand. */
  @operation static markPosted = {
    base: 'transform',
    params: { url: StringField, at: StringField },
    input: NOW_ISO,
    transformations: bxl`
      assert(.status == "Approved"; "Only an approved draft can be marked posted.");
      assert(.approvedText == .text; "The copy changed after approval. Approve it again first.");
      .status = "Posted";
      .postedUrl = params("url");
      .postedAt = params("at");
    `,
  } satisfies OperationDeclaration;

  static embedded = DraftEmbedded;
  static fitted = DraftFitted;
  static isolated = DraftIsolated;
}

export { IdeaEmbedded, DraftEmbedded, DraftIsolated };
