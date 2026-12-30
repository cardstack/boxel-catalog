// Media: made from the product. Every launch gets a visual rendered from Boxel itself: a capture
// of the real card, a Choreo film of it working, or a cut from the morning show. The hero numbers
// come from the scored X posts (generated into media-evidence.ts); the sample split is live.
import Component from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { htmlSafe } from '@ember/template';
import { operations } from '@cardstack/base/operations';
import { Button } from '@cardstack/pretui/components/button';
import { EmptyState } from '@cardstack/pretui/components/empty-state';
import { MediaFrame } from '../kit/media-frame';
import { SignalChip } from '../kit/signal-chip';
import { format as formatSignal } from '../kit/signal';
import type { MediaAsset } from '../craft';
import type { SectionSignature } from './context';
import { SCORED_POSTS, FOUNDER_FORMAT, type PostGroup } from './media-evidence';
import { ago, compact, dayKey, liftText } from '../shared';

const KIND_ORDER = ['Capture', 'Film', 'Clip', 'Still'];
const MONTHS = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const WAYS = [
  {
    name: 'Capture',
    recipe: '{realm}_screenshot/{Type}/{id}?format=fitted&type=png',
    how: 'The realm’s headless Chrome renders the actual card: isolated, embedded or fitted, light or dark, PNG or a real-text PDF. Same URL, fresh render after any change.',
    best: 'Features, before/after, design, “here’s the card”.',
  },
  {
    name: 'Choreo film',
    recipe: 'film-render → 1920×1080 · 1080×1350 · 1080×1920',
    how: 'A storyboard card of shots, each pointing at a real card or capture, with motion and captions as fields you can direct. Rendered frame by frame, with music.',
    best: 'Clones, demos, “I built X”, launch films.',
  },
  {
    name: 'Morning-show clip',
    recipe: 'youtube · 00:11:20 → 00:12:05',
    how: 'A 20–60 second cut from the day’s long video, with burned-in captions and a capture of the card on screen.',
    best: 'Thoughts with a face, reactions, techniques.',
  },
];

interface Notes {
  day: string;
  why: string;
  outputs: { name: string; spec: string }[];
  file: string;
}

/** Reads the MediaAsset notes convention: `For:`, `Why:`, `Output: name | spec`, `File:` lines. */
export function readNotes(text: string | null | undefined): Notes {
  let out: Notes = { day: '', why: '', outputs: [], file: '' };
  let loose: string[] = [];
  for (let raw of String(text ?? '').split('\n')) {
    let line = raw.trim();
    if (!line) continue;
    let m = line.match(/^(For|Why|Output|File):\s*(.*)$/);
    if (!m) {
      loose.push(line);
    } else if (m[1] === 'For') {
      out.day = m[2];
    } else if (m[1] === 'Why') {
      out.why = m[2];
    } else if (m[1] === 'File') {
      out.file = m[2];
    } else {
      let [name, spec] = m[2].split('|').map((s) => s.trim());
      out.outputs.push({ name, spec: spec ?? '' });
    }
  }
  if (!out.why && loose.length) out.why = loose.join(' ');
  return out;
}

/** "Wed Oct 14 · …" → "2026-10-14" (the year of `now`). */
function dayOf(label: string, now: Date): string {
  let m = label.match(/^\w{3}\s+(\w{3})\s+(\d{1,2})/);
  if (!m) return '';
  let mi = MONTHS.indexOf(m[1]);
  if (mi < 0) return '';
  return `${now.getFullYear()}-${String(mi + 1).padStart(2, '0')}-${m[2].padStart(2, '0')}`;
}

function median(xs: number[]): number | null {
  if (!xs.length) return null;
  let s = [...xs].sort((a, b) => a - b);
  let h = Math.floor(s.length / 2);
  return s.length % 2 ? s[h] : (s[h - 1] + s[h]) / 2;
}

