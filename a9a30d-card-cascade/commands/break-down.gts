// Break down: the agent's way in. Give it a card; it makes a Card Cascade
// board with that card on the right and the cards linked inside it (and
// theirs) laid out to its left, each wired into the field it fills. Nothing
// about the card itself changes. The agent then adds notes and explanations.
import { Command } from '@cardstack/runtime-common';
import { CardDef, field, contains, realmURL } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import GetCardCommand from '@cardstack/boxel-host/tools/get-card';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import { CardCascade, breakDownLayout } from '../card-cascade';

export class BreakDownInput extends CardDef {
  static displayName = 'Break Down Input';
  // the card to break down (its URL)
  @field cardId = contains(StringField);
  // the workspace to save the board in (its URL); defaults to the card's own
  @field realm = contains(StringField);
  @field boardName = contains(StringField);
  // how many levels of parts to follow, 1 to 3 (default 2)
  @field depth = contains(NumberField);
  // a Spec or a catalog Listing describes a card: break down that card instead
  // (default yes; set false to break down the Spec or Listing itself)
  @field unwrap = contains(BooleanField);
}

export default class BreakDownCommand extends Command<
  typeof BreakDownInput,
  typeof CardCascade
> {
  static actionVerb = 'Break down';
  description =
    'Make a Card Cascade board that breaks a card down into the cards linked inside it, each wired into the field it fills. Returns the new board.';

  async getInputType() {
    return BreakDownInput;
  }

  protected async run(input: BreakDownInput): Promise<CardCascade> {
    const cardId = (input.cardId ?? '').trim().replace(/\.json$/, '');
    if (!cardId)
      throw new Error('cardId is required: the URL of the card to break down');
    const card: any = await new GetCardCommand(this.commandContext).execute({
      cardId,
    } as any);
    if (!(card instanceof CardDef)) throw new Error(`${cardId} isn’t a card`);
    const { nodes, wires, root } = await breakDownLayout(card, {
      depth: input.depth || 2,
      unwrap: input.unwrap !== false,
    });
    const realm = (input.realm || (card as any)[realmURL]?.href || '').trim();
    if (!realm)
      throw new Error(
        'realm is required: the workspace URL to save the board in',
      );
    const board = new CardCascade({
      name: input.boardName || `${root.cardTitle ?? 'A card'}, broken down`,
      nodes,
      wires,
    });
    await new SaveCardCommand(this.commandContext).execute({
      card: board,
      realm,
    } as any);
    return board;
  }
}
