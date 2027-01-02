// What a company's year looks like for the holidays it gives, and whether that
// meets the law. The card's page shows it and publishes it from here, so the two
// can't disagree.

import {
  isoDayOf,
  longDay,
  observedDays,
  type HolidayInput,
  type MoveRule,
  type ObservedDay,
  type Weekday,
  type WorkWeek,
  weekdayOf,
} from './observed-days';

export interface HolidayLike {
  id?: string;
  name?: string | null;
  cardTitle?: string | null;
  date?: Date | string | null;
  movedTo?: Date | string | null;
  standing?: string | null;
  tentative?: boolean | null;
}

export interface CalendarLike {
  year?: number | null;
  restDay?: string | null;
  offDays?: (string | null)[] | null;
  chosen?: ({ id?: string } | undefined)[] | null;
  ownDays?: { name?: string | null; date?: Date | string | null }[] | null;
  replacements?:
    | (
        | { holiday?: { id?: string } | null; date?: Date | string | null }
        | undefined
      )[]
    | null;
  region?: {
    restDay?: string | null;
    offDays?: (string | null)[] | null;
    law?: {
      minimumDays?: number | null;
      compulsoryDays?: number | null;
      offDayOwed?: boolean | null;
      moves?: string | null;
      compulsoryReplaceable?: boolean | null;
    } | null;
  } | null;
}

export interface CalendarPlan {
  week: WorkWeek;
  days: ObservedDay[];
  /** holidays the law names, always given */
  compulsory: HolidayLike[];
  /** holidays the company may pick */
  optional: HolidayLike[];
  /** given holidays the law lets the company replace with another day */
  replaceable: HolidayLike[];
  /** gazetted holidays given, not counting the company's own days */
  given: number;
  minimum: number;
  namedByLaw: number;
  /** what stops the calendar being published, each with how to fix it */
  problems: string[];
}

export const slugOf = (id: string | undefined) =>
  (id ?? '').split('/').pop() ?? '';

// A company that sets its own rest day sets its whole week, so "we work
// Saturdays" is a rest day with no other days off.
export function workWeekOf(calendar: CalendarLike): WorkWeek {
  let from = calendar.restDay ? calendar : calendar.region;
  return {
    restDay: (from?.restDay ?? 'sunday') as Weekday,
    offDays: (from?.offDays ?? []).filter(Boolean) as Weekday[],
  };
}

/**
 * `holidays` is every holiday gazetted for the calendar's region and year, and
 * `otherYears` what staff were told for the years that share its feed.
 */
