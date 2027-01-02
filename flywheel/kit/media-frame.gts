// MediaFrame: the poster of a MediaAsset, drawn from its fields (no image needed). A capture is a
// sheet of the card on paper; a film is a dark frame with one segment per shot and a play mark; a
// clip is a person beside the screen with the caption burned in. See media-frame.md.
import Component from '@glimmer/component';
import { htmlSafe } from '@ember/template';

export interface FramedMedia {
  title?: string | null;
  kind?: string | null;
  spec?: string | null;
  caption?: string | null;
  shots?:
    | ({
        at?: string | null;
        caption?: string | null;
        note?: string | null;
      } | null)[]
    | null;
}

interface Signature {
  Args: {
    media: FramedMedia | null | undefined;
    /** Which shot is current (0-based); the film's segment bar marks it. */
    shot?: number;
  };
  Element: HTMLDivElement;
}

/** "MP4 1080×1350 · 30 s" → "0:30"; "· 4 min" → "4:00". Null when the spec carries no length. */
export function durationOf(spec: string | null | undefined): string | null {
  let s = String(spec ?? '');
  let m = s.match(/(\d+)\s*s\b/);
  if (m) {
    let n = Number(m[1]);
    return `${Math.floor(n / 60)}:${String(n % 60).padStart(2, '0')}`;
  }
  let mm = s.match(/(\d+)\s*min\b/);
  return mm ? `${mm[1]}:00` : null;
}

export class MediaFrame extends Component<Signature> {
  get kind() {
    return this.args.media?.kind ?? 'Capture';
  }
  get isFilm() {
    return this.kind === 'Film';
  }
  get isClip() {
    return this.kind === 'Clip';
  }
  get isStill() {
    return !this.isFilm && !this.isClip;
  }
  get screen() {
    return String(this.args.media?.title ?? '').split(/[,:]/)[0];
  }
  get duration() {
    return durationOf(this.args.media?.spec);
  }
  get segments() {
    let n = (this.args.media?.shots ?? []).filter(Boolean).length || 1;
    let cur = this.args.shot ?? 0;
    return Array.from({ length: n }, (_v, i) => ({ on: i <= cur }));
  }
  get panes() {
    let shots = (this.args.media?.shots ?? []).filter(Boolean);
    return shots.length > 1
      ? shots.slice(0, 5).map((s) => s?.caption ?? '')
      : [];
  }
  get label() {
    let m = this.args.media;
    return `${this.kind}${m?.title ? `: ${m.title}` : ''}${this.duration ? `, ${this.duration}` : ''}`;
  }
  lines = [
    htmlSafe('width:92%'),
    htmlSafe('width:80%'),
    htmlSafe('width:86%'),
    htmlSafe('width:64%'),
  ];

