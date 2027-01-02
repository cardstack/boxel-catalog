import { module, test } from 'qunit';

import { PlayHead, ScoreClock, type ChoreoRun } from './score';

// A stand-in for a compiled score: a clock whose run can be swapped in
// later, as the real one is once Choreo has compiled.
function fakeRun(duration = 10): ChoreoRun {
  return {
    duration,
    parked: false,
    time: 0,
    advance() {},
    pause() {},
  };
}
function headWith(run: ChoreoRun | null) {
  let clock = new ScoreClock();
  clock.c = { run };
  let head = new PlayHead({ clock: () => clock, total: () => 10 });
  return { clock, head };
}
const wait = (ms: number) => new Promise((done) => setTimeout(done, ms));

export function runTests() {
  module('Unit | Reverie | play head resting frame', function () {
    test('rests on the frame once the score has compiled', async function (assert) {
      let { clock, head } = headWith(null);
      let cancel = head.restAfter(0, 2.4);
      await wait(30);
      assert.strictEqual(head.t, 0, 'waits while there is no run');
      let run = fakeRun();
      clock.c = { run };
      await wait(250);
      assert.strictEqual(head.t, 2.4, 'rests on the frame');
      assert.strictEqual(run.time, 2.4, 'the score shows that frame');
      cancel();
      head.stop();
    });

    test('leaves a playing or scrubbed head alone', async function (assert) {
      let scrubbed = headWith(fakeRun()).head;
      scrubbed.scrub(5);
      scrubbed.restAfter(0, 2.4);
      await wait(30);
      assert.strictEqual(scrubbed.t, 5, 'a scrubbed head stays put');

      let playing = headWith(fakeRun()).head;
      playing.toggle();
      playing.restAfter(0, 2.4);
      await wait(30);
      assert.notStrictEqual(playing.t, 2.4, 'a playing head is not moved');
      playing.stop();
    });

    test('Play after resting starts from the beginning', async function (assert) {
      let { head } = headWith(fakeRun());
      head.restAfter(0, 2.4);
      await wait(30);
      assert.strictEqual(head.t, 2.4);
      head.toggle();
      assert.strictEqual(head.t, 0, 'the first Play rewinds');
      assert.true(head.playing);
      head.stop();
    });

    test('Play after scrubbing starts where you scrubbed to', async function (assert) {
      let { head } = headWith(fakeRun());
      head.restAfter(0, 2.4);
      await wait(30);
      head.scrub(4);
      head.toggle();
      assert.strictEqual(head.t, 4, 'a scrub is not a poster');
      head.stop();
    });
  });
}
