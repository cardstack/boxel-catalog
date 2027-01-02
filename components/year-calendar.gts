import GlimmerComponent from '@glimmer/component';
import { array, concat } from '@ember/helper';
import { on } from '@ember/modifier';
import { cached } from '@glimmer/tracking';
import { Choreo } from '@cardstack/choreo';
import { Popover } from '@cardstack/pretui/components/popover';
import { VisuallyHidden } from '@cardstack/pretui/components/visually-hidden';
import { motion, spring } from 'glimmer-motion';

/** One marked day. Keep `id` the same when its date changes and it travels. */
export interface YearMark {
  id: string;
  /** 'YYYY-MM-DD' */
  date: string;
  /** read out with the day, so it also says what the tone means */
  label: string;
  /** 'primary' when left out; 'secondary' is square, so color isn't the only cue */
  tone?: 'primary' | 'accent' | 'secondary';
  /** a dashed ring instead of a fill: where something used to be */
  ghost?: boolean;
}

interface YearCalendarSignature {
  Args: {
    /** unique on the page, such as the card's id: marks fly between days by it */
    id: string;
    year: number;
    marks?: YearMark[];
    /** 0 is Sunday (the default), 1 Monday */
    weekStartsOn?: number;
    /** weekdays drawn as days off, 0 is Sunday */
    offDays?: number[];
    /** for the month and weekday names; 'en' when left out */
    locale?: string;
  };
  Blocks: {
    /** what a click on a marked day opens; without it the days are plain */
    day?: [marks: YearMark[]];
  };
  Element: HTMLDivElement;
}

interface Day {
  iso: string;
  number: number;
  weekday: number;
  title: string;
}

interface Month {
  key: string;
  name: string;
  /** null pads the first and last week */
  weeks: (Day | null)[][];
}

interface WeekdayName {
  key: number;
  short: string;
  long: string;
}

const travel = spring({ visualDuration: 0.55, bounce: 0.18 });

// A year at a glance: twelve small months with marked days. It knows about
// days and marks and nothing about what they mean. When a mark's date changes
// it flies to its new day, so a change of plan reads as one.
export class YearCalendar extends GlimmerComponent<YearCalendarSignature> {
  get locale(): string {
    return this.args.locale ?? 'en';
  }

  get weekStartsOn(): number {
    return (((this.args.weekStartsOn ?? 0) % 7) + 7) % 7;
  }

  @cached
  get weekdays(): WeekdayName[] {
    let short = this.format({ weekday: 'narrow' });
    let long = this.format({ weekday: 'long' });
    return Array.from({ length: 7 }, (_, i) => {
      let key = (this.weekStartsOn + i) % 7;
      // 1 January 2023 was a Sunday.
      let date = new Date(Date.UTC(2023, 0, 1 + key));
      return { key, short: short.format(date), long: long.format(date) };
    });
  }

  @cached
  get months(): Month[] {
    let year = Math.trunc(Number(this.args.year));
    if (!Number.isFinite(year)) {
      return [];
    }
    let monthName = this.format({ month: 'long' });
    let dayTitle = this.format({
      weekday: 'long',
      day: 'numeric',
      month: 'long',
    });
    return Array.from({ length: 12 }, (_, month) => {
      let first = new Date(Date.UTC(year, month, 1));
      let length = new Date(Date.UTC(year, month + 1, 0)).getUTCDate();
      let lead = (first.getUTCDay() - this.weekStartsOn + 7) % 7;
      let cells: (Day | null)[] = Array.from({ length: lead }, () => null);
      for (let number = 1; number <= length; number++) {
        let date = new Date(Date.UTC(year, month, number));
        cells.push({
          iso: date.toISOString().slice(0, 10),
          number,
          weekday: date.getUTCDay(),
          title: dayTitle.format(date),
        });
      }
      while (cells.length % 7) {
        cells.push(null);
      }
      let weeks: (Day | null)[][] = [];
      for (let i = 0; i < cells.length; i += 7) {
        weeks.push(cells.slice(i, i + 7));
      }
      return { key: `${year}-${month}`, name: monthName.format(first), weeks };
    });
  }

