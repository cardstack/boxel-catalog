import {
  CardDef,
  Component,
  FieldDef,
  contains,
  field,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import BooleanField from '@cardstack/base/boolean';
import DateField from '@cardstack/base/date';
import NumberField from '@cardstack/base/number';
import StringField from '@cardstack/base/string';
import {
  actor,
  bxl,
  instance,
  operation,
  params,
  type OperationDeclaration,
} from '@cardstack/base/operations';
import CalendarHeartIcon from '@cardstack/boxel-icons/calendar-heart';
import PalmtreeIcon from '@cardstack/boxel-icons/palmtree';

import { LeaveRequest } from '../attendance/leave-request';
import { rangeLabel } from '../attendance/leave-days';
import { CompanyCalendar } from '../holiday-calendar/company-calendar';
import { Employee } from '../hr/employee';
import { PtoTypeField } from '../hr/pto-request';
import { Detail, Metric, RichFittedCard } from '../shared/rich-fitted-card';

// Rows come back as data only; the app loads each card live.
const DATA_ONLY = {
  isolated: 'unshareable',
  embedded: 'unshareable',
  fitted: 'unshareable',
  atom: 'unshareable',
  head: 'unshareable',
} as const;

// Whole days of leave a year, set by an admin. Days carried over from the year
// before are added in by hand.
export class LeaveAllowances extends FieldDef {
  static displayName = 'Leave Allowances';
  static icon = PalmtreeIcon;

  @field vacation = contains(NumberField);
  @field sick = contains(NumberField);
  @field personal = contains(NumberField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <dl>
        <div><dt>Vacation</dt><dd><@fields.vacation /></dd></div>
        <div><dt>Sick</dt><dd><@fields.sick /></dd></div>
        <div><dt>Personal</dt><dd><@fields.personal /></dd></div>
      </dl>
      <style scoped>
        dl {
          display: flex;
          flex-wrap: wrap;
          gap: var(--boxel-sp-xs) var(--boxel-sp-lg);
          margin: 0;
        }
        dt {
          color: var(--muted-foreground);
          font-size: var(--boxel-font-size-sm);
        }
        dd {
          margin: 0;
          font-weight: 600;
        }
      </style>
    </template>
  };
}

class LeaveYearView extends Component<typeof LeaveYear> {
  <template>
    <article class='year'>
      <h2><@fields.cardTitle /></h2>
      <section>
        <h3>Days allowed</h3>
        <@fields.allowances />
      </section>
      <section>
        <h3>Company calendars</h3>
        {{#if @model.calendars.length}}
          <ul>
            {{#each @fields.calendars as |Calendar|}}
              <li><Calendar @format='atom' /></li>
            {{/each}}
          </ul>
        {{else}}
          <p class='quiet'>None linked, so weekends and holidays count as leave.</p>
        {{/if}}
      </section>
    </article>
    <style scoped>
      .year {
        display: grid;
        gap: var(--boxel-sp-lg);
        padding: var(--boxel-sp-lg);
      }
      h3 {
        margin-bottom: var(--boxel-sp-xs);
        font-size: var(--boxel-font-size);
      }
      ul {
        display: flex;
        flex-wrap: wrap;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .quiet {
        color: var(--muted-foreground);
      }
    </style>
  </template>
}

/**
 * What one person may take in one leave year, and who decides their leave. The
 * days left are worked out from their approved requests and never stored.
 *
 * `userId`, `managerUserId` and `name` are copied here on purpose. A realm
 * policy grant reads only this card's own fields, and staff and managers can't
 * open the Employee card, which holds the salary.
 */
export class LeaveYear extends CardDef {
  static displayName = 'Leave Year';
  static icon = CalendarHeartIcon;

  @field employee = linksTo(() => Employee);
  @field name = contains(StringField, {
    description:
      "The person's name, as they and their manager see it. They can't open the linked employee card",
  });
  @field userId = contains(StringField, {
    description:
      "The person's Boxel user id, such as @asha.raman:boxel.example",
  });
  @field managerUserId = contains(StringField, {
    description: 'The Boxel user id of whoever approves their leave',
  });
  @field yearStart = contains(DateField, {
    description:
      'First day of the leave year. Leave that starts from this day counts toward the allowances',
  });
  @field yearEnd = contains(DateField, {
    description: 'Last day of the leave year',
  });
  @field allowances = contains(LeaveAllowances);
  @field calendars = linksToMany(() => CompanyCalendar, {
    description:
      'The company calendars whose holidays and days off use up no leave. Link next year too, for leave over New Year',
  });

  @field employeeName = contains(StringField, {
    computeVia: function (this: LeaveYear) {
      return this.name || this.employee?.name || this.userId || '';
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: LeaveYear) {
      return (
        this.cardInfo?.name?.trim() ||
        [
          this.employeeName,
          rangeLabel({ startDate: this.yearStart, endDate: this.yearEnd }),
        ]
          .filter(Boolean)
          .join(' · ') ||
        'Untitled Leave Year'
      );
    },
  });

  // The employee card carries the salary, so a read names it and never
  // carries it.
  @operation static read = {
    base: 'read',
    links: 'ids',
    html: DATA_ONLY,
  } satisfies OperationDeclaration;

  @operation static requestLeave = {
    base: 'create',
    of: LeaveRequest,
    params: {
      ptoType: PtoTypeField,
      startDate: DateField,
      endDate: DateField,
      reason: StringField,
      requestedDate: StringField,
      declared: BooleanField,
      state: StringField,
    },
    // A request that fails the checks makes `select` produce nothing, which
    // the realm refuses as a payload the input stage could not shape. A
    // declared day is approved as filed, so it is capped: at most 5 days,
    // starting from 14 days ago to 30 days ahead.
    input: bxl`
      NOW() as $n
      | (["sick", "personal"] | any(. == params("ptoType"))) as $declared
      | select(
        (["vacation", "sick", "personal", "parental", "unpaid"] | any(. == params("ptoType")))
        and (params("startDate") | test("^[0-9]{4}-((0[1-9]|1[0-2])-(0[1-9]|1[0-9]|2[0-8])|(0[13-9]|1[0-2])-(29|30)|(0[13578]|1[02])-31|02-29)$"))
        and (params("endDate") | test("^[0-9]{4}-((0[1-9]|1[0-2])-(0[1-9]|1[0-9]|2[0-8])|(0[13-9]|1[0-2])-(29|30)|(0[13578]|1[02])-31|02-29)$"))
        and (TEXT(DATEVALUE(params("startDate")); "yyyy-mm-dd") == params("startDate"))
        and (TEXT(DATEVALUE(params("endDate")); "yyyy-mm-dd") == params("endDate"))
        and params("endDate") >= params("startDate")
        and (IF($declared; (DATEVALUE(params("endDate")) - DATEVALUE(params("startDate")) <= 4 and DATEVALUE(params("startDate")) >= INT($n) - 14 and DATEVALUE(params("startDate")) <= INT($n) + 30); true))
      )
      | . + { requestedDate: TEXT($n; "yyyy-mm-dd"), declared: $declared, state: IF($declared; "approved"; "pending") }
    `,
    fill: {
      ptoType: params('ptoType'),
      startDate: params('startDate'),
      endDate: params('endDate'),
      reason: params('reason'),
      requestedDate: params('requestedDate'),
      declared: params('declared'),
      state: params('state'),
      userId: actor(),
      managerUserId: instance('managerUserId'),
    },
  } satisfies OperationDeclaration;

  @operation static mine = {
    base: 'query',
    links: 'ids',
    html: DATA_ONLY,
    query: {
      filter: { on: () => LeaveYear, eq: { userId: actor() } },
      sort: [{ on: () => LeaveYear, by: 'yearStart', direction: 'desc' }],
    },
  } satisfies OperationDeclaration;

  @operation static myTeam = {
    base: 'query',
    links: 'ids',
    html: DATA_ONLY,
    query: {
      filter: { on: () => LeaveYear, eq: { managerUserId: actor() } },
      sort: [{ on: () => LeaveYear, by: 'yearStart', direction: 'desc' }],
    },
  } satisfies OperationDeclaration;

  static isolated = LeaveYearView;
  static embedded = LeaveYearView;

  static fitted = class Fitted extends Component<typeof this> {
    get period(): string {
      return rangeLabel({
        startDate: this.args.model.yearStart,
        endDate: this.args.model.yearEnd,
      });
    }

    get vacation(): string {
      return String(this.args.model.allowances?.vacation ?? 0);
    }

    <template>
      <RichFittedCard>
        <:title><@fields.employeeName /></:title>
        <:subtitle>{{this.period}}</:subtitle>
        <:metric><Metric
            @value={{this.vacation}}
            @label='vacation days'
          /></:metric>
        <:details>
          <Detail @label='Sick'><@fields.allowances.sick /></Detail>
          <Detail @label='Personal'><@fields.allowances.personal /></Detail>
        </:details>
      </RichFittedCard>
    </template>
  };
}
