// A cron trigger in plain words, for people reading an automation.
//
// `describeCron` reads an expression alone: a short summary (`0 7 * * MON`
// is "Every Monday at 7:00 AM"), plus lists for the times, days or months
// a summary only counts ("6 times a day", then the six times). It reads every
// form the server accepts: lists, ranges, steps over `*` or over a range,
// month and day names, the `@hourly` … `@yearly` macros, and both day fields
// restricted, where a day matches if either field does. It returns undefined
// for the rare combination it can't put plainly, such as a step over `*` in
// one day field with the other restricted.
//
// `describeSchedule` makes the trigger's one sentence: the summary, the
// trigger's time zone when the schedule depends on it and it isn't the
// viewer's own, and how the trigger ends, with its last few runs listed when
// the server says only a few are left. Times read on the viewer's clock, 12-
// or 24-hour.
//
// Display only: whether an expression is valid, and when it fires, is the
// server's to decide.

export interface CronDescriptionGroup {
  // Leads into the list as part of a sentence: "at these times", "on these
  // days". Lower case, so a view can join several with "and".
  label: string;
  items: string[];
}

export interface CronDescription {
  summary: string;
  groups: CronDescriptionGroup[];
  // Whether the summary depends on the time zone: a time of day, a day or a
  // month. "Every 15 minutes" doesn't.
  zoned: boolean;
}

// How a view reads times: 12-hour ("8:05 PM") or 24-hour ("20:05").
export type ClockStyle = '12' | '24';

const MACROS: Record<string, string> = {
  '@yearly': '0 0 1 1 *',
  '@annually': '0 0 1 1 *',
  '@monthly': '0 0 1 * *',
  '@weekly': '0 0 * * 0',
  '@daily': '0 0 * * *',
  '@midnight': '0 0 * * *',
  '@hourly': '0 * * * *',
};

const MONTHS = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];
const DAYS = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];
const MONTH_NAMES = MONTHS.map((m) => m.slice(0, 3).toUpperCase());
const DAY_NAMES = DAYS.map((d) => d.slice(0, 3).toUpperCase());

// A list longer than this is counted in the summary and listed apart.
const INLINE_ITEMS = 3;

interface Field {
  // Every value the field names, sorted. Days of the week fold 7 into 0.
  values: number[];
  // The field names every value in its range.
  all: boolean;
  // The field starts with `*`, so it doesn't restrict the day (cron's rule
  // for the two day fields).
  starred: boolean;
}

function parseField(
  text: string,
  min: number,
  max: number,
  names?: string[],
): Field | undefined {
  let value = (token: string): number | undefined => {
    let index = names?.indexOf(token.toUpperCase()) ?? -1;
    let n =
      index >= 0
        ? index + (names === MONTH_NAMES ? 1 : 0)
        : /^\d+$/.test(token)
          ? Number(token)
          : NaN;
    return Number.isInteger(n) && n >= min && n <= max ? n : undefined;
  };
  let values = new Set<number>();
  for (let item of text.split(',')) {
    let [rangeText, stepText, extra] = item.split('/');
    if (extra !== undefined || rangeText === undefined) {
      return undefined;
    }
    let step = 1;
    if (stepText !== undefined) {
      step = /^\d+$/.test(stepText) ? Number(stepText) : 0;
      if (step < 1) {
        return undefined;
      }
    }
    let start: number | undefined;
    let end: number | undefined;
    if (rangeText === '*') {
      start = min;
      end = max;
    } else if (rangeText.includes('-')) {
      let bounds = rangeText.split('-');
      if (bounds.length !== 2) {
        return undefined;
      }
      start = value(bounds[0]);
      end = value(bounds[1]);
      // Sunday ends a range as 7: `FRI-SUN`.
      if (
        names === DAY_NAMES &&
        end === 0 &&
        start !== undefined &&
        start > 0
      ) {
        end = 7;
      }
    } else {
      start = value(rangeText);
      end = stepText === undefined ? start : max;
    }
    if (start === undefined || end === undefined || start > end) {
      return undefined;
    }
    for (let v = start; v <= end; v += step) {
      values.add(names === DAY_NAMES ? v % 7 : v);
    }
  }
  let sorted = [...values].sort((a, b) => a - b);
  let size = names === DAY_NAMES ? 7 : max - min + 1;
  return {
    values: sorted,
    all: sorted.length === size,
    starred: text.startsWith('*'),
  };
}

