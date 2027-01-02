#!/usr/bin/env node
// fw: the Flywheel command line for agents (and people). Every write is a card operation, the
// same one the app's buttons call, so the realm checks it the same way. It sends the operations in
// AGENT_OPS and no others. That guards against a mistake, not against the account it acts as: see
// the README for what does.
//
//   node fw.mjs status --realm <url of the folder holding FlywheelApp/home>   # or FW_REALM=<url>
//   node fw.mjs help
//
// Auth is the Boxel CLI's: it acts as the CLI's active profile, or --profile <id> without
// switching the machine-wide one. Needs @cardstack/boxel-cli installed (local or global).
// Nothing here can post to X. Agents never run `approve` or `posted`; a person does that in the app.
import { createRequire } from 'node:module';
import { execSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';

/* global process, console, URL, Buffer */

const CARD = 'application/vnd.card+json';
const OPS = 'application/vnd.api+json;ext="https://boxel.ai/ext/operations"';
const argv = process.argv.slice(2);
const flags = {};
const pos = [];
for (let i = 0; i < argv.length; i++) {
  let a = argv[i];
  if (a.startsWith('--')) {
    let k = a.slice(2);
    let v = argv[i + 1] && !argv[i + 1].startsWith('--') ? argv[++i] : true;
    flags[k] = v;
  } else pos.push(a);
}
const realmFlag = flags.realm ?? process.env.FW_REALM;
if (!realmFlag || realmFlag === true) {
  console.error(
    'fw: pass --realm <url> (or set FW_REALM): the folder that holds FlywheelApp/home',
  );
  process.exit(2);
}
// The app's folder: the realm itself, or the folder inside it that an install made.
const FOLDER = String(realmFlag).replace(/\/?$/, '/');
// Where the card definitions live. They sit beside the cards unless --code / FW_CODE says otherwise.
const CODE = String(flags.code ?? process.env.FW_CODE ?? FOLDER).replace(
  /\/?$/,
  '/',
);
const APP = FOLDER + 'FlywheelApp/home';

function loadCli() {
  let candidates = [];
  for (let dir = process.cwd(); ; dir = path.dirname(dir)) {
    candidates.push(
      path.join(dir, 'node_modules/@cardstack/boxel-cli/dist/api.js'),
    );
    if (dir === path.dirname(dir)) break;
  }
  try {
    candidates.push(
      path.join(
        execSync('npm root -g', { encoding: 'utf8' }).trim(),
        '@cardstack/boxel-cli/dist/api.js',
      ),
    );
  } catch {
    // not installed globally through npm; try the next place
  }
  // Volta keeps global packages outside `npm root -g`.
  let volta = process.env.VOLTA_HOME ?? path.join(os.homedir(), '.volta');
  candidates.push(
    path.join(
      volta,
      'tools/image/packages/@cardstack/boxel-cli/lib/node_modules/@cardstack/boxel-cli/dist/api.js',
    ),
  );
  if (process.env.FW_BOXEL_CLI) candidates.unshift(process.env.FW_BOXEL_CLI);
  let found = candidates.find((f) => fs.existsSync(f));
  if (!found)
    throw new Error(
      'Install @cardstack/boxel-cli (npm i -g @cardstack/boxel-cli) and sign in with `boxel profile add`.',
    );
  return createRequire(found)(found);
}
const { BoxelCLIClient } = loadCli();
// Acts as --profile, else the active profile, else (when the active one lives on another server)
// the saved profile on this realm's server that holds a token for it or owns it (/<owner>/<realm>/). Never switches the
// machine-wide active profile.
function client() {
  let pm = new new BoxelCLIClient().pm.constructor();
  pm.saveConfig = () => {};
  let profiles = pm.config.profiles ?? {};
  let origin = (u) => {
    try {
      return new URL(u).origin;
    } catch {
      return null;
    }
  };
  let id = flags.profile;
  if (!id) {
    let active = pm.config.activeProfile;
    if (origin(profiles[active]?.realmServerUrl) === origin(FOLDER))
      return new BoxelCLIClient();
    let here = Object.keys(profiles).filter(
      (k) => origin(profiles[k].realmServerUrl) === origin(FOLDER),
    );
    let withToken = here.filter((k) =>
      Object.keys(profiles[k].realmTokens ?? {}).some((r) =>
        FOLDER.startsWith(r),
      ),
    );
    let owner = new URL(FOLDER).pathname.split('/')[1];
    let owners = here.filter(
      (k) => k.replace(/^@/, '').split(':')[0] === owner,
    );
    id =
      withToken.length === 1
        ? withToken[0]
        : owners.length === 1
          ? owners[0]
          : here.length === 1
            ? here[0]
            : null;
    if (!id)
      throw new Error(
        `The active Boxel profile (${active}) is on another server. Pass --profile <id> (one of: ${here.join(', ') || 'none; run boxel profile add'}).`,
      );
    console.error(
      `fw: acting as ${id} (the active profile is on another server)`,
    );
  }
  pm.config.activeProfile = id;
  return new BoxelCLIClient(pm);
}
const c = client();

// Operations and searches are answered at the realm's root, which every response from a realm names.
let rootFound;
const realmRoot = () =>
  (rootFound ??= (async () => {
    let r = await c.authedFetch(APP, { headers: { Accept: CARD } });
    let root = r.headers.get('x-boxel-realm-url');
    if (!root || !FOLDER.startsWith(root))
      throw new Error(`No realm answered for ${APP} (HTTP ${r.status}).`);
    return root;
  })());

const TYPE_DIR = {
  request: 'ResearchRequest',
  sample: 'PostSample',
  conversation: 'Conversation',
  read: 'Interpretation',
  play: 'Play',
  account: 'Account',
  media: 'MediaAsset',
  launch: 'Launch',
  engager: 'Engager',
  shipped: 'Shipped',
  creator: 'Creator',
  idea: 'Idea',
  draft: 'PostDraft',
  series: 'Series',
  format: 'Format',
};
// The URL of a card: "christse" → Account/christse when the context knows the type. An installed app
// has cards in two places, its own folder and the realm's root, where its operations create them.
async function card(type, v) {
  if (v == null || v === true) return undefined;
  let name = v.replace(/^\//, '').replace(/\.json$/, '');
  if (/^https?:/.test(name)) return name;
  let path = name.includes('/') ? name : `${TYPE_DIR[type]}/${name}`;
  let root = await realmRoot();
  if (root !== FOLDER) {
    for (let at of [FOLDER, root]) {
      let r = await c.authedFetch(at + path, { headers: { Accept: CARD } });
      if (r.ok) return at + path;
    }
  }
  return FOLDER + path;
}
// The operations an agent runs. Approving, posting, deciding ideas and planning the week are a
// person's, and the built-in update, create and delete would reach any field, so none are here.
const AGENT_OPS = new Set([
  // FlywheelApp
  'newRequest',
  'newConversation',
  'addIdea',
  'addShipped',
  'proposeDraft',
  // ResearchRequest
  'submit',
  'claim',
  'progress',
  'askClarification',
  'answerClarification',
  'recordSample',
  'recordReading',
  'recordEngager',
  'deliverPartial',
  'deliver',
  'fail',
  'writeInterpretation',
  'markInterpreted',
  // PostDraft
  'revise',
  'schedule',
  'linkConversation',
  'linkPlay',
  'linkIdea',
  'linkSeries',
  'linkFormat',
  // PostDraft, Conversation, Play, Interpretation, PostSample, Engager, Shipped, MediaAsset
  'addEvidence',
  'setVerdict',
  'cite',
  'keep',
  'ignore',
  'assess',
  'triage',
  'markReady',
]);
// The links `fw draft` and `fw link` set, each by its own operation.
const DRAFT_LINKS = {
  conversation: 'linkConversation',
  play: 'linkPlay',
  idea: 'linkIdea',
  series: 'linkSeries',
  format: 'linkFormat',
};
const text = (v, file) =>
  file ? fs.readFileSync(file, 'utf8') : v === true ? undefined : v;
const now = () => new Date().toISOString().replace(/\.\d+Z$/, 'Z');

async function ops(entries) {
  let r = await c.authedFetch((await realmRoot()) + '_operations', {
    method: 'POST',
    headers: { 'Content-Type': OPS, Accept: OPS },
    body: JSON.stringify({ 'boxel:operations': entries }),
  });
  let body = await r.text();
  let json;
  try {
    json = JSON.parse(body);
  } catch {
    json = body;
  }
  if (!r.ok) {
    let e = json?.errors?.[0];
    throw new Error(
      `${r.status} ${e?.title ?? ''} ${e?.detail ?? (typeof json === 'string' ? json.slice(0, 400) : JSON.stringify(json).slice(0, 400))}`.trim(),
    );
  }
  return json;
}
function invoke(href, name, data) {
  if (!AGENT_OPS.has(name))
    throw new Error(
      `"${name}" is not an operation an agent runs, so nothing was sent. If it is a person's step, they do it in the app.`,
    );
  return {
    op: 'invoke',
    'boxel:name': name,
    href,
    ...(data ? { data: clean(data) } : {}),
  };
}
const clean = (o) =>
  Object.fromEntries(
    Object.entries(o).map(([k, v]) => [k, v === undefined ? null : v]),
  );

/** Each link flag as [operation, payload]. */
async function draftLinks() {
  let links = [];
  for (let [type, op] of Object.entries(DRAFT_LINKS)) {
    let to = await card(type, flags[type]);
    if (to) links.push([op, { [type]: to }]);
  }
  for (let id of String(flags.evidence ?? '').split(','))
    if (id && id !== 'true')
      links.push(['addEvidence', { post: await card('sample', id) }]);
  return links;
}

/** Every match, a page at a time. `filter` maps a field to a value, or to a list of them. */
async function search(type, filter = {}, sort) {
  let mod = {
    ResearchRequest: 'research',
    PostSample: 'research',
    Conversation: 'research',
    Interpretation: 'research',
    Play: 'playbook',
    Account: 'network',
    Creator: 'network',
    Idea: 'plan',
    PostDraft: 'plan',
    Engager: 'research',
    PostReading: 'research',
    MediaAsset: 'craft',
    Launch: 'launch',
    Shipped: 'launch',
  }[type];
  let ref = { module: CODE + mod, name: type };
  let values = Object.values(filter);
  let q = {
    filter: values.length
      ? { on: ref, [values.some(Array.isArray) ? 'in' : 'eq']: filter }
      : { type: ref },
  };
  if (sort) q.sort = [{ on: ref, by: sort, direction: 'desc' }];
  let root = await realmRoot();
  let rows = [];
  for (let size = 100, number = 0; ; number++) {
    let r = await c.search(root, { ...q, page: { size, number } });
    if (!r?.ok || !Array.isArray(r.data))
      throw new Error(
        `search for ${type} failed: ${r?.status ?? ''} ${r?.error ?? ''}`.trim(),
      );
    rows.push(...r.data);
    if (r.data.length < size) break;
  }
  return rows.map((d) => ({ id: d.id.replace(FOLDER, ''), ...d.attributes }));
}
const out = (v) =>
  console.log(typeof v === 'string' ? v : JSON.stringify(v, null, 2));

const HELP = `fw — Flywheel CLI (app ${FOLDER})

Read
  fw status                                   what needs doing, by role
  fw list <requests|samples|conversations|drafts|ideas|plays|accounts|creators|reads> [--status S] [--json]
  fw get <path>                               a card's JSON, e.g. ResearchRequest/zeitgeist-sweep-2026-10-13

Grok (research, read-only on X; facts only, never interpretation)
  fw claim <request>
  fw progress <request> --calls N [--next ISO] [--notes "facts"]   (--calls: total used on this request so far)
  fw ask-back <request> --question "one specific question"
  fw deliver <request> --samples rows.json [--method ".."] [--coverage ".."] [--calls N] [--notes ".."] [--partial --next ISO]
  fw fail <request> --notes "error, HTTP status, what was tried"

Claude (interpretation and drafts)
  fw new-request --title ".." --question ".." [--priority High] [--kind Research|Sweep]
  fw read <request> --headline ".." --findings-file f.md [--recs-file r.md] --confidence Low|Medium|High
  fw tag <conversation> <sample>              add a post as evidence for a conversation
  fw cite <read> <sample>                     add a post to an interpretation's evidence
  fw rerank <conversation> --rank N --stage Emerging|Rising|Peak|Fading|Gone|Watch --note ".."
  fw new-conversation --name ".." --horizon Month|Week|Weekend|Day [--kind ..] [--rank N] [--stage ..] [--summary ..] [--angle ..]
  fw keep <sample> [--note ".."]   |   fw ignore <sample> [--note ".."]
  fw idea --quote ".." [--proposal ".."] [--source Claude|Ramble|Call|Note|Grok|Feed] [--from ".."] [--target ".."]
  fw draft --account christse --text-file post.txt [--title ..] [--shape Thread] [--at ISO]
           [--conversation slug] [--play slug] [--idea slug] [--series slug] [--move "Counter-thesis"]
           [--format slug] [--evidence id,id] [--media ".."] [--why ".."]
  fw link <draft> [--conversation slug] [--play slug] [--idea slug] [--series slug] [--format slug] [--evidence id,id]
  fw revise <draft> --text-file post.txt [--note "what changed"]
  fw schedule <draft> --at ISO
  fw ship-triage <shipped> [--skip] [--kind Feature|Technique|Demo|…] [--tier 1-3] [--summary ".."]   triage the Ship feed
  fw assess <engager> --as "Person|Unclear|Likely bot" [--note ".."]   your call on who engaged (Our posts)
  fw rendered <media> [--url <where the file lives>]   after rendering a queued asset (status shows forClaude.render)
  fw verdict <play> --verdict "Holds up|Challenged|Untested|Parked|Always on" [--note ".."]

Any agent operation
  fw op <path> <operation> ['{"json":"payload"}']
  One of: ${[...AGENT_OPS].join(', ')}

People only (never agents): approving, sending back, dropping or recording a post, deciding ideas, planning the week. Use the app.
A card is named by its slug, its path in the app's folder, or its URL, as fw prints it.
Options: --realm <url> (or FW_REALM), --profile <boxel profile id>.`;

const [cmd, a1, a2] = pos;
try {
  switch (cmd) {
    case undefined:
    case 'help':
      out(HELP);
      break;

    case 'status': {
      let [reqs, drafts, samples, ideas, media, cands] = await Promise.all([
        // Only what is still open: finished work is most of a long campaign.
        search('ResearchRequest', {
          status: [
            'Draft',
            'Ready',
            'Claimed',
            'Needs clarification',
            'Delivered',
          ],
        }),
        search('PostDraft', {
          status: ['Drafting', 'Needs review', 'Changes requested'],
        }),
        search('PostSample', { triage: 'New' }),
        search('Idea', { status: 'Heard' }),
        search('MediaAsset', { status: 'Rendering' }),
        search('Shipped', { status: 'Candidate' }),
      ]);
      let by = (xs, k) =>
        xs.reduce(
          (m, x) => ((m[x[k] ?? '—'] = (m[x[k] ?? '—'] ?? 0) + 1), m),
          {},
        );
      out({
        realm: FOLDER,
        requests: by(reqs, 'status'),
        forGrok: reqs
          .filter(
            (r) =>
              r.status === 'Ready' &&
              !(r.notBefore && new Date(r.notBefore) > new Date()),
          )
          .map((r) => r.id),
        scheduled: reqs
          .filter(
            (r) =>
              r.status === 'Ready' &&
              r.notBefore &&
              new Date(r.notBefore) > new Date(),
          )
          .map((r) => `${r.id} (not before ${r.notBefore})`),
        forClaude: {
          scope: reqs.filter((r) => r.status === 'Draft').map((r) => r.id),
          interpret: reqs
            .filter((r) => r.status === 'Delivered')
            .map((r) => r.id),
          answer: reqs
            .filter((r) => r.status === 'Needs clarification')
            .map((r) => r.id),
          newSamples: samples.filter((x) => x.captureLabel !== 'owned').length, // the triage inbox; our own posts are tracked on Our posts
          // A person sent these back, or an applied idea did (reviewNotes says why): fw revise.
          revise: drafts
            .filter((d) => d.status === 'Changes requested')
            .map((d) => d.id),
          // Drafting with a blank only Claude fills (e.g. from a ramble idea): fw revise with the copy.
          write: drafts
            .filter(
              (d) => d.status === 'Drafting' && /\[\[fill/.test(d.text ?? ''),
            )
            .map((d) => d.id),
          // A person pressed Render / Capture: render it (recipe on the card), then fw rendered.
          render: media.map((m) => m.id),
          // The Ship feed's new merged PRs: fw ship-triage <shipped> --kind K --tier N --summary ".." (or --skip).
          shipTriage: cands.length,
        },
        forPeople: {
          draftsToReview: drafts.filter(
            (d) => !d.isApproved && d.status === 'Needs review',
          ).length,
          ideasHeard: ideas.length,
        },
      });
      break;
    }

    case 'list': {
      let map = {
        shipped: ['Shipped', 'shippedOn'],
        engagers: ['Engager', 'followers'],
        readings: ['PostReading', 'capturedAt'],
        media: ['MediaAsset'],
        launches: ['Launch', 'day'],
        requests: ['ResearchRequest', 'requestedAt'],
        samples: ['PostSample', 'capturedAt'],
        conversations: ['Conversation'],
        drafts: ['PostDraft', 'scheduledFor'],
        ideas: ['Idea', 'heardAt'],
        plays: ['Play'],
        accounts: ['Account'],
        creators: ['Creator'],
        reads: ['Interpretation', 'interpretedAt'],
      };
      let [type, sort] = map[a1] ?? [];
      if (!type) throw new Error(`list what? ${Object.keys(map).join(', ')}`);
      let filter = flags.status
        ? {
            [type === 'PostSample'
              ? 'triage'
              : type === 'Play'
                ? 'verdict'
                : type === 'Conversation'
                  ? 'stage'
                  : 'status']: flags.status,
          }
        : {};
      let rows = await search(type, filter, sort);
      if (flags.json) out(rows);
      else
        for (let r of rows)
          console.log(
            `${r.id.padEnd(56)} ${String(r.status ?? r.triage ?? r.stage ?? r.verdict ?? '').padEnd(20)} ${r.cardTitle ?? ''}`,
          );
      break;
    }

    case 'get': {
      let root = await realmRoot();
      let href = await card(undefined, a1);
      let r = await c.read(root, `${href.replace(root, '')}.json`);
      if (r.ok === false || (r.content == null && r.bytes == null))
        throw new Error(`get ${a1}: ${r.error ?? r.status ?? 'not found'}`);
      out(r.content ?? Buffer.from(r.bytes ?? []).toString('utf8'));
      break;
    }

    case 'ship-triage':
      // The Ship feed's candidates: keep one (Ready, with kind/tier/summary) or skip it.
      out(
        await ops([
          invoke(await card('shipped', a1), 'triage', {
            status: flags.skip ? 'Skipped' : 'Ready',
            kind: flags.kind ?? 'Feature',
            tier: flags.tier ? Number(flags.tier) : 3,
            summary: flags.summary ?? null,
          }),
        ]),
      );
      break;

    case 'assess':
      // Claude's call on an engager (people vs bots on Our posts); overrides the signal rules.
      out(
        await ops([
          invoke(await card('engager', a1), 'assess', {
            assessment: flags.as,
            note: flags.note ?? '',
          }),
        ]),
      );
      break;

    case 'rendered':
      // The render landed: mark the asset ready, with where the file lives when that is given.
      out(
        await ops([
          invoke(await card('media', a1), 'markReady', {
            url: flags.url === true ? null : flags.url,
          }),
        ]),
      );
      break;

    case 'op':
      out(
        await ops([
          invoke(
            await card(undefined, a1),
            a2,
            pos[3] ? JSON.parse(pos[3]) : undefined,
          ),
        ]),
      );
      break;

    // ── Grok ──────────────────────────────────────────────────────────────
    case 'claim':
      out(await ops([invoke(await card('request', a1), 'claim', {})]));
      break;
    case 'progress':
      out(
        await ops([
          invoke(await card('request', a1), 'progress', {
            callsUsed: Number(flags.calls ?? 0),
            nextAttemptAt: flags.next,
            botNotes: flags.notes,
          }),
        ]),
      );
      break;
    case 'ask-back':
      out(
        await ops([
          invoke(await card('request', a1), 'askClarification', {
            question: flags.question,
          }),
        ]),
      );
      break;
    case 'fail':
      out(
        await ops([
          invoke(await card('request', a1), 'fail', { botNotes: flags.notes }),
        ]),
      );
      break;
    case 'deliver': {
      let href = await card('request', a1);
      let rows = JSON.parse(fs.readFileSync(flags.samples, 'utf8'));
      if (!Array.isArray(rows)) rows = rows.samples ?? rows.rows ?? [];
      let keys = [
        'postUrl',
        'postId',
        'authorHandle',
        'authorName',
        'authorFollowers',
        'authorMedianViews',
        'authorBaselineN',
        'postedAt',
        'capturedAt',
        'text',
        'mediaType',
        'isThread',
        'isQuote',
        'isReply',
        'labeledPaid',
        'language',
        'impressions',
        'likes',
        'replies',
        'reposts',
        'quotes',
        'bookmarks',
        'matchedQuery',
        'captureLabel',
        'sourceApi',
      ];
      let entries = rows.map((row) => {
        if (!row.postId)
          throw new Error('Every row needs postId (the numeric status id).');
        let data = { lid: String(row.postId) };
        for (let k of keys) data[k] = row[k] ?? null;
        data.capturedAt ??= now();
        return invoke(href, 'recordSample', data);
      });
      let fin = flags.partial
        ? invoke(href, 'deliverPartial', {
            method: flags.method,
            coverageNotes: flags.coverage,
            callsUsed: Number(flags.calls ?? 0),
            nextAttemptAt: flags.next,
            botNotes: flags.notes,
          })
        : invoke(href, 'deliver', {
            method: flags.method,
            coverageNotes: flags.coverage,
            callsUsed: Number(flags.calls ?? 0),
            botNotes: flags.notes,
          });
      out(await ops([...entries, fin]));
      console.error(
        `Delivered ${rows.length} rows${flags.partial ? ' (partial)' : ''}. Rows whose postId already exists are refused with 409; drop them and resend.`,
      );
      break;
    }

    // ── Claude ────────────────────────────────────────────────────────────
    case 'new-request':
      out(
        await ops([
          invoke(APP, 'newRequest', {
            title: flags.title,
            question: flags.question,
            priority: flags.priority ?? 'Normal',
            kind: flags.kind ?? 'Research',
            brief: text(flags.brief, flags['brief-file']),
          }),
        ]),
      );
      break;
    case 'read':
      out(
        await ops([
          invoke(await card('request', a1), 'writeInterpretation', {
            headline: flags.headline,
            findings: text(flags.findings, flags['findings-file']),
            recommendations: text(flags.recs, flags['recs-file']),
            confidence: flags.confidence ?? 'Medium',
          }),
          invoke(await card('request', a1), 'markInterpreted'),
        ]),
      );
      break;
    case 'tag':
      out(
        await ops([
          invoke(await card('conversation', a1), 'addEvidence', {
            post: await card('sample', a2),
          }),
        ]),
      );
      break;
    case 'cite':
      out(
        await ops([
          invoke(await card('read', a1), 'cite', {
            post: await card('sample', a2),
          }),
        ]),
      );
      break;
    case 'rerank':
      out(
        await ops([
          invoke(await card('conversation', a1), 'revise', {
            // A bare --rank is parsed as true, which Number would make rank 1.
            rank: typeof flags.rank === 'string' ? Number(flags.rank) : null,
            stage: flags.stage,
            note: flags.note ?? '',
          }),
        ]),
      );
      break;
    case 'new-conversation':
      out(
        await ops([
          invoke(APP, 'newConversation', {
            name: flags.name,
            horizon: flags.horizon,
            kind: flags.kind,
            rank: flags.rank ? Number(flags.rank) : undefined,
            stage: flags.stage ?? 'Emerging',
            summary: flags.summary,
            ourAngle: flags.angle,
          }),
        ]),
      );
      break;
    case 'keep':
    case 'ignore':
      out(
        await ops([
          invoke(await card('sample', a1), cmd, { note: flags.note ?? '' }),
        ]),
      );
      break;
    case 'idea':
      out(
        await ops([
          invoke(APP, 'addIdea', {
            quote: flags.quote,
            proposal: flags.proposal,
            source: flags.source ?? 'Claude',
            heardFrom: flags.from,
            target: flags.target,
          }),
        ]),
      );
      break;
    case 'draft': {
      let lid = `draft-${Date.now().toString(36)}`;
      let links = await draftLinks();
      let made = await ops([
        invoke(APP, 'proposeDraft', {
          lid,
          title: flags.title,
          text: text(flags.text, flags['text-file']),
          shape: flags.shape ?? 'Single',
          scheduledFor: flags.at,
          mediaNote: flags.media,
          move: flags.move === true ? null : flags.move,
          rationale: text(flags.why, flags['why-file']),
          account: await card('account', flags.account),
        }),
      ]);
      let id = made?.['atomic:results']?.[0]?.data?.id;
      // A batch can't target a card it is minting, so the links go in a second one. All of them land
      // or none do, so a failed one is safe to send again.
      if (links.length) {
        try {
          await ops(links.map(([op, data]) => invoke(id, op, data)));
        } catch (e) {
          let again = [...Object.keys(DRAFT_LINKS), 'evidence']
            .filter((k) => typeof flags[k] === 'string')
            .map((k) => `--${k} ${flags[k]}`)
            .join(' ');
          throw new Error(
            `The draft was created, but linking it failed: ${e.message}\n    Don't draft it again. Link it with: fw link ${id} ${again}`,
          );
        }
      }
      out({ id, linked: links.map(([op]) => op) });
      break;
    }
    case 'link': {
      let href = await card('draft', a1);
      let links = await draftLinks();
      if (!links.length)
        throw new Error(
          `link what? Pass ${Object.keys(DRAFT_LINKS)
            .map((k) => `--${k}`)
            .join(', ')} or --evidence`,
        );
      out(await ops(links.map(([op, data]) => invoke(href, op, data))));
      break;
    }
    case 'revise':
      out(
        await ops([
          invoke(await card('draft', a1), 'revise', {
            text: text(flags.text, flags['text-file']),
            note: flags.note ?? '',
          }),
        ]),
      );
      break;
    case 'schedule':
      out(
        await ops([
          invoke(await card('draft', a1), 'schedule', { at: flags.at }),
        ]),
      );
      break;
    case 'verdict':
      out(
        await ops([
          invoke(await card('play', a1), 'setVerdict', {
            verdict: flags.verdict,
            note: flags.note ?? '',
          }),
        ]),
      );
      break;

    case 'approve':
    case 'posted':
      throw new Error(
        'Approving and recording a post are a person’s clicks in the app. Agents never do this.',
      );
    default:
      throw new Error(`Unknown command "${cmd}". Run: node fw.mjs help`);
  }
} catch (e) {
  console.error(`fw: ${e.message}`);
  if (/fetch failed|ECONNRESET|socket|timed? ?out/i.test(e.message))
    console.error(
      'fw: the realm did not answer, but the write may have landed. Check with `fw get` before resending.',
    );
  process.exit(1);
}
