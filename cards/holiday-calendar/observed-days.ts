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
export type DayReason =
  | 'rest-day'
  | 'clash'
  | 'off-day'
  | 'moved'
  | 'replaced'
  | 'own';

/**
 * Where a law puts a holiday staff would have been off for anyway:
 * - `none`: nowhere, it is lost (Germany)
 * - `rest-day`: off the rest day, to the next working day (Malaysia, Singapore)
 * - `day-off`: off any day off, to the next working day (United Kingdom)
 * - `nearest`: off any day off, to the nearest working day (United States)
 */
export type MoveRule = 'none' | 'rest-day' | 'day-off' | 'nearest';

export interface HolidayInput {
  key: string;
  name: string;
  /** the gazetted day */
  date: string;
  compulsory?: boolean;
  /** the gazette says the date may still change */
  tentative?: boolean;
  /** the day the gazette itself gives in its place */
  movedTo?: string;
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
 * Moves each holiday as `moves` says. Under any rule but `none`, one on a day
 * another holiday already takes moves too, and when two share a day the
 * compulsory one keeps it. A day the gazette names in a holiday's place wins
 * over the rule.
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
  { ownDays = [], offDayOwed = false, moves = 'rest-day' }: ObserveOptions = {},
): ObservedDay[] {
  let valid = holidays.filter((h) => isIsoDay(h.date));
  let own = ownDays.filter((h) => isIsoDay(h.date));
  // Seven days off would leave no working day to move to.
  let closed = new Set<Weekday>([week.restDay, ...week.offDays]);
  let canMove = closed.size < WEEKDAYS.length;
  let pickedFor = (h: HolidayInput) =>
    isIsoDay(h.replacedOn) ? h.replacedOn : undefined;
  let movedFor = (h: HolidayInput) =>
    pickedFor(h) ?? (isIsoDay(h.movedTo) ? h.movedTo : undefined);
  let taken = new Set([...valid, ...own].map((h) => movedFor(h) ?? h.date));
  // A day the gazette gives in one holiday's place is taken before any other
  // holiday on it is looked at.
  let seen = new Set(
    valid
      .filter(
        (h) => !pickedFor(h) && isIsoDay(h.movedTo) && h.movedTo !== h.date,
      )
      .map((h) => h.movedTo!),
  );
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
      } else if (movedFor(h)) {
        reason = 'moved';
      } else if (
        moves === 'rest-day'
          ? weekday === week.restDay
          : moves !== 'none' && closed.has(weekday)
      ) {
        reason = 'rest-day';
      } else if (moves !== 'none' && seen.has(h.date)) {
        reason = 'clash';
      } else if (offDayOwed && week.offDays.includes(weekday)) {
        reason = 'off-day';
      }
      let observedOn = movedFor(h) ?? h.date;
      if (observedOn === h.date) {
        seen.add(h.date);
      }
      if (canMove && (reason === 'rest-day' || reason === 'clash')) {
        let isFree = (day: string) =>
          !taken.has(day) && !closed.has(weekdayOf(day));
        let goesBack = moves === 'nearest' && reason === 'rest-day';
        for (let n = 1; observedOn === h.date; n++) {
          if (isFree(addDays(h.date, n))) {
            observedOn = addDays(h.date, n);
          } else if (goesBack && isFree(addDays(h.date, -n))) {
            observedOn = addDays(h.date, -n);
          }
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
  moves?: MoveRule;
}

/** Why this day, in a sentence staff can read. */
export function explain(day: ObservedDay): string {
  switch (day.reason) {
    case 'rest-day':
      return `Replacement for ${longDay(day.gazettedOn)}, which is a day off.`;
    case 'clash':
      return `Replacement for ${longDay(day.gazettedOn)}, which is already a holiday.`;
    case 'moved':
      return `Replacement for ${longDay(day.gazettedOn)}, set by the government.`;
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
