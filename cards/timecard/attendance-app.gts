import GlimmerComponent from '@glimmer/component';
import { cached } from '@glimmer/tracking';
import type { ComponentLike } from '@glint/template';
import {
  CardDef,
  Component,
  contains,
  field,
  type BaseDef,
  type CardContext,
} from 'https://cardstack.com/base/card-api';
import StringField from 'https://cardstack.com/base/string';
import { operations } from 'https://cardstack.com/base/operations';
import CalendarClockIcon from '@cardstack/boxel-icons/calendar-clock';
import { EmptyState } from '@cardstack/pretui/components/empty-state';

import { AttendanceRecord } from '../attendance/attendance-record';
import { LeaveRequest } from '../attendance/leave-request';
import { currentRecords } from '../attendance/board-fold';
import { TodayBoard } from '../attendance/today-board';
import { localClock } from '../attendance/attendance-day';
import { LeaveApprovals, MyLeave } from '../leave/leave-sections';

interface LiveRecordsSignature {
  Args: {
    entries: { id: string }[] | undefined;
    isLoading: boolean;
    context: CardContext | undefined;
    // Show only the first N rows; `mine` sorts the latest year first, so an
    // admin creates next year's record when the year turns over.
    limit?: number;
  };
  Blocks: { empty: [] };
}

// The saved search says which records are mine; each is then loaded as a live
// card, so its check-in button works without the hover a prerendered row needs.
class LiveRecords extends GlimmerComponent<LiveRecordsSignature> {
  collection = this.args.context?.getCardCollection(this, () =>
    this.args.entries?.slice(0, this.args.limit ?? undefined).map((e) => e.id),
  );

  get items(): { id: string; component: ComponentLike }[] {
    return (this.collection?.cards ?? []).map((card) => ({
      id: card.id,
      component: (card.constructor as typeof BaseDef).getComponent(
        card,
      ) as unknown as ComponentLike,
    }));
  }

  get isEmpty(): boolean {
    return !this.args.isLoading && !this.args.entries?.length;
  }