  <template>
    <div
      class='frame k-{{this.kind}}'
      role='img'
      aria-label={{this.label}}
      ...attributes
    >
      {{#if this.isStill}}
        <div class='sheet'>
          <span class='bar'><span class='sq'></span><span
              class='ln'
            ></span></span>
          <span class='screen'>{{this.screen}}</span>
          {{#if this.panes.length}}
            <span class='panes'>{{#each this.panes as |p|}}<span
                  class='pane'
                >{{p}}</span>{{/each}}</span>
          {{else}}
            {{#each this.lines as |l|}}<span
                class='line'
                style={{l}}
              ></span>{{/each}}
          {{/if}}
        </div>
      {{else if this.isFilm}}
        <div class='segs'>{{#each this.segments as |s|}}<span
              class={{if s.on 'on'}}
            ></span>{{/each}}</div>
        <div class='slate'>
          <span class='slate-t'>{{this.screen}}</span>
          <span class='line'></span><span class='line short'></span>
        </div>
        <span class='play'></span>
      {{else}}
        <span class='window'></span>
        <span class='head'></span>
        <span class='body'></span>
        {{#if @media.caption}}<span class='burn'><span
            >{{@media.caption}}</span></span>{{/if}}
      {{/if}}
      {{#if this.duration}}{{#unless this.isStill}}<span class='dur'>▶
            {{this.duration}}</span>{{/unless}}{{/if}}
    </div>
    <style scoped>
      /* Film and clip frames are dark in both themes: they are pictures of video, not UI. */
      .frame {
        position: relative;
        width: 100%;
        height: 100%;
        overflow: hidden;
        container-type: size;
        background: var(--fw-panel-2, #efeeea);
      }
      .k-Film {
        background: #17181b;
      }
      .k-Clip {
        background: #1e1f23;
      }
      .sheet {
        position: absolute;
        left: 9cqw;
        right: 9cqw;
        top: 9cqw;
        bottom: 0;
        padding: 7cqw 7cqw 0;
        display: flex;
        flex-direction: column;
        gap: 3.5cqw;
        border-radius: 3cqw 3cqw 0 0;
        background: #fff;
        color: #131416;
        box-shadow: 0 1cqw 5cqw rgb(0 0 0 / 0.14);
      }
      .bar {
        display: flex;
        align-items: center;
        gap: 2.5cqw;
      }
      .bar .sq {
        width: 6cqw;
        height: 6cqw;
        border-radius: 1.5cqw;
        background: #131416;
      }
      .bar .ln {
        width: 26cqw;
        height: 2.4cqw;
        border-radius: 2cqw;
        background: #c9c8c1;
      }
      .screen {
        font: 600 7.5cqw/1.1 var(--fw-sans, sans-serif);
        letter-spacing: -0.02em;
        display: -webkit-box;
        -webkit-line-clamp: 2;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .line {
        height: 3cqw;
        border-radius: 2cqw;
        background: #e3e1da;
      }
      .panes {
        display: flex;
        flex-direction: column;
      }
      .panes .pane {
        padding: 2.6cqw 0;
        border-top: 0.4cqw solid #eae9e4;
        font: 500 4.4cqw/1.25 var(--fw-sans, sans-serif);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .segs {
        position: absolute;
        left: 6cqw;
        right: 6cqw;
        top: 6cqw;
        display: flex;
        gap: 1.5cqw;
      }
      .segs span {
        flex: 1;
        height: max(2px, 0.9cqw);
        border-radius: 1cqw;
        background: rgb(255 255 255 / 0.35);
      }
      .segs span.on {
        background: #fff;
      }
      .slate {
        position: absolute;
        left: 13cqw;
        right: 13cqw;
        top: 17cqw;
        bottom: 20cqw;
        padding: 7cqw;
        display: flex;
        flex-direction: column;
        gap: 3.5cqw;
        border-radius: 3cqw;
        background: #f2f0ea;
        color: #131416;
      }
      .slate .slate-t {
        font: 500 8cqw/1.05 var(--fw-display, sans-serif);
        letter-spacing: -0.03em;
      }
      .slate .line {
        height: 3cqw;
        background: #d8d6cf;
      }
      .slate .short {
        width: 70%;
      }
      .play {
        position: absolute;
        left: 50%;
        top: 66%;
        width: 17cqw;
        height: 17cqw;
        transform: translate(-50%, -50%);
        border-radius: 50%;
        background: rgb(23 24 27 / 0.82);
      }
      .play::after {
        content: '';
        position: absolute;
        inset: 0;
        background: #fff;
        clip-path: polygon(40% 30%, 40% 70%, 72% 50%);
      }
      .window {
        position: absolute;
        left: 8cqw;
        top: 10cqw;
        width: 30cqw;
        height: 40cqw;
        border-radius: 1.5cqw;
        background: linear-gradient(160deg, #3a3d44, #26282d);
      }
      .head {
        position: absolute;
        left: 50cqw;
        top: 20cqw;
        width: 28cqw;
        height: 32cqw;
        border-radius: 50%;
        background: #4a4d55;
      }
      .body {
        position: absolute;
        left: 34cqw;
        right: -4cqw;
        top: 52cqw;
        height: 60cqw;
        border-radius: 34cqw 34cqw 0 0;
        background: #4a4d55;
      }
      .burn {
        position: absolute;
        left: 8cqw;
        right: 8cqw;
        bottom: 17cqw;
        text-align: center;
        font: 600 6cqw/1.35 var(--fw-sans, sans-serif);
        color: #fff;
      }
      .burn span {
        padding: 0.6cqw 2cqw;
        background: rgb(0 0 0 / 0.78);
        -webkit-box-decoration-break: clone;
        box-decoration-break: clone;
      }
      .dur {
        position: absolute;
        left: 5cqw;
        bottom: 5cqw;
        padding: 1cqw 2.6cqw;
        border-radius: 2cqw;
        background: rgb(0 0 0 / 0.66);
        color: #fff;
        font: 600 max(9px, 4.4cqw) var(--fw-mono, monospace);
      }
    </style>
  </template>
}
