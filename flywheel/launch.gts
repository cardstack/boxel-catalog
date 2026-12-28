// Flywheel launch: launch something every day.
//
//   Shipped      Something that shipped (a merged PR, a skill, a realm experiment) not yet said on X.
//   Launch       One day's launch: what, which tier, which account, which channels.
//   MorningShow  The day's long video (rundown of three segments), and the clips Claude cuts from it.
//   Ramble       A voice memo; the ideas Claude heard in it are Idea cards.
//
// Shapes, not colours, tell them apart: a Launch is a desk calendar, a Shipped is a ledger row,
// a MorningShow is a video frame with chapter marks, a Ramble is a waveform with pins.
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import DateTimeField from '@cardstack/base/datetime';
import UrlField from '@cardstack/base/url';
import enumField from '@cardstack/base/enum';
import {
  operation,
  bxl,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import GlimmerComponent from '@glimmer/component';
import type { TemplateOnlyComponent as TOC } from '@ember/component/template-only';
import { htmlSafe } from '@ember/template';
import { Account } from './network';
import { PostDraft, Idea } from './plan';
import { dayTime } from './shared';
import { SignalChip } from './kit/signal-chip';
import {
  shipped as shippedSignal,
  idea as ideaSignal,
  type Signal,
} from './kit/signal';

export const SHIP_KINDS = [
  'Feature',
  'Technique',
  'Clone',
  'Demo',
  'Eval',
  'Experiment',
  'Thought',
  'Roundup',
];
/** Candidate: found by the Ship feed, not yet triaged. Skipped: triaged out (internal, or nothing to say). */
export const SHIP_STATUSES = [
  'Candidate',
  'Ready',
  'Needs clip',
  'Rerun',
  'Said',
  'Skipped',
];
export const LAUNCH_STATUSES = [
  'Planned',
  'Drafting',
  'Ready',
  'Launched',
  'Skipped',
];
export const CHANNELS = [
  'X',
  'Show HN',
  'Ask HN',
  'Product Hunt',
  'LinkedIn',
  'Discord',
  'YouTube',
  'Changelog',
  'Roundup',
];
const ShipKindField = enumField(StringField, { options: SHIP_KINDS });
const ShipStatusField = enumField(StringField, { options: SHIP_STATUSES });
const LaunchStatusField = enumField(StringField, { options: LAUNCH_STATUSES });

const DOW = ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'];
/** 'YYYY-MM-DD' → parts, read as a calendar day (no time zone). */
export function dayParts(day: string | null | undefined) {
  let m = String(day ?? '').match(/^(\d{4})-(\d{2})-(\d{2})/);
  if (!m) return { dow: '', dom: '', mon: '' };
  let d = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3]));
  return {
    dow: DOW[d.getUTCDay()],
    dom: String(d.getUTCDate()),
    mon: d
      .toLocaleDateString('en-US', { month: 'short', timeZone: 'UTC' })
      .toUpperCase(),
  };
}

/** A channel's one-glyph code (for the tile) and its short label (for the cells). */
const CHANNEL: Record<string, [string, string]> = {
  X: ['X', 'X'],
  LinkedIn: ['in', 'LinkedIn'],
  YouTube: ['▶', 'YouTube'],
  'YouTube clip': ['▶', 'YT clip'],
  'YouTube live': ['▶', 'YT live'],
  'Show HN': ['Y', 'Show HN'],
  'Show HN if forkable': ['Y?', 'Show HN?'],
  'Ask HN': ['Y?', 'Ask HN'],
  'Product Hunt': ['P', 'Product Hunt'],
  'Product Hunt next day': ['P', 'PH +1d'],
  Discord: ['D', 'Discord'],
  Changelog: ['¶', 'Changelog'],
  Roundup: ['R', 'Roundup'],
};
export function channelChips(
  list: readonly (string | null | undefined)[] | null | undefined,
) {
  return (list ?? [])
    .filter((c): c is string => !!c)
    .map((name) => ({
      name,
      code: CHANNEL[name]?.[0] ?? name.slice(0, 2).toUpperCase(),
      label: CHANNEL[name]?.[1] ?? name,
    }));
}

/** "@christse · thread", "@boxel_ai, then @christse". */
export function launchWho(l: Launch | null | undefined) {
  if (!l) return '';
  let a = l.account as Account | undefined;
  let h = a?.handle ? `@${a.handle}` : (a?.displayName ?? '');
  let s = l.shape ?? '';
  if (!s) return h;
  if (!h) return s;
  return /^then\b/.test(s) ? `${h}, ${s}` : `${h} · ${s}`;
}
/** A day's launch is rated by the shipped item it announces (its own tier when it links none). */
export function launchSignal(l: Launch | null | undefined): Signal {
  if (!l) return { level: null, why: '' };
  let s = l.shipped as Shipped | undefined;
  return s ? shippedSignal(s) : shippedSignal({ tier: l.tier });
}
/** What stands between this launch and going out. */
export function launchReady(l: Launch | null | undefined) {
  if (!l) return { text: '', ok: true };
  if (l.status === 'Launched') return { text: 'Launched', ok: true };
  if (l.status === 'Skipped') return { text: 'Skipped', ok: false };
  if (l.needsClip) return { text: 'Needs a clip', ok: false };
  if (l.status === 'Ready') return { text: 'Shippable now', ok: true };
  return { text: l.status ?? 'Planned', ok: true };
}

