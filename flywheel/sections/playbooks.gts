// Playbooks: what works on X, measured rather than claimed. Format lift on a log axis, two findings
// computed from the sampled posts, and the techniques grouped by what the evidence says.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { eq } from '@cardstack/boxel-ui/helpers';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { LayoutGroup, motion } from 'glimmer-motion';
import type { Format } from '../craft';
import type { Play } from '../playbook';
import type { PostSample } from '../research';
import type { SectionSignature } from './context';
import { VERDICTS, VERDICT_MARK, compact, liftText } from '../shared';
import { SignalChip } from '../kit/signal-chip';
import * as signal from '../kit/signal';
import type { Signal } from '../kit/signal';

const AXIS_MIN_TOP = 2000; // the log axis runs 1× to at least 2,000× (the widest range reaches 1,854×)
const TICKS = [1, 10, 100, 1000];
const BUCKETS = [
  { label: '<1K', lo: 0, hi: 1e3 },
  { label: '1K–10K', lo: 1e3, hi: 1e4 },
  { label: '10K–100K', lo: 1e4, hi: 1e5 },
  { label: '100K–1M', lo: 1e5, hi: 1e6 },
  { label: '1M+', lo: 1e6, hi: Infinity },
];

function median(xs: number[]): number | null {
  if (!xs.length) return null;
  let s = [...xs].sort((a, b) => a - b);
  let m = Math.floor(s.length / 2);
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}

export class PlaybooksSection extends Component<SectionSignature> {
  @tracked showAll = false;

  get fw() {
    return this.args.fw;
  }

  // ── hero ────────────────────────────────────────────────────────────────
  get scored(): Format[] {
    return this.fw.formats.filter(
      (f) => f.rank != null && f.liftMedian != null,
    );
  }
  get stats() {
    return [
      { k: 'Posts sampled', v: this.fw.samples.length },
      { k: 'Formats scored', v: this.scored.length },
      { k: 'Techniques', v: this.fw.plays.length },
    ];
  }

  // ── the lift chart ──────────────────────────────────────────────────────
  get axisTop() {
    return Math.max(
      AXIS_MIN_TOP,
      ...this.scored.map((f) => f.liftHigh ?? f.liftMedian ?? 1),
    );
  }
  pct = (x: number | null | undefined) => {
    let v = Math.max(1, Number(x ?? 1));
    return (Math.log10(v) / Math.log10(this.axisTop)) * 100;
  };
  key4: Signal = { level: 4, why: 'Strong' };
  key3: Signal = { level: 3, why: 'Good' };
  key2: Signal = { level: 2, why: 'Some' };
  key1: Signal = { level: 1, why: 'Weak' };
  get repeatable() {
    return this.scored.filter((f) => (f.repeatability ?? 0) >= 2);
  }
  get chartFormats() {
    return (this.showAll ? this.scored : this.repeatable)
      .slice()
      .sort(
        (a, b) =>
          (b.rank ?? 0) - (a.rank ?? 0) ||
          (b.liftMedian ?? 0) - (a.liftMedian ?? 0),
      );
  }
  get rows() {
    return this.chartFormats.map((f) => {
      let lo = this.pct(f.liftLow ?? f.liftMedian);
      let hi = this.pct(f.liftHigh ?? f.liftMedian);
      let mid = this.pct(f.liftMedian);
      let sig = signal.format(f);
      return {
        sig,
        sigCls: sig.level == null ? 's-none' : `s${sig.level}`,
        f,
        name: f.name ?? '',
        rank: f.rank,
        plan: !!f.inLaunchPlan,
        weak: (f.rank ?? 0) <= 4,
        rankStyle: htmlSafe(
          `width:${(((f.rank ?? 0) / 25) * 100).toFixed(1)}%`,
        ),
        rangeStyle: htmlSafe(
          `left:${lo.toFixed(2)}%;width:${Math.max(0.4, hi - lo).toFixed(2)}%`,
        ),
        dotStyle: htmlSafe(`left:${mid.toFixed(2)}%`),
        value: `${liftText(f.liftMedian)} · ${f.postsN ?? '—'}`,
        aria: `${f.name}: median ${liftText(f.liftMedian)}, range ${liftText(f.liftLow)} to ${liftText(f.liftHigh)}, rank ${f.rank} of 25, ${f.postsN} posts${f.inLaunchPlan ? ', in the launch plan' : ''}. Signal ${signal.levelName(sig.level)}: ${sig.why}. Open the format.`,
      };
    });
  }
  get ticks() {
    return TICKS.map((t) => ({
      label: `${t.toLocaleString('en-US')}×`,
      style: htmlSafe(`left:${this.pct(t).toFixed(2)}%`),
    }));
  }
  get hiddenCount() {
    return this.scored.length - this.repeatable.length;
  }
  get showAllLabel() {
    return this.showAll
      ? 'Only formats that repeat across niches'
      : `Show ${this.hiddenCount} single-niche formats too`;
  }
  toggleAll = () => {
    this.showAll = !this.showAll;
  };

