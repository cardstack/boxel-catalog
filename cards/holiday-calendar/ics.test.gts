import { module, test } from 'qunit';

import { toIcs } from './ics';
import { observedDays } from './observed-days';

function file(name: string, date = '2027-06-06', tentative = false) {
  return toIcs({
    name: 'Acme, KL',
    source: 'https://example.com/acme/',
    publishedAt: new Date('2026-12-29T08:00:00.000Z'),
    days: observedDays([{ key: 'my-2027-muharam', name, date, tentative }], {
      restDay: 'sunday',
      offDays: ['saturday'],
    }),
  });
}

export function runTests() {
  module('Unit | holiday calendar file', function () {
    test('an all-day event on the observed day, ending the day after', function (assert) {
      let ics = file('Awal Muharam');
      assert.true(ics.startsWith('BEGIN:VCALENDAR\r\nVERSION:2.0\r\n'));
      assert.true(ics.endsWith('END:VCALENDAR\r\n'));
      assert.true(ics.includes('\r\nDTSTART;VALUE=DATE:20270607\r\n'));
      assert.true(ics.includes('\r\nDTEND;VALUE=DATE:20270608\r\n'));
      assert.true(ics.includes('\r\nDTSTAMP:20261229T080000Z\r\n'));
      assert.true(ics.includes('\r\nX-WR-CALNAME:Acme\\, KL\r\n'));
    });

    test('a holiday keeps its id when its date changes', function (assert) {
      let uid = 'UID:my-2027-muharam@example.com/acme\r\n';
      assert.true(file('Awal Muharam').includes(uid));
      assert.true(file('Awal Muharam', '2027-06-09').includes(uid));
    });

    test('a date that may change is tentative', function (assert) {
      assert.true(
        file('Raya', '2027-03-10', true).includes('STATUS:TENTATIVE'),
      );
      assert.true(file('Raya', '2027-03-10').includes('STATUS:CONFIRMED'));
    });

    test('text is escaped and long lines are folded by bytes', function (assert) {
      let name = 'Hari; Raya, 开斋节 '.repeat(8);
      let ics = file(name);
      let longest = Math.max(
        ...ics.split('\r\n').map((l) => new TextEncoder().encode(l).length),
      );
      assert.true(longest <= 75, `longest line is ${longest} bytes`);
      let summary = /\r\nSUMMARY:([\s\S]*?)\r\nDESCRIPTION/.exec(
        ics.replace(/\r\n /g, ''),
      )![1]!;
      assert.strictEqual(
        summary.replace(/\\([;,\\])/g, '$1'),
        name,
        'unfolds to the original',
      );
    });
  });
}