// ── Ramble helpers (the Ramble board reuses them) ─────────────────────────
/** m:ss */
export function clock(sec: number | null | undefined) {
  let s = Math.max(0, Math.round(sec ?? 0));
  return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
}
/** 00:08 */
export function stamp(sec: number | null | undefined) {
  let s = Math.max(0, Math.round(sec ?? 0));
  return `${String(Math.floor(s / 60)).padStart(2, '0')}:${String(s % 60).padStart(2, '0')}`;
}
/** A fixed waveform (no audio is stored): n bar heights in percent. */
export function waveHeights(n: number) {
  let out: number[] = [];
  for (let i = 0; i < n; i++) {
    let x = i / n;
    let a =
      0.18 +
      0.82 *
        Math.abs(Math.sin(x * 23.1) * Math.cos(x * 7.3 + 1.1)) *
        (0.55 + 0.45 * Math.sin(x * 3.1 + 0.4));
    out.push(Math.max(8, Math.round(a * 100)));
  }
  return out;
}
/** The transcript's [[n|text]] spans, split into plain and picked-up pieces. */
export function transcriptParts(
  text: string | null | undefined,
): { text: string; n: number | null }[] {
  let src = String(text ?? '');
  let out: { text: string; n: number | null }[] = [];
  let re = /\[\[(\d+)\|([\s\S]*?)\]\]/g;
  let last = 0;
  let m: RegExpExecArray | null;
  while ((m = re.exec(src))) {
    if (m.index > last) out.push({ text: src.slice(last, m.index), n: null });
    out.push({ text: m[2], n: Number(m[1]) });
    last = m.index + m[0].length;
  }
  if (last < src.length) out.push({ text: src.slice(last), n: null });
  return out;
}
/** The ramble's ideas in the order they were said, numbered 1… */
export function rambleIdeas(
  r: Ramble | null | undefined,
): { idea: Idea; n: number }[] {
  let list = ((r?.ideas ?? []) as Idea[]).filter(Boolean);
  return [...list]
    .sort((a, b) => (a.atSecond ?? 0) - (b.atSecond ?? 0))
    .map((idea, i) => ({ idea, n: i + 1 }));
}

// ════════════════════════════════════════════════════════════════════════════
// Shipped: a ledger row
// ════════════════════════════════════════════════════════════════════════════

class ShippedBase extends Component<typeof Shipped> {
  get day() {
    let p = dayParts(this.args.model.shippedOn);
    return p.dom ? `${p.mon} ${p.dom}` : 'UNDATED';
  }
  get statusText() {
    let s = this.args.model.status ?? 'Ready';
    if (s === 'Rerun' && this.args.model.summary)
      return String(this.args.model.summary).replace(/\.$/, '');
    return s;
  }
  get ok() {
    let s = this.args.model.status ?? 'Ready';
    return s === 'Ready' || s === 'Said';
  }
  get sig() {
    return shippedSignal(this.args.model as Shipped);
  }
}

