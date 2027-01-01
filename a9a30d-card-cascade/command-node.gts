// Command: one small step that runs a Boxel host command. Pick the command
// from the dropdown and the node's ports change to fit it (Get card takes a
// card link and gives a card; Write text file takes text and a path and gives
// a file). These are the simple, predictable commands (Wave 1): no AI, one
// clear result. Commands with many options get their own cards instead.
//
// The board draws a Command as a slim pill (static cascadeShape = 'pill') and
// asks it which ports to show (cascadePorts()).
import {
  CardDef,
  Component,
  FileDef,
  field,
  contains,
  linksTo,
  linksToMany,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import { on } from '@ember/modifier';
import { eq } from '@cardstack/boxel-ui/helpers';
import TerminalIcon from '@cardstack/boxel-icons/terminal';
import GetCardCommand from '@cardstack/boxel-host/tools/get-card';
import CopyCardCommand from '@cardstack/boxel-host/tools/copy-card';
import SaveCardCommand from '@cardstack/boxel-host/tools/save-card';
import ShowCardCommand from '@cardstack/boxel-host/tools/show-card';
import FetchCardJsonCommand from '@cardstack/boxel-host/tools/fetch-card-json';
import ReadTextFileCommand from '@cardstack/boxel-host/tools/read-text-file';
import WriteTextFileCommand from '@cardstack/boxel-host/tools/write-text-file';
import DownloadFileCommand from '@cardstack/boxel-host/tools/download-file-to-realm';
import CopyFileCommand from '@cardstack/boxel-host/tools/copy-file-to-realm';
import ShowFileCommand from '@cardstack/boxel-host/tools/show-file';
import SearchGoogleImagesCommand from '@cardstack/boxel-host/tools/search-google-images';
import { SearchCardsByTypeAndTitleCommand } from '@cardstack/boxel-host/commands/search-cards';

type Env = {
  commandContext: any;
  store: any;
  say?: (t: string) => void;
  viewCard?: (target: any, format?: string, opts?: any) => any;
};

type Spec = {
  id: string;
  label: string;
  group: 'Cards' | 'Files' | 'Web';
  ins: string[];
  outs: string[];
  // port names in this command's words
  labels: Record<string, string>;
  hint: string;
};

// the Wave 1 commands, in dropdown order
export const COMMANDS: Spec[] = [
  {
    id: 'get-card',
    label: 'Get card',
    group: 'Cards',
    ins: ['cardLink'],
    outs: ['result'],
    labels: { cardLink: 'card link', result: 'the card' },
    hint: 'Opens the card at a link.',
  },
  {
    id: 'find-cards',
    label: 'Find cards',
    group: 'Cards',
    ins: ['words', 'cardType'],
    outs: ['results', 'count'],
    labels: {
      words: 'title has',
      cardType: 'type (as shown)',
      results: 'cards found',
      count: 'how many',
    },
    hint: 'Searches the workspaces you can read by title and/or type.',
  },
  {
    id: 'copy-card',
    label: 'Copy card',
    group: 'Cards',
    ins: ['card', 'workspace'],
    outs: ['result'],
    labels: {
      card: 'card to copy',
      workspace: 'into workspace',
      result: 'the copy',
    },
    hint: 'Makes a new card with the same contents (in this workspace unless you name another).',
  },
  {
    id: 'save-card',
    label: 'Save card',
    group: 'Cards',
    ins: ['card'],
    outs: ['result'],
    labels: { card: 'card to save', result: 'the saved card' },
    hint: 'Saves the card as it is now.',
  },
  {
    id: 'show-card',
    label: 'Show card',
    group: 'Cards',
    ins: ['card'],
    outs: ['result'],
    labels: { card: 'card to show', result: 'the same card' },
    hint: 'Opens the card beside the board, then passes it on.',
  },
  {
    id: 'card-data',
    label: 'Card as data',
    group: 'Cards',
    ins: ['card'],
    outs: ['text'],
    labels: { card: 'card', text: 'its data (JSON)' },
    hint: 'Turns a card into its saved JSON, as text an AI step can read.',
  },
  {
    id: 'read-text',
    label: 'Read text file',
    group: 'Files',
    ins: ['path'],
    outs: ['text'],
    labels: { path: 'file path', text: 'what it says' },
    hint: 'Reads a text file in this workspace (or a full link).',
  },
  {
    id: 'write-text',
    label: 'Write text file',
    group: 'Files',
    ins: ['text', 'path'],
    outs: ['file'],
    labels: { text: 'what to write', path: 'file path', file: 'the file' },
    hint: 'Writes text to a file. An existing file keeps its name and the new one gets a number.',
  },
  {
    id: 'download',
    label: 'Download from web',
    group: 'Files',
    ins: ['url', 'path'],
    outs: ['file'],
    labels: { url: 'web link', path: 'save as', file: 'the file' },
    hint: 'Downloads a file from the web into this workspace.',
  },
  {
    id: 'copy-file',
    label: 'Copy file',
    group: 'Files',
    ins: ['file', 'workspace'],
    outs: ['copied'],
    labels: { file: 'file', workspace: 'into workspace', copied: 'the copy' },
    hint: 'Copies a file into another workspace.',
  },
  {
    id: 'show-file',
    label: 'Show file',
    group: 'Files',
    ins: ['file'],
    outs: ['file'],
    labels: { file: 'file' },
    hint: 'Opens the file beside the board, then passes it on.',
  },
  {
    id: 'find-images',
    label: 'Find images on the web',
    group: 'Web',
    ins: ['words'],
    outs: ['firstLink', 'links'],
    labels: {
      words: 'search words',
      firstLink: 'top image link',
      links: 'image links',
    },
    hint: 'Google image search. Gives picture links, one per line.',
  },
];

const specOf = (id: string | undefined) =>
  COMMANDS.find((c) => c.id === id) ?? COMMANDS[0];

// switch a step to another command. What the old command made goes: a field
// it gave out (and didn't take in) is its result, even when the new command
// takes that field in (Read text file's text isn't Write text file's text to
// write). What the person types in after the switch is theirs
export function switchCommand(model: any, id: string) {
  const was = specOf(model.command);
  if (was.id !== id)
    for (const f of was.outs)
      if (!was.ins.includes(f)) {
        let v: unknown;
        try {
          v = model[f];
        } catch {
          v = null;
        }
        model[f] = Array.isArray(v) ? [] : null;
      }
  model.command = id;
  model.status = '';
  model.failed = '';
}

const GROUPS = ['Cards', 'Files', 'Web'].map((g) => ({
  name: g,
  items: COMMANDS.filter((c) => c.group === g),
}));

const short = (e: any) =>
  String(e?.message ?? e)
    .split('\n')[0]
    .slice(0, 140);

class PillView extends Component<typeof Command> {
  groups = GROUPS;
  get spec() {
    return specOf(this.args.model.command);
  }
  pick = (ev: Event) => {
    switchCommand(this.args.model, (ev.target as HTMLSelectElement).value);
  };
  <template>
    <div class='pill' data-command-pill>
      <label class='pick'>
        <span class='sr'>Command</span>
        <select data-command-select {{on 'change' this.pick}}>
          {{#each this.groups as |g|}}
            <optgroup label={{g.name}}>
              {{#each g.items as |c|}}
                <option
                  value={{c.id}}
                  selected={{eq c.id this.spec.id}}
                >{{c.label}}</option>
              {{/each}}
            </optgroup>
          {{/each}}
        </select>
      </label>
      <p class='line {{if @model.failed "bad"}}' title={{this.spec.hint}}>
        {{if @model.status @model.status this.spec.hint}}
      </p>
    </div>
    <style scoped>
      .pill {
        display: flex;
        flex-direction: column;
        gap: 6px;
        padding: 8px 12px 10px;
        height: 100%;
        box-sizing: border-box;
        background: #1c2230;
        color: #e7eaf0;
        font-family: Inter, system-ui, sans-serif;
      }
      .pick select {
        width: 100%;
        min-height: 32px;
        padding: 0 10px;
        border: 1px solid #3a4354;
        border-radius: 999px;
        background: #121722;
        color: #e7eaf0;
        font:
          600 13px Inter,
          system-ui,
          sans-serif;
        cursor: pointer;
      }
      .pick select:focus-visible {
        outline: 2px solid #5be3ff;
        outline-offset: 2px;
      }
      .line {
        margin: 0;
        font-size: 11.5px;
        line-height: 1.35;
        color: #a9b1bf;
        overflow: hidden;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
      }
      .line.bad {
        color: #ff9b9b;
      }
      .sr {
        position: absolute;
        width: 1px;
        height: 1px;
        overflow: hidden;
        clip: rect(0 0 0 0);
      }
    </style>
  </template>
}

class FullView extends Component<typeof Command> {
  // the embedded view, shown in full; typed loosely because a format's
  // component expects more arguments than a template passes along
  get Pill(): any {
    return PillView;
  }
  get spec() {
    return specOf(this.args.model.command);
  }
  <template>
    <article class='full'>
      <p class='kind'>Command</p>
      <h1>{{this.spec.label}}</h1>
      <p class='hint'>{{this.spec.hint}}</p>
      <this.Pill @model={{@model}} @fields={{@fields}} @context={{@context}} />
    </article>
    <style scoped>
      .full {
        padding: 24px;
        max-width: 520px;
        font-family: Inter, system-ui, sans-serif;
      }
      .kind {
        margin: 0;
        font-size: 11px;
        font-weight: 700;
        letter-spacing: 0.1em;
        text-transform: uppercase;
        color: #5b6474;
      }
      h1 {
        margin: 4px 0 6px;
        font-size: 22px;
      }
      .hint {
        margin: 0 0 16px;
        color: #4b5563;
        font-size: 14px;
      }
    </style>
  </template>
}

export class Command extends CardDef {
  static displayName = 'Command';
  static icon = TerminalIcon;
  // the board draws it as a pill and asks it which ports to show
  static cascadeShape = 'pill';
  static cascadeHide = ['command', 'status', 'failed'];

  @field command = contains(StringField);
  // inputs (which ones show depends on the command)
  @field cardLink = contains(StringField);
  @field card = linksTo(CardDef);
  @field words = contains(StringField);
  @field cardType = contains(StringField);
  @field path = contains(StringField);
  @field url = contains(StringField);
  @field workspace = contains(StringField);
  // in and out
  @field text = contains(TextAreaField);
  @field file = linksTo(FileDef);
  // outputs
  @field copied = linksTo(FileDef);
  @field result = linksTo(CardDef);
  @field results = linksToMany(CardDef);
  @field count = contains(StringField);
  @field firstLink = contains(StringField);
  @field links = contains(TextAreaField);
  // what happened last time
  @field status = contains(StringField);
  @field failed = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: Command) {
      return specOf(this.command).label;
    },
  });

  // what a copy without results keeps: the command and its inputs. Everything
  // else (its outputs, the line saying how it went, what an earlier command
  // left behind) was made by a run. Which inputs those are depends on the
  // command, so the copy asks each Command, not its type
  cascadeInputFields() {
    return ['command', ...specOf(this.command).ins];
  }

  // the ports this command uses, in its own words
  cascadePorts() {
    const s = specOf(this.command);
    return { ins: s.ins, outs: s.outs, labels: s.labels };
  }

  async cascadeRun(env: Env) {
    const ctx = env.commandContext;
    if (!ctx)
      throw new Error(
        'this view can’t run commands; run it from its workspace',
      );
    const s = specOf(this.command);
    const here = (this as any)[realmURL]?.href as string | undefined;
    const need = (v: unknown, what: string) => {
      if (v === undefined || v === null || v === '')
        throw new Error(`${s.label} needs ${what}`);
      return v as any;
    };
    this.failed = '';
    try {
      switch (s.id) {
        case 'get-card': {
          const id = String(need(this.cardLink, 'a card link'))
            .trim()
            .replace(/\.json$/, '');
          this.result = (await new GetCardCommand(ctx).execute({
            cardId: id,
          } as any)) as any;
          this.status = `Got “${(this.result as any)?.cardTitle ?? 'the card'}”`;
          break;
        }
        case 'find-cards': {
          if (!this.words && !this.cardType)
            throw new Error('Find cards needs a title or a type');
          const r: any = await new SearchCardsByTypeAndTitleCommand(
            ctx,
          ).execute({
            cardTitle: this.words || undefined,
            cardType: this.cardType || undefined,
          } as any);
          const ids: string[] = (r?.cardIds ?? []).slice(0, 24);
          const cards = (
            await Promise.all(
              ids.map((id) => env.store?.get?.(id).catch(() => null)),
            )
          ).filter((c: any) => c instanceof CardDef);
          this.results = cards as any;
          this.count = String((r?.cardIds ?? []).length);
          this.status = `Found ${this.count}${(r?.cardIds ?? []).length > 24 ? ' (kept the first 24)' : ''}`;
          break;
        }
        case 'copy-card': {
          const card = need(this.card, 'a card to copy');
          const r: any = await new CopyCardCommand(ctx).execute({
            sourceCard: card,
            targetRealm: this.workspace || here,
          } as any);
          this.result = await env.store?.get?.(r.newCardId);
          this.status = `Copied to ${shortPath(r.newCardId)}`;
          break;
        }
        case 'save-card': {
          const card = need(this.card, 'a card to save');
          await new SaveCardCommand(ctx).execute({
            card,
            realm: card[realmURL]?.href,
          } as any);
          this.result = card;
          this.status = `Saved “${card.cardTitle ?? 'the card'}”`;
          break;
        }
        case 'show-card': {
          const card = need(this.card, 'a card to show');
          await new ShowCardCommand(ctx).execute({ cardId: card.id } as any);
          this.result = card;
          this.status = `Opened “${card.cardTitle ?? 'the card'}”`;
          break;
        }
        case 'card-data': {
          const card = need(this.card, 'a card');
          const r: any = await new FetchCardJsonCommand(ctx).execute({
            cardIdentifier: card.id,
          } as any);
          this.text = JSON.stringify(r?.document ?? r, null, 2);
          this.status = `${this.text.length.toLocaleString()} characters of JSON`;
          break;
        }
        case 'read-text': {
          const path = need(this.path, 'a file path');
          const r: any = await new ReadTextFileCommand(ctx)
            .execute({ realm: here, path } as any)
            .catch((e: any) => {
              throw new Error(
                /error reading file/i.test(String(e?.message ?? e))
                  ? `there’s no file at ${path} in this workspace (or it can’t be read as text)`
                  : String(e?.message ?? e),
              );
            });
          this.text = r?.content ?? '';
          this.status = `Read ${this.text.length.toLocaleString()} characters`;
          break;
        }
        case 'write-text': {
          const r: any = await new WriteTextFileCommand(ctx).execute({
            content: String(need(this.text, 'something to write')),
            realm: here,
            path: need(this.path, 'a file path'),
            useNonConflictingFilename: true,
          } as any);
          this.file = (await fileAt(env, r.fileIdentifier)) as FileDef;
          this.status = `Wrote ${shortPath(r.fileIdentifier)}${
            this.file
              ? ''
              : ' (a .json file in a workspace is read as a card, so there’s no file to pass on)'
          }`;
          break;
        }
        case 'download': {
          const url = String(need(this.url, 'a web link'));
          const name =
            this.path || url.split('?')[0].split('/').pop() || 'download';
          const r: any = await new DownloadFileCommand(ctx)
            .execute({
              sourceUrl: url,
              realm: here,
              path: name,
              useNonConflictingFilename: true,
            } as any)
            .catch((e: any) => {
              throw new Error(
                /failed to fetch/i.test(String(e?.message ?? e))
                  ? 'that site doesn’t let other sites download from it (or the link is wrong). Links to raw files on GitHub, or files in a workspace, work'
                  : String(e?.message ?? e),
              );
            });
          this.file = (await fileAt(env, r.fileIdentifier)) as FileDef;
          this.status = `Saved ${shortPath(r.fileIdentifier)}`;
          break;
        }
        case 'copy-file': {
          const f = need(this.file, 'a file');
          const r: any = await new CopyFileCommand(ctx).execute({
            sourceFileIdentifier: f.id,
            targetRealm: need(this.workspace, 'a workspace to copy into'),
          } as any);
          // the copy goes out on its own port; the file it copied stays put
          this.copied = (await fileAt(env, r.newFileIdentifier)) as FileDef;
          this.status = `Copied to ${shortPath(r.newFileIdentifier)}`;
          break;
        }
        case 'show-file': {
          const f = need(this.file, 'a file');
          // beside the board, as the file's own view; Code mode only when
          // the board isn't in a workspace that can open stacks
          if (typeof env.viewCard === 'function') {
            await env.viewCard(new URL(f.id), 'isolated', {
              type: 'file',
              openCardInRightMostStack: true,
            });
          } else {
            await new ShowFileCommand(ctx).execute({
              fileIdentifier: f.id,
            } as any);
          }
          this.status = `Opened ${shortPath(f.id)}`;
          break;
        }
        case 'find-images': {
          const r: any = await new SearchGoogleImagesCommand(ctx).execute({
            query: need(this.words, 'search words'),
            maxResults: 8,
          } as any);
          const urls: string[] = (r?.images ?? [])
            .map((i: any) => i.imageUrl)
            .filter(Boolean);
          this.links = urls.join('\n');
          this.firstLink = urls[0] ?? '';
          this.status = `${urls.length} image link${urls.length === 1 ? '' : 's'}`;
          break;
        }
      }
      env.say?.(this.status ?? '');
    } catch (e) {
      this.failed = 'yes';
      this.status = short(e);
      throw e;
    }
  }

  cascadeSummary() {
    return this.status ?? '';
  }

  static isolated = FullView;
  static embedded = PillView;
  static fitted = PillView;
}

// the file at a link, or null (a .json file in a workspace is a card, not a file)
async function fileAt(env: Env, id: string) {
  const got = await env.store?.get?.(id).catch(() => null);
  return got instanceof FileDef ? got : null;
}

function shortPath(id: string | undefined) {
  if (!id) return '';
  try {
    return decodeURIComponent(
      new URL(id).pathname.split('/').slice(3).join('/'),
    );
  } catch {
    return id;
  }
}