// "A", "A and B", "A, B and C".
export function listOf(items: string[]): string {
  return items.length < 2
    ? (items[0] ?? '')
    : `${items.slice(0, -1).join(', ')} and ${items[items.length - 1]}`;
}

function ordinal(n: number): string {
  let tens = n % 100;
  let suffix =
    tens >= 11 && tens <= 13
      ? 'th'
      : (({ 1: 'st', 2: 'nd', 3: 'rd' } as Record<number, string>)[n % 10] ??
        'th');
  return `${n}${suffix}`;
}

function upper(text: string): string {
  return text.charAt(0).toUpperCase() + text.slice(1);
}

// A time of day on the viewer's clock: "8:05 PM" or "20:05". On a 12-hour
// clock, midnight and noon read as words.
function clock(hour: number, minute: number, style: ClockStyle): string {
  let mm = String(minute).padStart(2, '0');
  if (style === '24') {
    return `${String(hour).padStart(2, '0')}:${mm}`;
  }
  if (minute === 0 && hour === 0) {
    return 'midnight';
  }
  if (minute === 0 && hour === 12) {
    return 'noon';
  }
  let h = hour % 12 === 0 ? 12 : hour % 12;
  return `${h}:${mm} ${hour < 12 ? 'AM' : 'PM'}`;
}

// Several times of day, sharing AM or PM where they can: "8:05, 8:15 and
// 8:25 PM", "9:00 AM and 5:00 PM".
export function clockList(
  times: { hour: number; minute: number }[],
  style: ClockStyle,
): string {
  let words = times.map((t) => clock(t.hour, t.minute, style));
  if (style === '12') {
    let half = (w: string) => / (AM|PM)$/.exec(w)?.[1];
    let halves = new Set(words.map(half));
    if (halves.size === 1 && !halves.has(undefined)) {
      words = words.map((w, i) =>
        i === words.length - 1 ? w : w.replace(/ (AM|PM)$/, ''),
      );
    }
  }
  return listOf(words);
}

function span(
  from: { hour: number; minute: number },
  to: { hour: number; minute: number },
  style: ClockStyle,
): string {
  return `from ${clockList([from, to], style).replace(' and ', ' to ')}`;
}

// The step of an evenly spaced list of three or more values, else undefined.
function stepOf(values: number[]): number | undefined {
  if (values.length < 3) {
    return undefined;
  }
  let step = values[1] - values[0];
  return values.every((v, i) => i === 0 || v - values[i - 1] === step)
    ? step
    : undefined;
}

// Evenly spaced values that carry on at the same spacing into the next
// cycle: minutes 5, 15 … 55 (the next is 5 past the next hour, 10 minutes
// on), or hours 0, 4 … 20.
function cycleStep(values: number[], size: number): number | undefined {
  if (values.length === 1) {
    return undefined;
  }
  let step = values.length === 2 ? values[1] - values[0] : stepOf(values);
  return step !== undefined &&
    values[0] + size - values[values.length - 1] === step
    ? step
    : undefined;
}

// Runs of consecutive values: [8, 9, 10, 14] is [[8, 10], [14, 14]].
function runsOf(values: number[]): [number, number][] {
  let runs: [number, number][] = [];
  for (let v of values) {
    let last = runs[runs.length - 1];
    if (last && v === last[1] + 1) {
      last[1] = v;
    } else {
      runs.push([v, v]);
    }
  }
  return runs;
}

function pastTheHour(minute: number): string {
  return minute === 0
    ? 'on the hour'
    : `${minute} minute${minute === 1 ? '' : 's'} past the hour`;
}

