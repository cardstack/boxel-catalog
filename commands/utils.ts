import { baseRealm } from '@cardstack/runtime-common';
import type { CommandContext, Loader } from '@cardstack/runtime-common';
import type * as BaseCommandModule from 'https://cardstack.com/base/command';

/**
 * Every skill in the skills realm that catalog commands attach to an AI room.
 * `skillFileURL` accepts only these names, so a new one has to be added here,
 * and the catalog's live tests check that each one resolves.
 */
export const catalogSkillNames = [
  'boxel',
  'boxel-environment',
  'source-code-editing',
  'catalog-listing',
] as const;

export type CatalogSkillName = (typeof catalogSkillNames)[number];

/**
 * The URL of a skill's `SKILL.md` in the skills realm. The skills realm serves
 * each skill at `<name>/SKILL.md`. The URL is resolved to an absolute one, as
 * the host does for its own skills: a skill links to its reference files
 * relative to its own location, and only an absolute id anchors that.
 */
export function skillFileURL(
  commandContext: CommandContext,
  skillName: CatalogSkillName,
): string {
  return getLoaderService(commandContext)
    .loader.getVirtualNetwork()!
    .toURLHref(`@cardstack/skills/${skillName}/SKILL.md`);
}

export function getLoaderService(_commandContext: CommandContext): {
  loader: Loader;
} {
  // The realm Loader injects itself as `import.meta.loader` into every
  // evaluated module — see packages/base/card-serialization.ts for the
  // canonical use of this pattern in realm-served .ts files. When
  // type-checking as CommonJS, tsc rejects `import.meta`, but this file
  // is only ever loaded via our realm Loader.
  // @ts-ignore
  return { loader: (import.meta as any).loader as Loader };
}

export function loadCommandModule(
  commandContext: CommandContext,
): Promise<typeof BaseCommandModule> {
  const loader = getLoaderService(commandContext).loader;
  return loader.import<typeof BaseCommandModule>(`${baseRealm.url}command`);
}
