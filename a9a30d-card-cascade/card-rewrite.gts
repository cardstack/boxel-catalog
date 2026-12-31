// Rewrite a card's own code in place: what a board does when changes arrive on
// a card's ✎ rewrite input. The model (from an LLM Model card on ✎ model) and
// skills (Skill cards on ✎ skills) say who rewrites it and by what rules.
//
// The card keeps its identity (its link, its values): only its code changes.
// Each round's code is a new file next to the old one, and the card's JSON is
// pointed at it. (Overwriting the code file the card is running would make
// Boxel reload every card, the board included, mid-run.) If the new code
// doesn't compile after two fixes, the card is never pointed at it.
import { CardDef } from '@cardstack/base/card-api';
import WriteTextFileCommand from '@cardstack/boxel-host/tools/write-text-file';
import {
  ask,
  codeIn,
  whyNot,
  sourceOf,
  skillsText,
  loadCard,
  NEW_CARD_RULES,
  realmOf,
  modelLabel,
} from './examples/design-review';

type Env = {
  commandContext: any;
  store: any;
  round?: number;
  rounds?: number;
  say?: (t: string) => void;
};

const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));

// the module compiles (the realm serves it); otherwise why not
async function compiles(moduleUrl: string) {
  for (let i = 0; i < 6; i++) {
    try {
      const res = await fetch(moduleUrl);
      if (res.ok) return '';
      if (res.status !== 404)
        return (
          (await res.text()).replace(/\s+/g, ' ').slice(0, 500) ||
          `HTTP ${res.status}`
        );
    } catch (e: any) {
      return String(e?.message ?? e);
    }
    await pause(800);
  }
  return 'the new file didn’t appear';
}

export async function rewriteInPlace(
  env: Env,
  card: CardDef,
  changes: string,
  llm: any,
  skills: any[],
) {
  const src = await sourceOf(card);
  const realm = realmOf(card);
  if (!realm || !src.moduleUrl.startsWith(realm))
    throw new Error(
      'its code lives in another workspace; only code in this workspace can be rewritten',
    );
  const old = src.moduleUrl.slice(realm.length);
  const dir = old.replace(/[^/]*$/, '');
  const base = old
    .split('/')
    .pop()!
    .replace(/-r\d+-[a-z0-9]{4}$/, '');
  const write = (p: string, content: string) =>
    new WriteTextFileCommand(env.commandContext).execute({
      realm,
      path: p,
      content,
      overwrite: true,
    } as any);

  // a model id, or an LLM Model card from a board wired the old way
  const model: string =
    (typeof llm === 'string' ? llm : (llm?.modelId ?? llm?.model)) ||
    'anthropic/claude-haiku-5.5';
  const system = `${NEW_CARD_RULES}\n\n${await skillsText((skills ?? []).filter((s) => typeof s?.text === 'function'))}`;
  const prompt = `CHANGES TO MAKE:\n${changes}\n\nTHE CARD'S CURRENT FILE (class ${src.className}):\n\`\`\`gts\n${src.code}\n\`\`\``;
  const meta: { model?: string } = {};
  let answer = await ask(env, model, system, [{ type: 'text', text: prompt }], {
    maxTokens: 32000,
    meta,
  });
  const tries = 3;
  let problem = '';
  let code = '';
  let newModule = '';
  for (let attempt = 0; attempt < tries; attempt++) {
    code = codeIn(answer);
    problem = '';
    if (!code)
      problem = `the answer had no code block (it began: “${answer.replace(/\s+/g, ' ').slice(0, 90)}”)`;
    else if (!new RegExp(`export class ${src.className}\\b`).test(code))
      problem = `the file must still export class ${src.className}`;
    else if (/from\s+['"]\.{1,2}\//.test(code))
      problem = 'the file must not use relative imports';
    if (!problem) {
      newModule = `${dir}${base}-r${env.round ?? 0}-${Date.now().toString(36).slice(-4)}`;
      await write(`${newModule}.gts`, code);
      const url = new URL(newModule, realm).href;
      const why = await compiles(url);
      if (!why) break;
      problem = `the new file doesn’t load: ${await whyNot(url, why, code)}`;
    }
    if (attempt === tries - 1) break;
    env.say?.(`${problem.slice(0, 140)}; asking for a fix.`);
    answer = await ask(
      env,
      model,
      system,
      [
        {
          type: 'text',
          text: `${prompt}\n\nYOUR LAST ANSWER FAILED: ${problem}\n\nYOUR LAST FILE:\n\`\`\`gts\n${code}\n\`\`\`\nFix it and return the whole file again in the same shape.`,
        },
      ],
      { maxTokens: 32000, meta },
    );
  }
  const by = modelLabel(meta.model ?? model);
  if (problem)
    return {
      ok: false,
      by,
      notes: `The new code didn’t load after ${tries - 1} fixes, so the card kept its code. ${problem.slice(0, 200)}`,
    };
  // point the card at its new code: same id, same values
  const doc = JSON.parse(JSON.stringify(src.doc));
  const cardPath = String(card.id).slice(realm.length);
  const depth = cardPath.split('/').length - 1;
  const rel = `${'../'.repeat(depth) || './'}${newModule}`;
  doc.data.meta = {
    ...(doc.data.meta ?? {}),
    adoptsFrom: { module: rel, name: src.className },
  };
  await write(`${cardPath}.json`, JSON.stringify(doc, null, 2));
  // wait until the card loads on its new code
  let reloaded = false;
  for (let i = 0; i < 20 && !reloaded; i++) {
    const got = await loadCard(env, String(card.id), 1);
    reloaded = !!got.card && got.card.constructor !== card.constructor;
    if (!reloaded) await pause(800);
  }
  if (!reloaded) {
    // it never came back on the new code: point it at its old code again
    // and say so, rather than report a rewrite that didn't take
    await write(`${cardPath}.json`, JSON.stringify(src.doc, null, 2)).catch(
      () => undefined,
    );
    return {
      ok: false,
      by,
      notes: `The card didn’t load on its new code (${newModule}.gts), so it kept its old code.`,
    };
  }
  return {
    ok: true,
    by,
    notes: (answer.match(/NOTES:\s*(.+)/)?.[1] ?? '').trim().slice(0, 300),
  };
}
