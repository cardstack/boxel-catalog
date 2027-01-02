import { module, test } from 'qunit';

import { draftAfterSave, moveImage, saveNotes, sortImage } from './actions';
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

// A stand-in tool context that keeps a copy of each card as it was saved,
// the way a reload would read it back.
function savingContext() {
  let saved = new Map<object, any>();
  let order: object[] = [];
  return {
    saveCard: (card: object) => {
      saved.set(card, JSON.parse(JSON.stringify(card)));
      order.push(card);
    },
    reload: (card: object) => saved.get(card),
    order,
  };
}

// Like savingContext, but the first save of `held` waits until release() is
// called, so a test can act while that save is still under way.
function holdingContext(held: object) {
  let ctx = savingContext();
  let release!: () => void;
  let reached!: () => void;
  let waiting = new Promise<void>((r) => (reached = r));
  let holding = true;
  return {
    ...ctx,
    saveCard: (card: object) => {
      if (!holding || card !== held) return ctx.saveCard(card);
      holding = false;
      return new Promise<void>((resolve) => {
        release = () => {
          ctx.saveCard(card);
          resolve();
        };
        reached();
      });
    },
    waiting,
    release: () => release(),
  };
}

// Like savingContext, but the first save of `failing` is refused.
function failingContext(failing: object) {
  let ctx = savingContext();
  let failed = false;
  return {
    ...ctx,
    saveCard: (card: object) => {
      if (failed || card !== failing) return ctx.saveCard(card);
      failed = true;
      return Promise.reject(new Error('offline'));
    },
  };
}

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

    test('a group given its first key is saved before the image', async function (assert) {
      let { board, moved } = boardWith(1);
      let ctx = savingContext();
      await moveImage(ctx, moved, board, 'Mine');
      assert.deepEqual(
        ctx.order.slice(0, 2),
        [board, moved],
        'the board is saved first, then the image',
      );
      let board2 = ctx.reload(board);
      let moved2 = ctx.reload(moved);
      assert.ok(board2, 'the board was saved');
      board2.groups.find((g: any) => g.name === 'Mine').name = 'Keepers';
      assert.strictEqual(
        groupNameOf(moved2, board2.groups),
        'Keepers',
        'after a reload the image still follows the renamed group',
      );
    });

    test("a new group with a deleted group's name doesn't claim its images", async function (assert) {
      let board: any = {
        groups: [
          { name: 'A', key: 'gA', madeBy: 'me' },
          { name: 'B', key: 'gB', madeBy: 'me' },
        ],
        images: [] as any[],
      };
      let img: any = { id: 'img/1', title: 'One', group: 'A', groupKey: 'gA' };
      board.images.push(img);
      // delete A, then rename B to A
      board.groups = board.groups.filter((g: any) => g.key !== 'gA');
      board.groups[0].name = 'A';
      assert.strictEqual(
        groupNameOf(img, board.groups),
        '',
        "the image's group is gone, so it is in none",
      );
      await moveImage(undefined, img, board, 'A');
      assert.strictEqual(
        img.groupKey,
        'gB',
        'moving it into the new A records that group',
      );
      assert.strictEqual(groupNameOf(img, board.groups), 'A');
    });

    test('a sort that answers after a manual move is dropped', async function (assert) {
      let { board, moved } = boardWith(1);
      (moved as any).mainColours = ['#336699'];
      let answer!: (v: any) => void;
      let slowPlace = () => new Promise<any>((resolve) => (answer = resolve));
      let sorting = sortImage(undefined, moved, board, slowPlace as any);
      await moveImage(undefined, moved, board, 'Mine');
      answer({ group: 'Skies', reason: 'blue', title: 'Van' });
      assert.false(await sorting, 'the sort reports it was not used');
      assert.strictEqual(moved.group, 'Mine', 'the manual move stands');
      assert.strictEqual((moved as any).placedBy, 'me');
      assert.notOk(
        names(board).includes('Skies'),
        'no group is made for the late answer',
      );
    });

    test("a late first-key save doesn't undo a move made meanwhile", async function (assert) {
      let board: any = {
        groups: [
          { name: 'A', madeBy: 'me' },
          { name: 'B', key: 'gB', madeBy: 'me' },
        ],
        images: [] as any[],
      };
      let img: any = { id: 'img/1', title: 'One', mainColours: ['#336699'] };
      board.images.push(img);
      let ctx = holdingContext(board);
      let place = async () => ({ group: 'A', reason: 'a', title: 'One' });
      let sorting = sortImage(ctx, img, board, place as any);
      await ctx.waiting; // A is getting its first key; that save is held
      await moveImage(ctx, img, board, 'B');
      ctx.release();
      assert.false(await sorting, 'the sort reports it was not used');
      let img2 = ctx.reload(img);
      assert.strictEqual(img2.groupKey, 'gB', 'the saved image keeps B');
      assert.strictEqual(img2.placedBy, 'me');
      assert.strictEqual(
        groupNameOf(img2, ctx.reload(board).groups),
        'B',
        'after a reload the image is in B',
      );
    });

    test("a late sort's cleanup keeps the group the user just chose", async function (assert) {
      let board: any = {
        groups: [{ name: 'Mine', key: 'gM', madeBy: 'me' }],
        images: [] as any[],
      };
      let img: any = { id: 'img/1', title: 'One', mainColours: ['#336699'] };
      board.images.push(img);
      let ctx = holdingContext(board);
      let place = async () => ({
        group: 'Skies',
        reason: 'blue',
        title: 'One',
      });
      let sorting = sortImage(ctx, img, board, place as any);
      await ctx.waiting; // the AI's new Skies group is being saved
      await moveImage(ctx, img, board, 'Skies');
      ctx.release();
      assert.false(await sorting, 'the sort reports it was not used');
      assert.ok(names(board).includes('Skies'), 'Skies stays');
      assert.strictEqual(groupNameOf(img, board.groups), 'Skies');
      assert.strictEqual(img.placedBy, 'me');
    });

    test("saving notes doesn't undo a move made while its group is saved", async function (assert) {
      let board: any = {
        groups: [{ name: 'B', key: 'gB', madeBy: 'me' }],
        images: [] as any[],
      };
      let img: any = { id: 'img/1', title: 'One', mainColours: ['#336699'] };
      board.images.push(img);
      let ctx = holdingContext(board);
      let learn = async () => ({
        group: 'A',
        isNewGroup: true,
        reason: 'a',
        rule: '',
      });
      let saving = saveNotes(ctx, img, board, 'by the sea', learn as any);
      await ctx.waiting; // the AI's new group A is being saved
      await moveImage(ctx, img, board, 'B');
      ctx.release();
      let out = await saving;
      assert.false(out.moved, 'the notes report no move');
      let img2 = ctx.reload(img);
      let board2 = ctx.reload(board);
      assert.strictEqual(img2.groupKey, 'gB', 'the saved image keeps B');
      assert.strictEqual(img2.placedBy, 'me');
      assert.strictEqual(
        groupNameOf(img2, board2.groups),
        'B',
        'after a reload the image is in B',
      );
      assert.notOk(
        board2.groups.some((g: any) => g.name === 'A'),
        'the unused AI group is gone',
      );
    });

    test("an older automatic sort can't discard a newer note's placement", async function (assert) {
      let board: any = {
        groups: [
          { name: 'A', key: 'gA', madeBy: 'me' },
          { name: 'B', key: 'gB', madeBy: 'me' },
        ],
        images: [] as any[],
      };
      let img: any = { id: 'img/1', title: 'One', mainColours: ['#336699'] };
      board.images.push(img);
      let ctx = savingContext();
      let answerSort!: (v: any) => void;
      let place = () => new Promise((r) => (answerSort = r));
      let answerNote!: (v: any) => void;
      let learn = () => new Promise((r) => (answerNote = r));

      // the image arrives and its sort asks the AI with the old notes…
      let sorting = sortImage(ctx, img, board, place as any);
      // …then new notes are saved while that sort is still waiting
      let saving = saveNotes(ctx, img, board, 'by the sea', learn as any);
      await Promise.resolve();
      await Promise.resolve();

      // the old sort answers first, then the note
      answerSort({ group: 'A', reason: 'old notes', title: 'One' });
      assert.false(await sorting, 'the old sort stands down');
      assert.notOk(img.group, 'and places nothing');
      answerNote({ group: 'B', isNewGroup: false, reason: 'sea', rule: '' });
      let out = await saving;
      assert.true(out.moved, 'the note’s answer is used');

      let img2 = ctx.reload(img);
      assert.strictEqual(img2.groupKey, 'gB', 'the saved image is in B');
      assert.strictEqual(img2.placedBy, 'ai');
      assert.strictEqual(img2.notes, 'by the sea');
      assert.strictEqual(
        groupNameOf(img2, board.groups),
        'B',
        'after a reload the image is in B',
      );
    });

    test('a move after new notes still wins over their answer', async function (assert) {
      let board: any = {
        groups: [
          { name: 'A', key: 'gA', madeBy: 'me' },
          { name: 'B', key: 'gB', madeBy: 'me' },
        ],
        images: [] as any[],
      };
      let img: any = { id: 'img/1', title: 'One', group: 'A', groupKey: 'gA' };
      board.images.push(img);
      let ctx = savingContext();
      let answerNote!: (v: any) => void;
      let learn = () => new Promise((r) => (answerNote = r));
      let saving = saveNotes(ctx, img, board, 'by the sea', learn as any);
      await Promise.resolve();
      await moveImage(ctx, img, board, 'B');
      answerNote({ group: 'A', isNewGroup: false, reason: 'sea', rule: '' });
      assert.false((await saving).moved, 'the note’s answer is dropped');
      let img2 = ctx.reload(img);
      assert.strictEqual(img2.groupKey, 'gB');
      assert.strictEqual(img2.placedBy, 'me');
    });

    test('saving notes during a move into a new group keeps the move', async function (assert) {
      let board: any = {
        groups: [
          { name: 'A', key: 'gA', madeBy: 'ai' },
          { name: 'B', madeBy: 'me' }, // made in the edit form: no key yet
        ],
        images: [] as any[],
      };
      let img: any = {
        id: 'img/1',
        title: 'One',
        group: 'A',
        groupKey: 'gA',
        aiGroup: 'A',
        placedBy: 'ai',
      };
      board.images.push(img, { id: 'img/2', title: 'Two', group: 'A' });
      let ctx = holdingContext(board);
      let moving = moveImage(ctx, img, board, 'B');
      await ctx.waiting; // B is getting its first key; that save is held
      let learn = async () => ({
        group: 'A',
        isNewGroup: false,
        reason: 'still A',
        rule: '',
      });
      let out = await saveNotes(ctx, img, board, 'by the sea', learn as any);
      assert.false(out.moved, 'the notes move nothing');
      ctx.release();
      await moving;
      let img2 = ctx.reload(img);
      let board2 = ctx.reload(board);
      assert.ok(
        board2.groups.find((g: any) => g.name === 'B').key,
        'B was saved with its key',
      );
      assert.strictEqual(
        groupNameOf(img2, board2.groups),
        'B',
        'after a reload the image is in B',
      );
      assert.strictEqual(img2.placedBy, 'me', 'the move is recorded as mine');
      assert.strictEqual(img2.notes, 'by the sea', 'the note is kept');
    });

    for (let order of ['before', 'after'] as const) {
      test(`notes suggesting a new group can't take over a move still saving (move saved ${order} the answer)`, async function (assert) {
        let skill: any = { instructions: '' };
        let board: any = {
          groups: [
            { name: 'A', key: 'gA', madeBy: 'ai' },
            { name: 'B', madeBy: 'me' }, // made in the edit form: no key yet
          ],
          images: [] as any[],
          preferencesSkill: skill,
        };
        let img: any = {
          id: 'img/1',
          title: 'One',
          group: 'A',
          groupKey: 'gA',
          aiGroup: 'A',
          placedBy: 'ai',
          lessonFor: 'B', // already taught by an earlier move: nothing to ask
        };
        board.images.push(img, { id: 'img/2', title: 'Two', group: 'A' });
        let ctx = holdingContext(board);
        let moving = moveImage(ctx, img, board, 'B');
        await ctx.waiting; // B is getting its first key; that save is held
        let reading: { answer?: (v: any) => void } = {};
        let learn = () => new Promise((r) => (reading.answer = r));
        let saving = saveNotes(ctx, img, board, 'by the sea', learn as any);
        while (!reading.answer) await Promise.resolve(); // Reverie is reading the note
        let reply = {
          group: 'C',
          isNewGroup: true,
          reason: 'sea',
          rule: 'Sea pictures go together',
        };
        let out;
        if (order === 'before') {
          ctx.release();
          await moving;
          reading.answer!(reply);
          out = await saving;
        } else {
          reading.answer!(reply);
          out = await saving;
          ctx.release();
          await moving;
        }
        assert.false(out.moved, 'the notes move nothing');
        assert.strictEqual(out.rule, reply.rule, 'the rule is still learned');
        let img2 = ctx.reload(img);
        let board2 = ctx.reload(board);
        assert.strictEqual(
          groupNameOf(img2, board2.groups),
          'B',
          'after a reload the image is in B',
        );
        assert.strictEqual(img2.placedBy, 'me', 'the move is recorded as mine');
        assert.strictEqual(img2.notes, 'by the sea', 'the note is kept');
        assert.notOk(
          board2.groups.some((g: any) => g.name === 'C'),
          'no C is made for the answer',
        );
        assert.ok(
          ctx.reload(skill).instructions.includes(reply.rule),
          'the learned rule is saved',
        );
      });
    }

    test('a move whose first-key save fails can be retried', async function (assert) {
      let board: any = {
        groups: [
          { name: 'A', key: 'gA', madeBy: 'me' },
          { name: 'B', madeBy: 'me' }, // made in the edit form: no key yet
        ],
        images: [] as any[],
      };
      let img: any = { id: 'img/1', title: 'One', group: 'A', groupKey: 'gA' };
      board.images.push(img);
      let ctx = failingContext(board);
      try {
        await moveImage(ctx, img, board, 'B');
        assert.ok(false, 'the failed save is reported');
      } catch (e: any) {
        assert.strictEqual(e.message, 'offline', 'the failed save is reported');
      }
      assert.notOk(board.groups[1].key, 'B has no key again');
      assert.strictEqual(img.groupKey, 'gA', 'the image is still in A');
      await moveImage(ctx, img, board, 'B');
      let board2 = ctx.reload(board);
      let img2 = ctx.reload(img);
      let b2 = board2.groups.find((g: any) => g.name === 'B');
      assert.ok(b2.key, 'the retry saved B with a key');
      assert.strictEqual(img2.groupKey, b2.key, 'the image names that key');
      assert.strictEqual(
        groupNameOf(img2, board2.groups),
        'B',
        'after a reload the image is in B',
      );
      assert.ok(
        board2.groups.some((g: any) => g.name === 'A'),
        'A, made by the user, stays',
      );
    });

    test('two views sorting one new image ask the AI once', async function (assert) {
      let board: any = {
        groups: [{ name: 'Mine', key: 'gM', madeBy: 'me' }],
        images: [] as any[],
      };
      let img: any = { id: 'img/1', title: 'One', mainColours: ['#336699'] };
      board.images.push(img);
      let calls = 0;
      let answer!: (v: any) => void;
      let place = () => {
        calls++;
        return new Promise((r) => (answer = r));
      };
      let fromBoard = sortImage(undefined, img, board, place as any);
      let fromPage = sortImage(undefined, img, board, place as any);
      await Promise.resolve();
      answer({ group: 'Mine', reason: 'mine', title: 'One' });
      assert.true(await fromBoard, 'the board’s sort is used');
      assert.true(await fromPage, 'the page shares the same answer');
      assert.strictEqual(calls, 1, 'the AI was asked once');
      assert.strictEqual(img.group, 'Mine');
    });

    test('text typed while notes are saving stays to be saved', function (assert) {
      assert.strictEqual(
        draftAfterSave('by the sea', 'by the sea'),
        undefined,
        'a box still holding the saved note is cleared',
      );
      assert.strictEqual(
        draftAfterSave('by the sea, 2019', 'by the sea'),
        'by the sea, 2019',
        'newer text is kept',
      );
    });

    test('a sort that is used says so', async function (assert) {
      let { board, moved } = boardWith(1);
      (moved as any).mainColours = ['#336699'];
      let place = async () => ({ group: 'Mine', reason: 'mine', title: 'Van' });
      assert.true(await sortImage(undefined, moved, board, place as any));
      assert.strictEqual(moved.group, 'Mine');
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
