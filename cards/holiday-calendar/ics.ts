// Writes the company's holidays as an iCalendar (RFC 5545) file: the format
// Google Calendar, Apple Calendar and Outlook import, or subscribe to by URL.

import { addDays, explain, type ObservedDay } from './observed-days';

export interface CalendarFile {
  /** the name a calendar app shows */
  name: string;
  /** the file's own address, which makes each event's id unique to this feed */
  source: string;
  /** when the days were published; a later one replaces an earlier one */
  publishedAt: Date;
  days: ObservedDay[];
}

// Backslash, semicolon, comma and line breaks are syntax in a text value.
function escapeText(value: string): string {
  return value
    .replace(/\\/g, '\\\\')
    .replace(/;/g, '\\;')
    .replace(/,/g, '\\,')
    .replace(/\r\n|\r|\n/g, '\\n');
}

// A line holds at most 75 bytes; a longer one continues on the next line after
// a space. Counts bytes, and never splits a character.
function fold(line: string): string {
  let encoder = new TextEncoder();
  let out: string[] = [];
  let current = '';
  let size = 0;
  for (let char of line) {
    let bytes = encoder.encode(char).length;
    if (size + bytes > 75) {
      out.push(current);
      current = ' ';
      size = 1;
    }
    current += char;
    size += bytes;
  }
  out.push(current);
  return out.join('\r\n');
}

const compact = (iso: string) => iso.replace(/-/g, '');

const stamp = (at: Date) =>
  at
    .toISOString()
    .replace(/[-:]/g, '')
    .replace(/\.\d{3}/, '');

/** What the realm says about where it can be read. */
export interface RealmAddresses {
  visibility?: string | null;
  /** for a workspace, each published site's address and when, in epoch ms */
  lastPublishedAt?: unknown;
}

/** One year's calendar. The ones for a company and place share a feed file. */
export interface FeedYear {
  publishedAt?: Date | null;
  feedWrittenAt?: Date | null;
}

const latest = (times: (Date | null | undefined)[]) =>
  Math.max(0, ...times.map((time) => (time ? +time : 0)));

/**
 * Where a calendar app, which can't sign in, can read the feed:
 * - `live`: in the realm itself, so it follows every later change
 * - `site`: in a published site, a copy that changes when it's published again
 * - `old-site`: only in a site older than the file, so it has old days or none
 * - `old-file`: the days were published, but writing the file then failed
 * - `private`: nowhere, since the workspace is private and has no site
 * - `none`: nowhere, since no file was written here
 */
export type FeedState =
  | 'live'
  | 'site'
  | 'old-site'
  | 'old-file'
  | 'private'
  | 'none';

export function feedAt({
  path,
  realm,
  info,
  years,
}: {
  path?: string;
  realm?: string;
  info?: RealmAddresses;
  /** every year the file carries, since publishing any of them rewrites it */
  years: FeedYear[];
}): { state: FeedState; url?: string } {
  let publishedAt = latest(years.map((y) => y.publishedAt));
  let writtenAt = latest(years.map((y) => y.feedWrittenAt));
  if (!path || !realm || !writtenAt) {
    return { state: 'none' };
  }
  if (writtenAt < publishedAt) {
    return { state: 'old-file' };
  }
  if (info?.visibility === 'public') {
    return { state: 'live', url: new URL(path, realm).href };
  }
  let sites = info?.lastPublishedAt;
  // A published site is itself a realm, and lists no further addresses.
  let [newest] =
    sites && typeof sites === 'object'
      ? Object.entries(sites).sort(([, a], [, b]) => Number(b) - Number(a))
      : [];
  if (!newest) {
    return { state: 'private' };
  }
  let [site, at] = newest;
  return Number(at) >= writtenAt
    ? { state: 'site', url: new URL(path, site).href }
    : { state: 'old-site' };
}

export function toIcs({ name, source, publishedAt, days }: CalendarFile) {
  let at = stamp(publishedAt);
  let host = source.replace(/^https?:\/\//, '').replace(/\/+$/, '');
  let lines = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Boxel//Company Holiday Calendar//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    `NAME:${escapeText(name)}`,
    `X-WR-CALNAME:${escapeText(name)}`,
    'REFRESH-INTERVAL;VALUE=DURATION:P1D',
    'X-PUBLISHED-TTL:P1D',
  ];
  for (let day of days) {
    lines.push(
      'BEGIN:VEVENT',
      // The holiday, not the date, so a holiday that moves updates the event a
      // subscriber already has instead of adding a second one.
      `UID:${escapeText(day.key)}@${host}`,
      `DTSTAMP:${at}`,
      `LAST-MODIFIED:${at}`,
      `SEQUENCE:${Math.floor(publishedAt.getTime() / 1000)}`,
      `DTSTART;VALUE=DATE:${compact(day.observedOn)}`,
      // The end of an all-day event is the day after it.
      `DTEND;VALUE=DATE:${compact(addDays(day.observedOn, 1))}`,
      `SUMMARY:${escapeText(day.name)}`,
      `DESCRIPTION:${escapeText(
        day.tentative
          ? `${explain(day)} The date may still change.`
          : explain(day),
      )}`,
      `STATUS:${day.tentative ? 'TENTATIVE' : 'CONFIRMED'}`,
      'TRANSP:TRANSPARENT',
      'END:VEVENT',
    );
  }
  lines.push('END:VCALENDAR');
  return lines.map(fold).join('\r\n') + '\r\n';
}
