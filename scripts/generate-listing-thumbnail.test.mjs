import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  symlinkSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

import { parse, plan } from './generate-listing-thumbnail.mjs';

// A realm with one screenshot and a thumbnails folder, beside a folder that
// is not part of it.
function realm() {
  let base = realpathSync(mkdtempSync(join(tmpdir(), 'listing-thumbnail-')));
  let root = join(base, 'realm');
  mkdirSync(join(root, 'ComponentListing/Screenshots'), { recursive: true });
  mkdirSync(join(root, 'ComponentListing/ListingThumbnails'));
  mkdirSync(join(base, 'outside'));
  writeFileSync(join(root, 'ComponentListing/Screenshots/shot.png'), '');
  writeFileSync(join(base, 'outside/secret.png'), '');
  return { base, root };
}

function listing(root, { type = 'ComponentListing', image, thumbnail } = {}) {
  let path = join(root, 'ComponentListing/thing.json');
  writeFileSync(
    path,
    JSON.stringify({
      data: {
        meta: { adoptsFrom: { name: type } },
        attributes: { name: 'Thing', summary: 'Does a thing.' },
        relationships: {
          'images.0': { links: { self: image ?? './Screenshots/shot.png' } },
          'cardInfo.cardThumbnail': {
            links: { self: thumbnail ?? './ListingThumbnails/thing.webp' },
          },
        },
      },
    }),
  );
  return path;
}

test('resolves the screenshot and the thumbnail from the listing', () => {
  let { root } = realm();
  let p = plan(listing(root), undefined, root);
  assert.equal(
    p.screenshot,
    join(root, 'ComponentListing/Screenshots/shot.png'),
  );
  assert.equal(
    p.thumbnail,
    join(root, 'ComponentListing/ListingThumbnails/thing.webp'),
  );
  assert.match(p.prompt, /"Thing", a UI component\. Does a thing\./);
  assert.match(p.prompt, /For this one: keep exactly the content/);
  assert.match(
    plan(listing(root), 'zoom in', root).prompt,
    /For this one: zoom in$/,
  );
});

test('refuses a listing type it has no prompt for', () => {
  let { root } = realm();
  assert.throws(
    () => plan(listing(root, { type: 'ThemeListing' }), undefined, root),
    /no thumbnail prompt for a ThemeListing/,
  );
});

test('refuses a thumbnail link that is not a .webp', () => {
  let { root } = realm();
  assert.throws(
    () =>
      plan(
        listing(root, { thumbnail: './ListingThumbnails/thing.png' }),
        undefined,
        root,
      ),
    /must link a \.webp/,
  );
});

test('refuses a screenshot outside the realm', () => {
  let { base, root } = realm();
  for (let image of [
    join(base, 'outside/secret.png'),
    '../../outside/secret.png',
  ]) {
    assert.throws(
      () => plan(listing(root, { image }), undefined, root),
      /the screenshot is outside the realm/,
    );
  }
  symlinkSync(
    join(base, 'outside/secret.png'),
    join(root, 'ComponentListing/Screenshots/link.png'),
  );
  assert.throws(
    () =>
      plan(listing(root, { image: './Screenshots/link.png' }), undefined, root),
    /the screenshot is outside the realm/,
  );
});

test('refuses a thumbnail outside the realm, or in a folder that is missing', () => {
  let { base, root } = realm();
  assert.throws(
    () =>
      plan(
        listing(root, { thumbnail: '../../outside/thing.webp' }),
        undefined,
        root,
      ),
    /the thumbnail's folder is outside the realm/,
  );
  assert.throws(
    () =>
      plan(
        listing(root, { thumbnail: './Missing/thing.webp' }),
        undefined,
        root,
      ),
    /the thumbnail's folder doesn't exist/,
  );
  // A symlink out of the realm, whether or not its target exists yet.
  for (let target of ['outside/secret.png', 'outside/new.webp']) {
    let name = `${target.length}.webp`;
    symlinkSync(
      join(base, target),
      join(root, 'ComponentListing/ListingThumbnails', name),
    );
    assert.throws(
      () =>
        plan(
          listing(root, { thumbnail: `./ListingThumbnails/${name}` }),
          undefined,
          root,
        ),
      /the thumbnail (is outside the realm|doesn't exist)/,
    );
  }
});

test('refuses a .webp thumbnail link that resolves to another kind of file', () => {
  let { root } = realm();
  let target = join(root, 'ComponentListing/other.json');
  writeFileSync(target, '{"keep":true}');
  symlinkSync(
    target,
    join(root, 'ComponentListing/ListingThumbnails/thing.webp'),
  );
  assert.throws(() => plan(listing(root), undefined, root), /is not a \.webp/);
  assert.equal(readFileSync(target, 'utf8'), '{"keep":true}');
});

test('refuses a screenshot that is not an image', () => {
  let { root } = realm();
  writeFileSync(join(root, 'ComponentListing/notes.json'), '{}');
  symlinkSync(
    join(root, 'ComponentListing/notes.json'),
    join(root, 'ComponentListing/Screenshots/link.png'),
  );
  for (let image of ['./notes.json', './Screenshots/link.png']) {
    assert.throws(
      () => plan(listing(root, { image }), undefined, root),
      /the screenshot is not a PNG, JPEG or WebP/,
    );
  }
});

test('parses the listings, --note and --dry-run', () => {
  assert.deepEqual(
    parse(['a.json', '--note', 'zoom in', 'b.json', '--dry-run']),
    {
      listings: ['a.json', 'b.json'],
      note: 'zoom in',
      dryRun: true,
    },
  );
  assert.deepEqual(parse(['a.json', '--note=zoom in']), {
    listings: ['a.json'],
    note: 'zoom in',
    dryRun: false,
  });
});

test('refuses an unknown option, a --note with no text, and no listing', () => {
  assert.throws(() => parse(['a.json', '--dryrun']), /Unknown option/);
  assert.throws(() => parse(['a.json', '--note']), /argument missing/);
  assert.throws(() => parse(['--dry-run']), /usage:/);
});
