// Ramble: talk, then revise the network. A voice memo's transcript with the ideas Claude picked up
// highlighted and numbered, and a column of those ideas to accept or skip. Accepted ideas move to
// their own group and show on the network below as changes; pending ones show as ghosts.
//
// There is no audio capture in Flywheel: the recorder is the memo's picture (its fixed waveform,
// duration and idea pins), and the ramble on the board is a labelled sample.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { motion, LayoutGroup, spring } from 'glimmer-motion';
import {
  clock,
  stamp,
  waveHeights,
  transcriptParts,
  rambleIdeas,
  type Ramble,
} from '../launch';
import type { Idea, PostDraft } from '../plan';
import type { Account } from '../network';
import type { SectionSignature } from './context';
import { SignalChip } from '../kit/signal-chip';
import { idea as ideaSignal, type Signal } from '../kit/signal';

const SETTLE_MS = 8000;
const CHIP: Record<string, string> = {
  Heard: 'HEARD',
  Accepted: 'ACCEPTED',
  Applied: 'APPLIED',
  Skipped: 'SKIPPED',
};

interface Row {
  id: string;
  idea: Idea;
  n: number;
  status: string;
  chip: string;
  kind: string;
  at: string;
  draft: PostDraft | null;
  target: string;
  glyph: string;
  busy: string;
  sig: Signal;
}

export class RambleSection extends Component<SectionSignature> {
  @tracked statusOverride: Record<string, string> = {};
  @tracked hot: number | null = null;

  get fw() {
    return this.args.fw;
  }
  get ramble(): Ramble | null {
    return this.fw.rambles[0] ?? null;
  }
  statusOf = (i: Idea) => this.statusOverride[i.id] ?? i.status ?? 'Heard';

  get rows(): Row[] {
    return rambleIdeas(this.ramble).map(({ idea, n }) => {
      let status = this.statusOf(idea);
      let kind = String(idea.changeKind ?? 'Change');
      let draft = (idea.targetDraft as PostDraft | undefined) || null;
      return {
        id: idea.id,
        sig: ideaSignal({
          status,
          source: idea.source,
          heardFrom: idea.heardFrom,
        }),
        idea,
        n,
        status,
        chip: CHIP[status] ?? status.toUpperCase(),
        kind: kind.toUpperCase(),
        at: stamp(idea.atSecond),
        draft,
        target: idea.target ?? '',
        glyph:
          kind === 'Add'
            ? '+'
            : kind === 'Replace'
              ? '⇄'
              : kind === 'Evidence'
                ? '§'
                : '✎',
        busy: `idea-${idea.id}`,
      };
    });
  }
  get open() {
    return this.rows.filter((r) => r.status === 'Heard');
  }
  get accepted() {
    return this.rows.filter(
      (r) => r.status === 'Accepted' || r.status === 'Applied',
    );
  }
  get skipped() {
    return this.rows.filter((r) => r.status === 'Skipped');
  }
  get countLine() {
    return `${this.open.length} TO DECIDE · ${this.rows.length} HEARD`;
  }

  // ── recorder ────────────────────────────────────────────────────────────
  get bars() {
    return waveHeights(60).map((h) => htmlSafe(`height:${h}%`));
  }
  get pins() {
    let dur = this.ramble?.durationSec || 1;
    return this.rows
      .filter((r) => r.idea.atSecond != null)
      .map((r) => ({
        n: r.n,
        cls: `pin s-${r.status}`,
        style: htmlSafe(
          `left:${Math.min(100, ((r.idea.atSecond ?? 0) / dur) * 100).toFixed(1)}%`,
        ),
        label: `Idea ${r.n} at ${r.at}, ${r.status.toLowerCase()}`,
      }));
  }
  get clock() {
    return clock(this.ramble?.durationSec);
  }
  get lenLine() {
    let s = Math.round(this.ramble?.durationSec ?? 0);
    return `${this.ramble?.isSample ? 'SAMPLE · ' : ''}${Math.floor(s / 60)} MIN ${s % 60} S`;
  }
  record = () => {
    this.fw.notify(
      'Recording isn’t wired up: Flywheel has no audio capture. The ramble here is a sample of what Claude does with one.',
    );
  };

