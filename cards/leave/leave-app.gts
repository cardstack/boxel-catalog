import GlimmerComponent from '@glimmer/component';
import { cached } from '@glimmer/tracking';
import {
  CardDef,
  Component,
  StringField,
  contains,
  field,
  realmURL,
  type CardContext,
} from '@cardstack/base/card-api';
import { identifyCard, type Query } from '@cardstack/runtime-common';
import PlaneIcon from '@cardstack/boxel-icons/plane';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { Table } from '@cardstack/pretui/components/table';

import { dayKeyOf, leaveBalances, rangeLabel } from '../attendance/leave-days';
import { LeaveRequest } from '../attendance/leave-request';
import { RichFittedCard } from '../shared/rich-fitted-card';
import { calendarsReady, daysOffIn, yearFor } from './days-off';
import { LeaveApprovals, MyLeave } from './leave-sections';
import { LeaveYear } from './leave-year';

interface EveryoneSignature {
  Args: { context: CardContext | undefined; realm: string | undefined };
}

// Everyone's days left, for whoever may read the whole workspace: HR. Under
// the leave roles policy a search like this one finds nothing for staff or
// managers, so the section isn't drawn for them.
class Everyone extends GlimmerComponent<EveryoneSignature> {
  yearSearch = this.args.context?.getCards(
    this,
    () => this.queryFor(LeaveYear),
    () => this.realms,
    { isLive: true },
  );
  requestSearch = this.args.context?.getCards(
    this,
    () => this.queryFor(LeaveRequest),
    () => this.realms,
    { isLive: true },
  );

  get realms(): string[] {
    return this.args.realm ? [this.args.realm] : [];
  }

  private queryFor(card: typeof CardDef): Query | undefined {
    let type = identifyCard(card);
    return type && this.args.realm ? { filter: { type } } : undefined;
  }

  get years(): LeaveYear[] {
    return ((this.yearSearch?.instances ?? []) as LeaveYear[]).filter(Boolean);
  }

  get requests(): LeaveRequest[] {
    return ((this.requestSearch?.instances ?? []) as LeaveRequest[]).filter(
      Boolean,
    );
  }

  // The total is 0 until the search first answers, and when it fails.
  get hasEveryRequest(): boolean {
    return (
      !this.requestSearch?.isLoading &&
      !this.requestSearch?.meta?.incomplete &&
      this.requests.length >= (this.requestSearch?.meta?.page?.total ?? 0)
    );
  }

  get isCutShort(): boolean {
    return (
      !this.yearSearch?.isLoading &&
      this.years.length < (this.yearSearch?.meta?.page?.total ?? 0)
    );
  }

  /** Each person's current leave year, or their latest. */
  @cached
  get rows() {
    let today = dayKeyOf(new Date());
    let byPerson = new Map<string, LeaveYear[]>();
    for (let year of this.years) {
      let key = year.userId || year.id;
      byPerson.set(key, [...(byPerson.get(key) ?? []), year]);
    }
    return [...byPerson.values()]
      .map((years) => {
        let latestFirst = [...years].sort((a, b) =>
          dayKeyOf(b.yearStart).localeCompare(dayKeyOf(a.yearStart)),
        );
        let year = yearFor(latestFirst, today) ?? latestFirst[0]!;
        let theirs = this.requests.filter(
          (r) => r.userId && r.userId === year.userId,
        );
        let ready = this.hasEveryRequest && calendarsReady(year.calendars);
        return {
          id: year.id,
          name: year.employeeName,
          period: rangeLabel({
            startDate: year.yearStart,
            endDate: year.yearEnd,
          }),
          balances: leaveBalances(
            year.allowances,
            theirs,
            year.yearStart,
            year.yearEnd,
            daysOffIn(year.calendars),
          ).map((b) => ({
            type: b.type,
            text: ready ? `${b.remaining} of ${b.allowed}` : '—',
          })),
          waiting: this.hasEveryRequest
            ? theirs.filter((r) => r.state === 'pending').length
            : '—',
        };
      })
      .sort((a, b) => a.name.localeCompare(b.name));
  }

  <template>
    {{#if this.rows.length}}
      <section class='everyone' aria-label='Everyone’s leave'>
        <h2>Everyone</h2>
        <Table @label='Days left for everyone'>
          <:head>
            <tr>
              <th>Person</th>
              <th>Vacation left</th>
              <th>Sick left</th>
              <th>Personal left</th>
              <th>Waiting</th>
            </tr>
          </:head>
          <:body>
            {{#each this.rows key='id' as |row|}}
              <tr data-test-person={{row.name}}>
                <td><strong>{{row.name}}</strong>
                  <span class='quiet'>{{row.period}}</span></td>
                {{#each row.balances key='type' as |b|}}
                  <td data-test-left={{b.type}}>{{b.text}}</td>
                {{/each}}
                <td>{{row.waiting}}</td>
              </tr>
            {{/each}}
          </:body>
        </Table>
        {{#if this.isCutShort}}
          <p class='quiet'>Only the first
            {{this.years.length}}
            leave years are shown.</p>
        {{/if}}
      </section>
    {{/if}}
    <style scoped>
      .everyone {
        display: grid;
        gap: var(--boxel-sp-sm);
        overflow-x: auto;
      }
      td {
        font-variant-numeric: tabular-nums;
      }
      .quiet {
        display: block;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
      }
    </style>
  </template>
}

class LeavePage extends Component<typeof LeaveApp> {
  get realm(): string | undefined {
    return this.args.model[realmURL]?.href;
  }

  <template>
    <article class='page'>
      <h1><@fields.cardTitle /></h1>
      <LeaveApprovals @context={{@context}} />
      <section aria-label='My leave'>
        <h2>My leave</h2>
        <MyLeave @context={{@context}} @showYear={{true}}>
          <:empty>
            <EmptyState
              @size='s'
              @title='No leave year for you yet'
              @message='Ask HR to add a Leave Year card with your Boxel user id.'
            />
          </:empty>
        </MyLeave>
      </section>
      <Everyone @context={{@context}} @realm={{this.realm}} />
    </article>
    <style scoped>
      .page {
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-xl);
        height: 100%;
        padding: var(--boxel-sp-xl);
        overflow-y: auto;
      }
      h2 {
        margin-bottom: var(--boxel-sp-sm);
      }
    </style>
  </template>
}

/**
 * Where staff ask for time off and managers decide. It holds no leave itself:
 * it asks the workspace for the cards of whoever is signed in, so two people
 * see different pages.
 */
export class LeaveApp extends CardDef {
  static displayName = 'Leave';
  static icon = PlaneIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: LeaveApp) {
      return this.cardInfo?.name?.trim() || this.name || 'Leave';
    },
  });

  static isolated = LeavePage;

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='summary'>
        <strong><@fields.cardTitle /></strong>
        <p>Ask for time off, approve it, and see the days left.</p>
      </div>
      <style scoped>
        .summary {
          display: grid;
          gap: var(--boxel-sp-3xs);
          padding: var(--boxel-sp);
        }
        p {
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <RichFittedCard>
        <:title><@fields.cardTitle /></:title>
        <:subtitle>Ask for time off and see the days left</:subtitle>
      </RichFittedCard>
    </template>
  };
}
