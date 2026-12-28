// Network: the accounts you own, the creators you might pay, and the vendors selling both.
// Accounts carry this week's posting pips (counted live from the drafts); creators lead with who
// they are and their real numbers; money lives on the Deal beside each creator, never on the person.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { VoiceDials, voiceShift } from '../kit/voice-dials';
import { type Account, type Creator, type Deal, type Voice } from '../network';
import type { SectionSignature } from './context';
import { compact, dayKey, initials, shortDate, timeOnly } from '../shared';

const DAY_LETTERS = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const OWNED_ROLES = ['Founder anchor', 'Company'];
const ON_LAUNCH = ['Shortlisted', 'Contacted', 'Booked'];

// What moves a creator or a deal forward. Every move is a person's click on a named operation.
const CREATOR_NEXT: Record<string, { to: string; label: string }[]> = {
  Researching: [
    { to: 'Shortlisted', label: 'Shortlist' },
    { to: 'Passed', label: 'Pass' },
  ],
  Shortlisted: [
    { to: 'Contacted', label: 'Mark contacted' },
    { to: 'Passed', label: 'Pass' },
  ],
  Contacted: [
    { to: 'Booked', label: 'Mark booked' },
    { to: 'Passed', label: 'Pass' },
  ],
  Booked: [],
  Passed: [{ to: 'Researching', label: 'Reconsider' }],
};
const DEAL_NEXT: Record<string, { to: string; label: string }[]> = {
  Proposed: [
    { to: 'Agreed', label: 'Mark agreed' },
    { to: 'Cancelled', label: 'Cancel deal' },
  ],
  Agreed: [
    { to: 'Signed', label: 'Mark signed' },
    { to: 'Cancelled', label: 'Cancel deal' },
  ],
  Signed: [
    { to: 'Live', label: 'Mark live' },
    { to: 'Cancelled', label: 'Cancel deal' },
  ],
  Live: [{ to: 'Done', label: 'Mark done' }],
  Done: [],
  Cancelled: [{ to: 'Proposed', label: 'Reopen' }],
};

// Vendor research behind the bookmarked growth posts (34 vendors from the vendor memo plus 7
// independently reviewed tools), by how the post disclosed the pitch and our verdict.
const VERDICTS = ['Buy', 'Trial', 'Watch', 'Skip'];
const DISCLOSURE: { label: string; counts: number[] }[] = [
  { label: 'Independent', counts: [2, 3, 1, 1] },
  { label: 'Overt pitch', counts: [0, 0, 4, 4] },
  { label: 'Soft pitch', counts: [0, 1, 5, 5] },
  { label: 'Unclear', counts: [0, 1, 2, 3] },
  { label: 'Covert pitch', counts: [0, 0, 2, 7] },
];
const COSTS = [
  {
    what: 'Done-for-you creator networks',
    price: '$100–10k / post',
    who: 'Gott Creators, Ark Media. Coordinated quote-post waves on X and LinkedIn.',
  },
  {
    what: 'Self-serve creator marketplaces',
    price: '$129/mo + 10%',
    who: 'Okara, Favikon. Creators around $5–8 per 1,000 views.',
  },
  {
    what: 'Performance UGC',
    price: '3–7% of ad spend',
    who: 'Trybe takes 1.25%. Wispr pays creators 7%, $1,000 floor, labeled #ad.',
  },
  {
    what: 'Account farms',
    price: '$1.70 / post',
    who: 'TokPortal, PoolHall. Brand-owned accounts posing as people. Flywheel won’t book these.',
  },
];

