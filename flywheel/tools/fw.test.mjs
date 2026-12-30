// Runs fw.mjs against a fake realm: `node --test flywheel/tools/fw.test.mjs`.
// The fake answers as a realm does (operations at its root only, its root in a header) and logs
// every request, so these check what the CLI sends. It does not run the card operations.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFile } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

/* global process, URL */

const FW = fileURLToPath(new URL('./fw.mjs', import.meta.url));
const ROOT = 'https://realms.example/sam/launch/';
const NESTED = `${ROOT}flywheel-1a2b/flywheel/`;

const STUB = `
const fs = require('node:fs');
const world = JSON.parse(fs.readFileSync(process.env.FAKE_WORLD, 'utf8'));
const log = (entry) => fs.appendFileSync(process.env.FAKE_LOG, JSON.stringify(entry) + '\\n');
class ProfileManager {
  config = { activeProfile: 'me', profiles: { me: { realmServerUrl: world.root } } };
  saveConfig() {}
}
const reply = (status, body) =>
  new Response(JSON.stringify(body), { status, headers: { 'x-boxel-realm-url': world.root } });
class BoxelCLIClient {
  constructor(pm = new ProfileManager()) { this.pm = pm; }
  async authedFetch(url, init = {}) {
    if (init.method !== 'POST') return reply(world.cards.includes(url) ? 200 : 404, {});
    let entries = JSON.parse(init.body)['boxel:operations'];
    log({ url, entries });
    if (url !== world.root + '_operations') return reply(404, { errors: [{ title: 'Not found' }] });
    if (entries.some((e) => (world.refuse ?? []).includes(e['boxel:name'])))
      return reply(409, { errors: [{ title: 'Refused', detail: 'no such card' }] });
    return reply(200, { 'atomic:results': entries.map(() => ({ data: { id: world.root + 'PostDraft/new' } })) });
  }
  async search(realm, query) {
    log({ search: realm, query });
    let rows = world.rows?.[query.filter.on?.name ?? query.filter.type.name] ?? [];
    let status = query.filter.in?.status ?? (query.filter.eq?.status && [query.filter.eq.status]);
    if (status) rows = rows.filter((r) => status.includes(r.attributes.status));
    let { size, number } = query.page;
    return { ok: true, data: rows.slice(size * number, size * (number + 1)) };
  }
  async read(realm, path) { log({ read: realm + path }); return { ok: true, content: '{}' }; }
  async write(realm, path) { log({ write: realm + path }); return { ok: true }; }
}
module.exports = { BoxelCLIClient };
`;

function fw(args, { folder = NESTED, ...world } = {}) {
  let dir = mkdtempSync(join(tmpdir(), 'fw-'));
  let at = (name, content) => {
    writeFileSync(join(dir, name), content);
    return join(dir, name);
  };
  let env = {
    ...process.env,
    FW_REALM: folder,
    FW_BOXEL_CLI: at('api.cjs', STUB),
    FAKE_WORLD: at(
      'world.json',
      JSON.stringify({ root: ROOT, cards: [], ...world }),
    ),
    FAKE_LOG: at('log', ''),
  };
  delete env.FW_CODE;
  return new Promise((resolve) =>
    execFile(
      process.execPath,
      [FW, ...args],
      { env },
      (error, stdout, stderr) => {
        let log = readFileSync(env.FAKE_LOG, 'utf8')
          .split('\n')
          .filter(Boolean)
          .map((l) => JSON.parse(l));
        resolve({
          code: error?.code ?? 0,
          stdout,
          stderr,
          posts: log.filter((l) => l.entries),
          searches: log.filter((l) => l.search),
          raw: log.filter((l) => l.read || l.write),
        });
      },
    ),
  );
}
const names = (post) => post.entries.map((e) => e['boxel:name']);

test('an installed app: operations go to the realm root, cards resolve in either place', async () => {
  let made = await fw(['new-request', '--title', 'T', '--question', 'Q']);
  assert.equal(made.code, 0, made.stderr);
  assert.equal(made.posts[0].url, `${ROOT}_operations`);
  assert.equal(made.posts[0].entries[0].href, `${NESTED}FlywheelApp/home`);

  // An operation creates its card at the root; the sample cards came with the folder.
  let cards = [`${ROOT}ResearchRequest/new`, `${NESTED}ResearchRequest/sample`];
  let claims = await Promise.all(
    ['new', 'sample', cards[0]].map((id) => fw(['claim', id], { cards })),
  );
  assert.deepEqual(
    claims.map((r) => r.posts[0].entries[0].href),
    [cards[0], cards[1], cards[0]],
  );
});

