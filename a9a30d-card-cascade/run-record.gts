// One run of a Card Cascade board: how long each step took and what its AI
// calls cost, so a slow or expensive step stands out and two runs can be
// compared. The board saves one of these at the end of every ▶ Run and links
// the newest from its `lastRun`; each record links the run before it.
import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
  FileDef,
} from '@cardstack/base/card-api';
import { CardCascade } from './card-cascade';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import DateTimeField from '@cardstack/base/datetime';
import enumField from '@cardstack/base/enum';
import TimerIcon from '@cardstack/boxel-icons/timer';

/** One card's turn in a run (a card in a loop has one per round). */
export class RunStep extends FieldDef {
  static displayName = 'Run step';
  /** the board node's key, so the same step can be matched across runs */
  @field key = contains(StringField);
  @field title = contains(StringField);
  @field round = contains(NumberField);
  /** the card's own work, AI calls included (seconds) */
  @field work = contains(NumberField);
  /** saving the card to the workspace (seconds) */
  @field save = contains(NumberField);
  /** the board's pacing: wires animating, captions read out (seconds) */
  @field show = contains(NumberField);
  /** waiting for a person to decide at a Checkpoint (seconds) */
  @field wait = contains(NumberField);
  /** the cards and files this step left in the workspace (side products) */
  @field madeCards = linksToMany(CardDef);
  @field madeFiles = linksToMany(FileDef);
  /** older runs (and anything that couldn't be opened): paths, one per line */
  @field made = contains(TextAreaField);
  @field calls = contains(NumberField);
  @field tokensIn = contains(NumberField);
  @field tokensOut = contains(NumberField);
  /** what the AI provider charged, in US dollars */
  @field cost = contains(NumberField);
  @field models = contains(StringField);
  /** the card was set to Skip: it kept its last result */
  @field skipped = contains(BooleanField);
}

export const OUTCOMES = ['finished', 'stopped', 'failed', 'held'];

type Row = {
  label: string;
  work: number;
  save: number;
  show: number;
  tokens: number;
  cost: number;
  calls: number;
  models: string;
  share: string;
  bar: string;
  was: string;
  skipped: boolean;
};