  // ── transcript ──────────────────────────────────────────────────────────
  get parts() {
    let byN = new Map(this.rows.map((r) => [r.n, r.status]));
    return transcriptParts(this.ramble?.transcript).map((p) => ({
      text: p.text,
      n: p.n,
      cls:
        p.n == null
          ? ''
          : `mark s-${byN.get(p.n) ?? 'Heard'}${this.hot === p.n ? ' is-hot' : ''}`,
    }));
  }
  setHot = (n: number | null) => {
    this.hot = n;
  };

  // ── decisions ───────────────────────────────────────────────────────────
  decide = (name: 'accept' | 'skip' | 'reopen', idea: Idea) => {
    let to =
      name === 'accept' ? 'Accepted' : name === 'skip' ? 'Skipped' : 'Heard';
    let prev = this.statusOverride;
    this.statusOverride = { ...prev, [idea.id]: to };
    let payload = name === 'reopen' ? { note: '' } : { note: '', at: null };
    this.fw.run(
      `idea-${idea.id}`,
      async () => {
        try {
          await (operations(idea) as any)[name](payload);
          setTimeout(() => {
            if (this.statusOverride[idea.id] === to) {
              let o = { ...this.statusOverride };
              delete o[idea.id];
              this.statusOverride = o;
            }
          }, SETTLE_MS);
        } catch (e) {
          this.statusOverride = prev;
          throw e;
        }
      },
      name === 'accept'
        ? 'Accepted. Claude picks it up and revises the drafts it changes; each revision comes back to you for approval.'
        : name === 'skip'
          ? 'Skipped.'
          : 'Reopened.',
    );
  };
  // ── apply ───────────────────────────────────────────────────────────────
  /** Heard and accepted ideas; applying one also accepts it. Skipped and applied ones stay out. */
  get toApply() {
    return this.rows.filter(
      (r) => r.status === 'Heard' || r.status === 'Accepted',
    );
  }
  get applyLabel() {
    let n = this.toApply.length;
    return n
      ? `Apply ${n} change${n === 1 ? '' : 's'} to the board`
      : 'Applied to the board';
  }
  /** Every write Apply makes, decided before it runs (and summarised beside the button). */
  get applyPlan() {
    return this.toApply.map((r) => {
      let note =
        `From the ramble (idea ${r.n}): ${r.idea.proposal ?? r.idea.quote ?? ''}`.trim();
      let d = r.draft;
      if (d && d.status !== 'Posted' && d.status !== 'Dropped')
        return { r, note, revise: d, account: null as Account | null };
      let account =
        String(r.idea.changeKind ?? '') === 'Add'
          ? (this.accountFor(r) ?? null)
          : null;
      return { r, note, revise: null, account };
    });
  }
  get applySummary() {
    let p = this.applyPlan;
    let rev = p.filter((x) => x.revise).length;
    let add = p.filter((x) => x.account).length;
    let parts = [
      rev ? `${rev} draft${rev === 1 ? '' : 's'} to revise` : '',
      add ? `${add} new draft${add === 1 ? '' : 's'}` : '',
    ].filter(Boolean);
    return parts.join(' · ');
  }
  get nothingToApply() {
    return this.toApply.length === 0;
  }
  /** The account an added post goes out on: a handle the idea names, else the founder anchor. */
  accountFor = (r: Row) => {
    let text = `${r.idea.proposal ?? ''} ${r.target}`.toLowerCase();
    let accounts = this.fw.accounts;
    return (
      accounts.find(
        (a) => a.handle && text.includes(`@${String(a.handle).toLowerCase()}`),
      ) ??
      accounts.find((a) => a.role === 'Founder anchor') ??
      accounts[0]
    );
  };
  /**
   * One batch: each idea is applied; a draft it changes is linked to it and sent back for a
   * revision; an idea that adds a post gets a Drafting draft with a blank for Claude to fill.
   */
  apply = () => {
    let rows = this.toApply;
    if (!rows.length) return;
    let plan = this.applyPlan;
    let revised = plan.filter((p) => p.revise).length;
    let added = plan.filter((p) => p.account).length;
    let prev = this.statusOverride;
    let next = { ...prev };
    for (let r of rows) next[r.id] = 'Applied';
    this.statusOverride = next;
    this.fw.run(
      'ramble-apply',
      async () => {
        try {
          await this.fw.appOps.atomic((b: any) =>
            plan.flatMap(({ r, note, revise, account }) => [
              b.on(r.idea).applyChange({ note, at: null }),
              ...(revise
                ? [b.on(revise).takeIdea({ idea: r.idea.id, note })]
                : []),
              ...(account
                ? [
                    b.draftFromIdea({
                      idea: r.idea.id,
                      account: account.id,
                      title: r.target || `Idea ${r.n} from the ramble`,
                      rationale: note,
                    }),
                  ]
                : []),
            ]),
          );
          setTimeout(() => {
            let o = { ...this.statusOverride };
            for (let r of rows) if (o[r.id] === 'Applied') delete o[r.id];
            this.statusOverride = o;
          }, SETTLE_MS);
        } catch (e) {
          this.statusOverride = prev;
          throw e;
        }
      },
      `Applied ${rows.length} change${rows.length === 1 ? '' : 's'}: ${revised} draft${revised === 1 ? '' : 's'} sent back for a revision, ${added} new draft${added === 1 ? '' : 's'} for Claude to write. Each comes back to you for approval.`,
    );
  };