class ShippedEmbedded extends ShippedBase {
  <template>
    <div class='row'>
      <span class='day'>{{this.day}}</span>
      <span class='t'><b>{{@model.title}}</b>{{#if @model.ref}}
          ·
          {{@model.ref}}{{/if}}</span>
      <span class='st {{if this.ok "ok" "warn"}}'>{{unless
          this.ok
          '⚠ '
        }}{{this.statusText}}</span>
      <span class='sg'><SignalChip @signal={{this.sig}} /></span>
    </div>
    <style scoped>
      .row {
        display: grid;
        grid-template-columns: 64px minmax(0, 1fr) auto 84px;
        gap: 12px;
        align-items: center;
        padding: 10px 12px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        font-size: 14px;
        height: 100%;
        box-sizing: border-box;
      }
      .day,
      .st {
        font: 500 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
      }
      .st {
        justify-self: end;
      }
      .sg {
        display: flex;
      }
      .t {
        color: var(--fw-muted, #5f5d57);
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .t b {
        font-weight: 600;
        color: var(--fw-ink, #131416);
      }
      .ok {
        color: var(--fw-ink, #131416);
      }
      .warn {
        color: var(--fw-ink, #131416);
      }
    </style>
  </template>
}

class ShippedIsolated extends ShippedBase {
  <template>
    <article class='ledger'>
      <span class='eyebrow'>Shipped ·
        {{@model.kind}}{{#if @model.tier}} · tier {{@model.tier}}{{/if}}</span>
      <h2>{{@model.title}}</h2>
      <span class='sig'><SignalChip @signal={{this.sig}} @show='why' /></span>
      <dl>
        <div><dt>Shipped</dt><dd>{{this.day}}</dd></div>
        <div><dt>Source</dt><dd>{{#if @model.refUrl}}<a
                href={{@model.refUrl}}
                target='_blank'
                rel='noopener noreferrer'
              >{{@model.ref}}</a>{{else}}{{if
                @model.ref
                @model.ref
                '—'
              }}{{/if}}</dd></div>
        <div><dt>Status</dt><dd class={{if this.ok 'ok' 'warn'}}>{{unless
              this.ok
              '⚠ '
            }}{{this.statusText}}</dd></div>
      </dl>
      {{#if @model.summary}}<p class='say'>{{@model.summary}}</p>{{/if}}
    </article>
    <style scoped>
      .ledger {
        max-width: 640px;
        margin: 0 auto;
        padding: 28px 32px;
        display: flex;
        flex-direction: column;
        gap: 14px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .eyebrow,
      dt {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h2 {
        margin: 0;
        font: 500 24px/1.2 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      dl {
        margin: 0;
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(140px, 1fr));
        gap: 10px;
        padding: 12px 0;
        border-top: 1px solid var(--fw-line, #deddd7);
        border-bottom: 1px solid var(--fw-line, #deddd7);
      }
      dd {
        margin: 2px 0 0;
        font: 500 13px var(--fw-mono, monospace);
      }
      .say {
        margin: 0;
        font-size: 15px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .ok {
        color: var(--fw-ink, #131416);
      }
      .warn {
        color: var(--fw-ink, #131416);
      }
    </style>
  </template>
}

export class Shipped extends CardDef {
  static displayName = 'Shipped';
  @field title = contains(StringField);
  /** PR #6624, skills #183, realm notes … */
  @field ref = contains(StringField);
  @field refUrl = contains(UrlField);
  /** YYYY-MM-DD. */
  @field shippedOn = contains(StringField);
  @field kind = contains(ShipKindField);
  @field tier = contains(NumberField);
  @field status = contains(ShipStatusField);
  @field summary = contains(TextAreaField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Shipped) {
      return this.title ?? 'Shipped';
    },
  });
  @operation static setStatus = {
    base: 'transform',
    params: { status: StringField },
    transformations: bxl`
      assert(["Candidate", "Ready", "Needs clip", "Rerun", "Said", "Skipped"] | any(. == params("status")); "Unknown status.");
      .status = params("status");
    `,
  } satisfies OperationDeclaration;
  /** The Ship feed's daily triage: keep a candidate (Ready, with its kind and tier) or skip it. */
  @operation static triage = {
    base: 'transform',
    params: {
      status: StringField,
      kind: StringField,
      tier: NumberField,
      summary: StringField,
    },
    transformations: bxl`
      assert(["Ready", "Skipped"] | any(. == params("status")); "Ready or Skipped.");
      .status = params("status");
      .kind = params("kind");
      .tier = params("tier");
      .summary = params("summary");
    `,
  } satisfies OperationDeclaration;
  static embedded = ShippedEmbedded;
  static fitted = ShippedEmbedded;
  static isolated = ShippedIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// Launch (one a day): a desk calendar
// ════════════════════════════════════════════════════════════════════════════

/**
 * The day tile. The Daily board passes the day of the slot it sits in, so a launch
 * mid-swap shows the day it is moving to before the write lands.
 */
interface TileSignature {
  Args: { launch: Launch; day?: string | null };
}
export class LaunchTile extends GlimmerComponent<TileSignature> {
  get d() {
    return dayParts(this.args.day ?? this.args.launch.day);
  }
  get who() {
    return launchWho(this.args.launch);
  }
  get chips() {
    return channelChips(this.args.launch.channels);
  }
  get sig() {
    return launchSignal(this.args.launch);
  }
  <template>
    <span class='tile'>
      <span class='top'>
        <span class='cal' aria-hidden='true'><b>{{this.d.dow}}</b><span
          >{{this.d.dom}}</span></span>
        <span class='kind'>{{@launch.kind}}<br />TIER {{@launch.tier}}</span>
      </span>
      <b class='title'>{{@launch.title}}</b>
      <span class='who'>{{this.who}}</span>
      <span class='bottom'>
        <span class='chips'>{{#each this.chips as |c|}}<span
              title={{c.name}}
            >{{c.code}}</span>{{/each}}</span>
        <SignalChip @signal={{this.sig}} @size='dot' />
      </span>
    </span>
    <style scoped>
      .tile {
        box-sizing: border-box;
        width: 100%;
        min-width: 0;
        height: 100%;
        min-height: 168px;
        padding: 14px;
        display: flex;
        flex-direction: column;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        text-align: left;
        overflow: hidden;
      }
      .top {
        display: flex;
        justify-content: space-between;
        align-items: flex-start;
        gap: 6px;
      }
      .cal {
        flex: none;
        width: 58px;
        height: 62px;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        border: 2px solid var(--fw-ink, #131416);
        border-radius: 7px;
        overflow: hidden;
      }
      .cal b {
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 700 9px/15px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-align: center;
      }
      .cal span {
        flex: 1;
        display: grid;
        place-items: center;
        font: 600 26px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.04em;
      }
      .kind {
        min-width: 0;
        font: 600 9px/1.5 var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        text-align: right;
        overflow-wrap: anywhere;
        color: var(--fw-muted, #5f5d57);
      }
      .title {
        margin-top: auto;
        padding-top: 8px;
        font-size: 14px;
        font-weight: 600;
        line-height: 1.25;
        display: -webkit-box;
        -webkit-line-clamp: 3;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .who {
        font-size: 11px;
        color: var(--fw-muted, #5f5d57);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .bottom {
        margin-top: 8px;
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: 6px;
      }
      .chips {
        display: flex;
        gap: 3px;
        flex-wrap: wrap;
        min-width: 0;
      }
      .chips span {
        min-width: 18px;
        height: 16px;
        padding: 0 3px;
        box-sizing: border-box;
        display: inline-grid;
        place-items: center;
        border-radius: 3px;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 700 8px var(--fw-mono, monospace);
      }
    </style>
  </template>
}

class LaunchBase extends Component<typeof Launch> {
  get d() {
    return dayParts(this.args.model.day);
  }
  get who() {
    return launchWho(this.args.model as Launch);
  }
  get chips() {
    return channelChips(this.args.model.channels);
  }
  get ready() {
    return launchReady(this.args.model as Launch);
  }
  get sig() {
    return launchSignal(this.args.model as Launch);
  }
  get say() {
    return (this.args.model.shipped as Shipped | undefined)?.summary ?? '';
  }
  get source() {
    let s = this.args.model.shipped as Shipped | undefined;
    if (!s) return '';
    let p = dayParts(s.shippedOn);
    return [s.ref, p.dom ? `${p.mon} ${p.dom}` : '']
      .filter(Boolean)
      .join(' · ');
  }
}

class LaunchFitted extends LaunchBase {
  get launch() {
    return this.args.model as Launch;
  }
  <template><LaunchTile @launch={{this.launch}} /></template>
}

class LaunchEmbedded extends LaunchBase {
  <template>
    <article class='launch'>
      <span class='cal' aria-hidden='true'><b>{{this.d.dow}}</b><span
        >{{this.d.dom}}</span></span>
      <div class='body'>
        <div class='head'>
          <span class='eyebrow'>{{@model.kind}}
            · tier
            {{@model.tier}}
            <SignalChip @signal={{this.sig}} /></span>
          <b class='title'>{{@model.title}}</b>
        </div>
        <div class='cells'>{{#each this.chips as |c|}}<span
            >{{c.label}}</span>{{/each}}</div>
        {{#if this.say}}<p class='say'>{{this.say}}</p>{{/if}}
        {{#if @model.note}}<p class='fmt'>{{@model.note}}</p>{{/if}}
        <span class='foot'>{{this.who}}
          ·
          <span class={{if this.ready.ok 'ok' 'warn'}}>{{unless
              this.ready.ok
              '⚠ '
            }}{{this.ready.text}}</span></span>
      </div>
    </article>
    <style scoped>
      .launch {
        box-sizing: border-box;
        display: flex;
        gap: 14px;
        align-items: flex-start;
        padding: 14px 16px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        height: 100%;
      }
      .cal {
        flex: none;
        width: 56px;
        height: 60px;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        border: 2px solid var(--fw-ink, #131416);
        border-radius: 7px;
        overflow: hidden;
      }
      .cal b {
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 700 8px/14px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-align: center;
      }
      .cal span {
        flex: 1;
        display: grid;
        place-items: center;
        font: 600 24px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.04em;
      }
      .body {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .head {
        display: flex;
        flex-direction: column;
        gap: 2px;
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .title {
        font-size: 15px;
        font-weight: 600;
      }
      .cells {
        display: flex;
        flex-wrap: wrap;
        gap: 4px;
      }
      .cells span {
        flex: 1 1 72px;
        height: 24px;
        padding: 0 6px;
        box-sizing: border-box;
        display: inline-grid;
        place-items: center;
        border: 1.5px solid var(--fw-ink, #131416);
        border-radius: 5px;
        font: 600 10px var(--fw-sans, sans-serif);
        white-space: nowrap;
      }
      .say,
      .fmt {
        margin: 0;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .fmt {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .foot {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .foot .ok {
        color: var(--fw-ink, #131416);
        text-transform: uppercase;
      }
      .foot .warn {
        color: var(--fw-ink, #131416);
        text-transform: uppercase;
      }
    </style>
  </template>
}

class LaunchIsolated extends LaunchBase {
  get week() {
    let i = ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'].indexOf(
      this.d.dow,
    );
    return ['M', 'T', 'W', 'T', 'F', 'S', 'S'].map((d, n) => ({
      d,
      k: n < i ? 'past' : n === i ? 'on' : 'next',
    }));
  }
  <template>
    <article class='sheet'>
      <span class='eyebrow'>Daily launch ·
        {{@model.kind}}
        · tier
        {{@model.tier}}</span>
      <span class='sig'><SignalChip @signal={{this.sig}} @show='why' /></span>
      <div class='hero'>
        <span class='cal' aria-hidden='true'><b>{{this.d.dow}}
            ·
            {{this.d.mon}}</b><span>{{this.d.dom}}</span></span>
        <div class='hero-r'>
          <h2>{{@model.title}}</h2>
          <span class='week' aria-hidden='true'>{{#each this.week as |w|}}<span
                class='wk'
              ><i class='w-{{w.k}}'></i>{{w.d}}</span>{{/each}}</span>
        </div>
      </div>
      <div class='cells'>{{#each this.chips as |c|}}<span
          >{{c.label}}</span>{{/each}}</div>
      {{#if this.say}}<section><span class='eyebrow'>What to say</span><p
          >{{this.say}}</p></section>{{/if}}
      {{#if @model.note}}<section><span class='eyebrow'>Format</span><p
          >{{@model.note}}</p></section>{{/if}}
      <dl>
        <div><dt>Who</dt><dd>{{if this.who this.who '—'}}</dd></div>
        <div><dt>Source</dt><dd>{{if this.source this.source '—'}}</dd></div>
        <div><dt>Ready</dt><dd class={{if this.ready.ok 'ok' 'warn'}}>{{unless
              this.ready.ok
              '⚠ '
            }}{{this.ready.text}}</dd></div>
      </dl>
      {{#if @model.draft}}<section><span
            class='eyebrow'
          >Draft</span><@fields.draft @format='embedded' /></section>{{/if}}
    </article>
    <style scoped>
      .sheet {
        max-width: 680px;
        margin: 0 auto;
        padding: 28px 32px 36px;
        display: flex;
        flex-direction: column;
        gap: 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .eyebrow,
      dt {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .hero {
        display: flex;
        gap: 18px;
        align-items: stretch;
      }
      .cal {
        flex: none;
        width: 96px;
        height: 104px;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        border: 2.5px solid var(--fw-ink, #131416);
        border-radius: 10px;
        overflow: hidden;
      }
      .cal b {
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        font: 700 11px/22px var(--fw-mono, monospace);
        letter-spacing: 0.1em;
        text-align: center;
      }
      .cal span {
        flex: 1;
        display: grid;
        place-items: center;
        font: 500 46px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.05em;
      }
      .hero-r {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        justify-content: space-between;
        gap: 10px;
      }
      h2 {
        margin: 0;
        font-size: 22px;
        font-weight: 600;
        line-height: 1.2;
        letter-spacing: -0.015em;
      }
      .week {
        display: flex;
        gap: 5px;
      }
      .wk {
        flex: 1;
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 3px;
        font: 9px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .wk i {
        width: 100%;
        height: 8px;
        box-sizing: border-box;
        border-radius: 3px;
        border: 1.5px solid var(--fw-line-strong, #c9c8c1);
      }
      .wk i.w-past {
        background: var(--fw-line-strong, #c9c8c1);
      }
      .wk i.w-on {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
      }
      .cells {
        display: flex;
        flex-wrap: wrap;
        gap: 6px;
      }
      .cells span {
        flex: 1 1 90px;
        height: 34px;
        box-sizing: border-box;
        display: inline-grid;
        place-items: center;
        border: 2px solid var(--fw-ink, #131416);
        border-radius: 6px;
        background: var(--fw-sunk, #fafaf8);
        font: 600 11px var(--fw-sans, sans-serif);
      }
      section {
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      section p {
        margin: 0;
        font-size: 15px;
        color: var(--fw-ink-2, #3e3d39);
      }
      dl {
        margin: 0;
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(150px, 1fr));
        gap: 10px;
        padding-top: 12px;
        border-top: 1px solid var(--fw-line, #deddd7);
      }
      dd {
        margin: 2px 0 0;
        font: 500 13px var(--fw-mono, monospace);
      }
      .ok {
        color: var(--fw-ink, #131416);
      }
      .warn {
        color: var(--fw-ink, #131416);
      }
    </style>
  </template>
}

export class Launch extends CardDef {
  static displayName = 'Daily launch';
  /** YYYY-MM-DD, the calendar day it launches. */
  @field day = contains(StringField);
  @field title = contains(StringField);
  @field kind = contains(ShipKindField);
  /** 1 headline, 2 notable, 3 small. The tier decides the channels. */
  @field tier = contains(NumberField);
  @field account = linksTo(() => Account);
  @field shape = contains(StringField);
  @field channels = containsMany(StringField);
  @field status = contains(LaunchStatusField);
  @field needsClip = contains(BooleanField);
  @field note = contains(TextAreaField);
  @field shipped = linksTo(() => Shipped);
  @field draft = linksTo(() => PostDraft);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Launch) {
      return `${this.day ?? ''} ${this.title ?? 'Launch'}`.trim();
    },
  });
  /** Move a launch to another day (the week strip's drag and drop). */
  @operation static moveTo = {
    base: 'transform',
    params: { day: StringField },
    transformations: bxl`
      assert(params("day") != null; "Give the day as YYYY-MM-DD.");
      .day = params("day");
    `,
  } satisfies OperationDeclaration;
  /** Take a launch off the week; its shipped item goes back to Shipped (Daily, when another item is dropped on its day). */
  @operation static bench = {
    base: 'transform',
    transformations: bxl`
      assert(.status != "Launched"; "This one already launched.");
      .day = null;
      .status = "Skipped";
    `,
  } satisfies OperationDeclaration;
  static embedded = LaunchEmbedded;
  static fitted = LaunchFitted;
  static isolated = LaunchIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// MorningShow: a video frame with chapter marks
// ════════════════════════════════════════════════════════════════════════════

export class ShowSegment extends FieldDef {
  static displayName = 'Segment';
  @field label = contains(StringField);
  /** e.g. 0:00–10:00 */
  @field span = contains(StringField);
  /** Where its items came from: Pulse, the codebase, open floor. */
  @field source = contains(StringField);
  @field items = containsMany(StringField);
}

export class ShowClip extends FieldDef {
  static displayName = 'Clip';
  @field start = contains(StringField);
  @field end = contains(StringField);
  /** X, Shipped or Mind: which segment it came from. */
  @field segment = contains(StringField);
  @field quote = contains(StringField);
  /** Where it goes: "@christse thesis, quoting the Muse Wonder wave". */
  @field target = contains(StringField);
  @field channels = containsMany(StringField);
  @field status = contains(StringField);
  @field draft = linksTo(() => PostDraft);
}

/** The thumbnail: a screen share with the host in the corner. */
export const ShowFrame: TOC<{ Args: { slot?: string } }> = <template>
  <span class='frame' aria-hidden='true'>
    <span class='screen'><i></i><i></i><i></i></span>
    <span class='person'></span>
    {{#if @slot}}<span class='time'>{{@slot}}</span>{{/if}}
  </span>
  <style scoped>
    .frame {
      position: relative;
      display: block;
      aspect-ratio: 16 / 9;
      border-radius: 6px;
      background: var(--fw-ink, #131416);
      overflow: hidden;
    }
    .screen {
      position: absolute;
      inset: 14% 34% 18% 6%;
      display: flex;
      flex-direction: column;
      gap: 12%;
      padding: 6%;
      box-sizing: border-box;
      background: var(--fw-panel, #fff);
      border-radius: 2px;
    }
    .screen i {
      height: 10%;
      border-radius: 1px;
      background: var(--fw-line-strong, #c9c8c1);
    }
    .screen i:first-child {
      width: 60%;
      background: var(--fw-ink, #131416);
    }
    .person {
      position: absolute;
      right: 7%;
      bottom: 0;
      width: 22%;
      height: 58%;
      border-radius: 50% 50% 0 0;
      background: var(--fw-line-strong, #c9c8c1);
    }
    .time {
      position: absolute;
      right: 4px;
      top: 3px;
      font: 600 7px var(--fw-mono, monospace);
      color: var(--fw-panel, #fff);
    }
  </style>
</template>;

class ShowBase extends Component<typeof MorningShow> {
  get chapters() {
    return (this.args.model.segments ?? []).filter(Boolean);
  }
  get time() {
    return String(this.args.model.slot ?? '')
      .split('·')[0]
      .trim();
  }
}

class ShowEmbedded extends ShowBase {
  <template>
    <article class='strip'>
      <span class='thumb'><ShowFrame @slot={{this.time}} /></span>
      <span class='meta'>
        <b>{{@model.title}}</b>
        <span class='chap' aria-hidden='true'>{{#each this.chapters as |_c|}}<i
            ></i>{{/each}}</span>
        <span class='st'>{{@model.status}} · {{@model.visibility}}</span>
      </span>
    </article>
    <style scoped>
      .strip {
        box-sizing: border-box;
        display: grid;
        grid-template-columns: 88px minmax(0, 1fr);
        gap: 12px;
        align-items: center;
        padding: 6px 14px 6px 6px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        height: 100%;
      }
      .meta {
        display: flex;
        flex-direction: column;
        gap: 5px;
        min-width: 0;
      }
      .meta b {
        font-size: 13px;
        font-weight: 600;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .chap {
        display: flex;
        gap: 4px;
      }
      .chap i {
        flex: 1;
        height: 3px;
        border-radius: 2px;
        background: var(--fw-ink, #131416);
      }
      .st {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
        text-transform: uppercase;
      }
    </style>
  </template>
}

class ShowIsolated extends ShowBase {
  get clips() {
    return (this.args.model.clips ?? []).filter(Boolean);
  }
  <template>
    <article class='sheet'>
      <span class='eyebrow'>The morning show ·
        {{@model.slot}}
        ·
        {{@model.visibility}}</span>
      <div class='hero'>
        <span class='thumb'><ShowFrame @slot={{this.time}} /></span>
        <div>
          <h2>{{@model.title}}</h2>
          <span class='st'>{{@model.status}}</span>
          {{#if @model.videoUrl}}<a
              href={{@model.videoUrl}}
              target='_blank'
              rel='noopener noreferrer'
            >Watch</a>{{/if}}
        </div>
      </div>
      <ol class='segs'>
        {{#each this.chapters as |s|}}
          <li>
            <span class='eyebrow'>{{s.span}} · {{s.source}}</span>
            <b>{{s.label}}</b>
            <ul>{{#each s.items as |it|}}<li>{{it}}</li>{{/each}}</ul>
          </li>
        {{/each}}
      </ol>
      {{#if this.clips.length}}
        <section>
          <span class='eyebrow'>Clips</span>
          {{#each this.clips as |c|}}
            <div class='clip'><span class='ts'>{{c.start}}–{{c.end}}</span><span
              >“{{c.quote}}”<br /><b>→ {{c.target}}</b></span></div>
          {{/each}}
        </section>
      {{/if}}
    </article>
    <style scoped>
      .sheet {
        max-width: 760px;
        margin: 0 auto;
        padding: 28px 32px 36px;
        display: flex;
        flex-direction: column;
        gap: 18px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .eyebrow,
      .st {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .hero {
        display: grid;
        grid-template-columns: 200px minmax(0, 1fr);
        gap: 18px;
        align-items: center;
      }
      h2 {
        margin: 0 0 6px;
        font: 500 24px/1.2 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .segs {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(200px, 1fr));
        gap: 10px;
      }
      .segs > li {
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding: 14px;
        border-radius: 12px;
        border: 1px solid var(--fw-line, #deddd7);
        background: var(--fw-sunk, #fafaf8);
      }
      .segs ul {
        margin: 0;
        padding-left: 16px;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      section {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .clip {
        display: grid;
        grid-template-columns: 104px minmax(0, 1fr);
        gap: 12px;
        font-size: 14px;
        color: var(--fw-muted, #5f5d57);
        padding: 8px 0;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .clip b {
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      .ts {
        font: 500 13px var(--fw-mono, monospace);
        color: var(--fw-ink, #131416);
      }
      @container (max-width: 520px) {
        .hero {
          grid-template-columns: minmax(0, 1fr);
        }
      }
    </style>
  </template>
}

export class MorningShow extends CardDef {
  static displayName = 'Morning show';
  @field day = contains(StringField);
  @field title = contains(StringField);
  /** "8:30 AM · ~30 min" */
  @field slot = contains(StringField);
  @field visibility = contains(StringField);
  /** Planned, Recorded, Transcribed, Clipped */
  @field status = contains(StringField);
  @field videoUrl = contains(UrlField);
  @field segments = containsMany(ShowSegment);
  @field clips = containsMany(ShowClip);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: MorningShow) {
      return this.title ?? 'Morning show';
    },
  });
  @operation static setVisibility = {
    base: 'transform',
    params: { visibility: StringField },
    transformations: bxl`
      assert(["Private", "Public"] | any(. == params("visibility")); "Private or Public.");
      .visibility = params("visibility");
    `,
  } satisfies OperationDeclaration;
  static embedded = ShowEmbedded;
  static fitted = ShowEmbedded;
  static isolated = ShowIsolated;
}

// ════════════════════════════════════════════════════════════════════════════
// Ramble: a waveform with pins
// ════════════════════════════════════════════════════════════════════════════

class RambleBase extends Component<typeof Ramble> {
  bars = (n: number) => waveHeights(n).map((h) => htmlSafe(`height:${h}%`));
  get pins() {
    let dur = this.args.model.durationSec || 1;
    return rambleIdeas(this.args.model as Ramble)
      .filter((x) => x.idea.atSecond != null)
      .map((x) => ({
        n: x.n,
        on: x.idea?.status === 'Accepted',
        style: htmlSafe(
          `left:${Math.min(100, ((x.idea.atSecond ?? 0) / dur) * 100).toFixed(1)}%`,
        ),
      }));
  }
  get len() {
    return clock(this.args.model.durationSec);
  }
  get lenLong() {
    let s = Math.round(this.args.model.durationSec ?? 0);
    return `${Math.floor(s / 60)} min ${s % 60} s`;
  }
  get ideasN() {
    return rambleIdeas(this.args.model as Ramble).length;
  }
  get accN() {
    return rambleIdeas(this.args.model as Ramble).filter(
      (x) => x.idea?.status === 'Accepted',
    ).length;
  }
  get ideaRows() {
    return rambleIdeas(this.args.model as Ramble).map((x) => ({
      n: x.n,
      quote: x.idea?.quote ?? '',
      status: x.idea?.status ?? 'Heard',
      sig: ideaSignal(x.idea ?? {}),
    }));
  }
}

class RambleEmbedded extends RambleBase {
  <template>
    <article class='memo'>
      <span class='play' aria-hidden='true'></span>
      <div class='body'>
        <div class='top'>
          <b>{{@model.title}}</b>
          <span class='meta'>{{#if @model.isSample}}SAMPLE · {{/if}}{{this.len}}
            ·
            {{this.ideasN}}
            IDEAS ·
            {{this.accN}}
            ACCEPTED</span>
        </div>
        <div class='wave' aria-hidden='true'>
          {{#each (this.bars 60) as |b|}}<i style={{b}}></i>{{/each}}
          {{#each this.pins as |p|}}<b
              class='pin {{if p.on "on"}}'
              style={{p.style}}
            ></b>{{/each}}
        </div>
      </div>
    </article>
    <style scoped>
      .memo {
        box-sizing: border-box;
        display: flex;
        gap: 14px;
        align-items: flex-start;
        padding: 14px 18px 14px 14px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
        height: 100%;
      }
      .play {
        flex: none;
        width: 44px;
        height: 44px;
        border-radius: 50%;
        background: var(--fw-ink, #131416);
        position: relative;
      }
      .play::after {
        content: '';
        position: absolute;
        left: 17px;
        top: 14px;
        border-left: 13px solid var(--fw-panel, #fff);
        border-top: 8px solid transparent;
        border-bottom: 8px solid transparent;
      }
      .body {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .top {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: baseline;
        gap: 4px 8px;
      }
      .top b {
        font-size: 15px;
        font-weight: 600;
      }
      .meta {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .wave {
        position: relative;
        height: 34px;
        display: flex;
        align-items: center;
        gap: 1.5px;
      }
      .wave i {
        flex: 1;
        min-width: 1px;
        border-radius: 2px;
        background: var(--fw-ink, #131416);
      }
      .pin {
        position: absolute;
        top: -6px;
        width: 8px;
        height: 8px;
        margin-left: -4px;
        box-sizing: border-box;
        border-radius: 50%;
        background: var(--fw-panel, #fff);
        border: 1.5px solid var(--fw-ink, #131416);
      }
      .pin.on {
        background: var(--fw-ink, #131416);
        box-shadow: 0 0 0 2px var(--fw-panel, #fff);
      }
    </style>
  </template>
}

class RambleIsolated extends RambleBase {
  <template>
    <article class='sheet'>
      <span class='eyebrow'>Ramble · voice memo{{#if @model.isSample}}
          · sample{{/if}}
        ·
        {{this.lenLong}}</span>
      <h2>{{@model.title}}</h2>
      <div class='player'>
        <span class='play' aria-hidden='true'></span>
        <div class='track'>
          <div class='wave' aria-hidden='true'>
            {{#each (this.bars 60) as |b|}}<i style={{b}}></i>{{/each}}
            {{#each this.pins as |p|}}<b
                class='pin {{if p.on "on"}}'
                style={{p.style}}
              ></b>{{/each}}
          </div>
          <span class='ends'><span>0:00</span><span>{{this.len}}</span></span>
        </div>
      </div>
      <span class='legend'><span><i class='on'></i>accepted idea</span><span><i
          ></i>heard, not yet acted on</span></span>
      {{#if @model.isSample}}<p class='note'>A sample ramble: there is no
          recording behind it. It shows how Claude marks ideas worth acting on.</p>{{/if}}
      <section>
        <span class='eyebrow'>Ideas ·
          {{this.ideasN}}
          heard,
          {{this.accN}}
          accepted</span>
        <ol class='ilist'>
          {{#each this.ideaRows as |x|}}
            <li><span class='n'>{{x.n}}</span><span
                class='iq'
              >{{x.quote}}</span><SignalChip @signal={{x.sig}} /><span
                class='ist'
              >{{x.status}}</span></li>
          {{/each}}
        </ol>
      </section>
    </article>
    <style scoped>
      .sheet {
        max-width: 680px;
        margin: 0 auto;
        padding: 28px 32px 36px;
        display: flex;
        flex-direction: column;
        gap: 16px;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font-family: var(--fw-sans, sans-serif);
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h2 {
        margin: 0;
        font-size: 24px;
        font-weight: 600;
        letter-spacing: -0.015em;
      }
      .player {
        display: flex;
        align-items: center;
        gap: 14px;
        padding: 14px 16px 14px 14px;
        border-radius: 999px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .play {
        flex: none;
        width: 52px;
        height: 52px;
        border-radius: 50%;
        background: var(--fw-ink, #131416);
        position: relative;
      }
      .play::after {
        content: '';
        position: absolute;
        left: 20px;
        top: 16px;
        border-left: 16px solid var(--fw-panel, #fff);
        border-top: 10px solid transparent;
        border-bottom: 10px solid transparent;
      }
      .track {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .wave {
        position: relative;
        height: 48px;
        display: flex;
        align-items: center;
        gap: 2px;
      }
      .wave i {
        flex: 1;
        min-width: 1px;
        border-radius: 2px;
        background: var(--fw-ink, #131416);
      }
      .pin {
        position: absolute;
        top: -7px;
        width: 10px;
        height: 10px;
        margin-left: -5px;
        box-sizing: border-box;
        border-radius: 50%;
        background: var(--fw-panel, #fff);
        border: 1.5px solid var(--fw-ink, #131416);
      }
      .pin.on {
        background: var(--fw-ink, #131416);
        box-shadow: 0 0 0 2px var(--fw-panel, #fff);
      }
      .ends {
        display: flex;
        justify-content: space-between;
        font: 9px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .legend {
        display: flex;
        flex-wrap: wrap;
        gap: 16px;
        font-size: 12px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .legend span {
        display: inline-flex;
        align-items: center;
        gap: 6px;
      }
      .legend i {
        width: 9px;
        height: 9px;
        box-sizing: border-box;
        border-radius: 50%;
        border: 1.5px solid var(--fw-ink, #131416);
      }
      .legend i.on {
        background: var(--fw-ink, #131416);
      }
      .ilist {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
      }
      .ilist li {
        display: grid;
        grid-template-columns: 22px minmax(0, 1fr) auto auto;
        gap: 10px;
        align-items: baseline;
        padding: 8px 0;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
        font-size: 14px;
      }
      .ilist .n {
        font: 600 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .ilist .ist {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .note {
        margin: 0;
        padding: 10px 12px;
        border-radius: 10px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-ink, #131416);
        font-size: 13px;
      }
      section {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
    </style>
  </template>
}

export class Ramble extends CardDef {
  static displayName = 'Ramble';
  @field title = contains(StringField);
  @field recordedAt = contains(DateTimeField);
  @field durationSec = contains(NumberField);
  /** The transcript. Spans Claude picked up are marked [[n|text]] with the idea's number. */
  @field transcript = contains(TextAreaField);
  @field isSample = contains(BooleanField);
  @field ideas = linksToMany(() => Idea);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Ramble) {
      return this.title ?? `Ramble ${dayTime(this.recordedAt)}`;
    },
  });
  static embedded = RambleEmbedded;
  static fitted = RambleEmbedded;
  static isolated = RambleIsolated;
}
