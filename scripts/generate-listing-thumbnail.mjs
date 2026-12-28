// Generates a listing's catalog thumbnail with GPT Image 2.6 from the
// listing's first screenshot (`images.0`), and writes it as an 800×600 WebP
// to the file the listing's `cardInfo.cardThumbnail` links. The result is a
// redraw of the screenshot in the catalog's house style, not a capture: look
// at it before committing, and re-run with --note to steer a miss.
//
// Usage, from the realm's root:
//   node scripts/generate-listing-thumbnail.mjs <listing.json>... [--note "<steer>"] [--dry-run]
//
// Needs OPENROUTER_API_KEY in the environment and `cwebp` on the PATH.
// --dry-run prints each listing's paths and prompt and calls nothing.
// The screenshot is uploaded to the image service and the thumbnail is
// overwritten, so both must be files inside the realm, symlinks followed.
// Theme listings have no screenshot and aren't handled.

import { execFileSync } from 'node:child_process';
import {
  lstatSync,
  mkdtempSync,
  readFileSync,
  realpathSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, dirname, extname, join, resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';

// Every thumbnail in the catalog comes from this one model, so the set reads
// as one series. Change it here, and regenerate the set, to move to another.
const MODEL = 'openai/gpt-image-2.6-sunburst';

const HOUSE_STYLE = (
  panel,
) => `Fixed house style, identical on every thumbnail in the set:
- Background: deep indigo (#1b1340) with a soft violet (#6638ff) glow top-left and a faint teal (#00ffba) glow bottom-right. Nothing else in the background.
- ${panel}
- Big and legible at 350 px wide: few elements, generous size, crisp vector-clean UI rendering.
- No title or caption outside the panel, no logo, no watermark, no device frame, no hands, no people (unless the subject itself shows a photo).
- Any text inside the panel is short, real, correctly spelled English.`;

const COMPONENT = (
  name,
  summary,
) => `Create a 4:3 landscape thumbnail for a tile in a software component catalog.

Subject: "${name}", a UI component. ${summary}

The attached image is a screenshot of the real component's demo page. Show the real component from it,
in use and filled with realistic data, in its most appealing state. Keep its actual look (shapes, controls,
typeface feel) and do not invent features it doesn't have. Drop the demo page's chrome: no example header,
no description paragraph, no code block, and no "Interactive" / "Preview" / "Configured" section boxes or their labels.
Show one hero instance of the component, very large, plus at most one or two smaller variations of it if that
makes the picture richer. Compose it like a product hero shot, not a documentation page.

${HOUSE_STYLE('One white rounded panel (large corner radius, soft drop shadow), centered, straight on with no tilt, filling about 70% of the width, with equal padding all round. The component sits large inside it.')}`;

const CARD = (
  name,
  summary,
) => `Create a 4:3 landscape thumbnail for a tile in a software app catalog.

Subject: "${name}", an interactive card (a small app). ${summary}

The attached image is a screenshot of the real card. Redraw that same card, in use and filled with realistic data,
in its most appealing state. Keep its actual layout, colours, controls and typeface feel, and do not invent features
it doesn't have. Simplify: keep the most recognisable region of the card, with fewer and larger elements, so it reads
at a glance. Drop any browser or host-app chrome around the card. Compose it like a product hero shot.

${HOUSE_STYLE("One rounded panel (large corner radius, soft drop shadow), centered, straight on with no tilt, filling about 78% of the width, with equal padding all round. The panel is the card itself, in the card's own background colour.")}`;

// The default steer. Without it the model fills the picture with things the
// summary mentions but the screenshot doesn't show.
const FAITHFUL =
  'keep exactly the content of the screenshot: the same title, headings, rows, labels, values and currency symbols. Do not add rows, sections, banners, status icons or anything from a second example, and do not rename anything. You may drop the least important rows or regions to make what remains larger.';

const PROMPTS = {
  ComponentListing: COMPONENT,
  FieldListing: COMPONENT,
  CardListing: CARD,
  AppListing: CARD,
};

const USAGE =
  'usage: node scripts/generate-listing-thumbnail.mjs <listing.json>... [--note "<steer>"] [--dry-run]';

// Unknown options throw, so a typo such as --dryrun can't run for real.
export function parse(args) {
  let { values, positionals } = parseArgs({
    args,
    options: { note: { type: 'string' }, 'dry-run': { type: 'boolean' } },
    allowPositionals: true,
  });
  if (!positionals.length) {
    throw new Error(USAGE);
  }
  return {
    listings: positionals,
    note: values.note,
    dryRun: values['dry-run'] ?? false,
  };
}

// The real path of `path`, which must exist and sit inside `root`.
function inside(root, path, what) {
  let real;
  try {
    real = realpathSync(path);
  } catch {
    throw new Error(`${what} doesn't exist: ${path}`);
  }
  if (!real.startsWith(realpathSync(root) + sep)) {
    throw new Error(`${what} is outside the realm: ${path}`);
  }
  return real;
}

export function plan(listingPath, note, root = process.cwd()) {
  let { data } = JSON.parse(readFileSync(listingPath, 'utf8'));
  let type = data.meta.adoptsFrom.name;
  let prompt = PROMPTS[type];
  if (!prompt) {
    throw new Error(`${listingPath}: no thumbnail prompt for a ${type}`);
  }
  let link = (key) => {
    let target = data.relationships?.[key]?.links?.self;
    if (!target) {
      throw new Error(`${listingPath}: the listing has no ${key} link`);
    }
    return resolve(dirname(listingPath), target);
  };
  let thumbnail = link('cardInfo.cardThumbnail');
  if (extname(thumbnail) !== '.webp') {
    throw new Error(`${listingPath}: cardInfo.cardThumbnail must link a .webp`);
  }
  // The folder must exist; the file may not yet. An existing file is
  // followed too, in case it is a symlink out of the realm. A dangling
  // symlink is refused: writing through it would create its target.
  thumbnail = join(
    inside(root, dirname(thumbnail), `${listingPath}: the thumbnail's folder`),
    basename(thumbnail),
  );
  if (lstatSync(thumbnail, { throwIfNoEntry: false })) {
    thumbnail = inside(root, thumbnail, `${listingPath}: the thumbnail`);
    // A .webp symlink to another kind of file would have it overwritten.
    if (extname(thumbnail) !== '.webp') {
      throw new Error(
        `${listingPath}: the thumbnail resolves to ${thumbnail}, which is not a .webp`,
      );
    }
  }
  let screenshot = inside(
    root,
    link('images.0'),
    `${listingPath}: the screenshot`,
  );
  // Only an image is uploaded, whatever the listing links.
  if (!/^\.(png|jpe?g|webp)$/.test(extname(screenshot))) {
    throw new Error(
      `${listingPath}: the screenshot is not a PNG, JPEG or WebP: ${screenshot}`,
    );
  }
  let { name, summary } = data.attributes;
  return {
    screenshot,
    thumbnail,
    prompt: `${prompt(name, (summary ?? '').slice(0, 600))}\n\nFor this one: ${note ?? FAITHFUL}`,
  };
}

async function generate({ screenshot, thumbnail, prompt }) {
  let type = extname(screenshot).slice(1).replace('jpg', 'jpeg');
  let response = await fetch('https://openrouter.ai/api/v1/images', {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${process.env.OPENROUTER_API_KEY}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      model: MODEL,
      prompt,
      aspect_ratio: '4:3',
      output_format: 'png',
      input_references: [
        {
          type: 'image_url',
          image_url: {
            url: `data:image/${type};base64,${readFileSync(screenshot).toString('base64')}`,
          },
        },
      ],
    }),
  });
  if (!response.ok) {
    throw new Error(
      `${response.status} ${(await response.text()).slice(0, 400)}`,
    );
  }
  let result = await response.json();
  let png = join(mkdtempSync(join(tmpdir(), 'listing-thumbnail-')), 'out.png');
  writeFileSync(png, Buffer.from(result.data[0].b64_json, 'base64'));
  try {
    execFileSync('cwebp', [
      '-quiet',
      '-q',
      '82',
      '-resize',
      '800',
      '600',
      png,
      '-o',
      thumbnail,
    ]);
  } catch (e) {
    throw new Error(`cwebp failed (${e.message}); the PNG is kept at ${png}`);
  }
  return result.usage?.cost;
}

async function main() {
  // Everything that can be wrong is found here, before any image is paid for.
  let { listings, note, dryRun } = parse(process.argv.slice(2));
  let plans = listings.map((listing) => plan(listing, note));
  if (dryRun) {
    for (let p of plans) {
      console.log(`${p.screenshot}\n-> ${p.thumbnail}\n${p.prompt}\n`);
    }
    return;
  }
  if (!process.env.OPENROUTER_API_KEY) {
    throw new Error('OPENROUTER_API_KEY is not set');
  }
  try {
    execFileSync('cwebp', ['-version'], { stdio: 'ignore' });
  } catch {
    throw new Error('cwebp is not on the PATH');
  }
  let results = await Promise.allSettled(plans.map(generate));
  results.forEach((r, i) =>
    r.status === 'fulfilled'
      ? console.log(`ok   ${plans[i].thumbnail}  cost=$${r.value}`)
      : console.error(`FAIL ${plans[i].thumbnail}: ${r.reason.message}`),
  );
  if (results.some((r) => r.status === 'rejected')) {
    process.exitCode = 1;
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  main().catch((e) => {
    console.error(e.message);
    process.exit(1);
  });
}
