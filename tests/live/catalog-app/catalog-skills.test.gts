import { module, test } from 'qunit';

import { catalogSkillNames, skillFileURL } from '../../../commands/utils';

import type { CommandContext } from '@cardstack/runtime-common';

// The frontmatter that makes a markdown file a skill: `boxel:` with
// `kind: skill` under it.
function isSkillFile(source: string): boolean {
  if (!source.startsWith('---\n')) {
    return false;
  }
  let end = source.indexOf('\n---', 3);
  let frontmatter = end === -1 ? '' : source.slice(0, end);
  return /^boxel:\n(?:[ \t]+.*\n)*?[ \t]+kind: skill[ \t]*$/m.test(
    frontmatter + '\n',
  );
}

export function runTests() {
  module('Catalog | skills catalog commands attach', function () {
    // The skills realm is a separate repository that moves on its own, so a
    // skill a command names can disappear or be renamed with no change here.
    // A skill that doesn't load is skipped without an error, and the room
    // opens without it.
    test('every skill catalog commands attach is a skill the skills realm serves', async function (assert) {
      // skillFileURL resolves through this module's own loader; it doesn't
      // read the command context.
      let commandContext = undefined as unknown as CommandContext;
      for (let name of catalogSkillNames) {
        let url = skillFileURL(commandContext, name);
        assert.ok(
          url.startsWith('http') && url.endsWith(`/${name}/SKILL.md`),
          `${name} resolves to an absolute SKILL.md URL: ${url}`,
        );
        let response = await fetch(url, {
          headers: { Accept: 'application/vnd.card+source' },
        });
        assert.strictEqual(
          response.status,
          200,
          `the skills realm serves ${name} at ${url}`,
        );
        if (!response.ok) {
          continue;
        }
        let source = await response.text();
        assert.ok(
          isSkillFile(source),
          `${url} declares boxel.kind: skill in its frontmatter`,
        );
      }
    });
  });
}
