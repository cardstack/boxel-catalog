// Outcomes: what happened to what we planned. Every post from our accounts, matched to the draft it
// came from (by the status id in the draft's posted link), with its lift over the account's usual,
// then the formats and plays we used, our result next to what the research predicted.
import Component from '@glimmer/component';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { ourPost } from '../kit/signal';
import { SignalChip } from '../kit/signal-chip';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import {
  ownedPosts,
  metricsOf,
  accountMedians,
  statusId,
  median,
} from '../kit/owned';
import { compact, shortDate } from '../shared';
import type { PostDraft } from '../plan';
import type { SectionSignature } from './context';

const lift = (x: number | null) =>
  x == null ? '—' : `${x >= 10 ? Math.round(x) : x.toFixed(1)}×`;

export class OutcomesSection extends Component<SectionSignature> {
  get fw() {
    return this.args.fw;
  }
  get posted(): PostDraft[] {
    return this.fw.drafts.filter((d) => d.status === 'Posted' || d.postedUrl);
  }
  get rows() {
    let med = accountMedians(this.fw);
    let byId = new Map<string, PostDraft>();
    for (let d of this.posted) {
      let id = statusId(d.postedUrl);
      if (id) byId.set(id, d);
    }
    return ownedPosts(this.fw).map((p) => {
      let m = metricsOf(this.fw, p);
      let base = med.get(String(p.authorHandle ?? '').toLowerCase()) ?? null;
      let l = base && m.views != null ? m.views / base : null;
      let d = byId.get(String(p.postId)) ?? null;
      return {
        p,
        d,
        when: shortDate(p.postedAt),
        who: `@${p.authorHandle}`,
        text: String(p.text ?? '').replace(/\s+/g, ' '),
        views: compact(m.views),
        lift: l,
        liftText: lift(l),
        sig: ourPost(m.views, base, m.saves, m.replies),
        up: l != null && l >= 1,
        replies: compact(m.replies),
        saves: compact(m.saves),
        plan: d
          ? [
              (d.format as any)?.name,
              (d.play as any)?.name,
              (d.conversation as any)?.name,
            ]
              .filter(Boolean)
              .join(' · ') || d.title
          : '',
      };
    });
  }
  get planned() {
    return this.rows.filter((r) => r.d);
  }
  get outside() {
    return this.rows.filter((r) => !r.d);
  }
  get unmatched() {
    let seen = new Set(this.planned.map((r) => r.d?.id));
    return this.posted.filter((d) => !seen.has(d.id));
  }
  get byFormat() {
    let groups = new Map<
      string,
      { name: string; card: any; research: number | null; lifts: number[] }
    >();
    for (let r of this.planned) {
      let f = (r.d?.format as any) ?? null;
      let key = f?.id ?? 'none';
      let g = groups.get(key) ?? {
        name: f?.name ?? 'No format set',
        card: f,
        research: f?.liftMedian ?? null,
        lifts: [] as number[],
      };
      if (r.lift != null) g.lifts.push(r.lift);
      groups.set(key, g);
    }
    return [...groups.values()].map((g) => ({
      ...g,
      n: g.lifts.length,
      ours: lift(median(g.lifts)),
      researchText: lift(g.research),
    }));
  }
  get summary() {
    let all = this.rows
      .map((r) => r.lift)
      .filter((x): x is number => x != null);
    let above = all.filter((x) => x >= 1).length;
    return `${this.rows.length} posts · ${above} above their account's usual · ${this.planned.length} planned in Flywheel, ${this.outside.length} posted outside it`;
  }

  <template>
    <section class='head'>
      <div>
        <span class='eyebrow'>Performance · Outcomes</span>
        <h1>What happened to what we planned</h1>
        <p class='lede'>Each post against its account's usual (lift = views ÷
          the account's median; the dot is its signal), and each format we used
          against what the research predicted. A draft links to its numbers when
          a person records the posted link.</p>
      </div>
    </section>