function times(n: number, unit: 'an hour' | 'a day'): string {
  return n === 2 ? `Twice ${unit}` : `${n} times ${unit}`;
}

// Within a day. A repeating phrase ("Every 10 minutes from 8:05 to 9:55 PM")
// stands first in the summary; a time ("at 7:30 AM") follows the days.
interface TimeOfDay {
  repeats: boolean;
  phrase: string;
  zoned: boolean;
  list?: CronDescriptionGroup;
}

function describeTime(
  minute: Field,
  hour: Field,
  style: ClockStyle,
): TimeOfDay {
  let minutes = minute.values;
  let hours = hour.values;
  let minuteStep = minute.all ? 1 : cycleStep(minutes, 60);
  if (minuteStep !== undefined) {
    // Evenly through each hour it fires in.
    let every =
      minuteStep === 1 ? 'Every minute' : `Every ${minuteStep} minutes`;
    let first = minutes[0];
    let last = minutes[minutes.length - 1];
    if (hour.all) {
      return {
        repeats: true,
        zoned: false,
        phrase: first === 0 ? every : `${every}, from ${pastTheHour(first)}`,
      };
    }
    let windows = runsOf(hours).map(([from, to]) =>
      span({ hour: from, minute: first }, { hour: to, minute: last }, style),
    );
    if (windows.length <= INLINE_ITEMS) {
      return {
        repeats: true,
        zoned: true,
        phrase: `${every} ${listOf(windows)}`,
      };
    }
    return {
      repeats: true,
      zoned: true,
      phrase: `${every}, in ${windows.length} stretches of the day`,
      list: {
        label: 'in these stretches',
        items: windows.map((w) => upper(w.replace(/^from /, ''))),
      },
    };
  }
  // Several minutes of each hour, by number: "0, 20 and 45".
  let minuteNumbers = listOf(minutes.map(String));
  let pastList =
    minutes.length > INLINE_ITEMS
      ? {
          label: 'at these points in each hour',
          items: minutes.map((m) => upper(pastTheHour(m))),
        }
      : undefined;
  let perHour =
    minutes.length === 1
      ? undefined
      : pastList
        ? times(minutes.length, 'an hour')
        : `${times(minutes.length, 'an hour')}, at ${minuteNumbers} minutes past the hour`;
  if (hour.all) {
    return {
      repeats: true,
      zoned: false,
      phrase:
        perHour ??
        (minutes[0] === 0
          ? 'Every hour'
          : `Every hour, ${pastTheHour(minutes[0])}`),
      list: pastList,
    };
  }
  let hourStep = cycleStep(hours, 24) ?? stepOf(hours);
  if (hourStep !== undefined && minutes.length === 1) {
    let unit = hourStep === 1 ? 'Every hour' : `Every ${hourStep} hours`;
    // Hours spaced through the whole day from midnight, on the hour, read as
    // a plain interval: "Every 4 hours".
    if (
      hours[0] === 0 &&
      minutes[0] === 0 &&
      cycleStep(hours, 24) === hourStep
    ) {
      return { repeats: true, zoned: true, phrase: unit };
    }
    let from = { hour: hours[0], minute: minutes[0] };
    let to = { hour: hours[hours.length - 1], minute: minutes[0] };
    return {
      repeats: true,
      zoned: true,
      phrase: `${unit} ${span(from, to, style)}`,
    };
  }
  if (hourStep === 1 && perHour) {
    // "Twice an hour from 9:00 AM to 5:45 PM, at 0 and 45 minutes past the
    // hour".
    let [count, ...rest] = perHour.split(', ');
    let from = { hour: hours[0], minute: minutes[0] };
    let to = {
      hour: hours[hours.length - 1],
      minute: minutes[minutes.length - 1],
    };
    return {
      repeats: true,
      zoned: true,
      phrase: [`${count} ${span(from, to, style)}`, ...rest].join(', '),
      list: pastList,
    };
  }
  let all: { hour: number; minute: number }[] = [];
  for (let h of hours) {
    for (let m of minutes) {
      all.push({ hour: h, minute: m });
    }
  }
  if (all.length <= INLINE_ITEMS) {
    return {
      repeats: false,
      zoned: true,
      phrase: `at ${clockList(all, style)}`,
    };
  }
  return {
    repeats: false,
    zoned: true,
    phrase: times(all.length, 'a day').toLowerCase(),
    list: {
      label: 'at these times',
      items: all.map((t) => clock(t.hour, t.minute, style)),
    },
  };
}

