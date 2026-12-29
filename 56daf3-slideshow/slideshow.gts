import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import BooleanField from '@cardstack/base/boolean';
import enumField from '@cardstack/base/enum';
import PresentationIcon from '@cardstack/boxel-icons/presentation';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { tracked } from '@glimmer/tracking';
import { eq } from '@cardstack/boxel-ui/helpers';
import PanelOpenIcon from '@cardstack/boxel-icons/panel-left-open';
import PanelCloseIcon from '@cardstack/boxel-icons/panel-left-close';
import PanelBottomIcon from '@cardstack/boxel-icons/panel-bottom';
import LayoutGridIcon from '@cardstack/boxel-icons/layout-grid';
import PlayIcon from '@cardstack/boxel-icons/player-play';
import NotesIcon from '@cardstack/boxel-icons/notes';
import LayoutDashboardIcon from '@cardstack/boxel-icons/layout-dashboard';
import { modifier } from 'ember-modifier';
import { realmURL } from '@cardstack/runtime-common';
import { CardPalette, TileEditor } from './arrange';
import { Slide } from './slide';
import { Stage } from './stage';
import { SlideList } from './slide-list';
import { Presenter } from './presenter';

// A deck whose slides are other cards. The deck owns only the showing of them
// (paging, keys, the slide list, the grid, presenter and audience windows);
// each linked card presents itself in its own isolated format, so any realm
// builds a show by linking the cards it already has.
//
// The views live in their own files: stage.gts (the slides, the look and the
// transitions), slide-list.gts (the strip beside the stage and the grid over
// it), presenter.gts (notes, next slide, timer) and arrange.gts (placing cards
// on the slide on stage). This file holds the state they share and the bar
// under the stage.
//
// Layers, each overriding only the one above: the Theme (colours and fonts,
// through the variables below), the look (the frame's shape and the default
// transition), the slide's own card (its layout and words), and the deck's
// per-slide settings (skip, transition).
//
// A theme restyles the stage through: --slideshow-background,
// --slideshow-rim, --slideshow-glass-blur, --slideshow-glass-shadow,
// --slideshow-controls-shadow, --slideshow-pane-background,
// --slideshow-frame-width and --slideshow-ease. The theme's
// --brand-primary-mark, when it has one, shows at the left of the bar.
// Slides render from the model, not @fields.slides: the host puts a
// click-to-open overlay on every card in a linksToMany field, which would
// swallow clicks meant for the slide's own controls.

// How one slide shows in this deck. It lives on the deck, not on the slide,
// because the same card can be a slide in several decks.
export class SlideSetting extends FieldDef {
  static displayName = 'Slide Setting';
  @field slideId = contains(StringField);
  // left out when presenting, the PDF and the PowerPoint
  @field skip = contains(BooleanField);
  // empty follows the look
  @field transition = contains(
    enumField(StringField, { options: ['fade', 'cut', 'push'] }),
  );
}

// Fills what a slide's picture leaves clear (its rounded corners) with the
// colour just inside its top edge, and answers that colour for the page.
function fillBehind(canvas: HTMLCanvasElement) {
  let ctx = canvas.getContext('2d')!;
  let { data } = ctx.getImageData(Math.floor(canvas.width / 2), 8, 1, 1);
  let edge =
    '#' +
    [...data.slice(0, 3)].map((c) => c.toString(16).padStart(2, '0')).join('');
  ctx.globalCompositeOperation = 'destination-over';
  ctx.fillStyle = edge;
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  return edge;
}

// the look's own move between slides
const LOOK_TRANSITION: Record<string, string> = {
  plain: 'push',
  editorial: 'push',
  keynote: 'fade',
  exhibit: 'fade',
};

export class SlideShow extends CardDef {
  static displayName = 'Slide Show';
  static icon = PresentationIcon;
  static prefersWideFormat = true;

  @field slides = linksToMany(CardDef);
  @field look = contains(
    enumField(StringField, {
      options: ['plain', 'keynote', 'exhibit', 'editorial'],
    }),
  );
  // where the slide list starts: on the left (the default), along the
  // bottom, or hidden; viewers can still open, close and move it
  @field slideList = contains(
    enumField(StringField, { options: ['left', 'bottom', 'hidden'] }),
  );
  @field slideSettings = containsMany(SlideSetting);
  // id of the slide last on stage; the deck reopens there
  @field currentSlide = contains(StringField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: SlideShow) {
      return this.cardInfo?.name || 'Slide show';
    },
  });

  static fitted = class Fitted extends Component<typeof SlideShow> {
    <template>
      <div class='tile'>
        <div class='pane'>
          <span class='count'>{{@model.slides.length}} slides</span>
          <h3>{{@model.cardTitle}}</h3>
        </div>
      </div>
      <style scoped>
        .tile {
          display: flex;
          align-items: flex-end;
          height: 100%;
          padding: var(--boxel-sp-xs);
          box-sizing: border-box;
          overflow: hidden;
          background: var(--slideshow-background, none);
        }
        .pane {
          width: 100%;
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
          border-radius: var(--radius, var(--boxel-border-radius));
          background: var(--slideshow-pane-background, transparent);
          color: var(--card-foreground, inherit);
          backdrop-filter: var(--slideshow-glass-blur, none);
          box-sizing: border-box;
          overflow: hidden;
        }
        .count {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground, var(--boxel-450));
        }
        h3 {
          margin: 0;
          font-size: var(--boxel-font-size);
          font-weight: 700;
          line-height: 1.2;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
      </style>
    </template>
  };
}

