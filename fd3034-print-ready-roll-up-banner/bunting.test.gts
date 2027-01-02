import { fillIn, find } from '@ember/test-helpers';
import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import { renderField } from '../tests/helpers/field-test-helpers';

import { paperColour, printSvg, withPngDpi } from './bunting';
import { LengthField } from './length';

// A 610 × 1830 mm layout in a file with 5 mm of bleed, one unit per mm.
const ARTWORK =
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="-5 -5 620 1840"><rect width="610" height="1830" fill="#fff"/></svg>';
const ART = { artW: 610, artH: 1830, bg: '#abcdef' };

const parse = (svg: string) =>
  new DOMParser().parseFromString(svg, 'image/svg+xml').documentElement;

export function runTests() {
  module('Rendering | Print-ready roll-up banner', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    test('the SVG is the size of the print, with the artwork fitted in it', function (assert) {
      let page = parse(
        printSvg(ARTWORK, { ...ART, outW: 800, outH: 2000, bleed: 0 }),
      );
      assert.strictEqual(page.getAttribute('width'), '800mm');
      assert.strictEqual(page.getAttribute('height'), '2000mm');
      assert.strictEqual(page.getAttribute('viewBox'), '0 0 800 2000');
      assert.strictEqual(
        page.firstElementChild?.getAttribute('fill'),
        '#abcdef',
      );
      let art = page.lastElementChild!;
      assert.strictEqual(art.getAttribute('viewBox'), '0 0 610 1830');
      assert.strictEqual(
        art.getAttribute('preserveAspectRatio'),
        'xMidYMid meet',
      );

      let withBleed = parse(
        printSvg(ARTWORK, { ...ART, outW: 619.6, outH: 1838.8, bleed: 5 }),
      );
      assert.strictEqual(withBleed.getAttribute('width'), '619.6mm');
      assert.strictEqual(withBleed.getAttribute('height'), '1838.8mm');
      assert.strictEqual(
        withBleed.lastElementChild!.getAttribute('viewBox'),
        '-5 -5 620 1840',
      );
    });

    test('a mark placed by percentage stays where the artwork has it', function (assert) {
      let marked =
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 620 1840"><rect width="620" height="1840" fill="#fff"/><circle cx="50%" cy="50%" r="10"/></svg>';
      let page = parse(
        printSvg(marked, { ...ART, outW: 610, outH: 1830, bleed: 0 }),
      );
      document.body.append(page);
      try {
        let centre = (el: Element) => {
          let box = el.getBoundingClientRect();
          return [box.x + box.width / 2, box.y + box.height / 2];
        };
        let [pageX, pageY] = centre(page);
        let [markX, markY] = centre(page.querySelector('circle')!);
        assert.true(Math.abs(markX! - pageX!) < 1, `${markX} is ${pageX}`);
        assert.true(Math.abs(markY! - pageY!) < 1, `${markY} is ${pageY}`);
      } finally {
        page.remove();
      }
    });

    test('spaces around the viewBox change nothing, and a bad one is refused', function (assert) {
      let print = { ...ART, outW: 610, outH: 1830, bleed: 0 };
      let cutOf = (svg: string) =>
        parse(printSvg(svg, print)).lastElementChild!.getAttribute('viewBox');
      let spaced = ARTWORK.replace('"-5 -5 620 1840"', '" -5 -5 620 1840 "');
      assert.strictEqual(cutOf(spaced), cutOf(ARTWORK));
      for (let bad of ['', '0 0 620', '0 0 0 1840']) {
        assert.throws(
          () => cutOf(ARTWORK.replace('-5 -5 620 1840', bad)),
          /no viewBox/,
          `"${bad}"`,
        );
      }
    });

    test('artwork with no background leaves the PNG clear around it', function (assert) {
      let corner = (fill: string | null) => {
        let ctx = document.createElement('canvas').getContext('2d')!;
        ctx.fillStyle = paperColour(fill);
        ctx.fillRect(0, 0, 1, 1);
        return [...ctx.getImageData(0, 0, 1, 1).data];
      };
      assert.strictEqual(corner('none')[3], 0, 'clear, not black');
      assert.deepEqual(corner('#abcdef'), [171, 205, 239, 255]);
      assert.deepEqual(corner('url(#fade)'), [255, 255, 255, 255]);
      assert.deepEqual(corner(null), [255, 255, 255, 255]);
    });

    test('the PNG says its dpi and still decodes', async function (assert) {
      let canvas = document.createElement('canvas');
      canvas.width = 4;
      canvas.height = 2;
      let blob = await new Promise<Blob>((resolve) =>
        canvas.toBlob((b) => resolve(b!), 'image/png'),
      );
      let png = withPngDpi(new Uint8Array(await blob.arrayBuffer()), 150);
      let view = new DataView(png.buffer);
      assert.strictEqual(
        new TextDecoder().decode(png.subarray(37, 41)),
        'pHYs',
      );
      assert.strictEqual(view.getUint32(41), 5906, '150 dpi in px per metre');
      assert.strictEqual(view.getUint32(45), 5906);
      assert.strictEqual(png[49], 1, 'the unit is the metre');
      let bitmap = await createImageBitmap(
        new Blob([png], { type: 'image/png' }),
      );
      assert.deepEqual([bitmap.width, bitmap.height], [4, 2]);
    });

    test('changing the unit there and back keeps the exact length', async function (assert) {
      let length = new LengthField({ value: 6, unit: 'ft' });
      await renderField(LengthField, length, 'edit');
      let unit = '[data-test-field-container] select';
      let amount = () =>
        (find('[data-test-field-container] input') as HTMLInputElement).value;
      await fillIn(unit, 'mm');
      assert.strictEqual(amount(), '1829', 'shown rounded');
      await fillIn(unit, 'ft');
      assert.strictEqual(amount(), '6');
      await fillIn(unit, 'cm');
      assert.strictEqual(amount(), '182.9');
      await fillIn(unit, 'ft');
      assert.strictEqual(amount(), '6', 'no rounding was stored');
    });
  });
}