// Which days. `phrase` leads a summary ("Every Monday"), `qualifier` trails
// a repeating one ("on Mondays").
interface Days {
  everyDay: boolean;
  phrase: string;
  qualifier: string;
  list?: CronDescriptionGroup;
}

function weekRun(values: number[]): number[] | undefined {
  for (let i = 0; i < values.length; i++) {
    let rotated = [...values.slice(i), ...values.slice(0, i)];
    if (
      rotated.length > 2 &&
      rotated.every((v, j) => j === 0 || v === (rotated[j - 1] + 1) % 7)
    ) {
      return rotated;
    }
  }
  return undefined;
}

function daysOfWeek(dow: Field): Days {
  let values = dow.values;
  let key = values.join(',');
  if (dow.all) {
    return { everyDay: true, phrase: 'Every day', qualifier: '' };
  }
  if (key === '1,2,3,4,5') {
    return { everyDay: false, phrase: 'Weekdays', qualifier: 'on weekdays' };
  }
  if (key === '0,6') {
    return { everyDay: false, phrase: 'Weekends', qualifier: 'on weekends' };
  }
  let run = weekRun(values);
  if (run) {
    let range = `${DAYS[run[0]]} through ${DAYS[run[run.length - 1]]}`;
    return { everyDay: false, phrase: range, qualifier: range };
  }
  if (values.length <= INLINE_ITEMS) {
    let names = listOf(values.map((d) => DAYS[d]));
    return {
      everyDay: false,
      phrase: `Every ${names}`,
      qualifier: `on ${listOf(values.map((d) => `${DAYS[d]}s`))}`,
    };
  }
  let count = `${values.length} days a week`;
  return {
    everyDay: false,
    phrase: count,
    qualifier: count,
    list: { label: 'on these days', items: values.map((d) => DAYS[d]) },
  };
}

// The days of the month as a phrase that follows "the": "13th", "1st and
// 15th", "1st through 7th", "1st, 3rd, 5th … 31st".
function daysOfMonthWords(dom: Field): { words: string; list?: string[] } {
  let values = dom.values;
  let step = stepOf(values);
  if (step === 1) {
    return {
      words: `${ordinal(values[0])} through ${ordinal(values[values.length - 1])}`,
    };
  }
  if (values.length <= INLINE_ITEMS) {
    return { words: listOf(values.map(ordinal)) };
  }
  return { words: '', list: values.map(ordinal) };
}

function daysOfMonth(dom: Field): Days {
  let values = dom.values;
  let step = stepOf(values);
  if (step !== undefined && step > 1 && values.length > INLINE_ITEMS) {
    // `*/2` is the odd days; any other step counts from its first day. A
    // step that stops short of the month's end, as `1-15/2` does, says
    // where it stops.
    let first = values[0];
    let last = values[values.length - 1];
    let every = step === 2 ? 'every other day' : `every ${ordinal(step)} day`;
    let phrase =
      last + step <= 31
        ? `${every} of the month from the ${ordinal(first)} through the ${ordinal(last)}`
        : step === 2 && first <= 2
          ? `${first === 1 ? 'odd' : 'even'} days of the month`
          : `${every} of the month from the ${ordinal(first)}`;
    return {
      everyDay: false,
      phrase: `On ${phrase}`,
      qualifier: `on ${phrase}`,
    };
  }
  let { words, list } = daysOfMonthWords(dom);
  if (list) {
    let count = `${list.length} days a month`;
    return {
      everyDay: false,
      phrase: count,
      qualifier: count,
      list: { label: 'on these days of the month', items: list },
    };
  }
  let phrase = `the ${words} of every month`;
  return { everyDay: false, phrase: `On ${phrase}`, qualifier: `on ${phrase}` };
}

