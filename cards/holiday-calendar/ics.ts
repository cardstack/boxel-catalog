// Writes the company's holidays as an iCalendar (RFC 5545) file: the format
// Google Calendar, Apple Calendar and Outlook import, or subscribe to by URL.

import { addDays, explain, type ObservedDay } from './observed-days';

export interface CalendarFile {
  /** the name a calendar app shows */
  name: string;
  /** makes each event's id unique to this feed, such as the realm's address */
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
