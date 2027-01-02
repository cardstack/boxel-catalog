// Our posts: how @boxel_ai and @cardstack posts perform, who engages with them (people or bots),
// and Claude's critique with the formats to try instead. Grok fetches everything read-only
// (owned-posts pulls, weekly metric captures, engagement checks); Claude writes the critique.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { Button } from '@cardstack/pretui/components/button';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { StatusChip } from '@cardstack/pretui/components/status-chip';
import { ourPost } from '../kit/signal';
import { SignalChip } from '../kit/signal-chip';
import { LanePlot, type Lane } from '../kit/lane-plot';
import { signalsFor, verdictFor, type Verdict } from '../kit/engagement';
import { compact, shortDate, dayTime, ago } from '../shared';
import type { PostSample, Engager, ResearchRequest } from '../research';
import type { Account } from '../network';
import type { Idea } from '../plan';
import type { Format } from '../craft';
import type { SectionSignature } from './context';

const DAY = 864e5;
const lower = (s: unknown) => String(s ?? '').toLowerCase();
const time = (d: unknown) => (d ? new Date(d as any).getTime() : NaN);
function median(xs: number[]) {
  let v = xs.filter((x) => Number.isFinite(x)).sort((a, b) => a - b);
  if (!v.length) return null;
  let m = Math.floor(v.length / 2);
  return v.length % 2 ? v[m] : (v[m - 1] + v[m]) / 2;
}
const pct = (x: number | null) =>
  x == null ? '—' : x === 0 ? '0%' : `${(x * 100).toFixed(x < 0.01 ? 2 : 1)}%`;

interface Metrics {
  views: number | null;
  likes: number;
  replies: number;
  reposts: number;
  quotes: number;
  saves: number;
  at: unknown;
}
const VERDICTS: Verdict[] = ['Person', 'Unclear', 'Likely bot'];
const SIGNAL_NAME: Record<string, string> = {
  new: 'new account',
  avatar: 'default avatar',
  audience: 'under 10 followers',
  ratio: 'follows far more than follow back',
  digits: 'number handle',
  firehose: '100+ posts a day',
  generic: 'generic reply',
  promo: 'promo bio',
};

export class PostsSection extends Component<SectionSignature> {
  @tracked acct = 'all';

  get fw() {
    return this.args.fw;
  }

  // ── which accounts ──────────────────────────────────────────────────────
  get owned(): Account[] {
    return this.fw.accounts.filter((a) => a.role === 'Company');
  }
  get acctOptions() {
    return [
      { value: 'all', label: 'Both' },
      ...this.owned.map((a) => ({
        value: lower(a.handle),
        label: `@${a.handle}`,
      })),
    ];
  }
  setAcct = (v: string) => {
    this.acct = v;
  };
  get shown(): string[] {
    let all = this.owned.map((a) => lower(a.handle));
    return this.acct === 'all' ? all : all.filter((h) => h === this.acct);
  }

  // ── posts and their numbers ─────────────────────────────────────────────
  postsOf = (handle: string): PostSample[] =>
    this.fw.samples
      .filter((p) => lower(p.authorHandle) === handle)
      .sort((a, b) => time(b.postedAt) - time(a.postedAt));
  get posts(): PostSample[] {
    return this.shown
      .flatMap((h) => this.postsOf(h))
      .sort((a, b) => time(b.postedAt) - time(a.postedAt));
  }
  readingsOf = (p: PostSample) =>
    this.fw.readings
      .filter(
        (r) =>
          (r.post as any)?.id === p.id || (r.postId && r.postId === p.postId),
      )
      .sort((a, b) => time(a.capturedAt) - time(b.capturedAt));
  /** The newest numbers for a post: its latest reading, else the numbers it was delivered with. */
  metrics = (p: PostSample): Metrics => {
    let r = this.readingsOf(p).at(-1);
    let s: any = r ?? p;
    return {
      views: s.impressions ?? null,
      likes: s.likes ?? 0,
      replies: s.replies ?? 0,
      reposts: s.reposts ?? 0,
      quotes: s.quotes ?? 0,
      saves: s.bookmarks ?? 0,
      at: r ? r.capturedAt : p.capturedAt,
    };
  };
  engRate = (m: Metrics) =>
    m.views ? (m.likes + m.replies + m.reposts + m.quotes) / m.views : null;