function addDays(key: string, n: number): string {
  let d = new Date(`${key}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}
const idOf = (c: unknown) => (c as { id?: string } | null | undefined)?.id;

export class NetworkSection extends Component<SectionSignature> {
  @tracked weekOffset = 0;
  @tracked pickedAccount: string | null = null;
  @tracked pickedVoice: string | null = null;

  get fw() {
    return this.args.fw;
  }

  // ── the week the pips count ──
  get monday() {
    let today = dayKey(this.fw.now);
    let dow = new Date(`${today}T12:00:00Z`).getUTCDay();
    return addDays(today, -((dow + 6) % 7));
  }
  get weekStart() {
    return addDays(this.monday, 7 * this.weekOffset);
  }
  get weekKeys() {
    return DAY_LETTERS.map((_d, i) => addDays(this.weekStart, i));
  }
  get weekLabel() {
    if (this.weekOffset === 0) return 'This week';
    if (this.weekOffset === 1) return 'Next week';
    if (this.weekOffset === -1) return 'Last week';
    return `Week of ${shortDate(`${this.weekStart}T12:00:00Z`)}`;
  }
  prevWeek = () => {
    this.weekOffset -= 1;
  };
  nextWeek = () => {
    this.weekOffset += 1;
  };
  thisWeek = () => {
    this.weekOffset = 0;
  };
  get launchWeekOffset() {
    let l = this.fw.launch;
    if (!l) return null;
    let monday = new Date(`${this.monday}T12:00:00Z`).getTime();
    let lk = new Date(`${dayKey(l)}T12:00:00Z`).getTime();
    return Math.floor((lk - monday) / (7 * 864e5));
  }
  get showLaunchWeek() {
    return (
      this.launchWeekOffset != null && this.launchWeekOffset !== this.weekOffset
    );
  }
  launchWeek = () => {
    this.weekOffset = this.launchWeekOffset ?? 0;
  };

  /** Drafts per account per day of the shown week (dropped drafts don't count). */
  get counts() {
    let keys = new Set(this.weekKeys);
    let out = new Map<string, Map<string, number>>();
    for (let d of this.fw.drafts) {
      if (d.status === 'Dropped' || !d.scheduledFor) continue;
      let k = dayKey(d.scheduledFor);
      let a = idOf(d.account);
      if (!a || !keys.has(k)) continue;
      let m = out.get(a) ?? new Map<string, number>();
      m.set(k, (m.get(k) ?? 0) + 1);
      out.set(a, m);
    }
    return out;
  }
  weekFor(a: Account) {
    let m = this.counts.get(a.id) ?? new Map<string, number>();
    let today = dayKey(this.fw.now);
    let days = this.weekKeys.map((k, i) => {
      let n = m.get(k) ?? 0;
      return {
        d: DAY_LETTERS[i],
        n,
        pips: Array.from({ length: Math.min(n, 4) }, (_v, j) => j),
        more: n > 4,
        today: k === today,
        label: `${shortDate(`${k}T12:00:00Z`)}: ${n} ${n === 1 ? 'post' : 'posts'}`,
      };
    });
    let total = days.reduce((s, x) => s + x.n, 0);
    let next = total ? null : this.nextPost(a);
    return {
      days,
      total,
      next,
      caption: `${this.weekLabel} · ${total} ${total === 1 ? 'post' : 'posts'}`,
    };
  }
  /** The first draft for this account after the shown week, so an empty week says when posting starts. */
  nextPost(a: Account) {
    let end = addDays(this.weekStart, 7);
    let first = this.fw.drafts
      .filter(
        (d) =>
          d.status !== 'Dropped' &&
          d.scheduledFor &&
          idOf(d.account) === a.id &&
          dayKey(d.scheduledFor) >= end,
      )
      .map((d) => new Date(d.scheduledFor as any).getTime())
      .sort((x, y) => x - y)[0];
    return first ? `next post ${shortDate(new Date(first))}` : null;
  }

  // ── accounts ──
  get owned() {
    let rank = (a: Account) => OWNED_ROLES.indexOf(a.role ?? '');
    return this.fw.accounts
      .filter((a) => OWNED_ROLES.includes(a.role ?? ''))
      .sort(
        (a, b) =>
          rank(a) - rank(b) ||
          String(a.displayName ?? '').localeCompare(
            String(b.displayName ?? ''),
          ),
      );
  }
  get tiles() {
    return this.owned.map((a) => ({
      a,
      initials: initials(a.displayName ?? a.handle),
      shape: a.role === 'Company' ? 'sq' : 'round',
      handle: a.handle ? `@${a.handle}` : '',
      num: a.medianViews
        ? { v: compact(a.medianViews), k: 'Median views' }
        : a.followers
          ? { v: compact(a.followers), k: 'Followers' }
          : null,
      week: this.weekFor(a),
      voice: a.defaultVoice ?? null,
      picked: a.id === this.currentAccount?.id,
    }));
  }
  get others() {
    return this.fw.accounts
      .filter((a) => !OWNED_ROLES.includes(a.role ?? ''))
      .map((a) => ({
        a,
        initials: initials(a.displayName ?? a.handle),
        week: this.weekFor(a),
      }));
  }
  pickAccount = (id: string) => {
    this.pickedAccount = id;
    this.pickedVoice = null;
  };
  get currentAccount(): Account | null {
    return (
      this.owned.find((a) => a.id === this.pickedAccount) ??
      this.owned[0] ??
      null
    );
  }

  // ── voice ──
  get baseVoice(): Voice | null {
    return (this.currentAccount?.defaultVoice as Voice | undefined) ?? null;
  }
  get voiceOptions() {
    return this.fw.voices.map((v) => ({
      value: v.id,
      label: v.name ?? 'Voice',
    }));
  }
  get shownVoice(): Voice | null {
    let vs = this.fw.voices;
    let pick = vs.find((v) => v.id === this.pickedVoice);
    if (pick) return pick;
    // Default to a preset this account doesn't already write in: the change worth looking at.
    let base = this.baseVoice?.id;
    return (
      vs.find((v) => v.id !== base && /preset/i.test(v.basis ?? '')) ??
      vs.find((v) => v.id !== base) ??
      this.baseVoice
    );
  }
  pickVoice = (id: string) => {
    this.pickedVoice = id;
  };
  get comparing() {
    return (
      !!this.baseVoice &&
      !!this.shownVoice &&
      this.baseVoice.id !== this.shownVoice.id
    );
  }
  get baseDials() {
    return this.comparing ? (this.baseVoice?.dials ?? []) : null;
  }
  get shift() {
    if (!this.comparing) return '';
    return voiceShift(
      this.shownVoice?.dials ?? [],
      this.baseVoice?.dials ?? [],
    );
  }
  get voiceSentence() {
    let a = this.currentAccount;
    let v = this.shownVoice;
    if (!a || !v) return '';
    let h = a.handle ? `@${a.handle}` : a.displayName;
    if (!this.comparing) return `${h} writes in ${v.name}.`;
    return this.shift
      ? `What ${v.name} asks of ${h}: ${this.shift}.`
      : `${v.name} sits where ${h} already writes.`;
  }
  get otherVoices() {
    let a = this.currentAccount;
    return this.owned
      .filter((x) => x.id !== a?.id)
      .map(
        (x) =>
          `@${x.handle} ${x.defaultVoice ? `writes in ${x.defaultVoice.name}` : 'has no voice profile yet'}`,
      )
      .join('; ');
  }

  // ── creators and deals ──
  get dealsByCreator() {
    let m = new Map<string, Deal[]>();
    for (let d of this.fw.deals) {
      let c = idOf(d.creator);
      if (!c) continue;
      m.set(c, [...(m.get(c) ?? []), d]);
    }
    return m;
  }
  slotOf(c: Creator) {
    let ds = (this.dealsByCreator.get(c.id) ?? []).filter(
      (d) => d.status !== 'Cancelled' && d.slotAt,
    );
    let t = ds
      .map((d) => new Date(d.slotAt as any).getTime())
      .sort((a, b) => a - b)[0];
    return t ?? Infinity;
  }
  slotText(d: Deal) {
    let what = String(d.deliverable ?? '').split(':')[0];
    if (!d.slotAt) return `Slot · unscheduled · ${what}`;
    let day = new Date(d.slotAt as any).toLocaleDateString('en-US', {
      timeZone: 'America/New_York',
      weekday: 'short',
    });
    return `Slot · ${day} ${timeOnly(d.slotAt)} · ${what}`;
  }
  get onLaunch() {
    return this.fw.creators
      .filter((c) => ON_LAUNCH.includes(c.status ?? ''))
      .sort(
        (a, b) =>
          this.slotOf(a) - this.slotOf(b) ||
          (b.followers ?? 0) - (a.followers ?? 0),
      )
      .map((c) => ({
        c,
        deals: (this.dealsByCreator.get(c.id) ?? []).map((d) => ({
          d,
          slot: this.slotText(d),
          moves: DEAL_NEXT[d.status ?? 'Proposed'] ?? [],
          key: `deal-${d.id}`,
        })),
        moves: CREATOR_NEXT[c.status ?? 'Researching'] ?? [],
        key: `creator-${c.id}`,
      }));
  }
  get bench() {
    return this.fw.creators
      .filter((c) => !ON_LAUNCH.includes(c.status ?? ''))
      .sort((a, b) => (b.followers ?? 0) - (a.followers ?? 0))
      .map((c) => ({
        c,
        moves: (CREATOR_NEXT[c.status ?? 'Researching'] ?? []).slice(0, 1),
        key: `creator-${c.id}`,
        status: c.status ?? 'Researching',
      }));
  }
  get tally() {
    let cs = this.fw.creators;
    let n = (s: string) => cs.filter((c) => c.status === s).length;
    let held = this.fw.deals
      .filter((d) => !['Cancelled', 'Done'].includes(d.status ?? ''))
      .reduce((s, d) => s + (Number(d.amount) || 0), 0);
    return `${n('Shortlisted')} shortlisted · ${n('Booked')} booked · $${held.toLocaleString('en-US')} held`;
  }

  setCreatorStatus = (c: Creator, status: string) =>
    this.fw.run(
      `creator-${c.id}`,
      () => (operations(c) as any).setStatus({ status }),
      `${c.name ?? 'Creator'}: ${status}.`,
    );
  setDealStatus = (d: Deal, status: string) =>
    this.fw.run(
      `deal-${d.id}`,
      () => (operations(d) as any).setStatus({ status }),
      `Deal with ${d.creator?.name ?? 'the creator'}: ${status}.`,
    );

  // ── vendors ──
  verdicts = VERDICTS;
  get heat() {
    return DISCLOSURE.map((r) => ({
      label: r.label,
      cells: r.counts.map((n, i) => ({
        n,
        style: htmlSafe(
          n
            ? `background:color-mix(in srgb, var(--fw-ink, #131416) ${Math.min(80, 6 + 10 * n)}%, transparent)${n >= 5 ? ';color:var(--fw-paper, #f4f4f1);font-weight:600' : ''}`
            : '',
        ),
        empty: !n,
        label: `${r.label}, ${VERDICTS[i]}: ${n}`,
      })),
    }));
  }
  costs = COSTS;

  <template>
    <section class='intro'>
      <h1>Network</h1>
      <p class='lede'>The accounts you own, the creators you pay, and the
        vendors selling both. Paid reach is labeled, priced and measured the
        same way as everything else.</p>
    </section>

    <section class='block' aria-labelledby='nw-owned'>
      <div class='bar'>
        <h2 id='nw-owned'>Accounts you own</h2>
        <div class='week' role='group' aria-label='Week shown'>
          <Button
            @size='s'
            @appearance='plain'
            aria-label='Previous week'
            {{on 'click' this.prevWeek}}
          >←</Button>
          <span class='wk'>{{this.weekLabel}}</span>
          <Button
            @size='s'
            @appearance='plain'
            aria-label='Next week'
            {{on 'click' this.nextWeek}}
          >→</Button>
          {{#if this.weekOffset}}<Button
              @size='s'
              @appearance='outlined'
              {{on 'click' this.thisWeek}}
            >This week</Button>{{/if}}
          {{#if this.showLaunchWeek}}<Button
              @size='s'
              @appearance='outlined'
              {{on 'click' this.launchWeek}}
            >Launch week</Button>{{/if}}
        </div>
      </div>
      {{#if this.tiles.length}}
        <div class='accts'>
          {{#each this.tiles as |t|}}
            <article class='acct {{if t.picked "on"}}'>
              <button
                type='button'
                class='who'
                aria-pressed={{if t.picked 'true' 'false'}}
                {{on 'click' (fn this.pickAccount t.a.id)}}
              >
                <span
                  class='av {{t.shape}}'
                  aria-hidden='true'
                >{{t.initials}}</span>
                <span class='names'><b>{{t.a.displayName}}</b><span>{{t.handle}}
                    ·
                    {{t.a.role}}</span></span>
                {{#if t.num}}<span class='num'><b>{{t.num.v}}</b><small
                    >{{t.num.k}}</small></span>{{/if}}
              </button>
              <div class='pips'>
                <span class='cap'>{{t.week.caption}}{{#if t.week.next}}
                    ·
                    {{t.week.next}}{{/if}}</span>
                <ol class='days'>
                  {{#each t.week.days as |d|}}
                    <li class='{{if d.today "today"}}' aria-label={{d.label}}>
                      <span class='stack'>{{#each d.pips as |_n|}}<i
                          ></i>{{else}}<s></s>{{/each}}</span>
                      <span class='dl'>{{d.d}}{{if d.more '+'}}</span>
                    </li>
                  {{/each}}
                </ol>
              </div>
              <footer>
                <span class='wi'>Writes in</span>
                {{#if t.voice}}
                  <button
                    type='button'
                    class='voice-link'
                    {{on 'click' (fn this.fw.open t.voice)}}
                  >{{#let (this.fw.cmp t.voice) as |V|}}<V
                        @format='atom'
                        @displayContainer={{false}}
                      />{{/let}}</button>
                {{else}}
                  <span class='quiet'>no voice yet</span>
                {{/if}}
                <Button
                  @size='xs'
                  @appearance='plain'
                  {{on 'click' (fn this.fw.open t.a)}}
                >Open</Button>
              </footer>
            </article>
          {{/each}}
        </div>
      {{else}}
        <EmptyState
          @title='No owned accounts'
          @message='Accounts with the Founder anchor or Company role show here.'
          @size='s'
        />
      {{/if}}

      {{#if this.others.length}}
        <div class='others'>
          <span class='eyebrow'>Team and friends · {{this.weekLabel}}</span>
          <ul>
            {{#each this.others as |o|}}
              <li>
                <button
                  type='button'
                  class='mini'
                  {{on 'click' (fn this.fw.open o.a)}}
                >
                  <span class='av-s' aria-hidden='true'>{{o.initials}}</span>
                  <span class='mn'><b>{{o.a.displayName}}</b><span
                    >{{o.a.role}}</span></span>
                  <span class='mini-pips' aria-label={{o.week.caption}}>{{#each
                      o.week.days
                      as |d|
                    }}<span class='col'>{{#each d.pips as |_n|}}<i
                          ></i>{{else}}<s></s>{{/each}}</span>{{/each}}</span>
                  <span class='n'>{{o.week.total}}</span>
                </button>
              </li>
            {{/each}}
          </ul>
        </div>
      {{/if}}

      <div class='voice-row'>
        {{#if this.shownVoice}}
          <div class='voice-card'>
            <div class='vhead'>
              <span class='eyebrow'>Voice{{#if this.comparing}}
                  · against
                  {{this.baseVoice.name}}{{/if}}</span>
              <b>{{this.shownVoice.name}}</b>
              {{#if this.shownVoice.basis}}<span
                  class='quiet'
                >{{this.shownVoice.basis}}</span>{{/if}}
            </div>
            <VoiceDials
              @dials={{this.shownVoice.dials}}
              @base={{this.baseDials}}
              class='vdials'
            />
            {{#if this.comparing}}
              <ul class='key'>
                <li><span class='solid'></span>{{this.shownVoice.name}}</li>
                <li><span class='dash'></span>{{this.baseVoice.name}}, how @{{this.currentAccount.handle}}
                  writes now</li>
              </ul>
            {{/if}}
          </div>
          <div class='voice-side'>
            <p>{{this.voiceSentence}}</p>
            {{#if this.otherVoices}}<p
                class='quiet'
              >{{this.otherVoices}}.</p>{{/if}}
            {{#if this.voiceOptions.length}}
              <div class='seg'><SegmentedControl
                  @options={{this.voiceOptions}}
                  @value={{this.shownVoice.id}}
                  @onValueChange={{this.pickVoice}}
                  @label='Voice to compare'
                /></div>
            {{/if}}
            <Button
              @size='s'
              @appearance='plain'
              {{on 'click' (fn this.fw.open this.shownVoice)}}
            >Open {{this.shownVoice.name}}</Button>
          </div>
        {{else}}
          <EmptyState
            @title='No voices yet'
            @message='Voice cards (measured or preset) show here once they are in the realm.'
            @size='s'
          />
        {{/if}}
      </div>
    </section>

    <section class='block' aria-labelledby='nw-creators'>
      <div class='bar'>
        <h2 id='nw-creators'>Creators on the launch</h2>
        <span class='tally'>{{this.tally}}</span>
      </div>
      <div class='warn'>
        <span class='big'>&lt;1%</span>
        <p><b>⚠ Before you pay for quotes:</b>
          in the measured cascades, quote posts from other accounts added under
          1% of the anchor’s views. Prize-stack posts by participants ran a 170×
          median lift. Flywheel suggests trading one slot for a build challenge.</p>
      </div>
      {{#if this.onLaunch.length}}
        <div class='creators'>
          {{#each this.onLaunch as |x|}}
            <div class='slot'>
              <button
                type='button'
                class='card-btn'
                {{on 'click' (fn this.fw.open x.c)}}
              >
                {{#let (this.fw.cmp x.c) as |C|}}<C
                    @format='embedded'
                    @displayContainer={{false}}
                  />{{/let}}
              </button>
              {{#each x.deals as |dx|}}
                <span class='slot-line'>{{dx.slot}}</span>
                <button
                  type='button'
                  class='deal-btn'
                  {{on 'click' (fn this.fw.open dx.d)}}
                >
                  {{#let (this.fw.cmp dx.d) as |D|}}<D
                      @format='fitted'
                      @displayContainer={{false}}
                    />{{/let}}
                </button>
              {{else}}
                <span class='slot-line'>No deal drafted</span>
              {{/each}}
              <div class='moves'>
                <span class='who-st'>{{x.c.status}}</span>
                {{#each x.moves as |m|}}
                  <Button
                    @size='xs'
                    @appearance='outlined'
                    @busy={{this.fw.isBusy x.key}}
                    {{on 'click' (fn this.setCreatorStatus x.c m.to)}}
                  >{{m.label}}</Button>
                {{/each}}
                {{#each x.deals as |dx|}}
                  {{#each dx.moves as |m|}}
                    <Button
                      @size='xs'
                      @appearance='plain'
                      @busy={{this.fw.isBusy dx.key}}
                      {{on 'click' (fn this.setDealStatus dx.d m.to)}}
                    >{{m.label}}</Button>
                  {{/each}}
                {{/each}}
              </div>
            </div>
          {{/each}}
        </div>
      {{else}}
        <EmptyState
          @title='Nobody shortlisted'
          @message='Shortlist a creator below to give them a launch slot.'
          @size='s'
        />
      {{/if}}
      <p class='fine'>Rates are placeholders from the shortlist, not quotes.
        Every paid post carries the platform’s paid-partnership label, and the
        brief asks for the creator’s own words, never a script.</p>

      {{#if this.bench.length}}
        <div class='benchwrap'>
          <span class='eyebrow'>Also researched · {{this.bench.length}}</span>
          <ul class='bench'>
            {{#each this.bench as |b|}}
              <li>
                <button
                  type='button'
                  class='strip-btn'
                  {{on 'click' (fn this.fw.open b.c)}}
                >
                  {{#let (this.fw.cmp b.c) as |C|}}<C
                      @format='fitted'
                      @displayContainer={{false}}
                    />{{/let}}
                </button>
                <span class='bench-row'>
                  <span class='who-st'>{{b.status}}</span>
                  {{#each b.moves as |m|}}
                    <Button
                      @size='xs'
                      @appearance='plain'
                      @busy={{this.fw.isBusy b.key}}
                      {{on 'click' (fn this.setCreatorStatus b.c m.to)}}
                    >{{m.label}}</Button>
                  {{/each}}
                </span>
              </li>
            {{/each}}
          </ul>
        </div>
      {{/if}}
    </section>

    <section class='vendors'>
      <div class='panel'>
        <div class='ph'>
          <h2>Who is selling to you, and how openly</h2>
          <p>41 tools and vendors found behind the bookmarked growth posts, by
            how the post disclosed the pitch and our verdict.</p>
        </div>
        <div
          class='heat'
          role='table'
          aria-label='Vendors by disclosure and verdict'
        >
          <div class='hr' role='row'><span role='columnheader'></span>{{#each
              this.verdicts
              as |v|
            }}<span class='hc' role='columnheader'>{{v}}</span>{{/each}}</div>
          {{#each this.heat as |r|}}
            <div class='hr' role='row'>
              <span class='rl' role='rowheader'>{{r.label}}</span>
              {{#each r.cells as |c|}}<span
                  class='cell {{if c.empty "zero"}}'
                  style={{c.style}}
                  role='cell'
                  aria-label={{c.label}}
                >{{c.n}}</span>{{/each}}
            </div>
          {{/each}}
        </div>
        <p class='note'>Both tools we would buy now (Typefully and X Premium)
          were written about independently. Nothing pitched covertly made it
          past Watch. The memo’s verdict: use the techniques, not the vendors.</p>
      </div>
      <div class='panel'>
        <div class='ph'>
          <h2>What paid reach costs</h2>
          <p>Published prices from vendor sites and their own posts.</p>
        </div>
        <ul class='costs'>
          {{#each this.costs as |c|}}
            <li><b>{{c.what}}</b><span class='price'>{{c.price}}</span><span
                class='cwho'
              >{{c.who}}</span></li>
          {{/each}}
        </ul>
      </div>
    </section>

    <style scoped>
      .intro {
        display: flex;
        flex-direction: column;
        gap: 12px;
        max-width: 820px;
      }
      h1 {
        margin: 0;
        font: 500 36px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
      }
      .lede {
        margin: 0;
        font-size: 17px;
        color: var(--fw-ink-2, #3e3d39);
        text-wrap: pretty;
      }
      .block {
        display: flex;
        flex-direction: column;
        gap: 16px;
      }
      .bar {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        align-items: center;
        gap: 8px 16px;
      }
      h2 {
        margin: 0;
        font-size: 17px;
        font-weight: 600;
      }
      .week {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 4px;
      }
      .wk {
        min-width: 92px;
        text-align: center;
        font: 500 12px var(--fw-mono, monospace);
        letter-spacing: 0.04em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .eyebrow,
      .cap,
      .tally,
      .slot-line,
      .who-st {
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .accts {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(320px, 100%), 1fr));
        gap: 16px;
      }
      .acct {
        display: flex;
        flex-direction: column;
        gap: 14px;
        min-width: 0;
        padding: 18px 20px;
        border-radius: 28px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .acct.on {
        border-color: var(--fw-ink, #131416);
      }
      .who {
        all: unset;
        display: flex;
        align-items: center;
        gap: 12px;
        min-width: 0;
        cursor: pointer;
        border-radius: 12px;
      }
      .who:focus-visible,
      .card-btn:focus-visible,
      .deal-btn:focus-visible,
      .strip-btn:focus-visible,
      .mini:focus-visible,
      .voice-link:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .av {
        flex: none;
        width: 48px;
        height: 48px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
        font: 600 16px var(--fw-sans, sans-serif);
      }
      .av.sq {
        border-radius: 28%;
      }
      .names {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        line-height: 1.25;
      }
      .names b {
        font-size: 16px;
        font-weight: 600;
      }
      .names span {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .num {
        display: flex;
        flex-direction: column;
        align-items: flex-end;
        line-height: 1.1;
      }
      .num b {
        font: 500 20px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .num small {
        font: 9px var(--fw-mono, monospace);
        letter-spacing: 0.05em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .pips {
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .cap {
        font-size: 9px;
        font-weight: 600;
        letter-spacing: 0.08em;
      }
      .days {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        grid-template-columns: repeat(7, minmax(0, 1fr));
        gap: 8px;
      }
      .days li {
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .stack {
        height: 38px;
        display: flex;
        flex-direction: column-reverse;
        gap: 4px;
      }
      .stack i {
        height: 6px;
        border-radius: 3px;
        background: var(--fw-ink, #131416);
      }
      .stack s,
      .col s {
        height: 2px;
        border-radius: 1px;
        background: var(--fw-line-strong, #c9c8c1);
      }
      .dl {
        text-align: center;
        font: 9px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .today .dl {
        color: var(--fw-ink, #131416);
        font-weight: 600;
      }
      .acct footer {
        display: flex;
        align-items: center;
        gap: 8px;
        padding-top: 12px;
        border-top: 1px solid var(--fw-line, #deddd7);
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .wi {
        margin-right: auto;
      }
      .voice-link {
        all: unset;
        cursor: pointer;
        border-radius: 6px;
      }
      .quiet {
        color: var(--fw-muted, #5f5d57);
        font-size: 12px;
      }
      .others {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .others ul {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(280px, 100%), 1fr));
        gap: 8px;
      }
      .mini {
        all: unset;
        box-sizing: border-box;
        width: 100%;
        display: flex;
        align-items: center;
        gap: 10px;
        padding: 8px 14px 8px 8px;
        border-radius: 999px;
        border: 1px solid var(--fw-line, #deddd7);
        background: var(--fw-panel, #fff);
        cursor: pointer;
      }
      .av-s {
        flex: none;
        width: 30px;
        height: 30px;
        border-radius: 50%;
        display: grid;
        place-items: center;
        background: var(--fw-panel, #fff);
        color: var(--fw-ink, #131416);
        box-shadow: inset 0 0 0 1.5px var(--fw-ink, #131416);
        font: 600 11px var(--fw-sans, sans-serif);
      }
      .mn {
        flex: 1;
        min-width: 0;
        display: flex;
        flex-direction: column;
        line-height: 1.2;
      }
      .mn b {
        font-size: 13px;
        font-weight: 600;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .mn span {
        font-size: 11px;
        color: var(--fw-muted, #5f5d57);
      }
      .mini-pips {
        flex: none;
        width: 56px;
        height: 18px;
        display: flex;
        gap: 2px;
        align-items: flex-end;
      }
      .col {
        flex: 1;
        display: flex;
        flex-direction: column-reverse;
        gap: 2px;
      }
      .col i {
        height: 4px;
        border-radius: 2px;
        background: var(--fw-ink, #131416);
      }
      .n {
        min-width: 1.5ch;
        text-align: right;
        font: 600 12px var(--fw-mono, monospace);
      }
      .voice-row {
        display: flex;
        flex-wrap: wrap;
        gap: 16px 24px;
        align-items: center;
      }
      .voice-card {
        flex: 1 1 520px;
        max-width: 600px;
        min-width: 0;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 12px 24px;
        padding: 14px 18px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .vhead {
        flex: 1 1 150px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .vhead b {
        font-size: 15px;
        font-weight: 600;
      }
      .vdials {
        flex: 1 1 240px;
      }
      .key {
        flex-basis: 100%;
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 4px 16px;
        font-size: 12px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .key li {
        display: inline-flex;
        align-items: center;
        gap: 6px;
      }
      .solid,
      .dash {
        width: 10px;
        height: 10px;
        border-radius: 50%;
        box-sizing: border-box;
      }
      .solid {
        background: var(--fw-ink, #131416);
      }
      .dash {
        border: 1.5px dashed var(--fw-ink, #131416);
      }
      .voice-side {
        flex: 1 1 280px;
        max-width: 520px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        align-items: flex-start;
        gap: 10px;
      }
      .seg {
        max-width: 100%;
        overflow-x: auto;
      }
      .voice-side p {
        margin: 0;
        font-size: 14px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .warn {
        display: flex;
        gap: 14px;
        align-items: flex-start;
        padding: 16px 18px;
        border-radius: 14px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-ink, #131416);
      }
      .warn .big {
        flex: none;
        font: 400 26px/1 var(--fw-display, sans-serif);
      }
      .warn p {
        margin: 0;
        font-size: 14px;
      }
      .creators {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(480px, 100%), 1fr));
        gap: 20px;
        align-items: start;
      }
      .slot {
        display: flex;
        flex-direction: column;
        gap: 6px;
        min-width: 0;
      }
      .card-btn,
      .deal-btn,
      .strip-btn {
        all: unset;
        box-sizing: border-box;
        display: block;
        width: 100%;
        overflow: hidden;
        cursor: pointer;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .card-btn {
        border-radius: 20px;
      }
      .card-btn:hover,
      .deal-btn:hover,
      .strip-btn:hover,
      .mini:hover {
        border-color: var(--fw-line-strong, #c9c8c1);
      }
      .slot-line {
        padding: 4px 4px 0;
      }
      .deal-btn {
        height: 64px;
        max-width: 420px;
        border-radius: 4px 4px 0 0;
        container-name: fitted-card;
        container-type: size;
      }
      .moves,
      .bench-row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 6px;
        padding: 2px 4px;
      }
      .who-st {
        margin-right: 4px;
        font-size: 10px;
      }
      .fine {
        margin: 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .benchwrap {
        display: flex;
        flex-direction: column;
        gap: 8px;
      }
      .bench {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(min(300px, 100%), 1fr));
        gap: 12px;
      }
      .bench li {
        display: flex;
        flex-direction: column;
        gap: 4px;
        min-width: 0;
      }
      .strip-btn {
        height: 64px;
        border-radius: 14px;
        container-name: fitted-card;
        container-type: size;
      }
      .vendors {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(520px, 100%), 1fr));
        gap: 24px;
        align-items: start;
      }
      .panel {
        display: flex;
        flex-direction: column;
        gap: 14px;
        min-width: 0;
        padding: 22px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .ph {
        display: flex;
        flex-direction: column;
        gap: 4px;
      }
      .ph p {
        margin: 0;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      .heat {
        display: flex;
        flex-direction: column;
        gap: 4px;
        font-size: 13px;
      }
      .hr {
        display: grid;
        grid-template-columns: 96px repeat(4, minmax(0, 1fr));
        gap: 4px;
      }
      .hc {
        text-align: center;
        font: 11px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .rl {
        align-self: center;
        color: var(--fw-ink-2, #3e3d39);
      }
      .cell {
        height: 44px;
        border-radius: 6px;
        display: flex;
        align-items: center;
        justify-content: center;
        font-family: var(--fw-mono, monospace);
      }
      .cell.zero {
        background: var(--fw-sunk, #fafaf8);
        color: var(--fw-muted, #5f5d57);
      }
      .note {
        margin: 0;
        font-size: 14px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .costs {
        margin: 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-direction: column;
      }
      .costs li {
        display: grid;
        grid-template-columns: minmax(0, 1fr) auto;
        gap: 4px 16px;
        padding: 12px 0;
        border-bottom: 1px solid var(--fw-line-soft, #eae9e4);
      }
      .costs li:last-child {
        border-bottom: 0;
      }
      .costs b {
        font-weight: 600;
      }
      .price {
        font: 13px var(--fw-mono, monospace);
      }
      .cwho {
        grid-column: 1 / -1;
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
      @container (max-width: 620px) {
        h1 {
          font-size: 30px;
        }
        .hr {
          grid-template-columns: 76px repeat(4, minmax(0, 1fr));
        }
        .cell {
          height: 36px;
        }
        .panel {
          padding: 16px;
        }
      }
    </style>
  </template>
}
