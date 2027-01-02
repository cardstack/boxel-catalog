import GlimmerComponent from '@glimmer/component';
import { fn, concat } from '@ember/helper';
import { on } from '@ember/modifier';
import { cached, tracked } from '@glimmer/tracking';
import type { CardContext } from '@cardstack/base/card-api';
import { operations, OperationsError } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { Callout } from '@cardstack/pretui/components/callout';
import { DateRangePicker } from '@cardstack/pretui/components/date-range-picker';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { Field } from '@cardstack/pretui/components/field';
import { Input } from '@cardstack/pretui/components/input';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { Select } from '@cardstack/pretui/components/select';
import { Stat } from '@cardstack/pretui/components/stat';
import { StatusChip } from '@cardstack/pretui/components/status-chip';

import {
  BALANCE_TYPES,
  DECLARED_TYPES,
  LEAVE_STATE_LABEL,
  LEAVE_TYPES,
  countLeave,
  dayKeyOf,
  daysLabel,
  leaveBalances,
  rangeLabel,
  skippedLabel,
  type LeaveBalance,
  type LeaveCount,
  type LeaveLike,
} from '../attendance/leave-days';
import { LeaveRequest } from '../attendance/leave-request';
import { YearCalendar, type YearMark } from '../../components/year-calendar';
import { WEEKDAYS } from '../holiday-calendar/observed-days';
import { firstDayIn } from '../holiday-calendar/world-holidays';
import {
  calendarsReady,
  daysOffIn,
  daysUsed,
  hasEveryCard,
  hasEveryResult,
  isWithin,
  workWeekIn,
  yearFor,
  type Results,
} from './days-off';
import { LeaveYear } from './leave-year';

type Tone = 'neutral' | 'success' | 'warning' | 'danger';

const STATE_TONES: Record<string, Tone> = {
  pending: 'warning',
  approved: 'success',
  declined: 'danger',
};

export function leaveRefusal(err: unknown): string {
  if (err instanceof OperationsError) {
    // The realm refuses a request whose type or dates fail its checks with
    // this wording.
    if (err.detail?.includes('this program produced 0')) {
      return 'Check the kind of leave and the dates. Sick and personal leave is for up to 5 days at a time, from 14 days ago to 30 days ahead.';
    }
    return err.detail ?? err.message;
  }
  return err instanceof Error ? err.message : String(err);
}

function today(): string {
  return dayKeyOf(new Date());
}

function typeLabel(type: string | null | undefined): string {
  return LEAVE_TYPES.find((t) => t.value === type)?.label ?? 'Leave';
}

const toneOf = (state: string | null | undefined): Tone =>
  STATE_TONES[state ?? ''] ?? 'neutral';

const stateLabel = (state: string | null | undefined): string =>
  LEAVE_STATE_LABEL[state ?? ''] ?? 'Draft';

const ofAllowed = (b: LeaveBalance): string =>
  `of ${daysLabel(b.allowed)} · ${b.used} used`;

const overlaps = (a: LeaveLike, b: LeaveLike): boolean =>
  dayKeyOf(a.startDate) <= dayKeyOf(b.endDate) &&
  dayKeyOf(b.startDate) <= dayKeyOf(a.endDate);

function balancesOf(year: LeaveYear, requests: LeaveLike[]): LeaveBalance[] {
  return leaveBalances(
    year.allowances,
    requests,
    year.yearStart,
    year.yearEnd,
    daysOffIn(year.calendars),
  );
}

interface MyLeaveSignature {
  Args: {
    context: CardContext | undefined;
    /** draw the year, with holidays and my leave on it */
    showYear?: boolean;
  };
  Blocks: { empty: [] };
}

/**
 * My days left, my requests and the form to ask for time off, for whoever is
 * signed in. Yields to `empty` when they have no leave year.
 */