// The PowerPoint writer loads only when someone exports.
const PPTX_LIB = 'https://esm.sh/pptxgenjs@3.12.0';
const JSPDF = 'https://esm.sh/jspdf@2.5.1';
const HTML_TO_IMAGE = 'https://esm.sh/html-to-image@1.11.11';
const importUrl = new Function('u', 'return import(u)') as (
  u: string,
) => Promise<any>;

// A slide's words, for the speaker notes under its picture.
const NOTE_FIELDS = ['kicker', 'title', 'highlight', 'body', 'callout'];
function notesOf(card: any): string {
  if (typeof card?.notes === 'string' && card.notes.trim()) return card.notes;
  let parts = NOTE_FIELDS.map((k) => card?.[k]).filter(
    (v) => typeof v === 'string' && v.trim(),
  );
  return parts.length ? parts.join('\n\n') : String(card?.cardTitle ?? '');
}

const speakerNotes = (card: any): string =>
  typeof card?.notes === 'string' ? card.notes.trim() : '';

const fileName = (title: unknown, ext: string) =>
  (String(title ?? 'slides')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '') || 'slides') + ext;

// typing in a field (the transition menu, a slide's own inputs) keeps its keys
const isTyping = (t: EventTarget | null) =>
  t instanceof HTMLElement &&
  (t.isContentEditable || ['INPUT', 'TEXTAREA', 'SELECT'].includes(t.tagName));

class Isolated extends Component<typeof SlideShow> {
  @tracked index = Math.max(
    0,
    (this.args.model.slides ?? []).findIndex(
      (s) => s.id === this.args.model.currentSlide,
    ),
  );
  @tracked prevIndex: number | null = null;
  @tracked forward = true;
  // which download is being built ('pdf' | 'pptx'), and its progress
  @tracked exportBusy: string | null = null;
  @tracked exportStatus: string | null = null;
  // the slide list is part of editing, so it starts open
  @tracked panelOpen = this.args.model.slideList !== 'hidden';
  @tracked panelSide: 'left' | 'bottom' =
    this.args.model.slideList === 'bottom' ? 'bottom' : 'left';
  @tracked presenting = false;
  // presenter view: notes, the next slide and a timer beside the slide
  @tracked presenter = false;
  // whether the audience window shows the notes beside its next slide
  @tracked audienceNotes = false;
  // the grid of every slide, over the stage
  @tracked grid = false;
  channel: BroadcastChannel | undefined;
  stageEl: HTMLElement | undefined;
  rememberTimer: ReturnType<typeof setTimeout> | undefined;

  // the cards placed on the slide on stage, and the palette they come from
  tileEditor = new TileEditor({
    slide: () => this.slides[this.index],
    refusal: (slide) => this.arrangeRefusal(slide),
    load: (id) => (this.args.context as any)?.store?.get(id),
    save: (id) => this.saveDeck?.(id),
  });
  // Only a slide drawn by Slide's own template shows tiles; a card that draws
  // itself, or a slide the viewer can't change, has none to arrange.
  arrangeRefusal = (slide: CardDef) => {
    if ((slide.constructor as typeof CardDef).isolated !== Slide.isolated) {
      return 'This slide is a card with its own layout, so cards can’t be placed on it. Pick a slide made with Slide.';
    }
    if (this.args.context?.canInvoke?.('update', slide) === false) {
      return 'You can’t edit this slide, so its cards can’t be arranged.';
    }
    return undefined;
  };
  get realm() {
    return this.args.model[realmURL];
  }

  get slides() {
    return this.args.model.slides ?? [];
  }
  get count() {
    return this.slides.length;
  }
  get look() {
    return this.args.model.look || 'plain';
  }