function describeDays(dom: Field, dow: Field): Days | undefined {
  // With neither field starred a day matches if either does, so a field
  // that names every value, such as `0-6` or `1-31`, makes it every day.
  if (!dom.starred && !dow.starred && (dom.all || dow.all)) {
    return { everyDay: true, phrase: 'Every day', qualifier: '' };
  }
  let domLimits = !dom.all;
  let dowLimits = !dow.all;
  if (!domLimits && !dowLimits) {
    return { everyDay: true, phrase: 'Every day', qualifier: '' };
  }
  if (!domLimits) {
    return daysOfWeek(dow);
  }
  if (!dowLimits) {
    return daysOfMonth(dom);
  }
  if (dom.starred || dow.starred) {
    // A step over `*` in one day field with the other restricted: a day
    // must match both, which reads too awkwardly to say.
    return undefined;
  }
  // Both restricted: a day matches if either does.
  let week = daysOfWeek(dow);
  let month = daysOfMonthWords(dom);
  if (week.list || month.list) {
    let items = [
      ...(month.list ?? [month.words]).map((d) => `The ${d} of every month`),
      ...(week.list?.items ?? [week.phrase]),
    ];
    return {
      everyDay: false,
      phrase: 'On any of these days',
      qualifier: 'on any of these days',
      list: { label: 'on any of these days', items },
    };
  }
  let phrase = `${week.phrase}, and the ${month.words} of every month`;
  return {
    everyDay: false,
    phrase,
    qualifier: `${week.qualifier}, and on the ${month.words} of every month`,
  };
}

function describeMonths(month: Field): string | undefined {
  if (month.all) {
    return undefined;
  }
  let values = month.values;
  return stepOf(values) === 1
    ? `from ${MONTHS[values[0] - 1]} through ${MONTHS[values[values.length - 1] - 1]}`
    : `in ${listOf(values.map((m) => MONTHS[m - 1]))}`;
}

// The viewer's clock, as this runtime formats times for them. Read once,
// since reading builds a formatter.
let VIEWER_CLOCK: ClockStyle | undefined;
export function viewerClock(): ClockStyle {
  if (!VIEWER_CLOCK) {
    let cycle = new Intl.DateTimeFormat(undefined, {
      hour: 'numeric',
    }).resolvedOptions().hourCycle;
    VIEWER_CLOCK = cycle === 'h23' || cycle === 'h24' ? '24' : '12';
  }
  return VIEWER_CLOCK;
}

export function describeCron(
  expression: string | null | undefined,
  style: ClockStyle = '12',
): CronDescription | undefined {
  if (typeof expression !== 'string') {
    return undefined;
  }
  let source = expression.trim();
  let expanded = MACROS[source.toLowerCase()] ?? source;
  let fields = expanded.split(/\s+/);
  if (fields.length !== 5) {
    return undefined;
  }
  let minute = parseField(fields[0], 0, 59);
  let hour = parseField(fields[1], 0, 23);
  let dom = parseField(fields[2], 1, 31);
  let month = parseField(fields[3], 1, 12, MONTH_NAMES);
  let dow = parseField(fields[4], 0, 7, DAY_NAMES);
  if (!minute || !hour || !dom || !month || !dow) {
    return undefined;
  }
  let time = describeTime(minute, hour, style);
  let days = describeDays(dom, dow);
  if (!days) {
    return undefined;
  }
  let months = describeMonths(month);
  let zoned = time.zoned || !days.everyDay || months !== undefined;
  // One day in one month reads as a date: "On January 1st at midnight".
  if (
    month.values.length === 1 &&
    dom.values.length === 1 &&
    dow.all &&
    dow.starred &&
    !time.repeats &&
    !time.list
  ) {
    return {
      summary: `On ${MONTHS[month.values[0] - 1]} ${ordinal(dom.values[0])} ${time.phrase}`,
      groups: [],
      zoned,
    };
  }
  let summary: string;
  if (time.repeats) {
    summary = days.everyDay ? time.phrase : `${time.phrase}, ${days.qualifier}`;
  } else if (time.list) {
    summary = days.everyDay
      ? upper(time.phrase)
      : `${upper(time.phrase)}, ${days.qualifier}`;
  } else {
    // Two day fields joined with ", and" take a comma before the time too.
    summary = days.phrase.includes(', and ')
      ? `${days.phrase}, ${time.phrase}`
      : `${days.phrase} ${time.phrase}`;
  }
  if (months) {
    // Days of the month in only some months: "the 1st of the month".
    summary = `${summary.replace(/ of every month/g, ' of the month')}, ${months}`;
  }
  let groups = [time.list, days.list].filter((g): g is CronDescriptionGroup =>
    Boolean(g),
  );
  return { summary, groups, zoned };
}

