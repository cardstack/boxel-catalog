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
import CaptureCardCommand from '@cardstack/boxel-host/tools/capture-card';
import DownloadFileToRealmCommand from '@cardstack/boxel-host/tools/download-file-to-realm';

export class CaptureThumbnailInput extends CardDef {
  // The card to screenshot, e.g. a listing's app card.
  @field card = linksTo(CardDef);
  @field format = contains(StringField); // isolated (default) | embedded
  // The page size it renders at, in CSS pixels.
  @field viewportWidth = contains(NumberField);
  @field viewportHeight = contains(NumberField);
  @field deviceScaleFactor = contains(NumberField);
  // Workspace to save into; the card's own when empty.
  @field realm = contains(StringField);
}

export class CaptureThumbnailResult extends CardDef {
  @field url = contains(StringField);
  @field path = contains(StringField);
  @field width = contains(NumberField);
  @field height = contains(NumberField);
}

// "AppListing/little-voices" -> "applisting-little-voices"
const nameOf = (id: string) =>
  new URL(id).pathname
    .split('/')
    .filter(Boolean)
    .slice(-2)
    .join('-')
    .toLowerCase()
    .replace(/[^a-z0-9-]+/g, '-');

// A screenshot of a card as the app renders it, taken by the realm server.
export default class CaptureThumbnailCommand extends Command<
  typeof CaptureThumbnailInput,
  typeof CaptureThumbnailResult
> {
  static actionVerb = 'Capture thumbnail';
  description =
    'Screenshot a card as the app renders it (isolated by default, or embedded) on the realm server, and save the PNG as thumbnails/<card>-capture.png in the workspace of the card (or `realm`), overwriting the last one.';

  async getInputType() {
    return CaptureThumbnailInput;
  }

  protected async run(
    input: CaptureThumbnailInput,
  ): Promise<CaptureThumbnailResult> {
    let ctx = this.commandContext as any;
    let card = input.card;
    if (!card?.id) throw new Error('card must link a saved card');
    let realm: string | undefined =
      input.realm || (card as any)[realmURL]?.href;
    if (!realm)
      throw new Error('pass realm: the workspace to save the screenshot in');
    let cap: any = await new CaptureCardCommand(ctx).execute({
      card,
      format: input.format || 'isolated',
      viewportWidth: input.viewportWidth,
      viewportHeight: input.viewportHeight,
      deviceScaleFactor: input.deviceScaleFactor,
    } as any);
    let shot = cap?.captures?.[0];
    if (!shot?.url)
      throw new Error(`the server returned no capture for ${card.id}`);
    let path = `thumbnails/${nameOf(card.id)}-capture.png`;
    let saved: any = await new DownloadFileToRealmCommand(ctx).execute({
      sourceUrl: shot.url,
      realm,
      path,
      useNonConflictingFilename: false,
    } as any);
    return new CaptureThumbnailResult({
      url: saved?.fileIdentifier,
      path,
      width: shot.width,
      height: shot.height,
    });
  }
}