  // ── findings from the sampled posts ─────────────────────────────────────
  get baselined(): PostSample[] {
    return this.fw.samples.filter(
      (p) => p.lift != null && p.authorFollowers != null,
    );
  }
  get buckets() {
    let rows = BUCKETS.map((b) => {
      let xs = this.baselined
        .filter(
          (p) =>
            (p.authorFollowers ?? 0) >= b.lo && (p.authorFollowers ?? 0) < b.hi,
        )
        .map((p) => p.lift as number);
      return { label: b.label, n: xs.length, med: median(xs) };
    }).filter((r) => r.n > 0);
    let top = Math.max(1, ...rows.map((r) => r.med ?? 0));
    return rows.map((r, i) => ({
      ...r,
      lift: liftText(r.med),
      first: i === 0,
      title: `${r.n} posts`,
      style: htmlSafe(`width:${(((r.med ?? 0) / top) * 100).toFixed(1)}%`),
    }));
  }
  get smallNote() {
    let first = this.buckets[0];
    let boxel = this.fw.accounts.find((a) => a.handle === 'boxel_ai');
    let thin =
      first && first.n < 5
        ? `Only ${first.n} sampled post${first.n === 1 ? '' : 's'} under ${first.label.replace('<', '')} followers had a baseline, so read the top bar as a direction. `
        : '';
    let ours =
      boxel?.followers != null
        ? `It still matters for us: @boxel_ai has ${compact(boxel.followers)} followers, so one concrete build post is its best shot.`
        : '';
    return `${thin}${ours}`;
  }
  get saves() {
    let both = this.fw.samples.filter(
      (p) => p.bookmarks != null && p.likes != null,
    );
    let more = both.filter((p) => (p.bookmarks ?? 0) > (p.likes ?? 0));
    let most = [...both].sort(
      (a, b) => (b.bookmarks ?? 0) - (a.bookmarks ?? 0),
    )[0];
    let ratio = both
      .filter((p) => (p.bookmarks ?? 0) >= 50 && (p.likes ?? 0) > 0)
      .sort(
        (a, b) =>
          (b.bookmarks ?? 0) / (b.likes ?? 1) -
          (a.bookmarks ?? 0) / (a.likes ?? 1),
      )[0];
    let snip = (p?: PostSample) => {
      let t = String(p?.text ?? '')
        .replace(/\s+/g, ' ')
        .trim();
      return t.length > 48 ? `${t.slice(0, 46)}…` : t;
    };
    let cells: { big: string; cap: string; card: PostSample | null }[] = [
      {
        big: `${more.length} / ${both.length}`,
        cap: 'sampled posts with more saves than likes',
        card: null,
      },
    ];
    if (most)
      cells.push({
        big: (most.bookmarks ?? 0).toLocaleString('en-US'),
        cap: `saves on @${most.authorHandle}’s “${snip(most)}”`,
        card: most,
      });
    if (ratio && ratio !== most)
      cells.push({
        big: `${ratio.bookmarks} : ${ratio.likes}`,
        cap: `saves to likes on @${ratio.authorHandle}’s “${snip(ratio)}”`,
        card: ratio,
      });
    return cells;
  }