  // ── per-slide settings ────────────────────────────────────────────────
  settingOf = (i: number) => {
    let id = this.slides[i]?.id;
    return id
      ? this.args.model.slideSettings?.find((s) => s.slideId === id)
      : undefined;
  };
  // skipped by hand, or the slide itself says not to show (e.g. a slide about
  // someone who has left)
  isSkipped = (i: number) =>
    Boolean(
      this.settingOf(i)?.skip ||
      (this.slides[i] as { hiddenFromDeck?: boolean } | undefined)
        ?.hiddenFromDeck,
    );
  overrideOf = (i: number) => this.settingOf(i)?.transition || '';
  transitionOf = (i: number) =>
    this.overrideOf(i) || LOOK_TRANSITION[this.look] || 'push';
  saveSetting = (
    i: number,
    change: { skip?: boolean; transition?: string },
  ) => {
    let id = this.slides[i]?.id;
    if (!id || !this.canArrange) return;
    let old = this.settingOf(i);
    let next = new SlideSetting({
      slideId: id,
      skip: change.skip ?? old?.skip ?? false,
      transition: (change.transition ?? old?.transition) || undefined,
    });
    let others = (this.args.model.slideSettings ?? []).filter(
      (s) => s.slideId !== id,
    );
    // a slide with nothing set needs no entry
    this.args.model.slideSettings =
      next.skip || next.transition ? [...others, next] : others;
    this.saveDeck?.(this.args.model.id as string);
  };
  toggleSkip = (i: number) => this.saveSetting(i, { skip: !this.isSkipped(i) });
  setTransition = (i: number, transition: string) =>
    this.saveSetting(i, { transition });

  // the nearest slide from i in direction dir that isn't skipped
  shownFrom = (i: number, dir: 1 | -1) => {
    for (let j = i; j >= 0 && j < this.count; j += dir) {
      if (!this.isSkipped(j)) return j;
    }
    return -1;
  };

  get notes() {
    return speakerNotes(this.slides[this.index]);
  }
  get nextSlide() {
    return this.slides[this.shownFrom(this.index + 1, 1)];
  }
  get isFirst() {
    return this.shownFrom(this.index - 1, -1) < 0;
  }
  get isLast() {
    return this.shownFrom(this.index + 1, 1) < 0;
  }
  get position() {
    return `${this.index + 1} / ${this.count}`;
  }
  get mainSide() {
    // the presenter view sits beside the slide, whatever side the list uses
    return this.presenter ? 'left' : this.panelSide;
  }

  // A second window opened from the presenter view shows only the slides and
  // follows along; its name says which deck it belongs to.
  get audienceName() {
    return `slideshow-audience:${this.args.model.id}`;
  }
  get isAudience() {
    return typeof window !== 'undefined' && window.name === this.audienceName;
  }

  // arranging saves the deck, so it needs a way to save (an argument now,
  // context.actions in older hosts)
  get saveDeck(): ((id: string) => void) | undefined {
    let a = this.args as any;
    return a.saveCard ?? a.context?.actions?.saveCard;
  }
  get canArrange() {
    return Boolean(this.saveDeck) && (this.args as any).canEdit !== false;
  }

  showPanel = (open: boolean, presenting: boolean, presenter: boolean) =>
    open && !presenting && !presenter;
  togglePanel = () => {
    this.panelOpen = !this.panelOpen;
  };
  toggleSide = () => {
    this.panelSide = this.panelSide === 'left' ? 'bottom' : 'left';
    this.panelOpen = true;
  };
  togglePresenter = () => {
    this.tileEditor.stop();
    this.presenter = !this.presenter;
  };
  toggleArrange = () => {
    this.presenter = false;
    this.tileEditor.toggle();
  };
  toggleGrid = () => {
    this.grid = !this.isAudience && !this.grid;
  };
  closeGrid = () => {
    this.grid = false;
  };
  toggleAudienceNotes = () => {
    this.audienceNotes = !this.audienceNotes;
    this.channel?.postMessage({ audienceNotes: this.audienceNotes });
  };
  openAudience = () => {
    window.open(
      this.args.model.id as string,
      this.audienceName,
      'popup,width=1280,height=800',
    );
  };

  // Every window showing this deck stays on the same slide: the presenter's,
  // the audience's, and a clicker pointed at either.
  sync = modifier((el: HTMLElement) => {
    this.stageEl = el;
    let id = this.args.model.id;
    if (!id || typeof BroadcastChannel === 'undefined') {
      return this.rememberNow;
    }
    let ch = new BroadcastChannel(`slideshow:${id}`);
    this.channel = ch;
    ch.onmessage = (e: MessageEvent) => {
      let d = e.data ?? {};
      if (typeof d.index === 'number') {
        this.show(d.index);
      } else if (typeof d.video === 'boolean') {
        // the window that was asked plays the sound; the others stay silent
        this.playVideo(d.video, true);
      } else if (typeof d.audienceNotes === 'boolean') {
        this.audienceNotes = d.audienceNotes;
      } else if (d.hello && !this.isAudience) {
        ch.postMessage({ index: this.index });
        ch.postMessage({ audienceNotes: this.audienceNotes });
      }
    };
    if (this.isAudience) {
      // after this render, not during it
      queueMicrotask(() => {
        this.presenting = true;
        ch.postMessage({ hello: true });
      });
    }
    return () => {
      this.rememberNow();
      ch.close();
      this.channel = undefined;
    };
  });
  // P plays or pauses the video on the slide on stage, here and in every
  // other window showing this deck
  get video() {
    return this.stageEl?.querySelector<HTMLVideoElement>(
      '[data-slideshow-current] video',
    );
  }
  playVideo = (play: boolean, muted: boolean) => {
    let v = this.video;
    if (!v) return;
    v.muted = muted;
    if (play) v.play().catch(() => undefined);
    else v.pause();
  };
  toggleVideo = () => {
    let v = this.video;
    if (!v) return;
    let play = v.paused;
    this.playVideo(play, false);
    this.channel?.postMessage({ video: play });
  };
  // the audience window can't go full screen by itself; one click does it
  audienceClick = (event: Event) => {
    if (!this.isAudience || document.fullscreenElement) return;
    (event.currentTarget as HTMLElement)
      .requestFullscreen?.()
      .catch(() => undefined);
  };

