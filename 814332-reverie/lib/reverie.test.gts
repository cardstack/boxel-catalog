import { module, test } from 'qunit';

import {
  colourName,
  imageTrack,
  ruleLines,
  safeColour,
  slotsFor,
  strictTimes,
  withRule,
} from './reverie';

const PREFS = [
  '# Preferences',
  '',
  'Read, edit or delete any rule.',
  '',
  '## Learned rules',
  '- 2026-12-01 · Venue photos go in Venue _(moved fern-arch)_',
  '- 2026-12-02 · Greens and golds stay apart _(moved gold-cutlery)_',
  '- 2026-12-03 · Keep the dress with Whites _(note on ivory-dress)_',
].join('\n');

const rulesOf = (md: string) => ruleLines(md).map((r) => r.rule);

export function runTests() {
  module('Unit | Reverie | learned rules', function () {
    test('a new rule goes first under the heading', function (assert) {
      let out = withRule(PREFS, 'Candles go with Venue', 'moved candle-tables');
      assert.deepEqual(rulesOf(out), [
        'Candles go with Venue',
        'Venue photos go in Venue',
        'Greens and golds stay apart',
        'Keep the dress with Whites',
      ]);
      assert.ok(out.includes('Read, edit or delete any rule.'), 'intro kept');
    });

    test('the heading is added when there is none', function (assert) {
      let out = withRule('# Preferences\n', 'Blues first', 'moved blue-van');
      assert.ok(out.includes('## Learned rules\n- '), 'heading then rule');
      assert.deepEqual(rulesOf(out), ['Blues first']);
    });

    test('replaces removes the one rule it names, by text or whole line', function (assert) {
      let byText = withRule(
        PREFS,
        'Greens and golds can mix',
        'moved gold-cutlery',
        'greens and golds stay apart.',
      );
      assert.deepEqual(rulesOf(byText), [
        'Greens and golds can mix',
        'Venue photos go in Venue',
        'Keep the dress with Whites',
      ]);
      let byLine = withRule(
        PREFS,
        'The dress goes with Venue',
        'moved ivory-dress',
        '- 2026-12-03 · Keep the dress with Whites _(note on ivory-dress)_',
      );
      assert.notOk(
        rulesOf(byLine).includes('Keep the dress with Whites'),
        'whole line matched',
      );
      assert.strictEqual(rulesOf(byLine).length, 3);
    });

    test('a vague replaces removes nothing', function (assert) {
      for (let vague of ['Venue', 'Greens', 'Preferences', 'rule', ' ']) {
        let out = withRule(PREFS, 'New rule', 'test', vague);
        assert.strictEqual(
          rulesOf(out).length,
          4,
          `"${vague}" keeps every existing rule`,
        );
        assert.ok(out.startsWith('# Preferences'), 'title kept');
      }
    });

    test('two rule lines with the same text are both kept', function (assert) {
      let twice = PREFS + '\n- 2026-12-04 · Venue photos go in Venue _(again)_';
      let out = withRule(twice, 'New rule', 'test', 'Venue photos go in Venue');
      // the three rules, the repeat and the new one: ambiguous, nothing removed
      assert.strictEqual(rulesOf(out).length, 5, 'ambiguous: nothing removed');
    });

    test('ruleLines reads date, rule and who taught it', function (assert) {
      assert.deepEqual(ruleLines(PREFS)[0], {
        date: '2026-12-01',
        rule: 'Venue photos go in Venue',
        taughtBy: 'moved fern-arch',
      });
      assert.deepEqual(ruleLines('- just a line'), [
        { date: '', rule: 'just a line', taughtBy: '' },
      ]);
      assert.deepEqual(ruleLines(null), []);
    });
  });

  module('Unit | Reverie | colours', function () {
    test('safeColour keeps hex values and refuses everything else', function (assert) {
      assert.strictEqual(safeColour('#A1B2C3'), '#A1B2C3');
      assert.strictEqual(safeColour('a1b2c3'), '#a1b2c3', 'adds the #');
      assert.strictEqual(safeColour('#fff'), '#fff');
      assert.strictEqual(safeColour('#11223344'), '#11223344', 'with alpha');
      for (let bad of [
        'red;background:url(https://example.test/p.png)',
        '#fff;color:red',
        'url(x)',
        'red',
        '#12345',
        '',
        null,
        undefined,
        42,
      ]) {
        assert.strictEqual(safeColour(bad), undefined, `refuses ${bad}`);
      }
    });

    test('colourName names colours the way a person would', function (assert) {
      assert.strictEqual(colourName('#ffffff'), 'white');
      assert.strictEqual(colourName('#000000'), 'black');
      assert.strictEqual(colourName('#808080'), 'grey');
      assert.strictEqual(colourName('#d4af37'), 'gold');
      assert.strictEqual(colourName('#228b22'), 'green');
      assert.strictEqual(colourName('#0b1f4d'), 'navy');
      assert.strictEqual(colourName('#1e3a8a'), 'blue');
      assert.strictEqual(colourName('not a colour'), 'unknown');
    });
  });

  module('Unit | Reverie | film timing', function () {
    test('strictTimes rises strictly from 0 to 1', function (assert) {
      let out = strictTimes([0.2, 0.2, 0.5, 0.5, 0.8]);
      assert.strictEqual(out[0], 0, 'starts at 0');
      assert.strictEqual(out[out.length - 1], 1, 'ends at 1');
      for (let i = 1; i < out.length; i++) {
        assert.ok(out[i]! > out[i - 1]!, `offset ${i} rises`);
      }
      assert.deepEqual(strictTimes([0, 0.5, 1]), [0, 0.5, 1], 'already strict');
    });

    test('imageTrack covers the whole film and arrives in its slot', function (assert) {
      let slot = slotsFor(2)[1]!;
      let t = imageTrack({
        settings: { origin: 'left', travel: 1 },
        slot,
        index: 1,
        count: 2,
        sceneStart: 2,
        sceneEnd: 6,
        total: 10,
      });
      let n = t.times.length;
      for (let key of ['opacity', 'x', 'y', 'scale', 'rotate'] as const) {
        assert.strictEqual(t[key].length, n, `${key} has a value per time`);
      }
      assert.strictEqual(t.times[0], 0);
      assert.strictEqual(t.times[n - 1], 1);
      assert.strictEqual(t.opacity[0], 0, 'hidden before its scene');
      assert.strictEqual(t.opacity[n - 1], 0, 'gone after its scene');
      assert.ok(t.x[0]! < 0, 'starts off to the left');
      assert.ok(
        t.x.some((x, i) => x === 0 && t.y[i] === 0 && t.opacity[i] === 1),
        'fully visible in its own slot during its scene',
      );
    });

    test('slotsFor fills the frame for 1 to 4 images', function (assert) {
      assert.deepEqual(slotsFor(1), [
        { left: 0, top: 0, width: 960, height: 540 },
      ]);
      for (let n of [2, 3, 4]) {
        let slots = slotsFor(n);
        assert.strictEqual(slots.length, n);
        for (let s of slots) {
          assert.ok(s.left + s.width <= 960 && s.top + s.height <= 540);
        }
      }
      assert.strictEqual(slotsFor(9).length, 4, 'at most four share a frame');
    });
  });
}
