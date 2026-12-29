// Today: the morning screen. Everything that needs a person, what changed in the research,
// how our latest posts are doing, today's launch, and what Grok is working on. Each block links to
// the tab where the work happens.
import Component from '@glimmer/component';
import { Checkbox } from '@cardstack/pretui/components/checkbox';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { Button } from '@cardstack/pretui/components/button';
import { StatusChip } from '@cardstack/pretui/components/status-chip';
import { ourPost } from '../kit/signal';
import { SignalChip } from '../kit/signal-chip';
import { SinceStrip } from '../kit/since-strip';
import { ownedPosts, metricsOf, accountMedians, time } from '../kit/owned';
import { compact, shortDate, dayTime, dayKey, ago, timeOnly } from '../shared';
import type { SectionSignature } from './context';
import type { Todo } from '../todo';

const DAY = 864e5;

export class TodaySection extends Component<SectionSignature> {
  get fw() {
    return this.args.fw;
  }
  get dateLine() {
    return this.fw.now.toLocaleDateString('en-US', {
      weekday: 'long',
      month: 'short',
      day: 'numeric',
      timeZone: 'America/New_York',
    });
  }

  // ── todo ────────────────────────────────────────────────────────────────
  /** Open todos, plus the ones ticked off in the last day so a slip can be unticked. */
  get todos() {
    let now = this.fw.now.getTime();
    return this.fw.todos.filter((t) => !t.done || now - time(t.doneAt) < DAY);
  }
  /** Social media content: make it (a card or just the post), then post it. */
  get contentTodos() {
    return this.todos.filter((t) => t.step !== 'Engage');
  }
  /** Engagement: reply, comment, answer. No link to Boxel. */
  get engageTodos() {
    return this.todos.filter((t) => t.step === 'Engage');
  }
  toggle = (t: Todo) => {
    t.done = !t.done;
    t.doneAt = t.done ? new Date() : (null as any);
  };

