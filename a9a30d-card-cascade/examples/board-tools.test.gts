import { module, test } from 'qunit';

import { FileDef, getFields } from '@cardstack/base/card-api';
import {
  boardRules,
  cleanCard,
  clearWiredFiles,
  dropRunHistory,
  followLinks,
  inputsOf,
  isCardDoc,
  isText,
  pathIn,
  relativeLink,
  resultStripper,
  ruleOf,
  typeRuleVia,
  wiredInputs,
} from '../copy-board';
import type { CopyRule } from '../copy-board';
import { rankByTitle } from '../catalog-picker';
import {
  bringCarried,
  coerce,
  fileWireInto,
  frameAt,
  frameListWires,
  keepCarried,
  loopPlan,
  pauseReport,
  portsOf,
  readPort,
  saveEach,
  takesWire,
  trucksAfter,
  wiredFile,
} from '../card-cascade';
import { pointsAt, withCode } from '../card-rewrite';
import {
  agentLog,
  agentRun,
  busyMinutes,
  cantAdd,
  keepBusy,
  realmChoices,
} from '../board-notes';
import { AiReview, ApprovedPosts, Checkpoint, Newsletter } from './editorial';
import { ImageGenerator } from './image-generator';
import { AiAction } from './ai-action';
import { CardAction } from './card-action';
import { Search } from './search';
import { WebRequest } from './web-request';
import {
  Screenshot,
  clearShots,
  screenshotEndpoint,
  screenshotFetch,
  screenshotOf,
  takeAll,
} from './screenshot';
import { AiCardGenerator } from './ai-card-generator';
import { CardType } from './card-type';
import { NewCard } from './new-card';
import { ReadDocument } from './documents';
import { SaveFile, folderOf } from './save-file';
import { Critic } from './critic';
import { Persona, Synthesizer } from './design-review';
import { Command, switchCommand } from '../command-node';
import { openBoards } from '../board-stage';

