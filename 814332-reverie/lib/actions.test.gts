import { module, test } from 'qunit';

import { moveImage } from './actions';
import { BOARD_IMAGE_PAGE, groupNameOf } from './reverie';
import { STAGED_IMAGES, fitsTutorial } from './tutorial';

// Plain objects stand in for cards: with no tool context nothing is saved,
// and with no preferences skill nothing is learned, so moveImage only
// moves the image and tidies the groups.
function boardWith(otherImages = 0) {
  let moved = { id: 'img/blue-van', title: 'Blue van', group: 'Blues' };
  let others = Array.from({ length: otherImages }, (_, i) => ({
    id: `img/other-${i}`,
    title: `Other ${i}`,
    group: 'Timeline',
  }));
  let board = {
    groups: [
      { name: 'Blues', madeBy: 'ai' },
      { name: 'Mine', madeBy: 'me' },
      { name: 'Timeline', madeBy: 'me' },
    ],
    images: [moved, ...others],
  };
  return { board, moved };
}
const names = (board: { groups: { name: string }[] }) =>
  board.groups.map((g) => g.name);

export function runTests() {
  module('Unit | Reverie | moving images', function () {
    test('an AI group emptied by a move goes', async function (assert) {
      let { board, moved } = boardWith(3);
      await moveImage(undefined, moved, board, 'Timeline');
      assert.strictEqual(moved.group, 'Timeline', 'the image moved');
      assert.deepEqual(names(board), ['Mine', 'Timeline']);
    });

    test('at a full page of images the group stays', async function (assert) {
      let { board, moved } = boardWith(BOARD_IMAGE_PAGE - 1);
      assert.strictEqual(board.images.length, BOARD_IMAGE_PAGE);
      await moveImage(undefined, moved, board, 'Timeline');
      assert.deepEqual(
        names(board),
        ['Blues', 'Mine', 'Timeline'],
        'the board may hold Blues images this load did not read',
      );
    });

    test('one image short of a page, the emptied group goes', async function (assert) {
      let { board, moved } = boardWith(BOARD_IMAGE_PAGE - 2);
      assert.strictEqual(board.images.length, BOARD_IMAGE_PAGE - 1);
      await moveImage(undefined, moved, board, 'Timeline');
      assert.deepEqual(
        names(board),
        ['Mine', 'Timeline'],
        'a board under a full page has been read whole',
      );
    });

    test('a move records the group key, so a rename keeps the image', async function (assert) {
      let { board, moved } = boardWith(1);
      await moveImage(undefined, moved, board, 'Mine');
      let mine = board.groups.find((g: any) => g.name === 'Mine') as any;
      assert.ok(mine.key, 'a group without a key gets one');
      assert.strictEqual((moved as any).groupKey, mine.key);
      mine.name = 'Keepers';
      assert.strictEqual(
        groupNameOf(moved, board.groups),
        'Keepers',
        'the image follows the renamed group',
      );
    });

    test('an image placed before keys still finds its group by name', function (assert) {
      let { board, moved } = boardWith(0);
      assert.strictEqual(groupNameOf(moved, board.groups), 'Blues');
      assert.strictEqual(
        groupNameOf({ group: 'Gone' }, board.groups),
        '',
        'a group that is gone counts as none',
      );
      assert.strictEqual(
        groupNameOf({ group: 'Blues' }, undefined),
        'Blues',
        'without the board loaded, the saved name is trusted',
      );
    });

    test('a group the user made stays when emptied', async function (assert) {
      let { board, moved } = boardWith(1);
      moved.group = 'Mine';
      await moveImage(undefined, moved, board, 'Timeline');
      assert.deepEqual(names(board), ['Blues', 'Mine', 'Timeline']);
    });

    test('an AI group with images left stays', async function (assert) {
      let { board, moved } = boardWith(0);
      board.images.push({ id: 'img/sky', title: 'Sky', group: 'Blues' });
      await moveImage(undefined, moved, board, 'Timeline');
      assert.ok(names(board).includes('Blues'));
    });
  });

  module('Unit | Reverie | tutorial film', function () {
    test('the sample film fits the staged chapters', function (assert) {
      let pics = Object.fromEntries(STAGED_IMAGES.map((s) => [s, { url: s }]));
      assert.true(fitsTutorial(pics));
    });

    test('a film missing any staged image does not', function (assert) {
      let pics: Record<string, unknown> = Object.fromEntries(
        STAGED_IMAGES.map((s) => [s, { url: s }]),
      );
      delete pics['gold-cutlery'];
      assert.false(fitsTutorial(pics), 'one image missing');
      assert.false(fitsTutorial({}), 'no images at all');
      assert.false(
        fitsTutorial({ 'blue-van': { url: 'x' } }),
        'another board entirely',
      );
    });
  });
}
