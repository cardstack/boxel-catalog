import { module, test } from 'qunit';

import {
  describeCron,
  describeSchedule,
  type ScheduleOptions,
} from './describe-cron';

// A Denver trigger read by a viewer in New York on a 12-hour clock, so every
// zoned sentence names the trigger's zone.
const DENVER: ScheduleOptions = {
  timeZone: 'America/Denver',
  viewerTimeZone: 'America/New_York',
  clock: '12',
};

function sentence(expression: string, options: ScheduleOptions = DENVER) {
  return describeSchedule(expression, options).sentence;
}

export function runTests() {
  module('Unit | describe cron', function () {
    test('each schedule reads as one sentence in the trigger’s zone', function (assert) {
      assert.strictEqual(
        sentence('5-55/10 20-21 * * *'),
        'Every 10 minutes from 8:05 to 9:55 PM, Denver time',
        'a step over a range of minutes, across two hours',
      );
      assert.strictEqual(
        sentence('30 7 * * *'),
        'Every day at 7:30 AM, Denver time',
      );
      assert.strictEqual(
        sentence('0 9 * * MON-FRI'),
        'Weekdays at 9:00 AM, Denver time',
        'a range of day names',
      );
      assert.strictEqual(
        sentence('*/15 * * * *'),
        'Every 15 minutes',
        'a schedule that runs all day, every day, names no zone',
      );
      assert.strictEqual(
        sentence('0 9 13 * FRI'),
        'Every Friday, and the 13th of every month, at 9:00 AM, Denver time',
        'both day fields restricted: a day matches if either does',
      );
    });

    test('the zone is left out for a viewer in it', function (assert) {
      assert.strictEqual(
        sentence('0 9 * * MON-FRI', {
          ...DENVER,
          viewerTimeZone: 'America/Denver',
        }),
        'Weekdays at 9:00 AM',
      );
      assert.strictEqual(
        sentence('0 9 * * *', { ...DENVER, timeZone: 'UTC' }),
        'Every day at 9:00 AM, UTC time',
        'a zone without a city reads by its name',
      );
    });

    test('times read on the viewer’s clock', function (assert) {
      assert.strictEqual(
        sentence('5-55/10 20-21 * * *', { ...DENVER, clock: '24' }),
        'Every 10 minutes from 20:05 to 21:55, Denver time',
      );
      assert.strictEqual(
        sentence('0 0 * * *', { ...DENVER, clock: '24' }),
        'Every day at 00:00, Denver time',
      );
    });

    test('lists, ranges, steps and names', function (assert) {
      let cases: [string, string][] = [
        ['0 9,17 * * *', 'Every day at 9:00 AM and 5:00 PM'],
        ['30 8,12,18 * * *', 'Every day at 8:30 AM, 12:30 PM and 6:30 PM'],
        ['0 */4 * * *', 'Every 4 hours'],
        ['30 */4 * * *', 'Every 4 hours from 12:30 AM to 8:30 PM'],
        ['0 8-18/2 * * *', 'Every 2 hours from 8:00 AM to 6:00 PM'],
        ['0 9-17 * * 1-5', 'Every hour from 9:00 AM to 5:00 PM, on weekdays'],
        ['*/15 9 * * *', 'Every 15 minutes from 9:00 to 9:45 AM'],
        [
          '*/20 9-11,14-16 * * 1-5',
          'Every 20 minutes from 9:00 to 11:40 AM and from 2:00 to 4:40 PM, on weekdays',
        ],
        [
          '0,15 9-17 * * *',
          'Twice an hour from 9:00 AM to 5:15 PM, at 0 and 15 minutes past the hour',
        ],
        [
          '0 7 * * MON,WED,FRI',
          'Every Monday, Wednesday and Friday at 7:00 AM',
        ],
        ['0 7 * * FRI-SUN', 'Friday through Sunday at 7:00 AM'],
        ['5 4 * * sun', 'Every Sunday at 4:05 AM'],
        ['0 9 1,15 * *', 'On the 1st and 15th of every month at 9:00 AM'],
        ['0 9 */2 * *', 'On odd days of the month at 9:00 AM'],
        ['0 9 2-31/2 * *', 'On even days of the month at 9:00 AM'],
        [
          '0 9 1-15/2 * *',
          'On every other day of the month from the 1st through the 15th at 9:00 AM',
        ],
        [
          '0 9 1-10/3 * *',
          'On every 3rd day of the month from the 1st through the 10th at 9:00 AM',
        ],
        [
          '0 9 */3 * *',
          'On every 3rd day of the month from the 1st at 9:00 AM',
        ],
        ['0 9 * JAN-MAR *', 'Every day at 9:00 AM, from January through March'],
        [
          '0 0 1 */3 *',
          'On the 1st of the month at midnight, in January, April, July and October',
        ],
      ];
      for (let [expression, words] of cases) {
        assert.strictEqual(
          sentence(expression),
          `${words}, Denver time`,
          expression,
        );
      }
      assert.strictEqual(
        sentence('10,40 * * * *'),
        'Every 30 minutes, from 10 minutes past the hour',
      );
    });

    test('the macros', function (assert) {
      assert.strictEqual(sentence('@hourly'), 'Every hour');
      assert.strictEqual(
        sentence('@daily'),
        'Every day at midnight, Denver time',
      );
      assert.strictEqual(
        sentence('@midnight'),
        'Every day at midnight, Denver time',
      );
      assert.strictEqual(
        sentence('@weekly'),
        'Every Sunday at midnight, Denver time',
      );
      assert.strictEqual(
        sentence('@monthly'),
        'On the 1st of every month at midnight, Denver time',
      );
      assert.strictEqual(
        sentence('@yearly'),
        'On January 1st at midnight, Denver time',
      );
      assert.strictEqual(
        sentence('@annually'),
        'On January 1st at midnight, Denver time',
      );
    });

    test('a long list is counted, and listed apart', function (assert) {
      let reading = describeCron('0 6,8,11,15 * * *');
      assert.strictEqual(reading?.summary, '4 times a day');
      assert.deepEqual(reading?.groups, [
        {
          label: 'at these times',
          items: ['6:00 AM', '8:00 AM', '11:00 AM', '3:00 PM'],
        },
      ]);
      let days = describeCron('0 7 * * 1,2,4,5');
      assert.strictEqual(days?.summary, '4 days a week at 7:00 AM');
      assert.deepEqual(days?.groups, [
        {
          label: 'on these days',
          items: ['Monday', 'Tuesday', 'Thursday', 'Friday'],
        },
      ]);
    });

    test('a day field naming every day, beside a restricted one, makes it every day', function (assert) {
      // Neither day field starts with `*`, so a day matches if either does.
      for (let expression of [
        '0 9 15 * 0-6',
        '0 9 1 * 0-7',
        '0 9 1-31 * MON',
      ]) {
        assert.strictEqual(
          sentence(expression),
          'Every day at 9:00 AM, Denver time',
          expression,
        );
      }
      assert.strictEqual(
        sentence('0 9 1 6 SUN-SAT'),
        'Every day at 9:00 AM, in June, Denver time',
      );
      assert.strictEqual(
        sentence('0 9 1 6 *'),
        'On June 1st at 9:00 AM, Denver time',
      );
    });

    test('an expression it can’t put plainly points at the cron', function (assert) {
      assert.strictEqual(
        sentence('0 9 */2 * FRI'),
        'On the schedule written as cron below, Denver time',
        'a step over * in one day field, with the other restricted',
      );
    });

    test('how the trigger ends is part of the sentence', function (assert) {
      assert.strictEqual(
        sentence('30 2 * * *', { ...DENVER, count: 30 }),
        'Every day at 2:30 AM, Denver time, 30 runs in all',
      );
      assert.strictEqual(
        sentence('30 2 * * *', { ...DENVER, count: 1 }),
        'Every day at 2:30 AM, Denver time, 1 run in all',
      );
      assert.strictEqual(
        sentence('30 2 * * *', { ...DENVER, untilDate: '2030-01-15' }),
        'Every day at 2:30 AM, Denver time, until the end of Jan 15, 2030',
      );
      assert.strictEqual(
        sentence('30 2 * * *', {
          ...DENVER,
          untilDate: '2030-01-15',
          untilTime: '17:45',
        }),
        'Every day at 2:30 AM, Denver time, until 5:45 PM on Jan 15, 2030',
      );
      assert.strictEqual(
        sentence('30 2 * * *', {
          ...DENVER,
          count: 30,
          untilDate: '2030-01-15',
        }),
        'Every day at 2:30 AM, Denver time, 30 runs in all or until the end of Jan 15, 2030, whichever comes first',
      );
    });

    test('when few runs are left, the sentence lists them', function (assert) {
      // 8:05 PM in Denver on Dec 1, 2026, is 03:05 UTC on Dec 2.
      let evening = {
        ...DENVER,
        count: 3,
        now: '2026-12-02T02:00:00Z',
      };
      assert.strictEqual(
        sentence('5-55/10 20-21 * * *', {
          ...evening,
          runsLeft: 3,
          nextRun: '2026-12-02T03:05:00Z',
        }),
        'Every 10 minutes from 8:05 to 9:55 PM, Denver time, 3 runs in all: 8:05, 8:15 and 8:25 PM',
      );
      assert.strictEqual(
        sentence('5-55/10 20-21 * * *', {
          ...evening,
          runsLeft: 2,
          nextRun: '2026-12-02T03:45:00Z',
        }),
        'Every 10 minutes from 8:05 to 9:55 PM, Denver time, 3 runs in all, the last 2 at 8:45 and 8:55 PM',
      );
      assert.strictEqual(
        sentence('5-55/10 20-21 * * *', {
          ...evening,
          runsLeft: 1,
          nextRun: '2026-12-02T03:55:00Z',
        }),
        'Every 10 minutes from 8:05 to 9:55 PM, Denver time, 3 runs in all, the last one at 8:55 PM',
      );
      assert.strictEqual(
        sentence('30 7 * * *', {
          ...evening,
          runsLeft: 2,
          nextRun: '2026-12-02T14:30:00Z',
        }),
        'Every day at 7:30 AM, Denver time, 3 runs in all, the last 2 at 7:30 AM on Dec 2 and Dec 3',
        'runs on other days name the day',
      );
      assert.strictEqual(
        sentence('30 7 * * *', {
          ...evening,
          count: 30,
          runsLeft: 26,
          nextRun: '2026-12-02T14:30:00Z',
        }),
        'Every day at 7:30 AM, Denver time, 30 runs in all',
        'many runs left are not listed',
      );
      assert.strictEqual(
        sentence('30 7 * * *', {
          ...evening,
          count: null,
          untilDate: '2026-12-03',
          runsLeft: 2,
          nextRun: '2026-12-02T14:30:00Z',
        }),
        'Every day at 7:30 AM, Denver time, until the end of Dec 3, 2026, the last 2 at 7:30 AM on Dec 2 and Dec 3',
        'an end date lists the runs before it',
      );
    });

    test('an end date or listed runs name the zone they are read in', function (assert) {
      assert.strictEqual(
        sentence('*/15 * * * *', { ...DENVER, count: 5 }),
        'Every 15 minutes, 5 runs in all',
        'a count alone reads the same in every zone',
      );
      assert.strictEqual(
        sentence('*/15 * * * *', { ...DENVER, untilDate: '2030-01-15' }),
        'Every 15 minutes, Denver time, until the end of Jan 15, 2030',
      );
      assert.strictEqual(
        sentence('*/10 * * * *', {
          ...DENVER,
          count: 3,
          runsLeft: 3,
          nextRun: '2026-12-02T03:00:00Z',
          now: '2026-12-02T02:00:00Z',
        }),
        'Every 10 minutes, Denver time, 3 runs in all: 8:00, 8:10 and 8:20 PM',
      );
      assert.strictEqual(
        sentence('0 * * * *', {
          ...DENVER,
          timeZone: 'Asia/Kolkata',
          now: '2026-12-02T02:00:00Z',
        }),
        'Every hour, Kolkata time',
        'a zone half an hour off the viewer’s moves the minutes',
      );
    });

    test('listed runs a year or more away name the year', function (assert) {
      let options = {
        ...DENVER,
        count: 3,
        runsLeft: 3,
        now: '2026-12-02T02:00:00Z',
      };
      assert.strictEqual(
        sentence('@yearly', { ...options, nextRun: '2027-01-01T07:00:00Z' }),
        'On January 1st at midnight, Denver time, 3 runs in all: midnight on Jan 1, 2027, Jan 1, 2028 and Jan 1, 2029',
      );
      assert.strictEqual(
        sentence('0 0 29 2 *', {
          ...options,
          count: 2,
          runsLeft: 2,
          nextRun: '2028-02-29T07:00:00Z',
        }),
        'On February 29th at midnight, Denver time, 2 runs in all: midnight on Feb 29, 2028 and Feb 29, 2032',
      );
    });

    test('listed runs on days with more than one run', function (assert) {
      assert.strictEqual(
        sentence('0 9,17 * * *', {
          ...DENVER,
          count: 4,
          runsLeft: 4,
          nextRun: '2026-12-02T16:00:00Z',
          now: '2026-12-02T02:00:00Z',
        }),
        'Every day at 9:00 AM and 5:00 PM, Denver time, 4 runs in all: 9:00 AM and 5:00 PM on Dec 2 and Dec 3',
        'days with the same times read once',
      );
      assert.strictEqual(
        sentence('0 9,17 * * *', {
          ...DENVER,
          count: 10,
          runsLeft: 3,
          nextRun: '2026-12-02T00:00:00Z',
          now: '2026-12-01T23:00:00Z',
        }),
        'Every day at 9:00 AM and 5:00 PM, Denver time, 10 runs in all, the last 3 at 5:00 PM, then 9:00 AM and 5:00 PM on Dec 2',
      );
    });
  });
}
