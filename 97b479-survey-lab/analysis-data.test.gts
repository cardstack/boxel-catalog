import { module, test } from 'qunit';

import { rowsOf, duelsResponseIds, duelsEmptyNote } from './analysis-data';
import { resolveUrl } from './tool-kit';

const IV = 'https://example.test/lab/Interview/abc';
const protocol = { measures: [] } as any;

function interview(tool: Record<string, unknown>, id = IV) {
  return {
    id,
    participant: 'Sample participant',
    status: 'done',
    startedAt: '2026-11-10T05:00:00.000Z',
    turns: JSON.stringify([
      { who: 'tool', text: '', at: '2026-11-10T05:01:00.000Z', tool },
    ]),
  };
}

export function runTests() {
  module('Unit | Survey Lab | analysis data', function () {
    test('the gallery asks for the same bundled picture as the chat', function (assert) {
      const image = '../Pictures/sketch.png';
      const [row] = rowsOf(
        [interview({ kind: 'picture', status: 'done', image })],
        protocol,
      );
      // the chat shows resolveUrl(tool.image, interview id)
      assert.strictEqual(row.tools[0].image, resolveUrl(image, IV));
      assert.strictEqual(
        row.tools[0].image,
        'https://example.test/lab/Pictures/sketch.png',
      );
    });

    test('an absolute picture stays as it is', function (assert) {
      const image = 'https://images.example.test/a.png';
      const [row] = rowsOf(
        [interview({ kind: 'picture', status: 'done', image })],
        protocol,
      );
      assert.strictEqual(row.tools[0].image, image);
    });

    test('a bundled This-or-that round loads its picks from the listing', function (assert) {
      const rows = rowsOf(
        [
          interview({
            kind: 'duels',
            status: 'done',
            responseId: '../DuelsResponse/r1',
          }),
        ],
        protocol,
      );
      assert.deepEqual(duelsResponseIds(rows), [
        'https://example.test/lab/DuelsResponse/r1',
      ]);
    });

    test('the ranking tile tells an empty study from picks that could not load', function (assert) {
      assert.strictEqual(
        duelsEmptyNote([], false),
        'No This-or-that rounds yet.',
        'empty study',
      );
      const rows = rowsOf(
        [interview({ kind: 'duels', status: 'done' })],
        protocol,
      );
      assert.deepEqual(duelsResponseIds(rows), [], 'no picks were saved');
      assert.strictEqual(
        duelsEmptyNote(rows, false),
        '1 This-or-that round finished, but the picks couldn’t be loaded.',
        'a finished round without its picks',
      );
      assert.strictEqual(
        duelsEmptyNote(rows, true),
        'Loading the This-or-that picks…',
        'still loading',
      );
    });
  });
}
