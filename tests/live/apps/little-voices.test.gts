import { click, fillIn, render, waitUntil } from '@ember/test-helpers';
import { getService } from '@universal-ember/test-support';
import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { renderCard } from '@cardstack/host/tests/helpers/render-component';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import {
  AacActivity,
  buildLines,
} from '../../../8808a5-little-voices/little-voices/aac-activity';
import {
  AacChoiceBoard,
  AacChoiceField,
  ChoiceBoardPlayer,
} from '../../../8808a5-little-voices/little-voices/aac-choice-board';
import { AacSymbol } from '../../../8808a5-little-voices/little-voices/aac-symbol';
import {
  fitPhrase,
  splitHalves,
  syllables,
  TUNES,
} from '../../../8808a5-little-voices/little-voices/melody';
import { pickVoice } from '../../../8808a5-little-voices/little-voices/speech';
import {
  makeCrossword,
  makeWordSearch,
} from '../../../8808a5-little-voices/little-voices/worksheet-pdf';

function symbol(label: string, wordClass = 'thing') {
  return new AacSymbol({ label, wordClass });
}

function song(lines: string[], vocabulary: AacSymbol[]) {
  return new AacActivity({ title: 'Test song', lines, vocabulary });
}

function pictured(activity: AacActivity) {
  return buildLines(activity).map((l) => l.keyWords.map((w) => w.text));
}

function voice(name: string, lang: string, localService: boolean) {
  return { name, lang, localService };
}

function text(selector: string) {
  return (
    document.querySelector(selector)?.textContent?.replace(/\s+/g, ' ') ?? ''
  ).trim();
}

