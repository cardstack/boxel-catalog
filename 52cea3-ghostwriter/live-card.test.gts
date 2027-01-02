import { render, waitUntil } from '@ember/test-helpers';
import { tracked } from '@glimmer/tracking';
import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';
import {
  CardDef,
  Component,
  contains,
  field,
  StringField,
} from '@cardstack/base/card-api';

import { compileWith, LiveCard } from './live-card';

// The real compiler is downloaded, so these stand one in for it: each source
// becomes a card showing that text, except BROKEN, which doesn't compile.
function cardShowing(text: string) {
  return class Shown extends CardDef {
    static isolated = class extends Component<typeof this> {
      <template>{{text}}</template>
    };
  };
}
function compile(source: string) {
  if (source === 'BROKEN') throw new Error('Parse Error at card.gts:7:2');
  return `exports.Shown = globalThis.__cardShowing(${JSON.stringify(source)});`;
}

// A card with a value of its own, as the linked Preview card has.
class Named extends CardDef {
  @field name = contains(StringField);
  static isolated = class extends Component<typeof this> {
    <template>{{@model.name}}</template>
  };
}

class Editor {
  @tracked source = '';
  @tracked like: CardDef | undefined;
}
const shown = () =>
  document.querySelector('[data-ots-live]')?.textContent?.trim() ?? '';
const problem = () =>
  document.querySelector('[data-ots-problem]')?.textContent?.trim() ?? '';

export function runTests() {
  module('Rendering | Ghostwriter live card', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    let restore: () => void;
    hooks.beforeEach(() => {
      restore = compileWith(compile);
      (globalThis as any).__cardShowing = cardShowing;
    });
    hooks.afterEach(() => {
      restore();
      delete (globalThis as any).__cardShowing;
    });

    test('the card re-renders when its code changes', async function (assert) {
      const editor = new Editor();
      editor.source = 'first';
      await render(<template><LiveCard @source={{editor.source}} /></template>);
      await waitUntil(() => shown() === 'first', { timeout: 4000 });

      editor.source = 'second';
      await waitUntil(() => shown() === 'second', { timeout: 4000 });
      assert.strictEqual(problem(), '', 'nothing is wrong');
    });

    test('code that doesn’t compile keeps the last version', async function (assert) {
      const editor = new Editor();
      editor.source = 'works';
      await render(<template><LiveCard @source={{editor.source}} /></template>);
      await waitUntil(() => shown() === 'works', { timeout: 4000 });

      editor.source = 'BROKEN';
      await waitUntil(() => problem(), { timeout: 4000 });
      assert.strictEqual(problem(), 'Line 7 doesn’t compile yet.');
      assert.strictEqual(shown(), 'works', 'the last version stays');

      editor.source = 'fixed';
      await waitUntil(() => shown() === 'fixed', { timeout: 4000 });
      assert.strictEqual(problem(), '', 'the message goes once it compiles');
    });

    test('linking another card shows its values', async function (assert) {
      restore();
      restore = compileWith(() => 'exports.Named = globalThis.__Named;');
      (globalThis as any).__Named = Named;
      const editor = new Editor();
      editor.source = 'same code';
      editor.like = new Named({ name: 'card A' });
      await render(
        <template>
          <LiveCard @source={{editor.source}} @like={{editor.like}} />
        </template>,
      );
      await waitUntil(() => shown() === 'card A', { timeout: 4000 });

      editor.like = new Named({ name: 'card B' });
      await waitUntil(() => shown() === 'card B', { timeout: 4000 });
      assert.strictEqual(problem(), '', 'nothing is wrong');
      delete (globalThis as any).__Named;
    });

    test('a module the code only mentions doesn’t stop the card', async function (assert) {
      restore();
      restore = compileWith(
        (source) => `// require("./removed-helper")\n${compile(source)}`,
      );
      await render(<template><LiveCard @source='draws' /></template>);
      await waitUntil(() => shown() === 'draws', { timeout: 4000 });
      assert.strictEqual(problem(), '', 'nothing is wrong');
    });
  });
}