    {{#if this.rows.length}}
      <p class='sum'>{{this.summary}}</p>

      <section class='panel'>
        <div class='p-head'><h2>Planned in Flywheel</h2><span
            class='aside'
          >Drafts that were posted, with what happened.</span></div>
        {{#if this.planned.length}}
          {{#each this.planned as |r|}}
            <button
              type='button'
              class='row'
              {{on 'click' (fn this.fw.open r.p)}}
            >
              <span class='lift {{if r.up "up"}}'>{{r.liftText}}<SignalChip
                  @signal={{r.sig}}
                  @size='dot'
                /></span>
              <span class='body'><span class='m'>{{r.who}}
                  ·
                  {{r.when}}
                  ·
                  {{r.plan}}</span><span class='t'>{{r.text}}</span></span>
              <span class='nums'>{{r.views}}
                views ·
                {{r.replies}}
                replies ·
                {{r.saves}}
                saves</span>
            </button>
          {{/each}}
        {{else}}
          <p class='quiet'>No Flywheel draft has been posted yet. When one is,
            record its link on the draft (Posted), and its numbers show here
            next to the plan it came from.</p>
        {{/if}}
        {{#if this.unmatched.length}}
          <p class='quiet'>{{this.unmatched.length}}
            posted drafts have no numbers yet; the next weekly reading picks
            them up.</p>
        {{/if}}
      </section>

      {{#if this.byFormat.length}}
        <section class='panel'>
          <div class='p-head'><h2>Formats: ours vs the research</h2><span
              class='aside'
            >Median lift of our posts in each format, next to the format's
              research median.</span></div>
          <table>
            <thead><tr><th scope='col'>Format</th><th scope='col' class='n'>Our
                  posts</th><th scope='col' class='n'>Our median</th><th
                  scope='col'
                  class='n'
                >Research</th></tr></thead>
            <tbody>
              {{#each this.byFormat as |g|}}
                <tr><td>{{g.name}}</td><td class='n'>{{g.n}}</td><td
                    class='n'
                  >{{g.ours}}</td><td class='n'>{{g.researchText}}</td></tr>
              {{/each}}
            </tbody>
          </table>
        </section>
      {{/if}}

      <section class='panel'>
        <div class='p-head'><h2>Posted outside Flywheel</h2><span
            class='aside'
          >Ours, but not planned here. The baseline the planned posts should
            beat.</span></div>
        {{#each this.outside as |r|}}
          <button
            type='button'
            class='row'
            {{on 'click' (fn this.fw.open r.p)}}
          >
            <span class='lift {{if r.up "up"}}'>{{r.liftText}}</span>
            <span class='body'><span class='m'>{{r.who}}
                ·
                {{r.when}}</span><span class='t'>{{r.text}}</span></span>
            <span class='nums'>{{r.views}}
              views ·
              {{r.replies}}
              replies ·
              {{r.saves}}
              saves</span>
          </button>
        {{/each}}
      </section>
    {{else}}
      <EmptyState
        @title='No posts from our accounts yet'
        @message='Grok pulls them into Performance › Our posts; outcomes show here once they land.'
      />
    {{/if}}

    <style scoped>
      .head > div {
        display: grid;
        gap: 8px;
        margin-bottom: 16px;
      }
      h1 {
        margin: 0;
        font: 500 36px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      h2 {
        margin: 0;
        font: 500 20px/1.2 var(--fw-display, sans-serif);
      }
      .lede {
        margin: 0;
        max-width: 76ch;
        font-size: 16px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .eyebrow {
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .sum {
        margin: 0 0 16px;
        font-weight: 600;
      }
      .panel {
        display: grid;
        gap: 8px;
        padding: 18px 20px;
        margin-bottom: 16px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        min-width: 0;
      }
      .p-head {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 4px 14px;
        margin-bottom: 4px;
      }
      .aside {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .row {
        all: unset;
        box-sizing: border-box;
        width: 100%;
        cursor: pointer;
        display: grid;
        grid-template-columns: 64px minmax(0, 1fr) auto;
        align-items: center;
        gap: 12px;
        padding: 10px;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .row:hover {
        background: var(--fw-sunk, #fafaf8);
      }
      .row:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .lift {
        font: 500 22px/1 var(--fw-display, sans-serif);
        color: var(--fw-muted, #5f5d57);
        font-variant-numeric: tabular-nums;
      }
      .lift {
        display: inline-flex;
        align-items: center;
        gap: 6px;
      }
      .lift.up {
        color: var(--fw-ink, #131416);
      }
      .body {
        display: grid;
        gap: 2px;
        min-width: 0;
      }
      .m {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .t {
        font-size: 14px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .nums {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
        font-variant-numeric: tabular-nums;
        white-space: nowrap;
      }
      table {
        width: 100%;
        border-collapse: collapse;
        font-size: 14px;
      }
      th {
        text-align: left;
        font: 600 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
        padding: 6px 8px;
        border-bottom: 1px solid var(--fw-line, #deddd7);
      }
      td {
        padding: 8px;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .n {
        text-align: right;
        font-variant-numeric: tabular-nums;
      }
      .quiet {
        margin: 0;
        font-size: 14px;
        color: var(--fw-muted, #5f5d57);
      }
      @container (max-width: 620px) {
        h1 {
          font-size: 30px;
        }
        .row {
          grid-template-columns: 52px minmax(0, 1fr);
        }
        .nums {
          grid-column: 2;
          white-space: normal;
        }
      }
    </style>
  </template>
}