  // ── techniques by verdict ───────────────────────────────────────────────
  get groups() {
    let code = (p: Play) => String(p.code ?? '');
    return VERDICTS.map((v) => ({
      v,
      mark: VERDICT_MARK[v],
      plays: this.fw.plays
        .filter((p) => (p.verdict ?? 'Untested') === v)
        .sort((a, b) => code(a).localeCompare(code(b))),
    })).filter((g) => g.plays.length);
  }
  get verdictOptions() {
    return VERDICTS.map((v) => ({ v, mark: VERDICT_MARK[v] }));
  }
  verdictOf = (p: Play) => p.verdict ?? 'Untested';
  busyKey = (p: Play) => `verdict-${p.id}`;
  setVerdict = (p: Play, verdict: string) => {
    if (this.verdictOf(p) === verdict) return;
    return this.fw.run(
      this.busyKey(p),
      () =>
        (operations(p) as any).setVerdict({
          verdict,
          note: p.verdictNote ?? '',
        }),
      `${p.code} is now ${verdict}. Its evidence note is unchanged; open the play to update it.`,
    );
  };
  openCell = (c: { card: PostSample | null }) => {
    if (c.card) this.fw.open(c.card);
  };
  ariaFor = (p: Play, v: string) => `Set ${p.code} to ${v}`;
  openLabel = (p: Play) => `Open ${p.code} ${p.name}`;
  groupLabel = (p: Play) => `Verdict for ${p.code}`;