// "America/Denver" as "Denver time"; a zone without a city, such as "UTC",
// by its name.
export function zoneWords(timeZone: string): string {
  let city = timeZone.split('/').pop()!.replace(/_/g, ' ');
  return timeZone.includes('/') && !timeZone.startsWith('Etc/')
    ? `${city} time`
    : `${timeZone} time`;
}

// A moment as the wall clock in a zone reads it.
export interface WallTime {
  year: number;
  month: number;
  day: number;
  hour: number;
  minute: number;
}

// One wall-clock formatter for each zone, since each formatter holds native
// memory the engine never frees.
const WALL_FORMATS = new Map<string, Intl.DateTimeFormat>();
function wallFormat(timeZone: string): Intl.DateTimeFormat {
  let format = WALL_FORMATS.get(timeZone);
  if (!format) {
    format = new Intl.DateTimeFormat('en-US', {
      timeZone,
      hourCycle: 'h23',
      year: 'numeric',
      month: 'numeric',
      day: 'numeric',
      hour: 'numeric',
      minute: 'numeric',
    });
    WALL_FORMATS.set(timeZone, format);
  }
  return format;
}

export function wallTime(iso: string, timeZone: string): WallTime | undefined {
  let ms = Date.parse(iso);
  if (Number.isNaN(ms)) {
    return undefined;
  }
  let parts: Record<string, number> = {};
  try {
    for (let part of wallFormat(timeZone).formatToParts(new Date(ms))) {
      if (part.type !== 'literal') {
        parts[part.type] = Number(part.value);
      }
    }
  } catch {
    return undefined;
  }
  return {
    year: parts.year,
    month: parts.month,
    day: parts.day,
    hour: parts.hour % 24,
    minute: parts.minute,
  };
}

function compareWall(a: WallTime, b: WallTime): number {
  return (
    a.year - b.year ||
    a.month - b.month ||
    a.day - b.day ||
    a.hour - b.hour ||
    a.minute - b.minute
  );
}