  // ── needs you ───────────────────────────────────────────────────────────
  get drafts() {
    return this.fw.drafts
      .filter((d) => d.status === 'Needs review' && !d.isApproved)
      .sort(
        (a, b) =>
          (time(a.scheduledFor) || Infinity) -
          (time(b.scheduledFor) || Infinity),
      );
  }
  get draftRows() {
    return this.drafts.slice(0, 5).map((d) => ({
      d,
      title: d.title ?? d.cardTitle ?? 'Draft',
      meta: [
        (d.account as any)?.handle ? `@${(d.account as any).handle}` : '',
        d.scheduledFor ? dayTime(d.scheduledFor) : 'not scheduled',
        d.shape ?? '',
      ]
        .filter(Boolean)
        .join(' · '),
      blank: /\[\[fill/.test(d.text ?? ''),
    }));
  }
  get ideas() {
    return this.fw.ideas
      .filter((i) => (i.status ?? 'Heard') === 'Heard')
      .sort((a, b) => time(b.heardAt) - time(a.heardAt));
  }
  get questions() {
    return this.fw.requests.filter((r) => r.status === 'Needs clarification');
  }
  get needCount() {
    return this.drafts.length + this.ideas.length + this.questions.length;
  }

  // ── our latest posts ────────────────────────────────────────────────────
  get recent() {
    let now = this.fw.now.getTime();
    let posts = ownedPosts(this.fw);
    let fresh = posts.filter((p) => now - time(p.postedAt) < 7 * DAY);
    let list = (fresh.length ? fresh : posts.slice(0, 3)).slice(0, 5);
    let med = accountMedians(this.fw);
    return {
      label: fresh.length
        ? 'Posted in the last 7 days'
        : 'Nothing posted in 7 days. The last ones:',
      rows: list.map((p) => {
        let m = metricsOf(this.fw, p);
        let base = med.get(String(p.authorHandle ?? '').toLowerCase());
        let lift = base && m.views != null ? m.views / base : null;
        return {
          p,
          who: `@${p.authorHandle}`,
          when: shortDate(p.postedAt),
          text: String(p.text ?? '').replace(/\s+/g, ' '),
          views: compact(m.views),
          vs: lift == null ? '' : `${lift.toFixed(1)}× its usual`,
          up: lift != null && lift >= 1,
          eng: `${compact(m.replies)} replies · ${compact(m.saves)} saves`,
          sig: ourPost(m.views, base ?? null, m.saves, m.replies),
        };
      }),
    };
  }

  // ── today's launch ──────────────────────────────────────────────────────
  get today() {
    return dayKey(this.fw.now);
  }
  get launch() {
    return this.fw.launches.find((l) => l.day === this.today) ?? null;
  }
  get nextLaunch() {
    return (
      [...this.fw.launches]
        .filter((l) => (l.day ?? '') > this.today && l.status !== 'Skipped')
        .sort((a, b) => String(a.day).localeCompare(String(b.day)))[0] ?? null
    );
  }
  get show() {
    return this.fw.shows.find((s) => s.day === this.today) ?? null;
  }
  get shippedWaiting() {
    return this.fw.shipped.filter((s) => s.status !== 'Said').length;
  }

  // ── Grok ────────────────────────────────────────────────────────────────
  get grok() {
    let now = this.fw.now.getTime();
    return this.fw.requests
      .filter((r) =>
        ['Ready', 'Claimed', 'Needs clarification'].includes(r.status ?? ''),
      )
      .sort(
        (a, b) =>
          time(a.notBefore ?? a.requestedAt) -
          time(b.notBefore ?? b.requestedAt),
      )
      .map((r) => ({
        r,
        when:
          r.status === 'Claimed'
            ? `started ${ago(r.claimedAt as any)}`
            : r.notBefore && time(r.notBefore) > now
              ? `runs ${dayTime(r.notBefore)}`
              : r.status === 'Needs clarification'
                ? 'waiting on an answer'
                : `waiting since ${timeOnly(r.requestedAt as any)}`,
      }));
  }

  <template>
    <section class='head'>
      <div>
        <span class='eyebrow'>{{this.dateLine}}</span>
        <h1>Today</h1>
        <p class='lede'>What needs you, what moved in the conversation
          overnight, how our latest posts did, and what launches today.</p>
      </div>
    </section>

    <div class='todos'>
      <section class='card todo' aria-label='Social media content'>
        <h2>Content</h2>
        <span class='eyebrow'>Make it, then post it</span>
        {{#each this.contentTodos key='id' as |t|}}
          <div class='todo-row {{if t.done "done"}}'>
            <Checkbox @checked={{t.done}} @onCheckedChange={{fn this.toggle t}}>
              <span><b>{{t.step}}</b>
                {{t.what}}{{#if t.where}} → post on {{t.where}}{{/if}}</span>
            </Checkbox>
          </div>
        {{else}}
          <p class='quiet'>No content todo. Add a Todo card with step Create
            card or Write post.</p>
        {{/each}}
      </section>

      <section class='card todo' aria-label='Engagement'>
        <h2>Engagement</h2>
        <span class='eyebrow'>Reply and answer, no links</span>
        {{#each this.engageTodos key='id' as |t|}}
          <div class='todo-row {{if t.done "done"}}'>
            <Checkbox @checked={{t.done}} @onCheckedChange={{fn this.toggle t}}>
              <span>{{t.what}}{{#if t.where}}
                  in
                  <b>{{t.where}}</b>{{/if}}</span>
            </Checkbox>
          </div>
        {{else}}
          <p class='quiet'>No engagement todo. Add a Todo card with step Engage.</p>
        {{/each}}
      </section>
    </div>

    <div class='grid'>
      <section
        class='card needs {{if this.needCount "has"}}'
        aria-label='Needs you'
      >
        <div class='c-head'>
          <h2>Needs you</h2>
          <span class='count'>{{this.needCount}}</span>
        </div>

        {{#if this.drafts.length}}
          <div class='block'>
            <span class='eyebrow'>Drafts to approve ·
              {{this.drafts.length}}</span>
            {{#each this.draftRows as |x|}}
              <button
                type='button'
                class='row'
                {{on 'click' (fn this.fw.open x.d)}}
              >
                <span class='t'>{{x.title}}</span>
                <span class='m'>{{x.meta}}{{#if x.blank}}
                    · has a blank to fill{{/if}}</span>
              </button>
            {{/each}}
            <Button
              @size='s'
              @appearance='accent'
              @tone='attention'
              {{on 'click' (fn this.fw.go 'studio')}}
            >Open the approval desk</Button>
          </div>
        {{/if}}

        {{#if this.ideas.length}}
          <div class='block'>
            <span class='eyebrow'>Ideas to decide · {{this.ideas.length}}</span>
            {{#each this.ideas key='id' as |i index|}}
              {{#if (this.lt index 3)}}
                <div class='idea'>{{#let (this.fw.cmp i) as |C|}}<C
                      @format='embedded'
                      @displayContainer={{false}}
                    />{{/let}}</div>
              {{/if}}
            {{/each}}
            <Button
              @size='s'
              @appearance='outlined'
              {{on 'click' (fn this.fw.go 'ideas')}}
            >All ideas</Button>
          </div>
        {{/if}}

        {{#if this.questions.length}}
          <div class='block'>
            <span class='eyebrow'>Grok asked · {{this.questions.length}}</span>
            {{#each this.questions as |r|}}
              <button
                type='button'
                class='row'
                {{on 'click' (fn this.fw.open r)}}
              >
                <span class='t'>{{r.title}}</span>
                <span class='m'>{{r.clarificationQuestion}}</span>
              </button>
            {{/each}}
          </div>
        {{/if}}

        {{#unless this.needCount}}
          <p class='quiet'>Nothing waiting on you.</p>
        {{/unless}}
      </section>

      <SinceStrip @fw={{this.fw}} @title='Overnight in the conversation' />

      <section class='card' aria-label='Our latest posts'>
        <div class='c-head'>
          <h2>Our latest posts</h2>
          <Button
            @size='s'
            @appearance='plain'
            {{on 'click' (fn this.fw.go 'posts')}}
          >Performance →</Button>
        </div>
        <span class='eyebrow'>{{this.recent.label}}</span>
        {{#each this.recent.rows as |r|}}
          <button
            type='button'
            class='post'
            {{on 'click' (fn this.fw.open r.p)}}
          >
            <span class='m'><SignalChip @signal={{r.sig}} />
              {{r.who}}
              ·
              {{r.when}}</span>
            <span class='pt'>{{r.text}}</span>
            <span class='nums'><b>{{r.views}}</b>
              views{{#if r.vs}}
                ·
                <span class={{if r.up 'up'}}>{{r.vs}}</span>{{/if}}
              ·
              {{r.eng}}</span>
          </button>
        {{else}}
          <p class='quiet'>No posts from our accounts yet.</p>
        {{/each}}
      </section>

      <section class='card' aria-label='Today’s launch'>
        <div class='c-head'>
          <h2>Today’s launch</h2>
          <Button
            @size='s'
            @appearance='plain'
            {{on 'click' (fn this.fw.go 'daily')}}
          >Ship →</Button>
        </div>
        {{#if this.launch}}
          <button
            type='button'
            class='launch'
            {{on 'click' (fn this.fw.open this.launch)}}
          >
            {{#let (this.fw.cmp this.launch) as |C|}}<C
                @format='embedded'
                @displayContainer={{false}}
              />{{/let}}
          </button>
        {{else}}
          <p class='quiet'>Nothing planned for today.{{#if this.nextLaunch}}
              Next: “{{this.nextLaunch.title}}”,
              {{this.nextLaunch.day}}.{{/if}}</p>
        {{/if}}
        {{#if this.show}}
          <p class='m'>Morning show:
            {{this.show.title}}
            ·
            {{this.show.status}}
            ·
            {{this.show.visibility}}</p>
        {{/if}}
        <p class='m'>{{this.shippedWaiting}} shipped items not yet said.</p>
      </section>
    </div>

    <section class='card grok' aria-label='Grok queue'>
      <div class='c-head'>
        <h2>Grok’s queue</h2>
        <span class='m'>Read-only X research. Grok claims a request, fetches,
          and delivers rows; Claude reads them.</span>
      </div>
      {{#each this.grok as |g|}}
        <button
          type='button'
          class='row g'
          {{on 'click' (fn this.fw.open g.r)}}
        >
          <StatusChip @value={{g.r.status}} />
          <span class='t'>{{g.r.title}}</span>
          <span class='m'>{{g.when}}</span>
        </button>
      {{else}}
        <p class='quiet'>Nothing queued. Request research from Trends.</p>
      {{/each}}
    </section>

    <style scoped>
      .head {
        margin-bottom: 18px;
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
      h2 {
        margin: 0;
        font: 500 20px/1.2 var(--fw-display, sans-serif);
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
      .grid {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(100%, 440px), 1fr));
        gap: 16px;
        align-items: start;
        margin-bottom: 16px;
      }
      .card {
        display: grid;
        gap: 10px;
        padding: 16px 18px;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        min-width: 0;
      }
      .todos {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(100%, 440px), 1fr));
        gap: 16px;
        align-items: start;
        margin-bottom: 16px;
      }
      .todo {
        border: 2px solid var(--fw-accent, #131416);
      }
      .todo-row {
        --pretui-checkbox-align: baseline;
        --pretui-checkbox-gap: 0.625rem;
      }
      .todo-row span {
        font-size: 1rem;
      }
      .todo-row.done span {
        text-decoration: line-through;
        color: var(--fw-muted, #5f5d57);
      }
      .needs.has {
        border: 2px solid var(--fw-accent, #131416);
      }
      .c-head {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: 6px 12px;
      }
      .count {
        min-width: 28px;
        height: 28px;
        padding: 0 8px;
        display: grid;
        place-items: center;
        border-radius: 999px;
        font: 600 14px var(--fw-mono, monospace);
        background: var(--fw-accent, #131416);
        color: var(--fw-accent-ink, #131416);
      }
      .needs:not(.has) .count {
        background: var(--fw-sunk, #f2f1ec);
      }
      .block {
        display: grid;
        gap: 6px;
        justify-items: start;
        padding-top: 8px;
        border-top: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .row,
      .post,
      .launch {
        all: unset;
        box-sizing: border-box;
        width: 100%;
        cursor: pointer;
        display: grid;
        gap: 2px;
        padding: 8px 10px;
        border-radius: 8px;
      }
      .row:hover,
      .post:hover {
        background: var(--fw-sunk, #fafaf8);
      }
      .row:focus-visible,
      .post:focus-visible,
      .launch:focus-visible {
        outline: 2px solid var(--fw-ring, #131416);
        outline-offset: 2px;
      }
      .launch {
        padding: 0;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 12px;
        overflow: hidden;
      }
      .row.g {
        grid-template-columns: auto minmax(0, 1fr) auto;
        align-items: center;
        gap: 10px;
      }
      .t {
        font-weight: 600;
        font-size: 14px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .m {
        margin: 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .pt {
        font-size: 14px;
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
      }
      .nums {
        font-size: 13px;
        font-variant-numeric: tabular-nums;
      }
      .up {
        font-weight: 600;
      }
      .idea {
        width: 100%;
        border: 1px solid var(--fw-line, #deddd7);
        border-radius: 10px;
        overflow: hidden;
      }
      .quiet {
        margin: 0;
        color: var(--fw-muted, #5f5d57);
        font-size: 14px;
      }
      @container (max-width: 620px) {
        h1 {
          font-size: 30px;
        }
        .row.g {
          grid-template-columns: minmax(0, 1fr);
        }
      }
    </style>
  </template>

  lt = (a: number, b: number) => a < b;
}
