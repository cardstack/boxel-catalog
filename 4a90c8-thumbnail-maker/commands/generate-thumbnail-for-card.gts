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
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';
import PatchCardInstanceCommand from '@cardstack/boxel-host/tools/patch-card-instance';
import GenerateThumbnailCommand from './generate-thumbnail';

/* @ts-expect-error import.meta is valid ESM */
const here: string = import.meta.url;

const HERE = new URL('../', here).href; // where this app's code lives

export class GenerateThumbnailForCardInput extends CardDef {
  @field card = linksTo(CardDef); // any saved card; a catalog listing is one case
  @field cardUrl = contains(StringField); // or its URL (loaded through the app's store, so in the app only)
  @field brief = linksTo(CardDef); // optional: fill this ThumbnailGenerator instead of making a new one
  @field format = contains(StringField); // youtube | poster | tile; from the card's kind when empty
  @field llmModel = contains(StringField);
  @field realm = contains(StringField); // workspace a new brief is written to; the card's own when empty
  @field count = contains(NumberField); // variants; 6 when empty, 0 = only write the brief
}

export class GenerateThumbnailForCardResult extends CardDef {
  @field briefId = contains(StringField);
  @field ids = contains(StringField);
  @field made = contains(NumberField);
  @field failed = contains(StringField);
}

// The per-kind moves from section 5c of the design-thumbnail skill, one line each.
const MOVES: Record<string, string[]> = {
  AppListing: [
    'Screenshot leads: crop to the one subject, full-bleed or a tilted window (5b)',
    'One real figure from the screenshot as a chip',
  ],
  CardListing: [
    'Show ONE card as an object: its screenshot framed as a card, large, tilted 6–10°, on one flat colour from its palette',
    'A second card peeking behind says "many"; no app chrome',
  ],
  FieldListing: [
    'The field enlarged 3–4× inside a simple card silhouette, the field lit, the rest grey bars',
    'Headline names what it holds, not the word "field"',
  ],
  SkillListing: [
    'Kind × idea: the skill doing its job, its real input (screens) becoming its real output, the AI hand (sparkle or one mono line of its instruction) between',
    'Series look: the same small SKILL chip top-left and the same input → output arrow on every skill',
    'Headline is the outcome the reader gets, not the skill name; never a lone metaphor object',
  ],
  ThemeListing: [
    'Kind × idea: the same sample card rendered in the theme, so themes compare like for like',
    '"Aa" in its heading font and a strip of its five chart colours',
    'Series look: the sample card in the same place on every theme tile',
  ],
  card: [
    'Pick the lead by what the card is (5c): a face, a full-bleed image, its render as a tilted window with one real number, or a metaphor object',
    "Don't repeat the card's title verbatim; the grid prints it under the tile",
  ],
};
MOVES.ComponentListing = MOVES.FieldListing;
MOVES.Skill = MOVES.SkillListing;
MOVES.Theme = MOVES.ThemeListing;
MOVES.StructuredTheme = MOVES.ThemeListing;

const VIDEO = /video|post|talk|episode/i;
const kindOf = (card: any): string =>
  (card.constructor as any)?.displayName ?? card.constructor?.name ?? 'Card';