// The wall times an expression names from `start` on, at most `limit` of
// them and none after `last`. Wall-clock arithmetic: a daylight-saving change
// can move a run the server makes, so the first of these is the server's next
// run and the rest are what the clock on the wall reads.
export function upcomingWallTimes(
  expression: string,
  start: WallTime,
  limit: number,
  last?: WallTime,
): WallTime[] {
  let source = expression.trim();
  let fields = (MACROS[source.toLowerCase()] ?? source).split(/\s+/);
  if (fields.length !== 5) {
    return [];
  }
  let minute = parseField(fields[0], 0, 59);
  let hour = parseField(fields[1], 0, 23);
  let dom = parseField(fields[2], 1, 31);
  let month = parseField(fields[3], 1, 12, MONTH_NAMES);
  let dow = parseField(fields[4], 0, 7, DAY_NAMES);
  if (!minute || !hour || !dom || !month || !dow) {
    return [];
  }
  let either = !dom.starred && !dow.starred;
  let found: WallTime[] = [];
  let date = new Date(Date.UTC(start.year, start.month - 1, start.day));
  // Four years of days finds the next runs of any schedule that fires at
  // least once in four years, February 29th included; one that fires less
  // often lists none.
  for (let i = 0; i < 366 * 4 && found.length < limit; i++) {
    let y = date.getUTCFullYear();
    let m = date.getUTCMonth() + 1;
    let d = date.getUTCDate();
    let domHit = dom.values.includes(d);
    let dowHit = dow.values.includes(date.getUTCDay());
    let dayHit = either ? domHit || dowHit : domHit && dowHit;
    if (month.values.includes(m) && dayHit) {
      for (let h of hour.values) {
        for (let min of minute.values) {
          let t = { year: y, month: m, day: d, hour: h, minute: min };
          if (compareWall(t, start) < 0) {
            continue;
          }
          if ((last && compareWall(t, last) > 0) || found.length >= limit) {
            return found;
          }
          found.push(t);
        }
      }
    }
    date.setUTCDate(date.getUTCDate() + 1);
  }
  return found;
}

export interface ScheduleOptions {
  // The trigger's zone, an IANA name.
  timeZone?: string | null;
  // The viewer's zone. The sentence names the trigger's zone only when it
  // differs.
  viewerTimeZone?: string;
  clock?: ClockStyle;
  // The runs the trigger makes before it stops.
  count?: number | null;
  // The last day it runs, `yyyy-mm-dd`, and the time it stops on that day,
  // `HH:MM`; without a time it runs to the end of that day.
  untilDate?: string | null;
  untilTime?: string | null;
  // What the server says of the trigger, once the automation is on: the runs
  // left (when it ends) and the next run, an ISO instant.
  runsLeft?: number;
  nextRun?: string;
  // "Today" for listing the last runs, an ISO instant; defaults to the
  // present.
  now?: string;
}

// The last runs are listed when this many or fewer are left.
export const LIST_RUNS_LEFT = 5;

function monthDay(t: WallTime, withYear = false): string {
  let day = `${MONTHS[t.month - 1].slice(0, 3)} ${t.day}`;
  return withYear ? `${day}, ${t.year}` : day;
}

// The last runs as words: "8:45 and 8:55 PM", with the day named when it
// isn't today in the trigger's zone: "7:30 AM on Dec 2 and Dec 3". A day
// names its year when a run is a year or more away, as `@yearly` runs are.
function runsWords(
  runs: WallTime[],
  today: WallTime | undefined,
  style: ClockStyle,
): string {
  let yearOut = today && { ...today, year: today.year + 1 };
  let withYear = yearOut
    ? runs.some((r) => compareWall(r, yearOut) >= 0)
    : runs.some((r) => r.year !== runs[0].year);
  let dayOf = (t: WallTime) => monthDay(t, withYear);
  let sameDay = (a: WallTime, b: WallTime) =>
    a.year === b.year && a.month === b.month && a.day === b.day;
  let days: WallTime[][] = [];
  for (let run of runs) {
    let group = days[days.length - 1];
    if (group && sameDay(group[0], run)) {
      group.push(run);
    } else {
      days.push([run]);
    }
  }
  let at = (group: WallTime[]) => clockList(group, style);
  // Days that run at the same times read once: "9:00 AM and 5:00 PM on
  // Dec 2 and Dec 3".
  if (days.length > 1 && days.every((group) => at(group) === at(days[0]))) {
    return `${at(days[0])} on ${listOf(days.map((group) => dayOf(group[0])))}`;
  }
  let words = days.map((group) =>
    today && sameDay(group[0], today)
      ? at(group)
      : `${at(group)} on ${dayOf(group[0])}`,
  );
  // A day with more than one run would blur into the next with "and":
  // "8:45 and 8:55 PM, then 7:30 AM on Dec 3".
  return days.some((group) => group.length > 1)
    ? words.join(', then ')
    : listOf(words);
}