  <template>
    <section class='head'>
      <div class='intro'>
        <h1>Playbooks</h1>
        <p class='lede'>What works on X, measured rather than claimed. Every
          format carries its lift over the author’s own median, how many niches
          it repeats in, and the posts behind it. Open source: fork any play
          into your workspace.</p>
      </div>
      <dl class='hero'>
        {{#each this.stats as |s|}}<div><dt>{{s.k}}</dt><dd
            >{{s.v}}</dd></div>{{/each}}
      </dl>
    </section>

    <section class='lift'>
      <div class='lift-head'>
        <div>
          <h2>Show the build. Then show the before and after.</h2>
          <p class='sub'>Median lift with its range, log scale. Rank = lift
            score × repeatability across niches, out of 25.</p>
        </div>
        <ul class='key'>
          <li>Color = signal, median lift weighed by posts:
            <SignalChip @signal={{this.key4}} @size='dot' /><SignalChip
              @signal={{this.key3}}
              @size='dot'
            /><SignalChip @signal={{this.key2}} @size='dot' /><SignalChip
              @signal={{this.key1}}
              @size='dot'
            />
            strong to weak</li>
          <li><b class='plan-tag'>In plan</b>Founder formats the launch uses</li>
        </ul>
      </div>
      <div class='chart'>
        <div class='crow axis-head' aria-hidden='true'>
          <span></span><span class='mono'>Rank /25</span><span></span><span
            class='mono'
          >Median · posts</span>
        </div>
        <ul
          class='rows'
          aria-label='Median lift by post format, with range, on a log scale'
        >
          {{#each this.rows key='f.id' as |r|}}
            <li>
              <button
                type='button'
                class='crow
                  {{r.sigCls}}
                  {{if r.plan "is-plan"}}
                  {{if r.weak "is-weak"}}'
                aria-label={{r.aria}}
                {{on 'click' (fn this.fw.open r.f)}}
              >
                <span class='name'>{{r.name}}{{#if r.plan}}
                    <b class='plan-tag'>In plan</b>{{/if}}</span>
                <span class='rank'><span class='bar'><i
                      style={{r.rankStyle}}
                    ></i></span><b>{{r.rank}}</b></span>
                <span class='track'>
                  {{#each this.ticks as |t|}}<i
                      class='grid'
                      style={{t.style}}
                    ></i>{{/each}}
                  <i class='range' style={{r.rangeStyle}}></i>
                  <i class='dot' style={{r.dotStyle}}></i>
                </span>
                <span class='val'>{{r.value}}</span>
              </button>
            </li>
          {{else}}
            <li><EmptyState
                @title='No formats scored yet'
                @message='Formats arrive from the X planner research.'
                @size='s'
              /></li>
          {{/each}}
        </ul>
        <div class='crow axis' aria-hidden='true'>
          <span></span><span></span>
          <span class='track ticks'>{{#each this.ticks as |t|}}<span
                class='tick'
                style={{t.style}}
              >{{t.label}}</span>{{/each}}</span>
          <span></span>
        </div>
        <div class='crow axis-foot' aria-hidden='true'><span></span><span
          ></span><span>views ÷ the author’s median over ~20 posts</span><span
          ></span></div>
      </div>
      <div class='lift-foot'>
        <p class='sub'>The two founder formats sit an order of magnitude above
          everything a company account posts. Roundups and customer spotlights
          barely clear 1×, yet they fill most brand calendars.</p>
        {{#if this.hiddenCount}}
          <Button
            @size='s'
            @appearance='outlined'
            {{on 'click' this.toggleAll}}
          >{{this.showAllLabel}}</Button>
        {{/if}}
      </div>
    </section>

    <section class='findings'>
      <div class='panel'>
        <h2 class='h3'>Small accounts break out furthest</h2>
        <p class='sub'>Median lift by the author’s follower count,
          {{this.baselined.length}}
          sampled posts with a baseline.</p>
        <ul class='buckets'>
          {{#each this.buckets as |b|}}
            <li title={{b.title}}><span class='bl'>{{b.label}}</span><span
                class='bar {{if b.first "first"}}'
              ><i style={{b.style}}></i></span><span
                class='bl lift'
              >{{b.lift}}</span></li>
          {{/each}}
        </ul>
        {{#if this.smallNote}}<p class='note'>{{this.smallNote}}</p>{{/if}}
      </div>
      <div class='panel'>
        <h2 class='h3'>People save more than they like</h2>
        <p class='sub'>Saves widen reach. Posts worth keeping earn them.</p>
        <div class='nums'>
          {{#each this.saves as |c|}}
            {{#if c.card}}
              <button
                type='button'
                class='num'
                {{on 'click' (fn this.openCell c)}}
              ><b>{{c.big}}</b><span>{{c.cap}}</span></button>
            {{else}}
              <div class='num'><b>{{c.big}}</b><span>{{c.cap}}</span></div>
            {{/if}}
          {{/each}}
        </div>
        <p class='note'>So every Flywheel Playbook ships as a saveable how-to:
          numbered steps, a concrete outcome, one post.</p>
      </div>
    </section>

    <section class='plays'>
      <div class='lift-head'>
        <h2>The
          {{this.fw.plays.length}}
          techniques, and what the evidence says</h2>
        <ul class='key'>
          {{#each this.verdictOptions as |o|}}<li><b
              >{{o.mark}}</b>{{o.v}}</li>{{/each}}
        </ul>
      </div>
      <LayoutGroup>
        {{#each this.groups key='v' as |g|}}
          <div class='group'>
            <h3><span class='gm'>{{g.mark}}</span>
              {{g.v}}
              <span class='count'>{{g.plays.length}}</span></h3>
            <div class='grid'>
              {{#each g.plays key='id' as |p|}}
                <div class='cell' {{motion layoutId=p.id layout=true}}>
                  <button
                    type='button'
                    class='card-btn'
                    aria-label={{this.openLabel p}}
                    {{on 'click' (fn this.fw.open p)}}
                  >
                    {{#let (this.fw.cmp p) as |C|}}<C
                        @format='embedded'
                        @displayContainer={{false}}
                      />{{/let}}
                  </button>
                  <div
                    class='verdicts'
                    role='group'
                    aria-label={{this.groupLabel p}}
                  >
                    {{#each this.verdictOptions as |o|}}
                      <button
                        type='button'
                        class='v {{if (eq o.v (this.verdictOf p)) "on"}}'
                        title={{o.v}}
                        aria-label={{this.ariaFor p o.v}}
                        aria-pressed={{if
                          (eq o.v (this.verdictOf p))
                          'true'
                          'false'
                        }}
                        disabled={{this.fw.isBusy (this.busyKey p)}}
                        {{on 'click' (fn this.setVerdict p o.v)}}
                      >{{o.mark}}</button>
                    {{/each}}
                  </div>
                </div>
              {{/each}}
            </div>
          </div>
        {{else}}
          <EmptyState
            @title='No techniques yet'
            @message='Plays arrive from the X planner research.'
            @size='s'
          />
        {{/each}}
      </LayoutGroup>
    </section>

    <style scoped>
      .head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: flex-end;
        gap: 20px 40px;
      }
      .intro {
        flex: 1 1 420px;
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      h1 {
        margin: 0;
        font: 500 44px/1.05 var(--fw-display, sans-serif);
        letter-spacing: -0.03em;
      }
      .lede {
        margin: 0;
        max-width: 64ch;
        font-size: 16px;
        line-height: 1.6;
        color: var(--fw-ink-2, #3e3d39);
      }
      .hero {
        margin: 0;
        display: flex;
        gap: 28px;
        padding: 18px 20px;
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .hero div {
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .hero dt,
      .mono {
        font: 500 10px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .hero dd {
        margin: 0;
        font: 500 30px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.03em;
      }
      h2 {
        margin: 0;
        font: 500 22px/1.2 var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      h2.h3 {
        font: 600 17px var(--fw-sans, sans-serif);
        letter-spacing: 0;
      }
      .sub,
      .note {
        margin: 4px 0 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .note {
        margin: 0;
        color: var(--fw-ink-2, #3e3d39);
      }
      .lift,
      .plays {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .lift-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: flex-end;
        gap: 10px 20px;
      }
      .key {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 6px 16px;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .key li {
        display: inline-flex;
        align-items: center;
        gap: 6px;
      }
      .key b {
        font-family: var(--fw-mono, monospace);
        color: var(--fw-ink, #131416);
      }
      .chart {
        container-type: inline-size;
        padding: 22px 24px 18px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        display: flex;
        flex-direction: column;
      }
      .rows {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .crow {
        display: grid;
        grid-template-columns: minmax(150px, 240px) 130px minmax(0, 1fr) 96px;
        align-items: center;
        gap: 0 18px;
        min-height: 41px;
        width: 100%;
        box-sizing: border-box;
      }
      button.crow {
        padding: 0 4px;
        margin: 0;
        border: 0;
        background: none;
        color: inherit;
        font: inherit;
        text-align: left;
        cursor: pointer;
        border-radius: 8px;
      }
      button.crow:hover {
        background: var(--fw-sunk, #fafaf8);
      }
      button.crow:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
      }
      .axis-head {
        min-height: 24px;
        padding: 0 4px;
      }
      .name {
        font-size: 14px;
        line-height: 1.3;
      }
      .is-plan .name {
        font-weight: 600;
      }
      .is-weak .name {
        color: var(--fw-muted, #5f5d57);
      }
      .rank {
        display: flex;
        align-items: center;
        gap: 10px;
      }
      .rank .bar {
        flex: 1;
        height: 10px;
      }
      .rank i {
        display: block;
        height: 100%;
        border-radius: 2px;
        background: var(--fw-line-strong, #c9c8c1);
      }
      .is-plan .rank i {
        background: var(--fw-ink, #131416);
      }
      .plan-tag {
        display: inline-block;
        margin-left: 4px;
        padding: 0 5px;
        border: 1px solid var(--fw-ink, #131416);
        border-radius: 4px;
        font: 600 9px/15px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        vertical-align: 2px;
      }
      .key .plan-tag {
        margin: 0 2px 0 0;
      }
      .rank b {
        width: 20px;
        font: 500 11px var(--fw-mono, monospace);
        color: var(--fw-ink-2, #3e3d39);
      }
      .track {
        position: relative;
        align-self: stretch;
        min-height: 24px;
        border-left: 1px solid var(--fw-line-strong, #c9c8c1);
      }
      .track i {
        position: absolute;
        top: 50%;
      }
      .track .grid {
        top: 0;
        bottom: 0;
        width: 0;
        border-left: 1px dotted var(--fw-line, #deddd7);
      }
      .track .range {
        height: 2px;
        margin-top: -1px;
        background: var(--fw-line-strong, #c9c8c1);
      }
      .track .dot {
        width: 12px;
        height: 12px;
        margin: -6px 0 0 -6px;
        border-radius: 50%;
        box-sizing: border-box;
        background: var(--fw-panel, #fff);
        border: 2px solid var(--fw-line-strong, #c9c8c1);
      }
      /* The chart's only color: each format's signal (kit/signal.ts format()). */
      .s4 .range,
      .s4 .dot {
        background: var(--sig-4, #1b4a10);
        border-color: var(--sig-4, #1b4a10);
      }
      .s3 .range,
      .s3 .dot {
        background: var(--sig-3, #386f1b);
        border-color: var(--sig-3, #386f1b);
      }
      .s2 .range,
      .s2 .dot {
        background: var(--sig-2, #5a9322);
        border-color: var(--sig-2, #5a9322);
      }
      .s1 .range,
      .s1 .dot {
        background: var(--sig-1, #86b52a);
        border-color: var(--sig-1, #86b52a);
      }
      .is-plan .dot {
        width: 16px;
        height: 16px;
        margin: -8px 0 0 -8px;
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 1px;
      }
      .val {
        font: 12px var(--fw-mono, monospace);
      }
      .is-plan .val {
        font-weight: 600;
      }
      .axis {
        min-height: 30px;
        padding: 0 4px;
        align-items: end;
      }
      .ticks {
        border-left-color: transparent;
      }
      .tick {
        position: absolute;
        bottom: 0;
        transform: translateX(-50%);
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .axis-foot {
        min-height: 22px;
        padding: 0 4px;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .lift-foot {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: 10px 20px;
      }
      .lift-foot .sub {
        max-width: 80ch;
        color: var(--fw-ink-2, #3e3d39);
      }
      .findings {
        display: grid;
        grid-template-columns: repeat(2, minmax(0, 1fr));
        gap: 24px;
      }
      .panel {
        display: flex;
        flex-direction: column;
        gap: 14px;
        padding: 22px 22px 24px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .panel .sub {
        margin-top: -8px;
      }
      .buckets {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
        gap: 12px;
      }
      .buckets li {
        display: grid;
        grid-template-columns: 84px minmax(0, 1fr) 48px;
        gap: 12px;
        align-items: center;
      }
      .bl {
        font: 12px var(--fw-mono, monospace);
      }
      .bl.lift {
        font-weight: 600;
      }
      .buckets .bar {
        height: 22px;
        border-radius: 3px;
        background: var(--fw-track, #e6e5e0);
        overflow: hidden;
      }
      .buckets .bar i {
        display: block;
        height: 100%;
        background: var(--fw-line-strong, #c9c8c1);
      }
      .buckets .bar.first i {
        background: var(--fw-ink, #131416);
      }
      .nums {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(150px, 100%), 1fr));
        gap: 16px;
      }
      .num {
        display: flex;
        flex-direction: column;
        gap: 8px;
        text-align: left;
      }
      button.num {
        padding: 0;
        border: 0;
        background: none;
        color: inherit;
        font: inherit;
        cursor: pointer;
      }
      button.num:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
      }
      .num b {
        font: 500 30px/1 var(--fw-display, sans-serif);
        letter-spacing: -0.03em;
      }
      .num span {
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .group {
        display: flex;
        flex-direction: column;
        gap: 10px;
        margin-bottom: 14px;
      }
      .group h3 {
        margin: 0;
        display: flex;
        align-items: baseline;
        gap: 8px;
        font-size: 14px;
        font-weight: 600;
      }
      .gm {
        font: 600 13px var(--fw-mono, monospace);
      }
      .count {
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .grid {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(340px, 100%), 1fr));
        gap: 12px;
        align-items: stretch;
      }
      .cell {
        display: flex;
        flex-direction: column;
        border-radius: 10px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .card-btn {
        flex: 1;
        display: flex;
        flex-direction: column;
        padding: 0;
        border: 0;
        background: none;
        color: inherit;
        font: inherit;
        text-align: left;
        cursor: pointer;
      }
      .card-btn:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: -2px;
      }
      .verdicts {
        display: flex;
        justify-content: flex-end;
        gap: 4px;
        padding: 6px 10px 8px 74px;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .v {
        width: 30px;
        height: 26px;
        border-radius: 6px;
        border: 1px solid var(--fw-line, #deddd7);
        background: var(--fw-panel, #fff);
        color: var(--fw-muted, #5f5d57);
        font: 600 12px var(--fw-mono, monospace);
        cursor: pointer;
      }
      .v:hover {
        border-color: var(--fw-line-strong, #c9c8c1);
        color: var(--fw-ink, #131416);
      }
      .v.on {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
        color: var(--fw-panel, #fff);
      }
      .v:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 1px;
      }
      @container (max-width: 900px) {
        .findings {
          grid-template-columns: minmax(0, 1fr);
        }
      }
      @container (max-width: 700px) {
        .crow {
          grid-template-columns: minmax(0, 1fr) 76px;
          grid-template-areas: 'name val' 'rank rank' 'track track';
          gap: 6px 12px;
          padding: 10px 4px 12px;
        }
        .rows li + li {
          border-top: 1px solid var(--fw-line-soft, #eae9e4);
        }
        .crow > :nth-child(1) {
          grid-area: name;
        }
        .crow > :nth-child(2) {
          grid-area: rank;
          max-width: 160px;
        }
        .crow > :nth-child(3) {
          grid-area: track;
        }
        .crow > :nth-child(4) {
          grid-area: val;
          text-align: right;
        }
        .axis-head,
        .axis-foot > :nth-child(-n + 2),
        .axis > :nth-child(-n + 2),
        .axis > :nth-child(4),
        .axis-foot > :nth-child(4) {
          display: none;
        }
        .chart {
          padding: 14px;
        }
        h1 {
          font-size: 34px;
        }
        .hero {
          gap: 18px;
        }
        .hero dd {
          font-size: 24px;
        }
      }
    </style>
  </template>
}
