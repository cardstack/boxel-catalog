// Shared by Card Type, New Card, AI Action and AI Card Generator: what fields a card
// type has, what a card holds now, and making cards from plain values.
import { CardDef } from '@cardstack/base/card-api';
import { identifyCard } from '@cardstack/runtime-common';
import GetCardTypeSchemaTool from '@cardstack/boxel-host/tools/get-card-type-schema';
import WriteTextFileCommand from '@cardstack/boxel-host/tools/write-text-file';

export type Ref = { module: string; name: string };

export const titleOf = (c: any) =>
  String(c?.cardTitle ?? c?.title ?? c?.id?.split('/').pop() ?? 'a card');
export const slug = (s: string) =>
  s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 32) || 'card';

export const refOf = (c: any): Ref | undefined => {
  const r: any = c ? identifyCard(c.constructor) : undefined;
  return r?.module && r?.name ? { module: r.module, name: r.name } : undefined;
};
// a type travels down a wire as one line: "<module>#<Name>"
export const typeText = (r: Ref | undefined) =>
  r ? `${r.module}#${r.name}` : '';
export const parseType = (t: string | null | undefined): Ref | undefined => {
  const s = String(t ?? '').trim();
  const i = s.lastIndexOf('#');
  return i > 0 && i < s.length - 1
    ? { module: s.slice(0, i), name: s.slice(i + 1) }
    : undefined;
};

export function jsonOf(text: string): any {
  const t = String(text ?? '').trim();
  const a = Math.min(
    ...['{', '['].map((ch) => (t.indexOf(ch) < 0 ? Infinity : t.indexOf(ch))),
  );
  if (!Number.isFinite(a)) throw new Error('that isn’t readable JSON');
  const close = t[a] === '{' ? '}' : ']';
  return JSON.parse(t.slice(a, t.lastIndexOf(close) + 1));
}

// the attribute part of a type's JSON schema, minus what nobody should fill
export async function attributesSchema(ctx: any, ref: Ref) {
  const r: any = await new GetCardTypeSchemaTool(ctx).execute({
    codeRef: ref,
  } as any);
  const attrs: any = r?.json?.attributes ?? { type: 'object', properties: {} };
  const props = { ...(attrs.properties ?? {}) };
  for (const k of ['cardInfo', 'cardThumbnailURL', 'thumbnailURL'])
    delete props[k];
  return { ...attrs, properties: props };
}

// a card's current values for the fields in a schema, as plain data
export function currentValues(card: any, schema: any) {
  const out: Record<string, unknown> = {};
  const keys = Object.keys(schema?.properties ?? {});
  for (const k of keys.length ? keys : Object.keys(card ?? {})) {
    try {
      const v = JSON.parse(JSON.stringify(card[k] ?? null));
      if (v !== null) out[k] = v;
    } catch {
      /* not plain data: leave it out */
    }
  }
  return out;
}

// "field: value" lines, a JSON object, or a JSON list of objects → a list of
// value sets, one per card
export function valueSets(
  text: string | null | undefined,
): Record<string, unknown>[] {
  const t = String(text ?? '').trim();
  if (!t) return [];
  if (/^[[{]/.test(t)) {
    const j = jsonOf(t);
    const list = Array.isArray(j)
      ? j
      : Array.isArray(j?.items)
        ? j.items
        : Array.isArray(j?.cards)
          ? j.cards
          : [j];
    return list.filter(
      (x: any) => x && typeof x === 'object' && !Array.isArray(x),
    );
  }
  const one: Record<string, unknown> = {};
  for (const line of t.split('\n')) {
    const i = line.indexOf(':');
    if (i <= 0) continue;
    const raw = line.slice(i + 1).trim();
    let v: unknown = raw;
    if (/^(-?\d+(\.\d+)?|true|false|null)$/.test(raw) || /^[[{"]/.test(raw)) {
      try {
        v = JSON.parse(raw);
      } catch {
        /* keep the words */
      }
    }
    one[line.slice(0, i).trim()] = v;
  }
  return Object.keys(one).length ? [one] : [];
}

// writes one card per value set and waits until each loads as a real card
export async function writeCards(
  env: { commandContext: any; store: any },
  realm: string,
  ref: Ref,
  sets: Record<string, unknown>[],
  opts: { folder?: string; nameBy?: string; schema?: any } = {},
) {
  const known = new Set(Object.keys(opts.schema?.properties ?? {}));
  const folder =
    (opts.folder ?? '').trim().replace(/^\/+|\/+$/g, '') || ref.name;
  const made: CardDef[] = [];
  const lines: string[] = [];
  for (const raw of sets) {
    const attrs: Record<string, unknown> = {};
    const dropped: string[] = [];
    for (const [k, v] of Object.entries(raw)) {
      if (known.size && !known.has(k)) dropped.push(k);
      else attrs[k] = v;
    }
    const firstText = Object.values(attrs).find(
      (v) => typeof v === 'string' && v.trim(),
    ) as string | undefined;
    const by = opts.nameBy ? attrs[opts.nameBy] : undefined;
    const name = String(
      by ??
        attrs.cardTitle ??
        attrs.title ??
        attrs.name ??
        firstText ??
        ref.name,
    ).slice(0, 60);
    try {
      const file: any = await new WriteTextFileCommand(
        env.commandContext,
      ).execute({
        path: `${folder}/${slug(name)}.json`,
        realm,
        content: JSON.stringify(
          {
            data: {
              type: 'card',
              attributes: attrs,
              meta: { adoptsFrom: ref },
            },
          },
          null,
          2,
        ),
        useNonConflictingFilename: true,
      } as any);
      const id = String(file?.fileIdentifier ?? '').replace(/\.json$/, '');
      // the new file takes a moment to index; until then the store hands back a stand-in
      let card: CardDef | undefined;
      for (let i = 0; i < 15 && !card; i++) {
        try {
          const got = await env.store?.get?.(id);
          if (got instanceof CardDef) card = got;
        } catch {
          /* not ready yet */
        }
        if (!card) await new Promise((r) => setTimeout(r, 800));
      }
      const note = dropped.length
        ? ` (left out ${dropped.join(', ')}: not fields of ${ref.name})`
        : '';
      if (card) {
        made.push(card);
        lines.push(`✓ ${titleOf(card)}${note}`);
      } else
        lines.push(
          `✗ ${name}: saved, but it didn’t load (check its fields)${note}`,
        );
    } catch (e: any) {
      lines.push(`✗ ${name}: ${e?.message ?? e}`);
    }
  }
  return { made, lines };
}
