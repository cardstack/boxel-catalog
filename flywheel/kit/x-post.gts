// XPost: a draft exactly as it will read on X. X's type (the system stack X falls back to, 15/20),
// its 40px avatar, name · badge · @handle · time row, link blue, thread line, poll, media corners and
// the reply / repost / like / views / bookmark / share bar. The icons are drawn here in X's outline
// style, not copied from X.
//
// This is a picture of X, so it keeps X's own colors: the one place Flywheel's "color means signal"
// rule doesn't apply. Everything outside the frame stays Flywheel.
//
//   <XPost @name='Boxel AI' @handle='boxel_ai' @verified={{true}} @time='Oct 20' @parts={{parts}} />
//   <XPost … @text='One post, plain text'>  <:media>…</:media>  </XPost>
// `parts` are previewParts() from plan.gts (a thread: one entry per post, blanks marked).
import Component from '@glimmer/component';
import type { TemplateOnlyComponent } from '@ember/component/template-only';

export interface XSeg {
  text: string;
  blank?: boolean;
  filled?: boolean;
}
export interface XPart {
  segs: XSeg[];
  options?: string[];
}
interface Token {
  text: string;
  kind: 'text' | 'link' | 'blank' | 'filled';
}
export interface XMetrics {
  replies?: number | null;
  reposts?: number | null;
  likes?: number | null;
  views?: number | null;
  bookmarks?: number | null;
}

interface Signature {
  Args: {
    name?: string | null;
    handle?: string | null;
    verified?: boolean;
    /** An organization: square avatar and gold badge, as X draws business accounts. */
    org?: boolean;
    avatarUrl?: string | null;
    time?: string | null;
    parts?: XPart[] | null;
    text?: string | null;
    metrics?: XMetrics | null;
    quoteOf?: string | null;
    /** Whether to draw the media slot (when the caller always passes one). Defaults to drawing it. */
    showMedia?: boolean;
  };
  Blocks: { media: [] };
}

