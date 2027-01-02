// Web Request: calls a web address in the middle of a board and hands on what
// came back. For open APIs, the ones that need no key (weather, public data,
// Wikipedia, a workspace's own endpoints). It runs from the browser, so a site
// has to allow requests from other sites.
//
// Keys never go in this card (a card is saved as plain text in the
// workspace). For a service that needs a key, write a small card for that
// service with a `callApi` action (its address fixed in the code, its key
// slot `{{userKey}}`), and run it with Card Action: Boxel keeps the key and
// asks the person to approve it.
//
// Pick a part of the answer with a path like `current.temperature_2m` or
// `items.0.title`; a list comes out one item per line.
// Wave 2 of Card Cascade's commands.
import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import NumberField from '@cardstack/base/number';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { tracked } from '@glimmer/tracking';
import { eq } from '@cardstack/boxel-ui/helpers';
import GlobeIcon from '@cardstack/boxel-icons/globe';

type Env = {
  commandContext: any;
  store: any;
  say?: (t: string) => void;
};

export const METHODS = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE'] as const;
const SECRET_HEADER =
  /authorization|api[-_ ]?key|token|secret|cookie|password/i;

// "Name: value" lines → headers; a key-like header is refused
export function headersOf(text: string | null | undefined) {
  const out: Record<string, string> = {};
  for (const line of String(text ?? '').split('\n')) {
    const i = line.indexOf(':');
    if (i <= 0) continue;
    const name = line.slice(0, i).trim();
    if (!name) continue;
    if (SECRET_HEADER.test(name))
      throw new Error(
        `keys don’t go in a card (the “${name}” header). For a service that needs a key, use a service card run by Card Action, so Boxel keeps the key`,
      );
    out[name] = line.slice(i + 1).trim();
  }
  return out;
}

// a.b.0.c into a JSON value
export function pick(value: unknown, path: string | null | undefined): unknown {
  const p = String(path ?? '').trim();
  if (!p) return value;
  let v: any = value;
  for (const part of p.split('.').filter(Boolean)) {
    if (v == null) return undefined;
    v = Array.isArray(v) && /^\d+$/.test(part) ? v[Number(part)] : v[part];
  }
  return v;
}
const asText = (v: unknown): string =>
  v == null
    ? ''
    : typeof v === 'string'
      ? v
      : Array.isArray(v)
        ? v
            .map((x) => (typeof x === 'string' ? x : JSON.stringify(x)))
            .join('\n')
        : typeof v === 'object'
          ? JSON.stringify(v, null, 2)
          : String(v);

class WebView extends Component<typeof WebRequest> {
  @tracked busy = false;
  @tracked problem = '';
  methods = METHODS;

  get method() {
    return this.args.model.method || 'GET';
  }
  get hasBody() {
    return this.method !== 'GET';
  }
  get statusText() {
    const s = this.args.model.status;
    return typeof s === 'number' && s ? `status ${s}` : '';
  }
  setMethod = (ev: Event) => {
    this.args.model.method = (ev.target as HTMLSelectElement).value;
  };
  edit = (name: 'url' | 'headers' | 'body' | 'path', ev: Event) => {
    (this.args.model as any)[name] = (ev.target as HTMLInputElement).value;
  };
  sendNow = async () => {
    this.busy = true;
    this.problem = '';
    try {
      await this.args.model.cascadeRun!({
        commandContext: (this.args.context as any)?.commandContext,
        store: (this.args.context as any)?.store,
      });
    } catch (e: any) {
      this.problem = e?.message ?? String(e);
    } finally {
      this.busy = false;
    }
  };

