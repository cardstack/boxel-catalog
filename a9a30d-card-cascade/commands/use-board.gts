// Use this board: the agent's way to copy a Card Cascade board into a
// workspace, code and all (see ../copy-board). Returns where the copy is.
import { Command } from '@cardstack/runtime-common';
import { CardDef, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import BooleanField from '@cardstack/base/boolean';
import { copyBoard } from '../copy-board';

export class UseBoardInput extends CardDef {
  static displayName = 'Use Board Input';
  // the board to copy (its URL)
  @field boardId = contains(StringField);
  // the workspace to copy it into (its URL)
  @field realm = contains(StringField);
  // the folder in that workspace (default: from the board's name)
  @field folder = contains(StringField);
  // keep what the cards made: pictures, scores, rounds (default no)
  @field keepResults = contains(BooleanField);
}

export class UseBoardResult extends CardDef {
  static displayName = 'Use Board Result';
  // the copied board's URL
  @field boardId = contains(StringField);
  @field folder = contains(StringField);
  @field summary = contains(StringField);
}

export default class UseBoardCommand extends Command<
  typeof UseBoardInput,
  typeof UseBoardResult
> {
  static actionVerb = 'Use this board';
  description =
    'Copy a Card Cascade board into a workspace: the board, the cards on it and all the code they need, into one folder, so the copy works on its own and never changes when the original does. Results (pictures, scores) are left out unless keepResults is true.';

  async getInputType() {
    return UseBoardInput;
  }

  protected async run(input: UseBoardInput): Promise<UseBoardResult> {
    const boardId = (input.boardId ?? '').trim().replace(/\.json$/, '');
    const realm = (input.realm ?? '').trim();
    if (!boardId)
      throw new Error('boardId is required: the URL of the board to copy');
    if (!realm)
      throw new Error('realm is required: the workspace URL to copy it into');
    const r = await copyBoard(this.commandContext, boardId, {
      realm,
      folder: input.folder ?? undefined,
      keepResults: !!input.keepResults,
    });
    return new UseBoardResult({
      boardId: r.boardId,
      folder: r.folder,
      summary: `Copied ${r.cards} cards, ${r.code} code files and ${r.files} files into ${r.folder}/.`,
    });
  }
}
