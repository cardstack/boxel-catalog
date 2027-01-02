// Save File: writes words into the workspace as a file (a .md brief, a .txt,
// a .csv, .json), like Save Image at the end of a ComfyUI line. Each run
// writes a new file (name-2, name-3…) so earlier versions stay.
// Out comes the file, to wire into the next step's "files to read".
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
  realmURL,
} from '@cardstack/base/card-api';
import { FileDef } from '@cardstack/base/file-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import SaveIcon from '@cardstack/boxel-icons/save';
import WriteTextFileCommand from '@cardstack/boxel-host/tools/write-text-file';

type Env = { commandContext: any; store: any; say?: (t: string) => void };
const slug = (s: string) =>
  s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 60) || 'file';

class SaveView extends Component<typeof SaveFile> {
  edit = (name: 'fileName' | 'folder', ev: Event) => {
    (this.args.model as any)[name] = (ev.target as HTMLInputElement).value;
  };
  <template>
    <article class='sf' data-save-file>
      <header><span class='mark'>⤓</span><strong>Save File</strong><span
          class='what'
        >{{@model.savedAs}}</span></header>
      <div class='row'>
        <input
          aria-label='Folder'
          placeholder='folder (outputs)'
          value={{@model.folder}}
          {{on 'input' (fn this.edit 'folder')}}
        />
        <input
          aria-label='File name'
          placeholder='name.md'
          value={{@model.fileName}}
          data-sf-name
          {{on 'input' (fn this.edit 'fileName')}}
        />
      </div>
      <section class='out'>
        {{#if @model.text}}<pre>{{@model.preview}}</pre>{{else}}<p
            class='wait'
          >Wire in the words to save.</p>{{/if}}
      </section>
    </article>
    <style scoped>
      .sf {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #eceff2;
        font:
          13px/1.4 Inter,
          system-ui,
          sans-serif;
        overflow: hidden;
      }
      header {
        display: flex;
        align-items: baseline;
        gap: 8px;
      }
      .mark {
        color: #fcd34d;
      }
      .what {
        color: #a3abb5;
        font-size: 12px;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .row {
        display: flex;
        gap: 6px;
      }
      input {
        flex: 1;
        min-width: 0;
        box-sizing: border-box;
        background: var(--cc-well, #0d0f12);
        color: #eceff2;
        border: 1px solid #333a42;
        border-radius: 6px;
        padding: 5px 8px;
        font: inherit;
        font-size: 12px;
      }
      input:focus-visible {
        outline: 2px solid #fcd34d;
        outline-offset: 1px;
      }
      .out {
        flex: 1;
        min-height: 0;
        overflow: auto;
        background: var(--cc-well, #0d0f12);
        border-radius: 6px;
        padding: 8px 10px;
      }
      pre {
        margin: 0;
        white-space: pre-wrap;
        font:
          11px/1.45 ui-monospace,
          monospace;
      }
      .wait {
        margin: 0;
        color: #7f8893;
      }
    </style>
  </template>
}

// the folder to save into, as a plain path inside the workspace: no leading
// or trailing slashes, and no "." or ".." steps (a wired value can't climb
// out of where it points)
export function folderOf(raw: string | undefined | null) {
  return (
    String(raw ?? '')
      .split(/[\\/]+/)
      .map((step) => step.trim())
      .filter((step) => step && step !== '.' && step !== '..')
      .join('/') || 'outputs'
  );
}

export class SaveFile extends CardDef {
  static displayName = 'Save File';
  static icon = SaveIcon;
  static cascadeKind = 'out';
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['text', 'fileName', 'folder'];
  static cascadeLabels = {
    text: 'the words to save',
    fileName: 'file name (.md, .txt, .csv, .json)',
    folder: 'folder',
    file: 'the saved file',
  };

  @field text = contains(TextAreaField);
  @field fileName = contains(StringField);
  @field folder = contains(StringField);
  @field file = linksTo(FileDef);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: SaveFile) {
      return this.fileName ? `Save ${this.fileName}` : 'Save File';
    },
  });
  get savedAs() {
    return decodeURIComponent(
      String((this.file as any)?.id ?? '')
        .split('/')
        .pop() ?? '',
    );
  }
  get preview() {
    const t = this.text ?? '';
    return t.length > 3000 ? `${t.slice(0, 3000)}\n…` : t;
  }
  cascadeSummary() {
    return this.savedAs ? `saved ${this.savedAs}` : '';
  }
  async cascadeRun(env: Env) {
    const ctx = env.commandContext;
    if (!ctx)
      throw new Error('this view can’t save files; run it from its workspace');
    const text = this.text ?? '';
    if (!text.trim()) throw new Error('there are no words to save');
    const realm = (this as any)[realmURL]?.href;
    if (!realm) throw new Error('save the card in a workspace first');
    const raw = (this.fileName ?? '').trim() || 'notes.md';
    const ext = raw.match(/\.([a-z0-9]+)$/i)?.[1]?.toLowerCase() ?? 'md';
    const base = slug(raw.replace(/\.[a-z0-9]+$/i, ''));
    const folder = folderOf(this.folder);
    const r: any = await new WriteTextFileCommand(ctx).execute({
      path: `${folder}/${base}.${ext}`,
      realm,
      content: text,
      useNonConflictingFilename: true,
    } as any);
    const id = String(r?.fileIdentifier ?? '');
    let f: any;
    for (let i = 0; i < 15 && !(f instanceof FileDef); i++) {
      try {
        f = await env.store?.get?.(id);
      } catch {
        f = undefined;
      }
      if (!(f instanceof FileDef))
        await new Promise((res) => setTimeout(res, 700));
    }
    if (!(f instanceof FileDef))
      throw new Error('the file was saved but wouldn’t load');
    this.file = f;
    env.say?.(`Saved ${decodeURIComponent(id.split('/').pop() ?? '')}`);
  }

  static isolated = SaveView;
  static embedded = SaveView;
  static fitted = SaveView;
}
