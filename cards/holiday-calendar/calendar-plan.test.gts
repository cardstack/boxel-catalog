import { module, test } from 'qunit';

import { feedPathOf, hasEveryCard, planCalendar } from './calendar-plan';
import { longDay } from './observed-days';

export function runTests() {
  module('Unit | calendar plan', function () {
    test('each company and region has a feed file of its own', function (assert) {
      let path = (company: string, region: string) =>
        feedPathOf({
          company: { id: `https://example.com/hr/Company/${company}` },
          region: { id: `https://example.com/hr/HolidayRegion/${region}` },
        });
      assert.strictEqual(path('acme', 'kl'), 'feeds/acme/kl.ics');
      assert.notStrictEqual(path('a-b', 'c'), path('a', 'b-c'));
      assert.strictEqual(feedPathOf({ company: { id: 'x' } }), undefined);
    });

    test('a holiday with no date is a problem, not a day given', function (assert) {
      let plan = planCalendar({}, [
        { id: 'a', name: 'Labour Day', date: '2027-05-01' },
        { id: 'b', name: 'State day', movedTo: '2027-06-01' },
        { id: 'c', name: 'Not chosen', standing: 'choice' },
      ]);
      assert.strictEqual(plan.given, 1);
      assert.deepEqual(plan.problems, [
        'State day has no date. Open it and add one.',
      ]);
    });

    test('a company day keeps its key when it moves or another goes', function (assert) {
      let keys = (...ownDays: [string, string][]) =>
        planCalendar(
          { ownDays: ownDays.map(([name, date]) => ({ name, date })) },
          [],
        ).days.map((d) => d.key);
      assert.deepEqual(
        keys(['Picnic', '2027-04-02'], ['Closed', '2027-12-24']),
        ['own-2027-picnic', 'own-2027-closed'],
      );
      assert.deepEqual(keys(['Closed', '2027-12-27']), ['own-2027-closed']);
      assert.deepEqual(keys(['Closed', '2028-12-27']), ['own-2028-closed']);
      assert.deepEqual(
        keys(['Closed', '2027-12-24'], ['Closed', '2027-12-27']),
        ['own-2027-closed', 'own-2027-closed-2'],
      );
      // A name can already look like a numbered one.
      for (let moved of ['2027-12-29', '2027-12-31']) {
        assert.deepEqual(
          keys(
            ['Closed', '2027-12-27'],
            ['Closed', '2027-12-28'],
            ['Closed 2', moved],
          ),
          ['own-2027-closed', 'own-2027-closed-2', 'own-2027-closed-2-2'],
        );
      }
    });

    test('a company day left over from another year stops publishing', function (assert) {
      let plan = (year: number, date: string) =>
        planCalendar({ year, ownDays: [{ name: 'Shutdown', date }] }, [
          { id: 'a', name: 'Labour Day', date: `${year}-05-01` },
        ]);
      let ownKey = (p: ReturnType<typeof plan>) =>
        p.days.find((d) => d.reason === 'own')?.key;
      let first = plan(2027, '2027-12-24');
      assert.deepEqual(first.problems, []);
      assert.deepEqual(plan(2027, '2027-12-31').problems, []);
      assert.deepEqual(plan(2028, '2027-12-31').problems, [
        `Shutdown is on ${longDay('2027-12-31')}, not in 2028. Edit this calendar to change its date or remove it.`,
      ]);
      let second = plan(2028, '2028-12-29');
      assert.deepEqual(second.problems, []);
      assert.notStrictEqual(ownKey(second), ownKey(first));
    });

    test('a search that failed or was cut short is not every card', function (assert) {
      let page = { total: 2 };
      assert.true(hasEveryCard({ instances: [{}, {}], meta: { page } }));
      assert.true(
        hasEveryCard({ instances: [], meta: { page: { total: 0 } } }),
      );
      assert.false(hasEveryCard({ instances: [{}], meta: { page } }));
      assert.false(
        hasEveryCard({ instances: [{}, undefined], meta: { page } }),
      );
      assert.false(hasEveryCard({ isLoading: true, instances: [] }));
      assert.false(
        hasEveryCard({
          instances: [],
          meta: { page: { total: 0 }, incomplete: true },
        }),
      );
    });
  });
}
