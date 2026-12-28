// Pulse: what X is arguing about in our field, over four horizons. Every dot is a sampled post.
import * as sig from '../kit/signal';
import { levelName } from '../kit/signal';
import { SignalChip } from '../kit/signal-chip';
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn, array } from '@ember/helper';
import { Button } from '@cardstack/pretui/components/button';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { Choreo } from '@cardstack/choreo';
import { LanePlot, type Lane } from '../kit/lane-plot';
import type { PostSample, Conversation } from '../research';
import type { SectionSignature } from './context';
import {
  HORIZONS,
  HORIZON_LABEL,
  compact,
  liftText,
  shortDate,
  dayTime,
} from '../shared';

const laneSpring = { stiffness: 320, damping: 34 };

export function postDetail(p: PostSample) {
  let t = String(p.text ?? '')
    .replace(/\s+/g, ' ')
    .trim();
  return {
    title: `@${p.authorHandle ?? '?'} · ${shortDate(p.postedAt)}`,
    body: t.length > 160 ? `${t.slice(0, 157)}…` : t,
    stats: [
      { k: 'views', v: compact(p.impressions) },
      {
        k: 'their usual',
        v: p.authorMedianViews ? compact(p.authorMedianViews) : '—',
      },
      { k: 'lift', v: p.lift ? liftText(p.lift) : '—' },
    ],
    foot: 'Click to pin it beside the chart',
  };
}

export class PulseSection extends Component<SectionSignature> {
  @tracked horizon = 'All';
  @tracked selConv: string | null = null;
  @tracked selPost: string | null = null;

  get fw() {
    return this.args.fw;
  }
  get horizonOptions() {
    return [
      { value: 'All', label: 'All horizons' },
      ...HORIZONS.map((h) => ({ value: h, label: HORIZON_LABEL[h] })),
    ];
  }
  setHorizon = (v: string) => {
    this.horizon = v;
  };
  get convs() {
    let order = (h?: string | null) => HORIZONS.indexOf(h ?? '');
    return this.fw.convs
      .filter((c) => c.stage !== 'Gone')
      .filter((c) => this.horizon === 'All' || c.horizon === this.horizon)
      .sort(
        (a, b) =>
          order(a.horizon) - order(b.horizon) || (a.rank ?? 9) - (b.rank ?? 9),
      );
  }
  get lanes(): Lane[] {
    return this.convs.map((c) => {
      let posts = ((c.evidence ?? []) as PostSample[]).filter(Boolean);
      let mine = this.fw.drafts.filter(
        (d) =>
          (d.conversation as any)?.id === c.id &&
          d.scheduledFor &&
          d.status !== 'Dropped',
      );
      return {
        id: c.id,
        label: c.name ?? '',
        sublabel: `${levelName(sig.conversation({ stage: c.stage, rank: c.rank, evidenceCount: posts.length }).level)} signal · ${c.stage ?? 'Watch'} · ${posts.length} posts`,
        group: HORIZON_LABEL[c.horizon ?? ''] ?? c.horizon ?? '',
        points: posts
          .filter((p) => p.postedAt)
          .map((p) => ({
            id: p.id,
            at: p.postedAt as any,
            value: p.impressions ?? null,
            weight: p.lift,
            level: sig.researchPost(p).level,
            detail: postDetail(p),
          })),
        marks: mine.map((d) => ({
          at: d.scheduledFor as any,
          label: `Ours: ${dayTime(d.scheduledFor)}`,
        })),
        due: (c.batchDeadline as any) ?? null,
      };
    });
  }
  get span() {
    let start = this.fw.app.horizonStart
      ? new Date(this.fw.app.horizonStart as any)
      : new Date(this.fw.now.getTime() - 42 * 864e5);
    let end = this.fw.launch ?? new Date(this.fw.now.getTime() + 14 * 864e5);
    return { start, end };
  }
  pickLane = (id: string) => {
    this.selConv = id;
    this.selPost = null;
  };
  pickPoint = (laneId: string, id: string) => {
    this.selConv = laneId;
    this.selPost = id;
  };
  backToConv = () => {
    this.selPost = null;
  };
  sig4 = { level: 4 as const, why: '' };
  sig3 = { level: 3 as const, why: '' };
  sig2 = { level: 2 as const, why: '' };
  sig1 = { level: 1 as const, why: '' };
  get convSignal() {
    let c = this.currentConv;
    return c
      ? sig.conversation({
          stage: c.stage,
          rank: c.rank,
          evidenceCount: ((c.evidence ?? []) as any[]).filter(Boolean).length,
        })
      : null;
  }
  get postSignal() {
    return this.currentPost ? sig.researchPost(this.currentPost as any) : null;
  }
  get currentConv(): Conversation | null {
    return (
      this.fw.convs.find((c) => c.id === this.selConv) ?? this.convs[0] ?? null
    );
  }
  get currentPost(): PostSample | null {
    if (!this.selPost) return null;
    for (let c of this.fw.convs) {
      let p = ((c.evidence ?? []) as PostSample[]).find(
        (x) => x?.id === this.selPost,
      );
      if (p) return p;
    }
    return null;
  }
  get batches() {
    return HORIZONS.map((h) => ({
      h,
      label: HORIZON_LABEL[h],
      convs: this.fw.convs
        .filter((c) => c.horizon === h && c.stage !== 'Gone')
        .sort((a, b) => (a.rank ?? 9) - (b.rank ?? 9))
        .slice(0, 3)
        .map((c) => ({
          c,
          drafts: this.fw.drafts.filter(
            (d) =>
              (d.conversation as any)?.id === c.id && d.status !== 'Dropped',
          ).length,
        })),
    }));
  }
  requestSweep = () =>
    this.fw.run(
      'sweep',
      () =>
        this.fw.appOps.atomic((b: any) => [
          b.newRequest({
            title: `Zeitgeist sweep ${shortDate(new Date())}`,
            question:
              'Re-run every live conversation’s tracked phrases over its horizon and count posts over 5K views.',
            priority: 'High',
            kind: 'Sweep',
            brief: null,
          }),
        ]),
      'Sweep requested. It waits as a draft for Claude to scope, then goes to Grok.',
    );