  <template>
    {{#if this.isEmpty}}
      {{yield to='empty'}}
    {{else}}
      <div class='records'>
        {{#each this.items key='id' as |item|}}
          <item.component @format='embedded' />
        {{/each}}
      </div>
    {{/if}}
    <style scoped>
      .records {
        display: grid;
        gap: var(--boxel-sp);
      }
    </style>
  </template>
}

interface ManagerPanelSignature {
  Args: {
    team: { id: string }[] | undefined;
    away: { id: string }[] | undefined;
    isLoading: boolean;
    context: CardContext | undefined;
    timezone: string;
  };
}

// The manager's view: the Today board and the team's attendance records.
class ManagerPanel extends GlimmerComponent<ManagerPanelSignature> {
  teamCards = this.args.context?.getCardCollection(this, () =>
    this.args.team?.map((e) => e.id),
  );

  get currentTeam(): { id: string }[] | undefined {
    // Deduped only once every record has loaded, so an older year never shows
    // in place of a newer one that is still on its way.
    return this.teamLoaded
      ? currentRecords((this.teamCards?.cards ?? []) as AttendanceRecord[])
      : [];
  }

  get teamLoaded(): boolean {
    // The collection drops a record it can't load, so wait on its own loaded
    // flag rather than for every entry to arrive.
    return Boolean(this.teamCards?.isLoaded);
  }

  get teamLoading(): boolean {
    return Boolean(this.args.isLoading) || !this.teamLoaded;
  }

  get isManager(): boolean {
    return Boolean(this.args.team?.length);
  }

  <template>
    {{#if this.isManager}}
      <section aria-labelledby='today-heading'>
        <h2 id='today-heading'>Today</h2>
        <TodayBoard
          @teamEntries={{@team}}
          @leaveEntries={{@away}}
          @isLoading={{@isLoading}}
          @context={{@context}}
          @timezone={{@timezone}}
        />
      </section>

      <section aria-labelledby='team-heading'>
        <h2 id='team-heading'>My team</h2>
        <LiveRecords
          @entries={{this.currentTeam}}
          @isLoading={{this.teamLoading}}
          @context={{@context}}
        >
          <:empty>
            <p class='sub'>Nobody reports to you here.</p>
          </:empty>
        </LiveRecords>
      </section>
    {{/if}}
    <style scoped>
      h2 {
        margin: 0 0 var(--boxel-sp-xs);
        font-size: var(--boxel-font-size);
      }
      .sub {
        margin: 0;
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

class AppView extends Component<typeof AttendanceApp> {
  // Each saved search answers only for the person signed in: their own record,
  // and the records and leave of the people they manage.
  mine = operations<typeof AttendanceRecord>(AttendanceRecord).mine.query({});
  myTeam = operations<typeof AttendanceRecord>(AttendanceRecord).myTeam.query(
    {},
  );
  // Leave that ended before yesterday is no use to the board. A day of slack
  // keeps a leave that ends today listed in any zone.
  @cached
  get teamLeave() {
    let yesterday = localClock(
      new Date(Date.now() - 86_400_000),
      this.timezone,
    ).day;
    return operations<typeof LeaveRequest>(LeaveRequest).teamLeave.query({
      since: yesterday,
    });
  }

  get timezone(): string {
    return this.args.model.timezone || 'UTC';
  }

  get todayLabel(): string {
    let { day, label } = localClock(new Date(), this.timezone);
    return `${day} · ${label} (${this.timezone})`;
  }

  <template>
    <article class='app'>
      <header>
        <h1>{{if @model.name @model.name 'Time Card'}}</h1>
        <p class='sub'>{{this.todayLabel}}</p>
      </header>

      <section aria-labelledby='mine-heading'>
        <h2 id='mine-heading'>My attendance</h2>
        {{#if @context.searchResultsComponent}}
          <@context.searchResultsComponent
            @query={{this.mine}}
            @overlays={{false}}
            as |results|
          >
            <LiveRecords
              @entries={{results.entries}}
              @isLoading={{results.isLoading}}
              @context={{@context}}
              @limit={{1}}
            >
              <:empty>
                <EmptyState
                  @title='No attendance record for you yet'
                  @message='Ask an admin to make sure your Boxel account is on your employee record.'
                />
              </:empty>
            </LiveRecords>
          </@context.searchResultsComponent>
        {{/if}}
      </section>

      <section aria-labelledby='leave-heading'>
        <h2 id='leave-heading'>My leave</h2>
        <MyLeave @context={{@context}}>
          <:empty>
            <p class='sub'>No leave year for you yet. Ask an admin to add one.</p>
          </:empty>
        </MyLeave>
      </section>
      <LeaveApprovals @context={{@context}} />

      {{#if @context.searchResultsComponent}}
        <@context.searchResultsComponent
          @query={{this.myTeam}}
          @overlays={{false}}
          as |team|
        >
          <@context.searchResultsComponent
            @query={{this.teamLeave}}
            @overlays={{false}}
            as |away|
          >
            <ManagerPanel
              @team={{team.entries}}
              @away={{away.entries}}
              @isLoading={{team.isLoading}}
              @context={{@context}}
              @timezone={{this.timezone}}
            />
          </@context.searchResultsComponent>
        </@context.searchResultsComponent>
      {{/if}}
    </article>
    <style scoped>
      .app {
        display: grid;
        gap: var(--boxel-sp-lg);
        padding: var(--boxel-sp-lg);
        max-width: 48rem;
      }
      h1 {
        margin: 0;
        font-size: var(--boxel-font-size-xl);
      }
      h2 {
        margin: 0 0 var(--boxel-sp-xs);
        font-size: var(--boxel-font-size);
      }
      .sub {
        margin: 0;
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

// The attendance realm's home: check in and out, my attendance, and the
// records of the people I manage. `timezone` is the organization's clock.
export class AttendanceApp extends CardDef {
  static displayName = 'Attendance App';
  static icon = CalendarClockIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field timezone = contains(StringField, {
    description:
      "The organization's IANA time zone, such as America/New_York. It decides today, late and early",
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: AttendanceApp) {
      return this.name || 'Time Card';
    },
  });

  static isolated = AppView;
}