/** A tab-sized name: a short head ("Assistant week"), else a capitalised word ("PDF"), else the kind. */
function shortName(m: MediaAsset): string {
  let head = String(m.title ?? '')
    .split(/[,:]/)[0]
    .trim();
  let words = head.split(/\s+/).filter(Boolean);
  if (words.length && words.length <= 2) return head;
  let caps = words.slice(1).find((w) => /^[A-Z]/.test(w));
  if (caps) return caps;
  if (words[0] && !/^(a|an|the|any)$/i.test(words[0])) return words[0];
  return m.kind ?? 'Visual';
}

function splitNote(note: string | null | undefined) {
  let [label, ...rest] = String(note ?? '').split(' · ');
  return { label: label || '', src: rest.join(' · ') };
}

export class MediaSection extends Component<SectionSignature> {
  @tracked picked: string | null = null;
  @tracked shot = 0;

  get fw() {
    return this.args.fw;
  }

  // ── hero: the 116 scored posts ──
  get hero() {
    let s = SCORED_POSTS;
    let max = Math.max(s.shows.medianViews, s.rest.medianViews) || 1;
    let row = (g: PostGroup, label: string, lead: boolean) => ({
      label,
      lead,
      views: compact(g.medianViews),
      lift: g.medianLift != null ? liftText(g.medianLift) : '—',
      bar: htmlSafe(
        `width:${Math.max(2, (g.medianViews / max) * 100).toFixed(1)}%`,
      ),
      sub: `${g.posts} posts · ${g.withBaseline} with an author baseline`,
      // Rated like a format: median lift, weighed by how many posts carry a baseline.
      signal: formatSignal({
        liftMedian: g.medianLift,
        postsN: g.withBaseline,
      }),
    });
    return {
      total: s.total,
      rows: [
        row(s.shows, 'Shows the product: demo, recording, launch film', true),
        row(s.rest, 'Everything else', false),
      ],
      noBase: s.total - s.shows.withBaseline - s.rest.withBaseline,
    };
  }
  founder = FOUNDER_FORMAT;

  // ── live: lift by media type across the research samples ──
  get bySample() {
    let groups: Record<string, number[]> = { video: [], image: [], none: [] };
    let total = this.fw.samples.length;
    for (let p of this.fw.samples) {
      let t = p.mediaType ?? '';
      if (!(t in groups) || !p.impressions || !p.authorMedianViews) continue;
      groups[t].push(p.impressions / p.authorMedianViews);
    }
    let lift = (k: string) => {
      let m = median(groups[k]);
      return m == null ? '—' : liftText(Math.round(m * 10) / 10);
    };
    return {
      total,
      ready:
        groups.video.length > 0 &&
        (groups.image.length > 0 || groups.none.length > 0),
      video: lift('video'),
      image: lift('image'),
      text: lift('none'),
      counts: `${groups.video.length} video, ${groups.image.length} image and ${groups.none.length} text-only posts had an author baseline.`,
    };
  }

  // ── the library ──
  ways = WAYS;
  get library() {
    let order = (m: MediaAsset) => KIND_ORDER.indexOf(m.kind ?? 'Capture');
    // One worked example per way: the assets that name a file. The rest live in the storyboards below.
    let examples = this.fw.media.filter((m) => readNotes(m.notes).file);
    return [...(examples.length ? examples : this.fw.media)]
      .sort(
        (a, b) =>
          order(a) - order(b) ||
          String(a.title ?? '').localeCompare(String(b.title ?? '')),
      )
      .map((m) => ({
        m,
        sub: readNotes(m.notes).why || m.bestFor || '',
        source: m.recipe ?? m.externalUrl ?? '',
      }));
  }

