// Public holidays for places whose gazette nobody has entered yet, worked out
// by the date-holidays data set (data CC BY-SA 4.0). It covers some 200
// countries and their states, and knows the substitute days each government
// gives. Its dates are calculated, so a person still checks them.

import { addDays, isIsoDay, type Weekday, WEEKDAYS } from './observed-days';

const DATA_SET = 'https://cdn.jsdelivr.net/npm/date-holidays@4.0.1/+esm';

/** One entry as the data set gives it. */
export interface RawHoliday {
  /** '2027-06-18 00:00:00', local time in the place */
  date: string;
  start: Date | string;
  end: Date | string;
  name: string;
  type: string;
  substitute?: boolean;
  rule?: string;
}

interface DataSet {
  getCountries(language?: string): Record<string, string> | undefined;
  getStates(
    country: string,
    language?: string,
  ): Record<string, string> | undefined;
  getLanguages(): string[];
  getHolidays(year: number, language?: string): RawHoliday[];
}

export interface WorldHolidays {
  new (country?: string, state?: string): DataSet;
}

export interface WorldHoliday {
  slug: string;
  name: string;
  date: string;
  /** the day the government gives in its place */
  movedTo?: string;
  /** set by the moon, so the government announces the day itself */
  tentative: boolean;
}

/**
 * Loaded when someone opens the state picker, picks a country with at most one
 * place saved here, or adds a place's holidays. Never just to show a calendar.
 */
export async function loadWorld(): Promise<WorldHolidays> {
  let module = await import(DATA_SET);
  return module.default;
}

export const worldSource = 'https://github.com/commenthol/date-holidays';

/** The ISO 3166 code of a country, or of a state in it. */
export const placeCode = (country: string, state?: string) =>
  state ? `${country}-${state}` : country;

export function statesIn(
  World: WorldHolidays,
  country: string,
): { code: string; name: string }[] {
  return Object.entries(new World().getStates(country, 'en') ?? {}).map(
    ([state, name]) => ({ code: placeCode(country, state), name }),
  );
}

const isLunar = (rule = '') =>
  /muharram|safar|rabi|jumada|rajab|shaban|ramadan|shawwal|dhu/i.test(rule);

const slugify = (text: string) =>
  text
    .normalize('NFKD')
    .toLowerCase()
    .replace(/[\u0300-\u036f'’ʿ]/g, '')
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '') || 'holiday';

/**
 * The holidays staff have off in `year`, one per day. A substitute day joins
 * the holiday it stands for, so 1 January 2028 given on 31 December 2027
 * belongs to 2027. `raw` therefore needs the years on either side too.
 *
 * Without `givesSubstitutes`, for a place whose law on file moves holidays
 * itself, the substitute days are dropped and each holiday belongs to the year
 * of its own date.
 */
export function readHolidays(
  raw: RawHoliday[],
  year: number,
  givesSubstitutes = true,
): WorldHoliday[] {
  let days = raw
    .filter((h) => h.type === 'public')
    .flatMap((h) => {
      let first = h.date.slice(0, 10);
      // One that starts at sunset is a holiday for the day that follows.
      if (Number(h.date.slice(11, 13)) >= 12) {
        first = addDays(first, 1);
      }
      let length = Math.max(
        1,
        Math.round((+new Date(h.end) - +new Date(h.start)) / 86400000),
      );
      let name = h.name.replace(/ \(substitute day\)$/, '');
      return Array.from({ length }, (_, i) => ({
        name: i ? `${name} (day ${i + 1})` : name,
        date: addDays(first, i),
        movedTo: undefined as string | undefined,
        substitute: h.substitute ?? false,
        tentative: isLunar(h.rule),
      }));
    })
    .filter((h) => isIsoDay(h.date));
  let holidays = days.filter((h) => !h.substitute);
  let far = (a: string, b: string) => Math.abs(Date.parse(a) - Date.parse(b));
  for (let substitute of days.filter((h) => h.substitute)) {
    let [original] = holidays
      .filter((h) => h.name === substitute.name && !h.movedTo)
      .sort(
        (a, b) => far(a.date, substitute.date) - far(b.date, substitute.date),
      );
    if (original && far(original.date, substitute.date) <= 7 * 86400000) {
      original.movedTo = substitute.date;
    } else if (givesSubstitutes) {
      holidays.push(substitute);
    }
  }
  let used = new Map<string, number>();
  return holidays
    .map((h) => (givesSubstitutes ? h : { ...h, movedTo: undefined }))
    .filter((h) => (h.movedTo ?? h.date).startsWith(`${year}-`))
    .sort((a, b) => a.date.localeCompare(b.date))
    .map(({ name, date, movedTo, tentative }) => {
      let slug = slugify(name);
      let count = (used.get(slug) ?? 0) + 1;
      used.set(slug, count);
      return {
        slug: count > 1 ? `${slug}-${count}` : slug,
        name,
        date,
        movedTo,
        tentative,
      };
    });
}

export function worldHolidays(
  World: WorldHolidays,
  code: string,
  year: number,
  givesSubstitutes = true,
): WorldHoliday[] {
  let [country, ...state] = code.split('-');
  let place = new World(country, state.join('-') || undefined);
  // 'en-us' says Labor Day where 'en' says Labour Day.
  let language = place.getLanguages().find((l) => l.startsWith('en-')) ?? 'en';
  return readHolidays(
    [year - 1, year, year + 1].flatMap((y) => place.getHolidays(y, language)),
    year,
    givesSubstitutes,
  );
}

function localeWeek(country: string): { firstDay: number; weekend: number[] } {
  try {
    let locale = new Intl.Locale(`und-${country}`) as any;
    let week = locale.getWeekInfo?.() ?? locale.weekInfo;
    if (week) {
      return week;
    }
  } catch {
    // Not a country code.
  }
  return { firstDay: 1, weekend: [6, 7] };
}

/** The day a country's calendars start on, 0 for Sunday. */
export const firstDayIn = (country = '') => localeWeek(country).firstDay % 7;

/** The usual week in a country, from the browser's own locale data. */
export function weekIn(country: string): {
  restDay: Weekday;
  offDays: Weekday[];
} {
  let days = localeWeek(country).weekend.map((day) => WEEKDAYS[day % 7]!);
  let restDay =
    days.find((d) => d === 'sunday') ??
    days.find((d) => d === 'friday') ??
    days[0]!;
  return { restDay, offDays: days.filter((d) => d !== restDay) };
}
