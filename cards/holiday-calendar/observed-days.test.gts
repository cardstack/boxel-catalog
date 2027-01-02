import { module, test } from 'qunit';

import {
  isIsoDay,
  observedDays,
  sameDays,
  type HolidayInput,
  type WorkWeek,
} from './observed-days';

const SUNDAY: WorkWeek = { restDay: 'sunday', offDays: ['saturday'] };
const SATURDAY: WorkWeek = { restDay: 'saturday', offDays: ['friday'] };

function holiday(key: string, date: string, compulsory = false): HolidayInput {
  return { key, name: key, date, compulsory };
}

function moves(
  holidays: HolidayInput[],
  week: WorkWeek,
  options?: Parameters<typeof observedDays>[2],
) {
  return Object.fromEntries(
    observedDays(holidays, week, options).map((d) => [
      d.key,
      [d.observedOn, d.reason],
    ]),
  );
}

export function runTests() {
  module('Unit | observed holidays', function () {
    test('a holiday on a working day stays', function (assert) {
      assert.deepEqual(moves([holiday('merdeka', '2027-08-31')], SUNDAY), {
        merdeka: ['2027-08-31', undefined],
      });
    });

    test('a rest-day holiday skips the holiday after it', function (assert) {
      // Kuala Lumpur: Awal Muharam is Sunday 6 June, and Monday is the
      // Agong's birthday.
      assert.deepEqual(
        moves(
          [
            holiday('muharam', '2027-06-06'),
            holiday('agong', '2027-06-07', true),
          ],
          SUNDAY,
        ),
        {
          muharam: ['2027-06-08', 'rest-day'],
          agong: ['2027-06-07', undefined],
        },
      );
    });

    test('each country moves a holiday its own way', function (assert) {
      // Christmas 2027 is a Saturday, and Boxing Day the Sunday after it.
      let days = [
        holiday('christmas', '2027-12-25'),
        holiday('boxing', '2027-12-26'),
      ];
      assert.deepEqual(moves(days, SUNDAY, { moves: 'none' }), {
        christmas: ['2027-12-25', undefined],
        boxing: ['2027-12-26', undefined],
      });
      assert.deepEqual(moves(days, SUNDAY, { moves: 'day-off' }), {
        christmas: ['2027-12-27', 'rest-day'],
        boxing: ['2027-12-28', 'rest-day'],
      });
      assert.deepEqual(moves(days, SUNDAY, { moves: 'nearest' }), {
        christmas: ['2027-12-24', 'rest-day'],
        boxing: ['2027-12-27', 'rest-day'],
      });
    });

    test("the gazette's own substitute day wins over the rule", function (assert) {
      let day = {
        ...holiday('juneteenth', '2027-06-19'),
        movedTo: '2027-06-18',
      };
      assert.deepEqual(moves([day], SUNDAY, { moves: 'day-off' }), {
        juneteenth: ['2027-06-18', 'moved'],
      });
      assert.deepEqual(moves([{ ...day, replacedOn: '2027-06-21' }], SUNDAY), {
        juneteenth: ['2027-06-21', 'replaced'],
      });
    });

    test('a holiday on a substitute day the gazette gives moves on', function (assert) {
      let given = [
        { ...holiday('raya', '2027-03-07'), movedTo: '2027-03-08' },
        holiday('state', '2027-03-08', true),
      ];
      for (let holidays of [given, [...given].reverse()]) {
        assert.deepEqual(moves(holidays, SUNDAY), {
          raya: ['2027-03-08', 'moved'],
          state: ['2027-03-09', 'clash'],
        });
      }
    });

    test('it moves only past holidays the company gives', function (assert) {
      assert.deepEqual(moves([holiday('muharam', '2027-06-06')], SUNDAY), {
        muharam: ['2027-06-07', 'rest-day'],
      });
    });

    test('of two on one day, the compulsory one stays', function (assert) {
      // Perlis, 17 May. The 18th is a holiday there too.
      assert.deepEqual(
        moves(
          [
            holiday('a-qurban', '2027-05-17'),
            holiday('raja', '2027-05-17', true),
            holiday('qurban-2', '2027-05-18'),
          ],
          SUNDAY,
        ),
        {
          raja: ['2027-05-17', undefined],
          'a-qurban': ['2027-05-19', 'clash'],
          'qurban-2': ['2027-05-18', undefined],
        },
      );
    });

    test('a Friday and Saturday weekend moves to Sunday', function (assert) {
      assert.deepEqual(moves([holiday('labour', '2027-05-01')], SATURDAY), {
        labour: ['2027-05-02', 'rest-day'],
      });
    });

    test('Singapore observes the Monday, and owes for a Saturday', function (assert) {
      assert.deepEqual(
        moves(
          [
            holiday('cny', '2027-02-06', true),
            holiday('cny-2', '2027-02-07', true),
          ],
          SUNDAY,
          { offDayOwed: true },
        ),
        {
          cny: ['2027-02-06', 'off-day'],
          'cny-2': ['2027-02-08', 'rest-day'],
        },
      );
    });

    test('a moved holiday skips a day the company already gives', function (assert) {
      assert.deepEqual(
        moves([holiday('rasul', '2027-08-15')], SUNDAY, {
          ownDays: [holiday('founders', '2027-08-16')],
        }),
        {
          rasul: ['2027-08-17', 'rest-day'],
          founders: ['2027-08-16', 'own'],
        },
      );
    });

    test('a replacement the company picked wins', function (assert) {
      // Chinese New Year is a Saturday, so Singapore owes another day; the
      // second day still moves off the Sunday, past the day picked.
      assert.deepEqual(
        moves(
          [
            { ...holiday('cny', '2027-02-06', true), replacedOn: '2027-02-08' },
            holiday('cny-2', '2027-02-07', true),
          ],
          SUNDAY,
          { offDayOwed: true },
        ),
        {
          cny: ['2027-02-08', 'replaced'],
          'cny-2': ['2027-02-09', 'rest-day'],
        },
      );
    });

    test('a replaced holiday frees its own day', function (assert) {
      assert.deepEqual(
        moves(
          [
            { ...holiday('a', '2027-05-17'), replacedOn: '2027-05-21' },
            holiday('b', '2027-05-17'),
          ],
          SUNDAY,
        ),
        { a: ['2027-05-21', 'replaced'], b: ['2027-05-17', undefined] },
      );
    });

    test('a week with no working day moves nothing', function (assert) {
      let week: WorkWeek = {
        restDay: 'sunday',
        offDays: [
          'monday',
          'tuesday',
          'wednesday',
          'thursday',
          'friday',
          'saturday',
        ],
      };
      assert.deepEqual(moves([holiday('muharam', '2027-06-06')], week), {
        muharam: ['2027-06-06', 'rest-day'],
      });
    });

    test('a missing or impossible date is left out', function (assert) {
      assert.false(isIsoDay('2027-02-30'));
      assert.deepEqual(
        observedDays(
          [holiday('none', ''), holiday('bad', '2027-02-30')],
          SUNDAY,
        ),
        [],
      );
    });

    test('a changed date is a different calendar', function (assert) {
      let before = observedDays([holiday('raya', '2027-03-10')], SUNDAY);
      let after = observedDays([holiday('raya', '2027-03-11')], SUNDAY);
      assert.true(sameDays(before, before));
      assert.false(sameDays(before, after));
    });
  });
}
