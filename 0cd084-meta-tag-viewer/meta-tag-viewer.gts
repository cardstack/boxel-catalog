import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import TextAreaField from '@cardstack/base/text-area';
import DateTimeField from '@cardstack/base/datetime';
import UrlField from '@cardstack/base/url';
import enumField from '@cardstack/base/enum';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { FittedCard } from '@cardstack/boxel-ui/components';
import { Button } from '@cardstack/pretui/components/button';
import { Input } from '@cardstack/pretui/components/input';
import { Textarea } from '@cardstack/pretui/components/textarea';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import { Callout } from '@cardstack/pretui/components/callout';

// ---------------------------------------------------------------------------
// Parsing — pure functions, shared by every format.
// ---------------------------------------------------------------------------

interface Tag {
  key: string;
  value: string;
  html: string;
}

interface Row {
  key: string;
  value: string;
  state: 'ok' | 'missing' | 'duplicate' | 'empty';
  note: string;
}

interface Finding {
  tone: 'danger' | 'warning' | 'success' | 'info';
  text: string;
}

interface Analysis {
  hasSource: boolean;
  isHtml: boolean;
  rows: Row[];
  warnings: string[];
  findings: Finding[];
  title: string;
  description: string;
  image: string;
  siteName: string;
  domain: string;
  twitterCard: string;
  displayUrl: string;
  url: string; // the address this analysis came from
}