  move = (from: number, to: number) => {
    let slides = [...this.slides];
    if (!this.canArrange || from === to || to < 0 || to >= slides.length)
      return;
    let [moved] = slides.splice(from, 1);
    slides.splice(to, 0, moved);
    // keep the slide that is on stage on stage
    let cur = this.index;
    if (cur === from) this.index = to;
    else if (from < cur && to >= cur) this.index = cur - 1;
    else if (from > cur && to <= cur) this.index = cur + 1;
    this.prevIndex = null;
    this.args.model.slides = slides;
    this.saveDeck?.(this.args.model.id as string);
  };
  // takes the slide out of this deck; the slide card itself stays in its realm
  remove = (i: number) => {
    let slides = [...this.slides];
    if (!this.canArrange || i < 0 || i >= slides.length) return;
    slides.splice(i, 1);
    if (i < this.index || this.index >= slides.length) {
      this.index = Math.max(0, this.index - 1);
    }
    this.prevIndex = null;
    this.args.model.slides = slides;
    this.saveDeck?.(this.args.model.id as string);
  };

  // Present: full screen, no panel or editing controls, keys only
  present = async (event: Event) => {
    this.tileEditor.stop();
    let stage = (event.currentTarget as HTMLElement).closest<HTMLElement>(
      '[data-slideshow-stage]',
    );
    this.panelOpen = false;
    this.presenting = true;
    // a skipped slide on stage gives way to the next one shown
    if (this.isSkipped(this.index)) this.go(this.shownFrom(this.index, 1));
    await stage?.requestFullscreen?.().catch(() => undefined);
    stage?.focus();
  };
  stopPresenting = () => {
    if (!this.isAudience) this.presenting = false;
    if (document.fullscreenElement) {
      document.exitFullscreen().catch(() => undefined);
    }
  };
  // leaving full screen (Esc, the browser's own control) ends presenting too
  watchFullscreen = modifier((el: HTMLElement) => {
    let onChange = () => {
      if (this.isAudience) return;
      if (this.presenting && document.fullscreenElement !== el) {
        this.presenting = false;
      }
    };
    document.addEventListener('fullscreenchange', onChange);
    return () => document.removeEventListener('fullscreenchange', onChange);
  });

  // Each slide becomes one picture, taken from the stage exactly as it shows
  // there: the deck steps through its slides, photographs each frame, then
  // goes back to where it was. Both downloads are built from these pictures.
  // (A server render of a lone slide card can't stand in: a slide that fills
  // its frame has no frame to fill there and comes out blank.)
  // ponytail: pictures, not editable PowerPoint text; map Slide fields to text boxes if people need to edit in PowerPoint
  captureSlides = async (stage: HTMLElement) => {
    let { toCanvas } = await importUrl(HTML_TO_IMAGE);
    let order = this.slides
      .map((s, i) => (s && !this.isSkipped(i) ? i : -1))
      .filter((i) => i >= 0);
    let start = this.index;
    let pages: {
      data: string;
      edge: string;
      notes: string;
      w: number;
      h: number;
    }[] = [];
    try {
      for (let [n, i] of order.entries()) {
        this.exportStatus = `Slide ${n + 1} of ${order.length}…`;
        this.show(i);
        // let it render and finish its transition
        await new Promise((r) => setTimeout(r, 700));
        let frame = stage.querySelector<HTMLElement>(
          '[data-slideshow-current="true"] [data-slideshow-frame]',
        );
        if (!frame) throw new Error(`slide ${n + 1} did not show`);
        let images = [...frame.querySelectorAll('img')];
        await Promise.race([
          Promise.all(images.map((img) => img.decode().catch(() => {}))),
          new Promise((r) => setTimeout(r, 4000)),
        ]);
        let canvas: HTMLCanvasElement = await toCanvas(frame, {
          pixelRatio: 1.5,
        });
        let edge = fillBehind(canvas);
        pages.push({
          // JPEG: a hundred full-size PNGs outgrow what one file string holds
          data: canvas.toDataURL('image/jpeg', 0.85),
          edge,
          notes: notesOf(this.slides[i]),
          w: frame.offsetWidth,
          h: frame.offsetHeight,
        });
      }
    } finally {
      this.show(start);
    }
    return pages;
  };

