import { module, test } from 'qunit';

import {
  countLeave,
  leaveBalances,
  leaveDays,
  rangeLabel,
  skippedLabel,
  type LeaveLike,
} from '../attendance/leave-days';
import {
  calendarsReady,
  daysOffIn,
  daysUsed,
  hasEveryCard,
  hasEveryResult,
  yearFor,
  type LeaveCalendarLike,
} from './days-off';

function calendar(over: Partial<LeaveCalendarLike> = {}): LeaveCalendarLike {
  return {
    year: 2027,
    status: 'published',
    region: { restDay: 'sunday', offDays: ['saturday'] },
    publishedDays: [
      { name: 'Hari Raya', observedOn: '2027-03-10' },
      { name: 'Hari Raya (Second Day)', observedOn: '2027-03-11' },
    ],
    ...over,
  };
}

function leave(
  startDate: string,
  endDate: string,
  ptoType = 'vacation',
): LeaveLike {
  return { ptoType, startDate, endDate, state: 'approved' };
}

export function runTests() {
  module('Unit | leave and the company calendar', function () {
    test('rest days and published holidays use up no leave', function (assert) {
      // Monday 8 to Sunday 14 March 2027
      let count = countLeave(
        leave('2027-03-08', '2027-03-14'),
        daysOffIn([calendar()]),
      );
      assert.deepEqual(count.days, ['2027-03-08', '2027-03-09', '2027-03-12']);
      assert.strictEqual(
        skippedLabel(count.skipped),
        'Not counted: 2 rest days, Hari Raya, Hari Raya (Second Day).',
      );
    });

    test('parental and unpaid leave count every day', function (assert) {
      let off = daysOffIn([calendar()]);
      for (let type of ['parental', 'unpaid']) {
        assert.strictEqual(
          leaveDays(leave('2027-03-08', '2027-03-14', type), off),
          7,
        );
      }
    });

    test('with no calendar every day counts, as before', function (assert) {
      assert.strictEqual(daysOffIn([]), undefined);
      assert.strictEqual(daysOffIn(undefined), undefined);
      assert.strictEqual(
        leaveDays(leave('2027-03-08', '2027-03-14'), daysOffIn([])),
        7,
      );
    });

    test('a holiday counts only once it is published', function (assert) {
      let draft = daysOffIn([calendar({ status: 'draft' })]);
      assert.strictEqual(
        leaveDays(leave('2027-03-08', '2027-03-14'), draft),
        5,
      );
    });

    test('a holiday that moves changes the balance of approved leave', function (assert) {
      let used = (observedOn: string) =>
        leaveBalances(
          { vacation: 10 },
          [leave('2027-03-08', '2027-03-09')],
          '2027-01-01',
          '2027-12-31',
          daysOffIn([
            calendar({ publishedDays: [{ name: 'Moved', observedOn }] }),
          ]),
        )[0]!.used;
      assert.strictEqual(used('2027-03-09'), 1);
      assert.strictEqual(used('2027-03-10'), 2);
    });

    test('a company that sets its own week overrides the region', function (assert) {
      let off = daysOffIn([calendar({ restDay: 'friday', offDays: [] })]);
      assert.strictEqual(off?.('2027-04-02')?.name, 'friday');
      assert.strictEqual(off?.('2027-04-04'), undefined);
    });

    test('leave over New Year reads each year from its own calendar', function (assert) {
      let next = calendar({
        year: 2028,
        publishedDays: [{ name: "New Year's Day", observedOn: '2028-01-03' }],
      });
      // Thursday 30 December 2027 to Tuesday 4 January 2028
      let over = leave('2027-12-30', '2028-01-04');
      assert.strictEqual(leaveDays(over, daysOffIn([calendar(), next])), 3);
      assert.strictEqual(leaveDays(over, daysOffIn([calendar()])), 4);
    });

    test('a calendar is not ready until its work week can be read', function (assert) {
      assert.true(calendarsReady([]));
      assert.false(calendarsReady(undefined), 'no Leave app, or still loading');
      assert.true(calendarsReady([calendar()]));
      assert.true(calendarsReady([{ restDay: 'sunday' }]));
      assert.false(calendarsReady([calendar(), undefined]));
      assert.false(calendarsReady([calendar({ region: undefined })]));
    });

    test('leave no year covers has no count, rather than every day', function (assert) {
      let week = leave('2027-03-08', '2027-03-14');
      assert.strictEqual(daysUsed(week, { calendars: [calendar()] }), 3);
      assert.strictEqual(daysUsed(week, { calendars: [] }), 7);
      assert.strictEqual(daysUsed(week, undefined), undefined);
      assert.strictEqual(daysUsed(week, { calendars: undefined }), undefined);
      assert.strictEqual(daysUsed(week, { calendars: [undefined] }), undefined);
    });

    test('a search that failed or was cut short is not everything', function (assert) {
      let found = { entries: [{ id: 'a' }], isLoading: false };
      let none = {
        entries: [],
        isLoading: false,
        meta: { page: { total: 0 } },
      };
      assert.true(hasEveryResult({ ...found, meta: { page: { total: 1 } } }));
      assert.true(hasEveryResult(none));
      assert.false(hasEveryResult({ ...found, meta: { page: { total: 2 } } }));
      assert.false(hasEveryResult({ ...none, isLoading: true }));
      assert.false(hasEveryResult({ ...none, errors: [{}] }));
      assert.false(
        hasEveryResult({
          ...none,
          meta: { page: { total: 0 }, incomplete: true },
        }),
      );
    });

    test('a card that failed to load is not everything', function (assert) {
      let two = {
        entries: [{ id: 'a' }, { id: 'b' }],
        isLoading: false,
        meta: { page: { total: 2 } },
      };
      let none = { entries: [], isLoading: false };
      assert.true(hasEveryCard(two, { cards: [{}, {}] }));
      assert.false(hasEveryCard(two, { cards: [{}] }), 'one failed');
      assert.false(hasEveryCard(two, { cards: [] }), 'all failed');
      assert.true(hasEveryCard(none, { cards: [] }), 'an empty answer');
      assert.false(
        hasEveryCard({ ...none, errors: [{}] }, { cards: [] }),
        'a failed search',
      );
    });

    test('a day belongs to the leave year that covers it', function (assert) {
      let years = [
        { id: 'b', yearStart: '2027-04-01', yearEnd: '2028-03-31' },
        { id: 'a', yearStart: '2026-04-01', yearEnd: '2027-03-31' },
      ];
      assert.strictEqual(yearFor(years, '2027-03-31')?.id, 'a');
      assert.strictEqual(yearFor(years, '2027-04-01')?.id, 'b');
      assert.strictEqual(yearFor(years, '2028-04-01'), undefined);
    });

    test('a mistyped year does not walk for ever', function (assert) {
      let count = countLeave(leave('2027-01-01', '9999-12-31'));
      assert.strictEqual(count.days.length, 3660);
    });

    test('a range names the year once unless it spans two', function (assert) {
      assert.strictEqual(
        rangeLabel(leave('2027-03-01', '2027-03-05')),
        '1 Mar to 5 Mar 2027',
      );
      assert.strictEqual(
        rangeLabel(leave('2027-12-30', '2028-01-04')),
        '30 Dec 2027 to 4 Jan 2028',
      );
      assert.strictEqual(
        rangeLabel(leave('2027-03-05', '2027-03-05')),
        '5 Mar 2027',
      );
    });
  });
}
