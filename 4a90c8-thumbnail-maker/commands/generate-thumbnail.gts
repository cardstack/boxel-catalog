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
import OneShotLlmRequestCommand from '@cardstack/boxel-host/tools/one-shot-llm-request';
import ReadBinaryFileCommand from '@cardstack/boxel-host/tools/read-binary-file';
import WriteBinaryFileCommand from '@cardstack/boxel-host/tools/write-binary-file';
import CaptureCardCommand from '@cardstack/boxel-host/tools/capture-card';
import DownloadFileToRealmCommand from '@cardstack/boxel-host/tools/download-file-to-realm';
import { renderHtml } from './html-to-thumbnail';

/* @ts-expect-error import.meta is valid ESM */
const here: string = import.meta.url;

const SKILL = new URL('../Skill/design-thumbnail.json', here).href;

// brief.format -> canvas size, ThumbnailExperiment.style, Thumbnail Editor format key
// ponytail: a 1:1 tile is stored as style 'youtube' (ThumbnailExperiment has no square style yet)
export const SIZES: Record<
  string,
  { w: number; h: number; style: string; studio: string }
> = {
  youtube: { w: 1280, h: 720, style: 'youtube', studio: 'yt-thumb' },
  poster: { w: 1000, h: 1500, style: 'poster', studio: 'poster' },
  tile: { w: 1080, h: 1080, style: 'youtube', studio: '1:1' },
};
export const sizeOf = (format?: string) => SIZES[format ?? ''] ?? SIZES.youtube;

export class GenerateThumbnailInput extends CardDef {
  @field brief = linksTo(CardDef); // a ThumbnailGenerator
  @field count = contains(NumberField); // variants to make; 6 when empty
  @field llmModel = contains(StringField);
}

export class GenerateThumbnailResult extends CardDef {
  @field ids = contains(StringField); // the new ThumbnailExperiment ids, one per line
  @field made = contains(NumberField);
  @field failed = contains(StringField); // why any variant was dropped
}

const NO_TERMINAL = `
You are running inside Boxel, with no terminal: skip section 4's render script, rembg and photo searches; Boxel renders your HTML itself.
Use ONLY the image URLs given in the brief (absolute URLs, as given). Photos are not cut out: crop them with object-fit/object-position, masks, clip-path, gradients, filters and blend modes.
Every part carries a data-layer tag as section 3 says, and every visible element sits inside a tagged part: leave nothing untagged (an untagged panel or scrim drops to the very bottom layer in the Editor). A panel or scrim is its own part (art or accent), tagged like any other. Google Fonts via <link> only, Latin fonts only.`;

const b64 = (s: string) => btoa(unescape(encodeURIComponent(s)));
const text = (r: any) => String(r?.output ?? r?.attributes?.output ?? '');

async function ask(
  ctx: any,
  model: string,
  systemPrompt: string,
  userPrompt: string,
) {
  return text(
    await new OneShotLlmRequestCommand(ctx).execute({
      systemPrompt,
      userPrompt,
      skillCardIds: [],
      llmModel: model,
    } as any),
  );
}

// Brief -> N contrasting HTML variants (AI, per the design-thumbnail skill) -> PNG each ->
// a ThumbnailExperiment each, linked to the brief, so it lands on the brief's contact sheet.
export default class GenerateThumbnailCommand extends Command<
  typeof GenerateThumbnailInput,
  typeof GenerateThumbnailResult
