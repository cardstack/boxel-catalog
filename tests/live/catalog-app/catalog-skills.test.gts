import { module, test } from 'qunit';

import { catalogSkillNames, skillFileURL } from '../../../commands/utils';

import type { CommandContext } from '@cardstack/runtime-common';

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
        // The host reads a markdown file's metadata to decide whether it is
        // a skill, and skips it when its kind isn't `skill`.
        let response = await fetch(url, {
          headers: { Accept: 'application/vnd.card.file-meta+json' },
        });
        assert.strictEqual(
          response.status,
          200,
          `the skills realm serves ${name} at ${url}`,
        );
        if (!response.ok) {
          continue;
        }
        let { data } = await response.json();
        assert.strictEqual(
          data?.attributes?.kind,
          'skill',
          `${url} is a skill file`,
        );
      }
    });
  });
}
