// Editorial Desk and Morning Edition: a blog post goes past an AI review and
// two people (Checkpoints) before it counts as approved; each morning the
// approved posts that haven't gone out yet become a newsletter email.
//
// Checkpoint is the board's "wait for a person" step. When the run reaches
// it, the run holds (⏸) until the named person approves or asks for changes,
// from their own screen or this one. Approving and asking for changes are
// card operations (approve / requestChanges), so a realm policy can let the
// named person decide without giving them write access to the workspace:
//   { operation: 'approve', where: '.person == actor()' }
// (see policies/editorial.json). A policy only adds access, so anyone who can
// already edit the workspace can decide too; the card says when that happened.
//
// A Checkpoint can also be a plain yes/no question (mode "yesno"), for things
// like consent: the buttons say Yes / No, and a No doesn't stop the run. It
// goes down the line as `answer` = "no" so later cards can act on it.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  linksToMany,
  getFields,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import LLMModelField from '@cardstack/base/llm-model';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import enumField from '@cardstack/base/enum';
import DateTimeField from '@cardstack/base/datetime';
import {
  operation,
  operations,
  params,
  actor,
  bxl,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import StampIcon from '@cardstack/boxel-icons/stamp';
import ReviewIcon from '@cardstack/boxel-icons/message-square-text';
import MailIcon from '@cardstack/boxel-icons/mail';
import InboxIcon from '@cardstack/boxel-icons/inbox';
import NewspaperIcon from '@cardstack/boxel-icons/newspaper';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import { SearchCardsByTypeAndTitleCommand } from '@cardstack/boxel-host/commands/search-cards';
import { ask, modelLabel } from './design-review';

type Env = {
  commandContext: any;
  store: any;
  round?: number;
  rounds?: number;
  say?: (t: string) => void;
};

const DEFAULT_MODEL = 'anthropic/claude-haiku-5.5';

// the words of a card worth reviewing: title, summary and body, whatever the type
export function textOf(card: any): { title: string; body: string } {
  if (!card) return { title: '', body: '' };
  const title = String(
    card.headline ?? card.cardTitle ?? card.title ?? '',
  ).trim();
  const raw =
    card.body ?? card.content ?? card.text ?? card.cardInfo?.summary ?? '';
  const body = String(
    typeof raw === 'object' && raw ? (raw.content ?? '') : raw,
  ).trim();
  return { title, body };
}
// what a card holds, as text, to tell when it changes: each stored field's
// value (a link by what it points at, a rich text by its words), one level deep
function contentOf(card: any): string {
  if (!card || typeof card !== 'object') return '';
  let fields: Record<string, unknown> = {};
  try {
    fields = getFields(card.constructor) as Record<string, unknown>;
  } catch {
    return '';
  }
  const one = (v: any): string => {
    if (v === null || v === undefined) return '';
    if (typeof v !== 'object') return String(v);
    if (v instanceof Date) return v.toISOString();
    if (Array.isArray(v)) return v.map(one).join('\u0002');
    if (typeof v.id === 'string') return v.id;
    if (typeof v.content === 'string') return v.content;
    try {
      return JSON.stringify(v);
    } catch {
      return '';
    }
  };
  return Object.keys(fields)
    .sort()
    .map((k) => {
      try {
        return `${k}=${one(card[k])}`;
      } catch {
        return `${k}=`;
      }
    })
    .join('\u0003');
}
// a short, stable fingerprint: has what's being asked about changed?
function fingerprint(...parts: string[]) {
  let h = 5381;
  for (const ch of parts.join('\u0001'))
    h = ((h << 5) + h + ch.charCodeAt(0)) | 0;
  return (h >>> 0).toString(36);
}
function jsonIn(text: string) {
  try {
    return JSON.parse(text.slice(text.indexOf('{'), text.lastIndexOf('}') + 1));
  } catch {
    throw new Error('the AI’s answer wasn’t readable');
  }
}
export const CHECKPOINT_MODES = ['', 'yesno', 'choose', 'answer'];
// '' = not asked yet
export const CHECKPOINT_DECISIONS = [
  '',
  'waiting',
  'approved',
  'changes',
  'no',
  'chose',
  'answered',
];
// the realm's clock as an ISO time (NOW() alone is a spreadsheet number)
const STAMP = bxl`. + { at: TEXT(NOW(); "yyyy-mm-dd") + "T" + TEXT(NOW(); "hh:mm:ss") + "Z" }`;
// "2026-12-29 14:05 UTC"
export function utcStamp(d: Date | string | null | undefined): string {
  if (!d) return '';
  const t = new Date(d as any);
  return Number.isNaN(t.getTime())
    ? String(d)
    : `${t.toISOString().slice(0, 16).replace('T', ' ')} UTC`;
}
const shortId = (person: string | undefined) =>
  String(person ?? '').replace(/:.*$/, '') || 'someone';
const realmOf = (card: any) => String(card?.[realmURL]?.href ?? '');

// ---- Checkpoint -------------------------------------------------------------------

class CheckpointView extends Component<typeof Checkpoint> {
  @tracked comment = '';
  @tracked busy = false;
  @tracked error = '';

  get m() {
    return this.args.model as Checkpoint;
  }
  get state() {
    return this.m.decision || 'idle';
  }
  get yesNo() {
    return this.m.mode === 'yesno';
  }
  get choosing() {
    return this.m.mode === 'choose';
  }
  get answering() {
    return this.m.mode === 'answer';
  }
  get options() {
    return this.m.optionList;
  }
  get cantSend() {
    return this.busy || !this.comment.trim();
  }
  get yesLabel() {
    if (this.answering) return this.m.yesLabel || 'Send answer';
    return this.m.yesLabel || (this.yesNo ? 'Yes' : 'Approve');
  }
  get noLabel() {
    return this.m.noLabel || (this.yesNo ? 'No' : 'Ask for changes');
  }
  get stateLabel() {
    if (this.yesNo && this.state === 'approved') return this.yesLabel;
    if (this.state === 'chose') return this.m.choice || 'Chosen';
    if (this.state === 'answered') return 'Answered';
    return (
      (
        {
          waiting: 'Waiting',
          approved: 'Approved',
          changes: 'Changes asked',
          no: this.noLabel,
          idle: 'Not asked yet',
        } as Record<string, string>
      )[this.state] ?? this.state
    );
  }
  get mark() {
    return ['approved', 'chose', 'answered'].includes(this.state)
      ? '✓'
      : this.state === 'no'
        ? '✗'
        : '✋';
  }
  get personShort() {
    return shortId(this.m.person);
  }
  // only `false` is the realm saying no; no answer yet still shows the buttons
  get refused() {
    const can = (this.args.context as any)?.canInvoke;
    return typeof can === 'function' && can('approve', this.m) === false;
  }
  get onBehalf() {
    const by = this.m.decidedBy;
    return Boolean(by && this.m.person && by !== this.m.person);
  }
  get aboutTitle() {
    return textOf(this.m.about).title;
  }
  setComment = (e: Event) => {
    this.comment = (e.target as HTMLTextAreaElement).value;
  };
  // the board saves a card when focus leaves it; a decision is written by the
  // operation instead, so keep the board's save out of it
  keep = (e: Event) => e.stopPropagation();
  pick = (option: string) => this.decide('choose', option);
  send = () => this.decide('reply');
  decide = async (
    choice: 'approve' | 'requestChanges' | 'answerNo' | 'choose' | 'reply',
    option?: string,
  ) => {
    if (this.busy) return;
    if (!this.m.id) {
      this.error = 'Save this checkpoint first.';
      return;
    }
    this.busy = true;
    this.error = '';
    try {
      const ops: any = operations(this.m as any);
      const comment = this.comment.trim();
      await ops[choice](
        choice === 'choose' ? { choice: option, comment } : { comment },
      );
      this.comment = '';
      await this.m.cascadeRefresh();
    } catch (e: any) {
      const msg = String(e?.message ?? e);
      this.error = /not.?permitted|403|forbidden/i.test(msg)
        ? `Only ${this.personShort} can decide here.`
        : msg;
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='cp state-{{this.state}}' {{on 'focusout' this.keep}}>
      <header>
        <span class='kicker'>Checkpoint{{#if @model.role}}
            ·
            {{@model.role}}{{/if}}</span>
        <span class='pill'>{{this.stateLabel}}</span>
      </header>
      <p class='ask'>
        <strong>{{if @model.person this.personShort 'Nobody named'}}</strong>
        {{if @model.question @model.question 'decides whether this goes on.'}}
      </p>
      {{#if this.aboutTitle}}
        <p class='about'>“{{this.aboutTitle}}”</p>
      {{/if}}
      {{#if @model.notes}}
        <p class='notes'>{{@model.notes}}</p>
      {{/if}}

      {{#if (eq this.state 'waiting')}}
        {{#if this.refused}}
          <p class='who'>Only {{this.personShort}} can decide here.</p>
        {{else}}
          <textarea
            class='comment {{if this.answering "answer"}}'
            placeholder={{if this.answering 'Your answer' 'A note (optional)'}}
            aria-label={{if
              this.answering
              'Your answer'
              'A note with your decision (optional)'
            }}
            value={{this.comment}}
            {{on 'input' this.setComment}}
          ></textarea>
          {{#if this.choosing}}
            <div class='btns options'>
              {{#each this.options as |o|}}
                <button
                  type='button'
                  class='option'
                  disabled={{this.busy}}
                  data-checkpoint-option={{o}}
                  {{on 'click' (fn this.pick o)}}
                >{{o}}</button>
              {{/each}}
            </div>
          {{else if this.answering}}
            <div class='btns'>
              <button
                type='button'
                class='yes'
                disabled={{this.cantSend}}
                data-checkpoint-send
                {{on 'click' this.send}}
              >{{this.yesLabel}}</button>
            </div>
          {{else}}
            <div class='btns'>
              <button
                type='button'
                class='yes'
                disabled={{this.busy}}
                data-checkpoint-approve
                {{on 'click' (fn this.decide 'approve')}}
              >{{this.yesLabel}}</button>
              <button
                type='button'
                class='no'
                disabled={{this.busy}}
                data-checkpoint-changes
                {{on
                  'click'
                  (fn this.decide (if this.yesNo 'answerNo' 'requestChanges'))
                }}
              >{{this.noLabel}}</button>
            </div>
          {{/if}}
        {{/if}}
      {{else if @model.decidedBy}}
        <p class='who'>
          {{this.mark}}
          {{shortId @model.decidedBy}}
          {{#if @model.decidedAt}}· {{utcStamp @model.decidedAt}}{{/if}}
        </p>
        {{#if (eq this.state 'chose')}}
          <p class='picked'>{{@model.choice}}</p>
        {{/if}}
        {{#if @model.comment}}<p class='said'>“{{@model.comment}}”</p>{{/if}}
        {{#if this.onBehalf}}
          <p class='behalf'>Decided by a workspace editor, not by
            {{this.personShort}}.</p>
        {{/if}}
      {{else}}
        <p class='who dim'>The run stops here until
          {{this.personShort}}
          decides.</p>
      {{/if}}
      {{#if this.error}}<p class='err'>{{this.error}}</p>{{/if}}
    </article>
    <style scoped>
      .cp {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding: 12px 14px;
        background: #fffaf0;
        color: #2a2416;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        border-top: 4px solid #c9a03a;
        overflow: auto;
      }
      .cp.state-approved {
        border-top-color: #2e9d62;
      }
      .cp.state-changes {
        border-top-color: #d0623a;
      }
      .cp.state-chose,
      .cp.state-answered {
        border-top-color: #2e9d62;
      }
      .cp.state-no {
        border-top-color: #8a8f98;
      }
      header {
        display: flex;
        justify-content: space-between;
        align-items: center;
        gap: 8px;
      }
      .kicker {
        font-size: 11px;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: #8a7440;
      }
      .pill {
        font-size: 11px;
        font-weight: 700;
        padding: 2px 8px;
        border-radius: 999px;
        background: #f3e3b5;
        color: #6b5413;
        white-space: nowrap;
      }
      .state-approved .pill {
        background: #d5f0df;
        color: #1d6b42;
      }
      .state-chose .pill,
      .state-answered .pill {
        background: #d5f0df;
        color: #1d6b42;
      }
      .state-changes .pill {
        background: #f8dccf;
        color: #8c3415;
      }
      .state-no .pill {
        background: #e6e7ea;
        color: #474b52;
      }
      p {
        margin: 0;
      }
      .ask {
        font-size: 14px;
        line-height: 1.35;
      }
      .about {
        font-size: 13px;
        font-weight: 600;
        color: #4a3f22;
      }
      .notes {
        font-size: 12px;
        line-height: 1.4;
        color: #5d5338;
        white-space: pre-wrap;
        max-height: 7.2em;
        overflow: auto;
        background: #f6eedb;
        border-radius: 6px;
        padding: 6px 8px;
      }
      .comment {
        width: 100%;
        box-sizing: border-box;
        min-height: 44px;
        resize: vertical;
        font: inherit;
        font-size: 13px;
        padding: 6px 8px;
        border: 1px solid #d9c99c;
        border-radius: 6px;
        background: #fff;
      }
      .btns {
        display: flex;
        gap: 8px;
      }
      button {
        flex: 1;
        font: inherit;
        font-size: 13px;
        font-weight: 700;
        padding: 7px 10px;
        border-radius: 6px;
        border: 0;
        cursor: pointer;
      }
      button:disabled {
        opacity: 0.6;
        cursor: progress;
      }
      .yes {
        background: #2e9d62;
        color: #fff;
      }
      .no {
        background: #fff;
        color: #8c3415;
        box-shadow: inset 0 0 0 1px #d0623a;
      }
      .options {
        flex-wrap: wrap;
      }
      .option {
        flex: 1 1 auto;
        background: #fff;
        color: #2a2416;
        box-shadow: inset 0 0 0 1px #c9a03a;
      }
      .option:hover:not(:disabled) {
        background: #f3e3b5;
      }
      .comment.answer {
        min-height: 72px;
      }
      .picked {
        font-size: 14px;
        font-weight: 700;
        color: #1d6b42;
      }
      .who {
        font-size: 13px;
        font-weight: 600;
      }
      .dim {
        font-weight: 400;
        color: #7a6d4a;
      }
      .said {
        font-size: 13px;
        font-style: italic;
        color: #4a3f22;
      }
      .behalf {
        font-size: 11px;
        color: #8a7440;
      }
      .err {
        font-size: 12px;
        color: #b3261e;
      }
    </style>
  </template>
}

export class Checkpoint extends CardDef {
  static displayName = 'Checkpoint';
  static icon = StampIcon;
  // who decides and what they decided are set by the person (through the
  // operations), never by a wire
  static cascadeHide = [
    'person',
    'approves',
    'decision',
    'askedFor',
    'decidedBy',
    'decidedAt',
    'mode',
    'yesLabel',
    'noLabel',
    'choice',
  ];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = [
    'person',
    'role',
    'question',
    'about',
    'notes',
    'approves',
    'mode',
    'options',
    'yesLabel',
    'noLabel',
  ];
  static cascadeLabels = {
    options: 'the choices (one per line)',
    about: 'what they decide on',
    notes: 'read this first',
    comment: 'their note',
    answer: 'their answer',
  };

  // who decides, by their Boxel id (@name:boxel.ai)
  @field person = contains(StringField);
  // what they are here as: Reviewer, Approver…
  @field role = contains(StringField);
  // what they're asked, after their name: "approves this for the blog."
  @field question = contains(StringField);
  // the card they decide about
  @field about = linksTo(CardDef);
  // anything they should read first (an AI review, an earlier comment)
  @field notes = contains(TextAreaField);
  // a yes here makes the post count as approved (the newsletter looks for these)
  @field approves = contains(BooleanField);
  // '' = approve or ask for changes (changes stop the run);
  // 'yesno' = a plain question: No goes down the line instead of stopping it;
  // 'choose' = pick one of `options` (a button each), and the pick goes down the line;
  // 'answer' = they type an answer, and the words go down the line
  @field mode = contains(enumField(StringField, { options: CHECKPOINT_MODES }));
  // for 'choose': the choices, one per line
  @field options = contains(TextAreaField);
  // for 'choose': the one they picked
  @field choice = contains(StringField);
  // button words, when Yes / No (or Approve / Ask for changes) don't fit
  @field yesLabel = contains(StringField);
  @field noLabel = contains(StringField);
  @field decision = contains(
    enumField(StringField, { options: CHECKPOINT_DECISIONS }),
  );
  @field comment = contains(TextAreaField);
  // written by the realm when someone decides: who, and when (UTC)
  @field decidedBy = contains(StringField);
  @field decidedAt = contains(DateTimeField);
  // what was asked about last time: when it changes, they're asked again
  @field askedFor = contains(StringField);
  @field approved = contains(BooleanField, {
    computeVia: function (this: Checkpoint) {
      return this.decision === 'approved';
    },
  });
  // once they've answered: "yes" / "no", the choice they picked, or the
  // words they typed; '' before
  @field answer = contains(StringField, {
    computeVia: function (this: Checkpoint) {
      switch (this.decision) {
        case 'approved':
          return 'yes';
        case 'no':
        case 'changes':
          return 'no';
        case 'chose':
          return this.choice ?? '';
        case 'answered':
          return this.comment ?? '';
        default:
          return '';
      }
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Checkpoint) {
      return this.role ? `${this.role} checkpoint` : 'Checkpoint';
    },
  });

  // stamped by the realm, so nobody can sign as someone else or backdate it
  @operation static approve = {
    base: 'transform',
    label: 'Approve at this checkpoint',
    params: { comment: StringField, at: StringField },
    input: STAMP,
    set: {
      decision: 'approved',
      comment: params('comment'),
      decidedBy: actor(),
      decidedAt: params('at'),
    },
  } satisfies OperationDeclaration;

  @operation static requestChanges = {
    base: 'transform',
    label: 'Ask for changes at this checkpoint',
    params: { comment: StringField, at: StringField },
    input: STAMP,
    set: {
      decision: 'changes',
      comment: params('comment'),
      decidedBy: actor(),
      decidedAt: params('at'),
    },
  } satisfies OperationDeclaration;

  // a No to a yes/no question: recorded, and the run goes on
  @operation static answerNo = {
    base: 'transform',
    label: 'Answer no at this checkpoint',
    params: { comment: StringField, at: StringField },
    input: STAMP,
    set: {
      decision: 'no',
      comment: params('comment'),
      decidedBy: actor(),
      decidedAt: params('at'),
    },
  } satisfies OperationDeclaration;

  // a pick from the options: the choice, plus an optional note
  @operation static choose = {
    base: 'transform',
    label: 'Pick an option at this checkpoint',
    params: { choice: StringField, comment: StringField, at: StringField },
    input: STAMP,
    set: {
      decision: 'chose',
      choice: params('choice'),
      comment: params('comment'),
      decidedBy: actor(),
      decidedAt: params('at'),
    },
  } satisfies OperationDeclaration;

  // a typed answer (kept in comment)
  @operation static reply = {
    base: 'transform',
    label: 'Answer at this checkpoint',
    params: { comment: StringField, at: StringField },
    input: STAMP,
    set: {
      decision: 'answered',
      comment: params('comment'),
      decidedBy: actor(),
      decidedAt: params('at'),
    },
  } satisfies OperationDeclaration;

  get optionList(): string[] {
    return String(this.options ?? '')
      .split('\n')
      .map((o) => o.trim())
      .filter(Boolean);
  }

  // what's being asked, and of whom: a change to any of it (the work and
  // everything it holds, the question, the person, how they decide) asks again
  get asking() {
    const t = textOf(this.about);
    // new choices to pick from count as a new question too
    const parts = [
      (this.about as any)?.id ?? '',
      t.title,
      t.body,
      contentOf(this.about),
      this.notes ?? '',
      this.question ?? '',
      this.person ?? '',
      this.role ?? '',
      this.mode ?? '',
      this.approves ? 'approves' : '',
    ];
    if (this.mode === 'choose') parts.push(this.optionList.join('\n'));
    return fingerprint(...parts);
  }

  // the run reaches the checkpoint and asks its person
  async cascadeRun(env: Env) {
    const now = this.asking;
    // an approval stands for the version it approved; anything else
    // (changes asked, or a new version) is asked again
    if (this.askedFor === now && this.decision === 'approved') {
      env.say?.(
        this.mode === 'yesno'
          ? `${shortId(this.decidedBy)} already said yes to this.`
          : `${shortId(this.decidedBy)} already approved this version.`,
      );
      return;
    }
    // a No to a yes/no question stands too, until what's asked about changes
    if (this.askedFor === now && this.decision === 'no') {
      env.say?.(`${shortId(this.decidedBy)} already said no to this.`);
      return;
    }
    // so do a pick and a typed answer
    if (
      this.askedFor === now &&
      (this.decision === 'chose' || this.decision === 'answered')
    ) {
      env.say?.(
        `${shortId(this.decidedBy)} already answered: “${this.answer}”.`,
      );
      return;
    }
    if (this.mode === 'choose' && !this.optionList.length)
      throw new Error(
        'this checkpoint asks them to choose, but has no options (one per line)',
      );
    this.decision = 'waiting';
    this.comment = '';
    this.choice = '';
    this.decidedBy = '';
    this.decidedAt = undefined as unknown as Date;
    this.askedFor = now;
  }
  // the board holds the run while this says something
  cascadeWaiting() {
    return this.decision === 'waiting'
      ? `Waiting for ${shortId(this.person)}${this.role ? ` (${this.role.toLowerCase()})` : ''} to ${this.mode === 'answer' ? 'answer' : this.mode === 'choose' ? 'choose' : 'decide'}`
      : '';
  }
  // ...and stops it here when they asked for changes
  cascadeHalt() {
    return this.decision === 'changes'
      ? `${shortId(this.decidedBy)} asked for changes${this.comment ? `: “${this.comment}”` : ''}`
      : '';
  }
  cascadeSummary() {
    if (this.decision === 'no') return `no from ${shortId(this.decidedBy)}`;
    if (this.decision === 'chose')
      return `${shortId(this.decidedBy)} chose “${this.choice}”`;
    if (this.decision === 'answered')
      return `answered by ${shortId(this.decidedBy)}`;
    if (this.decision !== 'approved') return '';
    return this.mode === 'yesno'
      ? `yes from ${shortId(this.decidedBy)}`
      : `approved by ${shortId(this.decidedBy)}`;
  }
  // a decision made on another screen: read it from the realm
  async cascadeRefresh() {
    if (!this.id) return;
    try {
      const res = await fetch(this.id, {
        headers: { Accept: 'application/vnd.card+json' },
      });
      if (!res.ok) return;
      const a = (await res.json())?.data?.attributes ?? {};
      // a reply counts only for the question this run asked: one given after
      // the checkpoint was asked something else (on another screen) isn't
      // this run's to act on
      if ((a.askedFor ?? '') !== (this.askedFor ?? '')) return;
      for (const k of ['decision', 'comment', 'choice', 'decidedBy'] as const) {
        const v = a[k] ?? '';
        if ((this[k] ?? '') !== v) (this as any)[k] = v;
      }
      const at = a.decidedAt ? new Date(a.decidedAt) : undefined;
      if (this.decidedAt?.getTime?.() !== at?.getTime())
        this.decidedAt = at as unknown as Date;
    } catch {
      // try again on the next look
    }
  }

  static isolated = CheckpointView;
  static embedded = CheckpointView;
  static fitted = CheckpointView;
}

// ---- AI Review --------------------------------------------------------------------

class ReviewView extends Component<typeof AiReview> {
  get model() {
    return modelLabel(this.args.model.aiModel || DEFAULT_MODEL);
  }
  <template>
    <article class='rv'>
      <header>
        <span class='kicker'>AI review · {{this.model}}</span>
        {{#if @model.verdict}}
          <span class='pill {{if @model.ready "ok"}}'>{{@model.verdict}}</span>
        {{/if}}
      </header>
      {{#if @model.notes}}
        <p class='notes'>{{@model.notes}}</p>
      {{else}}
        <p class='dim'>Reads the draft against the house guidelines and writes
          notes for the reviewer.</p>
      {{/if}}
    </article>
    <style scoped>
      .rv {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px 14px;
        background: #14171d;
        color: #e6e8ec;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        overflow: auto;
      }
      header {
        display: flex;
        justify-content: space-between;
        gap: 8px;
        align-items: center;
      }
      .kicker {
        font-size: 11px;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: #9aa3b2;
      }
      .pill {
        font-size: 11px;
        font-weight: 700;
        padding: 2px 8px;
        border-radius: 999px;
        background: #4a2f1f;
        color: #ffb98a;
        white-space: nowrap;
      }
      .pill.ok {
        background: #1d3b2b;
        color: #8ce0ae;
      }
      p {
        margin: 0;
        font-size: 13px;
        line-height: 1.45;
        white-space: pre-wrap;
      }
      .dim {
        color: #9aa3b2;
      }
    </style>
  </template>
}

export class AiReview extends CardDef {
  static displayName = 'AI Review';
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['headline', 'draft', 'guidelines', 'aiModel'];
  static icon = ReviewIcon;
  static cascadeHide = ['reviewedFor'];
  static cascadeLabels = { notes: 'review notes', ready: 'ready?' };

  @field headline = contains(StringField);
  @field draft = contains(TextAreaField);
  // the house rules the draft is read against
  @field guidelines = contains(TextAreaField);
  @field aiModel = contains(LLMModelField);
  // ready | needs work
  @field verdict = contains(StringField);
  @field score = contains(NumberField);
  @field notes = contains(TextAreaField);
  @field reviewedFor = contains(StringField);
  @field ready = contains(BooleanField, {
    computeVia: function (this: AiReview) {
      return this.verdict === 'ready';
    },
  });
  @field cardTitle = contains(StringField, {
    computeVia: function () {
      return 'AI Review';
    },
  });

  cascadeSummary() {
    return this.verdict
      ? `${this.verdict}${this.score ? ` · ${this.score}/10` : ''}`
      : '';
  }

  async cascadeRun(env: Env) {
    const draft = String(this.draft ?? '').trim();
    if (!draft)
      throw new Error(
        'there’s no draft to review: wire the post’s body into “draft”',
      );
    // the same draft keeps the same review, so the reviewer isn't asked again
    const key = fingerprint(
      this.headline ?? '',
      draft,
      this.guidelines ?? '',
      this.aiModel ?? '',
    );
    if (key === this.reviewedFor && this.notes) {
      env.say?.(
        'The draft hasn’t changed since the last review, so the review stands.',
      );
      return;
    }
    const model = this.aiModel || DEFAULT_MODEL;
    const reply = await ask(
      env,
      model,
      'You are a careful blog editor. Review the draft against the guidelines. Answer as JSON: {"verdict":"ready"|"needs work","score":1-10,"notes":"3 to 5 short bullet lines starting with • : what works, what to fix, any factual or tone risk"}. Plain words, no markdown headings.',
      [
        {
          type: 'text',
          text: `Guidelines:\n${this.guidelines || 'Clear, friendly, accurate; one idea per paragraph; no hype.'}\n\nHeadline: ${this.headline ?? ''}\n\nDraft:\n${draft.slice(0, 12000)}`,
        },
      ],
      { json: true, maxTokens: 1200 },
    );
    const r = jsonIn(reply);
    this.verdict = r.verdict === 'ready' ? 'ready' : 'needs work';
    this.score = (Math.max(1, Math.min(10, Math.round(Number(r.score) || 0))) ||
      null) as number;
    this.notes = String(r.notes ?? '').trim();
    this.reviewedFor = key;
  }

  static isolated = ReviewView;
  static embedded = ReviewView;
  static fitted = ReviewView;
}

// ---- Email ------------------------------------------------------------------------

export function fillIn(
  template: string | undefined,
  values: Record<string, string | undefined>,
) {
  return (template ?? '').replace(
    /\{([abcd])\}/g,
    (_m, k: string) => values[k] ?? '',
  );
}

class EmailView extends Component<typeof Email> {
  get mailto() {
    const m = this.args.model;
    return `mailto:${encodeURIComponent(m.to ?? '')}?subject=${encodeURIComponent(m.sentSubject ?? '')}&body=${encodeURIComponent(m.sentMessage ?? '')}`;
  }
  <template>
    <article class='mail'>
      <dl>
        <div><dt>From</dt><dd>{{if
              @model.from
              @model.from
              'Card Cascade'
            }}</dd></div>
        <div><dt>To</dt><dd>{{if @model.to @model.to '—'}}</dd></div>
        <div class='subj'><dt>Subject</dt><dd>{{if
              @model.sentSubject
              @model.sentSubject
              '—'
            }}</dd></div>
      </dl>
      <p class='body'>{{if
          @model.sentMessage
          @model.sentMessage
          'The email fills in as values arrive.'
        }}</p>
      <footer>
        <span>Not sent: this is the email, ready to go.</span>
        {{#if @model.to}}<a href={{this.mailto}}>Open in mail app</a>{{/if}}
      </footer>
    </article>
    <style scoped>
      .mail {
        height: 100%;
        box-sizing: border-box;
        display: grid;
        grid-template-rows: auto minmax(0, 1fr) auto;
        background: #fff;
        color: #1f2329;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        border-top: 4px solid #3b6fe0;
      }
      dl {
        margin: 0;
        padding: 10px 14px 8px;
        border-bottom: 1px solid #e3e6eb;
        display: grid;
        gap: 2px;
      }
      dl div {
        display: flex;
        gap: 8px;
        font-size: 12px;
        min-width: 0;
      }
      dt {
        width: 52px;
        flex: none;
        color: #7b8290;
      }
      dd {
        margin: 0;
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .subj dd {
        font-weight: 700;
        font-size: 13px;
      }
      .body {
        margin: 0;
        padding: 10px 14px;
        font-size: 13px;
        line-height: 1.5;
        white-space: pre-wrap;
        overflow: auto;
      }
      footer {
        display: flex;
        justify-content: space-between;
        gap: 8px;
        padding: 6px 14px;
        font-size: 11px;
        color: #7b8290;
        background: #f6f7f9;
      }
      a {
        color: #3b6fe0;
        font-weight: 600;
      }
    </style>
  </template>
}

export class Email extends CardDef {
  static displayName = 'Email';
  static icon = MailIcon;
  static cascadeLabels = {
    a: 'fill-in {a}',
    b: 'fill-in {b}',
    c: 'fill-in {c}',
    d: 'fill-in {d}',
    sentSubject: 'subject as sent',
    sentMessage: 'message as sent',
  };

  @field from = contains(StringField);
  @field to = contains(StringField);
  // wire them in, or type them; {a} {b} {c} {d} are replaced by the fill-ins
  @field subject = contains(StringField);
  @field message = contains(TextAreaField);
  @field a = contains(TextAreaField);
  @field b = contains(TextAreaField);
  @field c = contains(TextAreaField);
  @field d = contains(TextAreaField);
  // the email as it would go out
  @field sentSubject = contains(StringField, {
    computeVia: function (this: Email) {
      return fillIn(this.subject, this as any);
    },
  });
  @field sentMessage = contains(TextAreaField, {
    computeVia: function (this: Email) {
      return fillIn(this.message, this as any);
    },
  });
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Email) {
      return this.sentSubject || 'Email';
    },
  });

  static isolated = EmailView;
  static embedded = EmailView;
  static fitted = EmailView;
}

// ---- Approved Posts ---------------------------------------------------------------

class ApprovedView extends Component<typeof ApprovedPosts> {
  @tracked busy = false;
  get posts() {
    return (this.args.model.posts ?? []).filter(Boolean);
  }
  get canUndo() {
    return (this.args.model.lastBatch ?? []).some(Boolean);
  }
  titleOf = (card: any) => textOf(card).title || 'Untitled';
  // the last batch goes back in, so the next run includes it again
  includeAgain = async () => {
    const m = this.args.model as ApprovedPosts;
    const back = new Set(
      (m.lastBatch ?? []).filter(Boolean).map((c: any) => c.id),
    );
    m.sentPosts = (m.sentPosts ?? []).filter((c: any) => c && !back.has(c.id));
    m.lastBatch = [];
    m.report = `${back.size} post${back.size === 1 ? '' : 's'} will go out again on the next run.`;
    const ctx = (this.args.context as any)?.commandContext;
    if (!ctx) return;
    this.busy = true;
    try {
      await new SaveCardCommand(ctx).execute({
        card: m,
        realm: realmOf(m),
      } as any);
    } finally {
      this.busy = false;
    }
  };
  <template>
    <article class='ap'>
      <header>
        <span class='kicker'>Approved posts · new since the last edition</span>
        <span class='count'>{{this.posts.length}}</span>
      </header>
      {{#if this.posts.length}}
        <ul>
          {{#each this.posts as |p|}}<li>{{this.titleOf p}}</li>{{/each}}
        </ul>
      {{/if}}
      {{#if @model.report}}<p class='report'>{{@model.report}}</p>{{/if}}
      {{#if this.canUndo}}
        <button
          type='button'
          disabled={{this.busy}}
          {{on 'click' this.includeAgain}}
        >Include these again next time</button>
      {{/if}}
    </article>
    <style scoped>
      .ap {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px 14px;
        background: #f2f6f3;
        color: #1d2a22;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        overflow: auto;
      }
      header {
        display: flex;
        justify-content: space-between;
        gap: 8px;
      }
      .kicker {
        font-size: 11px;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: #5d7766;
      }
      .count {
        font-weight: 800;
        font-size: 18px;
        font-variant-numeric: tabular-nums;
      }
      ul {
        margin: 0;
        padding-left: 18px;
        font-size: 13px;
        line-height: 1.5;
      }
      .report {
        margin: 0;
        font-size: 12px;
        color: #4b6354;
      }
      button {
        align-self: flex-start;
        font: inherit;
        font-size: 12px;
        padding: 4px 10px;
        border-radius: 6px;
        border: 1px solid #9fbcaa;
        background: #fff;
        cursor: pointer;
      }
    </style>
  </template>
}

export class ApprovedPosts extends CardDef {
  static displayName = 'Approved Posts';
  static icon = InboxIcon;
  static cascadeHide = ['sentPosts', 'lastBatch'];
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs: string[] = [];
  static cascadeLabels = {
    posts: 'approved posts',
    digest: 'posts to include',
    count: 'how many',
    report: 'summary',
  };

  // found this run: posts approved at a Checkpoint and not sent before
  @field posts = linksToMany(CardDef);
  // one block per post, for the newsletter writer
  @field digest = contains(TextAreaField);
  @field count = contains(NumberField);
  @field report = contains(StringField);
  // posts already in an edition
  @field sentPosts = linksToMany(CardDef);
  // the ones the last run added (Include again puts them back)
  @field lastBatch = linksToMany(CardDef);
  @field cardTitle = contains(StringField, {
    computeVia: function () {
      return 'Approved Posts';
    },
  });

  cascadeSummary() {
    return this.report ?? '';
  }

  async cascadeRun(env: Env) {
    if (!env.commandContext)
      throw new Error('this view can’t search; run it from its workspace');
    // @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
    const here = import.meta.url;
    const type = {
      module: new URL('./editorial', here).href,
      name: 'Checkpoint',
    };
    const result: any = await new SearchCardsByTypeAndTitleCommand(
      env.commandContext,
    ).execute({ type } as any);
    const found = ((result?.instances ?? []) as any[]).filter(
      (c) => c?.approves && c?.decision === 'approved' && c?.about?.id,
    );
    const sent = new Set(
      (this.sentPosts ?? []).filter(Boolean).map((c: any) => c.id),
    );
    const fresh = new Map<string, { post: any; by: string; at: string }>();
    for (const c of found) {
      const id = String(c.about.id);
      if (sent.has(id) || fresh.has(id)) continue;
      fresh.set(id, {
        post: c.about,
        by: shortId(c.decidedBy),
        at: utcStamp(c.decidedAt),
      });
    }
    const list = [...fresh.values()];
    this.posts = list.map((x) => x.post);
    this.count = list.length;
    this.digest = list
      .map(({ post }) => {
        const t = textOf(post);
        return `## ${t.title || 'Untitled'}\n${t.body.slice(0, 1500)}\nLink: ${post.id}`;
      })
      .join('\n\n');
    this.lastBatch = list.map((x) => x.post);
    this.sentPosts = [
      ...(this.sentPosts ?? []).filter(Boolean),
      ...list.map((x) => x.post),
    ];
    this.report = list.length
      ? `${list.length} new: approved by ${[...new Set(list.map((x) => x.by))].join(', ')}.`
      : `Nothing new approved since the last edition (${found.length} approved in all).`;
  }

  static isolated = ApprovedView;
  static embedded = ApprovedView;
  static fitted = ApprovedView;
}

// ---- Newsletter -------------------------------------------------------------------

class NewsletterView extends Component<typeof Newsletter> {
  <template>
    <article class='nl'>
      <p class='kicker'>{{if @model.name @model.name 'Newsletter'}}</p>
      {{#if @model.subject}}<h3>{{@model.subject}}</h3>{{/if}}
      <p class='body'>{{if
          @model.body
          @model.body
          'Writes the edition from the approved posts.'
        }}</p>
    </article>
    <style scoped>
      .nl {
        height: 100%;
        box-sizing: border-box;
        padding: 14px 16px;
        background: #fbf7ef;
        color: #23201a;
        font-family: Georgia, 'Times New Roman', serif;
        overflow: auto;
      }
      .kicker {
        margin: 0 0 4px;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
        font-size: 11px;
        letter-spacing: 0.1em;
        text-transform: uppercase;
        color: #8b7a55;
      }
      h3 {
        margin: 0 0 8px;
        font-size: 18px;
        line-height: 1.25;
      }
      .body {
        margin: 0;
        font-size: 13px;
        line-height: 1.55;
        white-space: pre-wrap;
      }
    </style>
  </template>
}

export class Newsletter extends CardDef {
  static displayName = 'Newsletter';
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['name', 'digest', 'count', 'voice', 'aiModel'];
  static icon = NewspaperIcon;
  static cascadeLabels = {
    name: 'newsletter name',
    digest: 'posts to include',
    count: 'how many',
    body: 'message',
  };

  // the newsletter's name, used in the subject
  @field name = contains(StringField);
  @field digest = contains(TextAreaField);
  @field count = contains(NumberField);
  @field voice = contains(StringField);
  @field aiModel = contains(LLMModelField);
  @field subject = contains(StringField);
  @field body = contains(TextAreaField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Newsletter) {
      return this.name || 'Newsletter';
    },
  });

  cascadeSummary() {
    return this.subject ?? '';
  }

  async cascadeRun(env: Env) {
    const name = this.name || 'Morning Edition';
    const digest = String(this.digest ?? '').trim();
    if (!digest) {
      this.subject = `${name}: nothing new today`;
      this.body =
        'No posts were approved since the last edition, so there’s nothing to send. See you tomorrow.';
      env.say?.('Nothing new, so no AI call.');
      return;
    }
    const reply = await ask(
      env,
      this.aiModel || DEFAULT_MODEL,
      `You write a short email newsletter called "${name}". Voice: ${this.voice || 'warm, brief, plain words'}. Answer as JSON: {"subject":"under 70 characters","body":"a one-line greeting, then for each post: its title on its own line, two sentences on why it is worth reading, and its link on its own line; end with a one-line sign-off. Plain text, no markdown."}`,
      [{ type: 'text', text: digest.slice(0, 16000) }],
      { json: true, maxTokens: 1600 },
    );
    const r = jsonIn(reply);
    this.subject = String(r.subject ?? `${name}`).trim();
    this.body = String(r.body ?? '').trim();
  }

  static isolated = NewsletterView;
  static embedded = NewsletterView;
  static fitted = NewsletterView;
}