export class MyLeave extends GlimmerComponent<MyLeaveSignature> {
  years = operations<typeof LeaveYear>(LeaveYear).mine.query({});
  requests = operations<typeof LeaveRequest>(LeaveRequest).myLeave.query({});

  <template>
    {{#if @context.searchResultsComponent}}
      <@context.searchResultsComponent
        @query={{this.years}}
        @overlays={{false}}
        as |years|
      >
        {{#if years.entries.length}}
          <@context.searchResultsComponent
            @query={{this.requests}}
            @overlays={{false}}
            as |requests|
          >
            <MyLeaveBody
              @years={{years}}
              @requests={{requests}}
              @context={{@context}}
              @showYear={{@showYear}}
            />
          </@context.searchResultsComponent>
        {{else if years.isLoading}}
          <p class='quiet' role='status'>Looking up your leave…</p>
        {{else if (hasEveryResult years)}}
          {{yield to='empty'}}
        {{else}}
          <p class='quiet' role='status' data-test-years-short>Your leave could
            not be loaded. Reload the page to try again.</p>
        {{/if}}
      </@context.searchResultsComponent>
    {{/if}}
    <style scoped>
      .quiet {
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

interface MyLeaveBodySignature {
  Args: {
    years: Results;
    requests: Results;
    context: CardContext | undefined;
    showYear?: boolean;
  };
}

interface Row {
  id: string;
  card: LeaveRequest;
  type: string;
  range: string;
  days: string;
  state: string | null | undefined;
  note: string;
}

class MyLeaveBody extends GlimmerComponent<MyLeaveBodySignature> {
  typeOptions = LEAVE_TYPES;

  @tracked pickedYear: string | undefined;
  @tracked ptoType = 'vacation';
  @tracked range: { start: string | null; end: string | null } = {
    start: null,
    end: null,
  };
  @tracked reason = '';
  @tracked running: string | undefined;
  @tracked message: string | undefined;
  @tracked failed = false;

  yearCards = this.args.context?.getCardCollection(this, () =>
    this.args.years.entries.map((e) => e.id),
  );
  requestCards = this.args.context?.getCardCollection(this, () =>
    this.args.requests.entries.map((e) => e.id),
  );

  get years(): LeaveYear[] {
    return ((this.yearCards?.cards ?? []) as LeaveYear[]).filter(Boolean);
  }

  get requests(): LeaveRequest[] {
    return ((this.requestCards?.cards ?? []) as LeaveRequest[]).filter(Boolean);
  }

  get year(): LeaveYear | undefined {
    return (
      this.years.find((y) => y.id === this.pickedYear) ??
      yearFor(this.years, today()) ??
      this.years[0]
    );
  }

  get yearOptions() {
    return [...this.years].reverse().map((y) => ({
      value: y.id,
      label: rangeLabel({ startDate: y.yearStart, endDate: y.yearEnd }),
    }));
  }

  get hasYears(): boolean {
    return this.years.length > 1;
  }

  get isLoadingYears(): boolean {
    return this.args.years.isLoading || this.yearCards?.isLoaded === false;
  }

  // The search failed or was cut short, or a leave year it found didn't load.
  get isYearsShort(): boolean {
    return (
      !this.isLoadingYears && !hasEveryCard(this.args.years, this.yearCards)
    );
  }

  get isLoadingRequests(): boolean {
    return (
      this.args.requests.isLoading || this.requestCards?.isLoaded === false
    );
  }

  // The search failed or was cut short, or a request it found didn't load.
  get isRequestsShort(): boolean {
    return (
      !this.isLoadingRequests &&
      !hasEveryCard(this.args.requests, this.requestCards)
    );
  }

  get hasNoRequests(): boolean {
    return !this.isRequestsShort;
  }

  // A count made before every request and calendar is here would be wrong, so
  // nothing is claimed until then.
  get isReady(): boolean {
    let { requests } = this.args;
    return Boolean(
      this.year &&
      calendarsReady(this.year.calendars) &&
      hasEveryResult(requests) &&
      this.requests.length === requests.entries.length,
    );
  }

  @cached
  get balances(): LeaveBalance[] {
    return this.year ? balancesOf(this.year, this.requests) : [];
  }

  remaining = (b: LeaveBalance): number | string =>
    this.isReady ? b.remaining : '—';

  hint = (b: LeaveBalance): string =>
    this.isReady ? ofAllowed(b) : `of ${daysLabel(b.allowed)}`;

  @cached
  get rows(): Row[] {
    let shown = this.hasYears
      ? this.requests.filter(
          (r) => yearFor(this.years, dayKeyOf(r.startDate)) === this.year,
        )
      : this.requests;
    return shown.map((card) => {
      let days = daysUsed(card, yearFor(this.years, dayKeyOf(card.startDate)));
      return {
        id: card.id,
        card,
        type: typeLabel(card.ptoType),
        range: rangeLabel(card),
        days: days === undefined ? '—' : daysLabel(days),
        state: card.state,
        note: card.declared
          ? 'Approved when filed'
          : card.state === 'pending'
            ? 'Waiting on your manager'
            : '',
      };
    });
  }

  // The form

  get draft(): LeaveLike | undefined {
    let { start, end } = this.range;
    return start
      ? { ptoType: this.ptoType, startDate: start, endDate: end ?? start }
      : undefined;
  }

  get draftYear(): LeaveYear | undefined {
    return this.range.start ? yearFor(this.years, this.range.start) : undefined;
  }

  @cached
  get draftCount(): LeaveCount | undefined {
    return this.draft &&
      this.draftYear &&
      calendarsReady(this.draftYear.calendars)
      ? countLeave(this.draft, daysOffIn(this.draftYear.calendars))
      : undefined;
  }

  /** Why the chosen dates can't be asked for, if they can't. */
  get draftProblem(): string | undefined {
    let draft = this.draft;
    if (!draft) {
      return undefined;
    }
    if (!this.draftYear) {
      return 'You have no leave year that covers the first day. Ask HR to add one.';
    }
    if (this.draftCount && !this.draftCount.days.length) {
      return 'Everyone is already off on those days.';
    }
    let clash = this.requests.find(
      (r) =>
        (r.state === 'pending' || r.state === 'approved') && overlaps(r, draft),
    );
    return clash
      ? `You already have leave on some of those days: ${rangeLabel(clash)}.`
      : undefined;
  }

  get draftSummary(): string {
    let count = this.draftCount;
    if (!count || this.draftProblem) {
      return '';
    }
    return [
      `This uses ${daysLabel(count.days.length)}.`,
      skippedLabel(count.skipped),
      this.draftLeft,
    ]
      .filter(Boolean)
      .join(' ');
  }

  get draftLeft(): string {
    if (
      !this.isReady ||
      !this.draftYear ||
      !BALANCE_TYPES.includes(this.ptoType)
    ) {
      return '';
    }
    let balance = balancesOf(this.draftYear, this.requests).find(
      (b) => b.type === this.ptoType,
    )!;
    let left = balance.remaining - (this.draftCount?.days.length ?? 0);
    return left >= 0
      ? `You would have ${daysLabel(left)} left.`
      : `That is ${daysLabel(-left)} more than you have left.`;
  }

  get isDeclared(): boolean {
    return DECLARED_TYPES.includes(this.ptoType);
  }

  get submitLabel(): string {
    return this.isDeclared ? 'File leave' : 'Send to my manager';
  }

  get cantSend(): boolean {
    return !this.draft || Boolean(this.draftProblem);
  }

  get hideRequest(): boolean {
    return (
      !this.year ||
      this.args.context?.canInvoke?.('requestLeave', this.year) === false
    );
  }

  pickYear = (id: string) => (this.pickedYear = id);
  setType = (value: string) => (this.ptoType = value);
  setReason = (value: string) => (this.reason = value);
  setRange = (range: { start: string | null; end: string | null }) => {
    this.range = range;
    this.message = undefined;
  };

  private run = async (name: string, work: () => Promise<string>) => {
    if (this.running) {
      return;
    }
    this.running = name;
    this.message = undefined;
    this.failed = false;
    try {
      this.message = await work();
    } catch (err) {
      this.message = leaveRefusal(err);
      this.failed = true;
    } finally {
      this.running = undefined;
    }
  };

  request = (event: Event) => {
    event.preventDefault();
    let { draft, draftYear: year } = this;
    if (!draft || !year || this.cantSend) {
      return;
    }
    void this.run('request', async () => {
      // The realm sets the state and who is asking; the call sends only what
      // the person chose.
      await operations(year).requestLeave({
        ptoType: this.ptoType,
        startDate: draft.startDate,
        endDate: draft.endDate,
        reason: this.reason,
      });
      this.range = { start: null, end: null };
      this.reason = '';
      return this.isDeclared
        ? 'Filed. Sick and personal leave is approved as you file it.'
        : 'Sent to your manager.';
    });
  };

  withdraw = (row: Row) =>
    void this.run(row.id, async () => {
      await operations(row.card).withdrawLeave();
      return 'Request withdrawn.';
    });

  canWithdraw = (row: Row): boolean =>
    row.state === 'pending' &&
    this.args.context?.canInvoke?.('withdrawLeave', row.card) !== false;

  isRunning = (name: string): boolean => this.running === name;

  // The year

  get calendarId(): string {
    return `${this.year?.id ?? 'leave'}-leave`;
  }

  /** A leave year that starts in April covers two calendar years. */
  @cached
  get calendarYears(): number[] {
    let from = Number(dayKeyOf(this.year?.yearStart).slice(0, 4));
    let to = Number(dayKeyOf(this.year?.yearEnd).slice(0, 4));
    let first = from || new Date().getFullYear();
    return to > first ? [first, first + 1] : [first];
  }

  get severalCalendarYears(): boolean {
    return this.calendarYears.length > 1;
  }

  get calendar() {
    return (this.year?.calendars ?? []).find(Boolean);
  }

  get weekStartsOn(): number {
    return firstDayIn(this.calendar?.region?.country?.code);
  }

  offDaysIn = (year: number): number[] => {
    let week = workWeekIn(this.year?.calendars, year);
    return week
      ? [week.restDay, ...week.offDays].map((d) => WEEKDAYS.indexOf(d))
      : [];
  };

  @cached
  get marks(): YearMark[] {
    let holidays: YearMark[] = (this.year?.calendars ?? [])
      .filter((c) => c?.status === 'published')
      .flatMap((c) =>
        (c.publishedDays ?? []).map((day) => ({
          id: `holiday-${c.id}-${day.key}`,
          date: dayKeyOf(day.observedOn),
          label: `${day.name ?? 'Holiday'}, day off`,
          tone: 'secondary' as const,
        })),
      );
    let dayOff = daysOffIn(this.year?.calendars);
    let leave = this.requests
      .filter((r) => r.state === 'approved' || r.state === 'pending')
      .flatMap((r) =>
        countLeave(r, dayOff).days.map((day) => ({
          id: `${r.id}-${day}`,
          date: day,
          label: `${typeLabel(r.ptoType)} leave, ${stateLabel(r.state).toLowerCase()}`,
          tone: 'primary' as const,
          ghost: r.state === 'pending',
        })),
      );
    return [...holidays, ...leave];
  }

  <template>
    {{#if this.year}}
      <div class='mine'>
        {{#if this.isYearsShort}}
          <p class='quiet' role='status' data-test-years-short>Not every leave
            year could be loaded. Reload the page to try again.</p>
        {{/if}}
        {{#if this.hasYears}}
          <SegmentedControl
            @label='Leave year'
            @options={{this.yearOptions}}
            @value={{this.year.id}}
            @onValueChange={{this.pickYear}}
            class='years'
          />
        {{/if}}

        <div class='balances'>
          {{#each this.balances key='type' as |b|}}
            <Stat
              @label={{concat b.label ' left'}}
              @value={{this.remaining b}}
              @hint={{this.hint b}}
              data-test-balance={{b.type}}
            />
          {{/each}}
        </div>

        {{#unless this.hideRequest}}
          <form aria-label='Ask for leave' {{on 'submit' this.request}}>
            <Field @label='Kind of leave' @reserveMessage={{false}}>
              <Select
                @label='Kind of leave'
                @options={{this.typeOptions}}
                @value={{this.ptoType}}
                @onValueChange={{this.setType}}
              />
            </Field>
            <Field
              @label='First and last day'
              @labelTag='span'
              @reserveMessage={{false}}
              as |_id _messageId labelId|
            >
              {{! The picker takes no label for its own input. }}
              <DateRangePicker
                role='group'
                aria-labelledby={{labelId}}
                @value={{this.range}}
                @onValueChange={{this.setRange}}
              />
            </Field>
            <Field
              @label='Note for your manager (optional)'
              @reserveMessage={{false}}
              class='wide'
              as |id|
            >
              <Input
                @value={{this.reason}}
                @onInput={{this.setReason}}
                id={{id}}
              />
            </Field>
            <p class='wide quiet' role='status' data-test-draft>
              {{#if this.draftProblem}}
                {{this.draftProblem}}
              {{else if this.draftSummary}}
                {{this.draftSummary}}
              {{else if this.isDeclared}}
                Sick and personal leave is approved as you file it.
              {{else}}
                Pick the first and last day to see how much leave it uses.
              {{/if}}
            </p>
            <div>
              <Button
                type='submit'
                @tone='primary'
                @busy={{this.isRunning 'request'}}
                @busyLabel='Sending…'
                @disabled={{this.cantSend}}
              >{{this.submitLabel}}</Button>
            </div>
          </form>
        {{/unless}}

        {{#if this.message}}
          <Callout @tone={{if this.failed 'danger' 'success'}}>
            {{this.message}}
          </Callout>
        {{/if}}

        <section>
          <h3>My requests</h3>
          {{#if this.rows.length}}
            <ul class='rows'>
              {{#each this.rows key='id' as |row|}}
                <li data-test-my-request={{row.id}}>
                  <div class='what'>
                    <strong>{{row.type}}</strong>
                    {{row.range}}
                    ·
                    {{row.days}}
                    {{#if row.note}}<span
                        class='quiet note'
                      >{{row.note}}</span>{{/if}}
                  </div>
                  <StatusChip
                    @value={{stateLabel row.state}}
                    @tone={{toneOf row.state}}
                  />
                  {{#if (this.canWithdraw row)}}
                    <Button
                      @appearance='outlined'
                      @size='s'
                      @busy={{this.isRunning row.id}}
                      {{on 'click' (fn this.withdraw row)}}
                    >Withdraw</Button>
                  {{/if}}
                </li>
              {{/each}}
            </ul>
          {{else if this.isLoadingRequests}}
            <p class='quiet' role='status'>Looking up your requests…</p>
          {{else if this.hasNoRequests}}
            <p class='quiet'>No leave asked for yet.</p>
          {{/if}}
          {{#if this.isRequestsShort}}
            <p class='quiet' role='status' data-test-requests-short>Not every
              request could be loaded. Reload the page to try again.</p>
          {{/if}}
        </section>

        {{#if @showYear}}
          <section>
            <h3>The year</h3>
            <ul class='legend quiet' aria-label='What the marks mean'>
              <li><span class='key' data-key='leave'></span>Approved leave</li>
              <li><span class='key' data-key='pending'></span>Waiting</li>
              <li><span class='key' data-key='holiday'></span>Holiday</li>
            </ul>
            {{#each this.calendarYears as |year|}}
              {{#if this.severalCalendarYears}}<h4>{{year}}</h4>{{/if}}
              <YearCalendar
                @id={{concat this.calendarId '-' year}}
                @year={{year}}
                @marks={{this.marks}}
                @weekStartsOn={{this.weekStartsOn}}
                @offDays={{this.offDaysIn year}}
              >
                <:day as |marks|>
                  <ul class='details'>
                    {{#each marks key='id' as |mark|}}
                      <li>{{mark.label}}</li>
                    {{/each}}
                  </ul>
                </:day>
              </YearCalendar>
            {{/each}}
          </section>
        {{/if}}
      </div>
    {{else if this.isYearsShort}}
      <p class='quiet' role='status' data-test-years-short>Your leave could not
        be loaded. Reload the page to try again.</p>
    {{else}}
      <p class='quiet' role='status'>Looking up your leave…</p>
    {{/if}}
    <style scoped>
      .mine {
        display: grid;
        gap: var(--boxel-sp-lg);
      }
      .years {
        justify-self: start;
      }
      .balances {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(9rem, 1fr));
        gap: var(--boxel-sp);
      }
      form {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(14rem, 1fr));
        gap: var(--boxel-sp);
        padding: var(--boxel-sp);
        border: 1px solid var(--border);
        border-radius: var(--radius);
      }
      .wide {
        grid-column: 1 / -1;
      }
      h3 {
        margin-bottom: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size);
      }
      ul {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .rows li {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
        padding-block: var(--boxel-sp-xs);
        border-bottom: 1px solid var(--border);
      }
      .what {
        flex: 1;
        min-width: min(12rem, 100%);
      }
      .note {
        margin-inline-start: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size-sm);
      }
      .quiet {
        color: var(--muted-foreground);
      }
      .legend {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs) var(--boxel-sp);
        margin-bottom: var(--boxel-sp);
        font-size: var(--boxel-font-size-sm);
      }
      .legend li {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-2xs);
      }
      .key {
        width: 0.75rem;
        height: 0.75rem;
        border-radius: 50%;
      }
      .key[data-key='leave'] {
        background-color: var(--primary);
      }
      .key[data-key='pending'] {
        border: 1px dashed var(--muted-foreground);
      }
      .key[data-key='holiday'] {
        border-radius: 0;
        background-color: var(--secondary);
        box-shadow: inset 0 0 0 1px var(--primary);
      }
      .details {
        display: grid;
        gap: var(--boxel-sp-3xs);
      }
    </style>
  </template>
}

interface LeaveApprovalsSignature {
  Args: { context: CardContext | undefined };
}

/**
 * The requests waiting on whoever is signed in. Draws nothing for someone who
 * manages nobody, unless the search for requests failed: that can't be told
 * from having none, so the section stays and says so.
 */
export class LeaveApprovals extends GlimmerComponent<LeaveApprovalsSignature> {
  team = operations<typeof LeaveYear>(LeaveYear).myTeam.query({});
  queue = operations<typeof LeaveRequest>(LeaveRequest).leaveToApprove.query(
    {},
  );
  // Reaches back past the start of the leave year now running, and the one
  // before when leave years start in January.
  since = `${new Date().getFullYear() - 1}-01-01`;
  approved = operations<typeof LeaveRequest>(LeaveRequest).teamLeave.query({
    since: this.since,
  });

  shows = (team: Results, queue: Results): boolean =>
    team.entries.length > 0 ||
    queue.entries.length > 0 ||
    (!queue.isLoading && !hasEveryResult(queue));

  <template>
    {{#if @context.searchResultsComponent}}
      <@context.searchResultsComponent
        @query={{this.team}}
        @overlays={{false}}
        as |team|
      >
        <@context.searchResultsComponent
          @query={{this.queue}}
          @overlays={{false}}
          as |queue|
        >
          {{#if (this.shows team queue)}}
            <@context.searchResultsComponent
              @query={{this.approved}}
              @overlays={{false}}
              as |approved|
            >
              <ApprovalsBody
                @team={{team}}
                @queue={{queue}}
                @approved={{approved}}
                @since={{this.since}}
                @context={{@context}}
              />
            </@context.searchResultsComponent>
          {{/if}}
        </@context.searchResultsComponent>
      </@context.searchResultsComponent>
    {{/if}}
  </template>
}

interface ApprovalsBodySignature {
  Args: {
    team: Results;
    queue: Results;
    approved: Results;
    /** the earliest day `approved` reaches back to */
    since: string;
    context: CardContext | undefined;
  };
}

interface ApprovalRow {
  id: string;
  card: LeaveRequest;
  who: string;
  type: string;
  range: string;
  days: string;
  left: string;
  isOver: boolean;
  away: string;
}

class ApprovalsBody extends GlimmerComponent<ApprovalsBodySignature> {
  @tracked deciding: string | undefined;
  @tracked message: string | undefined;
  @tracked failed = false;

  teamCards = this.args.context?.getCardCollection(this, () =>
    this.args.team.entries.map((e) => e.id),
  );
  queueCards = this.args.context?.getCardCollection(this, () =>
    this.args.queue.entries.map((e) => e.id),
  );
  approvedCards = this.args.context?.getCardCollection(this, () =>
    this.args.approved.entries.map((e) => e.id),
  );

  get team(): LeaveYear[] {
    return ((this.teamCards?.cards ?? []) as LeaveYear[]).filter(Boolean);
  }

  get approved(): LeaveRequest[] {
    return ((this.approvedCards?.cards ?? []) as LeaveRequest[]).filter(
      Boolean,
    );
  }

  // Part of the approved leave would show more days left than there are.
  get isReady(): boolean {
    let { approved } = this.args;
    return (
      hasEveryResult(approved) &&
      this.approved.length === approved.entries.length
    );
  }

  // The search failed or was cut short, or a request it found didn't load.
  get isQueueShort(): boolean {
    return (
      !this.isLoadingQueue && !hasEveryCard(this.args.queue, this.queueCards)
    );
  }

  get isLoadingQueue(): boolean {
    return this.args.queue.isLoading || this.queueCards?.isLoaded === false;
  }

  get isQueueClear(): boolean {
    return !this.isQueueShort;
  }

  nameOf(userId: string | null | undefined): string {
    return (
      this.team.find((y) => y.userId === userId)?.employeeName || userId || ''
    );
  }

  @cached
  get rows(): ApprovalRow[] {
    let queue = ((this.queueCards?.cards ?? []) as LeaveRequest[]).filter(
      (r) => r?.state === 'pending',
    );
    return queue.map((card) => {
      let year = yearFor(
        this.team.filter((y) => y.userId === card.userId),
        dayKeyOf(card.startDate),
      );
      let days = daysUsed(card, year);
      let left: number | undefined;
      // Leave taken before `since` isn't here, so an older year has no estimate.
      if (
        year &&
        days !== undefined &&
        this.isReady &&
        isWithin(year, this.args.since)
      ) {
        let theirs = this.approved.filter((r) => r.userId === card.userId);
        let balance = balancesOf(year, theirs).find(
          (b) => b.type === card.ptoType,
        );
        left = balance && balance.remaining - days;
      }
      let away = new Set(
        this.approved
          .filter((r) => r.userId !== card.userId && overlaps(r, card))
          .map((r) => this.nameOf(r.userId)),
      );
      return {
        id: card.id,
        card,
        who: this.nameOf(card.userId),
        type: typeLabel(card.ptoType),
        range: rangeLabel(card),
        days: days === undefined ? '—' : daysLabel(days),
        left:
          left === undefined
            ? ''
            : left < 0
              ? `${daysLabel(-left)} over their allowance`
              : `Leaves them ${daysLabel(left)}`,
        isOver: (left ?? 0) < 0,
        away: away.size ? `Also away: ${[...away].join(', ')}` : '',
      };
    });
  }

  hide = (row: ApprovalRow): boolean =>
    this.args.context?.canInvoke?.('decideLeave', row.card) === false;

  isDeciding = (row: ApprovalRow, decision: string): boolean =>
    this.deciding === `${row.id}:${decision}`;

  otherDeciding = (row: ApprovalRow, decision: string): boolean =>
    this.deciding !== undefined && !this.isDeciding(row, decision);

  decide = async (row: ApprovalRow, decision: string) => {
    if (this.deciding) {
      return;
    }
    this.deciding = `${row.id}:${decision}`;
    this.message = undefined;
    this.failed = false;
    try {
      await operations(row.card).decideLeave({ decision });
      this.message = `${row.who}’s leave is ${decision}.`;
    } catch (err) {
      this.message = leaveRefusal(err);
      this.failed = true;
    } finally {
      this.deciding = undefined;
    }
  };

  <template>
    <section class='approvals' aria-label='Leave to approve'>
      <h2>To approve</h2>
      {{#if this.message}}
        <Callout @tone={{if this.failed 'danger' 'success'}}>
          {{this.message}}
        </Callout>
      {{/if}}
      {{#if this.rows.length}}
        <ul>
          {{#each this.rows key='id' as |row|}}
            <li data-test-to-approve={{row.id}}>
              <div class='what'>
                <p><strong>{{row.who}}</strong>
                  ·
                  {{row.type}}
                  ·
                  {{row.range}}
                  ·
                  {{row.days}}</p>
                {{#if row.card.reason}}<p
                    class='quiet'
                  >{{row.card.reason}}</p>{{/if}}
                {{#if row.left}}<p
                    class='quiet {{if row.isOver "over"}}'
                  >{{row.left}}</p>{{/if}}
                {{#if row.away}}<p class='quiet'>{{row.away}}</p>{{/if}}
              </div>
              {{#unless (this.hide row)}}
                <Button
                  @tone='success'
                  @appearance='outlined'
                  @size='s'
                  @busy={{this.isDeciding row 'approved'}}
                  @disabled={{this.otherDeciding row 'approved'}}
                  {{on 'click' (fn this.decide row 'approved')}}
                >Approve</Button>
                <Button
                  @tone='danger'
                  @appearance='outlined'
                  @size='s'
                  @busy={{this.isDeciding row 'declined'}}
                  @disabled={{this.otherDeciding row 'declined'}}
                  {{on 'click' (fn this.decide row 'declined')}}
                >Decline</Button>
              {{/unless}}
            </li>
          {{/each}}
        </ul>
      {{else if this.isLoadingQueue}}
        <p class='quiet' role='status'>Looking up requests…</p>
      {{else if this.isQueueClear}}
        <EmptyState
          @size='s'
          @title='Nothing is waiting for you'
          @texture={{false}}
        />
      {{/if}}
      {{#if this.isQueueShort}}
        <p class='quiet' role='status' data-test-queue-short>Not every request
          could be loaded. Reload the page to try again.</p>
      {{/if}}
    </section>
    <style scoped>
      .approvals {
        display: grid;
        gap: var(--boxel-sp-sm);
      }
      ul {
        margin: 0;
        padding: 0;
        list-style: none;
      }
      li {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
        padding-block: var(--boxel-sp-sm);
        border-bottom: 1px solid var(--border);
      }
      .what {
        display: grid;
        flex: 1;
        gap: var(--boxel-sp-5xs);
        min-width: min(14rem, 100%);
      }
      .quiet {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
      }
      .over {
        color: var(--warning-ink);
      }
    </style>
  </template>
}