const isListing = (kind: string) => /Listing$/.test(kind);
// "**Paste** a URL. More" -> "Paste a URL."
const firstSentence = (s?: string) => {
  let t = String(s ?? '')
    .replace(/[*_#>[\]\x60]/g, '')
    .replace(/\s+/g, ' ')
    .trim();
  t = t.match(/^.*?[.!?](\s|$)/)?.[0].trim() ?? t;
  return t.length > 90 ? `${t.slice(0, 88).replace(/\s+\S*$/, '')}…` : t;
};
// ".../AppListing/little-voices" -> "applisting-little-voices"
const slugOf = (id: string) =>
  new URL(id).pathname
    .split('/')
    .filter(Boolean)
    .slice(-2)
    .join('-')
    .toLowerCase()
    .replace(/[^a-z0-9-]+/g, '-');
const b64 = (s: string) => btoa(unescape(encodeURIComponent(s)));

// Any card -> a ThumbnailGenerator (title, summary, the card(s) to show as screens)
// -> generate-thumbnail's N variants on that brief's contact sheet.
export default class GenerateThumbnailForCardCommand extends Command<
  typeof GenerateThumbnailForCardInput,
  typeof GenerateThumbnailForCardResult
> {
  static actionVerb = 'Generate thumbnail for card';
  description =
    "Brief any card for a thumbnail and generate variants: maps its title to the headline, its summary to the kicker, the card itself (a listing: the cards it sells, its examples) to screens, which generate-thumbnail captures fresh per run, links it as the brief's source, then runs generate-thumbnail. Pass `brief` to fill an existing ThumbnailGenerator; `count: 0` only writes the brief.";

  async getInputType() {
    return GenerateThumbnailForCardInput;
  }

  protected async run(
    input: GenerateThumbnailForCardInput,
  ): Promise<GenerateThumbnailForCardResult> {
    let ctx = this.commandContext as any;
    let load = async (id: string) => {
      let got = await ctx.store?.get?.(id);
      if (!got?.id)
        throw new Error(
          `could not load ${id}${ctx.store ? '' : ' (no card store here: run it in the app)'}`,
        );
      return got;
    };
    let card: any = input.card?.id
      ? input.card
      : input.cardUrl
        ? await load(input.cardUrl.replace(/\.json$/, ''))
        : null;
    if (!card?.id) throw new Error('card (or cardUrl) must name a saved card');
    let kind = kindOf(card);
    let listing = isListing(kind);
    let title =
      card.cardInfo?.name || card.cardTitle || card.name || card.title || '';

    // screens: the cards to show (generate-thumbnail captures them per run). A listing shows the
    // cards it sells (its examples), else itself; any other card shows itself.
    // Photos are real photos only: the card's own images and thumbnail are not copied.
    let screens: string[] = listing
      ? (card.examples ?? []).map((c: any) => c?.id).filter(Boolean)
      : [];
    if (!screens.length) screens = [card.id];

    let attributes = {
      subject: `${kind} · ${title}`,
      format:
        input.format || (listing || !VIDEO.test(kind) ? 'tile' : 'youtube'),
      headline: title,
      kicker: firstSentence(
        card.cardInfo?.summary ||
          card.cardDescription ||
          card.summary ||
          card.description,
      ),
      moves: MOVES[kind] ?? MOVES.card,
    };
    let rel = (name: string, urls: string[]) =>
      Object.fromEntries(
        urls.map((u, i) => [`${name}.${i}`, { links: { self: u } }]),
      );
    // ponytail: a re-brief with fewer screens than before leaves the old extra links; clear them by hand if it matters
    let relationships = {
      source: { links: { self: card.id } },
      ...rel('screens', screens),
    };

    let brief: any = input.brief;
    if (brief?.id) {
      // fill the given brief in place; its verdicts, studio and variants stay
      await new PatchCardInstanceCommand(ctx, {
        cardType: CardDef,
      } as any).execute({
        cardId: brief.id,
        patch: { attributes, relationships },
      } as any);
      if (ctx.store?.get) brief = await load(brief.id); // the patched brief, not the instance we were handed
    } else {
      let doc = {
        data: {
          type: 'card',
          attributes: {
            ...attributes,
            cardInfo: { name: `Thumbnail · ${title}` },
          },
          relationships,
          meta: {
            adoptsFrom: {
              module: `${HERE}thumbnail-generator`,
              name: 'ThumbnailGenerator',
            },
          },
        },
      };
      let realm: string | undefined = input.realm || card[realmURL]?.href;
      if (!realm)
        throw new Error('pass realm: the workspace to save the brief in');
      let w: any = await new WriteBinaryFileCommand(ctx).execute({
        path: `ThumbnailGenerator/${slugOf(card.id)}.json`,
        realm,
        base64Content: b64(JSON.stringify(doc, null, 2)),
        contentType: 'application/vnd.card+json',
        useNonConflictingFilename: true,
      } as any);
      let id = String(
        w?.fileIdentifier ??
          `${realm}ThumbnailGenerator/${slugOf(card.id)}.json`,
      ).replace(/\.json$/, '');
      brief = input.count === 0 ? { id } : await load(id);
    }
    if (input.count === 0)
      return new GenerateThumbnailForCardResult({ briefId: brief.id, made: 0 });

    let r: any = await new GenerateThumbnailCommand(ctx).execute({
      brief,
      count: input.count || 6,
      llmModel: input.llmModel,
    } as any);
    return new GenerateThumbnailForCardResult({
      briefId: brief.id,
      ids: r?.ids,
      made: r?.made,
      failed: r?.failed,
    });
  }
}
