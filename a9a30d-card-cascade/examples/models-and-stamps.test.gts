import { module, test } from 'qunit';

import { coerce } from '../card-cascade';
import { LlmModel, llmOf } from './design-review';
import { utcStamp } from './editorial';

export function runTests() {
  module('Unit | Card Cascade | models and decision times', function () {
    test('a model input takes an id, or an LLM Model card wired the old way', function (assert) {
      assert.strictEqual(llmOf('openai/gpt-x', 'fallback'), 'openai/gpt-x');
      assert.strictEqual(llmOf('', 'fallback'), 'fallback');
      assert.strictEqual(llmOf(undefined, 'fallback'), 'fallback');
      const card = new LlmModel({ model: 'anthropic/claude-test' });
      assert.strictEqual(llmOf(card, 'fallback'), 'anthropic/claude-test');
    });

    test('an LLM Model card wired into a text input hands over its id', function (assert) {
      const card = new LlmModel({ model: 'anthropic/claude-test' });
      assert.strictEqual(coerce(card, 'text'), 'anthropic/claude-test');
    });

    test('a decision time reads as UTC, and older text stays readable', function (assert) {
      assert.strictEqual(
        utcStamp(new Date('2026-12-27T12:25:00.000Z')),
        '2026-12-27 12:25 UTC',
      );
      assert.strictEqual(
        utcStamp('2026-12-27T12:25:00Z'),
        '2026-12-27 12:25 UTC',
      );
      assert.strictEqual(utcStamp('not a time'), 'not a time');
      assert.strictEqual(utcStamp(undefined), '');
    });
  });
}
