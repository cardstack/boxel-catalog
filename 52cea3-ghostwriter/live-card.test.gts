import { render, waitUntil } from '@ember/test-helpers';
import { tracked } from '@glimmer/tracking';
import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';
import { CardDef, Component } from '@cardstack/base/card-api';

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

class Editor {
  @tracked source = '';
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
  });
}