  // ── this week's visuals: every asset with a storyboard ──
  get weekKeys() {
    let today = dayKey(this.fw.now);
    let d = new Date(`${today}T12:00:00Z`);
    let back = (d.getUTCDay() + 6) % 7;
    return Array.from({ length: 7 }, (_v, i) => {
      let x = new Date(d.getTime() + (i - back) * 864e5);
      return x.toISOString().slice(0, 10);
    });
  }
  get boards() {
    let now = this.fw.now;
    return this.fw.media
      .filter((m) => (m.shots ?? []).filter(Boolean).length > 0)
      .map((m) => {
        let n = readNotes(m.notes);
        return { m, n, key: dayOf(n.day, now) };
      })
      .sort((a, b) => (a.key || '9').localeCompare(b.key || '9'));
  }
  get thisWeek() {
    let keys = new Set(this.weekKeys);
    let inWeek = this.boards.filter((b) => keys.has(b.key));
    return {
      list: inWeek.length ? inWeek : this.boards,
      heading: inWeek.length ? 'This week’s visuals' : 'Storyboards',
    };
  }
  get tabs() {
    let cur = this.current?.m.id;
    return this.thisWeek.list.map((b) => {
      let day = b.n.day.split(' ')[0];
      let short = shortName(b.m);
      return {
        id: b.m.id,
        label: day ? `${day} · ${short}` : short,
        title: b.m.title ?? '',
        on: b.m.id === cur,
      };
    });
  }
  get current() {
    let list = this.thisWeek.list;
    return list.find((b) => b.m.id === this.picked) ?? list[0] ?? null;
  }
  pick = (id: string) => {
    this.picked = id;
    this.shot = 0;
  };
  pickShot = (i: number) => {
    this.shot = i;
  };
  get shots() {
    return (
      (this.current?.m.shots ?? []).filter(Boolean) as {
        at?: string;
        caption?: string;
        note?: string;
      }[]
    ).map((s, i) => {
      let { label, src } = splitNote(s.note);
      return {
        i,
        at: s.at ?? String(i + 1),
        label: label || s.caption || '',
        src,
        caption: s.caption ?? '',
        on: i === this.shotIndex,
      };
    });
  }
  get shotIndex() {
    return Math.min(
      this.shot,
      Math.max(0, (this.current?.m.shots ?? []).filter(Boolean).length - 1),
    );
  }
  get stage() {
    let c = this.current;
    if (!c) return null;
    let s = this.shots[this.shotIndex];
    let src = (s?.src ?? '').toLowerCase();
    let tone = /title|end card/.test(src)
      ? 'dark'
      : /pdf/.test(src)
        ? 'paper'
        : 'light';
    let kind = c.m.kind === 'Film' ? 'Choreo' : (c.m.kind ?? 'Capture');
    return {
      tone,
      src: s?.src || s?.label || '',
      caption: s?.caption ?? '',
      badge: `${kind} · shot ${this.shotIndex + 1} / ${this.shots.length}`,
      state:
        c.m.status === 'Ready'
          ? 'Storyboard · rendered'
          : 'Storyboard · not rendered',
      progress: htmlSafe(
        `width:${(((this.shotIndex + 1) / Math.max(1, this.shots.length)) * 100).toFixed(1)}%`,
      ),
      ready: c.m.status === 'Ready',
      queued: c.m.status === 'Rendering',
      renderLabel: c.m.kind === 'Film' ? 'Render the film' : 'Capture now',
      queuedLabel: `Queued for render ✓${c.m.renderRequestedAt ? ` · ${ago(c.m.renderRequestedAt as any)}` : ''}`,
    };
  }
  queueRender = (m: MediaAsset) =>
    this.fw.run(
      `media-${m.id}`,
      () => (operations(m) as any).queueRender({ at: null }),
      `${m.title ?? 'Media'} is queued. Claude renders it and marks it ready.`,
    );
  markReady = (m: MediaAsset) =>
    this.fw.run(
      `media-${m.id}`,
      () => (operations(m) as any).markReady({ url: null }),
      `${m.title ?? 'Media'} marked ready.`,
    );
  copyRecipe = async (m: MediaAsset) => {
    try {
      await navigator.clipboard.writeText(m.recipe ?? '');
      this.fw.notify('Render recipe copied.');
    } catch {
      this.fw.notify(`Recipe: ${m.recipe ?? ''}`);
    }
  };

