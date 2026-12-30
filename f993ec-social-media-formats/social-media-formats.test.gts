import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { renderCard } from '@cardstack/host/tests/helpers/render-component';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import {
  ContentStyle,
  ResearchNotes,
  hasResearchNotes,
  lengthLabelFor,
} from './content-style';
import { VisualFormat, aspectFor, exportSizeFor } from './visual-format';

import { getLoader } from '../tests/helpers/field-test-helpers';

export function runTests() {
  module('Unit | social media formats', function () {
    test('export size puts the short side at 1080', function (assert) {
      assert.strictEqual(exportSizeFor('16:9'), '1920 × 1080');
      assert.strictEqual(exportSizeFor('9:16'), '1080 × 1920');
      assert.strictEqual(exportSizeFor('4:5'), '1080 × 1350');
      assert.strictEqual(exportSizeFor('1:1'), '1080 × 1080');
      assert.strictEqual(exportSizeFor(' 16 : 9 '), '1920 × 1080');
    });

    test('export size is empty without a usable ratio', function (assert) {
      for (let ratio of ['', null, undefined, '16x9', '16:', ':9', '0:9']) {
        assert.strictEqual(exportSizeFor(ratio), undefined, String(ratio));
      }
    });

    test('a medium with no picture has no aspect ratio', function (assert) {
      for (let medium of ['Text post', 'Poll', 'Article']) {
        assert.strictEqual(aspectFor(medium, '9:16'), undefined, medium);
      }
      for (let medium of ['Reel', 'Video post', 'Image post', undefined]) {
        assert.strictEqual(aspectFor(medium, '9:16'), '9:16', String(medium));
      }
      assert.strictEqual(aspectFor('Reel', undefined), undefined);
      assert.strictEqual(aspectFor('Reel', ''), undefined);
    });

    test('length label covers each combination of bounds', function (assert) {
      assert.strictEqual(lengthLabelFor(20, 30), '20–30 s');
      assert.strictEqual(lengthLabelFor(45, 45), '45 s');
      assert.strictEqual(lengthLabelFor(8, undefined), '8 s+');
      assert.strictEqual(lengthLabelFor(null, 60), 'up to 60 s');
      assert.strictEqual(lengthLabelFor(undefined, undefined), undefined);
      assert.strictEqual(lengthLabelFor(0, 15), '0–15 s');
    });

    test('any single research field counts as research', function (assert) {
      let alone: Record<string, unknown> = {
        checkedOn: new Date('2026-12-01'),
        saturation: 'Low',
        momentum: 'Rising',
        confidence: 'High',
        effort: 'Medium',
        evidence: 'Three accounts tried it.',
        fit: 'Suits demos.',
        caveats: 'Needs a face on camera.',
      };
      for (let [name, value] of Object.entries(alone)) {
        assert.true(hasResearchNotes({ [name]: value }), name);
      }
      assert.false(hasResearchNotes({}), 'an empty record');
      assert.false(hasResearchNotes(undefined), 'no record');
      assert.false(hasResearchNotes({ evidence: '', fit: null }), 'blanks');
    });
  });

  module('Rendering | social media formats', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    test('a format switched to a medium with no picture drops its stale ratio', async function (assert) {
      let reel = new VisualFormat({
        channel: 'Instagram',
        medium: 'Reel',
        aspect: '9:16',
      });
      assert.strictEqual(reel.exportSize, '1080 × 1920');
      assert.strictEqual(reel.cardTitle, 'Instagram · Reel · 9:16');

      let article = new VisualFormat({
        channel: 'LinkedIn',
        medium: 'Article',
        aspect: '9:16',
      });
      assert.strictEqual(article.frameAspect, undefined);
      assert.strictEqual(article.exportSize, undefined);
      assert.strictEqual(article.cardTitle, 'LinkedIn · Article');

      await renderCard(getLoader(), article, 'isolated');
      assert.dom('[data-test-format-aspect]').hasText('None (not a picture)');
      assert.dom('[data-test-format-export-size]').hasText('—');
    });

    test('the research section shows for a style with only a momentum', async function (assert) {
      let style = new ContentStyle({
        styleName: 'Supercut',
        research: new ResearchNotes({ momentum: 'Rising' }),
      });
      await renderCard(getLoader(), style, 'isolated');
      assert.dom('[data-test-style-research]').exists();

      let bare = new ContentStyle({ styleName: 'POV' });
      await renderCard(getLoader(), bare, 'isolated');
      assert.dom('[data-test-style-research]').doesNotExist();
    });
  });
}