export function planCalendar(
  calendar: CalendarLike,
  holidays: HolidayLike[],
  otherYears: { year?: number | null; days: ObservedDay[] }[] = [],
): CalendarPlan {
  let law = calendar.region?.law;
  let chosen = new Set((calendar.chosen ?? []).map((h) => h?.id));
  // One with no date gives nobody a day off, so it counts toward nothing.
  let dated = holidays.filter((h) => isoDayOf(h.date));
  let optional = dated.filter((h) => h.standing === 'choice');
  let compulsory = dated.filter((h) => h.standing !== 'choice');
  let given = [...compulsory, ...optional.filter((h) => chosen.has(h.id))];
  let picked = new Map(
    (calendar.replacements ?? []).map((r) => [
      r?.holiday?.id,
      isoDayOf(r?.date),
    ]),
  );
  let replaceable = given.filter(
    (h) => h.standing !== 'compulsory' || law?.compulsoryReplaceable,
  );
  let input = (h: HolidayLike): HolidayInput => ({
    key: slugOf(h.id),
    name: h.cardTitle || h.name || 'Holiday',
    date: isoDayOf(h.date),
    movedTo: isoDayOf(h.movedTo),
    compulsory: h.standing !== 'choice',
    tentative: h.tentative ?? false,
    replacedOn: replaceable.includes(h) ? picked.get(h.id) : undefined,
  });
  // Known by year and name, so a day that moves stays the same event in a
  // subscriber's calendar. Days that share a name are numbered in order.
  let used = new Set<string>();
  let ownDays = (calendar.ownDays ?? []).map((d) => {
    let name = d.name?.trim() || 'Company holiday';
    let date = isoDayOf(d.date);
    let base = `own-${date.slice(0, 4)}-${name.toLowerCase().replace(/\s+/g, '-')}`;
    let key = base;
    for (let n = 2; used.has(key); n++) {
      key = `${base}-${n}`;
    }
    used.add(key);
    return { key, name, date };
  });
  let week = workWeekOf(calendar);
  let minimum = law?.minimumDays ?? 0;
  let namedByLaw = law?.compulsoryDays ?? 0;
  let named = compulsory.filter((h) => h.standing === 'compulsory').length;
  // A specially appointed day is owed on top of the yearly minimum.
  let towardsMinimum = given.filter((h) => h.standing !== 'appointed').length;
  let problems: string[] = [];
  if (!given.length) {
    problems.push('Choose at least one holiday.');
  }
  if (named < namedByLaw) {
    problems.push(
      `The gazette data has ${named} of the ${namedByLaw} compulsory holidays for this place and year. Open a holiday to mark it compulsory.`,
    );
  } else if (towardsMinimum < minimum) {
    let missing = minimum - towardsMinimum;
    problems.push(
      `Choose ${missing} more ${missing === 1 ? 'holiday' : 'holidays'} to reach the ${minimum} the law asks for.`,
    );
  }
  for (let h of holidays) {
    if (!dated.includes(h) && (h.standing !== 'choice' || chosen.has(h.id))) {
      problems.push(
        `${h.cardTitle || h.name || 'A holiday'} has no date. Open it and add one.`,
      );
    }
  }
  // The page shows one year, so staff would be told of a day nobody saw here.
  // Its key could also match a day in the other year's calendar.
  for (let { name, date } of ownDays) {
    if (calendar.year && date && !date.startsWith(`${calendar.year}-`)) {
      problems.push(
        `${name} is on ${longDay(date)}, not in ${calendar.year}. Edit this calendar to correct its date, or move it to the ${date.slice(0, 4)} calendar.`,
      );
    }
  }
  let days = observedDays(given.map(input), week, {
    ownDays,
    offDayOwed: law?.offDayOwed ?? false,
    // With no law on file, only the days the gazette itself moves are moved.
    moves: (law?.moves ?? 'none') as MoveRule,
  });
  // A corrected date can move a holiday into another year. The feed can't carry
  // it twice, so the year it left lets go of it first.
  let keys = new Set(days.map((d) => d.key));
  for (let other of otherYears) {
    for (let { name } of other.days.filter((d) => keys.has(d.key))) {
      problems.push(
        `${name} is still in the published ${other.year} calendar, so people would get two dates for it. Publish that calendar again first, or replace the holiday here with a new Gazetted Holiday card.`,
      );
    }
  }
  for (let day of days.filter((d) => d.reason === 'replaced')) {
    let weekday = weekdayOf(day.observedOn);
    if (
      weekday === week.restDay ||
      week.offDays.includes(weekday) ||
      days.some((d) => d !== day && d.observedOn === day.observedOn)
    ) {
      problems.push(
        `Staff are already off on ${longDay(day.observedOn)}. Pick a working day to replace ${day.name}.`,
      );
    }
  }
  return {
    week,
    days,
    replaceable,
    compulsory,
    optional,
    given: towardsMinimum,
    minimum,
    namedByLaw,
    problems,
  };
}

interface CardSearch {
  isLoading?: boolean;
  instances?: unknown[];
  meta?: { page?: { total?: number }; incomplete?: boolean };
}

/**
 * True once a search has answered with every card it matches. A failed search
 * also stops loading and gives a total of 0, and says so only in `incomplete`.
 */
export function hasEveryCard(search: CardSearch | undefined): boolean {
  let { isLoading, instances, meta } = search ?? {};
  return (
    !isLoading &&
    !meta?.incomplete &&
    (instances ?? []).filter(Boolean).length >= (meta?.page?.total ?? 0)
  );
}

/**
 * One file per company and state, so a subscriber keeps it from year to year.
 * Two cards in different folders or workspaces can have the same file name, so
 * each is a folder or file named by its whole path, with `/` written as `~1`
 * and `~` as `~0`. A card in the calendar's own `realm` is named from there, so
 * a published site has the same path; any other starts with `//` and its host.
 */
export function feedPathOf(
  calendar: {
    company?: { id?: string } | null;
    region?: { id?: string } | null;
  },
  realm = '',
): string | undefined {
  let [company, region] = [calendar.company?.id, calendar.region?.id].map(
    (id) =>
      (realm && id?.startsWith(realm)
        ? id.slice(realm.length)
        : id?.replace(/^\w+:/, '')
      )
        ?.replace(/~/g, '~0')
        .replace(/\//g, '~1'),
  );
  return company && region ? `feeds/${company}/${region}.ics` : undefined;
}