  get stats() {
    let now = this.fw.now.getTime();
    return this.shown.map((h) => {
      let posts = this.postsOf(h);
      let ms = posts.map((p) => ({ p, m: this.metrics(p) }));
      let best = [...ms].sort((a, b) => (b.m.views ?? 0) - (a.m.views ?? 0))[0];
      let acct = this.owned.find((a) => lower(a.handle) === h);
      return {
        handle: h,
        followers: acct?.followers != null ? compact(acct.followers) : '—',
        n: posts.length,
        recent: posts.filter((p) => now - time(p.postedAt) < 30 * DAY).length,
        medViews: compact(median(ms.map((x) => x.m.views ?? NaN))),
        medEng: pct(median(ms.map((x) => this.engRate(x.m) ?? NaN))),
        medSaves: pct(
          median(ms.map((x) => (x.m.views ? x.m.saves / x.m.views : NaN))),
        ),
        best: best?.p ?? null,
        bestLine: best
          ? `${compact(best.m.views)} views · ${shortDate(best.p.postedAt)}`
          : '',
      };
    });
  }

  // ── chart ───────────────────────────────────────────────────────────────
  get span() {
    let ts = this.posts.map((p) => time(p.postedAt)).filter(Number.isFinite);
    let end = this.fw.now;
    let start = ts.length
      ? new Date(Math.min(...ts) - 3 * DAY)
      : new Date(end.getTime() - 90 * DAY);
    return { start, end };
  }
  get lanes(): Lane[] {
    return this.shown.map((h) => {
      let posts = this.postsOf(h);
      let med = median(posts.map((p) => this.metrics(p).views ?? NaN));
      return {
        id: h,
        label: `@${h}`,
        sublabel: posts.length
          ? `${posts.length} posts · median ${compact(med)} views`
          : 'no posts yet',
        points: posts.map((p) => {
          let m = this.metrics(p);
          let er = this.engRate(m);
          return {
            id: p.id,
            at: p.postedAt as any,
            value: m.views,
            weight: m.likes + m.replies + m.reposts + m.quotes,
            level: ourPost(m.views, med, m.saves, m.replies).level,
            detail: {
              title: String(p.text ?? '')
                .replace(/\s+/g, ' ')
                .slice(0, 140),
              stats: [
                { k: 'Views', v: compact(m.views) },
                { k: 'Engaged', v: pct(er) },
                { k: 'Replies', v: compact(m.replies) },
                { k: 'Saves', v: compact(m.saves) },
              ],
              foot: `${dayTime(p.postedAt)}${med ? ` · ${m.views && m.views >= med ? 'above' : 'below'} the account's median` : ''}`,
            },
          };
        }),
      };
    });
  }
  get viewRange() {
    let v = this.posts
      .map((p) => this.metrics(p).views ?? 0)
      .filter((x) => x > 0);
    return {
      min: Math.max(1, Math.min(...v, 100) / 2),
      max: Math.max(...v, 1000) * 1.5,
    };
  }
  openPoint = (_lane: string, id: string) => {
    let p = this.posts.find((x) => x.id === id);
    if (p) this.fw.open(p);
  };

