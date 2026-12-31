// Ideas: one inbox for every idea, wherever it came from (a ramble, a Grok read, the Our posts
// critique, a sweep). Decide here; accepted ideas become drafts Claude writes, applied ones have
// already changed the board. Each idea shows where it came from and the drafts it led to.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { FilterChips } from '@cardstack/pretui/components/filter-chips';
import { Button } from '@cardstack/pretui/components/button';
import * as sig from '../kit/signal';
import { SignalChip } from '../kit/signal-chip';
import { time } from '../kit/owned';
import type { Idea } from '../plan';
import type { SectionSignature } from './context';

const STATUS = ['Heard', 'Accepted', 'Applied', 'Skipped'];
const STATUS_LABEL: Record<string, string> = {
  Heard: 'To decide',
  Accepted: 'Accepted',
  Applied: 'Applied',
  Skipped: 'Skipped',
};

/** Where an idea came from, in the words a person would use. */
export function originOf(i: Idea): string {
  let from = String(i.heardFrom ?? '');
  if (/our posts/i.test(from)) return 'Our posts';
  if (/sweep/i.test(from)) return 'Sweep';
  if (/read|feed/i.test(from)) return 'Reads';
  if (i.source === 'Ramble' || /ramble/i.test(from)) return 'Ramble';
  if (i.source === 'Grok' || i.source === 'Feed') return 'Reads';
  return i.source ?? 'Other';
}

export class IdeasSection extends Component<SectionSignature> {
  @tracked status = 'Heard';
  @tracked origin = 'All';

  get fw() {
    return this.args.fw;
  }
  statusOf = (i: Idea) => i.status ?? 'Heard';
  get statusOptions() {
    return STATUS.map((s) => ({
      value: s,
      label: `${STATUS_LABEL[s]} · ${this.fw.ideas.filter((i) => this.statusOf(i) === s).length}`,
    }));
  }
  setStatus = (v: string) => {
    this.status = v;
  };
  get inStatus() {
    return this.fw.ideas.filter((i) => this.statusOf(i) === this.status);
  }
  get originOptions() {
    let counts = new Map<string, number>();
    for (let i of this.inStatus)
      counts.set(originOf(i), (counts.get(originOf(i)) ?? 0) + 1);
    return [
      { value: 'All', label: 'All', count: this.inStatus.length },
      ...[...counts]
        .sort((a, b) => b[1] - a[1])
        .map(([k, n]) => ({ value: k, label: k, count: n })),
    ];
  }
  setOrigin = (v: string) => {
    this.origin = v;
  };
  /** The origin picked, while the status shown still has ideas from it. */
  get shownOrigin() {
    return this.originOptions.some((o) => o.value === this.origin)
      ? this.origin
      : 'All';
  }
  get list() {
    let origin = this.shownOrigin;
    return this.inStatus
      .filter((i) => origin === 'All' || originOf(i) === origin)
      .sort(
        (a, b) =>
          time(b.heardAt ?? b.decidedAt) - time(a.heardAt ?? a.decidedAt),
      )
      .map((i) => {
        let drafts = ((i.drafts as any[]) ?? []).filter(Boolean);
        return {
          i,
          origin: originOf(i),
          from: i.heardFrom ?? i.source ?? '',
          drafts,
          target: i.target ?? '',
          sig: sig.idea(i),
        };
      });
  }
  get hint() {
    if (this.status === 'Heard')
      return 'Accept what should happen, skip what shouldn’t. Nothing posts: an accepted idea becomes a draft Claude writes, which comes back to you for approval.';
    if (this.status === 'Accepted')
      return 'Claude drafts these next. The drafts arrive in Plan › Approve.';
    if (this.status === 'Applied')
      return 'These already changed the board: a draft was sent back for a revision, or a new one was started.';
    return 'Skipped ideas stay here. Reopen one from its card if it comes back.';
  }

  <template>
    <section class='head'>
      <div>
        <span class='eyebrow'>Plan · Ideas</span>
        <h1>Ideas</h1>
        <p class='lede'>Every idea in one place: from rambles, Grok reads, the
          Our posts critique and the sweeps.</p>
      </div>
      <Button @appearance='outlined' {{on 'click' (fn this.fw.go 'board')}}>Open
        the board</Button>
    </section>

    <div class='controls'>
      <SegmentedControl
        @options={{this.statusOptions}}
        @value={{this.status}}
        @onValueChange={{this.setStatus}}
        @label='Status'
      />
      <FilterChips
        @options={{this.originOptions}}
        @value={{this.shownOrigin}}
        @onValueChange={{this.setOrigin}}
        @label='Where the idea came from'
      />
    </div>
    <p class='hint'>{{this.hint}}</p>

    <div class='list'>
      {{#each this.list key='i.id' as |x|}}
        <article class='item'>
          <div class='meta'>
            <SignalChip @signal={{x.sig}} />
            <span class='origin'>{{x.origin}}</span>
            {{#if x.from}}<span class='from'>{{x.from}}</span>{{/if}}
            {{#if x.target}}<span class='target'>→ {{x.target}}</span>{{/if}}
          </div>
          {{#let (this.fw.cmp x.i) as |C|}}<C
              @format='embedded'
              @displayContainer={{false}}
            />{{/let}}
          {{#if x.drafts.length}}
            <div class='drafts'>
              <span class='eyebrow'>Drafts from this idea</span>
              {{#each x.drafts as |d|}}
                <button
                  type='button'
                  class='draft'
                  {{on 'click' (fn this.fw.open d)}}
                >{{if d.title d.title d.cardTitle}} · {{d.status}}</button>
              {{/each}}
            </div>
          {{/if}}
        </article>
      {{else}}
        <p class='quiet'>No ideas here.</p>
      {{/each}}
    </div>

    <style scoped>
      .head {
        display: flex;
        flex-wrap: wrap;
        align-items: flex-end;
        justify-content: space-between;
        gap: 12px 24px;
        margin-bottom: 16px;
      }
      .head > div {
        display: grid;
        gap: 8px;
      }
      h1 {
        margin: 0;
        font: 500 36px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      .lede {
        margin: 0;
        max-width: 72ch;
        font-size: 16px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .controls {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 10px 16px;
        max-width: 100%;
        overflow-x: auto;
      }
      .hint {
        margin: 10px 0 16px;
        font-size: 14px;
        color: var(--fw-muted, #5f5d57);
        max-width: 80ch;
      }
      .list {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(100%, 420px), 1fr));
        gap: 14px;
        align-items: start;
      }
      .item {
        display: grid;
        gap: 6px;
        padding: 10px 10px 12px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        min-width: 0;
      }
      .meta {
        align-items: center;
        display: flex;
        flex-wrap: wrap;
        gap: 4px 10px;
        padding: 0 6px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .origin {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-ink, #131416);
      }
      .drafts {
        display: grid;
        gap: 4px;
        padding: 6px 6px 0;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .draft {
        all: unset;
        cursor: pointer;
        font-size: 13px;
      }
      .draft:hover {
        text-decoration: underline;
      }
      .draft:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .quiet {
        margin: 0;
        color: var(--fw-muted, #5f5d57);
      }
      @container (max-width: 620px) {
        h1 {
          font-size: 30px;
        }
      }
    </style>
  </template>
}