  @cached
  get marksByDay(): Map<string, YearMark[]> {
    let byDay = new Map<string, YearMark[]>();
    for (let mark of this.args.marks ?? []) {
      byDay.set(mark.date, [...(byDay.get(mark.date) ?? []), mark]);
    }
    return byDay;
  }

  private format(options: Intl.DateTimeFormatOptions) {
    return new Intl.DateTimeFormat(this.locale, {
      ...options,
      // The grid is Gregorian, whatever calendar the locale would pick.
      calendar: 'gregory',
      timeZone: 'UTC',
    });
  }

  marksOn = (day: Day): YearMark[] => this.marksByDay.get(day.iso) ?? [];

  isOff = (day: Day): boolean =>
    this.args.offDays?.includes(day.weekday) ?? false;

  // The ink that reads on the topmost fill.
  toneOf = (day: Day): string | undefined => {
    let filled = this.marksOn(day).filter((m) => !m.ghost);
    return filled.length
      ? (filled[filled.length - 1]!.tone ?? 'primary')
      : undefined;
  };

  describe = (day: Day): string =>
    `${day.title}: ${this.marksOn(day)
      .map((m) => m.label)
      .join(', ')}`;

  <template>
    <div class='year' ...attributes>
      <Choreo as |c|>
        <div class='months'>
          {{#each this.months key='key' as |month|}}
            <table class='month'>
              <caption>{{month.name}}</caption>
              <thead>
                <tr>
                  {{#each this.weekdays key='key' as |weekday|}}
                    <th scope='col' abbr={{weekday.long}}>{{weekday.short}}</th>
                  {{/each}}
                </tr>
              </thead>
              <tbody>
                {{#each month.weeks as |week|}}
                  <tr>
                    {{#each week as |day|}}
                      {{#if day}}
                        {{#let (this.marksOn day) as |marks|}}
                          <td
                            data-off={{if (this.isOff day) 'true'}}
                            data-tone={{this.toneOf day}}
                            data-test-day={{day.iso}}
                          >
                            <div class='slot'>
                              {{#each marks key='id' as |mark|}}
                                <span
                                  class='mark'
                                  data-tone={{if mark.tone mark.tone 'primary'}}
                                  data-ghost={{if mark.ghost 'true'}}
                                  aria-hidden='true'
                                  {{motion
                                    id=(concat @id '-' mark.id)
                                    role='mark'
                                  }}
                                  data-test-mark={{mark.id}}
                                ></span>
                              {{/each}}
                              {{#if marks.length}}
                                {{#if (has-block 'day')}}
                                  <Popover class='opener' @label={{day.title}}>
                                    <:trigger as |open toggle|>
                                      {{! A day in the grid, not a labeled
                                      control: Pret UI's own Calendar draws its
                                      days as plain buttons too. }}
                                      <button
                                        type='button'
                                        class='day'
                                        aria-label={{this.describe day}}
                                        aria-expanded={{if open 'true' 'false'}}
                                        {{on 'click' toggle}}
                                      >{{day.number}}</button>
                                    </:trigger>
                                    <:default>{{yield
                                        marks
                                        to='day'
                                      }}</:default>
                                  </Popover>
                                {{else}}
                                  <span class='day' title={{this.describe day}}>
                                    <span
                                      aria-hidden='true'
                                    >{{day.number}}</span>
                                    <VisuallyHidden>{{this.describe
                                        day
                                      }}</VisuallyHidden>
                                  </span>
                                {{/if}}
                              {{else}}
                                <span class='day'>{{day.number}}</span>
                              {{/if}}
                            </div>
                          </td>
                        {{/let}}
                      {{else}}
                        <td></td>
                      {{/if}}
                    {{/each}}
                  </tr>
                {{/each}}
              </tbody>
            </table>
          {{/each}}
        </div>

        {{! A mark whose date changed flies to its new day while others come and
          go. `received` rather than `moved`: a page that shifts under the
          calendar moves every mark, and none of them should fly for it. }}
        <c.Hold @of={{c.counterpart 'mark'}} @opacity={{0}} />
        <c.Tween @of={{c.removed 'mark'}} @opacity={{0}} @duration={{0.15}} />
        <c.Move
          @of={{c.received 'mark'}}
          @spring={{travel}}
          @size={{false}}
          @swap='none'
        />
        <c.Tween
          @of={{c.inserted 'mark'}}
          @opacity={{array 0 1}}
          @scale={{array 0.6 1}}
          @duration={{0.2}}
        />
      </Choreo>
    </div>
    <style scoped>
      .year {
        --_year-day: 1.75rem;
        --_year-mark: 1.625rem;
      }
      .months {
        display: grid;
        grid-template-columns: repeat(auto-fill, minmax(13rem, 1fr));
        gap: var(--boxel-sp-lg) var(--boxel-sp-xl);
        align-items: start;
      }
      .month {
        width: 100%;
        table-layout: fixed;
        border-collapse: collapse;
        text-align: center;
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
      }
      caption {
        padding: 0 var(--boxel-sp-3xs) var(--boxel-sp-3xs);
        text-align: start;
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
      }
      th {
        padding: 0 0 var(--boxel-sp-4xs);
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-2xs);
        font-weight: 500;
      }
      td {
        height: var(--_year-day);
        padding: 0;
      }
      /* The slot is positioned and the cell isn't, so a mark in flight passes
         over every cell's background and under every number. */
      .slot {
        position: relative;
      }
      td[data-off] {
        color: var(--muted-foreground);
        background-color: var(--muted);
      }
      .day {
        position: relative;
        z-index: 1;
        display: grid;
        place-items: center;
        width: 100%;
        height: var(--_year-day);
        padding: 0;
        border: 0;
        background: none;
        color: inherit;
        font: inherit;
        transition: color 0.2s;
      }
      .opener {
        position: relative;
        z-index: 1;
        display: grid;
        justify-items: center;
      }
      /* An open day's panel covers the numbers of the days after it. */
      .opener:has([aria-expanded='true']) {
        z-index: 2;
      }
      button.day {
        width: var(--_year-day);
      }
      button.day:focus-visible {
        outline: 2px solid var(--ring);
        outline-offset: -2px;
        border-radius: var(--boxel-border-radius-sm);
      }
      .mark {
        position: absolute;
        inset-block-start: calc((100% - var(--_year-mark)) / 2);
        inset-inline-start: calc((100% - var(--_year-mark)) / 2);
        width: var(--_year-mark);
        height: var(--_year-mark);
        border-radius: 50%;
        opacity: 1;
        pointer-events: none;
      }
      .mark[data-tone='primary'] {
        background-color: var(--primary);
      }
      .mark[data-tone='accent'] {
        background-color: var(--accent);
        box-shadow: inset 0 0 0 1px var(--muted-foreground);
      }
      .mark[data-tone='secondary'] {
        border-radius: 0;
        background-color: var(--secondary);
        box-shadow: inset 0 0 0 1px var(--muted-foreground);
      }
      .mark[data-ghost] {
        background-color: transparent;
        box-shadow: none;
        border: 1px dashed var(--muted-foreground);
      }
      td[data-tone] {
        font-weight: 700;
      }
      td[data-tone='primary'] .day {
        color: var(--primary-foreground);
      }
      td[data-tone='accent'] .day {
        color: var(--accent-foreground);
      }
      td[data-tone='secondary'] .day {
        color: var(--secondary-foreground);
      }
    </style>
  </template>
}