// a file or card id, short: the part after the workspace's top folder
const shortOf = (id: unknown) =>
  String(id ?? '')
    .replace(/^https?:\/\/[^/]+\/[^/]+\/[^/]+\//, '')
    .replace(/\.json$/, '');
const secs = (n: number) =>
  n >= 60
    ? `${Math.floor(n / 60)}m ${Math.round(n % 60)}s`
    : `${n.toFixed(1)}s`;
const tok = (n: number) =>
  n >= 1000 ? `${(n / 1000).toFixed(n >= 10000 ? 0 : 1)}k` : String(n);
const usd = (n: number) =>
  n > 0 ? `$${n < 0.01 ? n.toFixed(4) : n.toFixed(2)}` : '';
const sum = (steps: RunStep[], f: (s: RunStep) => number) =>
  steps.reduce((t, s) => t + (f(s) || 0), 0);

class RunView extends Component<typeof CascadeRun> {
  get steps() {
    return (this.args.model?.steps ?? []).filter(Boolean) as RunStep[];
  }
  get work() {
    return sum(this.steps, (s) => s.work ?? 0);
  }
  get total() {
    return this.args.model?.seconds ?? 0;
  }
  get tokens() {
    return sum(this.steps, (s) => (s.tokensIn ?? 0) + (s.tokensOut ?? 0));
  }
  get cost() {
    return sum(this.steps, (s) => s.cost ?? 0);
  }
  get previous() {
    return (this.args.model?.previous?.steps ?? []).filter(
      Boolean,
    ) as RunStep[];
  }
  get totalText() {
    return secs(this.total);
  }
  get workText() {
    return secs(this.work);
  }
  get waited() {
    return sum(this.steps, (s) => s.wait ?? 0);
  }
  // side products: what each step left in the workspace
  get leftBehind() {
    return this.steps
      .map((s) => ({
        title:
          (s.title || s.key || '?') +
          ((s.round ?? 1) > 1 ? ` · round ${s.round}` : ''),
        files: [
          ...(s.madeCards ?? []).filter(Boolean).map((c) => shortOf(c.id)),
          ...(s.madeFiles ?? [])
            .filter(Boolean)
            .map((f) => shortOf((f as any).id ?? (f as any).url)),
          ...String(s.made ?? '')
            .split('\n')
            .filter(Boolean),
        ],
      }))
      .filter((s) => s.files.length);
  }
  get waitText() {
    return secs(this.waited);
  }
  get tokenText() {
    return this.tokens ? tok(this.tokens) : '—';
  }
  get costText() {
    return usd(this.cost) || '—';
  }
  get startedText() {
    const d = this.args.model?.startedAt;
    return d ? new Date(d as any).toLocaleString() : '';
  }
  // one row per step, slowest first; a looped step's rounds are summed
  get rows(): Row[] {
    const by = new Map<string, RunStep[]>();
    for (const s of this.steps) {
      const k = s.key || s.title || '?';
      by.set(k, [...(by.get(k) ?? []), s]);
    }
    const was = new Map<string, number>();
    for (const s of this.previous) {
      const k = s.key || s.title || '?';
      was.set(k, (was.get(k) ?? 0) + (s.work ?? 0) + (s.save ?? 0));
    }
    const max = Math.max(
      0.001,
      ...[...by.values()].map((l) =>
        sum(l, (s) => (s.work ?? 0) + (s.save ?? 0)),
      ),
    );
    const busy = Math.max(
      0.001,
      sum(this.steps, (s) => (s.work ?? 0) + (s.save ?? 0)),
    );
    return [...by.entries()]
      .map(([k, l]) => {
        const work = sum(l, (s) => s.work ?? 0);
        const save = sum(l, (s) => s.save ?? 0);
        const before = was.get(k);
        const delta = before === undefined ? null : work + save - before;
        return {
          label:
            (l[0]?.title || k) + (l.length > 1 ? ` ×${l.length} rounds` : ''),
          work,
          save,
          show: sum(l, (s) => s.show ?? 0),
          tokens: sum(l, (s) => (s.tokensIn ?? 0) + (s.tokensOut ?? 0)),
          cost: sum(l, (s) => s.cost ?? 0),
          calls: sum(l, (s) => s.calls ?? 0),
          models: [
            ...new Set(
              l.flatMap((s) => (s.models ?? '').split(', ')).filter(Boolean),
            ),
          ].join(', '),
          skipped: l.every((s) => s.skipped),
          share: `${Math.round(((work + save) / busy) * 100)}%`,
          bar: `width:${Math.max(2, Math.round(((work + save) / max) * 100))}%`,
          was:
            delta === null || Math.abs(delta) < 0.5
              ? ''
              : `${delta > 0 ? '+' : '−'}${secs(Math.abs(delta))} vs last run`,
        };
      })
      .sort((a, b) => b.work + b.save - (a.work + a.save));
  }
  fmtSecs = (n: number) => secs(n);
  fmtTok = (n: number) => (n ? tok(n) : '—');
  fmtUsd = (n: number) => usd(n) || '—';

  <template>
    <article class='run'>
      <header>
        <p class='eyebrow'>Run of
          {{if @model.board.cardTitle @model.board.cardTitle 'a board'}}
          ·
          {{@model.outcome}}</p>
        <h1>{{this.totalText}}</h1>
        <p class='when'>{{this.startedText}}</p>
      </header>
      <dl class='totals'>
        <div><dt>Doing work</dt><dd>{{this.workText}}</dd></div>
        <div><dt>Tokens</dt><dd>{{this.tokenText}}</dd></div>
        <div><dt>AI cost</dt><dd>{{this.costText}}</dd></div>
        {{#if this.waited}}
          <div><dt>Waiting for people</dt><dd>{{this.waitText}}</dd></div>
        {{/if}}
      </dl>
      <p class='how'>Work is each card’s own job (its AI calls included) plus
        saving it. The rest of the run is the board’s pacing: wires animating
        and captions being read out.</p>
      <table>
        <thead><tr><th>Step</th><th class='bar-h'></th><th>Work</th><th
            >Save</th><th>Tokens</th><th>Cost</th></tr></thead>
        <tbody>
          {{#each this.rows as |r|}}
            <tr>
              <td><strong>{{r.label}}</strong>
                {{#if r.models}}<small>{{r.calls}}
                    AI call{{if (this.many r.calls) 's'}}
                    ·
                    {{r.models}}</small>{{/if}}
                {{#if r.skipped}}<small>⤼ skipped: kept its last result</small>{{/if}}
                {{#if r.was}}<small class='was'>{{r.was}}</small>{{/if}}</td>
              <td class='bar-c'><span class='bar' style={{r.bar}}></span><small
                >{{r.share}}</small></td>
              <td>{{this.fmtSecs r.work}}</td>
              <td>{{this.fmtSecs r.save}}</td>
              <td>{{this.fmtTok r.tokens}}</td>
              <td>{{this.fmtUsd r.cost}}</td>
            </tr>
          {{else}}
            <tr><td colspan='6'>No steps ran.</td></tr>
          {{/each}}
        </tbody>
      </table>
      {{#if this.leftBehind.length}}
        <section class='made'>
          <h2>Left behind</h2>
          <p class='how'>Files the steps made in the workspace, besides filling
            in their own fields.</p>
          <ul>
            {{#each this.leftBehind as |m|}}
              <li><strong>{{m.title}}</strong>
                {{#each m.files as |f|}}<code>{{f}}</code> {{/each}}</li>
            {{/each}}
          </ul>
        </section>
      {{/if}}
    </article>
    <style scoped>
      .made h2 {
        margin: 24px 0 4px;
        font-size: 16px;
      }
      .made ul {
        margin: 8px 0 0;
        padding-left: 18px;
        font-size: 13px;
        line-height: 1.7;
      }
      .made code {
        font-size: 12px;
        margin-right: 6px;
      }
      .run {
        padding: 28px 32px;
        font-family: var(--font-sans, system-ui, sans-serif);
        color: var(--foreground, #1b1d21);
        max-width: 960px;
      }
      .eyebrow {
        margin: 0;
        font-size: 12px;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--muted-foreground, #6b7280);
      }
      h1 {
        margin: 4px 0 0;
        font-size: 40px;
        font-variant-numeric: tabular-nums;
      }
      .when {
        margin: 2px 0 0;
        color: var(--muted-foreground, #6b7280);
        font-size: 13px;
      }
      .totals {
        display: flex;
        gap: 32px;
        margin: 20px 0 8px;
      }
      .totals dt {
        font-size: 12px;
        color: var(--muted-foreground, #6b7280);
      }
      .totals dd {
        margin: 0;
        font-size: 20px;
        font-weight: 600;
        font-variant-numeric: tabular-nums;
      }
      .how {
        max-width: 62ch;
        font-size: 13px;
        color: var(--muted-foreground, #6b7280);
      }
      table {
        width: 100%;
        border-collapse: collapse;
        font-size: 14px;
        font-variant-numeric: tabular-nums;
      }
      th {
        text-align: left;
        font-size: 12px;
        font-weight: 500;
        color: var(--muted-foreground, #6b7280);
        border-bottom: 1px solid var(--border, #e5e7eb);
        padding: 6px 8px;
      }
      td {
        padding: 8px;
        border-bottom: 1px solid var(--border, #eef0f3);
        vertical-align: top;
      }
      td small {
        display: block;
        color: var(--muted-foreground, #6b7280);
        font-size: 12px;
      }
      td small.was {
        color: #b45309;
      }
      .bar-h {
        width: 30%;
      }
      .bar-c {
        width: 30%;
      }
      .bar {
        display: block;
        height: 8px;
        border-radius: 4px;
        background: #f59e0b;
      }
    </style>
  </template>
  many = (n: number) => n !== 1;
}

class RunLine extends Component<typeof CascadeRun> {
  get text() {
    const m = this.args.model;
    const steps = (m?.steps ?? []).filter(Boolean) as RunStep[];
    const tokens = sum(steps, (s) => (s.tokensIn ?? 0) + (s.tokensOut ?? 0));
    const cost = sum(steps, (s) => s.cost ?? 0);
    return [
      secs(m?.seconds ?? 0),
      m?.outcome ?? '',
      tokens ? `${tok(tokens)} tokens` : '',
      usd(cost),
    ]
      .filter(Boolean)
      .join(' · ');
  }
  <template>
    <div class='line'><strong>Run</strong> <span>{{this.text}}</span></div>
    <style scoped>
      .line {
        padding: 10px 12px;
        font-size: 13px;
        font-variant-numeric: tabular-nums;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
    </style>
  </template>
}

export class CascadeRun extends CardDef {
  static displayName = 'Card Cascade run';
  static icon = TimerIcon;
  // always a Card Cascade (a thunk: the board's module imports this one)
  @field board = linksTo(() => CardCascade);
  @field previous = linksTo(() => CascadeRun);
  @field startedAt = contains(DateTimeField);
  @field seconds = contains(NumberField);
  @field outcome = contains(enumField(StringField, { options: OUTCOMES }));
  @field steps = containsMany(RunStep);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: CascadeRun) {
      return `Run · ${secs(this.seconds ?? 0)}`;
    },
  });

  static isolated = RunView;
  // a record, not a form: the step list would otherwise draw an editor per field
  static edit = RunView;
  static embedded = RunLine;
  static fitted = RunLine;
}