  spring = spring({ stiffness: 340, damping: 32 });

  <template>
    {{#if this.ramble}}
      <div class='split'>
        <section class='main' aria-label='Ramble'>
          <div class='intro'>
            <h1>Ramble</h1>
            <p class='lede'>Talk through the plan out loud. Claude listens for
              ideas worth acting on and turns each one into a proposed change to
              the post network.</p>
          </div>

          <div class='recorder'>
            <button
              type='button'
              class='rec'
              aria-label='Record a ramble (not available: no audio capture)'
              {{on 'click' this.record}}
            ><span class='rec-icon' aria-hidden='true'></span></button>
            <div
              class='wave'
              role='img'
              aria-label='Waveform of {{this.ramble.title}} with the moments each idea was said'
            >
              {{#each this.bars as |b|}}<span
                  class='bar'
                  style={{b}}
                ></span>{{/each}}
              {{#each this.pins as |p|}}<span
                  class={{p.cls}}
                  style={{p.style}}
                  title={{p.label}}
                >{{p.n}}</span>{{/each}}
            </div>
            <div class='len'>
              <b>{{this.clock}}</b>
              <span>{{this.lenLine}}</span>
            </div>
          </div>

          <div class='tx'>
            <div class='tx-head'>
              <span class='eyebrow'>Transcript{{#if this.ramble.isSample}}
                  · sample ramble{{/if}}</span>
              <span class='aside'>Highlighted = an idea Claude picked up</span>
            </div>
            <p class='transcript'>{{#each this.parts as |p|}}{{#if p.n}}<span
                    class={{p.cls}}
                  >{{p.text}}</span><sup
                    class='num'
                  >{{p.n}}</sup>{{else}}{{p.text}}{{/if}}{{/each}}</p>
            {{#if this.ramble.isSample}}
              <p class='sample'>A sample ramble: there is no recording behind it
                and nothing here captures audio. It shows how ideas become
                proposed changes.</p>
            {{/if}}
          </div>
        </section>

        <aside class='ideas' aria-label='Ideas Claude heard'>
          <div class='ideas-head'>
            <h2 class='h3'>Ideas Claude heard</h2>
            <span class='count'>{{this.countLine}}</span>
          </div>
          <LayoutGroup>
            {{#each this.open key='id' as |r|}}
              <div
                class='item'
                {{motion layoutId=r.idea.id transition=this.spring}}
              >
                <article
                  class='idea s-{{r.status}}'
                  {{on 'mouseenter' (fn this.setHot r.n)}}
                  {{on 'mouseleave' (fn this.setHot null)}}
                >
                  <span class='qmark' aria-hidden='true'>“</span>
                  <div class='ib'>
                    <p class='quote'><span
                        class='n'
                      >{{r.n}}</span>{{r.idea.quote}}</p>
                    <span class='meta'>▶
                      {{r.at}}
                      ·
                      {{r.kind}}
                      <SignalChip @signal={{r.sig}} @show='why' /></span>
                    <div class='change'><b aria-hidden='true'>→</b><span><span
                          class='prop'
                        >{{r.idea.proposal}}</span>{{#if
                          r.idea.evidenceNote
                        }}<span
                            class='ev'
                          >{{r.idea.evidenceNote}}</span>{{/if}}</span></div>
                    <div class='foot'>
                      {{#if r.draft}}
                        <span class='lbl'>Changes</span>
                        <button
                          type='button'
                          class='draft-chip'
                          {{on 'click' (fn this.fw.open r.draft)}}
                        ><i aria-hidden='true'></i><span
                            class='dt'
                          >{{r.draft.title}}</span></button>
                      {{else}}
                        <span class='lbl'>{{r.target}}</span>
                      {{/if}}
                      <span class='wf c-{{r.status}}'>{{r.chip}}</span>
                    </div>
                  </div>
                  <span class='fold' aria-hidden='true'></span>
                </article>
                <div class='acts'>
                  <Button
                    @size='s'
                    @appearance='accent'
                    @tone='attention'
                    @busy={{this.fw.isBusy r.busy}}
                    {{on 'click' (fn this.decide 'accept' r.idea)}}
                  >Accept</Button>
                  <Button
                    @size='s'
                    @appearance='outlined'
                    @busy={{this.fw.isBusy r.busy}}
                    {{on 'click' (fn this.decide 'skip' r.idea)}}
                  >Skip</Button>
                </div>
              </div>
            {{else}}
              <p class='quiet box'>Nothing left to decide. Accepted ideas are
                below.</p>
            {{/each}}

            {{#if this.accepted.length}}
              <h3 class='group'>Accepted · {{this.accepted.length}}</h3>
              {{#each this.accepted key='id' as |r|}}
                <div
                  class='item'
                  {{motion layoutId=r.idea.id transition=this.spring}}
                >
                  <article class='idea s-{{r.status}}'>
                    <span class='qmark' aria-hidden='true'>“</span>
                    <div class='ib'>
                      <p class='quote'><span
                          class='n'
                        >{{r.n}}</span>{{r.idea.quote}}</p>
                      <span class='meta'>▶
                        {{r.at}}
                        ·
                        {{r.kind}}
                        <SignalChip @signal={{r.sig}} @show='why' /></span>
                      <div class='change'><b aria-hidden='true'>→</b><span><span
                            class='prop'
                          >{{r.idea.proposal}}</span></span></div>
                      <div class='foot'>
                        {{#if r.draft}}
                          <span class='lbl'>Changes</span>
                          <button
                            type='button'
                            class='draft-chip'
                            {{on 'click' (fn this.fw.open r.draft)}}
                          ><i aria-hidden='true'></i><span
                              class='dt'
                            >{{r.draft.title}}</span></button>
                        {{else}}
                          <span class='lbl'>{{r.target}}</span>
                        {{/if}}
                        <span class='wf c-{{r.status}}'>{{r.chip}}</span>
                      </div>
                    </div>
                    <span class='fold' aria-hidden='true'></span>
                  </article>
                  <div class='acts'>
                    <span class='done'>Accepted ✓</span>
                    <Button
                      @size='s'
                      @appearance='plain'
                      @busy={{this.fw.isBusy r.busy}}
                      {{on 'click' (fn this.decide 'reopen' r.idea)}}
                    >Reopen</Button>
                  </div>
                </div>
              {{/each}}
            {{/if}}

            {{#if this.skipped.length}}
              <h3 class='group'>Skipped · {{this.skipped.length}}</h3>
              {{#each this.skipped key='id' as |r|}}
                <div
                  class='item'
                  {{motion layoutId=r.idea.id transition=this.spring}}
                >
                  <div class='skip-row'>
                    <span class='n'>{{r.n}}</span>
                    <span class='sq'>{{r.idea.quote}}</span>
                    <Button
                      @size='xs'
                      @appearance='plain'
                      @busy={{this.fw.isBusy r.busy}}
                      {{on 'click' (fn this.decide 'reopen' r.idea)}}
                    >Reopen</Button>
                  </div>
                </div>
              {{/each}}
            {{/if}}
          </LayoutGroup>
        </aside>
      </div>

      <section class='net' aria-label='Network change'>
        <div class='net-head'>
          <h2>The network, revised</h2>
          <span class='aside'>Accepted ideas apply here; pending ones show as
            ghosts. Claude revises each draft an accepted idea changes, and the
            revision comes back for approval.</span>
          <Button
            @size='s'
            @appearance='outlined'
            {{on 'click' (fn this.fw.go 'board')}}
          >Open the board</Button>
          {{#if this.applySummary}}<span
              class='apply-sum'
            >{{this.applySummary}}</span>{{/if}}
          <Button
            @size='l'
            @appearance='accent'
            @tone='attention'
            @disabled={{this.nothingToApply}}
            @busy={{this.fw.isBusy 'ramble-apply'}}
            {{on 'click' this.apply}}
          >{{this.applyLabel}}</Button>
        </div>
        <ol class='changes'>
          {{#each this.rows key='id' as |r|}}
            {{#if (this.notSkipped r)}}
              <li class='node s-{{r.status}}'>
                <span class='glyph' aria-hidden='true'>{{r.glyph}}</span>
                <span class='nb'>
                  <span class='eyebrow'>{{r.n}}
                    ·
                    {{r.kind}}
                    ·
                    {{r.chip}}
                    <SignalChip @signal={{r.sig}} @size='dot' /></span>
                  {{#if r.draft}}
                    <button
                      type='button'
                      class='node-draft'
                      {{on 'click' (fn this.fw.open r.draft)}}
                    >{{r.draft.title}}</button>
                  {{else}}
                    <b>{{r.target}}</b>
                  {{/if}}
                  <span class='np'>{{r.idea.proposal}}</span>
                </span>
              </li>
            {{/if}}
          {{/each}}
        </ol>
      </section>
    {{else}}
      <EmptyState
        @title='No rambles yet'
        @message='A ramble is a voice memo; the ideas Claude hears in it show up here to accept or skip.'
      />
    {{/if}}

    <style scoped>
      .split {
        display: flex;
        flex-wrap: wrap;
        align-items: stretch;
        gap: 0;
        border-radius: 20px;
        border: 1px solid var(--fw-line, #deddd7);
        background: var(--fw-paper, #f4f4f1);
      }
      .main {
        flex: 999 1 560px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 20px;
        padding: 28px 32px;
      }
      .intro {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      h1 {
        margin: 0;
        font: 500 28px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      h2 {
        margin: 0;
        font: 500 20px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      h2.h3 {
        font: 600 17px var(--fw-sans, sans-serif);
        letter-spacing: 0;
      }
      .lede {
        margin: 0;
        max-width: 640px;
        font-size: 16px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .eyebrow,
      .count {
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        color: var(--fw-muted, #5f5d57);
        text-transform: uppercase;
      }
      .aside,
      .quiet {
        margin: 0;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }

      /* recorder */
      .recorder {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 18px;
        padding: 18px 20px;
        border-radius: 18px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .rec {
        flex: none;
        width: 64px;
        height: 64px;
        border-radius: 50%;
        border: 0;
        display: grid;
        place-items: center;
        background: var(--fw-ink, #131416);
        cursor: pointer;
      }
      .rec:focus-visible,
      .draft-chip:focus-visible,
      .node-draft:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .rec-icon {
        width: 22px;
        height: 22px;
        border-radius: 50%;
        background: var(--fw-panel, #fff);
        box-shadow: 0 0 0 3px var(--fw-paper, #f4f4f1);
      }
      .wave {
        position: relative;
        flex: 1;
        min-width: 160px;
        height: 44px;
        display: flex;
        align-items: center;
        gap: 2px;
        margin-top: 10px;
      }
      .bar {
        flex: 1;
        min-width: 1px;
        border-radius: 2px;
        background: var(--fw-line-strong, #c9c8c1);
      }
      .pin {
        position: absolute;
        top: -14px;
        width: 18px;
        height: 18px;
        margin-left: -9px;
        box-sizing: border-box;
        border-radius: 50%;
        display: grid;
        place-items: center;
        font: 600 10px var(--fw-mono, monospace);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        border: 1px solid var(--fw-ink, #131416);
      }
      .pin.s-Applied,
      .pin.s-Accepted {
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        border-color: var(--fw-ink, #131416);
      }
      .pin.s-Skipped {
        background: var(--fw-panel, #fff);
        color: var(--fw-muted, #5f5d57);
        border-color: var(--fw-line-strong, #c9c8c1);
      }
      .len {
        display: flex;
        flex-direction: column;
        align-items: flex-end;
        gap: 2px;
      }
      .len b {
        font: 500 20px var(--fw-mono, monospace);
      }
      .len span {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }

      /* transcript */
      .tx {
        display: flex;
        flex-direction: column;
        gap: 10px;
      }
      .tx-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: baseline;
        gap: 6px 12px;
      }
      .transcript {
        margin: 0;
        min-height: 200px;
        padding: 20px 22px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        font-size: 17px;
        line-height: 1.75;
        color: var(--fw-ink-2, #3e3d39);
      }
      .mark {
        padding: 1px 2px;
        border-radius: 4px;
        background: var(--fw-panel-2, #efeeea);
        color: var(--fw-ink, #131416);
        box-decoration-break: clone;
        -webkit-box-decoration-break: clone;
        transition: box-shadow 0.15s ease;
      }
      .mark.s-Applied,
      .mark.s-Accepted {
        box-shadow: inset 0 -2px 0 var(--fw-ink, #131416);
      }
      .mark.s-Skipped {
        background: transparent;
        color: var(--fw-muted, #5f5d57);
        text-decoration: line-through;
      }
      .mark.is-hot {
        box-shadow: 0 0 0 2px var(--fw-ink, #131416);
      }
      .num {
        margin: 0 4px 0 2px;
        font: 600 10px var(--fw-mono, monospace);
        color: var(--fw-ink, #131416);
      }
      .sample {
        margin: 0;
        padding: 10px 12px;
        border-radius: 10px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-ink, #131416);
        font-size: 13px;
      }

      /* ideas */
      .ideas {
        flex: 1 1 400px;
        max-width: 100%;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 12px;
        padding: 28px 24px;
        background: var(--fw-sunk, #fafaf8);
        border-top: 1px solid var(--fw-line, #deddd7);
        border-radius: 0 0 20px 20px;
      }
      /* Side by side: the transcript stays in view while the ideas scroll past it. */
      @container (min-width: 1040px) {
        .main {
          position: sticky;
          top: 0;
          align-self: flex-start;
        }
        .ideas {
          border-top: 0;
          border-left: 1px solid var(--fw-line, #deddd7);
          border-radius: 0 20px 20px 0;
        }
      }
      .ideas-head {
        display: flex;
        justify-content: space-between;
        align-items: baseline;
        gap: 8px;
      }
      .box {
        padding: 18px;
        border-radius: 14px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        font-size: 14px;
      }
      .group {
        margin: 10px 0 0;
        font: 600 11px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .item {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .idea {
        position: relative;
        display: flex;
        gap: 10px;
        padding: 14px 26px 14px 14px;
        border-radius: 6px;
        background: var(--fw-panel, #fff);
        border: 1.5px dashed var(--fw-line-strong, #c9c8c1);
        overflow: hidden;
      }
      .idea.s-Applied,
      .idea.s-Accepted {
        border-style: solid;
        border-color: var(--fw-ink, #131416);
      }
      .fold {
        position: absolute;
        top: -1.5px;
        right: -1.5px;
        width: 20px;
        height: 20px;
        background: linear-gradient(
          to bottom left,
          var(--fw-paper, #f4f4f1) 50%,
          var(--fw-panel-2, #efeeea) 50%
        );
        box-shadow: -1px 1px 0 var(--fw-line-strong, #c9c8c1);
        border-bottom-left-radius: 3px;
      }
      .qmark {
        flex: none;
        width: 30px;
        height: 30px;
        text-align: center;
        font: 600 44px/1 var(--fw-display, serif);
        color: var(--fw-muted, #5f5d57);
      }
      .ib {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .quote {
        margin: 0;
        font-size: 16px;
        font-weight: 500;
        line-height: 1.4;
        color: var(--fw-ink, #131416);
      }
      .n {
        display: inline-grid;
        place-items: center;
        width: 20px;
        height: 20px;
        margin-right: 8px;
        border-radius: 50%;
        vertical-align: 2px;
        background: var(--fw-panel-2, #efeeea);
        font: 600 10px var(--fw-mono, monospace);
        color: var(--fw-ink, #131416);
      }
      .meta {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 4px 6px;
        font: 10px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        color: var(--fw-muted, #5f5d57);
      }
      .change {
        display: flex;
        gap: 8px;
        padding: 10px 12px;
        border-radius: 8px;
        background: var(--fw-sunk, #fafaf8);
        font-size: 13px;
      }
      .change > span {
        display: flex;
        flex-direction: column;
        gap: 3px;
        min-width: 0;
      }
      .prop {
        color: var(--fw-ink-2, #3e3d39);
      }
      .ev {
        font-size: 11px;
        color: var(--fw-muted, #5f5d57);
      }
      .foot {
        display: flex;
        align-items: center;
        gap: 8px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .lbl {
        flex: none;
      }
      .foot .lbl:only-of-type {
        flex: 1 1 auto;
        min-width: 0;
      }
      .draft-chip {
        flex: 0 1 auto;
        min-width: 0;
        display: inline-flex;
        align-items: center;
        gap: 6px;
        padding: 2px 10px 2px 4px;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        font: 600 12px var(--fw-sans, sans-serif);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        cursor: pointer;
      }
      .dt {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .draft-chip i {
        flex: none;
        width: 14px;
        height: 14px;
        border-radius: 50%;
        background: var(--fw-ink, #131416);
      }
      .wf {
        flex: none;
        margin-left: auto;
        padding: 2px 8px;
        border-radius: 999px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        white-space: nowrap;
        border: 1px solid var(--fw-line, #deddd7);
        color: var(--fw-muted, #5f5d57);
      }
      .wf.c-Heard {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
      }
      .wf.c-Accepted {
        border-color: var(--fw-ink, #131416);
        color: var(--fw-ink, #131416);
      }
      .acts {
        display: flex;
        align-items: center;
        gap: 8px;
        padding-left: 4px;
      }
      .done {
        font: 600 13px var(--fw-sans, sans-serif);
        color: var(--fw-ink, #131416);
      }
      .skip-row {
        display: flex;
        align-items: center;
        gap: 8px;
        padding: 8px 10px;
        border-radius: 8px;
        border: 1px dashed var(--fw-line, #deddd7);
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .skip-row .n {
        flex: none;
        margin: 0;
        background: var(--fw-panel-2, #efeeea);
      }
      .sq {
        flex: 1;
        min-width: 0;
        text-decoration: line-through;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }

      /* network */
      .net {
        display: flex;
        flex-direction: column;
        gap: 12px;
        margin-top: 8px;
      }
      .net-head {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 8px 18px;
      }
      .apply-sum {
        font: 500 12px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        color: var(--fw-muted, #5f5d57);
      }
      .net-head .aside {
        flex: 1 1 320px;
        font-size: 13px;
      }
      .changes {
        margin: 0;
        padding: 16px;
        list-style: none;
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(240px, 100%), 1fr));
        gap: 12px;
        border-radius: 18px;
        border: 1px solid var(--fw-line, #deddd7);
        background: var(--fw-panel, #fff);
      }
      .node {
        display: flex;
        gap: 12px;
        align-items: flex-start;
        padding: 12px;
        border-radius: 12px;
      }
      .glyph {
        flex: none;
        width: 42px;
        height: 42px;
        box-sizing: border-box;
        border-radius: 50%;
        display: grid;
        place-items: center;
        font: 700 14px var(--fw-mono, monospace);
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        border: 2px dashed var(--fw-ink, #131416);
      }
      .node.s-Applied .glyph,
      .node.s-Accepted .glyph {
        border: 0;
        background: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
        box-shadow:
          0 0 0 3px var(--fw-panel, #fff),
          0 0 0 5px var(--fw-ink, #131416);
      }
      .nb {
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 3px;
        font-size: 13px;
      }
      .nb b,
      .node-draft {
        font: 600 13px var(--fw-sans, sans-serif);
        color: var(--fw-ink, #131416);
      }
      .node.s-Heard .nb b,
      .node.s-Heard .node-draft {
        color: var(--fw-ink, #131416);
      }
      .node-draft {
        all: unset;
        cursor: pointer;
        text-decoration: underline;
        text-underline-offset: 2px;
      }
      .np {
        color: var(--fw-muted, #5f5d57);
      }

      @container (max-width: 620px) {
        .main {
          padding: 20px 16px;
        }
        .ideas {
          padding: 20px 16px;
        }
        .foot {
          flex-wrap: wrap;
        }
        .wave {
          min-width: 100%;
          order: 3;
        }
        .transcript {
          padding: 16px;
          font-size: 16px;
        }
      }
    </style>
  </template>

  notSkipped = (r: Row) => r.status !== 'Skipped';
}
