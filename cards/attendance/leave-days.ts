// Leave days and balances, computed live from the leave requests a person can
// read. A balance is allowed minus approved days, never stored.

export interface LeaveLike {
  userId?: string | null;
  ptoType?: string | null;
  startDate?: Date | string | null;
  endDate?: Date | string | null;
  state?: string | null;
}

export interface AllowancesLike {
  vacation?: number | null;
  sick?: number | null;
  personal?: number | null;
}

export interface LeaveBalance {
  type: string;
  label: string;
  allowed: number;
  used: number;
  remaining: number;
}

// Sick and personal days are declared: approved when filed, no approver.
export const DECLARED_TYPES = ['sick', 'personal'];

export const LEAVE_TYPES = [
  { value: 'vacation', label: 'Vacation' },
  { value: 'sick', label: 'Sick' },
  { value: 'personal', label: 'Personal' },
  { value: 'parental', label: 'Parental' },
  { value: 'unpaid', label: 'Unpaid' },
];

export const BALANCE_TYPES = ['vacation', 'sick', 'personal'];

// These run through weekends and holidays: every day in the range counts.
export const EVERY_DAY_TYPES = ['parental', 'unpaid'];

export interface DayOff {
  name: string;
  /** a published holiday, rather than a rest day or a weekly day off */
  holiday: boolean;
}

/** Why nobody works on a day, or undefined when it is a working day. */
export type DayOffLookup = (day: string) => DayOff | undefined;

export interface LeaveCount {
  /** the days that use up leave, as 'YYYY-MM-DD' */
  days: string[];
  /** the days inside the range that don't */
  skipped: DayOff[];
}

export const LEAVE_STATE_LABEL: Record<string, string> = {
  pending: 'Pending',
  approved: 'Approved',
  declined: 'Declined',
  withdrawn: 'Withdrawn',
};

// A date field arrives as a Date at local midnight or as "2026-11-23".
export function dayKeyOf(value: Date | string | null | undefined): string {
  if (!value) {
    return '';
  }
  if (typeof value === 'string') {
    return /^\d{4}-\d{2}-\d{2}/.test(value) ? value.slice(0, 10) : '';
  }
  if (Number.isNaN(value.getTime())) {
    return '';
  }
  let m = String(value.getMonth() + 1).padStart(2, '0');
  let d = String(value.getDate()).padStart(2, '0');
  return `${value.getFullYear()}-${m}-${d}`;
}

function dayNumber(key: string): number {
  let [y, m, d] = key.split('-').map(Number);
  return Date.UTC(y, m - 1, d) / 86400000;
}

function keyOfNumber(day: number): string {
  return new Date(day * 86400000).toISOString().slice(0, 10);
}

// ponytail: a range is walked day by day, so a mistyped year stops at ten years.
const LONGEST_WALK = 3660;

// Which days of a request use up leave. Without `dayOff` that is every day of
// the range, and so it is for the kinds in EVERY_DAY_TYPES.
export function countLeave(
  leave: LeaveLike,
  dayOff?: DayOffLookup,
): LeaveCount {
  let count: LeaveCount = { days: [], skipped: [] };
  let length = Math.min(calendarDays(leave), LONGEST_WALK);
  if (!length) {
    return count;
  }
  let first = dayNumber(dayKeyOf(leave.startDate));
  let everyDay = EVERY_DAY_TYPES.includes(leave.ptoType ?? '');
  for (let i = 0; i < length; i++) {
    let day = keyOfNumber(first + i);
    let off = everyDay ? undefined : dayOff?.(day);
    if (off) {
      count.skipped.push(off);
    } else {
      count.days.push(day);
    }
  }
  return count;
}

// The days a request uses up. With no `dayOff`, plain calendar days.
export function leaveDays(leave: LeaveLike, dayOff?: DayOffLookup): number {
  return dayOff ? countLeave(leave, dayOff).days.length : calendarDays(leave);
}

// '1 Mar to 5 Mar 2027', or '5 Mar 2027' for one day.
export function rangeLabel(leave: LeaveLike): string {
  let start = dayKeyOf(leave.startDate);
  let end = dayKeyOf(leave.endDate);
  if (!start) {
    return '';
  }
  let text = (day: string, year: boolean) =>
    new Intl.DateTimeFormat('en-GB', {
      day: 'numeric',
      month: 'short',
      year: year ? 'numeric' : undefined,
      timeZone: 'UTC',
    }).format(dayNumber(day) * 86400000);
  return !end || start === end
    ? text(start, true)
    : `${text(start, start.slice(0, 4) !== end.slice(0, 4))} to ${text(end, true)}`;
}

export function daysLabel(days: number): string {
  return days === 1 ? '1 day' : `${days} days`;
}

// 'Not counted: 2 rest days, Deepavali.', or '' when every day counts.
export function skippedLabel(skipped: DayOff[]): string {
  let rest = skipped.filter((d) => !d.holiday).length;
  let names = new Set(skipped.filter((d) => d.holiday).map((d) => d.name));
  let parts = [
    ...(rest ? [rest === 1 ? '1 rest day' : `${rest} rest days`] : []),
    ...names,
  ];
  return parts.length ? `Not counted: ${parts.join(', ')}.` : '';
}

// Inclusive calendar days; 0 when a date is missing or the range is inverted.
function calendarDays(leave: LeaveLike): number {
  let start = dayKeyOf(leave.startDate);
  let end = dayKeyOf(leave.endDate);
  if (!start || !end) {
    return 0;
  }
  return Math.max(0, dayNumber(end) - dayNumber(start) + 1);
}

export function coversDay(leave: LeaveLike, day: string): boolean {
  let start = dayKeyOf(leave.startDate);
  let end = dayKeyOf(leave.endDate);
  return Boolean(start && end && start <= day && day <= end);
}

// Leave counts toward a year by the day it starts. A year with no bounds
// counts everything.
export function leaveBalances(
  allowances: AllowancesLike | null | undefined,
  leave: LeaveLike[],
  yearStart?: Date | string | null,
  yearEnd?: Date | string | null,
  dayOff?: DayOffLookup,
): LeaveBalance[] {
  let from = dayKeyOf(yearStart);
  let to = dayKeyOf(yearEnd);
  return BALANCE_TYPES.map((type) => {
    // Distinct days, so overlapping requests for the same day count once.
    let days = new Set<string>();
    for (let l of leave) {
      let start = dayKeyOf(l.startDate);
      if (
        l.ptoType === type &&
        l.state === 'approved' &&
        (!from || start >= from) &&
        (!to || start <= to)
      ) {
        for (let day of countLeave(l, dayOff).days) {
          days.add(day);
        }
      }
    }
    let used = days.size;
    let allowed =
      (allowances?.[type as keyof AllowancesLike] as number | undefined) ?? 0;
    return {
      type,
      label: LEAVE_TYPES.find((t) => t.value === type)?.label ?? type,
      allowed,
      used,
      remaining: allowed - used,
    };
  });
}