  // ── table ───────────────────────────────────────────────────────────────
  get rows() {
    let meds = new Map(
      this.shown.map((h) => [
        h,
        median(this.postsOf(h).map((x) => this.metrics(x).views ?? NaN)),
      ]),
    );
    return this.posts.slice(0, 60).map((p) => {
      let m = this.metrics(p);
      let rs = this.readingsOf(p);
      let prev: any =
        rs.length >= 2 ? rs[rs.length - 2] : rs.length === 1 ? p : null;
      let dv =
        prev && m.views != null && prev.impressions != null
          ? m.views - prev.impressions
          : null;
      return {
        p,
        date: shortDate(p.postedAt),
        handle: `@${p.authorHandle}`,
        text: String(p.text ?? '').replace(/\s+/g, ' '),
        views: compact(m.views),
        likes: compact(m.likes),
        replies: compact(m.replies),
        reposts: compact(m.reposts + m.quotes),
        saves: compact(m.saves),
        eng: pct(this.engRate(m)),
        sig: ourPost(
          m.views,
          meds.get(lower(p.authorHandle)) ?? null,
          m.saves,
          m.replies,
        ),
        delta:
          dv == null
            ? ''
            : `${dv >= 0 ? '+' : ''}${compact(dv)} since ${shortDate(prev.capturedAt ?? p.capturedAt)}`,
        readings: rs.length,
      };
    });
  }

  // ── who engages ─────────────────────────────────────────────────────────
  engagersOf = (h: string): Engager[] =>
    this.fw.engagers.filter((e) =>
      lower(e.ownedAccounts).split(/\s+/).includes(h),
    );
  get quality() {
    return this.shown.map((h) => {
      let touches = (e: Engager) =>
        (e.likes ?? 0) + (e.replies ?? 0) + (e.reposts ?? 0) + (e.quotes ?? 0);
      // Our own accounts (self-replies, cross-posts) aren't audience: count them apart.
      let ours = new Set(this.owned.map((a) => lower(a.handle)));
      let all = this.engagersOf(h);
      let own = all.filter((e) => ours.has(lower(e.handle)));
      let es = all.filter((e) => !ours.has(lower(e.handle)));
      let ownTouches = own.reduce((n, e) => n + touches(e), 0);
      let allTouches = all.reduce((n, e) => n + touches(e), 0);
      let by = (v: Verdict) => es.filter((e) => verdictFor(e as any) === v);
      let total = es.reduce((n, e) => n + touches(e), 0) || 1;
      let bars = VERDICTS.map((v) => {
        let list = by(v);
        let t = list.reduce((n, e) => n + touches(e), 0);
        let share = t / total;
        return {
          v,
          cls:
            v === 'Likely bot'
              ? 'q-bot'
              : v === 'Person'
                ? 'q-person'
                : 'q-unclear',
          accounts: `${list.length} account${list.length === 1 ? '' : 's'}`,
          share: `${Math.round(share * 100)}%`,
          style: htmlSafe(`flex-grow:${Math.max(t, 0.0001)}`),
        };
      });
      let sig = new Map<string, number>();
      for (let e of es)
        for (let s of signalsFor(e as any))
          if (s.kind === 'risk')
            sig.set(
              SIGNAL_NAME[s.key] ?? s.key,
              (sig.get(SIGNAL_NAME[s.key] ?? s.key) ?? 0) + 1,
            );
      return {
        handle: h,
        n: es.length,
        ownLine: ownTouches
          ? `Our own accounts made ${ownTouches} of the ${allTouches} engagements (${own.map((e) => `@${e.handle}`).join(', ')}); they're left out above.`
          : '',
        bars,
        signals: [...sig]
          .sort((a, b) => b[1] - a[1])
          .slice(0, 5)
          .map(([label, n]) => ({ label, n })),
        bots: by('Likely bot')
          .sort((a, b) => touches(b) - touches(a))
          .slice(0, 5),
        people: by('Person')
          .sort((a, b) => (b.followers ?? 0) - (a.followers ?? 0))
          .slice(0, 5),
      };
    });
  }
  get anyEngagers() {
    return this.quality.some((q) => q.n > 0);
  }