  <template>
    <section class='hero'>
      <div class='hero-copy'>
        <span class='eyebrow'>Media · made from the product itself</span>
        <h1>Show it moving. Don’t describe it.</h1>
        <p class='lede'>Every launch gets a visual rendered from Boxel: a
          screenshot of the real card, or a Choreo film built from the realm. No
          stock art, no fake browser chrome. The post is the caption.</p>
      </div>
      <div
        class='stat'
        role='group'
        aria-label='Scored posts by whether they show the product'
      >
        <span class='eyebrow'>{{this.hero.total}} scored posts · median</span>
        <div class='grid'>
          <span></span><span class='col-h'>Views</span><span
            class='col-h'
          >Lift</span>
          {{#each this.hero.rows as |r|}}
            <div class='lab'>
              <b class={{if r.lead 'lead' 'rest'}}>{{r.label}}</b>
              <span class='track'><span
                  class='fill {{if r.lead "lead"}}'
                  style={{r.bar}}
                ></span></span>
              <span class='sub'><SignalChip
                  @signal={{r.signal}}
                  @show='why'
                /></span>
              <span class='sub'>{{r.sub}}</span>
            </div>
            <span class='big {{unless r.lead "dim"}}'>{{r.views}}</span>
            <span class='big {{unless r.lead "dim"}}'>{{r.lift}}</span>
          {{/each}}
        </div>
        <span class='fine'>Curated for virality, so read it as direction, not
          effect size. Bar length is median views. Lift is views over the
          author’s own median;
          {{this.hero.noBase}}
          posts had only a follower count, so they count for views but not lift.</span>
      </div>
    </section>

    <section class='block' aria-labelledby='md-data'>
      <h2 id='md-data'>What the data says, all of it</h2>
      <div class='findings'>
        <div class='finding'>
          <span class='tag good'>Supports</span>
          <b>The top founder format is a screen recording</b>
          <span>“I built X” + recording:
            {{this.founder.score}}
            out of 25 on rank,
            {{this.founder.lift}}
            median lift,
            {{this.founder.range}}
            across
            {{this.founder.posts}}
            posts. Launch film “Introducing X”:
            {{this.founder.filmLift}}.</span>
        </div>
        {{#if this.bySample.ready}}
          <div class='finding warn'>
            <span class='tag'>⚠ Complicates</span>
            <b>Generic video doesn’t lift</b>
            <span>In
              {{this.bySample.total}}
              research samples, video posts ran
              {{this.bySample.video}}
              median lift against
              {{this.bySample.image}}
              for images and
              {{this.bySample.text}}
              for text.
              {{this.bySample.counts}}</span>
          </div>
        {{/if}}
        <div class='finding rule'>
          <span class='tag'>So the rule is</span>
          <b>Show the product doing the thing</b>
          <span>A capture of the real card, or a film of it working. Not a
            talking head, not a logo sting. One-line thoughts stay text.</span>
        </div>
      </div>
      <p class='fine'>Left out until a source file backs them: the DevRel image,
        link and length effects, the Wispr Flow bookmark count, and the founder
        video-versus-lift correlation.</p>
    </section>

    <section class='block' aria-labelledby='md-ways'>
      <div class='bar'>
        <h2 id='md-ways'>Three ways Boxel makes the visual</h2>
        <span class='quiet'>Each output is saved as a file in the realm and
          linked to the post, so approval sees text and visual together.</span>
      </div>
      <div class='ways'>
        {{#each this.ways as |w|}}
          <div class='way'>
            <b>{{w.name}}</b>
            <code>{{w.recipe}}</code>
            <span class='how'>{{w.how}}</span>
            <span class='quiet'>Best for: {{w.best}}</span>
          </div>
        {{/each}}
      </div>
      {{#if this.library.length}}
        <ul class='library'>
          {{#each this.library as |x|}}
            <li>
              <button
                type='button'
                class='asset'
                {{on 'click' (fn this.fw.open x.m)}}
              >
                <span class='thumb'><MediaFrame @media={{x.m}} /></span>
                <span class='meta'>
                  <span class='eyebrow'>Media ·
                    {{x.m.kind}}
                    ·
                    {{x.m.status}}</span>
                  <b>{{x.m.title}}</b>
                  <span class='spec'>{{x.m.spec}}</span>
                  <span class='msub'>{{x.sub}}</span>
                  <span class='src'>{{x.source}}</span>
                </span>
              </button>
            </li>
          {{/each}}
        </ul>
      {{else}}
        <EmptyState
          @title='No media yet'
          @message='Captures, films and clips show here as MediaAsset cards.'
          @size='s'
        />
      {{/if}}
    </section>

    <section class='block' aria-labelledby='md-week'>
      <div class='bar'>
        <h2 id='md-week'>{{this.thisWeek.heading}}</h2>
        {{#if this.tabs.length}}
          <div class='tabs' role='group' aria-label='Visual'>
            {{#each this.tabs as |t|}}
              <button
                type='button'
                class='tab {{if t.on "on"}}'
                title={{t.title}}
                aria-pressed={{if t.on 'true' 'false'}}
                {{on 'click' (fn this.pick t.id)}}
              >{{t.label}}</button>
            {{/each}}
          </div>
        {{/if}}
      </div>
      {{#if this.current}}
        <div class='week'>
          <div class='player'>
            <div class='stage'>
              <div class='frame-wrap'>
                <div class='shot t-{{this.stage.tone}}'>
                  <span class='src'>{{this.stage.src}}</span>
                  <span class='cap'>{{this.stage.caption}}</span>
                </div>
              </div>
              <span class='pill l'>{{this.stage.badge}}</span>
              <span class='pill r'>{{this.stage.state}}</span>
              <span class='prog'><span
                  style={{this.stage.progress}}
                ></span></span>
            </div>
            <div class='shots'>
              {{#each this.shots as |s|}}
                <button
                  type='button'
                  class='shotbtn {{if s.on "on"}}'
                  aria-pressed={{if s.on 'true' 'false'}}
                  {{on 'click' (fn this.pickShot s.i)}}
                >
                  <span class='at'>{{s.at}}</span>
                  <span class='sl'>{{s.label}}</span>
                </button>
              {{/each}}
            </div>
          </div>
          <aside class='side'>
            {{#if this.current.n.day}}<span
                class='eyebrow'
              >{{this.current.n.day}}</span>{{/if}}
            <b class='title'>{{this.current.m.title}}</b>
            {{#if this.current.m.caption}}<span
                class='post'
              >{{this.current.m.caption}}</span>{{/if}}
            {{#if this.current.n.outputs.length}}
              <div class='outs'>
                <span class='eyebrow'>Outputs</span>
                {{#each this.current.n.outputs as |o|}}
                  <div class='out'><span>{{o.name}}</span><span
                      class='mono'
                    >{{o.spec}}</span></div>
                {{/each}}
              </div>
            {{/if}}
            {{#if this.current.n.why}}
              <div class='why'><span class='eyebrow'>Why this visual</span><span
                >{{this.current.n.why}}</span></div>
            {{/if}}
            {{#if this.current.m.recipe}}
              <div class='why'><span class='eyebrow'>How it renders</span><code
                >{{this.current.m.recipe}}</code></div>
            {{/if}}
            <div class='acts'>
              {{#if this.stage.ready}}
                <span class='done'>Rendered and ready</span>
              {{else if this.stage.queued}}
                <span class='done'>{{this.stage.queuedLabel}}</span>
                <Button
                  @appearance='outlined'
                  @busy={{this.fw.isBusy (this.busyKey this.current.m)}}
                  {{on 'click' (fn this.markReady this.current.m)}}
                >Rendered it? Mark ready</Button>
              {{else}}
                <Button
                  @appearance='accent'
                  @tone='attention'
                  @busy={{this.fw.isBusy (this.busyKey this.current.m)}}
                  {{on 'click' (fn this.queueRender this.current.m)}}
                >{{this.stage.renderLabel}}</Button>
              {{/if}}
              {{#if this.current.m.recipe}}<Button
                  @appearance='outlined'
                  {{on 'click' (fn this.copyRecipe this.current.m)}}
                >Copy the recipe</Button>{{/if}}
              <Button
                @appearance='plain'
                {{on 'click' (fn this.fw.open this.current.m)}}
              >Open</Button>
            </div>
          </aside>
        </div>
      {{else}}
        <EmptyState
          @title='No storyboards yet'
          @message='A MediaAsset with shots shows here as a storyboard you can step through.'
          @size='s'
        />
      {{/if}}
    </section>

    <section class='gates'>
      <span><b>Gate:</b>
        a realm must allow screenshot captures in its config before Flywheel can
        capture it.</span>
      <span><b>Bar for films:</b>
        start from the realm’s own films; a dark screen recording in a fake
        browser failed review.</span>
      <span><b>Privacy:</b>
        anything showing a real school, children or named people needs consent
        first.</span>
    </section>

    <style scoped>
      .hero {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(520px, 100%), 1fr));
        gap: 32px;
        align-items: center;
      }
      .hero-copy {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      .eyebrow {
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      h1 {
        margin: 0;
        font: 500 38px/1.1 var(--fw-display, sans-serif);
        letter-spacing: -0.025em;
        text-wrap: balance;
      }
      .lede {
        margin: 0;
        font-size: 17px;
        color: var(--fw-ink-2, #3e3d39);
        text-wrap: pretty;
      }
      .stat {
        display: flex;
        flex-direction: column;
        gap: 12px;
        padding: 22px;
        border-radius: 18px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        min-width: 0;
      }
      .grid {
        display: grid;
        grid-template-columns: minmax(0, 1fr) auto auto;
        gap: 10px 20px;
        align-items: center;
      }
      .col-h {
        text-align: right;
        font: 11px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .lab {
        display: flex;
        flex-direction: column;
        gap: 6px;
        min-width: 0;
      }
      .lab b {
        font-weight: 600;
      }
      .lab b.rest {
        color: var(--fw-ink-2, #3e3d39);
      }
      .track {
        display: block;
        height: 14px;
      }
      .fill {
        display: block;
        height: 100%;
        border-radius: 3px;
        background: var(--fw-line-strong, #c9c8c1);
      }
      .fill.lead {
        background: var(--fw-ink, #131416);
      }
      .sub,
      .fine,
      .quiet {
        font-size: 12px;
        color: var(--fw-muted, #5f5d57);
      }
      .big {
        text-align: right;
        font: 400 26px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .big.dim {
        color: var(--fw-ink-2, #3e3d39);
      }
      .fine {
        margin: 0;
      }
      .block {
        display: flex;
        flex-direction: column;
        gap: 14px;
      }
      h2 {
        margin: 0;
        font: 500 22px var(--fw-display, sans-serif);
        letter-spacing: -0.02em;
      }
      .bar {
        display: flex;
        flex-wrap: wrap;
        align-items: baseline;
        gap: 8px 16px;
      }
      .findings {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(300px, 100%), 1fr));
        gap: 12px;
      }
      .finding {
        display: flex;
        flex-direction: column;
        gap: 8px;
        padding: 18px;
        border-radius: 14px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .finding b {
        font-size: 15px;
        font-weight: 600;
        color: var(--fw-ink, #131416);
      }
      .finding.warn {
        background: var(--fw-sunk, #fafaf8);
        border-color: var(--fw-line-strong, #c9c8c1);
      }
      .finding.rule {
        background: var(--fw-sunk, #fafaf8);
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
      }
      .tag {
        font: 500 11px var(--fw-mono, monospace);
        text-transform: uppercase;
        color: var(--fw-muted, #5f5d57);
      }
      .tag.good {
        color: var(--fw-ink, #131416);
      }
      .finding.warn .tag {
        color: var(--fw-ink, #131416);
      }
      .ways {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(min(340px, 100%), 1fr));
        gap: 12px;
      }
      .way {
        display: flex;
        flex-direction: column;
        gap: 10px;
        padding: 18px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .way b {
        font-size: 17px;
        font-weight: 600;
      }
      code {
        padding: 8px 10px;
        border-radius: 8px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
        font: 12px var(--fw-mono, monospace);
        overflow-wrap: anywhere;
      }
      .how {
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .library {
        margin: 4px 0 0;
        padding: 0;
        list-style: none;
        display: flex;
        flex-wrap: wrap;
        gap: 16px;
      }
      .library li {
        width: min(360px, 100%);
      }
      .asset {
        all: unset;
        box-sizing: border-box;
        width: 100%;
        height: 240px;
        display: flex;
        overflow: hidden;
        cursor: pointer;
        border-radius: 12px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .asset:hover {
        border-color: var(--fw-line-strong, #c9c8c1);
      }
      .asset:focus-visible,
      .tab:focus-visible,
      .shotbtn:focus-visible {
        outline: 2px solid var(--fw-ink, #131416);
        outline-offset: 2px;
      }
      .thumb {
        flex: none;
        width: 53%;
        height: 100%;
      }
      .meta {
        flex: 1;
        min-width: 0;
        padding: 16px;
        display: flex;
        flex-direction: column;
        gap: 6px;
      }
      .meta .eyebrow {
        font-size: 10px;
      }
      .meta b {
        margin-top: 4px;
        font-size: 15px;
        font-weight: 600;
        line-height: 1.3;
      }
      .spec,
      .src,
      .mono {
        font: 10px var(--fw-mono, monospace);
        color: var(--fw-muted, #5f5d57);
      }
      .msub {
        font-size: 12px;
        line-height: 1.45;
        color: var(--fw-ink-2, #3e3d39);
        display: -webkit-box;
        -webkit-line-clamp: 4;
        -webkit-box-orient: vertical;
        overflow: hidden;
      }
      .src {
        margin-top: auto;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .tabs {
        flex: 1 1 auto;
        min-width: 0;
        display: flex;
        flex-wrap: wrap;
        justify-content: flex-end;
        gap: 6px;
      }
      .tab {
        all: unset;
        box-sizing: border-box;
        max-width: 220px;
        height: 36px;
        padding: 0 12px;
        display: inline-flex;
        align-items: center;
        border-radius: 999px;
        border: 1px solid var(--fw-line-strong, #c9c8c1);
        font: 500 13px var(--fw-sans, sans-serif);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
        cursor: pointer;
      }
      .tab.on {
        background: var(--fw-ink, #131416);
        border-color: var(--fw-ink, #131416);
        color: var(--fw-paper, #f4f4f1);
      }
      .week {
        display: flex;
        flex-wrap: wrap;
        gap: 24px;
        align-items: flex-start;
      }
      .player {
        flex: 999 1 560px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 12px;
      }
      .stage {
        position: relative;
        aspect-ratio: 16 / 9;
        border-radius: 16px;
        overflow: hidden;
        background: #0e0f12;
        color: #f2f0ea;
        container-type: inline-size;
      }
      .frame-wrap {
        position: absolute;
        inset: 0;
        display: flex;
        padding: 8%;
      }
      .shot {
        width: 100%;
        height: 100%;
        box-sizing: border-box;
        padding: 6% 7%;
        border-radius: 12px;
        display: flex;
        flex-direction: column;
        justify-content: flex-end;
        gap: 10px;
      }
      .t-light {
        background: #fff;
        color: #131416;
        box-shadow: 0 30px 60px rgb(0 0 0 / 0.45);
      }
      .t-paper {
        background: #fbfaf6;
        color: #131416;
        border-top: 10px solid #e9e6dc;
        box-shadow: 0 30px 60px rgb(0 0 0 / 0.45);
      }
      .shot .src {
        font: 500 11px var(--fw-mono, monospace);
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: inherit;
        opacity: 0.6;
        white-space: normal;
      }
      .shot .cap {
        font: 500 clamp(16px, 4cqw, 30px) / 1.15 var(--fw-display, sans-serif);
      }
      .pill {
        position: absolute;
        top: 14px;
        padding: 4px 10px;
        border-radius: 999px;
        background: rgb(0 0 0 / 0.5);
        color: #f2f0ea;
        font: 500 11px var(--fw-mono, monospace);
        text-transform: uppercase;
      }
      .pill.l {
        left: 16px;
      }
      .pill.r {
        right: 16px;
      }
      .prog {
        position: absolute;
        left: 0;
        right: 0;
        bottom: 0;
        height: 4px;
        background: rgb(255 255 255 / 0.15);
      }
      .prog span {
        display: block;
        height: 100%;
        background: #f2f0ea;
        transition: width 0.25s ease;
      }
      .shots {
        display: grid;
        grid-template-columns: repeat(auto-fit, minmax(104px, 1fr));
        gap: 8px;
      }
      .shotbtn {
        all: unset;
        box-sizing: border-box;
        min-height: 64px;
        padding: 10px;
        display: flex;
        flex-direction: column;
        gap: 4px;
        border-radius: 10px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
        cursor: pointer;
      }
      .shotbtn.on {
        background: var(--fw-panel, #fff);
        border: 2px solid var(--fw-ink, #131416);
      }
      .at {
        font: 600 11px var(--fw-mono, monospace);
      }
      .sl {
        font-size: 12px;
        line-height: 1.3;
      }
      .side {
        flex: 1 1 320px;
        min-width: 0;
        display: flex;
        flex-direction: column;
        gap: 14px;
        padding: 20px;
        border-radius: 16px;
        background: var(--fw-panel, #fff);
        border: 1px solid var(--fw-line, #deddd7);
      }
      .title {
        font-size: 18px;
        font-weight: 600;
        line-height: 1.3;
      }
      .post {
        font-size: 14px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .outs,
      .why {
        display: flex;
        flex-direction: column;
        gap: 6px;
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .out {
        display: flex;
        flex-wrap: wrap;
        justify-content: space-between;
        gap: 4px 10px;
        padding: 8px 10px;
        border-radius: 8px;
        background: var(--fw-sunk, #fafaf8);
        border: 1px solid var(--fw-line, #deddd7);
        color: var(--fw-ink, #131416);
      }
      .out .mono {
        font-size: 12px;
      }
      .acts {
        display: flex;
        flex-wrap: wrap;
        gap: 8px;
        align-items: center;
      }
      .done {
        font: 500 12px var(--fw-mono, monospace);
        text-transform: uppercase;
      }
      .gates {
        display: flex;
        flex-wrap: wrap;
        gap: 12px 24px;
        padding: 18px 20px;
        border-radius: 16px;
        border: 1px dashed var(--fw-line-strong, #c9c8c1);
        font-size: 13px;
        color: var(--fw-ink-2, #3e3d39);
      }
      .gates b {
        font-weight: 600;
        color: var(--fw-ink, #131416);
      }
      @container (max-width: 620px) {
        h1 {
          font-size: 30px;
        }
        .stat {
          padding: 16px;
        }
        .grid {
          gap: 8px 12px;
        }
        .big {
          font-size: 20px;
        }
        .asset {
          height: 200px;
        }
        .tabs {
          justify-content: flex-start;
        }
        .pill.r {
          display: none;
        }
      }
    </style>
  </template>

  busyKey = (m: MediaAsset) => `media-${m.id}`;
}