  <template>
    <section class='head'>
      <div>
        <h1>Pulse</h1>
        <p class='lede'>What X is arguing about, over four horizons. Each
          conversation in a top 3 gets a batch of posts, shipped before it
          fades. Never post into a dead conversation.</p>
      </div>
      <div class='sweep'>
        <span>{{if
            this.fw.app.sweepNote
            this.fw.app.sweepNote
            'Sweeps are read-only Grok requests.'
          }}</span>
        <Button
          @appearance='accent'
          @tone='attention'
          @busy={{this.fw.isBusy 'sweep'}}
          {{on 'click' this.requestSweep}}
        >Request a sweep</Button>
      </div>
    </section>

    <section class='pulse'>
      <div class='pulse-head'>
        <h2>What’s actually happening on X</h2>
        <div class='seg'><SegmentedControl
            @options={{this.horizonOptions}}
            @value={{this.horizon}}
            @onValueChange={{this.setHorizon}}
            @label='Horizon'
          /></div>
      </div>
      <div class='pulse-body'>
        <div class='chart'>
          <Choreo as |c|>
            <LanePlot
              @lanes={{this.lanes}}
              @start={{this.span.start}}
              @end={{this.span.end}}
              @now={{this.fw.now}}
              @endLabel='LAUNCH'
              @selectedLane={{this.currentConv.id}}
              @selectedPoint={{this.selPost}}
              @onSelectLane={{this.pickLane}}
              @onSelectPoint={{this.pickPoint}}
              @label='Conversations over time'
            />
            <c.Parallel>
              <c.Move @of={{c.moved 'lane'}} @spring={{laneSpring}} />
              <c.Tween
                @of={{c.inserted 'lane'}}
                @opacity={{array 0 1}}
                @y={{array 10 0}}
                @duration={{0.24}}
              />
              <c.Tween
                @of={{c.removed 'lane'}}
                @opacity={{array 1 0}}
                @duration={{0.16}}
              />
            </c.Parallel>
          </Choreo>
          <ul class='legend'>
            <li class='sigkey'>Dot color is the post’s signal:
              <SignalChip @signal={{this.sig4}} @size='dot' /><SignalChip
                @signal={{this.sig3}}
                @size='dot'
              /><SignalChip @signal={{this.sig2}} @size='dot' /><SignalChip
                @signal={{this.sig1}}
                @size='dot'
              />
              strong to weak, grey unrated</li>
            <li><span class='k big'></span>bigger = beat their usual by more</li>
            <li><span class='k ours'></span>ours, scheduled</li>
            <li><span class='k due'></span>our batch due</li>
          </ul>
          <p class='fine'>Sampled, not the whole feed. Hover a dot for the post;
            click it to pin it. A row with one or two dots is barely sampled,
            not proof it is small. Views are on a log scale inside each row.</p>
        </div>
        <aside class='panel'>
          {{#if this.currentPost}}
            <span class='eyebrow'>The post
              <SignalChip @signal={{this.postSignal}} @show='why' /></span>
            <div class='item'>{{#let (this.fw.cmp this.currentPost) as |C|}}<C
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}</div>
            <div class='row'>
              <Button
                @size='s'
                @appearance='outlined'
                {{on 'click' this.backToConv}}
              >← The conversation</Button>
              <Button
                @size='s'
                @appearance='plain'
                {{on 'click' (fn this.fw.open this.currentPost)}}
              >Open post</Button>
            </div>
          {{else if this.currentConv}}
            <span class='eyebrow'>The conversation
              <SignalChip @signal={{this.convSignal}} @show='why' /></span>
            <div class='item'>{{#let (this.fw.cmp this.currentConv) as |C|}}<C
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}</div>
            {{#if this.currentConv.ourAngle}}<p class='angle'><b>Our angle.</b>
                {{this.currentConv.ourAngle}}</p>{{/if}}
            <Button
              @size='s'
              @appearance='accent'
              @tone='primary'
              {{on 'click' (fn this.fw.open this.currentConv)}}
            >Open the conversation</Button>
          {{else}}
            <EmptyState
              @title='No conversations yet'
              @message='Request a sweep, or have Claude add conversations from a delivery.'
              @size='s'
            />
          {{/if}}
        </aside>
      </div>
    </section>

    <h2 class='sub'>Batches by horizon</h2>
    <section class='batches'>
      {{#each this.batches as |b|}}
        <div class='col'>
          <h3>{{b.label}}</h3>
          {{#each b.convs as |x|}}
            <button
              type='button'
              class='card-btn'
              {{on 'click' (fn this.fw.open x.c)}}
            >
              {{#let (this.fw.cmp x.c) as |C|}}<C
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}
              <span class='drafts-n'>{{x.drafts}} drafts in the batch</span>
            </button>
          {{else}}<p class='quiet'>Nothing ranked.</p>{{/each}}
        </div>
      {{/each}}
    </section>

    <section class='how'>
      <h2 class='sub'>How a revision runs</h2>
      <ol>
        <li class='agent'><span>01 · GROK · READ-ONLY</span><b>Sweep</b>Re-run
          each conversation’s tracked phrases over its horizon; count posts over
          5K views.</li>
        <li class='agent'><span>02 · CLAUDE</span><b>Re-rank</b>Top 3 per
          horizon by volume and momentum. Every card gets a revision line: date,
          rank, stage, why.</li>
        <li class='agent'><span>03 · RULES</span><b>Stage</b>Peak when people
          post about the conversation itself. Fading when volume halves for two
          sweeps.</li>
        <li><span>04 · CLAUDE → YOU</span><b>Batch</b>New top-3 entries get
          drafts: replies and quote posts first, then originals. You approve
          each one.</li>
        <li><span>05 · YOU</span><b>Kill</b>Fading before the batch ships?
          Unshipped posts are dropped, never posted late.</li>
      </ol>
    </section>
    <style scoped>
      .head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: flex-end;
        gap: 16px 28px;
      }
      .head > div {
        display: flex;
        flex-direction: column;
        gap: 10px;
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
      .sweep {
        display: flex;
        align-items: center;
        gap: 14px;
        padding: 12px 14px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
        max-width: 520px;
      }
      .pulse {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .pulse-head {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: center;
        gap: 12px;
      }
      .seg {
        max-width: 100%;
        overflow-x: auto;
        scrollbar-width: none;
      }
      .pulse-head h2,
      h2.sub {
        margin: 0;
        font: 500 22px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .pulse-body {
        display: flex;
        flex-wrap: wrap;
        gap: 24px;
        align-items: flex-start;
      }
      .chart {
        flex: 999 1 640px;
        min-width: 0;
        padding: 14px 20px 14px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .legend {
        margin: 12px 0 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 6px 16px;
        font-size: 12px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .sigkey {
        gap: 3px;
      }
      .legend li {
        display: inline-flex;
        align-items: center;
        gap: 6px;
      }
      .k {
        display: inline-block;
        background: var(--fw-ink, #131416);
      }
      .k.dot {
        width: 9px;
        height: 9px;
        border-radius: 50%;
      }
      .k.big {
        width: 14px;
        height: 14px;
        border-radius: 50%;
      }
      .k.ours {
        width: 9px;
        height: 9px;
        border-radius: 2px;
        background: var(--fw-accent, #131416);
        box-shadow: 0 0 0 1px var(--fw-ring, #131416);
      }
      .k.due {
        width: 12px;
        height: 0;
        border-top: 1.5px dashed var(--fw-ink, #131416);
        background: none;
      }
      .fine,
      .quiet {
        margin: 8px 0 0;
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .panel {
        flex: 1 1 360px;
        max-width: 440px;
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
      .item,
      .card-btn {
        display: flex;
        flex-direction: column;
        border-radius: 14px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .card-btn {
        all: unset;
        display: flex;
        flex-direction: column;
        border-radius: 14px;
        overflow: hidden;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        cursor: pointer;
      }
      .card-btn:hover {
        border-color: var(--fw-line-strong, #c9c8c1);
      }
      .card-btn:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .row {
        display: flex;
        gap: 8px;
      }
      .angle {
        margin: 0;
        font-size: 14px;
        padding: 12px 14px;
        border-radius: 12px;
        background: var(--fw-panel, #fff);
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      .batches {
        display: grid;
        grid-template-columns: repeat(4, minmax(0, 1fr));
        gap: 16px;
        align-items: start;
        margin-top: -12px;
      }
      .col {
        display: flex;
        flex-direction: column;
        gap: 10px;
        min-width: 0;
      }
      h3 {
        margin: 0;
        font-size: 14px;
        font-weight: 600;
      }
      .drafts-n {
        padding: 6px 18px 10px;
        font: 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .how ol {
        margin: 14px 0 0;
        padding: 0;
        list-style: none;
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(200px, 100%), 1fr));
        gap: 12px;
      }
      .how li {
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding: 16px;
        border-radius: 14px;
        border: 1px solid var(--fw-line, #deddd7);
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .how li.agent {
        border-style: dashed;
        border-color: var(--fw-line-strong, #c9c8c1);
      }
      .how li span {
        font: 500 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .how li b {
        font-size: 15px;
        color: var(--fw-ink, #131416);
      }
      @container (max-width: 1000px) {
        .batches {
          grid-template-columns: repeat(2, minmax(0, 1fr));
        }
      }
      @container (max-width: 620px) {
        .batches {
          grid-template-columns: minmax(0, 1fr);
        }
        h1 {
          font-size: 30px;
        }
      }
    </style>
  </template>
}