  // ── Grok's requests, Claude's critique ──────────────────────────────────
  get jobs(): { r: ResearchRequest; what: string; when: string }[] {
    let pick = (re: RegExp, what: string) =>
      this.fw.requests
        .filter((r) => re.test(r.id) && r.status !== 'Cancelled')
        .sort((a, b) => time(b.requestedAt) - time(a.requestedAt))
        .slice(0, 1)
        .map((r) => ({
          r,
          what,
          when:
            r.status === 'Delivered' || r.status === 'Interpreted'
              ? `delivered ${ago(r.deliveredAt as any)}`
              : r.notBefore && time(r.notBefore) > this.fw.now.getTime()
                ? `runs ${dayTime(r.notBefore)}`
                : r.status === 'Claimed'
                  ? `Grok started ${ago(r.claimedAt as any)}`
                  : 'waiting for Grok',
        }));
    return [
      ...pick(/\/ResearchRequest\/owned-posts/, 'Pull the posts'),
      ...pick(/\/ResearchRequest\/engagement-check/, 'Who engages'),
      ...pick(/\/ResearchRequest\/metric-capture/, 'Next reading'),
    ];
  }
  get critique() {
    let ids = new Set(
      this.fw.requests
        .filter((r) => /owned-posts|engagement-check/.test(r.id))
        .map((r) => r.id),
    );
    return this.fw.reads.find((i) => ids.has((i.request as any)?.id)) ?? null;
  }
  get formatIdeas(): { idea: Idea; format: Format | null }[] {
    return this.fw.ideas
      .filter((i) => i.heardFrom === 'Our posts critique')
      .map((idea) => ({
        idea,
        format:
          this.fw.formats.find(
            (f) => f.name && lower(idea.target).includes(lower(f.name)),
          ) ?? null,
      }));
  }