  // Builds one download; `kind` picks the file type.
  download = async (kind: 'pdf' | 'pptx', event: Event) => {
    let stage = (event.currentTarget as HTMLElement).closest<HTMLElement>(
      '[data-slideshow-stage]',
    );
    if (!stage || this.exportBusy) return;
    // the pictures show the slide, not the handles over it
    this.tileEditor.stop();
    this.exportBusy = kind;
    let title = this.args.model.cardTitle ?? 'Slides';
    try {
      let pages = await this.captureSlides(stage);
      this.exportStatus = 'Saving…';
      // pages take the stage frame's own shape, 10 inches wide
      let w = 10;
      let h = pages.length ? (w * pages[0].h) / pages[0].w : 6.25;
      // a slide of another shape (one with arranged cards) keeps it, centred
      let fit = (p: { w: number; h: number }) => {
        let scale = Math.min(w / p.w, h / p.h);
        let size = { w: p.w * scale, h: p.h * scale };
        return { ...size, x: (w - size.w) / 2, y: (h - size.h) / 2 };
      };
      if (kind === 'pptx') {
        let { default: PptxGenJS } = await importUrl(PPTX_LIB);
        let pptx = new PptxGenJS();
        pptx.defineLayout({ name: 'DECK', width: w, height: h });
        pptx.layout = 'DECK';
        pptx.title = title;
        for (let p of pages) {
          let slide = pptx.addSlide();
          slide.background = { color: p.edge.slice(1) };
          slide.addImage({ data: p.data, ...fit(p) });
          if (p.notes) slide.addNotes(p.notes);
        }
        await pptx.writeFile({ fileName: fileName(title, '.pptx') });
      } else {
        let { jsPDF } = await importUrl(JSPDF);
        let pdf = new jsPDF({
          orientation: 'landscape',
          unit: 'in',
          format: [w, h],
        });
        pages.forEach((p, i) => {
          if (i) pdf.addPage([w, h], 'landscape');
          pdf.setFillColor(p.edge);
          pdf.rect(0, 0, w, h, 'F');
          let at = fit(p);
          pdf.addImage(p.data, 'JPEG', at.x, at.y, at.w, at.h);
        });
        pdf.save(fileName(title, '.pdf'));
      }
      this.exportStatus = null;
    } catch (e: any) {
      this.exportStatus = `Download failed: ${e?.message ?? e}`;
    } finally {
      this.exportBusy = null;
    }
  };
  downloadPdf = (e: Event) => this.download('pdf', e);
  downloadPptx = (e: Event) => this.download('pptx', e);

  // puts slide i on stage, remembering the one leaving for the transition
  show = (i: number) => {
    let to = Math.max(0, Math.min(this.count - 1, i));
    if (to === this.index) return;
    this.tileEditor.select(null);
    this.prevIndex = this.index;
    this.forward = to > this.index;
    this.index = to;
  };
  go = (i: number) => {
    this.show(i);
    this.channel?.postMessage({ index: this.index });
    this.remember();
  };
  // Saves the slide on stage to the deck once the clicking settles, so
  // leaving the deck and coming back lands on the same slide. Only whoever
  // can edit the deck saves; other viewers start where the editor left it.
  remember = () => {
    if (!this.canArrange || this.isAudience) return;
    clearTimeout(this.rememberTimer);
    this.rememberTimer = setTimeout(this.rememberNow, 800);
  };
  // also run as the deck closes, so a late save can't overwrite what a newly
  // opened view of the same deck has saved since
  rememberNow = () => {
    if (this.rememberTimer === undefined) return;
    clearTimeout(this.rememberTimer);
    this.rememberTimer = undefined;
    let id = this.slides[this.index]?.id;
    if (!id || id === this.args.model.currentSlide) return;
    this.args.model.currentSlide = id;
    this.saveDeck?.(this.args.model.id as string);
  };
  // the arrows, keys and dots pass over skipped slides
  step = (dir: 1 | -1) => {
    let j = this.shownFrom(this.index + dir, dir);
    if (j >= 0) this.go(j);
  };
  prev = () => this.step(-1);
  next = () => this.step(1);
  first = () => this.go(this.shownFrom(0, 1));
  last = () => this.go(this.shownFrom(this.count - 1, -1));
  onKey = (event: Event) => {
    let e = event as KeyboardEvent;
    if (isTyping(e.target)) return;
    // a deck shown inside another deck's slide keeps its keys to itself
    if (
      [
        'ArrowRight',
        'PageDown',
        ' ',
        'ArrowLeft',
        'PageUp',
        'Home',
        'End',
        'g',
        'G',
        'p',
        'P',
      ].includes(e.key)
    ) {
      e.stopPropagation();
    }
    if (['ArrowRight', 'PageDown', ' '].includes(e.key)) {
      e.preventDefault();
      this.next();
    } else if (['ArrowLeft', 'PageUp'].includes(e.key)) {
      e.preventDefault();
      this.prev();
    } else if (e.key === 'Home') {
      this.first();
    } else if (e.key === 'End') {
      this.last();
    } else if ((e.key === 'g' || e.key === 'G') && !e.metaKey && !e.ctrlKey) {
      this.toggleGrid();
    } else if ((e.key === 'p' || e.key === 'P') && !e.metaKey && !e.ctrlKey) {
      this.toggleVideo();
    } else if (
      e.key === 'Escape' &&
      (this.grid || this.presenting || this.tileEditor.active)
    ) {
      // the host closes the card on Esc; here it only closes the grid, or
      // ends the show
      e.preventDefault();
      e.stopPropagation();
      if (this.grid) this.closeGrid();
      else if (this.tileEditor.active) this.tileEditor.stop();
      else this.stopPresenting();
    }
  };