  <template>
    <article class='web' data-web-request>
      <header>
        <span class='mark'>⇄</span>
        <strong>Web Request</strong>
        <span class='status'>{{this.statusText}}</span>
      </header>
      <div class='row'>
        <select
          aria-label='Method'
          data-web-method
          {{on 'change' this.setMethod}}
        >
          {{#each this.methods as |m|}}
            <option value={{m}} selected={{eq m this.method}}>{{m}}</option>
          {{/each}}
        </select>
        <input
          aria-label='Web address'
          placeholder='https://api.example.com/…'
          value={{@model.url}}
          data-web-url
          {{on 'input' (fn this.edit 'url')}}
        />
      </div>
      <textarea
        class='small'
        aria-label='Headers'
        placeholder='Headers, one per line: Accept: application/json (no keys)'
        value={{@model.headers}}
        data-web-headers
        {{on 'input' (fn this.edit 'headers')}}
      ></textarea>
      {{#if this.hasBody}}
        <textarea
          class='small'
          aria-label='Body'
          placeholder='The body: JSON or text'
          value={{@model.body}}
          data-web-body
          {{on 'input' (fn this.edit 'body')}}
        ></textarea>
      {{/if}}
      <input
        aria-label='The part to keep'
        placeholder='Keep only part of it, e.g. current.temperature_2m'
        value={{@model.path}}
        data-web-path
        {{on 'input' (fn this.edit 'path')}}
      />
      <section class='out' aria-live='polite'>
        {{#if this.problem}}
          <p class='problem'>{{this.problem}}</p>
        {{else if this.busy}}
          <p class='wait'>Sending…</p>
        {{else if @model.value}}
          <pre>{{@model.value}}</pre>
        {{else}}
          <p class='wait'>What comes back appears here after a run.</p>
        {{/if}}
      </section>
      <footer>
        <span class='hint'>Open APIs only. Keyed services: a service card + Card
          Action.</span>
        <button
          type='button'
          class='go'
          disabled={{this.busy}}
          data-web-now
          {{on 'click' this.sendNow}}
        >{{if this.busy 'Sending…' 'Send now'}}</button>
      </footer>
    </article>
    <style scoped>
      .web {
        height: 100%;
        box-sizing: border-box;
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 12px;
        background: var(--cc-surface, #16181d);
        color: #e4ebf7;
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
        color: #93c5fd;
      }
      header strong {
        font-size: 14px;
        flex: 1;
      }
      .status {
        color: #9fb0cc;
        font-size: 12px;
      }
      .row {
        display: flex;
        gap: 6px;
      }
      .row input {
        flex: 1;
        min-width: 0;
      }
      select,
      input,
      textarea {
        box-sizing: border-box;
        background: var(--cc-well, #0d0f12);
        color: #e4ebf7;
        border: 1px solid #263552;
        border-radius: 6px;
        padding: 5px 8px;
        font: inherit;
      }
      textarea {
        width: 100%;
        resize: none;
      }
      .small {
        min-height: 40px;
        font-family: ui-monospace, monospace;
        font-size: 12px;
      }
      select:focus-visible,
      input:focus-visible,
      textarea:focus-visible,
      button:focus-visible {
        outline: 2px solid #93c5fd;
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
          12px/1.4 ui-monospace,
          monospace;
      }
      .wait {
        margin: 0;
        color: #7a8aa6;
      }
      .problem {
        margin: 0;
        color: #fca5a5;
      }
      footer {
        display: flex;
        align-items: center;
        gap: 8px;
      }
      .hint {
        flex: 1;
        color: #7a8aa6;
        font-size: 11px;
      }
      .go {
        background: #93c5fd;
        color: #0f1522;
        border: 0;
        border-radius: 6px;
        padding: 5px 12px;
        font-weight: 600;
        cursor: pointer;
      }
      .go[disabled] {
        opacity: 0.6;
        cursor: default;
      }
    </style>
  </template>
}

export class WebRequest extends CardDef {
  static displayName = 'Web Request';
  static icon = GlobeIcon;
  static cascadeKind = 'step';
  // what a copy without results keeps (its settings); the rest is what a run made
  static cascadeInputs = ['method', 'url', 'headers', 'body', 'path'];
  // the fetch it calls (tests swap in a fake; card code gets the host's own
  // fetch, so replacing the page's doesn't reach it)
  static fetchWith: typeof fetch | undefined;
  // how long a request (and its answer) may take before the step gives up,
  // so a site that never answers can't hold the run
  static timeoutMs = 60_000;
  static cascadeLabels = {
    method: 'method (GET, POST…)',
    url: 'web address',
    headers: 'headers (Name: value lines, no keys)',
    body: 'body',
    path: 'the part to keep (a.b.0)',
    status: 'status',
    answer: 'everything that came back',
    value: 'the part it kept (a list: one per line)',
  };

  @field method = contains(StringField);
  @field url = contains(StringField);
  @field headers = contains(TextAreaField);
  @field body = contains(TextAreaField);
  @field path = contains(StringField);
  // out
  @field status = contains(NumberField);
  @field answer = contains(TextAreaField);
  @field value = contains(TextAreaField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: WebRequest) {
      try {
        return this.url ? new URL(this.url).host : 'Web Request';
      } catch {
        return 'Web Request';
      }
    },
  });

  clearResult() {
    this.status = undefined as unknown as number;
    this.answer = '';
    this.value = '';
  }

  cascadeSummary() {
    if (!this.status) return '';
    const v = (this.value ?? '').split('\n')[0];
    return `${this.status}${v ? ` · ${v.length > 40 ? `${v.slice(0, 40)}…` : v}` : ''}`;
  }

  async cascadeRun(_env: Env) {
    // every try starts empty, so a failed request never shows (or sends on)
    // the last one's answer
    this.clearResult();
    const url = (this.url ?? '').trim();
    if (!/^https?:\/\//i.test(url))
      throw new Error(
        'there is no web address (it should start with https://)',
      );
    const method = METHODS.includes((this.method ?? 'GET') as any)
      ? (this.method ?? 'GET')
      : 'GET';
    const headers = headersOf(this.headers);
    const body = method === 'GET' ? undefined : (this.body ?? '') || undefined;
    if (
      body &&
      !Object.keys(headers).some((h) => h.toLowerCase() === 'content-type')
    )
      headers['Content-Type'] = /^\s*[[{]/.test(body)
        ? 'application/json'
        : 'text/plain';
    const limit = WebRequest.timeoutMs;
    const timer = new AbortController();
    const clock = setTimeout(() => timer.abort(), limit);
    const tooSlow = () =>
      new Error(
        `the site didn’t answer within ${Math.round(limit / 1000)} seconds`,
      );
    let res: Response;
    let text: string;
    try {
      try {
        res = await (WebRequest.fetchWith ?? fetch)(url, {
          method,
          headers,
          body,
          signal: timer.signal,
        });
      } catch {
        if (timer.signal.aborted) throw tooSlow();
        throw new Error(
          'that site doesn’t take requests from other sites (or the address is wrong). Open APIs usually do; others need a service card run by Card Action',
        );
      }
      try {
        text = await res.text();
      } catch (e) {
        if (timer.signal.aborted) throw tooSlow();
        throw e;
      }
    } finally {
      clearTimeout(clock);
    }
    this.status = res.status;
    let data: unknown = text;
    try {
      data = JSON.parse(text);
    } catch {
      /* not JSON: keep the text */
    }
    this.answer =
      typeof data === 'string'
        ? text.slice(0, 20000)
        : JSON.stringify(data, null, 2).slice(0, 20000);
    const part = typeof data === 'string' ? data : pick(data, this.path);
    this.value = asText(part).slice(0, 20000);
    if (!res.ok)
      throw new Error(
        `the site answered ${res.status}${this.value ? `: ${this.value.slice(0, 120)}` : ''}`,
      );
  }

  static isolated = WebView;
  static embedded = WebView;
  static fitted = WebView;
}
