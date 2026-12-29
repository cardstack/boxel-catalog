// Run a board: the agent's ▶ Run. The run happens on screen, in the board the
// user has open (cards run in the browser, with the user's own AI credits), so
// the board is opened first if it isn't showing. Returns the run log.
import { Command } from '@cardstack/runtime-common';
import { CardDef, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import BooleanField from '@cardstack/base/boolean';
import ShowCardCommand from '@cardstack/boxel-host/tools/show-card';
import { openBoards } from '../board-stage';

export class RunBoardInput extends CardDef {
  static displayName = 'Run Board Input';
  // the board to run (its URL)
  @field boardId = contains(StringField);
  // run even if the board says it's already running somewhere else (ask the
  // user first: two runs at once overwrite each other's cards)
  @field anyway = contains(BooleanField);
}

export class RunBoardResult extends CardDef {
  static displayName = 'Run Board Result';
  @field boardId = contains(StringField);
  // the run log: one line per step, then how it ended
  @field log = contains(StringField);
}

const wait = (ms: number) => new Promise((r) => setTimeout(r, ms));

export default class RunBoardCommand extends Command<
  typeof RunBoardInput,
  typeof RunBoardResult
> {
  static actionVerb = 'Run board';
  description =
    'Press ▶ Run on a Card Cascade board and wait for it to finish: values go down the wires and every card does its work (AI steps spend the user’s credits). Opens the board on screen first if needed. Returns the run log, one line per step, ending with Finished, Held at a checkpoint, or Stopped.';

  async getInputType() {
    return RunBoardInput;
  }

  protected async run(input: RunBoardInput): Promise<RunBoardResult> {
    const boardId = (input.boardId ?? '').trim().replace(/\.json$/, '');
    if (!boardId)
      throw new Error('boardId is required: the URL of the board to run');
    let board = openBoards.get(boardId);
    if (!board) {
      await new ShowCardCommand(this.commandContext).execute({
        cardId: boardId,
      } as any);
      for (let i = 0; i < 40 && !board; i++) {
        await wait(500);
        board = openBoards.get(boardId);
      }
    }
    if (!board)
      throw new Error(
        `Couldn’t open ${boardId} on screen to run it. Ask the user to open the board, then try again.`,
      );
    const log = await board.run(!!input.anyway);
    return new RunBoardResult({ boardId, log });
  }
}
