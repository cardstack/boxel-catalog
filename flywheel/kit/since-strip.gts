// SinceStrip: what changed in the research while you were away. Conversations that moved stage or
// rank (from their revisions), new conversations, new reads, and Grok deliveries, over a window you
// choose. Used at the top of Today and Trends. Every row opens its card.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { conversation, read, type Signal } from './signal';
import { SignalChip } from './signal-chip';
import { HORIZON_LABEL, ago } from '../shared';
import type { FwData } from '../sections/context';

const HOUR = 36e5;
const time = (d: unknown) => (d ? new Date(d as any).getTime() : NaN);

interface Change {
  key: string;
  kind: 'moved' | 'new' | 'read' | 'delivered';
  label: string;
  title: string;
  detail: string;
  card: any;
  at: number;
  sig: Signal | null;
}

interface Signature {
  Args: { fw: FwData; title?: string };
}

export class SinceStrip extends Component<Signature> {
  @tracked hours = '24';
  @tracked all = false;
  toggleAll = () => {
    this.all = !this.all;
  };

  get options() {
    return [
      { value: '24', label: '24 hours' },
      { value: '72', label: '3 days' },
      { value: '168', label: 'Week' },
    ];
  }
  setHours = (v: string) => {
    this.hours = v;
  };
  get since() {
    return this.args.fw.now.getTime() - Number(this.hours) * HOUR;
  }

  get changes(): Change[] {
    let fw = this.args.fw;
    let since = this.since;
    let out: Change[] = [];
    for (let c of fw.convs) {
      let revs = [...((c.revisions as any[]) ?? [])].sort(
        (a, b) => time(a.at) - time(b.at),
      );
      let recent = revs.filter((r) => time(r.at) >= since);
      if (!recent.length) continue;
      let last = recent.at(-1);
      let before = revs.filter((r) => time(r.at) < time(recent[0].at)).at(-1);
      let horizon = HORIZON_LABEL[c.horizon ?? ''] ?? c.horizon ?? '';
      if (!before) {
        out.push({
          key: c.id,
          kind: 'new',
          label: 'New',
          title: c.name ?? 'Conversation',
          detail: `${horizon} · ${last.stage ?? ''}${last.rank ? ` · #${last.rank}` : ''}`,
          card: c,
          at: time(last.at),
          sig: conversation({
            stage: last.stage,
            rank: last.rank,
            evidenceCount: ((c.evidence as any[]) ?? []).filter(Boolean).length,
          }),
        });
        continue;
      }
      let moves: string[] = [];
      if (before.stage !== last.stage)
        moves.push(`${before.stage} → ${last.stage}`);
      if (before.rank !== last.rank && last.rank != null)
        moves.push(`#${before.rank ?? '–'} → #${last.rank}`);
      if (!moves.length) continue;
      out.push({
        key: c.id,
        kind: 'moved',
        label: 'Moved',
        title: c.name ?? 'Conversation',
        detail: `${horizon} · ${moves.join(' · ')}${last.note ? ` · ${String(last.note).slice(0, 90)}` : ''}`,
        card: c,
        at: time(last.at),
        sig: conversation({
          stage: last.stage,
          rank: last.rank,
          evidenceCount: ((c.evidence as any[]) ?? []).filter(Boolean).length,
        }),
      });
    }
    for (let i of fw.reads) {
      if (time(i.interpretedAt) >= since)
        out.push({
          key: i.id,
          kind: 'read',
          label: 'New read',
          title: i.headline ?? 'Interpretation',
          detail: `${i.confidence ?? ''} confidence · ${ago(i.interpretedAt as any)}`,
          card: i,
          at: time(i.interpretedAt),
          sig: read(i),
        });
    }
    for (let r of fw.requests) {
      if (time(r.deliveredAt) >= since)
        out.push({
          key: r.id,
          kind: 'delivered',
          label: 'Grok delivered',
          title: r.title ?? 'Request',
          detail: `${r.status} · ${ago(r.deliveredAt as any)}`,
          card: r,
          at: time(r.deliveredAt),
          sig: null,
        });
    }
    let order = { moved: 0, new: 1, read: 2, delivered: 3 };
    return out.sort((a, b) => order[a.kind] - order[b.kind] || b.at - a.at);
  }
  get shown() {
    return this.all ? this.changes : this.changes.slice(0, 6);
  }
  get more() {
    return this.changes.length - 6;
  }
  gt = (a: number, b: number) => a > b;
  moreLabel = () => `Show all ${this.changes.length}`;
  get summary() {
    let c = this.changes;
    let n = (k: Change['kind']) => c.filter((x) => x.kind === k).length;
    let parts = [
      n('moved') ? `${n('moved')} moved` : '',
      n('new') ? `${n('new')} new` : '',
      n('read') ? `${n('read')} new ${n('read') === 1 ? 'read' : 'reads'}` : '',
      n('delivered')
        ? `${n('delivered')} ${n('delivered') === 1 ? 'delivery' : 'deliveries'}`
        : '',
    ].filter(Boolean);
    return parts.length ? parts.join(' · ') : 'Nothing changed';
  }