export function runTests() {
  module('Unit | Card Cascade | board tools', function () {
    test('Use this board writes links between copied cards relative', function (assert) {
      assert.strictEqual(
        relativeLink('CardCascade/fruit-run', 'WireSkin/country-lane'),
        '../WireSkin/country-lane',
      );
      assert.strictEqual(
        relativeLink('samples/fruit/CardCascade/run', 'samples/fruit/Shop/a'),
        '../Shop/a',
      );
      assert.strictEqual(
        relativeLink('CardCascade/run', 'CardCascade/other'),
        './other',
      );
      assert.strictEqual(relativeLink('index', 'Theme/dark'), './Theme/dark');
      assert.strictEqual(
        relativeLink('a/b/Card/x', 'Shop/y'),
        '../../../Shop/y',
      );
    });

    test('Use this board without results leaves the run history behind', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const card = (module: string, rels: Record<string, string> = {}) =>
        JSON.stringify({
          data: {
            type: 'card',
            meta: { adoptsFrom: { module, name: 'X' } },
            relationships: Object.fromEntries(
              Object.entries(rels).map(([k, v]) => [k, { links: { self: v } }]),
            ),
          },
        });
      const files: Record<string, string> = {
        'Run/two.json': card('../run-record', {
          previous: './one',
          'steps.0.madeFiles.0': '../out/new.png',
        }),
        'Run/one.json': card('../run-record', {
          'steps.0.madeCards.0': '../Post/made',
        }),
        'Post/made.json': card('../post'),
      };
      const reads: string[] = [];
      const read = async (p: string) => {
        reads.push(p);
        if (!(p in files)) throw new Error('404');
        return files[p];
      };
      const board = JSON.parse(
        card('../card-cascade', { lastRun: '../Run/two' }),
      );
      dropRunHistory(board);
      const docs = new Map<string, any>([['CardCascade/b', board]]);
      const binaries = await followLinks(docs, { from, read });
      assert.deepEqual(
        [...docs.keys()],
        ['CardCascade/b'],
        'no run cards copied',
      );
      assert.deepEqual(
        reads,
        [],
        'run records and their outputs are never read',
      );
      assert.strictEqual(binaries.size, 0, 'no made files copied');
    });

    test('Use this board reads a missing card once and copies plain JSON as a file', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const reads: string[] = [];
      const read = async (p: string) => {
        reads.push(p);
        if (p === 'outputs/data.json') return '{"rows":[1,2,3]}';
        if (p === 'Person/ana.json')
          return JSON.stringify({
            data: {
              type: 'card',
              meta: { adoptsFrom: { module: '../person', name: 'Person' } },
            },
          });
        throw new Error('404');
      };
      const linking = (rels: Record<string, string>) => ({
        data: {
          type: 'card',
          meta: { adoptsFrom: { module: '../post', name: 'Post' } },
          relationships: Object.fromEntries(
            Object.entries(rels).map(([k, v]) => [k, { links: { self: v } }]),
          ),
        },
      });
      const docs = new Map<string, any>([
        [
          'Post/a',
          linking({
            author: '../Person/gone',
            data: '../outputs/data.json',
            by: '../Person/ana',
          }),
        ],
        ['Post/b', linking({ author: '../Person/gone' })],
        ['Post/c', linking({ author: '../Person/gone' })],
      ]);
      const binaries = await followLinks(docs, { from, read });
      assert.strictEqual(
        reads.filter((p) => p === 'Person/gone.json').length,
        1,
        'a missing author is asked for once',
      );
      assert.true(
        binaries.has('outputs/data.json'),
        'plain JSON is a file, kept with its extension',
      );
      assert.false(
        docs.has('outputs/data'),
        'plain JSON is not treated as a card',
      );
      assert.true(docs.has('Person/ana'), 'a real card is still followed');
      assert.false(isCardDoc({ rows: [1] }));
      assert.true(isCardDoc(JSON.parse(await read('Person/ana.json'))));
    });

    test('Run board never starts a second run without anyway', async function (assert) {
      let starts = 0;
      const board = (anyway: boolean) =>
        agentRun({
          anyway,
          here: false,
          elsewhere: 3,
          start: async () => {
            starts++;
          },
          onWait: () => undefined,
          lineId: () => 0,
          lines: () => ['ok: Step 1'],
          status: () => '',
        });
      const first = await board(false);
      await board(false);
      assert.strictEqual(starts, 0, 'two quick ordinary calls start nothing');
      assert.true(first.includes('anyway: true'), 'it says how to run anyway');
      assert.strictEqual(await board(true), 'ok: Step 1');
      assert.strictEqual(starts, 1, 'only the explicit call runs');
    });

    test('Run board reports a Checkpoint pause, then a request for changes', async function (assert) {
      let waitCb: ((why: string) => void) | undefined;
      let finish = () => {};
      const log = ['ok: Draft'];
      const paused = await agentRun({
        anyway: false,
        here: false,
        elsewhere: 0,
        start: () =>
          new Promise<void>((done) => {
            finish = done;
            setTimeout(() => waitCb?.('Review: Waiting for ana to decide'));
          }),
        onWait: (cb) => (waitCb = cb),
        lineId: () => 0,
        lines: () => log,
        status: () => '',
      });
      assert.true(
        paused.includes('waiting: Review: Waiting for ana to decide'),
      );
      assert.true(
        paused.includes('carries on by itself'),
        'the run is not reported as over',
      );
      finish();
      const held = await agentRun({
        anyway: false,
        here: false,
        elsewhere: 0,
        start: async () => {
          log.push('held: Review  ⏸ ana asked for changes: “shorter intro”');
        },
        onWait: () => undefined,
        lineId: () => 0,
        lines: () => log,
        status: () => '',
      });
      assert.true(
        held.includes('asked for changes: “shorter intro”'),
        'the reason comes back',
      );
      assert.false(
        held.includes('waiting:'),
        'a decision is not reported as pending',
      );
    });

    test('Use this board without results leaves a Checkpoint reply behind, so the copy asks again', async function (assert) {
      const said: string[] = [];
      const env = { say: (t: string) => said.push(t) } as any;
      const asked = new Checkpoint({ person: '@ana:example.test', notes: 'x' });
      await asked.cascadeRun(env);
      const attributes = {
        person: '@ana:example.test',
        notes: 'x',
        decision: 'approved',
        comment: 'private note',
        decidedBy: '@ana:example.test',
        decidedAt: new Date('2026-12-30T10:00:00.000Z'),
        askedFor: asked.askedFor,
      };

      // with results: the reply comes along and still stands
      const kept = { attributes: { ...attributes } };
      const keptCopy = new Checkpoint(kept.attributes as any);
      await keptCopy.cascadeRun(env);
      assert.strictEqual(keptCopy.decision, 'approved', 'kept approval stands');
      assert.true(said.some((t) => t.includes('already approved')));

      // without results: no reply, no actor, and the copy asks again
      const clean = { attributes: { ...attributes } };
      cleanCard(clean, ruleOf(new Checkpoint()));
      for (const f of ['decision', 'comment', 'decidedBy', 'decidedAt'])
        assert.false(f in clean.attributes, `${f} is left out`);
      const cleanCopy = new Checkpoint(clean.attributes as any);
      await cleanCopy.cascadeRun(env);
      assert.strictEqual(cleanCopy.decision, 'waiting', 'it asks again');
      assert.strictEqual(cleanCopy.comment, '');
      assert.strictEqual(cleanCopy.decidedBy, '');
    });

    test('Use this board leaves out a Checkpoint reply held in a group or linked deeper', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const reply = {
        person: '@ana:example.test',
        notes: 'x',
        decision: 'approved',
        comment: 'private note',
        decidedBy: '@ana:example.test',
        decidedAt: '2026-12-30T10:00:00.000Z',
        askedFor: 'abc',
      };
      const doc = (
        module: string,
        name: string,
        attributes: any = {},
        rels: Record<string, string> = {},
      ) =>
        JSON.stringify({
          data: {
            type: 'card',
            attributes,
            meta: { adoptsFrom: { module, name } },
            relationships: Object.fromEntries(
              Object.entries(rels).map(([k, v]) => [k, { links: { self: v } }]),
            ),
          },
        });
      const files: Record<string, string> = {
        // a Checkpoint stacked in a group (no card of its own)
        'Checkpoint/grouped.json': doc('../examples/editorial', 'Checkpoint', {
          ...reply,
        }),
        // a note in the same group links to a second Checkpoint
        'Note/n.json': doc(
          '../text-card',
          'Note',
          { text: 'hi' },
          {
            gate: '../Checkpoint/linked',
          },
        ),
        'Checkpoint/linked.json': doc('../examples/editorial', 'Checkpoint', {
          ...reply,
        }),
        // a card whose type won't load
        'Odd/x.json': doc('../odd', 'Odd', { secret: 'kept?' }),
      };
      const board = (rels: Record<string, string>) =>
        JSON.parse(doc('../card-cascade', 'CardCascade', {}, rels));
      const nodes = [
        {
          key: 'g',
          cards: [
            { id: `${from}Checkpoint/grouped`, constructor: Checkpoint },
            { id: `${from}Note/n`, constructor: class {} },
          ],
        },
      ];
      const rules = boardRules(nodes, from);
      assert.deepEqual(
        rules.get('Checkpoint/grouped'),
        { keep: (Checkpoint as any).cascadeInputs, drop: [] },
        'a group’s Checkpoint keeps only its settings',
      );
      assert.deepEqual(
        rules.get('Note/n'),
        { keep: null, drop: [] },
        'a group’s note is content: all of it stays',
      );

      const copy = async (keepResults: boolean) => {
        const asked: string[] = [];
        const docs = new Map<string, any>([
          [
            'CardCascade/b',
            board({
              'nodes.0.cards.0': '../Checkpoint/grouped',
              'nodes.0.cards.1': '../Note/n',
              'nodes.1.card': '../Odd/x',
            }),
          ],
        ]);
        await followLinks(docs, {
          from,
          read: async (p) => {
            if (!(p in files)) throw new Error('404');
            return files[p];
          },
          strip: resultStripper({
            rules: new Map([
              ...rules,
              ['CardCascade/b', { keep: null, drop: [] }],
            ]),
            keepResults,
            typeRule: async (path, data) => {
              asked.push(path);
              if (data?.meta?.adoptsFrom?.name === 'Checkpoint')
                return ruleOf(new Checkpoint());
              throw new Error('won’t load');
            },
          }),
        });
        return { docs, asked };
      };

      const clean = await copy(false);
      for (const path of ['Checkpoint/grouped', 'Checkpoint/linked']) {
        const attrs = clean.docs.get(path)?.data?.attributes ?? {};
        for (const f of ['decision', 'comment', 'decidedBy', 'decidedAt'])
          assert.false(f in attrs, `${path}: ${f} is left out`);
        assert.strictEqual(
          attrs.person,
          reply.person,
          `${path}: asks the same person`,
        );
        const fresh = new Checkpoint(attrs);
        assert.notOk(fresh.comment, `${path}: no private note`);
      }
      assert.false(
        clean.docs.has('Odd/x'),
        'a card whose results can’t be told stays behind',
      );
      assert.false(
        clean.asked.includes('Checkpoint/grouped'),
        'a group’s card is known from the board, not asked again',
      );

      const kept = await copy(true);
      for (const path of ['Checkpoint/grouped', 'Checkpoint/linked']) {
        const attrs = kept.docs.get(path)?.data?.attributes ?? {};
        assert.strictEqual(attrs.decision, 'approved', `${path}: kept`);
        assert.strictEqual(attrs.comment, 'private note', `${path}: kept`);
      }
      assert.true(kept.docs.has('Odd/x'), 'with results, everything comes');
      assert.deepEqual(kept.asked, [], 'with results, no type is asked');
    });

    test('Use this board without results leaves out what a Read text file read, and keeps what Write text file writes', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const step = (command: string, attributes: any, rels: any = {}) => ({
        data: {
          type: 'card',
          attributes: { command, ...attributes },
          meta: { adoptsFrom: { module: '../command-node', name: 'Command' } },
          relationships: Object.fromEntries(
            Object.entries(rels).map(([k, v]) => [k, { links: { self: v } }]),
          ),
        },
      });
      const files: Record<string, any> = {
        'Command/read.json': step('read-text', {
          path: 'notes/private.txt',
          text: 'the private notes',
          status: 'Read 17 characters',
        }),
        'Command/write.json': step(
          'write-text',
          { path: 'out/hello.txt', text: 'hello, world' },
          { file: '../out/hello.txt' },
        ),
      };
      const loaded: string[] = [];
      const load = async (path: string) => {
        loaded.push(path);
        return new Command(files[`${path}.json`].data.attributes);
      };
      assert.deepEqual(
        inputsOf(new Command({ command: 'read-text' })),
        ['command', 'path'],
        'a Read text file keeps where it reads from, not what it read',
      );
      assert.true(
        inputsOf(new Command({ command: 'write-text' }))!.includes('text'),
        'a Write text file’s text is what it writes: a setting',
      );
      const copy = async (keepResults: boolean) => {
        loaded.length = 0;
        const docs = new Map<string, any>([
          [
            'TextCard/notes',
            {
              data: {
                type: 'card',
                meta: { adoptsFrom: { module: '../text-card', name: 'X' } },
                relationships: {
                  a: { links: { self: '../Command/read' } },
                  b: { links: { self: '../Command/write' } },
                },
              },
            },
          ],
        ]);
        const binaries = await followLinks(docs, {
          from,
          read: async (p) => {
            if (!(p in files)) throw new Error('404');
            return JSON.stringify(files[p]);
          },
          strip: resultStripper({
            rules: new Map([['TextCard/notes', { keep: null, drop: [] }]]),
            keepResults,
            typeRule: typeRuleVia(load, from),
          }),
        });
        return { docs, binaries };
      };
      const clean = await copy(false);
      const read = clean.docs.get('Command/read').data.attributes;
      const write = clean.docs.get('Command/write').data;
      assert.false('text' in read, 'what it read is left out');
      assert.false('status' in read, 'and so is the line saying how much');
      assert.strictEqual(read.path, 'notes/private.txt', 'its input stays');
      assert.strictEqual(
        write.attributes.text,
        'hello, world',
        'what Write text file writes stays',
      );
      assert.false(
        'file' in write.relationships,
        'the file it wrote is left out',
      );
      assert.false(clean.binaries.has('out/hello.txt'), 'and isn’t copied');
      assert.deepEqual(
        loaded,
        ['Command/read', 'Command/write'],
        'each Command is asked, not one per type',
      );
      const kept = await copy(true);
      assert.strictEqual(
        kept.docs.get('Command/read').data.attributes.text,
        'the private notes',
        'with results, what it read comes along',
      );
    });

    test('Use this board without results never reads the posts Approved Posts found', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const files: Record<string, any> = {
        'ApprovedPosts/inbox.json': {
          data: {
            type: 'card',
            attributes: { digest: 'Ana approved “Launch”', count: 1 },
            meta: {
              adoptsFrom: {
                module: '../examples/editorial',
                name: 'ApprovedPosts',
              },
            },
            relationships: {
              'posts.0': { links: { self: '../Post/launch' } },
              'sentPosts.0': { links: { self: '../Post/launch' } },
              'lastBatch.0': { links: { self: '../Post/launch' } },
            },
          },
        },
        'Post/launch.json': {
          data: {
            type: 'card',
            attributes: { body: 'not yet public' },
            meta: { adoptsFrom: { module: '../post', name: 'Post' } },
          },
        },
      };
      const copy = async (keepResults: boolean) => {
        const reads: string[] = [];
        const docs = new Map<string, any>([
          [
            'ApprovedPosts/inbox',
            structuredClone(files['ApprovedPosts/inbox.json']),
          ],
        ]);
        await followLinks(docs, {
          from,
          read: async (p) => {
            reads.push(p);
            if (!(p in files)) throw new Error('404');
            return JSON.stringify(files[p]);
          },
          strip: resultStripper({
            rules: new Map([
              ['ApprovedPosts/inbox', ruleOf(new ApprovedPosts())],
            ]),
            keepResults,
            typeRule: async () => ({ keep: null, drop: [] }),
          }),
        });
        return { docs, reads };
      };
      const clean = await copy(false);
      assert.deepEqual(clean.reads, [], 'no post is read');
      assert.false(clean.docs.has('Post/launch'), 'no post is copied');
      const inbox = clean.docs.get('ApprovedPosts/inbox').data;
      assert.false('digest' in inbox.attributes, 'the digest is left out');
      assert.deepEqual(inbox.relationships, {}, 'no links to posts remain');
      const kept = await copy(true);
      assert.true(kept.docs.has('Post/launch'), 'with results, the post comes');
    });

    // a saved card document, for the copy tests below
    const cardDoc = (
      module: string,
      name: string,
      attributes: any = {},
      rels: Record<string, string> = {},
    ) => ({
      data: {
        type: 'card',
        attributes,
        meta: { adoptsFrom: { module, name } },
        relationships: Object.fromEntries(
          Object.entries(rels).map(([k, v]) => [k, { links: { self: v } }]),
        ),
      },
    });
    // copies the docs the way Use this board does, with these rules
    const copyDocs = async (
      start: Record<string, any>,
      files: Record<string, any>,
      opts: {
        keepResults: boolean;
        rules?: Map<string, CopyRule>;
        wired?: Map<string, string[]>;
        load?: (path: string) => Promise<any>;
      },
    ) => {
      const from = 'https://realm.test/me/w/';
      const reads: string[] = [];
      const docs = new Map<string, any>(
        Object.entries(start).map(([k, v]) => [k, structuredClone(v)]),
      );
      const binaries = await followLinks(docs, {
        from,
        read: async (p) => {
          reads.push(p);
          if (!(p in files)) throw new Error('404');
          return JSON.stringify(files[p]);
        },
        strip: resultStripper({
          rules: opts.rules ?? new Map(),
          wired: opts.wired,
          keepResults: opts.keepResults,
          typeRule: typeRuleVia(
            opts.load ??
              (async () => {
                throw new Error('won’t load');
              }),
            from,
          ),
        }),
      });
      return { docs, binaries, reads };
    };

    test('Use this board without results leaves out what an earlier command found after the step is switched', async function (assert) {
      // Find cards ran and found a card; then the step was switched to Find
      // images and ran again, so it holds both commands' outputs
      const step = cardDoc(
        '../command-node',
        'Command',
        {
          command: 'find-images',
          words: 'lighthouse',
          count: '1',
          links: 'https://img.test/a.png',
          firstLink: 'https://img.test/a.png',
          status: '1 image link',
        },
        { 'results.0': '../Post/private' },
      );
      const files = {
        'Post/private.json': cardDoc('../post', 'Post', { body: 'secret' }),
      };
      const load = async () => new Command({ command: 'find-images' });
      const clean = await copyDocs({ 'Command/find': step }, files, {
        keepResults: false,
        load,
      });
      const data = clean.docs.get('Command/find').data;
      assert.deepEqual(clean.reads, [], 'the card it found is never read');
      assert.false(clean.docs.has('Post/private'), 'or copied');
      assert.deepEqual(data.relationships, {}, 'no link to it remains');
      for (const f of ['count', 'links', 'firstLink', 'status'])
        assert.false(f in data.attributes, `${f} is left out`);
      assert.strictEqual(data.attributes.words, 'lighthouse', 'its words stay');
      assert.strictEqual(data.attributes.command, 'find-images');
      const kept = await copyDocs({ 'Command/find': step }, files, {
        keepResults: true,
        load,
      });
      assert.true(kept.docs.has('Post/private'), 'with results, it comes');
    });

    test('Use this board keeps the file Show file and Copy file read, and leaves out the copy Copy file made', async function (assert) {
      for (const command of ['show-file', 'copy-file'])
        assert.true(
          inputsOf(new Command({ command }))!.includes('file'),
          `${command} keeps its file`,
        );
      const start = {
        'Command/show': cardDoc(
          '../command-node',
          'Command',
          { command: 'show-file', status: 'Opened photo.png' },
          { file: '../photos/photo.png' },
        ),
        'Command/copy': cardDoc(
          '../command-node',
          'Command',
          { command: 'copy-file', workspace: 'https://realm.test/me/other/' },
          { file: '../photos/photo.png', copied: '../photos/photo-1.png' },
        ),
      };
      const load = async (path: string) =>
        new Command({
          command: path === 'Command/show' ? 'show-file' : 'copy-file',
        });
      const clean = await copyDocs(start, {}, { keepResults: false, load });
      const show = clean.docs.get('Command/show').data;
      const copy = clean.docs.get('Command/copy').data;
      assert.ok(show.relationships.file, 'Show file keeps its file');
      assert.false('status' in show.attributes, 'but not how the run went');
      assert.ok(copy.relationships.file, 'Copy file keeps the file it copies');
      assert.strictEqual(
        copy.attributes.workspace,
        'https://realm.test/me/other/',
      );
      assert.false(
        'copied' in copy.relationships,
        'the copy it made is left out',
      );
      assert.true(
        clean.binaries.has('photos/photo.png'),
        'the source file comes',
      );
      assert.false(
        clean.binaries.has('photos/photo-1.png'),
        'the copy doesn’t',
      );
    });

    test('Use this board without results clears the file a wire brought to a file node', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const board = cardDoc(
        '../card-cascade',
        'CardCascade',
        {
          nodes: [{ key: 'write' }, { key: 'shown' }, { key: 'photo' }],
          wires: [
            { from: 'write', fromPort: 'file', to: 'shown', toPort: 'file' },
          ],
        },
        {
          'nodes.0.card': '../Command/write',
          'nodes.1.file': '../out/hello.txt',
          'nodes.2.file': '../photos/source.png',
        },
      );
      const files = {
        'Command/write.json': cardDoc(
          '../command-node',
          'Command',
          { command: 'write-text', text: 'hello', path: 'out/hello.txt' },
          { file: '../out/hello.txt' },
        ),
      };
      const load = async () => new Command({ command: 'write-text' });
      const copy = async (keepResults: boolean) => {
        const b = structuredClone(board);
        if (!keepResults) clearWiredFiles(b);
        return copyDocs({ 'CardCascade/b': b }, files, {
          keepResults,
          load,
          rules: new Map([['CardCascade/b', { keep: null, drop: [] }]]),
          wired: wiredInputs(b, 'CardCascade/b', from),
        });
      };
      const clean = await copy(false);
      assert.false(
        clean.binaries.has('out/hello.txt'),
        'the written file stays out, from the step and from the file node',
      );
      assert.true(
        clean.binaries.has('photos/source.png'),
        'a file node nothing is wired into keeps its file',
      );
      assert.false(
        'nodes.1.file' in clean.docs.get('CardCascade/b').data.relationships,
      );
      const kept = await copy(true);
      assert.true(kept.binaries.has('out/hello.txt'), 'with results, it comes');
    });

    test('a copy without results fills a wired file node again on its first run', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const board = cardDoc(
        '../card-cascade',
        'CardCascade',
        {
          nodes: [{ key: 'write' }, { key: 'shown' }, { key: 'show' }],
          wires: [
            { from: 'write', fromPort: 'file', to: 'shown', toPort: 'file' },
            { from: 'shown', fromPort: 'file', to: 'show', toPort: 'file' },
          ],
        },
        {
          'nodes.0.card': '../Command/write',
          'nodes.1.file': '../out/hello.txt',
          'nodes.2.card': '../Command/show',
        },
      );
      const b = structuredClone(board);
      clearWiredFiles(b);
      const clean = await copyDocs(
        { 'CardCascade/b': b },
        {
          'Command/write.json': cardDoc('../command-node', 'Command', {
            command: 'write-text',
            text: 'hello',
            path: 'out/hello.txt',
          }),
          'Command/show.json': cardDoc('../command-node', 'Command', {
            command: 'show-file',
          }),
        },
        {
          keepResults: false,
          load: async () => new Command({ command: 'write-text' }),
          rules: new Map([['CardCascade/b', { keep: null, drop: [] }]]),
          wired: wiredInputs(b, 'CardCascade/b', from),
        },
      );
      const copied = clean.docs.get('CardCascade/b').data;
      assert.false(
        'nodes.1.file' in copied.relationships,
        'the copy starts with the file node empty',
      );
      // the first run: the node's own wire is found before it would be
      // passed over as an empty slot
      const first = { round: 1, rounds: 1 };
      const wires: {
        from: string;
        fromPort: string;
        to: string;
        toPort: string;
      }[] = copied.attributes.wires;
      const wire = fileWireInto(wires, 'shown', first);
      assert.strictEqual(wire?.from, 'write', 'the wire that brings its file');
      // Write text file writes a new file; the wire puts it in the node
      const writer = new Command({ command: 'write-text' });
      const writtenUrl = `${from}out/hello-1.txt`;
      const written = new FileDef({
        id: writtenUrl,
        url: writtenUrl,
        sourceUrl: writtenUrl,
        name: 'hello-1.txt',
      } as any);
      (writer as any).file = written;
      const node: { file?: FileDef } = {};
      const brought = coerce(
        readPort(
          writer,
          portsOf(writer).outs.find((p) => p.name === wire?.fromPort),
        ),
        'file',
      );
      if (brought instanceof FileDef) node.file = brought;
      assert.strictEqual(node.file, written, 'the node holds the new file');
      // and Show file after it receives that file from the node
      const show = new Command({ command: 'show-file' });
      const inPort = portsOf(show).ins.find((p) => p.name === 'file');
      const outPort = portsOf(node.file).outs.find((p) => p.name === 'file');
      assert.ok(inPort && outPort, 'the file ports are there');
      assert.strictEqual(
        coerce(readPort(node.file, outPort), inPort!.kind),
        written,
        'Show file receives the new file',
      );
    });

    test('a card inside a for-each frame runs in the loop round, so the loop brings it the last result', function (assert) {
      const loop = {
        from: 'critic',
        fromPort: 'feedback',
        to: 'forge',
        toPort: 'feedback',
        mode: 'loop',
      };
      const round2 = { round: 2, rounds: 3 };
      const firstThing = frameAt(round2, 0);
      assert.deepEqual(
        [firstThing.round, firstThing.rounds],
        [2, 3],
        'a frame with one thing in round 2 runs its Forge in round 2 of 3',
      );
      assert.true(
        takesWire(loop, 'forge', firstThing),
        'so the critique comes back to it and it refines the last model',
      );
      const secondThing = frameAt(round2, 1);
      assert.strictEqual(
        secondThing.round,
        2,
        'the second thing too: its place in the list is not the round',
      );
      assert.true(secondThing.quiet, 'and it doesn’t explain itself again');
      const opening = frameAt({ round: 1, rounds: 3 }, 1);
      assert.strictEqual(opening.round, 1);
      assert.false(
        takesWire(loop, 'forge', opening),
        'in the first pass nothing comes back on the loop, even for the second thing',
      );
    });

    test('a loop repeats only what it feeds, and a frame beside it runs once', function (assert) {
      // a two-round loop (Critic back to Forge) and, beside it, a frame with
      // a code-mode New Card that no loop repeats
      const order = ['source', 'forge', 'render', 'critic', 'frame'];
      const wires = [
        { from: 'forge', to: 'render' },
        { from: 'render', to: 'critic' },
        { from: 'source', to: 'frame' },
      ];
      const plan = loopPlan(order, wires, [{ to: 'forge', rounds: 2 }]);
      assert.deepEqual(plan.bodies[0], ['forge', 'render', 'critic']);
      assert.deepEqual(
        plan.first('frame'),
        { round: 1, rounds: 1 },
        'the frame runs once, so its New Card makes its one rewrite',
      );
      assert.deepEqual(plan.first('forge'), { round: 1, rounds: 2 });
      // a loop aimed at a card inside a frame repeats the frame
      const framed = loopPlan(
        ['frame', 'critic'],
        [{ from: 'frame', to: 'critic' }],
        [{ to: 'forge', rounds: 3 }],
        { frameOf: (k) => (k === 'forge' ? 'frame' : k) },
      );
      assert.deepEqual(
        framed.bodies[0],
        ['frame', 'critic'],
        'the frame its Forge is in runs again, then Critic',
      );
      assert.strictEqual(framed.first('frame').rounds, 3);
      // a card only at the end, and what it feeds, run once after the loop
      const ending = loopPlan(
        ['forge', 'critic', 'report', 'post'],
        [
          { from: 'forge', to: 'critic' },
          { from: 'critic', to: 'report' },
          { from: 'report', to: 'post' },
        ],
        [{ to: 'forge', rounds: 2 }],
        { onlyAtEnd: (k) => k === 'report' },
      );
      assert.deepEqual(ending.bodies[0], ['forge', 'critic']);
      assert.deepEqual([...ending.atEnd], ['report', 'post']);
      assert.strictEqual(ending.first('post').rounds, 1);
    });

    test('a loop wire into a frame’s list brings the list from round 2 on', function (assert) {
      const frame = { key: 'each', members: ['inner'] };
      const wires = [
        { from: 'typed', fromPort: 'text', to: 'each', toPort: 'list' },
        {
          from: 'review',
          fromPort: 'redo',
          to: 'each',
          toPort: 'list',
          mode: 'loop',
        },
        { from: 'inner', fromPort: 'out', to: 'each', toPort: 'list' },
      ];
      const first = frameListWires(wires, frame, { round: 1, rounds: 2 });
      assert.deepEqual(
        first.map(({ w }) => w.from),
        ['typed'],
        'round 1: the typed list only',
      );
      const second = frameListWires(wires, frame, { round: 2, rounds: 2 });
      assert.deepEqual(
        second.map(({ w }) => w.from),
        ['review'],
        'round 2: only the items that came back',
      );
    });

    test('a card in a frame goes on from its own thing’s last round, never another’s', function (assert) {
      class Shaper {
        static cascadeCarries = ['shape'];
        shape: string | null = null;
      }
      const forge = new Shaper();
      const kept: Record<string, Record<string, unknown>> = {};
      // round 1: A, then B
      forge.shape = 'A1';
      keepCarried(kept, 'forge|A', forge);
      forge.shape = 'B1';
      keepCarried(kept, 'forge|B', forge);
      // round 2
      bringCarried(kept, 'forge|A', forge);
      assert.strictEqual(forge.shape, 'A1', 'A2 starts from A1');
      forge.shape = 'A2';
      keepCarried(kept, 'forge|A', forge);
      bringCarried(kept, 'forge|B', forge);
      assert.strictEqual(forge.shape, 'B1', 'B2 starts from B1');
      bringCarried(kept, 'forge|C', forge);
      assert.strictEqual(
        forge.shape,
        null,
        'a thing new in round 2 starts over',
      );
    });

    test('a file node never passes on the file from the run before', function (assert) {
      const txt = new FileDef({
        id: 'https://realm.test/me/w/out/a.txt',
        url: 'https://realm.test/me/w/out/a.txt',
        sourceUrl: 'https://realm.test/me/w/out/a.txt',
        name: 'a.txt',
      } as any);
      const node: { file?: FileDef | null } = { file: wiredFile(txt) };
      assert.strictEqual(node.file, txt, 'run one: the .txt');
      // run two: the writer wrote a .json, which is a card, so no file
      node.file = wiredFile(null);
      assert.strictEqual(node.file, null, 'run two: not the .txt');
    });

    test('removing a card’s roads keeps every truck on its own road', function (assert) {
      // roads: 0 Red Hill→hub, 1 Sunny Grove→hub, 2 hub→north
      const trucks = [
        { wire: 0, amount: 5 },
        { wire: 1, amount: 7 },
        { wire: 2, amount: 3 },
      ];
      const { kept, back } = trucksAfter(trucks, [0]);
      assert.deepEqual(
        back.map((t) => t.amount),
        [5],
        'Red Hill’s load goes back',
      );
      assert.deepEqual(
        kept.map((t) => [t.amount, t.wire]),
        [
          [7, 0],
          [3, 1],
        ],
        'Sunny Grove’s load is still on its road to the hub',
      );
      const two = trucksAfter(
        [
          { wire: 1, amount: 1 },
          { wire: 3, amount: 2 },
        ],
        [0, 2],
      );
      assert.deepEqual(
        two.kept.map((t) => t.wire),
        [0, 1],
      );
    });

    test('a pause names the cards it couldn’t save', async function (assert) {
      const source = { cardTitle: 'Orchard' };
      const hub = { cardTitle: 'Hub' };
      const unsaved = await saveEach([source, hub], async (c) => {
        if (c === hub) throw new Error('offline');
      });
      assert.deepEqual(
        unsaved.map((u) => u.card),
        [hub],
      );
      const said = pauseReport(1, unsaved);
      assert.false(said.startsWith('Paused and saved'), said);
      assert.true(said.includes('Hub'), 'it names the unsaved card');
      assert.true(said.includes('Save again'), 'and offers to save again');
      assert.true(
        pauseReport(0, []).startsWith('Paused and saved'),
        'all saved',
      );
    });

    test('switching a step leaves behind what the old command made, not what is typed after', function (assert) {
      const step: any = {
        command: 'read-text',
        path: 'private.txt',
        text: 'secret',
        status: 'Read 6 characters',
      };
      switchCommand(step, 'write-text');
      assert.strictEqual(step.command, 'write-text');
      assert.strictEqual(step.text, null, 'the text it read is gone');
      assert.strictEqual(step.path, 'private.txt', 'its input stays');
      assert.strictEqual(step.status, '');
      step.text = 'hello';
      switchCommand(step, 'write-text');
      assert.strictEqual(
        step.text,
        'hello',
        'text typed after the switch stays',
      );
      const show: any = { command: 'show-file', file: 'a file' };
      switchCommand(show, 'copy-file');
      assert.strictEqual(
        show.file,
        'a file',
        'a file it took in and passed on stays',
      );
      const find: any = { command: 'find-cards', results: ['x'], count: '1' };
      switchCommand(find, 'find-images');
      assert.deepEqual(find.results, []);
      assert.strictEqual(find.count, null);
    });

    test('a rewrite changes only which code a card uses, and rolls back only its own', function (assert) {
      const oldRef = { module: './thing', name: 'Thing' };
      const newRef = { module: './thing-r1-abcd', name: 'Thing' };
      // saved by another tab while the model was writing
      const latest = {
        data: {
          attributes: { title: 'edited meanwhile' },
          meta: { adoptsFrom: oldRef },
        },
      };
      const pointed = withCode(latest, newRef);
      assert.strictEqual(
        pointed.data.attributes.title,
        'edited meanwhile',
        'the edit stays',
      );
      assert.true(pointsAt(pointed, newRef));
      assert.strictEqual(
        latest.data.meta.adoptsFrom,
        oldRef,
        'the doc read is untouched',
      );
      const elsewhere = withCode(pointed, {
        module: './thing-r2-wxyz',
        name: 'Thing',
      });
      assert.false(
        pointsAt(elsewhere, newRef),
        'pointed at other code meanwhile: not rolled back',
      );
    });

    test('a failed view leaves no views from before, and none of this run', async function (assert) {
      const shot: any = {
        image: 'A isolated',
        isolated: 'A isolated',
        embedded: 'A embedded',
        fitted: 'A fitted',
        shotWidth: 400,
        shotHeight: 300,
      };
      clearShots(shot);
      for (const f of ['image', 'isolated', 'embedded', 'fitted'])
        assert.strictEqual(shot[f], null, `${f} of A is gone`);
      let failed = false;
      try {
        const took = await takeAll(
          [{ name: 'isolated' }, { name: 'embedded' }, { name: 'fitted' }],
          async (s) => {
            if (s.name === 'embedded') throw new Error('500');
            return `B ${s.name}`;
          },
        );
        Object.assign(shot, took);
      } catch {
        failed = true;
      }
      assert.true(failed);
      assert.strictEqual(shot.isolated, null, 'B’s one good view isn’t kept');
    });

    test('a Screenshot step saved on another server never gets the session', async function (assert) {
      const KEY = 'boxel-realm-server-session';
      const had = localStorage.getItem(KEY);
      const asked: string[] = [];
      localStorage.setItem(KEY, 'test-session');
      screenshotFetch.with = (async (url: any) => {
        asked.push(String(url));
        return new Response('{}', { status: 200 });
      }) as typeof fetch;
      try {
        await assert.rejects(
          screenshotOf(
            `${location.origin}/me/w/Card/x`,
            `${location.origin}/me/w/`,
            'fitted',
            {},
            'https://elsewhere.test/them/w/',
          ),
        );
      } finally {
        screenshotFetch.with = undefined;
        if (had === null) localStorage.removeItem(KEY);
        else localStorage.setItem(KEY, had);
      }
      assert.deepEqual(asked, [], 'no request, so no session, went out');
      assert.strictEqual(
        screenshotEndpoint('https://home.test/me/w/', 'https://home.test'),
        'https://home.test/_screenshot-card',
      );
    });

    test('Use this board without results leaves out the newsletter written and the review notes', async function (assert) {
      const start = {
        'Newsletter/weekly': cardDoc('../examples/editorial', 'Newsletter', {
          name: 'The Weekly',
          voice: 'warm',
          subject: 'This week: Launch',
          body: 'Ana approved “Launch” — https://example.test/launch',
        }),
        'AiReview/check': cardDoc('../examples/editorial', 'AiReview', {
          headline: 'Launch',
          guidelines: 'be kind',
          notes: 'the draft mentions an unreleased date',
          verdict: 'ready',
          score: 9,
          reviewedFor: 'abc',
        }),
      };
      const rules = new Map<string, CopyRule>([
        ['Newsletter/weekly', ruleOf(new Newsletter())],
        ['AiReview/check', ruleOf(new AiReview())],
      ]);
      const clean = await copyDocs(start, {}, { keepResults: false, rules });
      const news = clean.docs.get('Newsletter/weekly').data.attributes;
      const review = clean.docs.get('AiReview/check').data.attributes;
      assert.false('subject' in news, 'the subject is left out');
      assert.false('body' in news, 'and the edition');
      assert.strictEqual(news.name, 'The Weekly', 'its settings stay');
      assert.strictEqual(news.voice, 'warm');
      for (const f of ['notes', 'verdict', 'score', 'reviewedFor'])
        assert.false(f in review, `the review’s ${f} is left out`);
      assert.strictEqual(review.guidelines, 'be kind', 'its guidelines stay');
      const kept = await copyDocs(start, {}, { keepResults: true, rules });
      assert.strictEqual(
        kept.docs.get('Newsletter/weekly').data.attributes.body,
        start['Newsletter/weekly'].data.attributes.body,
        'with results, the edition comes',
      );
      assert.strictEqual(
        kept.docs.get('AiReview/check').data.attributes.verdict,
        'ready',
      );
    });

    test('Use this board leaves out a wired input even when the card wasn’t loaded', async function (assert) {
      const from = 'https://realm.test/me/w/';
      const board = cardDoc(
        '../card-cascade',
        'CardCascade',
        {
          nodes: [{ key: 'inbox' }, { key: 'news' }],
          wires: [
            { from: 'inbox', fromPort: 'digest', to: 'news', toPort: 'digest' },
          ],
        },
        {
          'nodes.0.card': '../ApprovedPosts/i',
          'nodes.1.card': '../Newsletter/n',
        },
      );
      const wired = wiredInputs(board, 'CardCascade/b', from);
      assert.deepEqual(wired.get('Newsletter/n'), ['digest']);
      const files = {
        'Newsletter/n.json': cardDoc('../examples/editorial', 'Newsletter', {
          name: 'The Weekly',
          digest: 'Ana approved “Launch”',
        }),
      };
      const clean = await copyDocs({ 'CardCascade/b': board }, files, {
        keepResults: false,
        wired,
        rules: new Map([['CardCascade/b', { keep: null, drop: [] }]]),
        load: async () => new Newsletter(),
      });
      const news = clean.docs.get('Newsletter/n').data.attributes;
      assert.false('digest' in news, 'the digest a wire brought is left out');
      assert.strictEqual(news.name, 'The Weekly', 'a typed setting stays');
    });

    test('Use this board finds a catalog board’s path from its prefix id', function (assert) {
      const from = 'https://app.test/catalog/';
      assert.strictEqual(
        pathIn(`${from}a9a30d-card-cascade/samples/x/CardCascade/b`, from),
        'a9a30d-card-cascade/samples/x/CardCascade/b',
      );
      assert.strictEqual(
        pathIn(
          '@cardstack/catalog/a9a30d-card-cascade/samples/x/CardCascade/b',
          from,
        ),
        'a9a30d-card-cascade/samples/x/CardCascade/b',
      );
      assert.strictEqual(pathIn('https://elsewhere.test/x', from), null);
      assert.true(isText('skills/x/SKILL.md'));
      assert.false(isText('art/backdrop.png'), 'a picture is copied as bytes');
    });

    test('every card that runs on the board lists its settings, and only stored fields', function (assert) {
      // (img-to-3d and Rounds load three.js from the web, so they're left out
      // of this list; they declare theirs the same way)
      const runnable: any[] = [
        ImageGenerator,
        AiAction,
        CardAction,
        Search,
        WebRequest,
        Screenshot,
        AiCardGenerator,
        CardType,
        NewCard,
        ReadDocument,
        SaveFile,
        Critic,
        Persona,
        Synthesizer,
        Checkpoint,
        AiReview,
        ApprovedPosts,
        Newsletter,
      ];
      for (const klass of runnable) {
        const inputs = klass.cascadeInputs;
        assert.true(Array.isArray(inputs), `${klass.displayName} lists them`);
        const fields = getFields(klass);
        for (const name of inputs ?? [])
          assert.ok(
            fields[name] && !(fields[name] as any).computeVia,
            `${klass.displayName}: “${name}” is a stored field`,
          );
      }
      const fields = getFields(Command);
      for (const spec of [
        'get-card',
        'find-cards',
        'copy-card',
        'save-card',
        'show-card',
        'card-data',
        'read-text',
        'write-text',
        'download',
        'copy-file',
        'show-file',
        'find-images',
      ])
        for (const name of inputsOf(new Command({ command: spec }))!)
          assert.ok(fields[name], `Command ${spec}: “${name}” is a field`);
      assert.deepEqual(
        inputsOf({ cascadeRun() {} }),
        [],
        'a card that runs and lists nothing keeps only its title and info',
      );
      assert.strictEqual(
        inputsOf({}),
        null,
        'a card that doesn’t run keeps all',
      );
    });

    test('a Checkpoint asks again when the question, the person or what they decide on changes', async function (assert) {
      const env = { say: () => undefined } as any;
      const approved = async (attrs: any) => {
        const c = new Checkpoint(attrs);
        await c.cascadeRun(env);
        c.decision = 'approved';
        c.decidedBy = '@ana:example.test';
        return c;
      };
      const base = {
        person: '@ana:example.test',
        question: 'approves this for the blog.',
        notes: 'x',
      };
      const same = await approved(base);
      await same.cascadeRun(env);
      assert.strictEqual(
        same.decision,
        'approved',
        'nothing changed: it stands',
      );
      for (const [field, value] of [
        ['question', 'approves this for the newsletter.'],
        ['person', '@bo:example.test'],
        ['mode', 'yesno'],
        ['role', 'Legal'],
      ] as const) {
        const c = await approved(base);
        (c as any)[field] = value;
        await c.cascadeRun(env);
        assert.strictEqual(c.decision, 'waiting', `a new ${field} asks again`);
      }
      const about = new Checkpoint({ question: 'v1' });
      const onWork = await approved({ ...base, about });
      about.question = 'v2';
      await onWork.cascadeRun(env);
      assert.strictEqual(
        onWork.decision,
        'waiting',
        'a change anywhere in the work asks again, not only its title and text',
      );
    });

    test('Save File keeps its folder inside the workspace', function (assert) {
      assert.strictEqual(folderOf('../other'), 'other');
      assert.strictEqual(folderOf('a/../../x'), 'a/x');
      assert.strictEqual(folderOf('/reports/2026/'), 'reports/2026');
      assert.strictEqual(folderOf('./'), 'outputs');
      assert.strictEqual(folderOf(undefined), 'outputs');
    });

    test('a screenshot request goes to the Screenshot card’s own server, not the captured card’s', async function (assert) {
      const KEY = 'boxel-realm-server-session';
      const had = localStorage.getItem(KEY);
      const asked: string[] = [];
      localStorage.setItem(KEY, 'test-session');
      screenshotFetch.with = (async (url: any) => {
        asked.push(String(url));
        return new Response(
          JSON.stringify({
            data: { attributes: { status: 'ready', base64: 'AAAA' } },
          }),
          { status: 200 },
        );
      }) as typeof fetch;
      try {
        await screenshotOf(
          'https://elsewhere.test/them/w/Card/x',
          'https://elsewhere.test/them/w/',
          'fitted',
          {},
          `${location.origin}/me/w/`,
        );
      } finally {
        screenshotFetch.with = undefined;
        if (had === null) localStorage.removeItem(KEY);
        else localStorage.setItem(KEY, had);
      }
      assert.deepEqual(asked, [`${location.origin}/_screenshot-card`]);
    });

    test('a run waiting on a person keeps the board busy past 15 minutes', async function (assert) {
      const t0 = Date.parse('2026-12-31T09:00:00Z');
      const board: { runningAt: unknown } = { runningAt: new Date(t0) };
      let starts = 0;
      const secondTab = (now: number) =>
        agentRun({
          anyway: false,
          here: false,
          elsewhere: busyMinutes(board.runningAt, now),
          start: async () => {
            starts++;
          },
          onWait: () => undefined,
          lineId: () => 0,
          lines: () => [],
          status: () => '',
        });
      // the first tab waits at a Checkpoint for an hour, a look a minute
      let marked = t0;
      for (let min = 1; min <= 60; min++) {
        const now = t0 + min * 60000;
        marked = keepBusy(marked, now, () => {
          board.runningAt = new Date(now);
        });
        if (min === 16 || min === 60) {
          const said = await secondTab(now);
          assert.true(said.includes('anyway: true'), `minute ${min} warns`);
        }
      }
      assert.strictEqual(starts, 0, 'the second run never starts');
      assert.strictEqual(
        busyMinutes(new Date(t0), t0 + 16 * 60000),
        0,
        'an unrenewed mark would have expired',
      );
    });

    test('Run board reads a later request for changes without a second run', async function (assert) {
      let waitCb: ((why: string) => void) | undefined;
      let finish = () => {};
      let starts = 0;
      let from: number | undefined;
      let running = false;
      const log: { id: number; text: string }[] = [];
      const say = (text: string) => log.push({ id: log.length + 1, text });
      say('info: an earlier run');
      const lines = (after: number) =>
        log.filter((l) => l.id > after).map((l) => l.text);
      const paused = await agentRun({
        anyway: false,
        here: false,
        elsewhere: 0,
        start: () => {
          starts++;
          running = true;
          say('ok: Draft');
          return new Promise<void>((done) => {
            finish = done;
            setTimeout(() => waitCb?.('Review: Waiting for ana to decide'));
          });
        },
        began: (id) => (from = id),
        onWait: (cb) => (waitCb = cb),
        lineId: () => log.length,
        lines,
        status: () => '',
      });
      assert.true(paused.includes('waiting:'));
      assert.true(
        agentLog({ from, running, lines }).includes('still running'),
        'read while waiting: not over yet',
      );
      // ana asks for changes; the run ends held
      say('held: Review  ⏸ ana asked for changes: “shorter intro”');
      say('held: Held at Review after 40.0s');
      running = false;
      finish();
      const read = agentLog({ from, running, lines });
      assert.true(read.includes('asked for changes: “shorter intro”'));
      assert.false(read.includes('earlier run'), 'only that run’s lines');
      assert.false(read.includes('still running'));
      assert.strictEqual(starts, 1, 'only one run started');
      assert.true(
        agentLog({ from: undefined, running: false, lines }).startsWith(
          'No run',
        ),
      );
      const replaced = agentLog({ from, replaced: true, running, lines });
      assert.true(
        replaced.startsWith('Another run was started'),
        'a later run’s lines are never passed off as the agent’s',
      );
      assert.false(replaced.includes('shorter intro'));
    });

    test('catalog search puts a matching title first', function (assert) {
      const found = [
        { title: 'Journal Month' },
        { title: 'Blog Post Editor' },
        { title: 'Post' },
        { title: 'Entry List' },
      ];
      assert.deepEqual(
        rankByTitle(found, 'Post').map((e) => e.title),
        ['Post', 'Blog Post Editor', 'Journal Month', 'Entry List'],
      );
      assert.deepEqual(
        rankByTitle(found, '').map((e) => e.title),
        found.map((e) => e.title),
        'nothing typed: the search order stays',
      );
    });

    test('a card that will not load says why in plain words', function (assert) {
      assert.true(
        cantAdd(
          "field validation error: tried set LuckyDraw as field 'draw' but it is not an instance of LuckyDraw",
        ).includes('different type'),
      );
      assert.true(cantAdd('404 not found').startsWith('Couldn’t add that'));
    });

    test('Use this board lists lately used workspaces first and narrows by name', function (assert) {
      const realms = [
        { url: 'https://x/zed/', name: 'Zed' },
        { url: 'https://x/apple/', name: 'Apple' },
        { url: 'https://x/mango/', name: 'Mango' },
      ];
      assert.deepEqual(
        realmChoices(realms, '', '', ['https://x/mango/']).map((r) => r.name),
        ['Mango', 'Apple', 'Zed'],
      );
      assert.deepEqual(
        realmChoices(realms, 'ap', 'https://x/zed/', []).map((r) => r.name),
        ['Apple', 'Zed'],
        'the chosen one stays in the list',
      );
    });

    test('every copy of the board code shares one list of open boards', function (assert) {
      const shared = (globalThis as any)[
        Symbol.for('card-cascade:open-boards')
      ];
      assert.strictEqual(openBoards, shared);
    });
  });
}
