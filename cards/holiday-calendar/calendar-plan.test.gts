import { module, test } from 'qunit';

import { feedPathOf, hasEveryCard } from './calendar-plan';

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