test('an app that is the whole realm works as before', async () => {
  let r = await fw(['claim', 'r1'], { folder: ROOT });
  assert.equal(r.posts[0].url, `${ROOT}_operations`);
  assert.equal(r.posts[0].entries[0].href, `${ROOT}ResearchRequest/r1`);
});

test('ids are printed so they can be passed back', async () => {
  let rows = [
    `${ROOT}ResearchRequest/new`,
    `${NESTED}ResearchRequest/sample`,
  ].map((id) => ({ id, attributes: { status: 'Ready' } }));
  let r = await fw(['status'], { rows: { ResearchRequest: rows } });
  assert.deepEqual(JSON.parse(r.stdout).forGrok, [
    `${ROOT}ResearchRequest/new`,
    'ResearchRequest/sample',
  ]);
});

test('op runs agent operations and sends nothing for a person’s or a raw one', async () => {
  let allowed = await Promise.all(
    ['proposeDraft', 'revise', 'submit'].map((name) =>
      fw(['op', 'PostDraft/d', name, '{}']),
    ),
  );
  for (let r of allowed) assert.equal(r.posts.length, 1, r.stderr);

  let refused = await Promise.all(
    [
      'approve',
      'markPosted',
      'requestChanges',
      'drop',
      'accept',
      'skip',
      'applyChange',
      'update',
      'delete',
      'constructor',
    ].map((name) => fw(['op', 'PostDraft/d', name, '{}'])),
  );
  for (let r of refused) {
    assert.notEqual(r.code, 0);
    assert.match(r.stderr, /not an operation an agent runs/);
    assert.equal(r.posts.length, 0);
  }
});

test('draft links with operations only, and a failed link step is retried with fw link', async () => {
  let links = ['--conversation', 'c', '--play', 'p', '--evidence', '1,2'];
  let draft = [
    'draft',
    '--account',
    'a',
    '--text',
    'Hi',
    '--move',
    'M',
    ...links,
  ];
  let steps = ['linkConversation', 'linkPlay', 'addEvidence', 'addEvidence'];

  let ok = await fw(draft);
  assert.equal(ok.code, 0, ok.stderr);
  assert.deepEqual(ok.posts.map(names), [['proposeDraft'], steps]);
  assert.equal(ok.posts[0].entries[0].data.move, 'M');
  assert.equal(ok.raw.length, 0, 'no card is read or written whole');

  let failed = await fw(draft, { refuse: ['linkPlay'] });
  assert.notEqual(failed.code, 0);
  let retry = failed.stderr
    .match(/fw (link .*)/)[1]
    .trim()
    .split(' ');
  assert.deepEqual(retry, ['link', `${ROOT}PostDraft/new`, ...links]);

  let again = await fw(retry);
  assert.deepEqual(again.posts.map(names), [steps]);
});

test('rendered records the file through the operation', async () => {
  let r = await fw(['rendered', 'm', '--url', 'https://files.example/m.mp4']);
  assert.deepEqual(names(r.posts[0]), ['markReady']);
  assert.equal(r.posts[0].entries[0].data.url, 'https://files.example/m.mp4');
  assert.equal(r.raw.length, 0);
});

test('status finds a request behind a page of finished ones, and one on page two', async () => {
  let many = (n, status) =>
    Array.from({ length: n }, (_, i) => ({
      id: `${NESTED}ResearchRequest/${status}-${i}`,
      attributes: { status },
    }));
  let rows = [
    ...many(100, 'Interpreted'),
    ...many(100, 'Claimed'),
    ...many(1, 'Ready'),
  ];
  let r = await fw(['status'], { rows: { ResearchRequest: rows } });
  assert.deepEqual(JSON.parse(r.stdout).forGrok, ['ResearchRequest/Ready-0']);
  assert.equal(r.searches[0].search, ROOT);
});