  <template>
    <section class='head'>
      <div>
        <span class='eyebrow'>Our posts{{#each this.owned as |a|}}
            · @{{a.handle}}{{/each}}</span>
        <h1>How our posts do</h1>
        <p class='lede'>Every post from the company accounts, its numbers
          re-read each week, who engages with it (people or bots), and Claude's
          critique with formats to try instead. Grok fetches; Claude reads.</p>
      </div>
      <SegmentedControl
        @options={{this.acctOptions}}
        @value={{this.acct}}
        @onValueChange={{this.setAcct}}
        @label='Account'
      />
    </section>

    <section class='jobs' aria-label='Grok requests behind this board'>
      {{#each this.jobs as |j|}}
        <button type='button' class='job' {{on 'click' (fn this.fw.open j.r)}}>
          <span class='eyebrow'>{{j.what}}</span>
          <StatusChip @value={{j.r.status}} />
          <span class='when'>{{j.when}}</span>
        </button>
      {{/each}}
    </section>

    {{#if this.posts.length}}
      <section class='stats'>
        {{#each this.stats as |s|}}
          <div class='stat-card'>
            <span class='eyebrow'>@{{s.handle}}
              ·
              {{s.followers}}
              followers</span>
            <dl>
              <div><dt>Posts</dt><dd>{{s.n}}</dd></div>
              <div><dt>Last 30 days</dt><dd>{{s.recent}}</dd></div>
              <div><dt>Median views</dt><dd>{{s.medViews}}</dd></div>
              <div><dt>Engaged</dt><dd>{{s.medEng}}</dd></div>
              <div><dt>Saved</dt><dd>{{s.medSaves}}</dd></div>
            </dl>
            {{#if s.best}}
              <button
                type='button'
                class='best'
                {{on 'click' (fn this.fw.open s.best)}}
              ><span class='eyebrow'>Best</span> {{s.bestLine}}</button>
            {{/if}}
          </div>
        {{/each}}
      </section>

      <section class='panel'>
        <div class='p-head'>
          <h2>Views per post</h2>
          <span class='aside'>Log scale. Dot size is engagement. Hover for the
            numbers; click to open the post.</span>
        </div>
        <LanePlot
          @lanes={{this.lanes}}
          @start={{this.span.start}}
          @end={{this.span.end}}
          @now={{this.fw.now}}
          @min={{this.viewRange.min}}
          @max={{this.viewRange.max}}
          @rowHeight={{120}}
          @onSelectPoint={{this.openPoint}}
          @label='Views per post over time'
        />
      </section>

      <section class='panel'>
        <div class='p-head'>
          <h2>Every post</h2>
          <span class='aside'>Newest first. Numbers are the latest reading; the
            change is since the one before.</span>
        </div>
        <div class='table-wrap'>
          <table>
            <thead>
              <tr><th scope='col'>Posted</th><th scope='col'>Post</th><th
                  scope='col'
                  class='n'
                >Views</th><th scope='col' class='n'>Likes</th><th
                  scope='col'
                  class='n'
                >Replies</th><th scope='col' class='n'>Reposts</th><th
                  scope='col'
                  class='n'
                >Saves</th><th scope='col' class='n'>Engaged</th><th
                  scope='col'
                >Signal</th></tr>
            </thead>
            <tbody>
              {{#each this.rows key='p.id' as |r|}}
                <tr>
                  <td class='date'>{{r.date}}<span
                      class='who'
                    >{{r.handle}}</span></td>
                  <td class='text'><button
                      type='button'
                      class='open'
                      {{on 'click' (fn this.fw.open r.p)}}
                    >{{r.text}}</button>{{#if r.delta}}<span
                        class='delta'
                      >{{r.delta}}</span>{{/if}}</td>
                  <td class='n'>{{r.views}}</td>
                  <td class='n'>{{r.likes}}</td>
                  <td class='n'>{{r.replies}}</td>
                  <td class='n'>{{r.reposts}}</td>
                  <td class='n'>{{r.saves}}</td>
                  <td class='n'>{{r.eng}}</td>
                  <td><SignalChip @signal={{r.sig}} /></td>
                </tr>
              {{/each}}
            </tbody>
          </table>
        </div>
      </section>
    {{else}}
      <EmptyState
        @title='No posts yet'
        @message='Grok pulls every @boxel_ai and @cardstack post with its numbers (the first request above). They show here as soon as it delivers.'
      />
    {{/if}}

    <section class='panel'>
      <div class='p-head'>
        <h2>Who engages: people or bots?</h2>
        <span class='aside'>From each account's profile facts (age, followers,
          avatar, posting rate, the reply itself). Claude's call overrides the
          rules.</span>
      </div>
      {{#if this.anyEngagers}}
        <div class='quality'>
          {{#each this.quality as |q|}}
            <div class='q-card'>
              <span class='eyebrow'>@{{q.handle}}
                ·
                {{q.n}}
                outside accounts engaged</span>
              {{#if q.n}}
                <div
                  class='q-bar'
                  role='img'
                  aria-label='Share of engagement by people, unclear accounts and likely bots'
                >
                  {{#each q.bars as |bar|}}<span
                      class='seg {{bar.cls}}'
                      style={{bar.style}}
                    ></span>{{/each}}
                </div>
                <ul class='q-legend'>
                  {{#each q.bars as |bar|}}<li><span
                        class='dot {{bar.cls}}'
                      ></span>{{bar.v}}
                      <b>{{bar.share}}</b>
                      of engagement ·
                      {{bar.accounts}}</li>{{/each}}
                </ul>
                {{#if q.ownLine}}<p class='quiet'>{{q.ownLine}}</p>{{/if}}
                {{#if q.signals.length}}
                  <div class='sig-list'><span class='eyebrow'>Most common risk
                      signals</span>
                    {{#each q.signals as |s|}}<span class='sig'>⚠
                        {{s.label}}
                        ·
                        {{s.n}}</span>{{/each}}
                  </div>
                {{/if}}
                <div class='who-cols'>
                  <div><span class='eyebrow'>Looks automated</span>
                    {{#each q.bots as |e|}}<button
                        type='button'
                        class='eng-btn'
                        {{on 'click' (fn this.fw.open e)}}
                      >{{#let (this.fw.cmp e) as |C|}}<C
                            @format='embedded'
                            @displayContainer={{false}}
                          />{{/let}}</button>{{else}}<p
                        class='quiet'
                      >None.</p>{{/each}}
                  </div>
                  <div><span class='eyebrow'>Real people</span>
                    {{#each q.people as |e|}}<button
                        type='button'
                        class='eng-btn'
                        {{on 'click' (fn this.fw.open e)}}
                      >{{#let (this.fw.cmp e) as |C|}}<C
                            @format='embedded'
                            @displayContainer={{false}}
                          />{{/let}}</button>{{else}}<p class='quiet'>None yet.</p>{{/each}}
                  </div>
                </div>
              {{else}}
                <p class='quiet box'>No engagement data for @{{q.handle}}
                  yet.</p>
              {{/if}}
            </div>
          {{/each}}
        </div>
      {{else}}
        <p class='quiet box'>Waiting for Grok's engagement check: the likers,
          repliers and reposters of each account's most-engaged posts, with
          their profile facts.</p>
      {{/if}}
      <details class='rules'>
        <summary>How an account is judged</summary>
        <p>Risk signals: account under 90 days old when it engaged, default
          avatar, under 10 followers, following 20× more than follow it, a
          handle ending in a long number, over 100 posts a day, a generic or
          emoji-only reply, a promo bio. Trust signals: over two years old with
          100+ followers, verified. Three or more risk signals reads as a likely
          bot; none (or one, with a trust signal) as a person; the rest are
          unclear. These are signals, not proof: Claude reviews the unclear ones
          and its call is shown as "· Claude".</p>
      </details>
    </section>

    <section class='panel'>
      <div class='p-head'>
        <h2>Critique, and formats to try</h2>
        <span class='aside'>Claude's read of what our posts do and don't do,
          with the formats from Playbooks that should work better. Accept one
          and it goes on the board.</span>
      </div>
      {{#if this.critique}}
        <div class='critique'>{{#let (this.fw.cmp this.critique) as |C|}}<C
              @format='embedded'
              @displayContainer={{false}}
            />{{/let}}</div>
      {{else}}
        <p class='quiet box'>Claude writes the critique when Grok delivers the
          posts and the engagement check.</p>
      {{/if}}
      {{#if this.formatIdeas.length}}
        <div class='formats'>
          {{#each this.formatIdeas as |x|}}
            <div class='fmt'>
              {{#let (this.fw.cmp x.idea) as |C|}}<C
                  @format='embedded'
                  @displayContainer={{false}}
                />{{/let}}
              {{#if x.format}}
                <button
                  type='button'
                  class='fmt-card'
                  {{on 'click' (fn this.fw.open x.format)}}
                >{{#let (this.fw.cmp x.format) as |F|}}<F
                      @format='embedded'
                      @displayContainer={{false}}
                    />{{/let}}</button>
              {{/if}}
            </div>
          {{/each}}
        </div>
      {{/if}}
      <Button @appearance='plain' {{on 'click' (fn this.fw.go 'playbooks')}}>All
        formats in Playbooks →</Button>
    </section>

    <style scoped>
      .head {
        display: flex;
        flex-wrap: wrap;
        align-items: flex-end;
        justify-content: space-between;
        gap: 16px 24px;
        margin-bottom: 18px;
      }
      .head > div {
        display: grid;
        gap: 8px;
        min-width: 0;
      }
      h1 {
        margin: 0;
        font: 500 36px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      h2 {
        margin: 0;
        font: 500 20px/1.2 var(--fw-display, sans-serif);
        letter-spacing: -0.01em;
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
      .aside {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .quiet {
        margin: 0;
        color: var(--fw-muted, #5f5d57);
        font-size: 14px;
      }
      .box {
        padding: 16px;
        border: 1.5px dashed var(--fw-line-strong, #c9c8c1);
        border-radius: 12px;
      }
      .jobs {
        display: flex;
        flex-wrap: wrap;
        gap: 10px;
        margin-bottom: 18px;
      }
      .job {
        all: unset;
        cursor: pointer;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 6px 10px;
        padding: 10px 14px;
        border: 1.5px dashed var(--fw-line-strong, #c9c8c1);
        border-radius: 12px;
        background: var(--fw-panel, #fff);
      }
      .job:focus-visible,
      .best:focus-visible,
      .eng-btn:focus-visible,
      .fmt-card:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .when {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .stats {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(100%, 320px), 1fr));
        gap: 14px;
        margin-bottom: 18px;
      }
      .stat-card {
        display: grid;
        gap: 12px;
        padding: 16px 18px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
      }
      dl {
        margin: 0;
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(84px, 1fr));
        gap: 10px;
      }
      dt {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      dd {
        margin: 2px 0 0;
        font: 500 24px/1.1 var(--fw-display, sans-serif);
        font-variant-numeric: tabular-nums;
      }
      .best {
        all: unset;
        cursor: pointer;
        font-size: 13px;
      }
      .panel {
        display: grid;
        gap: 14px;
        padding: 20px;
        margin-bottom: 18px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        min-width: 0;
      }
      .p-head {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 6px 16px;
      }
      .table-wrap {
        overflow-x: auto;
      }
      table {
        width: 100%;
        border-collapse: collapse;
        font-size: 13px;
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
        padding: 10px 8px;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
        vertical-align: top;
      }
      tbody tr:hover {
        background: var(--fw-sunk, #fafaf8);
      }
      .n {
        text-align: right;
        font-variant-numeric: tabular-nums;
        white-space: nowrap;
      }
      .date {
        white-space: nowrap;
        font-variant-numeric: tabular-nums;
      }
      .who {
        display: block;
        font-size: 11px;
        color: var(--fw-muted, #5f5d57);
      }
      .text {
        min-width: 240px;
      }
      .open {
        all: unset;
        cursor: pointer;
      }
      .open:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .text .open {
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
      }
      .delta {
        display: block;
        margin-top: 4px;
        font: 500 11px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .quality {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(100%, 420px), 1fr));
        gap: 16px;
      }
      .q-card {
        display: grid;
        gap: 12px;
        min-width: 0;
      }
      .q-bar {
        display: flex;
        gap: 2px;
        height: 14px;
        border-radius: 7px;
        overflow: hidden;
      }
      .seg {
        min-width: 2px;
      }
      /* Engagement quality is signal: real people dark green, unclear pale, bots grey. */
      .q-person {
        background: var(--sig-3, #386f1b);
      }
      .q-unclear {
        background: var(--sig-1, #86b52a);
      }
      .q-bot {
        background: var(--fw-line-strong, #c9c8c1);
      }
      .q-legend {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        gap: 4px;
        font-size: 13px;
      }
      .dot {
        display: inline-block;
        width: 9px;
        height: 9px;
        border-radius: 50%;
        margin-right: 6px;
      }
      .sig-list {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 6px;
      }
      .sig {
        padding: 2px 8px;
        border-radius: 6px;
        font-size: 12px;
        border: 1px solid var(--fw-line, #deddd7);
        color: var(--fw-ink, #131416);
      }
      .who-cols {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(100%, 260px), 1fr));
        gap: 12px;
      }
      .who-cols > div {
        display: grid;
        gap: 6px;
        align-content: start;
      }
      .eng-btn,
      .fmt-card {
        all: unset;
        cursor: pointer;
        display: block;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 10px;
        background: var(--fw-panel, #fff);
      }
      .rules summary {
        cursor: pointer;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .rules p {
        margin: 8px 0 0;
        font-size: 13px;
        max-width: 90ch;
      }
      .critique {
        border: 1.5px dashed var(--fw-line-strong, #c9c8c1);
        border-radius: 12px;
        overflow: hidden;
      }
      .formats {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(100%, 360px), 1fr));
        gap: 12px;
      }
      .fmt {
        display: grid;
        gap: 8px;
        align-content: start;
      }
      @container (max-width: 620px) {
        h1 {
          font-size: 30px;
        }
        .panel {
          padding: 14px;
        }
      }
    </style>
  </template>
}
