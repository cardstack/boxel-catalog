// Which day a company actually takes off for each gazetted holiday.
//
// Days are 'YYYY-MM-DD' strings and the arithmetic is UTC, so no time zone can
// shift a holiday by a day.

export const WEEKDAYS = [
  'sunday',
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
] as const;

export type Weekday = (typeof WEEKDAYS)[number];

/** Why the day taken differs from the gazetted day, or what else is owed. */
export type DayReason = 'rest-day' | 'clash' | 'off-day' | 'replaced' | 'own';

export interface HolidayInput {
  key: string;
  name: string;
  /** the gazetted day */
  date: string;
  compulsory?: boolean;
  /** the gazette says the date may still change */
  tentative?: boolean;
  /** the day the company gives in its place, when it picked one itself */
  replacedOn?: string;
}

export interface ObservedDay {
  key: string;
  name: string;
  gazettedOn: string;
  observedOn: string;
  reason?: DayReason;
  tentative: boolean;
}

export interface WorkWeek {
  /** the one weekly rest day the law moves a holiday off */
  restDay: Weekday;
  /** other days the company doesn't work, such as Saturday */
  offDays: Weekday[];
}

const DAY = 86400000;

function toTime(iso: string): number {
  let [y, m, d] = iso.split('-').map(Number);
  return Date.UTC(y!, m! - 1, d!);
}

export function isIsoDay(value: string | null | undefined): value is string {
  if (!value || !/^\d{4}-\d{2}-\d{2}$/.test(value)) {
    return false;
  }
  return new Date(toTime(value)).toISOString().slice(0, 10) === value;
}

export function addDays(iso: string, days: number): string {
  return new Date(toTime(iso) + days * DAY).toISOString().slice(0, 10);
}

export function weekdayOf(iso: string): Weekday {
  return WEEKDAYS[new Date(toTime(iso)).getUTCDay()]!;
}

/** A DateField value (a Date at local midnight, or its saved string) as a day. */
export function isoDayOf(value: Date | string | null | undefined): string {
  if (!value) {
    return '';
  }
  if (typeof value === 'string') {
    let day = value.slice(0, 10);
    return isIsoDay(day) ? day : '';
  }
  if (Number.isNaN(value.getTime())) {
    return '';
  }
  let month = String(value.getMonth() + 1).padStart(2, '0');
  let day = String(value.getDate()).padStart(2, '0');
  return `${String(value.getFullYear()).padStart(4, '0')}-${month}-${day}`;
}

/** 'Sunday 7 February 2027' */
export function longDay(iso: string): string {
  return new Intl.DateTimeFormat('en-GB', {
    dateStyle: 'full',
    timeZone: 'UTC',
  }).format(toTime(iso));
}

/** The Date a DateField expects for a day. */
export function dateOfIso(iso: string): Date {
  let [y, m, d] = iso.split('-').map(Number);
  return new Date(y!, m! - 1, d!);
}

/**
 * A holiday on the rest day, or on a day another holiday already takes, moves
 * to the next working day that isn't a holiday. When two share a day the
 * compulsory one keeps it.
 *
 * `offDayOwed` is for laws that owe something for a holiday on a day the
 * company doesn't work but that isn't the rest day (Singapore: another day off
 * or a day's pay). The day itself doesn't move, since the employer decides.
 *
 * A replacement the company picked wins over all of these, and leaves the
 * gazetted day an ordinary one.
 */
export function observedDays(
  holidays: HolidayInput[],
  week: WorkWeek,
  { ownDays = [], offDayOwed = false }: ObserveOptions = {},
): ObservedDay[] {
  let valid = holidays.filter((h) => isIsoDay(h.date));
  let own = ownDays.filter((h) => isIsoDay(h.date));
  // Seven days off would leave no working day to move to.
  let closed = new Set<Weekday>([week.restDay, ...week.offDays]);
  let canMove = closed.size < WEEKDAYS.length;
  let pickedFor = (h: HolidayInput) =>
    isIsoDay(h.replacedOn) ? h.replacedOn : undefined;
  let taken = new Set([...valid, ...own].map((h) => pickedFor(h) ?? h.date));
  let seen = new Set<string>();
  let days: ObservedDay[] = [...valid]
    .sort(
      (a, b) =>
        a.date.localeCompare(b.date) ||
        Number(b.compulsory ?? false) - Number(a.compulsory ?? false) ||
        a.key.localeCompare(b.key),
    )
    .map((h) => {
      let weekday = weekdayOf(h.date);
      let reason: DayReason | undefined;
      let picked = pickedFor(h);
      if (picked) {
        reason = 'replaced';
      } else if (weekday === week.restDay) {
        reason = 'rest-day';
      } else if (seen.has(h.date)) {
        reason = 'clash';
      } else if (offDayOwed && week.offDays.includes(weekday)) {
        reason = 'off-day';
      }
      if (!picked) {
        seen.add(h.date);
      }
      let observedOn = picked ?? h.date;
      if (canMove && (reason === 'rest-day' || reason === 'clash')) {
        while (taken.has(observedOn) || closed.has(weekdayOf(observedOn))) {
          observedOn = addDays(observedOn, 1);
        }
        taken.add(observedOn);
      }
      return {
        key: h.key,
        name: h.name,
        gazettedOn: h.date,
        observedOn,
        reason,
        tentative: h.tentative ?? false,
      };
    });
  for (let h of own) {
    days.push({
      key: h.key,
      name: h.name,
      gazettedOn: h.date,
      observedOn: h.date,
      reason: 'own',
      tentative: false,
    });
  }
  return days.sort(
    (a, b) =>
      a.observedOn.localeCompare(b.observedOn) || a.key.localeCompare(b.key),
  );
}

export interface ObserveOptions {
  /** days the company gives on its own, such as a year-end shutdown */
  ownDays?: HolidayInput[];
  offDayOwed?: boolean;
}

/** Why this day, in a sentence staff can read. */
export function explain(day: ObservedDay): string {
  switch (day.reason) {
    case 'rest-day':
      return `Replacement for ${longDay(day.gazettedOn)}, which is a rest day.`;
    case 'clash':
      return `Replacement for ${longDay(day.gazettedOn)}, which is already a holiday.`;
    case 'replaced':
      return `Replacement for ${longDay(day.gazettedOn)}, picked by the company.`;
    case 'off-day':
      return "Falls on a day off. Another day off or a day's pay is owed.";
    case 'own':
      return 'Given by the company.';
    default:
      return 'Gazetted public holiday.';
  }
}

/** Whether the day off stands in for another day. */
export function isReplacement(day: ObservedDay): boolean {
  return day.gazettedOn !== day.observedOn;
}

/** Whether two lists of days would tell an employee the same thing. */
export function sameDays(a: ObservedDay[], b: ObservedDay[]): boolean {
  let print = (days: ObservedDay[]) =>
    days
      .map((d) =>
        [
          d.key,
          d.name,
          d.gazettedOn,
          d.observedOn,
          d.reason ?? '',
          d.tentative,
        ].join('|'),
      )
      .sort()
      .join('\n');
  return print(a) === print(b);
}
