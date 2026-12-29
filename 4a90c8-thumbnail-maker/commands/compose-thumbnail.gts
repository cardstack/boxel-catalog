import { Command } from '@cardstack/runtime-common';
import {
  CardDef,
  contains,
  field,
  linksTo,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import AuthedFetchCommand from '@cardstack/boxel-host/tools/authed-fetch';
import { ThumbnailEditor, composeThumbnail } from '../thumbnail-editor';

export class ComposeThumbnailInput extends CardDef {
  @field studio = linksTo(ThumbnailEditor);
  // optional: also set the PNG as this card's thumbnail
  @field target = linksTo(CardDef);
}

export class ComposeThumbnailResult extends CardDef {
  @field url = contains(StringField);
  @field path = contains(StringField);
  @field width = contains(NumberField);
  @field height = contains(NumberField);
  @field targetUrl = contains(StringField);
}

// The studio as the realm has it now. A headless run (`boxel run-command`)
// can hold an older copy of the card from an earlier job, so read the index.
async function currentStudio(card: any, ctx: any) {
  let id: string = card.id;
  let r: any = await new AuthedFetchCommand(ctx).execute({
    url: id,
    acceptHeader: 'application/vnd.card+json',
  } as any);
  let data = r?.body?.data;
  if (!r?.ok || !data)
    throw new Error(`couldn't read ${id} (${r?.status ?? 'no response'})`);
  let rel = data.relationships ?? {};
  let file = (key: string) => {
    let self = rel[key]?.links?.self;
    if (!self) return undefined;
    let url = new URL(self, id).href;
    return { id: url, url };
  };
  let a = data.attributes ?? {};
  return {
    ...a,
    id,
    [realmURL]: card[realmURL],
    media: file('media'),
    layers: (a.layers ?? []).map((l: any, i: number) => ({
      ...l,
      image: file(`layers.${i}.image`),
      file: file(`layers.${i}.file`),
    })),
  };
}

// The studio's own Compose thumbnail button, callable from the AI assistant
// (text layers draw in their own `font`, loaded from this realm's fonts/)
// or `boxel run-command`: the same code draws the same PNG.
export default class ComposeThumbnailCommand extends Command<
  typeof ComposeThumbnailInput,
  typeof ComposeThumbnailResult
> {
  static actionVerb = 'Compose thumbnail';
  description =
    "Draw a Thumbnail Editor card's layers at its format's exact size and save the PNG as thumbnails/<card>.png in the editor's workspace, overwriting the last one. Pass `target` (any card) to also save the PNG beside it and set it as that card's thumbnail. Returns the PNG's url.";

  async getInputType() {
    return ComposeThumbnailInput;
  }

  protected async run(
    input: ComposeThumbnailInput,
  ): Promise<ComposeThumbnailResult> {
    if (!input.studio?.id)
      throw new Error('studio must link a Thumbnail Editor card');
    let ctx = this.commandContext;
    let out = await composeThumbnail(
      await currentStudio(input.studio, ctx),
      ctx,
      {
        target: input.target?.id ? input.target : undefined,
      },
    );
    return new ComposeThumbnailResult(out);
  }
}
