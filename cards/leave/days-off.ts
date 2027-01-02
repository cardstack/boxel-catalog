// Which days nobody works, read from the company calendars the Leave app links
// to. A holiday counts from the day the calendar is published, on the day staff
// were told, so moving and publishing it again moves every balance with it.

import {
  countLeave,
  type DayOff,
  type DayOffLookup,
  type LeaveLike,
} from '../attendance/leave-days';
import {
  workWeekOf,
  type CalendarLike,
} from '../holiday-calendar/calendar-plan';
import {
  isoDayOf,
  weekdayOf,
  type WorkWeek,
} from '../holiday-calendar/observed-days';

export interface LeaveCalendarLike extends CalendarLike {
  year?: number | null;
  status?: string | null;
  publishedDays?:
    | { name?: string | null; observedOn?: Date | string | null }[]
    | null;
}

export type LeaveCalendars =
  | (LeaveCalendarLike | null | undefined)[]
  | null
  | undefined;

/**
 * False while the Leave app, a calendar it links to, or the region a work week
 * comes from is loading, missing or can't be read. A count made then would
 * charge for weekends.
 */
export function calendarsReady(calendars: LeaveCalendars): boolean {
  return Boolean(calendars?.every((c) => c && (c.restDay || c.region)));
}

/**
 * The work week of one calendar year. A year with no calendar yet keeps the week
 * of the last one linked. Undefined with no calendars linked.
 */
export function workWeekIn(
  calendars: LeaveCalendars,
  year: number,
): WorkWeek | undefined {
  let list = (calendars ?? []).filter(Boolean) as LeaveCalendarLike[];
  let calendar =
    list.filter((c) => c.year === year).pop() ?? list[list.length - 1];
  return calendar && workWeekOf(calendar);
}

/** Undefined with no calendars linked: every day then counts as leave. */
export function daysOffIn(calendars: LeaveCalendars): DayOffLookup | undefined {
  let list = (calendars ?? []).filter(Boolean) as LeaveCalendarLike[];
  if (!list.length) {
    return undefined;
  }
  let holidays = new Map<string, DayOff>();
  for (let calendar of list) {
    if (calendar.status !== 'published') {
      continue;
    }
    for (let day of calendar.publishedDays ?? []) {
      let on = isoDayOf(day.observedOn);
      if (on) {
        holidays.set(on, { name: day.name || 'Holiday', holiday: true });
      }
    }
  }
  return (day) => {
    let holiday = holidays.get(day);
    if (holiday) {
      return holiday;
    }
    let week = workWeekIn(list, Number(day.slice(0, 4)))!;
    let weekday = weekdayOf(day);
    return weekday === week.restDay || week.offDays.includes(weekday)
      ? { name: weekday, holiday: false }
      : undefined;
  };
}

/**
 * The days a request uses up, or undefined while that can't be known: no leave
 * year covers it, or the year's calendars aren't here yet. Counting anyway would
 * charge for weekends and holidays.
 */
export function daysUsed(
  leave: LeaveLike,
  year: { calendars?: LeaveCalendars } | undefined,
): number | undefined {
  return year && calendarsReady(year.calendars)
    ? countLeave(leave, daysOffIn(year.calendars)).days.length
    : undefined;
}

export interface Results {
  entries: { id: string }[];
  isLoading: boolean;
  meta?: { page?: { total?: number }; incomplete?: boolean };
  errors?: unknown[];
}

/**
 * True once a search has answered with everything it matches. A failed search
 * also stops loading and gives a total of 0.
 */
export function hasEveryResult({
  entries,
  isLoading,
  meta,
  errors,
}: Results): boolean {
  return (
    !isLoading &&
    !errors?.length &&
    !meta?.incomplete &&
    entries.length >= (meta?.page?.total ?? 0)
  );
}

/** True once a complete search has every card it names loaded. */
export function hasEveryCard(
  results: Results,
  collection: { cards: unknown[] } | undefined,
): boolean {
  return (
    hasEveryResult(results) &&
    (collection?.cards.length ?? 0) >= results.entries.length
  );
}

interface YearLike {
  yearStart?: Date | string | null;
  yearEnd?: Date | string | null;
}

/**
 * True when leave fetched from `since` on holds everything taken in this leave
 * year. A year with no first day reaches back for ever.
 */
export function isWithin(year: YearLike, since: string): boolean {
  let from = isoDayOf(year.yearStart);
  return Boolean(from) && from >= since;
}

/** The leave year a day falls in. One with no first or last day is open-ended. */
export function yearFor<T extends YearLike>(
  years: T[],
  day: string,
): T | undefined {
  return years.find((y) => {
    let from = isoDayOf(y.yearStart);
    let to = isoDayOf(y.yearEnd);
    return (!from || day >= from) && (!to || day <= to);
  });
}
