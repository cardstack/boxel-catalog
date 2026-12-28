#!/usr/bin/env node
// fw: the Flywheel command line for agents (and people). Every write is a card operation, the
// same one the app's buttons call, so the realm checks it the same way.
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
const REALM = String(realmFlag).replace(/\/?$/, '/');
// Where the card definitions live. They sit beside the cards unless --code / FW_CODE says otherwise.
const CODE = String(flags.code ?? process.env.FW_CODE ?? REALM).replace(
  /\/?$/,
  '/',
);
const APP = REALM + 'FlywheelApp/home';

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
    if (origin(profiles[active]?.realmServerUrl) === origin(REALM))
      return new BoxelCLIClient();
    let here = Object.keys(profiles).filter(
      (k) => origin(profiles[k].realmServerUrl) === origin(REALM),
    );
    let withToken = here.filter((k) =>
      Object.keys(profiles[k].realmTokens ?? {}).some((r) =>
        REALM.startsWith(r),
      ),
    );
    let owner = new URL(REALM).pathname.split('/')[1];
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

const url = (p) =>
  /^https?:/.test(p) ? p : REALM + p.replace(/^\//, '').replace(/\.json$/, '');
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
// "christse" → Account/christse when the context knows the type.
const card = (type, v) =>
  v == null || v === true
    ? undefined
    : /\//.test(v) || /^https?:/.test(v)
      ? url(v)
      : url(`${TYPE_DIR[type]}/${v}`);
const text = (v, file) =>
  file ? fs.readFileSync(file, 'utf8') : v === true ? undefined : v;
const now = () => new Date().toISOString().replace(/\.\d+Z$/, 'Z');

async function ops(entries) {
  let r = await c.authedFetch(REALM + '_operations', {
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
const invoke = (href, name, data) => ({
  op: 'invoke',
  'boxel:name': name,
  href,
  ...(data ? { data: clean(data) } : {}),
});
const clean = (o) =>
  Object.fromEntries(
    Object.entries(o).map(([k, v]) => [k, v === undefined ? null : v]),
  );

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
  let q = {
    filter: Object.keys(filter).length
      ? { on: ref, eq: filter }
      : { type: ref },
    page: { size: 100 },
  };
  if (sort) q.sort = [{ on: ref, by: sort, direction: 'desc' }];
  let r = await c.search(REALM, q);
  if (!r?.ok || !Array.isArray(r.data))
    throw new Error(
      `search for ${type} failed: ${r?.status ?? ''} ${r?.error ?? ''}`.trim(),
    );
  return r.data.map((d) => ({ id: d.id.replace(REALM, ''), ...d.attributes }));
}
const out = (v) =>
  console.log(typeof v === 'string' ? v : JSON.stringify(v, null, 2));

const HELP = `fw — Flywheel CLI (realm ${REALM})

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
  fw revise <draft> --text-file post.txt [--note "what changed"]
  fw schedule <draft> --at ISO
  fw ship-triage <shipped> [--skip] [--kind Feature|Technique|Demo|…] [--tier 1-3] [--summary ".."]   triage the Ship feed
  fw assess <engager> --as "Person|Unclear|Likely bot" [--note ".."]   your call on who engaged (Our posts)
  fw rendered <media> [--url <where the file lives>]   after rendering a queued asset (status shows forClaude.render)
  fw verdict <play> --verdict "Holds up|Challenged|Untested|Parked|Always on" [--note ".."]

Any operation
  fw op <path> <operation> ['{"json":"payload"}']

People only (never agents): approve, posted, accept/skip ideas. Use the app.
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
        search('ResearchRequest'),
        search('PostDraft'),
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
        realm: REALM,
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
      let r = await c.read(REALM, a1.endsWith('.json') ? a1 : `${a1}.json`);
      if (r.ok === false || (r.content == null && r.bytes == null))
        throw new Error(`get ${a1}: ${r.error ?? r.status ?? 'not found'}`);
      out(r.content ?? Buffer.from(r.bytes ?? []).toString('utf8'));
      break;
    }

    case 'ship-triage':
      // The Ship feed's candidates: keep one (Ready, with kind/tier/summary) or skip it.
      out(
        await ops([
          invoke(card('shipped', a1), 'triage', {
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
          invoke(card('engager', a1), 'assess', {
            assessment: flags.as,
            note: flags.note ?? '',
          }),
        ]),
      );
      break;

    case 'rendered': {
      // The render landed: optionally record where the file lives, then mark the asset ready.
      if (flags.url) {
        let f = `${card('media', a1).replace(REALM, '')}.json`;
        let doc = JSON.parse((await c.read(REALM, f)).content);
        doc.data.attributes.externalUrl = flags.url;
        let w = await c.write(REALM, f, JSON.stringify(doc, null, 2));
        if (!w.ok) throw new Error(`write ${f}: ${w.error}`);
      }
      out(await ops([invoke(card('media', a1), 'markReady', { at: null })]));
      break;
    }

    case 'op':
      out(
        await ops([
          invoke(url(a1), a2, pos[3] ? JSON.parse(pos[3]) : undefined),
        ]),
      );
      break;

    // ── Grok ──────────────────────────────────────────────────────────────
    case 'claim':
      out(await ops([invoke(card('request', a1), 'claim', {})]));
      break;
    case 'progress':
      out(
        await ops([
          invoke(card('request', a1), 'progress', {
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
          invoke(card('request', a1), 'askClarification', {
            question: flags.question,
          }),
        ]),
      );
      break;
    case 'fail':
      out(
        await ops([
          invoke(card('request', a1), 'fail', { botNotes: flags.notes }),
        ]),
      );
      break;
    case 'deliver': {
      let href = card('request', a1);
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
          invoke(card('request', a1), 'writeInterpretation', {
            headline: flags.headline,
            findings: text(flags.findings, flags['findings-file']),
            recommendations: text(flags.recs, flags['recs-file']),
            confidence: flags.confidence ?? 'Medium',
          }),
          invoke(card('request', a1), 'markInterpreted'),
        ]),
      );
      break;
    case 'tag':
      out(
        await ops([
          invoke(card('conversation', a1), 'addEvidence', {
            post: card('sample', a2),
          }),
        ]),
      );
      break;
    case 'cite':
      out(
        await ops([
          invoke(card('read', a1), 'cite', { post: card('sample', a2) }),
        ]),
      );
      break;
    case 'rerank':
      out(
        await ops([
          invoke(card('conversation', a1), 'revise', {
            rank: Number(flags.rank),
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
          invoke(card('sample', a1), cmd, { note: flags.note ?? '' }),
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
      let rels = {};
      for (let [k, type] of [
        ['conversation', 'conversation'],
        ['play', 'play'],
        ['idea', 'idea'],
        ['series', 'series'],
        ['format', 'format'],
      ]) {
        let u = card(type, flags[k]);
        if (u) rels[k] = { links: { self: u } };
      }
      String(flags.evidence ?? '')
        .split(',')
        .filter((x) => x && x !== 'true')
        .forEach(
          (id, i) =>
            (rels[`evidence.${i}`] = { links: { self: card('sample', id) } }),
        );
      if (flags.move) flags.move = String(flags.move);
      let entries = [
        invoke(APP, 'proposeDraft', {
          lid,
          title: flags.title,
          text: text(flags.text, flags['text-file']),
          shape: flags.shape ?? 'Single',
          scheduledFor: flags.at,
          mediaNote: flags.media,
          rationale: text(flags.why, flags['why-file']),
          account: card('account', flags.account),
        }),
      ];
      let made = await ops(entries);
      let id = made?.['atomic:results']?.[0]?.data?.id;
      // A batch can't target a card it is minting, so the links go in a second call.
      if (id && (Object.keys(rels).length || flags.move)) {
        let path = id.replace(REALM, '') + '.json';
        let raw = await c.read(REALM, path);
        let doc = JSON.parse(
          raw.content ?? Buffer.from(raw.bytes ?? []).toString('utf8'),
        );
        Object.assign((doc.data.relationships ??= {}), rels);
        if (flags.move) doc.data.attributes.move = flags.move;
        let w = await c.write(REALM, path, JSON.stringify(doc, null, 2));
        if (!w.ok)
          throw new Error(`Created ${id} but linking failed: ${w.error}`);
      }
      out({ id, linked: Object.keys(rels) });
      break;
    }
    case 'revise':
      out(
        await ops([
          invoke(card('draft', a1), 'revise', {
            text: text(flags.text, flags['text-file']),
            note: flags.note ?? '',
          }),
        ]),
      );
      break;
    case 'schedule':
      out(await ops([invoke(card('draft', a1), 'schedule', { at: flags.at })]));
      break;
    case 'verdict':
      out(
        await ops([
          invoke(card('play', a1), 'setVerdict', {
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