  <template>
    <section class='since' aria-label='What changed'>
      <div class='s-head'>
        <span class='eyebrow'>{{if
            @title
            @title
            'Since you last looked'
          }}</span>
        <b class='sum'>{{this.summary}}</b>
        <SegmentedControl
          @options={{this.options}}
          @value={{this.hours}}
          @onValueChange={{this.setHours}}
          @label='Window'
        />
      </div>
      {{#if this.changes.length}}
        <ul class='rows'>
          {{#each this.shown key='key' as |c|}}
            <li>
              <button
                type='button'
                class='row k-{{c.kind}}'
                {{on 'click' (fn @fw.open c.card)}}
              >
                <span class='tag'>{{c.label}}</span>
                <span class='t'>{{#if c.sig}}<SignalChip
                      @signal={{c.sig}}
                      @size='dot'
                    />
                  {{/if}}{{c.title}}</span>
                <span class='d'>{{c.detail}}</span>
              </button>
            </li>
          {{/each}}
        </ul>
        {{#if (this.gt this.more 0)}}
          <button type='button' class='more' {{on 'click' this.toggleAll}}>{{if
              this.all
              'Show fewer'
              (this.moreLabel)
            }}</button>
        {{/if}}
      {{else}}
        <p class='quiet'>No conversation moved, no read and no Grok delivery in
          this window. Widen it, or check Grok's queue on Today.</p>
      {{/if}}
    </section>
    <style scoped>
      .since {
        display: grid;
        gap: 10px;
        padding: 16px 18px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        min-width: 0;
      }
      .s-head {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 8px 14px;
      }
      .s-head > :last-child {
        margin-left: auto;
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .sum {
        font-size: 14px;
      }
      .rows {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        gap: 2px;
      }
      .row {
        all: unset;
        box-sizing: border-box;
        width: 100%;
        cursor: pointer;
        display: grid;
        grid-template-columns: 112px minmax(0, 1fr);
        gap: 2px 12px;
        padding: 8px 10px;
        border-radius: 8px;
      }
      .row:hover {
        background: var(--fw-sunk, #fafaf8);
      }
      .row:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .tag {
        grid-row: span 2;
        align-self: start;
        justify-self: start;
        padding: 2px 8px;
        border-radius: 999px;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        border: 1px solid var(--fw-line, #deddd7);
      }
      .k-moved .tag {
        background: var(--fw-panel-2, #eeece6);
        color: var(--fw-ink, #2b2b2e);
        border-color: var(--fw-line-strong, #d2d0c9);
      }
      .k-new .tag {
        border-style: dashed;
      }
      .t {
        font-weight: 600;
        font-size: 14px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .d {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
      }
      .more {
        all: unset;
        justify-self: start;
        cursor: pointer;
        font-size: 13px;
        font-weight: 600;
        padding: 4px 10px;
      }
      .more:hover {
        text-decoration: underline;
      }
      .more:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .quiet {
        margin: 0;
        font-size: 14px;
        color: var(--fw-muted, #5f5d57);
      }
      @container (max-width: 620px) {
        .row {
          grid-template-columns: minmax(0, 1fr);
        }
        .tag {
          grid-row: auto;
        }
        .s-head > :last-child {
          margin-left: 0;
        }
      }
    </style>
  </template>
}