> {
  static actionVerb = 'Generate thumbnails';
  description =
    "Generate N (default 6) contrasting thumbnail variants for a ThumbnailGenerator: captures each screen card's live render to renders/ in the brief's workspace, then the AI writes data-layer HTML following the design-thumbnail skill, each is rendered to PNG in renders/ and saved as a ThumbnailExperiment (gen-*) linked to the brief, so it shows on the brief's contact sheet.";

  async getInputType() {
    return GenerateThumbnailInput;
  }

  protected async run(
    input: GenerateThumbnailInput,
  ): Promise<GenerateThumbnailResult> {
    let ctx = this.commandContext as any;
    let brief: any = input.brief;
    if (!brief?.id) throw new Error('brief must link a ThumbnailGenerator');
    // everything is written to the workspace the brief is saved in
    let realm: string | undefined = brief[realmURL]?.href;
    if (!realm) throw new Error('the brief has no workspace: save it first');
    let n = Math.max(1, Math.min(12, Math.round(input.count || 6)));
    let model = input.llmModel || 'anthropic/claude-sonnet-4.6';
    let size = sizeOf(brief.format);

    let skillJson = await new ReadBinaryFileCommand(ctx).execute({
      fileIdentifier: SKILL,
    } as any);
    let bin = atob((skillJson as any).base64Content);
    let skill = JSON.parse(
      new TextDecoder().decode(Uint8Array.from(bin, (c) => c.charCodeAt(0))),
    );
    let system = `${skill.data.attributes.instructions}\n\n${NO_TERMINAL}`;

    let run = Date.now().toString(36);
    let failed: string[] = [];
    // screens are cards: capture each one's live isolated render to a run-named PNG (readers cache PNGs by URL)
    let shots = await Promise.allSettled(
      (brief.screens ?? []).slice(0, 3).map(async (card: any, i: number) => {
        let cap: any = await new CaptureCardCommand(ctx).execute({
          card,
          format: 'isolated',
          viewportWidth: 1280,
          viewportHeight: 900,
        } as any);
        let sourceUrl = cap?.captures?.[0]?.url;
        if (!sourceUrl)
          throw new Error(`could not capture ${card.cardTitle ?? card.id}`);
        let path = `renders/gen-${run}-screen-${i + 1}.png`;
        await new DownloadFileToRealmCommand(ctx).execute({
          sourceUrl,
          realm,
          path,
          useNonConflictingFilename: false,
        } as any);
        return `- screen (the live "${card.cardTitle ?? 'card'}" card, 1280×900): ${realm}${path}`;
      }),
    );
    shots.forEach(
      (r: any) =>
        r.status === 'rejected' &&
        failed.push(String(r.reason?.message ?? r.reason)),
    );
    let images = [
      ...(brief.photos ?? []).map(
        (p: any) =>
          `- photo: ${p.url ?? p.id}${p.width ? ` (${p.width}×${p.height})` : ''}`,
      ),
      ...shots
        .filter((r) => r.status === 'fulfilled')
        .map((r: any) => r.value as string),
    ].join('\n');
    let briefText = [
      `Subject: ${brief.subject || brief.headline || ''}`,
      `Format: ${brief.format || 'youtube'}, ${size.w}×${size.h}px`,
      brief.headline && `Headline idea: ${brief.headline}`,
      brief.kicker && `Kicker: ${brief.kicker}`,
      brief.moves?.length &&
        `Moves asked for:\n${brief.moves.map((m: string) => `- ${m}`).join('\n')}`,
      images
        ? `Images you may use:\n${images}`
        : 'No images: draw everything in HTML/CSS/SVG.',
    ]
      .filter(Boolean)
      .join('\n');

    // 1. N concepts in one call, so they contrast with each other
    let planRaw = await ask(
      ctx,
      model,
      system,
      `${briefText}\n\nPlan ${n} thumbnails for this brief that contrast hard with each other, so the set tests ${n} different ideas, not one idea ${n} times. No two share a lead move, a layout (split, centred, full-bleed photo, tiny figure in a vast field, type only, framed poster…), a palette or headline words. Each headline is 3 words max, a different hook each, and never breaks a word across lines. Answer with JSON only: an array of ${n} objects {"title": string, "headline": string, "moves": [move names], "layout": string, "palette": string, "concept": one sentence}.`,
    );
    let plan: any[] = JSON.parse(
      planRaw.slice(planRaw.indexOf('['), planRaw.lastIndexOf(']') + 1),
    );
    plan = plan.slice(0, n);

    // 2. each concept -> HTML -> PNG -> ThumbnailExperiment, in parallel
    let write = (path: string, base64Content: string, contentType: string) =>
      new WriteBinaryFileCommand(ctx).execute({
        path,
        realm,
        base64Content,
        contentType,
        useNonConflictingFilename: false,
      } as any);
    let results = await Promise.allSettled(
      plan.map(async (c, i) => {
        let raw = await ask(
          ctx,
          model,
          system,
          `${briefText}\n\nBuild this one: "${c.title}". Headline: "${c.headline ?? ''}". Moves: ${(c.moves ?? []).join(', ')}. Layout: ${c.layout ?? ''}. Palette: ${c.palette ?? ''}. ${c.concept}\nThe body is exactly ${size.w}×${size.h}px. Answer with the complete HTML document only, from <!doctype html> to </html>.`,
        );
        let m =
          raw.match(/<!doctype html[\s\S]*<\/html>/i) ??
          raw.match(/<html[\s\S]*<\/html>/i);
        if (!m) throw new Error(`"${c.title}": no HTML in the answer`);
        let html = m[0];
        let slug = `gen-${run}-${i + 1}`;
        let png = await renderHtml(html, size.w, size.h, ctx);
        let bytes = new Uint8Array(await png.arrayBuffer());
        let s = '';
        for (let k = 0; k < bytes.length; k += 0x8000)
          s += String.fromCharCode(...bytes.subarray(k, k + 0x8000));
        // a new PNG name per run: readers cache PNGs by URL
        await write(`renders/${slug}.png`, btoa(s), 'image/png');
        let card = {
          data: {
            type: 'card',
            attributes: {
              title: c.title,
              style: size.style,
              subject: brief.subject || brief.headline || '',
              html,
              inspiration: c.concept,
              patternNotes: [
                ...(c.moves ?? []),
                c.layout && `Layout: ${c.layout}`,
                c.palette && `Palette: ${c.palette}`,
              ]
                .filter(Boolean)
                .map((x: string) => `- ${x}`)
                .join('\n'),
              cardInfo: { name: c.title },
            },
            relationships: {
              png: { links: { self: `../renders/${slug}.png` } },
              brief: { links: { self: brief.id } },
            },
            meta: {
              adoptsFrom: {
                module: new URL('../thumbnail-experiment', here).href,
                name: 'ThumbnailExperiment',
              },
            },
          },
        };
        await write(
          `ThumbnailExperiment/${slug}.json`,
          b64(JSON.stringify(card, null, 2)),
          'application/vnd.card+json',
        );
        return `${realm}ThumbnailExperiment/${slug}`;
      }),
    );
    let ids = results
      .filter((r) => r.status === 'fulfilled')
      .map((r: any) => r.value as string);
    failed.push(
      ...results
        .filter((r) => r.status === 'rejected')
        .map((r: any) => String(r.reason?.message ?? r.reason)),
    );
    if (plan.length < n) failed.push(`the AI planned ${plan.length} of ${n}`);
    if (!ids.length) throw new Error(`no variant made: ${failed.join('; ')}`);
    return new GenerateThumbnailResult({
      ids: ids.join('\n'),
      made: ids.length,
      failed: failed.join('\n'),
    });
  }
}