const LINK = /(https?:\/\/\S+|@\w{1,15}|#\w+|\$[A-Za-z]{1,6}\b)/g;
const tokens = (segs: XSeg[]): Token[] =>
  segs.flatMap((s) => {
    if (s.blank)
      return [{ text: s.text, kind: s.filled ? 'filled' : 'blank' } as Token];
    let out: Token[] = [];
    let last = 0;
    for (let m of s.text.matchAll(LINK)) {
      if ((m.index ?? 0) > last)
        out.push({ text: s.text.slice(last, m.index), kind: 'text' });
      // X shortens links: show the host and path, cut at 26 characters like t.co display text.
      let t = m[0].startsWith('http') ? shortUrl(m[0]) : m[0];
      out.push({ text: t, kind: 'link' });
      last = (m.index ?? 0) + m[0].length;
    }
    if (last < s.text.length)
      out.push({ text: s.text.slice(last), kind: 'text' });
    return out;
  });
function shortUrl(u: string) {
  let s = u.replace(/^https?:\/\/(www\.)?/, '');
  return s.length > 26 ? `${s.slice(0, 25)}…` : s;
}
const count = (n: number | null | undefined) => {
  if (!n) return '';
  if (n >= 1e6)
    return `${(n / 1e6).toFixed(n >= 1e7 ? 0 : 1).replace(/\.0$/, '')}M`;
  if (n >= 1e3)
    return `${(n / 1e3).toFixed(n >= 1e4 ? 0 : 1).replace(/\.0$/, '')}K`;
  return String(n);
};

// The badge is its own template, so the XPost's scoped styles don't reach it: its colors are attributes.
const Badge: TemplateOnlyComponent<{ Args: { org?: boolean } }> = <template>
  <svg
    width='18.75'
    height='18.75'
    viewBox='0 0 22 22'
    aria-label='Verified account'
    role='img'
  >
    <path
      fill={{if @org '#e2b719' '#1d9bf0'}}
      d='M11 1.6l2.3 1.7 2.8-.3 1 2.7 2.6 1.1-.3 2.8L21 11.9l-1.6 2.3.3 2.8-2.7 1-1.1 2.6-2.8-.3L11 21.9l-2.3-1.6-2.8.3-1-2.7-2.6-1.1.3-2.8L1 11.9l1.6-2.3-.3-2.8 2.7-1 1.1-2.6 2.8.3z'
    />
    <path
      fill='none'
      stroke='#ffffff'
      stroke-width='2'
      stroke-linecap='round'
      stroke-linejoin='round'
      d='M7 11.5l2.6 2.6L15.2 8.5'
    />
  </svg>
</template>;

export class XPost extends Component<Signature> {
  get posts() {
    let parts = this.args.parts?.length
      ? this.args.parts
      : [{ segs: [{ text: this.args.text ?? '' }] }];
    let n = parts.length;
    return parts.map((p, i) => ({
      tokens: tokens(p.segs),
      options: p.options ?? [],
      first: i === 0,
      last: i === n - 1,
      more: i < n - 1,
    }));
  }
  get initials() {
    return String(this.args.name ?? this.args.handle ?? '?')
      .split(/\s+/)
      .map((w) => w[0])
      .join('')
      .slice(0, 2)
      .toUpperCase();
  }
  get m() {
    let x = this.args.metrics ?? {};
    return {
      replies: count(x.replies),
      reposts: count(x.reposts),
      likes: count(x.likes),
      views: count(x.views),
      bookmarks: count(x.bookmarks),
    };
  }
  get hideMedia() {
    return this.args.showMedia === false;
  }
  get time() {
    return this.args.time ?? 'now';
  }

  <template>
    <div class='xp-x' role='group' aria-label='Preview on X'>
      {{#each this.posts as |p|}}
        <article class='xp-post {{if p.more "xp-more"}}'>
          <div class='xp-gutter'>
            {{#if @avatarUrl}}
              <img
                class='xp-av {{if @org "xp-sq"}}'
                src={{@avatarUrl}}
                alt=''
              />
            {{else}}
              <span
                class='xp-av {{if @org "xp-sq"}}'
                aria-hidden='true'
              >{{this.initials}}</span>
            {{/if}}
            {{#if p.more}}<span
                class='xp-line'
                aria-hidden='true'
              ></span>{{/if}}
          </div>
          <div class='xp-main'>
            <div class='xp-head'>
              <span class='xp-name'>{{if @name @name @handle}}</span>
              {{#if @verified}}<Badge @org={{@org}} />{{/if}}
              <span class='xp-handle'>@{{@handle}}</span>
              <span class='xp-sep' aria-hidden='true'>·</span>
              <span class='xp-time'>{{this.time}}</span>
              <span class='xp-dots' aria-hidden='true'><svg
                  width='18.75'
                  height='18.75'
                  viewBox='0 0 24 24'
                ><circle cx='5' cy='12' r='1.6' /><circle
                    cx='12'
                    cy='12'
                    r='1.6'
                  /><circle cx='19' cy='12' r='1.6' /></svg></span>
            </div>
            <div class='xp-text'>{{#each p.tokens as |t|}}<span
                  class='xp-t-{{t.kind}}'
                >{{t.text}}</span>{{/each}}</div>
            {{#if p.options.length}}
              <ul class='xp-poll'>{{#each p.options as |o|}}<li
                  >{{o}}</li>{{/each}}</ul>
              <span class='xp-pollmeta'>0 votes · 1 day left</span>
            {{/if}}
            {{#if p.first}}
              {{#if (has-block 'media')}}{{#unless this.hideMedia}}<div
                    class='xp-media'
                  >{{yield to='media'}}</div>{{/unless}}{{/if}}
              {{#if @quoteOf}}<div class='xp-quote'><span
                    class='xp-qhead'
                  >Quoting</span><span
                    class='xp-qurl'
                  >{{@quoteOf}}</span></div>{{/if}}
            {{/if}}
            <div class='xp-bar' aria-hidden='true'>
              <span class='xp-act'><svg
                  width='18.75'
                  height='18.75'
                  viewBox='0 0 24 24'
                ><path
                    d='M4.5 11.5a7 7 0 0 1 7-7h1a7 7 0 0 1 0 14H12l-4.6 3v-3.7A7 7 0 0 1 4.5 11.5z'
                  /></svg>{{this.m.replies}}</span>
              <span class='xp-act'><svg
                  width='18.75'
                  height='18.75'
                  viewBox='0 0 24 24'
                ><path
                    d='M7 4.5L3.8 7.7 7 10.9M3.8 7.7h11a4 4 0 0 1 4 4v1.3M17 19.5l3.2-3.2L17 13.1M20.2 16.3h-11a4 4 0 0 1-4-4V11'
                  /></svg>{{this.m.reposts}}</span>
              <span class='xp-act'><svg
                  width='18.75'
                  height='18.75'
                  viewBox='0 0 24 24'
                ><path
                    d='M12 20s-7.5-4.6-7.5-10.1A4.3 4.3 0 0 1 12 7.2a4.3 4.3 0 0 1 7.5 2.7C19.5 15.4 12 20 12 20z'
                  /></svg>{{this.m.likes}}</span>
              <span class='xp-act'><svg
                  width='18.75'
                  height='18.75'
                  viewBox='0 0 24 24'
                ><path
                    d='M5 20V12M10 20V5M15 20v-9M20 20V8'
                  /></svg>{{this.m.views}}</span>
              <span class='xp-end'>
                <span class='xp-act'><svg
                    width='18.75'
                    height='18.75'
                    viewBox='0 0 24 24'
                  ><path
                      d='M6.5 3.5h11v17l-5.5-4-5.5 4z'
                    /></svg>{{this.m.bookmarks}}</span>
                <span class='xp-act'><svg
                    width='18.75'
                    height='18.75'
                    viewBox='0 0 24 24'
                  ><path
                      d='M12 15V3.5M7.5 8L12 3.5 16.5 8M4.5 14v4.5a2 2 0 0 0 2 2h11a2 2 0 0 0 2-2V14'
                    /></svg></span>
              </span>
            </div>
          </div>
        </article>
      {{/each}}
    </div>
    <style scoped>
      /* X's light theme, measured from x.com: text #0f1419, secondary #536471, link #1d9bf0, rule #eff3f4. */
      .xp-x {
        background: #ffffff;
        color: #0f1419;
        font-family:
          TwitterChirp,
          -apple-system,
          BlinkMacSystemFont,
          'Segoe UI',
          Roboto,
          Helvetica,
          Arial,
          sans-serif;
        font-size: 15px;
        line-height: 20px;
        border: 1px solid #eff3f4;
        border-radius: 16px;
        overflow: hidden;
        text-align: left;
        -webkit-font-smoothing: antialiased;
      }
      .xp-post {
        display: grid;
        grid-template-columns: 40px minmax(0, 1fr);
        column-gap: 8px;
        padding: 12px 16px 0;
      }
      .xp-post:last-child {
        padding-bottom: 4px;
      }
      .xp-gutter {
        display: flex;
        flex-direction: column;
        align-items: center;
      }
      .xp-av {
        width: 40px;
        height: 40px;
        border-radius: 50%;
        flex: none;
        display: grid;
        place-items: center;
        background: #cfd9de;
        color: #0f1419;
        font-size: 14px;
        font-weight: 700;
        object-fit: cover;
      }
      .xp-av.xp-sq {
        border-radius: 4px;
      }
      .xp-line {
        flex: 1;
        width: 2px;
        margin-top: 4px;
        background: #cfd9de;
      }
      .xp-main {
        min-width: 0;
        padding-bottom: 12px;
      }
      .xp-head {
        display: flex;
        align-items: center;
        gap: 4px;
        min-width: 0;
        white-space: nowrap;
      }
      .xp-name {
        font-weight: 700;
        color: #0f1419;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .xp-handle,
      .xp-sep,
      .xp-time {
        color: #536471;
      }
      .xp-handle {
        overflow: hidden;
        text-overflow: ellipsis;
        min-width: 0;
      }
      .xp-sep {
        padding: 0 1px;
      }
      .xp-dots {
        margin-left: auto;
        display: inline-flex;
      }
      .xp-dots svg {
        width: 18.75px;
        height: 18.75px;
        fill: #536471;
      }
      .xp-badge {
        width: 18.75px;
        height: 18.75px;
        flex: none;
      }
      .xp-badge path {
        fill: #1d9bf0;
      }
      .xp-badge.xp-org path {
        fill: #e2b719;
      }
      .xp-badge .xp-tick {
        fill: none;
        stroke: #ffffff;
        stroke-width: 2;
        stroke-linecap: round;
        stroke-linejoin: round;
      }
      .xp-text {
        white-space: pre-wrap;
        overflow-wrap: anywhere;
        word-break: break-word;
      }
      .xp-t-link {
        color: #1d9bf0;
      }
      /* Flywheel's own marks for an unfilled blank, kept quiet inside X's frame. */
      .xp-t-blank {
        background: #f7f9f9;
        outline: 1px dashed #8b98a5;
        border-radius: 3px;
        padding: 0 2px;
        color: #536471;
      }
      .xp-t-filled {
        background: #f7f9f9;
        border-radius: 3px;
      }
      .xp-poll {
        list-style: none;
        margin: 12px 0 0;
        padding: 0;
        display: grid;
        gap: 8px;
      }
      .xp-poll li {
        height: 32px;
        display: grid;
        place-items: center;
        border: 1px solid #1d9bf0;
        border-radius: 9999px;
        color: #1d9bf0;
        font-weight: 700;
      }
      .xp-pollmeta {
        display: block;
        margin-top: 8px;
        color: #536471;
      }
      .xp-media,
      .xp-quote {
        margin-top: 12px;
        border: 1px solid #cfd9de;
        border-radius: 16px;
        overflow: hidden;
      }
      .xp-quote {
        display: grid;
        gap: 2px;
        padding: 12px;
      }
      .xp-qhead {
        color: #536471;
        font-size: 13px;
      }
      .xp-qurl {
        color: #0f1419;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .xp-bar {
        display: flex;
        align-items: center;
        justify-content: space-between;
        max-width: 425px;
        margin-top: 12px;
        color: #536471;
        font-size: 13px;
        line-height: 16px;
      }
      .xp-act {
        display: inline-flex;
        align-items: center;
        gap: 4px;
        min-width: 40px;
      }
      .xp-end {
        display: inline-flex;
        gap: 12px;
      }
      .xp-end .xp-act {
        min-width: 0;
      }
      .xp-act svg {
        width: 18.75px;
        height: 18.75px;
        fill: none;
        stroke: #536471;
        stroke-width: 1.75;
        stroke-linecap: round;
        stroke-linejoin: round;
      }
    </style>
  </template>
}