const VIDEO_EXT = /\.(mp4|webm|mov|m4v|ogv|mkv)(?:[?#]|$)/i;
const IMPORTANT = ['og:title', 'og:image', 'og:description', 'twitter:card'];
// Keys a page may legitimately repeat: several values are not a conflict.
const REPEATABLE =
  /^(article:tag|og:(image|video|audio)(:.+)?|icon|apple-touch-icon|alternate.*)$/;
// Responses with a <head> to read. image/svg+xml is XML but not a page.
const HTML_TYPE = /^\s*(text\/html|application\/xhtml\+xml)/i;
const KEEP_LINK =
  /(^|\s)(canonical|icon|apple-touch-icon|mask-icon|alternate)(\s|$)/i;

function relevantTags(doc: Document): Element[] {
  return [...doc.querySelectorAll('title, meta, link')].filter((el) => {
    let tag = el.tagName.toLowerCase();
    // An inline SVG's <title> names an icon, not the page.
    if (tag === 'title') return !el.closest('svg');
    if (tag === 'link') return KEEP_LINK.test(el.getAttribute('rel') ?? '');
    let name = (
      el.getAttribute('property') ??
      el.getAttribute('name') ??
      ''
    ).toLowerCase();
    return (
      name === 'description' ||
      name === 'theme-color' ||
      name.startsWith('og:') ||
      name.startsWith('twitter:') ||
      name.startsWith('article:')
    );
  });
}

// Keep only the head tags a crawler reads, so a stored result stays small
// (the Boxel host shell carries ~100 KB of config meta otherwise).
export function extractHead(html: string): string {
  let doc = new DOMParser().parseFromString(html, 'text/html');
  return relevantTags(doc)
    .map((el) => el.outerHTML)
    .join('\n');
}

function readTags(html: string): Tag[] {
  let doc = new DOMParser().parseFromString(html, 'text/html');
  return relevantTags(doc).map((el) => {
    let tag = el.tagName.toLowerCase();
    if (tag === 'title') {
      return {
        key: 'title',
        value: el.textContent?.trim() ?? '',
        html: el.outerHTML,
      };
    }
    if (tag === 'link') {
      let rel = (el.getAttribute('rel') ?? '').toLowerCase().trim();
      let type = el.getAttribute('type');
      let key = rel === 'alternate' && type ? `alternate (${type})` : rel;
      return { key, value: el.getAttribute('href') ?? '', html: el.outerHTML };
    }
    let key = (
      el.getAttribute('property') ??
      el.getAttribute('name') ??
      ''
    ).toLowerCase();
    return { key, value: el.getAttribute('content') ?? '', html: el.outerHTML };
  });
}

function resolveUrl(value: string, base: string): string {
  if (!value) return '';
  try {
    return new URL(value, base || undefined).href;
  } catch {
    return value;
  }
}

function hostOf(url: string): string {
  try {
    return new URL(url).host;
  } catch {
    return url;
  }
}

export function analyze(input: {
  url: string;
  html: string | undefined;
  isHtml: boolean;
  contentType: string;
  hasSource: boolean;
  status?: number;
}): Analysis {
  let { url, html, isHtml, contentType, status } = input;
  let tags = isHtml && html ? readTags(html) : [];
  let first = (key: string) =>
    tags.find((t) => t.key === key && t.value.trim())?.value.trim() ?? '';
  let pick = (...keys: string[]) => keys.map(first).find(Boolean) ?? '';

  let isVideo = VIDEO_EXT.test(url) || /^video\//i.test(contentType);
  let important = isVideo ? [...IMPORTANT, 'og:video'] : IMPORTANT;

  let rawImage = pick(
    'og:image',
    'og:image:url',
    'og:image:secure_url',
    'twitter:image',
    'twitter:image:src',
  );
  let ogUrl = first('og:url');
  let base = url || ogUrl;

  // One row per distinct key, in document order, then the missing important ones.
  let rows: Row[] = [];
  let seen = new Map<string, Tag[]>();
  for (let t of tags) {
    seen.set(t.key, [...(seen.get(t.key) ?? []), t]);
  }
  for (let [key, list] of seen) {
    let values = [...new Set(list.map((t) => t.value.trim()))];
    let value = list.find((t) => t.value.trim())?.value.trim() ?? '';
    let state: Row['state'] = 'ok';
    let note = '';
    if (!value) {
      state = 'empty';
      note = 'present but empty';
    } else if (!list[0].value.trim()) {
      state = 'duplicate';
      note = `the first of ${list.length} tags is empty — a crawler that reads the first one gets nothing`;
    } else if (values.length > 1 && REPEATABLE.test(key)) {
      note = `${values.length} values`;
    } else if (values.length > 1) {
      state = 'duplicate';
      note = `${list.length} tags with ${values.length} different values — most crawlers take the first`;
    }
    if (value && /image|icon|apple-touch|canonical|og:url|video/.test(key)) {
      let abs = resolveUrl(value, base);
      if (abs !== value)
        note = note
          ? `${note}; resolves to ${abs}`
          : `relative — resolves to ${abs}`;
    }
    rows.push({ key, value, state, note });
  }
  let warnings = important.filter(
    (k) =>
      !(k === 'og:video'
        ? pick(
            'og:video',
            'og:video:url',
            'og:video:secure_url',
            'twitter:player',
          )
        : first(k)),
  );
  for (let key of warnings) {
    // A present-but-empty tag already has its row above.
    if (!seen.has(key))
      rows.push({ key, value: '', state: 'missing', note: 'not in the page' });
  }

  let findings: Finding[] = [];
  let ct = contentType.split(';')[0].trim() || 'unknown';
  if (input.hasSource && status && (status < 200 || status > 299)) {
    findings.push({
      tone: 'danger',
      text: `The server answered ${status} — this is an error page, and crawlers show no preview for one whatever tags it carries.`,
    });
  }
  if (input.hasSource && !isHtml) {
    findings.push({
      tone: 'danger',
      text: `Crawler gets raw ${ct} bytes — no meta tags. Services that inline direct media links (Discord, Telegram) may play it; X, LinkedIn and Facebook will show a bare link.`,
    });
  }
  if (isHtml) {
    if (first('title') === 'Boxel' && !first('og:title')) {
      findings.push({
        tone: 'danger',
        text: 'Title is the host-app default "Boxel" and there are no og: tags — the page is the bare host shell; no head tags were injected for this path.',
      });
    }
    if (!rawImage) {
      findings.push({
        tone: 'danger',
        text: 'No og:image — previews will have no thumbnail.',
      });
    } else if (!/^https?:\/\//i.test(rawImage)) {
      findings.push({
        tone: 'warning',
        text: `og:image is relative ("${rawImage}") — Facebook and LinkedIn need an absolute URL.`,
      });
    }
    if (!first('og:title'))
      findings.push({
        tone: 'warning',
        text: 'No og:title — previews fall back to <title> or the bare URL.',
      });
    if (!first('og:description'))
      findings.push({
        tone: 'warning',
        text: 'No og:description — previews will have no summary line.',
      });
    let card = first('twitter:card');
    if (!card) {
      findings.push({
        tone: 'warning',
        text: 'No twitter:card — X falls back to a small summary card, or no card at all.',
      });
    } else if (card === 'summary_large_image' && !rawImage) {
      findings.push({
        tone: 'warning',
        text: 'twitter:card is summary_large_image but there is no image to show.',
      });
    }
    if (isVideo && warnings.includes('og:video')) {
      findings.push({
        tone: 'warning',
        text: 'This is a video URL but the page has no og:video or twitter:player — no service will play it inline from this page.',
      });
    }
    for (let r of rows) {
      if (r.state === 'duplicate')
        findings.push({ tone: 'info', text: `${r.key}: ${r.note}.` });
    }
    if (!warnings.length)
      findings.push({ tone: 'success', text: 'Every key tag is present.' });
  }

  let displayUrl = ogUrl || url;
  return {
    hasSource: input.hasSource,
    isHtml,
    rows,
    warnings,
    findings,
    title: pick('og:title', 'twitter:title', 'title'),
    description: pick('og:description', 'twitter:description', 'description'),
    image: resolveUrl(rawImage, base),
    siteName: first('og:site_name'),
    domain: hostOf(displayUrl),
    twitterCard: first('twitter:card'),
    displayUrl,
    url,
  };
}

function analysisOf(m: Partial<MetaTagViewer> | undefined): Analysis {
  let paste = m?.mode === 'paste';
  let contentType = paste ? 'text/html' : (m?.fetchedContentType ?? '');
  let hasSource = paste
    ? Boolean(m?.pastedHtml?.trim())
    : Boolean(m?.fetchedAt) && !m?.fetchError;
  return analyze({
    url: (paste ? m?.url : m?.fetchedUrl || m?.url)?.trim() ?? '',
    html: paste ? m?.pastedHtml : m?.fetchedHead,
    isHtml: paste || HTML_TYPE.test(contentType),
    contentType,
    hasSource,
    status: paste ? undefined : m?.fetchedStatus,
  });
}

const MODE_OPTIONS = [
  { value: 'fetch', label: 'Fetch' },
  { value: 'paste', label: 'Paste HTML' },
];
const ACCEPT_OPTIONS = [
  { value: 'text/html', label: 'text/html' },
  { value: '*/*', label: '*/*' },
];

const ModeField = enumField(StringField, {
  displayName: 'Source',
  options: MODE_OPTIONS,
});
const AcceptField = enumField(StringField, {
  displayName: 'Accept header',
  options: ACCEPT_OPTIONS,
});

// The URL is saved card data that someone else may copy into a shell:
// only http(s) URLs are shown, single-quoted so nothing in them expands.
export function curlCommand(rawUrl: string | undefined): string {
  let raw = rawUrl?.trim() ?? '';
  let url = /^https?:\/\//i.test(raw) ? raw.replace(/'/g, `'\\''`) : '<url>';
  return `curl -sL -A "Twitterbot/1.0" -H "Accept: text/html" -- '${url}'`;
}

const eq = (a: unknown, b: unknown) => a === b;
const plural = (n: number, word: string) => `${n} ${word}${n === 1 ? '' : 's'}`;

// ---------------------------------------------------------------------------

class Isolated extends Component<typeof MetaTagViewer> {
  @tracked busy = false;

  get a() {
    return analysisOf(this.args.model);
  }
  get mode() {
    return this.args.model?.mode === 'paste' ? 'paste' : 'fetch';
  }
  get isPaste() {
    return this.mode === 'paste';
  }
  get accept() {
    return this.args.model?.accept === '*/*' ? '*/*' : 'text/html';
  }
  get acceptHint() {
    return this.accept === 'text/html'
      ? 'Accept: text/html — what a crawler asking for a page gets. A published Boxel realm answers with the host-app HTML shell, with the file or card’s prerendered head tags injected.'
      : 'Accept: */* — for a path with an extension (e.g. .mp4) a published Boxel realm answers with the raw file bytes.';
  }
  get noUrl() {
    return !this.args.model?.url?.trim();
  }
  get curlCommand() {
    return curlCommand(this.args.model?.url);
  }
  get showResponse() {
    return !this.isPaste && Boolean(this.args.model?.fetchedAt);
  }
  get fetchFailed() {
    return !this.isPaste && Boolean(this.args.model?.fetchError);
  }
  get contentLength() {
    let n = this.args.model?.fetchedContentLength;
    if (n == null) return 'not sent';
    if (n < 1024) return `${n} B`;
    if (n < 1024 * 1024) return `${(n / 1024).toFixed(1)} KB (${n} B)`;
    return `${(n / 1024 / 1024).toFixed(1)} MB (${n} B)`;
  }
  get fetchedAtLabel() {
    let d = this.args.model?.fetchedAt;
    return d ? new Date(d).toLocaleString() : '';
  }
  // The host autosaves edits to a card it is showing; saveCard (when the
  // host passes it) only makes the write immediate. What cannot save is a
  // read-only view — a published site or a realm without write access.
  get canSave() {
    return this.args.canEdit !== false;
  }
  get isLargeX() {
    return (
      this.a.twitterCard === 'summary_large_image' && Boolean(this.a.image)
    );
  }

  save() {
    let id = this.args.model.id;
    if (id) this.args.saveCard?.(id);
  }

  setMode = (value: string) => {
    this.args.model.mode = value;
    this.save();
  };
  setAccept = (value: string) => {
    this.args.model.accept = value;
    this.save();
  };
  setUrl = (value: string) => {
    this.args.model.url = value;
  };
  setPasted = (value: string) => {
    this.args.model.pastedHtml = value;
  };
  saveNow = () => this.save();

  fetchNow = async () => {
    let m = this.args.model;
    let url = m.url?.trim();
    if (!url || this.busy) return;
    this.busy = true;
    // The selector can change while the request runs or afterwards; the
    // stored result keeps the header it was actually fetched with.
    let accept = this.accept;
    let controller = new AbortController();
    try {
      // Plain browser fetch — no realm auth, the same anonymous request a
      // crawler makes (minus its User-Agent, which a browser cannot set).
      let res = await globalThis.fetch(url, {
        headers: { Accept: accept },
        redirect: 'follow',
        credentials: 'omit',
        signal: controller.signal,
      });
      let type = res.headers.get('content-type') ?? '';
      m.fetchedUrl = res.url || url;
      m.fetchedStatus = res.status;
      m.fetchedContentType = type;
      let length = res.headers.get('content-length');
      m.fetchedContentLength = length ? Number(length) : undefined;
      if (HTML_TYPE.test(type)) {
        m.fetchedHead = extractHead(await res.text());
      } else {
        m.fetchedHead = '';
        controller.abort(); // headers are all we need; do not download the video
      }
      m.fetchError = '';
    } catch (e) {
      m.fetchedUrl = url;
      m.fetchedStatus = 0;
      m.fetchedContentType = '';
      m.fetchedContentLength = undefined;
      m.fetchedHead = '';
      m.fetchError = e instanceof Error ? `${e.name}: ${e.message}` : String(e);
    } finally {
      m.fetchedAccept = accept;
      m.fetchedAt = new Date();
      this.busy = false;
      this.save();
    }
  };

  <template>
    <article class='mtv'>
      <header class='head'>
        <p class='eyebrow'>Link preview inspector</p>
        <h1>Meta Tag Viewer</h1>
        <p class='lede'>What X, LinkedIn, Facebook, Slack and Discord read when
          this URL is posted.</p>
      </header>

      <section class='controls' aria-label='Source'>
        <SegmentedControl
          @label='Source'
          @options={{MODE_OPTIONS}}
          @value={{this.mode}}
          @onValueChange={{this.setMode}}
        />
        {{#if this.isPaste}}
          <Textarea
            class='paste'
            @value={{@model.pastedHtml}}
            @onInput={{this.setPasted}}
            @placeholder='Paste the page HTML, or just its <head>'
            aria-label='Page HTML'
            {{on 'change' this.saveNow}}
          />
          <Input
            @type='url'
            @value={{@model.url}}
            @onInput={{this.setUrl}}
            @placeholder='Page URL — used to resolve relative image paths'
            aria-label='Page URL'
            {{on 'change' this.saveNow}}
          />
          <p class='hint'>Grab the HTML a crawler sees with
            <code class='cmd'>{{this.curlCommand}}</code></p>
        {{else}}
          <div class='fetch-row'>
            <Input
              class='url'
              @type='url'
              @value={{@model.url}}
              @onInput={{this.setUrl}}
              @placeholder='https://your-site.boxel.site/clip.mp4'
              aria-label='URL to fetch'
            />
            <SegmentedControl
              @label='Accept header'
              @options={{ACCEPT_OPTIONS}}
              @value={{this.accept}}
              @onValueChange={{this.setAccept}}
            />
            <Button
              @tone='primary'
              @appearance='accent'
              @busy={{this.busy}}
              @busyLabel='Fetching'
              @disabled={{this.noUrl}}
              {{on 'click' this.fetchNow}}
            >Fetch</Button>
          </div>
          <p class='hint'>{{this.acceptHint}}</p>
        {{/if}}
        {{#unless this.canSave}}
          <p class='hint refuse'>Read-only view — fetch and paste still work,
            but nothing is stored on the card.</p>
        {{/unless}}
      </section>

      {{#if this.showResponse}}
        <section class='response' aria-label='Response'>
          <dl>
            <div><dt>Status</dt><dd>{{if
                  this.fetchFailed
                  '—'
                  @model.fetchedStatus
                }}</dd></div>
            <div><dt>content-type</dt><dd>{{if
                  @model.fetchedContentType
                  @model.fetchedContentType
                  '—'
                }}</dd></div>
            <div><dt>content-length</dt><dd>{{this.contentLength}}</dd></div>
            <div><dt>Fetched</dt><dd>{{this.fetchedAtLabel}}{{#if
                  @model.fetchedAccept
                }} · Accept {{@model.fetchedAccept}}{{/if}}</dd></div>
          </dl>
          {{#if @model.fetchedUrl}}<p
              class='final-url'
            >{{@model.fetchedUrl}}</p>{{/if}}
        </section>
      {{/if}}

      {{#if this.fetchFailed}}
        <Callout @tone='danger' @title='The browser could not read this URL'>
          <p>{{@model.fetchError}}</p>
          <p>Most sites outside Boxel block cross-origin reads (CORS). Switch to
            <strong>Paste HTML</strong>
            and paste the output of:</p>
          <code class='cmd'>{{this.curlCommand}}</code>
        </Callout>
      {{/if}}

      {{#if this.a.hasSource}}
        <section class='findings' aria-label='Findings'>
          <h2>Findings</h2>
          <ul>
            {{#each this.a.findings as |f|}}
              <li class='finding tone-{{f.tone}}'>{{f.text}}</li>
            {{/each}}
          </ul>
        </section>

        {{#if this.a.isHtml}}
          <section class='previews' aria-label='Previews'>
            <h2>How it unfurls</h2>
            <div class='preview-grid'>
              <figure class='pv'>
                <figcaption>X ·
                  {{if
                    this.a.twitterCard
                    this.a.twitterCard
                    'no twitter:card'
                  }}</figcaption>
                {{#if this.isLargeX}}
                  <div class='x-large'>
                    <img class='img wide' src={{this.a.image}} alt='' />
                    <span class='x-domain'>{{this.a.domain}}</span>
                  </div>
                  <p class='x-under'>From {{this.a.domain}}</p>
                {{else}}
                  <div class='x-summary'>
                    {{#if this.a.image}}
                      <img class='img square' src={{this.a.image}} alt='' />
                    {{else}}
                      <div class='noimg square'>No image</div>
                    {{/if}}
                    <div class='x-text'>
                      <span class='muted'>{{this.a.domain}}</span>
                      <strong class='clamp-1'>{{if
                          this.a.title
                          this.a.title
                          this.a.displayUrl
                        }}</strong>
                      <span class='muted clamp-2'>{{this.a.description}}</span>
                    </div>
                  </div>
                {{/if}}
              </figure>

              <figure class='pv'>
                <figcaption>LinkedIn / Facebook</figcaption>
                <div class='fb'>
                  {{#if this.a.image}}
                    <img class='img wide' src={{this.a.image}} alt='' />
                  {{else}}
                    <div class='noimg wide'>No og:image — no thumbnail</div>
                  {{/if}}
                  <div class='fb-text'>
                    <span class='caps'>{{this.a.domain}}</span>
                    <strong class='clamp-2'>{{if
                        this.a.title
                        this.a.title
                        this.a.displayUrl
                      }}</strong>
                    {{#if this.a.description}}<span
                        class='muted clamp-1'
                      >{{this.a.description}}</span>{{/if}}
                  </div>
                </div>
              </figure>

              <figure class='pv'>
                <figcaption>Slack</figcaption>
                <div class='slack'>
                  <strong class='slack-site'>{{if
                      this.a.siteName
                      this.a.siteName
                      this.a.domain
                    }}</strong>
                  <span class='slack-title'>{{if
                      this.a.title
                      this.a.title
                      this.a.displayUrl
                    }}</span>
                  {{#if this.a.description}}<span
                      class='clamp-3'
                    >{{this.a.description}}</span>{{/if}}
                  {{#if this.a.image}}
                    <img class='img slack-img' src={{this.a.image}} alt='' />
                  {{else}}
                    <div class='noimg slack-img'>No image</div>
                  {{/if}}
                </div>
              </figure>
            </div>
          </section>

          <section class='tags' aria-label='Tags'>
            <h2>Tags
              <span class='count'>{{plural
                  this.a.warnings.length
                  'warning'
                }}</span></h2>
            <div class='table-wrap'>
              <table>
                <thead><tr><th scope='col'>Tag</th><th scope='col'>Value</th><th
                      scope='col'
                    >Status</th></tr></thead>
                <tbody>
                  {{#each this.a.rows as |r|}}
                    <tr class='row-{{r.state}}'>
                      <th scope='row'><code>{{r.key}}</code></th>
                      <td class='val'>{{r.value}}{{#if r.note}}<span
                            class='note'
                          >{{r.note}}</span>{{/if}}</td>
                      <td class='state'>{{if
                          (eq r.state 'ok')
                          'ok'
                          r.state
                        }}</td>
                    </tr>
                  {{/each}}
                </tbody>
              </table>
            </div>
          </section>
        {{/if}}
      {{else}}
        <p class='empty'>{{if
            this.isPaste
            'Paste some HTML to see its tags.'
            'Enter a URL and press Fetch.'
          }}</p>
      {{/if}}
    </article>

    <style scoped>
      .mtv {
        height: 100%;
        overflow-y: auto;
        padding: var(--boxel-sp-xl);
        display: flex;
        flex-direction: column;
        gap: var(--boxel-sp-lg);
        container-type: inline-size;
        container-name: mtv;
      }
      .head {
        display: grid;
        gap: var(--boxel-sp-4xs);
      }
      .eyebrow {
        font-size: var(--boxel-eyebrow-font-size);
        font-weight: var(--boxel-eyebrow-font-weight);
        letter-spacing: var(--boxel-eyebrow-letter-spacing);
        line-height: var(--boxel-eyebrow-line-height);
        text-transform: uppercase;
        color: var(--muted-foreground);
      }
      .lede,
      .hint,
      .empty {
        color: var(--muted-foreground);
      }
      .controls {
        display: grid;
        gap: var(--boxel-sp-sm);
        justify-items: start;
      }
      .paste {
        width: 100%;
        min-height: 14rem;
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
      }
      .fetch-row {
        width: 100%;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: var(--boxel-sp-xs);
      }
      .fetch-row > :first-child {
        flex: 1 1 18rem;
        min-width: 0;
      }
      .hint {
        font-size: var(--boxel-font-size-sm);
      }
      .refuse {
        color: var(--destructive-ink);
      }
      .cmd {
        display: block;
        margin-top: var(--boxel-sp-4xs);
        padding: var(--boxel-sp-2xs) var(--boxel-sp-xs);
        background: var(--inset);
        color: var(--foreground);
        border-radius: var(--boxel-border-radius-sm);
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
        overflow-wrap: break-word;
        user-select: all;
      }
      .response dl {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(10rem, 1fr));
        gap: var(--boxel-sp-sm);
        margin: 0;
      }
      .response dl > div {
        min-width: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
      }
      .response dt {
        font-size: var(--boxel-font-size-2xs);
        text-transform: uppercase;
        letter-spacing: var(--boxel-eyebrow-letter-spacing);
        color: var(--muted-foreground);
      }
      .response dd {
        margin: 0;
        font-weight: 600;
        overflow-wrap: break-word;
      }
      .final-url {
        margin-top: var(--boxel-sp-2xs);
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
        overflow-wrap: break-word;
      }
      h2 {
        margin-bottom: var(--boxel-sp-xs);
      }
      .count {
        font-size: var(--boxel-font-size-sm);
        font-weight: 400;
        color: var(--muted-foreground);
      }
      .findings ul {
        margin: 0;
        padding: 0;
        list-style: none;
        display: grid;
        gap: var(--boxel-sp-2xs);
      }
      .finding {
        padding: var(--boxel-sp-2xs) var(--boxel-sp-sm);
        border-left: 3px solid var(--border-strong);
        background: var(--inset);
        border-radius: var(--boxel-border-radius-xs);
      }
      .tone-danger {
        border-left-color: var(--destructive);
      }
      .tone-warning {
        border-left-color: var(--warning);
      }
      .tone-success {
        border-left-color: var(--success);
      }
      .tone-info {
        border-left-color: var(--info);
      }

      .preview-grid {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(15rem, 1fr));
        gap: var(--boxel-sp-lg);
        align-items: start;
      }
      .pv {
        margin: 0;
        display: grid;
        gap: var(--boxel-sp-2xs);
        min-width: 0;
      }
      .pv figcaption {
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
        color: var(--muted-foreground);
      }
      .img {
        display: block;
        width: 100%;
        object-fit: cover;
        background: var(--muted);
      }
      .noimg {
        display: grid;
        place-items: center;
        background: var(--muted);
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
        text-align: center;
        padding: var(--boxel-sp-xs);
      }
      .wide {
        aspect-ratio: 1.91 / 1;
      }
      .square {
        aspect-ratio: 1;
        width: 6rem;
        flex: none;
      }
      .muted {
        color: var(--muted-foreground);
      }
      .caps {
        text-transform: uppercase;
        font-size: var(--boxel-font-size-2xs);
        color: var(--muted-foreground);
      }
      .clamp-1,
      .clamp-2,
      .clamp-3 {
        display: -webkit-box;
        -webkit-box-orient: vertical;
        overflow: hidden;
        overflow-wrap: break-word;
      }
      .clamp-1 {
        -webkit-line-clamp: 1;
      }
      .clamp-2 {
        -webkit-line-clamp: 2;
      }
      .clamp-3 {
        -webkit-line-clamp: 3;
      }

      .x-large {
        position: relative;
        border-radius: var(--boxel-border-radius-xl);
        overflow: hidden;
        border: 1px solid var(--border);
      }
      .x-domain {
        position: absolute;
        left: var(--boxel-sp-xs);
        bottom: var(--boxel-sp-xs);
        padding: 0 var(--boxel-sp-3xs);
        border-radius: var(--boxel-border-radius-xs);
        background: var(--tooltip);
        color: var(--tooltip-foreground);
        font-size: var(--boxel-font-size-xs);
      }
      .x-under {
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .x-summary {
        display: flex;
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius-xl);
        overflow: hidden;
        font-size: var(--boxel-font-size-sm);
      }
      .x-text {
        display: grid;
        align-content: center;
        gap: var(--boxel-sp-6xs);
        padding: var(--boxel-sp-xs);
        min-width: 0;
      }
      .x-summary .square {
        border-right: 1px solid var(--border);
      }

      .fb {
        border: 1px solid var(--border);
        background: var(--card);
        color: var(--card-foreground);
      }
      .fb-text {
        display: grid;
        gap: var(--boxel-sp-6xs);
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        background: var(--muted);
        color: var(--foreground);
        font-size: var(--boxel-font-size-sm);
      }

      .slack {
        display: grid;
        gap: var(--boxel-sp-5xs);
        padding-left: var(--boxel-sp-sm);
        border-left: 4px solid var(--border-strong);
        font-size: var(--boxel-font-size-sm);
      }
      .slack-title {
        color: var(--info-ink);
        font-weight: 600;
      }
      .slack-img {
        width: 100%;
        max-width: 22rem;
        aspect-ratio: 1.91 / 1;
        border-radius: var(--boxel-border-radius-sm);
        margin-top: var(--boxel-sp-4xs);
      }

      .table-wrap {
        overflow-x: auto;
        border: 1px solid var(--border);
        border-radius: var(--boxel-border-radius);
      }
      table {
        width: 100%;
        border-collapse: collapse;
        font-size: var(--boxel-font-size-sm);
      }
      th,
      td {
        text-align: left;
        vertical-align: top;
        padding: var(--boxel-sp-2xs) var(--boxel-sp-sm);
        border-bottom: 1px solid var(--border);
      }
      thead th {
        background: var(--inset);
        font-size: var(--boxel-font-size-xs);
      }
      tbody th {
        white-space: nowrap;
        font-weight: 400;
      }
      tbody th code {
        font-family: var(--font-mono);
      }
      .val {
        overflow-wrap: break-word;
        min-width: 12rem;
      }
      .note {
        display: block;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground);
      }
      .state {
        white-space: nowrap;
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
      }
      .row-ok .state {
        color: var(--success-ink);
      }
      .row-missing {
        background: var(--inset);
      }
      .row-missing .state,
      .row-empty .state {
        color: var(--destructive-ink);
      }
      .row-duplicate .state {
        color: var(--warning-ink);
      }

      @container mtv (width < 36rem) {
        .mtv {
          padding: var(--boxel-sp);
        }
      }
    </style>
  </template>
}

class Embedded extends Component<typeof MetaTagViewer> {
  get a() {
    return analysisOf(this.args.model);
  }
  <template>
    <div class='emb'>
      {{#if this.a.image}}
        <img class='thumb' src={{this.a.image}} alt='' />
      {{else}}
        <div class='thumb noimg'>No og:image</div>
      {{/if}}
      <div class='text'>
        <strong class='url'>{{if this.a.url this.a.url 'No URL yet'}}</strong>
        {{#if this.a.title}}<span class='title'>{{this.a.title}}</span>{{/if}}
        <span class='warn {{if this.a.warnings.length "has" "none"}}'>
          {{#if this.a.hasSource}}{{plural
              this.a.warnings.length
              'warning'
            }}{{else}}Not checked yet{{/if}}
        </span>
      </div>
    </div>
    <style scoped>
      .emb {
        display: flex;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp-sm);
        align-items: center;
      }
      .thumb {
        width: 8rem;
        aspect-ratio: 1.91 / 1;
        object-fit: cover;
        border-radius: var(--boxel-border-radius-sm);
        flex: none;
        background: var(--muted);
      }
      .noimg {
        display: grid;
        place-items: center;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-2xs);
      }
      .text {
        display: grid;
        gap: var(--boxel-sp-6xs);
        min-width: 0;
      }
      .url {
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .title {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .warn {
        font-size: var(--boxel-font-size-xs);
        font-weight: 600;
      }
      .warn.has {
        color: var(--destructive-ink);
      }
      .warn.none {
        color: var(--success-ink);
      }
    </style>
  </template>
}

class Fitted extends Component<typeof MetaTagViewer> {
  get a() {
    return analysisOf(this.args.model);
  }
  <template>
    <FittedCard
      class='fit'
      @imageUrl={{this.a.image}}
      @imageAlt='og:image'
      @titleTag='h3'
    >
      <:placeholder><span class='noimg'>No og:image</span></:placeholder>
      <:eyebrow>
        <span class='warn {{if this.a.warnings.length "has" "none"}}'>
          {{#if this.a.hasSource}}{{plural
              this.a.warnings.length
              'warning'
            }}{{else}}Not checked{{/if}}
        </span>
      </:eyebrow>
      <:title>{{if this.a.url this.a.url 'No URL yet'}}</:title>
      <:subtitle>{{this.a.title}}</:subtitle>
    </FittedCard>
    <style scoped>
      .fit {
        --fc-image-background: var(--muted);
        --fc-title-font-size: var(--boxel-font-size-sm);
        --fc-title-line-clamp: 2;
        overflow-wrap: break-word;
      }
      .noimg {
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-2xs);
        text-align: center;
      }
      .warn {
        font-weight: 600;
      }
      .warn.has {
        color: var(--destructive-ink);
      }
      .warn.none {
        color: var(--success-ink);
      }
      @container fitted-card (height < 50px) {
        .fit {
          --fc-title-line-clamp: 1;
        }
        .warn {
          display: none;
        }
      }
    </style>
  </template>
}

export class MetaTagViewer extends CardDef {
  static displayName = 'Meta Tag Viewer';

  @field url = contains(UrlField);
  @field mode = contains(ModeField);
  @field accept = contains(AcceptField);
  @field pastedHtml = contains(TextAreaField);

  // Last fetch result
  @field fetchedUrl = contains(UrlField);
  @field fetchedStatus = contains(NumberField);
  @field fetchedContentType = contains(StringField);
  @field fetchedContentLength = contains(NumberField); // bytes; unset when the header was not sent
  @field fetchedHead = contains(TextAreaField);
  @field fetchedAccept = contains(StringField); // the Accept header the stored result was fetched with
  @field fetchedAt = contains(DateTimeField);
  @field fetchError = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: MetaTagViewer) {
      return (
        this.cardInfo?.name ||
        (this.url ? `Meta tags · ${this.url}` : 'Meta Tag Viewer')
      );
    },
  });

  static isolated = Isolated;
  static embedded = Embedded;
  static fitted = Fitted;
}
