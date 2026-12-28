// Flywheel network: the accounts we post as, and the creators we might work with.
// A creator is a person first: who they are, what they're known for, their real numbers.
// Money belongs to a deal, never to the person card; a rate is at most a footnote.
//
// Shapes, not colours, tell the types apart: an account is a pill (a profile you own), a creator a
// rounded card with a ringed avatar (a person), a voice a set of rails, a deal a contract with a
// double rule and signature lines.
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import DateTimeField from '@cardstack/base/datetime';
import UrlField from '@cardstack/base/url';
import {
  operation,
  bxl,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import { htmlSafe } from '@ember/template';
import { linksTo } from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import { VoiceDials } from './kit/voice-dials';
import { SignalChip } from './kit/signal-chip';
import { creator as creatorSignal } from './kit/signal';
import {
  AccountRoleField,
  CreatorStatusField,
  compact,
  initials,
  shortDate,
  dayTime,
} from './shared';

export const DEAL_STATUSES = [
  'Proposed',
  'Agreed',
  'Signed',
  'Live',
  'Done',
  'Cancelled',
];
const DealStatusField = enumField(StringField, { options: DEAL_STATUSES });

/** One axis of an account's voice, 0 (all left) to 6 (all right). */
export class VoiceDial extends FieldDef {
  static displayName = 'Voice dial';
  @field left = contains(StringField);
  @field right = contains(StringField);
  @field value = contains(NumberField);
}

const VOICE_ICON =
  'M2 13a2 2 0 0 0 2-2V7a2 2 0 0 1 4 0v13a2 2 0 0 0 4 0V4a2 2 0 0 1 4 0v13a2 2 0 0 0 4 0v-4a2 2 0 0 1 2-2';

// ════════════════════════════════════════════════════════════════════════════
// Voice
// ════════════════════════════════════════════════════════════════════════════

class VoiceBase extends Component<typeof Voice> {
  icon = VOICE_ICON;
  get dials() {
    return (this.args.model.dials ?? []).filter(Boolean);
  }
  get notes() {
    return (this.args.model.doNotes ?? []).filter(Boolean);
  }
}

class VoiceAtom extends VoiceBase {
  <template>
    <span class='atom'>
      <span class='mini' aria-hidden='true'><VoiceDials
          @dials={{this.dials}}
          @labels='none'
          @size='xs'
        /></span>
      {{@model.name}}
    </span>
    <style scoped>
      .atom {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        padding: 1px 9px 1px 6px;
        border-radius: 6px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font: 600 13px var(--fw-sans, sans-serif);
        color: var(--fw-ink, #131416);
        white-space: nowrap;
        vertical-align: middle;
      }
      .mini {
        width: 18px;
      }
    </style>
  </template>
}

class VoiceEmbedded extends VoiceBase {
  <template>
    <article class='voice'>
      <div class='head'>
        <span class='eyebrow'><svg
            width='13'
            height='13'
            viewBox='0 0 24 24'
            aria-hidden='true'
          ><path d={{this.icon}} /></svg>Voice</span>
        <b>{{@model.name}}</b>
        {{#if @model.basis}}<span class='basis'>{{@model.basis}}</span>{{/if}}
      </div>
      <VoiceDials @dials={{this.dials}} class='dials' />
    </article>
    <style scoped>
      .voice {
        display: flex;
        flex-wrap: wrap;
        gap: 12px 24px;
        align-items: center;
        padding: 14px 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .head {
        flex: 1 1 160px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .head b {
        font-size: 15px;
        font-weight: 600;
      }
      .eyebrow {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      svg {
        fill: none;
        stroke: currentColor;
        stroke-width: 2;
        stroke-linecap: round;
        stroke-linejoin: round;
      }
      .basis {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .dials {
        flex: 1 1 240px;
      }
    </style>
  </template>
}

class VoiceFitted extends VoiceBase {
  <template>
    <div class='fit'>
      <div class='names'><b>{{@model.name}}</b><span
        >{{@model.basis}}</span></div>
      <VoiceDials
        @dials={{this.dials}}
        @labels='initial'
        @size='s'
        class='dials'
      />
    </div>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: flex;
        align-items: center;
        gap: 14px;
        padding: 8px 14px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .names {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 2px;
      }
      .names b {
        font-size: 13px;
        font-weight: 600;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .names span {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .dials {
        flex: none;
        width: 112px;
      }
      @container fitted-card (width < 220px) {
        .dials {
          display: none;
        }
      }
    </style>
  </template>
}

class VoiceIsolated extends VoiceBase {
  <template>
    <article class='voice'>
      <span class='eyebrow'><svg
          width='13'
          height='13'
          viewBox='0 0 24 24'
          aria-hidden='true'
        ><path d={{this.icon}} /></svg>Voice</span>
      <h1>{{@model.name}}</h1>
      {{#if @model.basis}}<p class='basis'>{{@model.basis}}</p>{{/if}}
      <div class='well'><VoiceDials @dials={{this.dials}} @size='l' /></div>
      {{#if this.notes.length}}
        <section class='notes' aria-label='How it writes'>
          <span class='eyebrow'>How it writes</span>
          <ul>{{#each this.notes as |n|}}<li>{{n}}</li>{{/each}}</ul>
        </section>
      {{/if}}
    </article>
    <style scoped>
      .voice {
        max-width: 640px;
        margin: 0 auto;
        padding: 28px;
        display: flex;
        flex-direction: column;
        gap: 16px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .eyebrow {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      svg {
        fill: none;
        stroke: currentColor;
        stroke-width: 2;
        stroke-linecap: round;
        stroke-linejoin: round;
      }
      h1 {
        margin: 0;
        font: 600 26px/1.1 var(--fw-sans, sans-serif);
        letter-spacing: -0.02em;
      }
      .basis {
        margin: 0;
        font-size: 14px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .well {
        padding: 18px 16px;
        border-radius: 12px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .notes {
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding-top: 12px;
        border-top: 1px solid var(--fw-line, #deddd7);
      }
      ul {
        margin: 0;
        padding-left: 18px;
        font-size: 14px;
        line-height: 1.5;
      }
    </style>
  </template>
}

export class Voice extends CardDef {
  static displayName = 'Voice';
  @field name = contains(StringField);
  /** Four dials, 1–5: careful↔bold, serious↔playful, polished↔raw, brief↔long. */
  @field dials = containsMany(VoiceDial);
  @field doNotes = containsMany(StringField);
  /** Where the settings come from, and how sure we are. */
  @field basis = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Voice) {
      return this.name ?? 'Voice';
    },
  });
  static atom = VoiceAtom;
  static embedded = VoiceEmbedded;
  static fitted = VoiceFitted;
  static isolated = VoiceIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// Account
// ════════════════════════════════════════════════════════════════════════════

class AccountBase extends Component<typeof Account> {
  get handle() {
    return this.args.model.handle ? `@${this.args.model.handle}` : 'no handle';
  }
  get initials() {
    return initials(this.args.model.displayName ?? this.args.model.handle);
  }
  /** Accounts are told apart by initials and shape, never colour: a person is round, a company square. */
  get shape() {
    return this.args.model.role === 'Company'
      ? 'sq'
      : this.args.model.role === 'Founder anchor'
        ? 'round'
        : 'ring';
  }
  /** The one number that says what this account is worth: its median views, else its audience. */
  get headline() {
    let m = this.args.model;
    if (m.medianViews) return { v: compact(m.medianViews), k: 'median views' };
    if (m.followers) return { v: compact(m.followers), k: 'followers' };
    return null;
  }
  get window() {
    let m = this.args.model.replyWindowMinutes;
    return m ? (m >= 60 ? `${Math.round(m / 60)}h` : `${m}m`) : null;
  }
  get facts() {
    let m = this.args.model;
    let out: { k: string; v: string }[] = [];
    if (m.medianViews)
      out.push({ k: 'median views', v: compact(m.medianViews) });
    if (m.followers) out.push({ k: 'followers', v: compact(m.followers) });
    if (m.postsPerWeek)
      out.push({ k: 'posts a week', v: String(m.postsPerWeek) });
    if (this.window) out.push({ k: 'reply window', v: this.window });
    return out;
  }
  get ownDials() {
    return (this.args.model.voice ?? []).filter(Boolean);
  }
  get voiceDials() {
    return (this.args.model.defaultVoice?.dials ?? []).filter(Boolean);
  }
}

class AccountEmbedded extends AccountBase {
  <template>
    <article class='acct'>
      <span
        class='av {{this.shape}}'
        aria-hidden='true'
      >{{this.initials}}</span>
      <div class='names'>
        <b>{{@model.displayName}}</b>
        <span>{{this.handle}} · {{@model.role}}</span>
      </div>
      {{#if this.headline}}
        <div class='num'><span>{{this.headline.v}}</span><small
          >{{this.headline.k}}</small></div>
      {{/if}}
      {{#if @model.defaultVoice}}
        <div class='writes'>
          <span class='mini' aria-hidden='true'><VoiceDials
              @dials={{this.voiceDials}}
              @labels='none'
              @size='xs'
            /></span>
          <span>Writes in <b>{{@model.defaultVoice.name}}</b></span>
        </div>
      {{/if}}
      {{#if @model.focus}}<p class='focus'>{{@model.focus}}</p>{{/if}}
    </article>
    <style scoped>
      .acct {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 10px 14px;
        padding: 14px 20px 14px 14px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .av {
        flex: none;
        width: 48px;
        height: 48px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
        font: 600 16px var(--fw-sans, sans-serif);
      }
      .names {
        flex: 1 1 140px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        line-height: 1.25;
      }
      .names b {
        font-size: 15px;
        font-weight: 600;
      }
      .names span {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .num {
        display: flex;
        flex-direction: column;
        align-items: flex-end;
        line-height: 1.1;
      }
      .num span {
        font: 500 20px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .num small {
        font: 9px var(--fw-mono, monospace);
        letter-spacing: 0.05em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .writes {
        flex-basis: 100%;
        display: flex;
        align-items: center;
        gap: 8px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .writes b {
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      .mini {
        width: 18px;
      }
      .focus {
        flex-basis: 100%;
        margin: 0;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .sq {
        border-radius: 28%;
      }
      .ring {
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        box-shadow: inset 0 0 0 1.5px var(--fw-ink, #131416);
      }
    </style>
  </template>
}

class AccountFitted extends AccountBase {
  <template>
    <div class='fit'>
      <span
        class='av {{this.shape}}'
        aria-hidden='true'
      >{{this.initials}}</span>
      <span class='names'><b>{{@model.displayName}}</b><span>{{this.handle}}
          ·
          {{@model.role}}</span></span>
      {{#if this.headline}}<span class='num'><b>{{this.headline.v}}</b><span
          >{{this.headline.k}}</span></span>{{/if}}
    </div>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: flex;
        align-items: center;
        gap: 10px;
        padding: 8px 16px 8px 10px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .av {
        flex: none;
        width: 32px;
        height: 32px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
        font: 600 11px var(--fw-sans, sans-serif);
      }
      .names {
        flex: 1;
        display: flex;
        flex-direction: column;
        min-width: 0;
      }
      .names b,
      .names span {
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .names b {
        font-size: 13px;
        font-weight: 600;
      }
      .names span {
        font-size: 11px;
        color: var(--fw-muted, #5f5d57);
      }
      .num {
        flex: none;
        display: flex;
        flex-direction: column;
        align-items: flex-end;
        line-height: 1.1;
      }
      .num b {
        font: 600 13px var(--fw-mono, monospace);
      }
      .num span {
        font: 8px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      @container fitted-card (width < 220px) {
        .num {
          display: none;
        }
      }
      .sq {
        border-radius: 28%;
      }
      .ring {
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        box-shadow: inset 0 0 0 1.5px var(--fw-ink, #131416);
      }
    </style>
  </template>
}

class AccountAtom extends AccountBase {
  <template>
    <span class='atom'><span
        class='dot {{this.shape}}'
        aria-hidden='true'
      >{{this.initials}}</span>{{this.handle}}</span>
    <style scoped>
      .atom {
        display: inline-flex;
        align-items: center;
        gap: 5px;
        font: 500 12px var(--fw-sans, sans-serif);
        color: var(--fw-ink, #131416);
        vertical-align: middle;
      }
      .dot {
        width: 16px;
        height: 16px;
        border-radius: 50%;
        display: inline-grid;
        place-items: center;
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
        font-size: 7px;
        font-weight: 600;
      }
      .sq {
        border-radius: 28%;
      }
      .ring {
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        box-shadow: inset 0 0 0 1.5px var(--fw-ink, #131416);
      }
    </style>
  </template>
}

class AccountIsolated extends AccountBase {
  <template>
    <article class='acct'>
      <header>
        <span
          class='av {{this.shape}}'
          aria-hidden='true'
        >{{this.initials}}</span>
        <div class='who'>
          <span class='eyebrow'>Account · {{@model.role}}</span>
          <h1>{{@model.displayName}}</h1>
          <span class='h'>{{this.handle}}{{#if @model.profileUrl}}
              ·
              <a
                href={{@model.profileUrl}}
                target='_blank'
                rel='noopener noreferrer'
              >profile ↗</a>{{/if}}</span>
        </div>
      </header>
      {{#if this.facts.length}}
        <dl class='stats'>{{#each this.facts as |f|}}<div><dt>{{f.k}}</dt><dd
              >{{f.v}}</dd></div>{{/each}}</dl>
      {{/if}}
      {{#if @model.focus}}<p class='focus'>{{@model.focus}}</p>{{/if}}
      {{#if @model.audienceFit}}<div class='block'><span
            class='eyebrow'
          >Audience</span><p>{{@model.audienceFit}}</p></div>{{/if}}
      {{#if @model.defaultVoice}}
        <div class='block'>
          <span class='eyebrow'>Writes in · {{@model.defaultVoice.name}}</span>
          <div class='well'><VoiceDials @dials={{this.voiceDials}} /></div>
          {{#if @model.defaultVoice.basis}}<p
              class='quiet'
            >{{@model.defaultVoice.basis}}</p>{{/if}}
        </div>
      {{else if this.ownDials.length}}
        <div class='block'><span class='eyebrow'>Voice</span><div
            class='well'
          ><VoiceDials @dials={{this.ownDials}} /></div></div>
      {{/if}}
      {{#if @model.voiceNotes}}<div class='block'><span class='eyebrow'>Voice
            notes</span><p>{{@model.voiceNotes}}</p></div>{{/if}}
    </article>
    <style scoped>
      .acct {
        max-width: 640px;
        margin: 0 auto;
        padding: 28px;
        display: flex;
        flex-direction: column;
        gap: 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      header {
        display: flex;
        align-items: center;
        gap: 16px;
      }
      .av {
        flex: none;
        width: 72px;
        height: 72px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
        font: 500 24px var(--fw-display, sans-serif);
      }
      .who {
        display: flex;
        flex-direction: column;
        gap: 2px;
        min-width: 0;
      }
      h1 {
        margin: 0;
        font: 500 28px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      .eyebrow,
      dt {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .h {
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      a {
        color: var(--fw-ink, #131416);
      }
      .stats {
        margin: 0;
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(110px, 1fr));
        gap: 12px;
        padding: 14px 0;
        border-top: 1px solid var(--fw-line, #deddd7);
        border-bottom: 1px solid var(--fw-line, #deddd7);
      }
      dd {
        margin: 2px 0 0;
        font: 500 22px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .focus {
        margin: 0;
        font-size: 17px;
        line-height: 1.45;
      }
      .block {
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .block p {
        margin: 0;
        font-size: 14px;
        line-height: 1.5;
        color: var(--fw-ink-2, #3e3d39);
      }
      .well {
        padding: 14px;
        border-radius: 12px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .block p.quiet {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .sq {
        border-radius: 28%;
      }
      .ring {
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        box-shadow: inset 0 0 0 1.5px var(--fw-ink, #131416);
      }
    </style>
  </template>
}

export class Account extends CardDef {
  static displayName = 'Account';

  @field displayName = contains(StringField);
  @field handle = contains(StringField);
  @field profileUrl = contains(UrlField);
  @field role = contains(AccountRoleField);
  @field followers = contains(NumberField);
  /** What this account posts about, in a sentence or two. */
  @field focus = contains(TextAreaField);
  @field audienceFit = contains(TextAreaField);
  @field voice = containsMany(VoiceDial);
  @field voiceNotes = contains(TextAreaField);
  @field postsPerWeek = contains(NumberField);
  /** How fast this account must answer replies after a post goes out. */
  @field replyWindowMinutes = contains(NumberField);
  @field medianViews = contains(NumberField);
  @field defaultVoice = linksTo(() => Voice);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Account) {
      return this.handle ? `@${this.handle}` : (this.displayName ?? 'Account');
    },
  });

  static embedded = AccountEmbedded;
  static fitted = AccountFitted;
  static atom = AccountAtom;
  static isolated = AccountIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// Creator
// ════════════════════════════════════════════════════════════════════════════

class CreatorBase extends Component<typeof Creator> {
  get handle() {
    return this.args.model.handle ? `@${this.args.model.handle}` : '@—';
  }
  get initials() {
    return initials(this.args.model.name ?? this.args.model.handle);
  }
  get status() {
    return this.args.model.status ?? 'Researching';
  }
  get followers() {
    let n = this.args.model.followers;
    return n == null
      ? '—'
      : n >= 1000
        ? `${(n / 1000).toFixed(1)}K`
        : String(n);
  }
  // Views per post on a log axis, with the follower count marked: reach relative to audience.
  get range() {
    let m = this.args.model;
    let lo = Math.log10(1000),
      hi = Math.log10(1_000_000);
    let p = (v: number) =>
      Math.max(
        0,
        Math.min(100, ((Math.log10(Math.max(v, 1)) - lo) / (hi - lo)) * 100),
      );
    if (!m.viewsLow || !m.viewsHigh) return null;
    let a = p(m.viewsLow),
      b = p(m.viewsHigh);
    return {
      bar: htmlSafe(
        `left:${a.toFixed(1)}%;width:${Math.max(1.5, b - a).toFixed(1)}%`,
      ),
      followers: m.followers
        ? htmlSafe(`left:${p(m.followers).toFixed(1)}%`)
        : null,
      text: `${compact(m.viewsLow)}–${compact(m.viewsHigh)} views a post`,
    };
  }
  get paid() {
    let m = this.args.model;
    if (m.postsReviewed == null) return null;
    return `${m.paidPostsSeen ?? 0} paid of ${m.postsReviewed} posts read`;
  }
  get signal() {
    return creatorSignal(this.args.model);
  }
  /** The mono facts line: reach, paid posts seen, whether engagement looks real. */
  get facts() {
    let m = this.args.model;
    let out: string[] = [];
    if (m.viewsLow && m.viewsHigh)
      out.push(`${compact(m.viewsLow)}–${compact(m.viewsHigh)} views a post`);
    if (m.postsReviewed != null)
      out.push(`${m.paidPostsSeen ?? 0} of ${m.postsReviewed} paid posts seen`);
    if (/^looks organic/i.test(m.engagementCheck ?? ''))
      out.push('looks organic');
    return out.join(' · ');
  }
}

class CreatorEmbedded extends CreatorBase {
  <template>
    <article class='person'>
      <span class='av' aria-hidden='true'>{{this.initials}}</span>
      <div class='main'>
        <div class='line'><b>{{@model.name}}</b><span class='hd'>{{this.handle}}
            ·
            {{this.followers}}
            followers</span><span class='sig'><SignalChip
              @signal={{this.signal}}
            /></span></div>
        {{#if @model.knownFor}}<span
            class='known'
          >{{@model.knownFor}}</span>{{/if}}
        {{#if @model.fit}}<p class='fit'>{{@model.fit}}</p>{{/if}}
        {{#if this.facts}}<span class='facts'>{{this.facts}}</span>{{/if}}
        {{#if @model.flag}}<p class='flag'><b aria-hidden='true'>⚠</b>
            {{@model.flag}}</p>{{/if}}
      </div>
    </article>
    <style scoped>
      .person {
        display: flex;
        gap: 14px;
        align-items: flex-start;
        padding: 14px 18px 14px 14px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .av {
        flex: none;
        width: 44px;
        height: 44px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--fw-track, #e6e5e0);
        box-shadow:
          0 0 0 2px var(--fw-panel, #fff),
          0 0 0 3.5px var(--fw-line-strong, #c9c8c1);
        font: 600 15px var(--fw-sans, sans-serif);
      }
      .main {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .line {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 2px 6px;
      }
      .line b {
        font-size: 15px;
        font-weight: 600;
      }
      .line .hd {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .line .sig {
        margin-left: auto;
      }
      .known {
        font-size: 13px;
        font-weight: 600;
        display: -webkit-box;
        -webkit-line-clamp: 1;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .fit {
        margin: 0;
        font-size: 13px;
        line-height: 1.45;
        color: var(--fw-ink-2, #3e3d39);
      }
      .facts {
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.02em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .flag {
        margin: 2px 0 0;
        padding: 6px 10px;
        border-radius: 8px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-ink, #131416);
        font-size: 12px;
      }
    </style>
  </template>
}

class CreatorFitted extends CreatorBase {
  <template>
    <div class='fit'>
      <span class='av' aria-hidden='true'>{{this.initials}}</span>
      <div class='main'>
        <b>{{@model.name}} <span>{{this.handle}}</span></b>
        <span class='k'>{{@model.knownFor}}</span>
      </div>
      <span class='num'><SignalChip @signal={{this.signal}} /><span
          class='fl'
        >{{this.followers}} followers</span></span>
    </div>
    <style scoped>
      .fit {
        width: 100%;
        height: 100%;
        display: flex;
        align-items: center;
        gap: 11px;
        padding: 8px 16px 8px 12px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .av {
        flex: none;
        width: 34px;
        height: 34px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--fw-track, #e6e5e0);
        box-shadow:
          0 0 0 1.5px var(--fw-panel, #fff),
          0 0 0 2.5px var(--fw-line-strong, #c9c8c1);
        font: 600 12px var(--fw-sans, sans-serif);
      }
      .main {
        flex: 1;
        display: flex;
        flex-direction: column;
        gap: 1px;
        min-width: 0;
      }
      .main b,
      .k {
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .main b {
        font-size: 13px;
        font-weight: 600;
      }
      .main b span {
        font-weight: 400;
        color: var(--fw-muted, #5f5d57);
      }
      .k {
        font-size: 12px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .num {
        flex: none;
        display: flex;
        flex-direction: column;
        align-items: flex-end;
        gap: 3px;
        line-height: 1.1;
      }
      .num b {
        font: 600 13px var(--fw-mono, monospace);
      }
      .num .fl {
        font: 8px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      @container fitted-card (width < 240px) {
        .num {
          display: none;
        }
      }
    </style>
  </template>
}

class CreatorIsolated extends CreatorBase {
  <template>
    <article class='profile'>
      <header>
        <span class='av' aria-hidden='true'>{{this.initials}}</span>
        <div class='who'>
          <span class='eyebrow'>Creator · {{this.status}}</span>
          <span class='sigrow'><SignalChip
              @signal={{this.signal}}
              @show='why'
            /></span>
          <h1>{{@model.name}}</h1>
          <span class='h'>{{this.handle}}
            ·
            {{compact @model.followers}}
            followers{{#if @model.verified}} · verified{{/if}}</span>
        </div>
      </header>
      {{#if @model.knownFor}}<p class='known'>{{@model.knownFor}}</p>{{/if}}
      {{#if @model.knownLong}}<p class='long'>{{@model.knownLong}}</p>{{/if}}
      {{#if this.range}}
        <section class='reach' aria-label='Reach'>
          <span class='eyebrow'>Reach</span>
          <span class='rail'><span
              class='bar'
              style={{this.range.bar}}
            ></span>{{#if this.range.followers}}<span
                class='fol'
                style={{this.range.followers}}
              ></span>{{/if}}</span>
          <span class='axis'><span>1K</span><span>10K</span><span
            >100K</span><span>1M</span></span>
          <span class='cap'>{{this.range.text}}; the blue line is their follower
            count.</span>
        </section>
      {{/if}}
      <dl class='facts'>
        {{#if @model.audience}}<div><dt>Audience</dt><dd
            >{{@model.audience}}</dd></div>{{/if}}
        {{#if @model.fit}}<div><dt>Why they fit</dt><dd
            >{{@model.fit}}</dd></div>{{/if}}
        {{#if this.paid}}<div><dt>Paid posts</dt><dd
            >{{this.paid}}</dd></div>{{/if}}
        {{#if @model.engagementCheck}}<div><dt>Engagement check</dt><dd
            >{{@model.engagementCheck}}</dd></div>{{/if}}
        {{#if @model.launchAngle}}<div><dt>Launch angle</dt><dd
            >{{@model.launchAngle}}</dd></div>{{/if}}
      </dl>
      {{#if @model.recentPost}}
        <blockquote class='recent'>
          <span class='eyebrow'>A recent post</span>
          {{@model.recentPost}}
          {{#if @model.recentPostUrl}}<a
              href={{@model.recentPostUrl}}
              target='_blank'
              rel='noopener noreferrer'
            >Open on X ↗</a>{{/if}}
        </blockquote>
      {{/if}}
      {{#if @model.flag}}<p class='flag'><b aria-hidden='true'>⚠</b>
          {{@model.flag}}</p>{{/if}}
      <footer class='foot'>
        Researched
        {{shortDate @model.researchedAt}}{{#if @model.rateNote}}
          ·
          {{@model.rateNote}}{{/if}}
      </footer>
    </article>
    <style scoped>
      .profile {
        max-width: 720px;
        margin: 0 auto;
        padding: 28px 28px 36px;
        display: flex;
        flex-direction: column;
        gap: 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      header {
        display: flex;
        gap: 16px;
        align-items: center;
      }
      .av {
        width: 64px;
        height: 64px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        box-shadow: inset 0 0 0 2px var(--fw-ink, #131416);
        font: 500 22px var(--fw-display, sans-serif);
      }
      .who {
        display: flex;
        flex-direction: column;
        gap: 2px;
      }
      h1 {
        margin: 0;
        font: 500 28px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
        text-transform: capitalize;
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .h {
        font: 12px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .known {
        margin: 0;
        font-size: 19px;
        line-height: 1.45;
        text-wrap: pretty;
      }
      .long {
        margin: 0;
        font-size: 15px;
        line-height: 1.55;
        color: var(--fw-ink-2, #3e3d39);
      }
      .reach {
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .rail {
        position: relative;
        height: 10px;
        border-radius: 5px;
        background: var(--fw-track, #e6e5e0);
      }
      .bar {
        position: absolute;
        top: 0;
        bottom: 0;
        border-radius: 5px;
        background: var(--fw-ink, #131416);
      }
      .fol {
        position: absolute;
        top: -4px;
        bottom: -4px;
        width: 2px;
        background: var(--fw-ink-2, #3e3d39);
      }
      .axis {
        display: flex;
        justify-content: space-between;
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .cap {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .facts {
        margin: 0;
        display: grid;
        gap: 12px;
      }
      dt {
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      dd {
        margin: 2px 0 0;
        font-size: 14px;
        line-height: 1.5;
      }
      .recent {
        margin: 0;
        padding: 14px 16px;
        border-radius: 12px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
        display: flex;
        flex-direction: column;
        gap: 6px;
        font-size: 14px;
      }
      .recent a {
        color: var(--fw-ink, #131416);
        font-weight: 500;
      }
      .flag {
        margin: 0;
        padding: 10px 12px;
        border-radius: 8px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-ink, #131416);
        font-size: 13px;
      }
      .foot {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

export class Creator extends CardDef {
  static displayName = 'Creator';

  @field name = contains(StringField);
  @field handle = contains(StringField);
  @field profileUrl = contains(UrlField);
  @field verified = contains(BooleanField);
  @field followers = contains(NumberField);
  /** One line: what they do and what people know them for. */
  @field knownFor = contains(StringField);
  @field knownLong = contains(TextAreaField);
  @field audience = contains(TextAreaField);
  @field fit = contains(TextAreaField);
  @field viewsLow = contains(NumberField);
  @field viewsHigh = contains(NumberField);
  @field postsReviewed = contains(NumberField);
  @field paidPostsSeen = contains(NumberField);
  @field engagementCheck = contains(TextAreaField);
  @field recentPost = contains(TextAreaField);
  @field recentPostUrl = contains(UrlField);
  @field launchAngle = contains(TextAreaField);
  /** A warning worth reading before reaching out. */
  @field flag = contains(StringField);
  @field status = contains(CreatorStatusField);
  @field researchedAt = contains(DateTimeField);
  /** A footnote, never a headline. */
  @field rateNote = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Creator) {
      return this.name ?? (this.handle ? `@${this.handle}` : 'Creator');
    },
  });

  @operation static setStatus = {
    base: 'transform',
    params: { status: StringField },
    transformations: bxl`
      assert(["Researching", "Shortlisted", "Contacted", "Booked", "Passed"] | any(. == params("status")); "Status must be Researching, Shortlisted, Contacted, Booked or Passed.");
      .status = params("status");
    `,
  } satisfies OperationDeclaration;

  static embedded = CreatorEmbedded;
  static fitted = CreatorFitted;
  static isolated = CreatorIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// Deal: where money lives. A creator card never leads with price; a deal does.
// A deal is drawn as a contract: a double rule under it and two signature lines.
// ════════════════════════════════════════════════════════════════════════════

class DealBase extends Component<typeof Deal> {
  get amount() {
    let a = this.args.model.amount;
    return a != null ? `$${Number(a).toLocaleString('en-US')}` : '—';
  }
  get status() {
    return this.args.model.status ?? 'Proposed';
  }
  get signed() {
    return ['Signed', 'Live', 'Done'].includes(this.status);
  }
  /** Unsigned money is a warning until both sides sign. */
  get tone() {
    return this.signed ? 'ink' : this.status === 'Cancelled' ? 'off' : 'warn';
  }
  get handle() {
    let h = this.args.model.creator?.handle;
    return h ? `@${h}` : 'no creator';
  }
  get name() {
    return this.args.model.creator?.name ?? 'Creator';
  }
  get title() {
    return this.args.model.deliverable ?? 'Paid post';
  }
  get when() {
    return dayTime(this.args.model.slotAt);
  }
  get date() {
    return shortDate(this.args.model.slotAt);
  }
  get label() {
    return this.args.model.disclosure ?? 'Paid partnership label';
  }
  get sigs() {
    let s = this.signed ? 'signed' : 'not signed';
    return [`Boxel · ${s}`, `${this.name} · ${s}`];
  }
}

class DealEmbedded extends DealBase {
  <template>
    <article class='deal'>
      <div class='top'>
        <b class='title'>{{this.title}}</b>
        <span class='chip {{this.tone}}'>{{this.status}}</span>
      </div>
      <span class='terms'>{{this.handle}}
        ·
        {{this.when}}
        ·
        {{this.amount}}
        ·
        {{this.label}}</span>
      {{#if @model.warning}}<p class='warn'><b aria-hidden='true'>⚠</b><span
          >{{@model.warning}}</span></p>{{/if}}
    </article>
    <style scoped>
      .deal {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 14px 18px;
        border-bottom: 3px double var(--fw-ink, #131416);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .top {
        display: flex;
        align-items: center;
        gap: 10px;
      }
      .title {
        flex: 1;
        min-width: 0;
        font-size: 15px;
        font-weight: 600;
      }
      .chip {
        flex: none;
        padding: 2px 8px;
        border-radius: 999px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        text-transform: uppercase;
        white-space: nowrap;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
      }
      .chip.warn {
        border-style: dashed;
        background: var(--fw-sunk, #fafaf8);
        border-color: var(--fw-line-strong, #c9c8c1);
        color: var(--fw-ink, #131416);
      }
      .chip.ink {
        border-color: var(--fw-ink, #131416);
      }
      .chip.off {
        color: var(--fw-muted, #5f5d57);
        text-decoration: line-through;
      }
      .terms {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .warn {
        margin: 0;
        display: flex;
        gap: 8px;
        padding: 8px 10px;
        border-radius: 6px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-ink, #131416);
        font-size: 12px;
      }
    </style>
  </template>
}

class DealFitted extends DealBase {
  <template>
    <div class='strip'>
      <div class='main'>
        <b>{{this.title}}</b>
        <span>{{this.handle}} · {{this.date}} · {{this.amount}}</span>
      </div>
      <span class='chip {{this.tone}}'>{{this.status}}</span>
    </div>
    <style scoped>
      .strip {
        width: 100%;
        height: 100%;
        display: flex;
        align-items: center;
        gap: 12px;
        padding: 8px 14px;
        overflow: hidden;
        border-bottom: 3px double var(--fw-ink, #131416);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .main {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 2px;
      }
      .main b,
      .main span {
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .main b {
        font-size: 13px;
        font-weight: 600;
      }
      .main span {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .chip {
        flex: none;
        padding: 2px 8px;
        border-radius: 999px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        text-transform: uppercase;
        white-space: nowrap;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
      }
      .chip.warn {
        border-style: dashed;
        background: var(--fw-sunk, #fafaf8);
        border-color: var(--fw-line-strong, #c9c8c1);
        color: var(--fw-ink, #131416);
      }
      .chip.ink {
        border-color: var(--fw-ink, #131416);
      }
      .chip.off {
        color: var(--fw-muted, #5f5d57);
        text-decoration: line-through;
      }
      @container fitted-card (width < 200px) {
        .chip {
          display: none;
        }
      }
    </style>
  </template>
}

class DealIsolated extends DealBase {
  <template>
    <article class='deal'>
      <div class='eyebrow'><span>Deal · paid post</span><span
          class='chip {{this.tone}}'
        >{{this.status}}</span></div>
      <h1>{{this.title}}</h1>
      <p class='who'>Boxel pays
        <b>{{this.name}}</b>
        <span>{{this.handle}}</span></p>
      <dl class='terms'>
        <div><dt>When</dt><dd>{{this.when}}</dd></div>
        <div><dt>Price</dt><dd>{{this.amount}} per post</dd></div>
        <div><dt>Label</dt><dd>{{this.label}}</dd></div>
        <div><dt>Status</dt><dd>{{this.status}}</dd></div>
      </dl>
      {{#if @model.warning}}
        <div class='warn'><b aria-hidden='true'>⚠</b><div><span
              class='eyebrow-w'
            >Before you pay</span><p>{{@model.warning}}</p></div></div>
      {{/if}}
      {{#if @model.brief}}
        <section class='brief' aria-label='The brief'><span class='k'>The brief</span><p
          >{{@model.brief}}</p></section>
      {{/if}}
      <footer class='sigs'>{{#each this.sigs as |s|}}<span
            class={{if this.signed 'on'}}
          >{{s}}</span>{{/each}}</footer>
    </article>
    <style scoped>
      .deal {
        max-width: 560px;
        margin: 0 auto;
        padding: 26px;
        display: flex;
        flex-direction: column;
        gap: 16px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .eyebrow,
      dt,
      .k,
      .eyebrow-w {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .eyebrow {
        display: flex;
        justify-content: space-between;
        align-items: center;
        gap: 10px;
      }
      .chip {
        padding: 2px 8px;
        border-radius: 999px;
        letter-spacing: 0.04em;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        color: var(--fw-ink, #131416);
      }
      .chip.warn {
        border-style: dashed;
        background: var(--fw-sunk, #fafaf8);
        border-color: var(--fw-line-strong, #c9c8c1);
        color: var(--fw-ink, #131416);
      }
      .chip.ink {
        border-color: var(--fw-ink, #131416);
      }
      .chip.off {
        color: var(--fw-muted, #5f5d57);
        text-decoration: line-through;
      }
      h1 {
        margin: 0;
        font: 600 24px/1.15 var(--fw-sans, sans-serif);
        letter-spacing: -0.015em;
      }
      .who {
        margin: 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .who b {
        color: var(--fw-ink, #131416);
      }
      .terms {
        margin: 0;
        padding: 14px 0;
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
        gap: 10px 16px;
        border-top: 1px solid var(--fw-ink, #131416);
        border-bottom: 1px solid var(--fw-line, #deddd7);
      }
      dd {
        margin: 2px 0 0;
        font-size: 14px;
      }
      .warn {
        display: flex;
        gap: 10px;
        padding: 12px 14px;
        border-radius: 8px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-ink, #131416);
      }
      .warn .eyebrow-w {
        color: inherit;
      }
      .warn p {
        margin: 2px 0 0;
        font-size: 13px;
        line-height: 1.45;
      }
      .brief {
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .brief p {
        margin: 0;
        padding: 12px 14px;
        border-radius: 10px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        font-size: 14px;
        line-height: 1.5;
        white-space: pre-line;
      }
      .sigs {
        display: grid;
        grid-template-columns: 1fr 1fr;
        gap: 16px;
        padding-top: 8px;
      }
      .sigs span {
        padding-top: 26px;
        border-top: 3px double var(--fw-line-strong, #c9c8c1);
        font: 9px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .sigs span.on {
        border-top-color: var(--fw-ink, #131416);
        color: var(--fw-ink, #131416);
      }
    </style>
  </template>
}

export class Deal extends CardDef {
  static displayName = 'Deal';
  @field creator = linksTo(() => Creator);
  @field slotAt = contains(DateTimeField);
  @field deliverable = contains(StringField);
  @field amount = contains(NumberField);
  @field status = contains(DealStatusField);
  @field disclosure = contains(StringField);
  @field warning = contains(StringField);
  @field brief = contains(TextAreaField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Deal) {
      return `Deal: ${this.creator?.name ?? 'creator'}`;
    },
  });
  @operation static setStatus = {
    base: 'transform',
    params: { status: StringField },
    transformations: bxl`
      assert(["Proposed", "Agreed", "Signed", "Live", "Done", "Cancelled"] | any(. == params("status")); "Unknown deal status.");
      .status = params("status");
    `,
  } satisfies OperationDeclaration;
  static embedded = DealEmbedded;
  static fitted = DealFitted;
  static isolated = DealIsolated;
}