// The trigger's zone sets the clock a viewer in another zone reads the
// minutes by when the two are apart by a part of an hour, as Kolkata and
// New York are.
function offsetsSplitAnHour(zone: string, viewerZone: string, now: string) {
  let a = wallTime(now, zone);
  let b = wallTime(now, viewerZone);
  return Boolean(a && b && a.minute !== b.minute);
}

function untilWords(
  untilDate: string,
  untilTime: string | null | undefined,
  style: ClockStyle,
): string {
  let [y, m, d] = untilDate.split('-').map(Number);
  let day = `${MONTHS[m - 1].slice(0, 3)} ${d}, ${y}`;
  let time = /^(\d{1,2}):(\d{2})$/.exec(untilTime?.trim() ?? '');
  return time
    ? `until ${clock(Number(time[1]), Number(time[2]), style)} on ${day}`
    : `until the end of ${day}`;
}

export interface ScheduleDescription {
  sentence: string;
  groups: CronDescriptionGroup[];
}

// A cron trigger's one sentence: when it fires, in which zone, and how it
// ends. An expression `describeCron` can't put plainly reads "On the
// schedule written as cron below", for a view that shows the expression
// under the sentence.
export function describeSchedule(
  expression: string | null | undefined,
  options: ScheduleOptions = {},
): ScheduleDescription {
  let style = options.clock ?? viewerClock();
  let reading = describeCron(expression, style);
  let parts = [reading?.summary ?? 'On the schedule written as cron below'];
  let zone = options.timeZone;
  let viewerZone =
    options.viewerTimeZone ?? Intl.DateTimeFormat().resolvedOptions().timeZone;
  let now = options.now ?? new Date().toISOString();
  let count =
    typeof options.count === 'number' && options.count > 0
      ? options.count
      : undefined;
  let until = /^\d{4}-\d{2}-\d{2}$/.test(options.untilDate ?? '')
    ? untilWords(options.untilDate!, options.untilTime, style)
    : undefined;
  let runsInAll = count
    ? `${count} run${count === 1 ? '' : 's'} in all`
    : undefined;
  let bound =
    runsInAll && until
      ? `${runsInAll} or ${until}, whichever comes first`
      : (runsInAll ?? until);
  // The last few runs, from the server's next run on.
  let left = options.runsLeft;
  let listed: WallTime[] = [];
  if (
    bound &&
    zone &&
    expression &&
    options.nextRun &&
    typeof left === 'number' &&
    left > 0 &&
    left <= LIST_RUNS_LEFT
  ) {
    let start = wallTime(options.nextRun, zone);
    let last = options.untilDate
      ? (() => {
          let [y, m, d] = options.untilDate!.split('-').map(Number);
          let t = /^(\d{1,2}):(\d{2})$/.exec(options.untilTime?.trim() ?? '');
          return {
            year: y,
            month: m,
            day: d,
            hour: t ? Number(t[1]) : 23,
            minute: t ? Number(t[2]) : 59,
          };
        })()
      : undefined;
    listed = start ? upcomingWallTimes(expression, start, left, last) : [];
  }
  // An end date and listed runs are wall times in the trigger's zone, even
  // when the schedule alone reads the same in every zone.
  if (
    zone &&
    zone !== viewerZone &&
    ((reading?.zoned ?? true) ||
      until !== undefined ||
      listed.length > 0 ||
      offsetsSplitAnHour(zone, viewerZone, now))
  ) {
    parts.push(zoneWords(zone));
  }
  if (bound && listed.length) {
    let today = wallTime(now, zone!);
    let words = runsWords(listed, today, style);
    if (count && listed.length === count) {
      bound = `${bound}: ${words}`;
    } else {
      bound = `${bound}, the last ${listed.length === 1 ? 'one' : listed.length} at ${words}`;
    }
  }
  if (bound) {
    parts.push(bound);
  }
  return { sentence: parts.join(', '), groups: reading?.groups ?? [] };
}