export function runTests() {
  module('Integration | Catalog | apps - little voices', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    module('lyrics', function () {
      test('starred words get the pictures, and only those', function (assert) {
        let activity = song(
          ['The *spider* went up the spout', 'Down came the rain'],
          [symbol('spider'), symbol('spout'), symbol('rain')],
        );
        assert.deepEqual(pictured(activity), [['spider'], ['rain']]);
        assert.strictEqual(
          buildLines(activity)[0].text,
          'The spider went up the spout',
          'the stars are not shown',
        );
      });

      test('a line with no stars gets two pictures, things first', function (assert) {
        let activity = song(
          ['jump up to the moon and the star'],
          [
            symbol('jump', 'action'),
            symbol('moon'),
            symbol('star'),
            symbol('up', 'describe'),
          ],
        );
        assert.deepEqual(pictured(activity), [['moon', 'star']]);
      });

      test('plurals and possessives find their symbol', function (assert) {
        let activity = song(
          ["*Horses* and the *king's* *men’s* *foxes*"],
          [symbol('horse'), symbol('king'), symbol('men'), symbol('fox')],
        );
        assert.deepEqual(pictured(activity), [
          ['Horses', "king's", 'men’s', 'foxes'],
        ]);
      });

      test('a starred word with no symbol gets no picture', function (assert) {
        assert.deepEqual(pictured(song(['*nothing* here'], [])), [[]]);
      });
    });

    module('melody', function () {
      test('syllables are counted by sound', function (assert) {
        assert.deepEqual(
          ['spider', 'itsy', 'rain', 'came', 'shoulders'].map(syllables),
          [2, 2, 1, 1, 2],
        );
      });

      test('a line splits at the break nearest its middle', function (assert) {
        let line = 'The itsy bitsy spider, went up the water spout';
        assert.deepEqual(splitHalves(line.split(' ')), [4, 5]);
        assert.deepEqual(
          splitHalves(['Thanksgiving,', 'Thanksgiving']),
          [1, 1],
        );
      });

      test('a phrase is fitted to the number of syllables', function (assert) {
        let phrase = Object.values(TUNES)[0].phrases[0];
        let length = (notes: typeof phrase) =>
          notes.reduce((sum, note) => sum + note[1], 0);
        for (let n of [1, 4, 9, 14]) {
          let fitted = fitPhrase(phrase, n);
          assert.strictEqual(fitted.length, n, `${n} notes`);
          assert.ok(
            Math.abs(length(fitted) - length(phrase)) < 0.001,
            'the phrase keeps its length',
          );
        }
      });
    });

    module('voices', function () {
      let online = voice('Google US English', 'en-US', false);
      let local = voice('Daniel', 'en-GB', true);

      test('a voice on the device wins over an online one', function (assert) {
        assert.strictEqual(pickVoice([online, local]), local);
      });

      test('an online voice is the last resort, never for typed words', function (assert) {
        assert.strictEqual(pickVoice([online]), online);
        assert.strictEqual(pickVoice([online], true), undefined);
      });
    });

    module('worksheet puzzles', function () {
      let words = ['SPIDER', 'RAIN', 'SPOUT', 'SUN'].map((word) => ({
        word,
        clue: word,
      }));
      // Any fixed sequence will do; it only has to repeat.
      let random = () => {
        let seed = 7;
        return () => (seed = (seed * 16807) % 2147483647) / 2147483647;
      };

      test('every listed word is in the word search', function (assert) {
        let { grid, placed, found } = makeWordSearch(words, 'hard', random());
        assert.deepEqual(found, words, 'all the words fit, in song order');
        for (let { word, r, c, dr, dc } of placed) {
          let letters = [...word.word].map(
            (_, i) => grid[r + dr * i][c + dc * i],
          );
          assert.strictEqual(letters.join(''), word.word);
        }
      });

      test('crossword words share letters where they cross', function (assert) {
        let { entries, rows, cols } = makeCrossword(words, random());
        assert.true(entries.length > 1, 'more than one word is joined up');
        let cells = new Map<string, string>();
        for (let { word, r, c, across } of entries) {
          [...word.word].forEach((letter, i) => {
            let row = across ? r : r + i;
            let col = across ? c + i : c;
            let at = `${row},${col}`;
            assert.true(row < rows && col < cols, `${at} is on the grid`);
            assert.strictEqual(cells.get(at) ?? letter, letter, at);
            cells.set(at, letter);
          });
        }
      });
    });

    module('questions', function () {
      function twoOrFive() {
        return new AacChoiceBoard({
          question: 'How many eyes do you have?',
          sentenceFrame: 'I have ___ eyes.',
          choices: [
            new AacChoiceField({ label: 'five' }),
            new AacChoiceField({ label: 'two', isCorrect: true }),
          ],
        });
      }

      test('a wrong answer can be followed by the right one', async function (assert) {
        const board = twoOrFive();
        await render(
          <template><ChoiceBoardPlayer @board={{board}} /></template>,
        );

        await click('[data-test-choice="five"]');
        assert
          .dom('[data-test-answer-status]')
          .hasText('Not five. Try again!', 'the miss is announced');
        assert.dom('[data-test-choice="five"]').isDisabled();
        assert.strictEqual(text('[data-test-sentence]'), 'I have eyes.');

        await click('[data-test-choice="two"]');
        assert.dom('[data-test-answer-status]').hasText("Yes! That's right.");
        assert.strictEqual(text('[data-test-sentence]'), 'I have two eyes.');
      });

      test('a question with no right answer takes any choice', async function (assert) {
        const board = new AacChoiceBoard({
          question: 'What size?',
          sentenceFrame: 'A ___ pumpkin',
          choices: [
            new AacChoiceField({ label: 'big' }),
            new AacChoiceField({ label: 'small' }),
          ],
        });
        await render(
          <template><ChoiceBoardPlayer @board={{board}} /></template>,
        );
        await click('[data-test-choice="small"]');
        await click('[data-test-choice="big"]');
        assert.strictEqual(text('[data-test-sentence]'), 'A big pumpkin');
        assert.dom('[data-test-answer-status]').hasNoText();
      });

      test('a frame with several blanks keeps them all open', async function (assert) {
        const board = new AacChoiceBoard({
          question: 'Write a new verse.',
          sentenceFrame: 'If you see a ___, don’t forget to ___!',
          openEnded: true,
        });
        await render(
          <template><ChoiceBoardPlayer @board={{board}} /></template>,
        );
        assert.strictEqual(
          text('[data-test-sentence]'),
          'If you see a , don’t forget to !',
        );
      });

      module('with only an online voice', function (hooks) {
        const names = ['speechSynthesis', 'SpeechSynthesisUtterance'] as const;
        let said: string[];
        let originals: (PropertyDescriptor | undefined)[];

        hooks.beforeEach(function () {
          said = [];
          const fakes = [
            {
              getVoices: () => [voice('Google US English', 'en-US', false)],
              cancel() {},
              speak(utterance: { text: string; onend?: () => void }) {
                said.push(utterance.text);
                utterance.onend?.();
              },
            },
            class {
              text: string;
              constructor(text: string) {
                this.text = text;
              }
            },
          ];
          originals = names.map((name) =>
            Object.getOwnPropertyDescriptor(window, name),
          );
          names.forEach((name, i) =>
            Object.defineProperty(window, name, {
              configurable: true,
              value: fakes[i],
            }),
          );
        });

        hooks.afterEach(function () {
          names.forEach((name, i) => {
            const original = originals[i];
            if (original) Object.defineProperty(window, name, original);
            else Reflect.deleteProperty(window, name);
          });
        });

        function favourite(openEnded: boolean) {
          return new AacChoiceBoard({
            question: 'Who is your friend?',
            sentenceFrame: 'My friend is ___.',
            choices: [new AacChoiceField({ label: 'a dog' })],
            openEnded,
          });
        }

        // Longer than the ding that plays before the answer is read.
        const afterTheDing = () =>
          new Promise((resolve) => setTimeout(resolve, 700));

        test('picking a choice never sends typed words to it', async function (assert) {
          const board = favourite(true);
          await render(
            <template><ChoiceBoardPlayer @board={{board}} /></template>,
          );
          await fillIn('[data-test-choice-board] textarea', 'Sam');
          await click('[data-test-choice="a dog"]');
          await afterTheDing();
          assert.strictEqual(
            text('[data-test-sentence]'),
            'My friend is Sam .',
            'the sentence holds the typed word',
          );
          assert.deepEqual(said, []);
        });

        test('a picked answer with nothing typed is still read', async function (assert) {
          const board = favourite(false);
          await render(
            <template><ChoiceBoardPlayer @board={{board}} /></template>,
          );
          await click('[data-test-choice="a dog"]');
          await waitUntil(() => said.length > 0);
          assert.deepEqual(said, ['My friend is a dog.']);
        });
      });
    });

    module('activity', function () {
      async function open(activity: AacActivity) {
        await renderCard(
          getService('loader-service').loader,
          activity,
          'isolated',
        );
      }

      function panelIsOpen() {
        return (
          document.querySelector<HTMLDialogElement>('[data-test-panel]')
            ?.open ?? false
        );
      }

      test('the grown-up panel opens without a press and hold, and gives focus back', async function (assert) {
        await open(song(['The *sun*'], [symbol('sun')]));
        let button = document.querySelector<HTMLElement>(
          '[data-test-grown-ups]',
        )!;

        await click(button, { detail: 1 });
        assert.false(panelIsOpen(), 'a tap does not open it');

        button.click();
        await waitUntil(panelIsOpen);
        assert.true(
          document
            .querySelector('[data-test-panel]')!
            .contains(document.activeElement),
          'focus moves into the panel',
        );

        await click('[data-test-panel-close]');
        await waitUntil(() => !panelIsOpen());
        assert.strictEqual(document.activeElement, button);
      });
    });
  });
}
