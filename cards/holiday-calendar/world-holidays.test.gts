import { module, test } from 'qunit';

import { readHolidays, weekIn, type RawHoliday } from './world-holidays';

function raw(
  name: string,
  date: string,
  { days = 1, ...rest }: Partial<RawHoliday> & { days?: number } = {},
): RawHoliday {
  let start = new Date(`${date}T00:00:00Z`);
  return {
    name,
    date: `${date} 00:00:00`,
    start,
    end: new Date(+start + days * 86400000),
    type: 'public',
    ...rest,
  };
}

export function runTests() {
  module('Unit | world holidays', function () {
    test('a substitute day joins the holiday it stands for', function (assert) {
      let read = readHolidays(
        [
          raw('Juneteenth (substitute day)', '2027-06-18', {
            substitute: true,
          }),
          raw('Juneteenth', '2027-06-19'),
        ],
        2027,
      );
      assert.deepEqual(
        read.map((h) => [h.slug, h.date, h.movedTo]),
        [['juneteenth', '2027-06-19', '2027-06-18']],
      );
    });

    test('a holiday counts in the year it is given', function (assert) {
      let days = [
        raw('New Year’s Day', '2027-01-01'),
        raw('New Year’s Day (substitute day)', '2027-12-31', {
          substitute: true,
        }),
        raw('New Year’s Day', '2028-01-01'),
      ];
      assert.deepEqual(
        readHolidays(days, 2027).map((h) => [h.slug, h.movedTo ?? h.date]),
        [
          ['new-years-day', '2027-01-01'],
          ['new-years-day-2', '2027-12-31'],
        ],
      );
      assert.deepEqual(readHolidays(days, 2028), []);

      let byOwnDate = (year: number) =>
        readHolidays(days, year, false).map((h) => [h.date, h.movedTo]);
      assert.deepEqual(byOwnDate(2027), [['2027-01-01', undefined]]);
      assert.deepEqual(
        byOwnDate(2028),
        [['2028-01-01', undefined]],
        'a law on file moves it, so it stays in its own year',
      );
    });

    test('a law on file drops a substitute day that matches no holiday', function (assert) {
      let days = [
        raw('Hari Raya Puasa', '2028-02-26'),
        raw('Eid (substitute day)', '2028-02-28', { substitute: true }),
      ];
      assert.strictEqual(readHolidays(days, 2028).length, 2);
      assert.deepEqual(
        readHolidays(days, 2028, false).map((h) => h.date),
        ['2028-02-26'],
      );
    });

    test('a festival of three days is three holidays', function (assert) {
      let read = readHolidays(
        [raw('Eid al-Fitr', '2027-03-09', { days: 3, rule: '1 Shawwal P3D' })],
        2027,
      );
      assert.deepEqual(
        read.map((h) => [h.name, h.date, h.tentative]),
        [
          ['Eid al-Fitr', '2027-03-09', true],
          ['Eid al-Fitr (day 2)', '2027-03-10', true],
          ['Eid al-Fitr (day 3)', '2027-03-11', true],
        ],
      );
    });

    test('only public holidays are read', function (assert) {
      assert.deepEqual(
        readHolidays(
          [raw('Mother’s Day', '2027-05-09', { type: 'observance' })],
          2027,
        ),
        [],
      );
    });

    test('a country keeps its own weekend', function (assert) {
      assert.deepEqual(weekIn('EG'), {
        restDay: 'friday',
        offDays: ['saturday'],
      });
      assert.deepEqual(weekIn('US'), {
        restDay: 'sunday',
        offDays: ['saturday'],
      });
      assert.deepEqual(weekIn('nowhere'), weekIn('US'));
    });
  });
}