  <template>
    {{! template-lint-disable no-invalid-interactive }}
    <section
      class='stage {{if this.presenting "presenting"}}'
      data-slideshow-stage
      tabindex='0'
      {{this.watchFullscreen}}
      {{this.sync}}
      {{on 'click' this.audienceClick}}
      aria-roledescription='slide deck'
      aria-label={{@model.cardTitle}}
      {{on 'keydown' this.onKey}}
    >
      {{#if this.count}}
        <div class='main side-{{this.mainSide}}'>
          {{#if (this.showPanel this.panelOpen this.presenting this.presenter)}}
            <SlideList
              @slides={{this.slides}}
              @index={{this.index}}
              @layout={{this.panelSide}}
              @canArrange={{this.canArrange}}
              @go={{this.go}}
              @move={{this.move}}
              @remove={{this.remove}}
              @isSkipped={{this.isSkipped}}
              @toggleSkip={{this.toggleSkip}}
              @overrideOf={{this.overrideOf}}
              @setTransition={{this.setTransition}}
            />
          {{/if}}
          <Stage
            @slides={{this.slides}}
            @index={{this.index}}
            @prevIndex={{this.prevIndex}}
            @forward={{this.forward}}
            @look={{this.look}}
            @deckTitle={{@model.cardTitle}}
            @presenting={{this.presenting}}
            @transitionOf={{this.transitionOf}}
            @isSkipped={{this.isSkipped}}
            @tileEditor={{this.tileEditor}}
          />
          {{#if this.tileEditor.active}}
            <CardPalette
              @editor={{this.tileEditor}}
              @context={{@context}}
              @realm={{this.realm.href}}
              @consumingRealm={{this.realm}}
            />
          {{/if}}
          {{#if this.isAudience}}
            <Presenter
              @position={{this.position}}
              @nextSlide={{this.nextSlide}}
              @notes={{this.notes}}
              @audience={{true}}
              @audienceNotes={{this.audienceNotes}}
            />
          {{else if this.presenter}}
            {{#unless this.presenting}}
              <Presenter
                @position={{this.position}}
                @nextSlide={{this.nextSlide}}
                @notes={{this.notes}}
                @openAudience={{this.openAudience}}
                @audienceNotes={{this.audienceNotes}}
                @toggleAudienceNotes={{this.toggleAudienceNotes}}
              />
            {{/unless}}
          {{/if}}
          {{#if this.grid}}
            <SlideList
              @slides={{this.slides}}
              @index={{this.index}}
              @layout='grid'
              @canArrange={{this.canArrange}}
              @go={{this.go}}
              @move={{this.move}}
              @remove={{this.remove}}
              @isSkipped={{this.isSkipped}}
              @toggleSkip={{this.toggleSkip}}
              @overrideOf={{this.overrideOf}}
              @setTransition={{this.setTransition}}
              @close={{this.closeGrid}}
            />
          {{/if}}
        </div>

        {{#if this.presenting}}
          <p class='present-hint' data-slideshow-controls aria-live='polite'>
            {{this.position}}
            {{#if this.isAudience}}
              · audience window, following the presenter · click for full screen
            {{else}}
              · ← → to move · G for all slides · P plays a video · Esc to exit
            {{/if}}
          </p>
        {{else}}
          <div class='deck-bar' data-slideshow-controls>
            <span class='logo' aria-hidden='true'></span>
            <nav class='controls' aria-label='Slide navigation'>
              <button
                type='button'
                class='nav-btn icon'
                aria-label={{if
                  this.panelOpen
                  'Hide slide list'
                  'Show slide list'
                }}
                title={{if this.panelOpen 'Hide slide list' 'Show slide list'}}
                aria-expanded={{if this.panelOpen 'true' 'false'}}
                {{on 'click' this.togglePanel}}
              >
                {{#if this.panelOpen}}
                  <PanelCloseIcon width='16' height='16' />
                {{else}}
                  <PanelOpenIcon width='16' height='16' />
                {{/if}}
              </button>
              <button
                type='button'
                class='nav-btn icon'
                aria-label={{if
                  (eq this.panelSide 'left')
                  'Show the slide list along the bottom'
                  'Show the slide list on the left'
                }}
                title={{if
                  (eq this.panelSide 'left')
                  'Slide list along the bottom'
                  'Slide list on the left'
                }}
                {{on 'click' this.toggleSide}}
              >
                {{#if (eq this.panelSide 'left')}}
                  <PanelBottomIcon width='16' height='16' />
                {{else}}
                  <PanelOpenIcon width='16' height='16' />
                {{/if}}
              </button>
              <button
                type='button'
                class='nav-btn icon'
                aria-label='All slides'
                title='All slides (G)'
                aria-pressed={{if this.grid 'true' 'false'}}
                {{on 'click' this.toggleGrid}}
              ><LayoutGridIcon width='16' height='16' /></button>
              <button
                type='button'
                class='nav-btn'
                disabled={{this.isFirst}}
                aria-label='Previous slide'
                {{on 'click' this.prev}}
              >‹</button>
              <ol class='dots'>
                {{#each this.slides as |_s i|}}
                  {{#unless (this.isSkipped i)}}
                    <li>
                      <button
                        type='button'
                        class='dot {{if (eq i this.index) "active"}}'
                        aria-label='Go to slide'
                        aria-current={{if (eq i this.index) 'step'}}
                        {{on 'click' (fn this.go i)}}
                      ></button>
                    </li>
                  {{/unless}}
                {{/each}}
              </ol>
              <span class='pos' aria-live='polite'>{{this.position}}</span>
              <button
                type='button'
                class='nav-btn primary'
                disabled={{this.isLast}}
                aria-label='Next slide'
                {{on 'click' this.next}}
              >›</button>
              <button
                type='button'
                class='export-btn present-btn'
                {{on 'click' this.present}}
              ><PlayIcon width='14' height='14' aria-hidden='true' />
                Present</button>
              {{#if this.canArrange}}
                <button
                  type='button'
                  class='export-btn with-icon'
                  aria-pressed={{if this.tileEditor.active 'true' 'false'}}
                  title='Place cards on this slide'
                  {{on 'click' this.toggleArrange}}
                ><LayoutDashboardIcon
                    width='14'
                    height='14'
                    aria-hidden='true'
                  />
                  Arrange</button>
              {{/if}}
              <button
                type='button'
                class='export-btn with-icon'
                aria-pressed={{if this.presenter 'true' 'false'}}
                {{on 'click' this.togglePresenter}}
              ><NotesIcon width='14' height='14' aria-hidden='true' />
                Presenter</button>
              <button
                type='button'
                class='export-btn'
                disabled={{this.exportBusy}}
                {{on 'click' this.downloadPdf}}
              >{{if
                  (eq this.exportBusy 'pdf')
                  'Preparing…'
                  'Download PDF'
                }}</button>
              <button
                type='button'
                class='export-btn'
                disabled={{this.exportBusy}}
                {{on 'click' this.downloadPptx}}
              >{{if
                  (eq this.exportBusy 'pptx')
                  'Preparing…'
                  'Download PPTX'
                }}</button>
            </nav>
            {{#if this.exportStatus}}
              <span
                class='export-status'
                role='status'
              >{{this.exportStatus}}</span>
            {{/if}}
          </div>
        {{/if}}
      {{else}}
        <p class='empty'>No slides yet. Link cards to the Slides field.</p>
      {{/if}}
    </section>

    <style scoped>
      .stage {
        display: flex;
        flex-direction: column;
        height: 100%;
        /* where the host gives no height, the width sets it, so the deck keeps
           one height from slide to slide instead of growing to each slide's
           content; capped at the viewport so the controls stay on screen and a
           tall slide scrolls inside its frame */
        aspect-ratio: 16 / 10;
        max-height: 100vh;
        /* on a wide screen the height cap makes the deck narrower than its
           box; keep it in the middle rather than against the left edge */
        margin-inline: auto;
        /* and when the host fixes its height on a narrow screen, the ratio
           would push it past the edge; the box's width wins */
        max-width: 100%;
        min-height: min(36rem, 100vh);
        overflow: hidden;
        background: var(--slideshow-background, var(--muted, var(--boxel-100)));
        color: var(--foreground, var(--boxel-dark));
        outline: none;
      }
      /* the slide list, the slides and the presenter view, side by side; the
         grid covers them */
      .main {
        position: relative;
        flex: 1;
        min-height: 0;
        display: flex;
      }
      /* the slide list along the bottom */
      .main.side-bottom {
        flex-direction: column-reverse;
      }
      .stage.presenting {
        width: 100vw;
        height: 100vh;
        max-width: none;
        max-height: none;
        min-height: 0;
        margin: 0;
        aspect-ratio: auto;
      }
      .stage.presenting:focus-visible {
        box-shadow: none;
      }
      /* a deck shown on another deck's slide fills the box it is given */
      .stage .stage {
        min-height: 0;
        max-height: none;
        aspect-ratio: auto;
      }
      .stage:focus-visible {
        box-shadow: inset 0 0 0 3px var(--ring, var(--boxel-highlight));
      }
      .present-hint {
        flex-shrink: 0;
        margin: 0;
        padding: var(--boxel-sp-xs);
        text-align: center;
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
        color: var(--muted-foreground, var(--boxel-450));
      }
      /* one slim bar under the slides: the theme's logo on the left (when it
         has one), paging centred */
      .deck-bar {
        position: relative;
        flex-shrink: 0;
        display: flex;
        justify-content: center;
        align-items: center;
        padding: var(--boxel-sp-xs) var(--boxel-sp-lg);
      }
      /* the logo and an equal space opposite share what the controls leave, so
         the controls stay centred and a long deck's shrink the logo, not cover it */
      .logo,
      .deck-bar::after {
        content: '';
        flex: 1 1 0;
        min-width: 0;
      }
      .logo {
        height: 1.375rem;
        background: var(--brand-primary-mark, none) left center / contain
          no-repeat;
      }
      .controls {
        display: flex;
        align-items: center;
        /* a long deck's dots must not push the buttons off the bar */
        min-width: 0;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-5xs);
        border-radius: 999px;
        background: var(--card, var(--boxel-light));
        border: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
        backdrop-filter: var(--slideshow-glass-blur, none);
        box-shadow: var(--slideshow-controls-shadow, none);
      }
      .nav-btn {
        width: 2.25rem;
        height: 2.25rem;
        border-radius: 999px;
        border: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
        background: var(--secondary, var(--boxel-light));
        color: var(--secondary-foreground, var(--boxel-dark));
        font-size: 1.25rem;
        line-height: 1;
        cursor: pointer;
      }
      .nav-btn.icon {
        display: grid;
        place-items: center;
      }
      .nav-btn[aria-pressed='true'],
      .export-btn[aria-pressed='true'] {
        border-color: var(--primary, var(--boxel-dark));
      }
      .nav-btn.primary {
        background: var(--primary, var(--boxel-dark));
        color: var(--primary-foreground, var(--boxel-light));
      }
      .nav-btn:disabled {
        opacity: 0.35;
        cursor: default;
      }
      .export-btn {
        height: 2.25rem;
        padding: 0 var(--boxel-sp-sm);
        border-radius: 999px;
        border: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
        background: var(--secondary, var(--boxel-light));
        color: var(--secondary-foreground, var(--boxel-dark));
        font: inherit;
        font-size: var(--boxel-font-size-sm);
        font-weight: 600;
        cursor: pointer;
      }
      .export-btn:disabled {
        cursor: progress;
      }
      .export-btn.with-icon,
      .export-btn.present-btn {
        display: inline-flex;
        align-items: center;
        gap: var(--boxel-sp-4xs);
      }
      .export-btn.present-btn {
        border-color: var(--primary, var(--boxel-dark));
        background: var(--primary, var(--boxel-dark));
        color: var(--primary-foreground, var(--boxel-light));
      }
      .nav-btn:focus-visible,
      .export-btn:focus-visible,
      .dot:focus-visible {
        outline: 2px solid var(--ring, var(--boxel-highlight));
        outline-offset: 2px;
      }
      .export-status {
        position: absolute;
        right: var(--boxel-sp-lg);
        top: 50%;
        translate: 0 -50%;
        max-width: 16rem;
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground, var(--boxel-450));
        text-align: right;
      }
      .dots {
        display: flex;
        flex: 0 1 auto;
        min-width: 0;
        overflow-x: auto;
        scrollbar-width: none;
        gap: var(--boxel-sp-2xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .dot {
        display: block;
        width: 0.5rem;
        height: 0.5rem;
        padding: 0;
        border: 0;
        border-radius: 999px;
        background: var(--muted-foreground, var(--boxel-450));
        opacity: 0.4;
        cursor: pointer;
        transition:
          width 400ms var(--slideshow-ease, ease),
          opacity 400ms var(--slideshow-ease, ease);
      }
      .dot.active {
        width: 1.5rem;
        background: var(--primary, var(--boxel-dark));
        opacity: 1;
      }
      .pos {
        min-width: 3rem;
        text-align: center;
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
        color: var(--muted-foreground, var(--boxel-450));
      }
      .empty {
        margin: auto;
        color: var(--muted-foreground, var(--boxel-450));
      }
      @media (prefers-reduced-motion: reduce) {
        .dot {
          transition: none !important;
        }
      }
    </style>
  </template>
}

SlideShow.isolated = Isolated;
