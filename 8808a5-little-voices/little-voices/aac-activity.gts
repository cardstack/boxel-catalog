import {
  CardDef,
  Component,
  field,
  contains,
  containsMany,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import MarkdownField from '@cardstack/base/markdown';
import ImageDef from '@cardstack/base/image-file-def';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { concat, fn } from '@ember/helper';
import { modifier } from 'ember-modifier';
import { dropTask, restartableTask, timeout } from 'ember-concurrency';
import { add, and, cssVar, eq } from '@cardstack/boxel-ui/helpers';
import { AlertDialog } from '@cardstack/pretui/components/alert-dialog';
import { Button } from '@cardstack/pretui/components/button';
import { Checkbox } from '@cardstack/pretui/components/checkbox';
import { Drawer } from '@cardstack/pretui/components/drawer';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import { SegmentedControl } from '@cardstack/pretui/components/segmented-control';
import BookOpenIcon from '@cardstack/boxel-icons/book-open';
import PlayIcon from '@cardstack/boxel-icons/play';
import ChevronLeftIcon from '@cardstack/boxel-icons/chevron-left';
import ChevronRightIcon from '@cardstack/boxel-icons/chevron-right';
import MusicIcon from '@cardstack/boxel-icons/music';
import SquareIcon from '@cardstack/boxel-icons/square';
import Volume2Icon from '@cardstack/boxel-icons/volume-2';
import DeleteIcon from '@cardstack/boxel-icons/delete';
import XIcon from '@cardstack/boxel-icons/x';
import RotateCcwIcon from '@cardstack/boxel-icons/rotate-ccw';
import SparklesIcon from '@cardstack/boxel-icons/sparkles';
import HandIcon from '@cardstack/boxel-icons/hand';
import LockIcon from '@cardstack/boxel-icons/lock';
import CircleHelpIcon from '@cardstack/boxel-icons/circle-help';
import MessageCircleIcon from '@cardstack/boxel-icons/message-circle';
import ArrowRightIcon from '@cardstack/boxel-icons/arrow-right';
import ArrowLeftIcon from '@cardstack/boxel-icons/arrow-left';
import CheckIcon from '@cardstack/boxel-icons/check';
import StarIcon from '@cardstack/boxel-icons/star';
import PartyPopperIcon from '@cardstack/boxel-icons/party-popper';
import DownloadIcon from '@cardstack/boxel-icons/download';
import {
  AacSymbol,
  ARASAAC_CREDIT,
  PictureCredit,
  SymbolTile,
  symbolImage,
  symbolSpeech,
  wordClassColor,
} from './aac-symbol';
import {
  AacChoiceBoard,
  boardChoices,
  ChoiceBoardPlayer,
  choiceText,
  LEVELS,
  LevelField,
} from './aac-choice-board';
import { normalizeWord, speak, speakLine, stopSpeaking } from './speech';
import {
  playSingAlong,
  TUNES,
  TUNE_OPTIONS,
  type SingAlongHandle,
} from './melody';
import enumField from '@cardstack/base/enum';
import { downloadWorksheet, type PuzzleWord } from './worksheet-pdf';
import { realmURL } from '@cardstack/runtime-common';

const TuneField = enumField(StringField, { options: TUNE_OPTIONS });

// Month values sort in calendar order; labels are what people see.
export const MONTHS = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
].map((label, i) => ({ value: String(i + 1).padStart(2, '0'), label }));

// Add a new category here and it shows up in the editor and the library.
export const CATEGORIES = [
  { value: 'nursery', label: 'Nursery rhymes' },
  { value: 'holidays', label: 'Holidays & celebrations' },
  { value: 'seasons', label: 'Seasons & weather' },
  { value: 'food', label: 'Food & cooking' },
  { value: 'animals', label: 'Animals' },
  { value: 'feelings', label: 'Feelings & friends' },
  { value: 'routines', label: 'Daily routines' },
  { value: 'nature', label: 'Nature & outdoors' },
  { value: 'concepts', label: 'Colors, shapes & numbers' },
  { value: 'movement', label: 'Music & movement' },
  { value: 'community', label: 'Community helpers' },
  { value: 'other', label: 'Other' },
];

const MonthField = enumField(StringField, { options: MONTHS });
const CategoryField = enumField(StringField, { options: CATEGORIES });

const STEPS = [
  { value: 'listen', label: 'Listen', icon: BookOpenIcon },
  { value: 'build', label: 'Play', icon: HandIcon },
  { value: 'choose', label: 'Ask', icon: CircleHelpIcon },
  { value: 'talk', label: 'Talk', icon: MessageCircleIcon },
];

const TALK_TABS = [
  { value: 'core', label: 'Core words' },
  { value: 'song', label: 'Song words' },
];

const PUZZLE_DIFFICULTY: Record<string, 'easy' | 'medium' | 'hard'> = {
  aac: 'easy',
  regular: 'medium',
  advanced: 'hard',
};

export interface Word {
  index: number;
  text: string;
  // Starts a new row on the page (a line break in the activity's line).
  breakBefore?: boolean;
  symbol?: AacSymbol;
  // Key words get a picture on the page and a slot in "Your turn".
  key: boolean;
}

export interface Line {
  key: number;
  text: string;
  words: Word[];
  keyWords: Word[];
}

// Most pictures a page shows when the line does not pick its own.
const AUTO_KEY_WORDS = 2;
// Which kinds of words make the best picture when choosing automatically.
const KEY_PRIORITY = ['thing', 'describe', 'action', 'person', 'social'];

// Turns the activity's lines into words, pairing each word with the
// vocabulary symbol whose label, spoken text, or alternate spelling matches,
// allowing for plurals and possessives ("horses", "king's").
// Words wrapped in *stars* are the line's key pictures; a line with no stars
// gets up to two picked automatically (things first, each picture once).
export function buildLines(activity?: AacActivity): Line[] {
  const lookup = new Map<string, AacSymbol>();
  for (const symbol of activity?.vocabulary ?? []) {
    if (!symbol) continue;
    const keys = [symbol.label, symbol.speakAs, ...(symbol.alsoMatches ?? [])];
    for (const key of keys) {
      const k = normalizeWord(key ?? '');
      if (k && !lookup.has(k)) lookup.set(k, symbol);
    }
  }
  const find = (token: string) => {
    const k = normalizeWord(token);
    return (
      lookup.get(k) ??
      lookup.get(k.replace(/'s?$/, '')) ??
      (k.endsWith('es') ? lookup.get(k.slice(0, -2)) : undefined) ??
      (k.endsWith('s') ? lookup.get(k.slice(0, -1)) : undefined)
    );
  };
  let index = 0;
  return (activity?.lines ?? []).filter(Boolean).map((raw, key) => {
    const words: Word[] = raw.split('\n').flatMap((row, r) =>
      row
        .split(/\s+/)
        .filter(Boolean)
        .map((token, t) => {
          const text = token.replace(/\*/g, '');
          return {
            index: index++,
            text,
            symbol: find(text),
            key: token.includes('*'),
            breakBefore: r > 0 && t === 0,
          };
        }),
    );
    for (const w of words) {
      if (!w.symbol) w.key = false;
    }
    if (!raw.includes('*')) {
      const seen = new Set<AacSymbol>();
      const rank = (w: Word) => {
        const r = KEY_PRIORITY.indexOf(w.symbol?.wordClass ?? '');
        return r < 0 ? KEY_PRIORITY.length : r;
      };
      words
        .filter((w) => w.symbol && !seen.has(w.symbol) && seen.add(w.symbol))
        .sort((a, b) => rank(a) - rank(b) || a.index - b.index)
        .slice(0, AUTO_KEY_WORDS)
        .forEach((w) => (w.key = true));
    }
    return {
      key,
      text: words.map((w) => w.text).join(' '),
      words,
      keyWords: words.filter((w) => w.key),
    };
  });
}

// Stable "mixed up" order for the picture bank, so it does not reshuffle on
// every render but also does not mirror the order of the song.
function mixedUp(symbols: AacSymbol[]) {
  const score = (s: AacSymbol) =>
    [...(s.label ?? '')].reduce((h, c) => (h * 31 + c.charCodeAt(0)) % 997, 7);
  return [...symbols].sort((a, b) => score(a) - score(b));
}

// The word as a word card shows it: no commas or full stops.
function cardText(word: string) {
  return word.replace(/[^\p{L}\p{N}']/gu, '');
}

type DropHandler = (symbol: AacSymbol, slotIndex: number) => void;

// Pointer-based drag so it works with a finger on iPads as well as a mouse.
// A tap without movement falls through to the tile's normal click.
const dragToSlot = modifier(
  (element: HTMLElement, [symbol, onDrop]: [AacSymbol, DropHandler]) => {
    let pointerId: number | null = null;
    let startX = 0;
    let startY = 0;
    let offsetX = 0;
    let offsetY = 0;
    let width = 0;
    let height = 0;
    let ghost: HTMLElement | null = null;
    let over: HTMLElement | null = null;

    // Magnetic: once the picture leaves the shelf, it belongs to the
    // closest empty spot that wants it — wherever the child lets go. Only a
    // picture no spot on this page wants goes to the nearest spot (which
    // just wiggles). Letting go over the shelf puts the picture back.
    const slotNear = (x: number, y: number) => {
      const under = document.elementFromPoint(x, y) as HTMLElement | null;
      if (under?.closest('[data-shelf]')) return null;
      const cx = x - offsetX + width / 2;
      const cy = y - offsetY + height / 2;
      let best: HTMLElement | null = null;
      let bestScore = Infinity;
      // Only this activity's spots: another song may be open on the page.
      const slots =
        element
          .closest('[data-activity]')
          ?.querySelectorAll<HTMLElement>('[data-slot-index]') ?? [];
      for (const slot of slots) {
        const r = slot.getBoundingClientRect();
        const distance = Math.hypot(
          cx - (r.left + r.width / 2),
          cy - (r.top + r.height / 2),
        );
        const wantsThis = slot.dataset.slotSymbol === symbol?.id;
        const score = distance - (wantsThis ? 100000 : 0);
        if (score < bestScore) {
          bestScore = score;
          best = slot;
        }
      }
      return best;
    };

    const setOver = (el: HTMLElement | null) => {
      if (over === el) return;
      over?.removeAttribute('data-drag-over');
      over = el;
      over?.setAttribute('data-drag-over', 'true');
    };

    const down = (e: PointerEvent) => {
      if (e.button !== 0) return;
      pointerId = e.pointerId;
      startX = e.clientX;
      startY = e.clientY;
      const rect = element.getBoundingClientRect();
      offsetX = e.clientX - rect.left;
      offsetY = e.clientY - rect.top;
      width = rect.width;
      height = rect.height;
      element.setPointerCapture?.(e.pointerId);
    };

    const move = (e: PointerEvent) => {
      if (pointerId !== e.pointerId) return;
      if (!ghost) {
        if (Math.hypot(e.clientX - startX, e.clientY - startY) < 8) return;
        const rect = element.getBoundingClientRect();
        ghost = element.cloneNode(true) as HTMLElement;
        ghost.setAttribute('aria-hidden', 'true');
        Object.assign(ghost.style, {
          position: 'fixed',
          left: '0',
          top: '0',
          margin: '0',
          width: `${rect.width}px`,
          height: `${rect.height}px`,
          pointerEvents: 'none',
          zIndex: '10000',
          boxShadow: 'var(--shadow-xl)',
          transformOrigin: '50% 50%',
        });
        document.body.appendChild(ghost);
        element.setAttribute('data-dragging', 'true');
      }
      ghost.style.transform = `translate(${e.clientX - offsetX}px, ${
        e.clientY - offsetY
      }px) rotate(-4deg) scale(1.06)`;
      setOver(slotNear(e.clientX, e.clientY));
    };

    const finish = (e: PointerEvent, cancelled: boolean) => {
      if (pointerId !== e.pointerId) return;
      pointerId = null;
      if (!ghost) return;
      const flying = ghost;
      ghost = null;
      const target = cancelled ? null : slotNear(e.clientX, e.clientY);
      setOver(null);
      const fits = target?.dataset.slotSymbol === symbol?.id;
      if (target && fits) {
        // Fly the picture into its spot so the snap is visible.
        const r = target.getBoundingClientRect();
        const scale = Math.min(r.width / width, r.height / height);
        flying.style.transition = 'transform 200ms ease-out';
        flying.style.transform = `translate(${r.left + (r.width - width * scale) / 2}px, ${
          r.top + (r.height - height * scale) / 2
        }px) scale(${scale})`;
        flying.style.transformOrigin = '0 0';
        setTimeout(() => flying.remove(), 210);
      } else {
        flying.remove();
      }
      element.removeAttribute('data-dragging');
      // The browser still fires a click after a drag; swallow it so the
      // drag does not also count as a tap.
      const swallow = (ev: Event) => {
        ev.stopImmediatePropagation();
        ev.preventDefault();
      };
      element.addEventListener('click', swallow, { capture: true, once: true });
      setTimeout(
        () => element.removeEventListener('click', swallow, { capture: true }),
        0,
      );
      if (target) {
        const slotIndex = Number(target.dataset.slotIndex);
        if (fits) setTimeout(() => onDrop(symbol, slotIndex), 200);
        else onDrop(symbol, slotIndex);
      }
    };
    const up = (e: PointerEvent) => finish(e, false);
    const cancel = (e: PointerEvent) => finish(e, true);

    element.addEventListener('pointerdown', down);
    element.addEventListener('pointermove', move);
    element.addEventListener('pointerup', up);
    element.addEventListener('pointercancel', cancel);
    return () => {
      ghost?.remove();
      element.removeEventListener('pointerdown', down);
      element.removeEventListener('pointermove', move);
      element.removeEventListener('pointerup', up);
      element.removeEventListener('pointercancel', cancel);
    };
  },
);

// Swipe left/right to turn pages (finger or mouse). Small movements are
// left alone so taps on words still work.
const swipePages = modifier(
  (element: HTMLElement, [onNext, onPrev]: [() => void, () => void]) => {
    let startX: number | null = null;
    let startY = 0;
    const down = (e: PointerEvent) => {
      startX = e.clientX;
      startY = e.clientY;
    };
    const up = (e: PointerEvent) => {
      if (startX === null) return;
      const dx = e.clientX - startX;
      const dy = e.clientY - startY;
      startX = null;
      if (Math.abs(dx) < 70 || Math.abs(dx) < Math.abs(dy) * 1.5) return;
      if (dx < 0) onNext();
      else onPrev();
    };
    element.addEventListener('pointerdown', down);
    element.addEventListener('pointerup', up);
    return () => {
      element.removeEventListener('pointerdown', down);
      element.removeEventListener('pointerup', up);
    };
  },
);

// Stops the song and the voice whenever the activity can't be seen: the
// tab or app is hidden, the iPad locks, the page is left, or the card is
// covered / scrolled fully out of view.
const stopWhenHidden = modifier(
  (element: HTMLElement, [stop]: [() => void]) => {
    const onVisibility = () => {
      if (document.hidden) stop();
    };
    document.addEventListener('visibilitychange', onVisibility);
    window.addEventListener('pagehide', stop);
    window.addEventListener('blur', onVisibility);
    let observer: IntersectionObserver | undefined;
    if (typeof IntersectionObserver !== 'undefined') {
      observer = new IntersectionObserver((entries) => {
        for (const entry of entries) if (!entry.isIntersecting) stop();
      });
      observer.observe(element);
    }
    // Backup check once a second that doesn't depend on the browser drawing
    // (hidden views can pause the observer): off-screen, detached or
    // zero-size means not visible.
    const poll = setInterval(() => {
      if (document.hidden) return stop();
      if (!element.isConnected) return stop();
      const r = element.getBoundingClientRect();
      const offscreen =
        r.width === 0 ||
        r.height === 0 ||
        r.bottom <= 0 ||
        r.right <= 0 ||
        r.top >= window.innerHeight ||
        r.left >= window.innerWidth;
      if (offscreen) stop();
    }, 1000);
    return () => {
      clearInterval(poll);
      document.removeEventListener('visibilitychange', onVisibility);
      window.removeEventListener('pagehide', stop);
      window.removeEventListener('blur', onVisibility);
      observer?.disconnect();
      stop();
    };
  },
);

// Shrinks a Listen page's words and pictures (CSS zoom) just enough to fit
// the page, so a long verse never needs scrolling. Short pages stay at full
// size. Re-fits when the page is resized or its line changes.
const fitPage = modifier((element: HTMLElement, [_key]: [unknown]) => {
  const line = element.querySelector<HTMLElement>('[data-page-line]');
  if (!line) return;
  const fits = () => {
    const style = getComputedStyle(element);
    const room =
      element.clientHeight -
      parseFloat(style.paddingTop) -
      parseFloat(style.paddingBottom);
    return line.scrollHeight * (parseFloat(line.style.zoom) || 1) <= room + 1;
  };
  const fit = () => {
    line.style.zoom = '1';
    if (fits()) return;
    let lo = 0.35;
    let hi = 1;
    for (let i = 0; i < 8; i++) {
      const mid = (lo + hi) / 2;
      line.style.zoom = String(mid);
      if (fits()) lo = mid;
      else hi = mid;
    }
    line.style.zoom = String(lo);
  };
  // Zooming the line never changes the page's own size, so refitting from
  // the observer cannot loop.
  const observer = new ResizeObserver(fit);
  observer.observe(element);
  fit();
  return () => observer.disconnect();
});

// Press and hold (about 0.7s) to open — so a child can't open the grown-up
// panel by tapping. A keyboard or a screen reader sends a click with no
// pointer behind it (detail 0), and that opens the panel straight away.
const holdToOpen = modifier(
  (element: HTMLElement, [onOpen, onTap]: [() => void, () => void]) => {
    let timer: ReturnType<typeof setTimeout> | undefined;
    // Safari doesn't focus a pressed button; the panel hands focus back to
    // whatever had it.
    const open = () => {
      element.focus();
      onOpen();
    };
    const start = (e: PointerEvent) => {
      if (e.button !== 0) return;
      element.setAttribute('data-holding', 'true');
      timer = setTimeout(() => {
        timer = undefined;
        element.removeAttribute('data-holding');
        open();
      }, 700);
    };
    const end = () => {
      element.removeAttribute('data-holding');
      if (timer) {
        clearTimeout(timer);
        timer = undefined;
        onTap();
      }
    };
    const leave = () => {
      element.removeAttribute('data-holding');
      if (timer) {
        clearTimeout(timer);
        timer = undefined;
      }
    };
    const click = (e: MouseEvent) => {
      if (e.detail === 0) open();
    };
    element.addEventListener('pointerdown', start);
    element.addEventListener('pointerup', end);
    element.addEventListener('pointerleave', leave);
    element.addEventListener('pointercancel', leave);
    element.addEventListener('click', click);
    return () => {
      if (timer) clearTimeout(timer);
      element.removeEventListener('pointerdown', start);
      element.removeEventListener('pointerup', end);
      element.removeEventListener('pointerleave', leave);
      element.removeEventListener('pointercancel', leave);
      element.removeEventListener('click', click);
    };
  },
);

// Talk board order: Fitzgerald groups left to right, then A–Z inside each
// group, so a word's spot only depends on the word, not on when it was added.
const BOARD_ORDER = [
  'person',
  'action',
  'describe',
  'thing',
  'social',
  'question',
  'stop',
  'little',
];

function boardSort(symbols: AacSymbol[]) {
  const rank = (s: AacSymbol) => {
    const r = BOARD_ORDER.indexOf(s.wordClass ?? 'little');
    return r < 0 ? BOARD_ORDER.length : r;
  };
  return [...symbols].sort(
    (a, b) => rank(a) - rank(b) || (a.label ?? '').localeCompare(b.label ?? ''),
  );
}

const TURN_COPY: Record<string, string> = {
  aac: 'Your turn! Put the pictures back in the book.',
  regular: 'Your turn! Find the missing words.',
  advanced: 'Your turn! Fill in the blanks.',
};

// What every song's grown-up needs to know; a song's own tips are in its
// teacherNotes.
const GrownUpGuide: TemplateOnlyComponent = <template>
  <dl class='guide'>
    <dt>AAC</dt>
    <dd>For learners who use a communication device. Big pictures on every page,
      and in Play they drag the pictures back. Questions use picture choices.</dd>
    <dt>Regular</dt>
    <dd>For early readers. Small picture cues, word cards to drag into the
      blanks (one doesn't belong), and questions with a right answer.</dd>
    <dt>Advanced</dt>
    <dd>For fluent readers. Words only, two extra word cards per page, and
      questions about rhyme, meaning and reasons, plus open writing.</dd>
    <dt>Listen</dt>
    <dd>Sing along plays the tune and turns the pages. Swipe or use the arrows
      to turn them yourself.</dd>
    <dt>Play</dt>
    <dd>Can't drag yet? Tap a card, then tap its spot. Hint outlines, above,
      show what goes where.</dd>
    <dt>Ask and Talk</dt>
    <dd>A wrong choice never gets a red X: it fades so the learner can try
      again. On the Talk board, tap the symbols yourself as you talk, without
      expecting the learner to copy you.</dd>
    <dt>Choosing the pictures</dt>
    <dd>In Edit, put stars around a word (*turkey*) to give it a picture on its
      page. A line with no stars gets up to two, picked automatically.</dd>
  </dl>
  <style scoped>
    .guide {
      display: grid;
      gap: var(--boxel-sp-4xs);
    }
    dt {
      color: var(--foreground);
      font-weight: 700;
    }
    dd {
      margin: 0 0 var(--boxel-sp-2xs);
    }
  </style>
</template>;

class ActivityIsolated extends Component<typeof AacActivity> {
  @tracked step = 'listen';
  @tracked chosenLevel: string | undefined;
  @tracked page = 0;
  @tracked buildPage = 0;
  // 'none' until the first page turn, so a book opens without flipping.
  @tracked flipDirection: 'next' | 'prev' | 'none' = 'none';
  @tracked activeIndex = -1;
  @tracked heardOnce = false;
  @tracked showHints = false;
  @tracked placed: Record<number, boolean> = {};
  @tracked selected: AacSymbol | undefined;
  @tracked shakeIndex = -1;
  @tracked strip: AacSymbol[] = [];
  // Grown-up panel
  @tracked panelOpen = false;
  @tracked holdHint = false;
  @tracked pendingLevel: string | undefined;
  @tracked confirmReset = false;
  @tracked keyOnOwnPage = true;
  // The cut-and-glue picture page is on by default for AAC learners; the
  // grown-up's checkbox overrides it for every level.
  @tracked cutStripChoice: boolean | undefined;
  @tracked addPuzzles = true;
  // Questions
  @tracked qIndex = 0;
  @tracked questionsDone = false;
  // Talk
  @tracked talkTab = 'core';

  get lines() {
    return buildLines(this.args.model as AacActivity);
  }

  get pageCount() {
    return this.lines.length;
  }

  // ── Levels ───────────────────────────────────────────────────────────────
  // AAC: big pictures, drag pictures. Regular: small picture cues, drag word
  // cards. Advanced: words only, with extra word cards to choose between.
  get level() {
    return this.chosenLevel ?? this.args.model?.defaultLevel ?? 'aac';
  }

  get levelName() {
    return LEVELS.find((l) => l.value === this.level)?.label ?? 'AAC';
  }

  get showPictures() {
    return this.level !== 'advanced';
  }

  get wordMode() {
    return this.level !== 'aac';
  }

  get turnCopy() {
    return TURN_COPY[this.level] ?? TURN_COPY.aac;
  }

  get bankLabel() {
    if (this.level === 'advanced') {
      return 'Drag each word to its blank — or tap it, then tap the blank. Some words don’t belong here!';
    }
    if (this.level === 'regular') {
      return 'Drag the word to its blank — or tap it, then tap the blank.';
    }
    return 'Drag a picture up to its word — or tap it, then tap its spot.';
  }

  get hasProgress() {
    return Object.keys(this.placed).length > 0;
  }

  get donePages() {
    return this.lines.filter((_, i) => this.isLineDone(i)).length;
  }

  get doneLabel() {
    return `${this.donePages} of ${this.pageCount} pages done`;
  }

  // One-item lists keyed by page, so each page turn mounts a fresh page and
  // its flip animation plays.
  get listenPages() {
    const line = this.lines[this.page];
    return line ? [line] : [];
  }

  get buildPages() {
    const line = this.lines[this.buildPage];
    return line ? [line] : [];
  }

  get isFirstPage() {
    return this.page <= 0;
  }

  get isLastPage() {
    return this.page >= this.pageCount - 1;
  }

  get isFirstBuildPage() {
    return this.buildPage <= 0;
  }

  get isLastBuildPage() {
    return this.buildPage >= this.pageCount - 1;
  }

  get pageLabel() {
    return `Page ${this.page + 1} of ${this.pageCount}`;
  }

  get buildPageLabel() {
    return `Page ${this.buildPage + 1} of ${this.pageCount}`;
  }

  get keyWords() {
    return this.lines.flatMap((l) => l.keyWords);
  }

  // Only this page's pictures, so the learner chooses from one to three.
  get pageBank() {
    const line = this.lines[this.buildPage];
    const unique = new Set<AacSymbol>();
    for (const w of line?.keyWords ?? []) unique.add(w.symbol!);
    return mixedUp([...unique]).filter((s) =>
      line?.keyWords.some((w) => w.symbol === s && !this.placed[w.index]),
    );
  }

  // Word cards for this page, plus one (Regular) or two (Advanced) words
  // from other pages that do not belong here.
  get wordBank() {
    const line = this.lines[this.buildPage];
    if (!line) return [];
    const items = new Map<AacSymbol, string>();
    for (const w of line.keyWords) {
      if (!this.placed[w.index] && !items.has(w.symbol!)) {
        items.set(w.symbol!, cardText(w.text));
      }
    }
    if (!items.size) return [];
    const onPage = new Set(line.keyWords.map((w) => w.symbol));
    const others = mixedUp(
      [...new Set(this.keyWords.map((w) => w.symbol!))].filter(
        (s) => !onPage.has(s),
      ),
    );
    const extra = this.level === 'advanced' ? 2 : 1;
    for (let i = 0; i < Math.min(extra, others.length); i++) {
      const s = others[(this.buildPage * extra + i) % others.length];
      items.set(s, s.label ?? '');
    }
    return mixedUp([...items.keys()]).map((symbol) => ({
      symbol,
      text: items.get(symbol)!,
    }));
  }

  // Advanced blanks are all the same width so the length doesn't give the
  // answer away; Regular keeps word-length blanks as a hint.
  slotWidth = (word: Word) =>
    this.level === 'advanced' ? 7 : cardText(word.text).length;

  get buildPageIsEmpty() {
    return !this.lines[this.buildPage]?.keyWords.length;
  }

  // Numbers the blanks, so a screen reader can tell them apart without
  // giving the word away.
  slotLabel = (line: Line, word: Word) =>
    `Blank ${line.keyWords.indexOf(word) + 1} of ${line.keyWords.length}`;

  get buildPageDone() {
    return this.isLineDone(this.buildPage);
  }

  get allPlaced() {
    return (
      this.keyWords.length > 0 &&
      this.keyWords.every((w) => this.placed[w.index])
    );
  }

  get showYourTurn() {
    return !this.isPlaying && (this.heardOnce || this.isLastPage);
  }

  get vocabulary() {
    return (this.args.model?.vocabulary ?? []).filter(Boolean) as AacSymbol[];
  }

  // Questions written for this level, plus any not tagged with a level.
  get choiceBoards() {
    return (
      (this.args.model?.choiceBoards ?? []).filter(Boolean) as AacChoiceBoard[]
    ).filter((b) => !b.level || b.level === this.level);
  }

  get isReading() {
    return this.readAloud.isRunning;
  }

  get isPlaying() {
    return this.isReading || this.isSinging;
  }

  // A page with no pictures has nothing to place, so it counts as done.
  isLineDone = (lineIndex: number) =>
    (this.lines[lineIndex]?.keyWords ?? []).every((w) => this.placed[w.index]);

  dotLabel = (i: number) => `Go to page ${i + 1}`;

  dotState = (i: number, current: number, forBuild: boolean) => {
    const classes = ['dot'];
    if (i === current) classes.push('current');
    if (forBuild && this.isLineDone(i)) classes.push('done');
    return classes.join(' ');
  };

  // ── Steps ────────────────────────────────────────────────────────────────
  setStep = (value: string) => {
    this.stopReading();
    this.step = value;
  };

  goAsk = () => this.setStep('choose');
  goTalk = () => this.setStep('talk');

  // ── Grown-up panel ───────────────────────────────────────────────────────
  openPanel = () => {
    this.stopReading();
    this.holdHint = false;
    this.panelOpen = true;
  };

  closePanel = () => {
    this.panelOpen = false;
  };

  // The panel closes on Escape by itself; don't let the key close the card too.
  keepEscape = (e: Event) => {
    if ((e as KeyboardEvent).key === 'Escape') e.stopPropagation();
  };

  showHoldHint = () => {
    this.holdHint = true;
    setTimeout(() => (this.holdHint = false), 2200);
  };

  // Changing level resets Your turn, so ask first if there's progress.
  pickLevel = (value: string) => {
    if (value === this.level) return;
    if (this.hasProgress) {
      this.pendingLevel = value;
    } else {
      this.applyLevel(value);
    }
  };

  applyLevel = (value: string) => {
    this.stopReading();
    this.chosenLevel = value;
    this.pendingLevel = undefined;
    this.placed = {};
    this.selected = undefined;
    this.buildPage = 0;
    this.qIndex = 0;
    this.questionsDone = false;
  };

  confirmLevel = () => {
    if (this.pendingLevel) this.applyLevel(this.pendingLevel);
  };

  cancelLevel = () => {
    this.pendingLevel = undefined;
  };

  get pendingLevelName() {
    return LEVELS.find((l) => l.value === this.pendingLevel)?.label ?? '';
  }

  setHints = (on: boolean) => {
    this.showHints = on;
  };

  askReset = () => {
    this.confirmReset = true;
  };

  cancelReset = () => {
    this.confirmReset = false;
  };

  resetBuild = () => {
    this.placed = {};
    this.selected = undefined;
    this.turnBuildTo(0);
  };

  setKeyPage = (on: boolean) => {
    this.keyOnOwnPage = on;
  };

  get cutStrip() {
    return this.cutStripChoice ?? this.level === 'aac';
  }

  setCutStrip = (on: boolean) => {
    this.cutStripChoice = on;
  };

  setPuzzles = (on: boolean) => {
    this.addPuzzles = on;
  };

  // ── Flip book ────────────────────────────────────────────────────────────
  turnTo = (target: number) => {
    const next = Math.max(0, Math.min(this.pageCount - 1, target));
    if (next === this.page) return;
    this.flipDirection = next > this.page ? 'next' : 'prev';
    this.page = next;
  };

  nextPage = () => {
    this.stopReading();
    this.turnTo(this.page + 1);
  };

  prevPage = () => {
    this.stopReading();
    this.turnTo(this.page - 1);
  };

  goToPage = (i: number) => {
    this.stopReading();
    this.turnTo(i);
  };

  turnBuildTo = (target: number) => {
    const next = Math.max(0, Math.min(this.pageCount - 1, target));
    if (next === this.buildPage) return;
    this.flipDirection = next > this.buildPage ? 'next' : 'prev';
    this.buildPage = next;
    this.selected = undefined;
  };

  nextBuildPage = () => this.turnBuildTo(this.buildPage + 1);
  prevBuildPage = () => this.turnBuildTo(this.buildPage - 1);
  goToBuildPage = (i: number) => this.turnBuildTo(i);

  onBookKey = (e: Event) => {
    const key = (e as KeyboardEvent).key;
    if (key === 'ArrowRight') this.nextPage();
    if (key === 'ArrowLeft') this.prevPage();
  };

  // ── Listen ──────────────────────────────────────────────────────────────
  // Reads from this page to the end, turning pages as it goes; each line is
  // spoken in one breath with the current word lit up.
  readAloud = restartableTask(async () => {
    const first = this.page;
    try {
      for (let i = first; i < this.pageCount; i++) {
        this.turnTo(i);
        const line = this.lines[i];
        await timeout(i === first ? 250 : 450);
        await speakLine(
          line.words.map((w) => w.text),
          (j) => (this.activeIndex = line.words[j]?.index ?? -1),
        );
        this.activeIndex = -1;
        await timeout(500);
      }
      this.heardOnce = true;
    } finally {
      this.activeIndex = -1;
    }
  });

  startReading = () => {
    this.stopSinging();
    this.readAloud.perform();
  };

  // Sing along: the tune plays from page one, each word lights up on its
  // beat and the book turns its own pages, so everyone can sing together.
  @tracked isSinging = false;
  private singAlong: SingAlongHandle | undefined;

  // On the published site, a way back to the library at the site's home.
  get siteHome() {
    if (this.args.context?.mode !== 'host') return undefined;
    return this.args.model?.[realmURL]?.href;
  }

  // A spoken rhyme plays a beat instead of a tune.
  get isChant() {
    return Boolean(TUNES[this.args.model?.tune ?? '']?.chant);
  }

  startSinging = () => {
    this.readAloud.cancelAll();
    stopSpeaking();
    this.singAlong?.stop();
    const lines = this.lines;
    this.turnTo(0);
    const handle = playSingAlong(
      lines.map((l) => l.words.map((w) => w.text)),
      (i, j) => {
        this.turnTo(i);
        this.activeIndex = lines[i]?.words[j]?.index ?? -1;
      },
      { tune: this.args.model?.tune ?? undefined },
    );
    this.singAlong = handle;
    this.isSinging = true;
    handle.done.then((completed) => {
      if (this.singAlong !== handle) return;
      this.singAlong = undefined;
      this.isSinging = false;
      this.activeIndex = -1;
      if (completed) this.heardOnce = true;
    });
  };

  stopSinging = () => {
    this.singAlong?.stop();
  };

  stopReading = () => {
    this.readAloud.cancelAll();
    stopSpeaking();
    this.stopSinging();
  };

  // Out of sight, only a song or a reading in progress is stopped: another
  // card on the page may be the one speaking.
  stopIfPlaying = () => {
    if (this.isPlaying) this.stopReading();
  };

  willDestroy() {
    super.willDestroy();
    this.singAlong?.stop();
    stopSpeaking();
  }

  sayWord = (word: Word) => {
    this.stopReading();
    this.activeIndex = word.index;
    speak(word.text).then(() => {
      if (this.activeIndex === word.index) this.activeIndex = -1;
    });
  };

  sayLine = (line: Line) => {
    this.stopReading();
    speakLine(
      line.words.map((w) => w.text),
      (j) => (this.activeIndex = line.words[j]?.index ?? -1),
    ).then(() => (this.activeIndex = -1));
  };

  // ── Your turn (one page at a time, only that page's pictures) ────────────
  goBuild = () => {
    this.setStep('build');
    this.turnBuildTo(0);
  };

  isPlaced = (index: number) => Boolean(this.placed[index]);

  tryPlace = (symbol: AacSymbol, slotIndex: number) => {
    const word = this.keyWords.find((w) => w.index === slotIndex);
    if (!word || this.placed[slotIndex]) return;
    if (word.symbol === symbol) {
      this.placed = { ...this.placed, [slotIndex]: true };
      this.selected = undefined;
      if (this.allPlaced) {
        speak('You finished the book! Great job!');
      } else if (this.buildPageDone) {
        // Page finished: hear the whole line as the reward.
        const line = this.lines[this.buildPage];
        speakLine(
          line.words.map((w) => w.text),
          (j) => (this.activeIndex = line.words[j]?.index ?? -1),
        ).then(() => (this.activeIndex = -1));
      } else {
        speak(word.text);
      }
    } else {
      // Errorless: nothing is marked wrong, the slot just wiggles.
      this.shakeIndex = slotIndex;
      setTimeout(() => {
        if (this.shakeIndex === slotIndex) this.shakeIndex = -1;
      }, 500);
    }
  };

  // Tap-a-picture, then tap-a-slot: the same task for learners who cannot drag.
  selectFromBank = (symbol: AacSymbol) => {
    this.selected = this.selected === symbol ? undefined : symbol;
    speak(symbolSpeech(symbol));
  };

  tapSlot = (word: Word) => {
    if (this.selected) {
      this.tryPlace(this.selected, word.index);
    } else {
      speak(word.text);
    }
  };

  bankState = (symbol: AacSymbol) =>
    this.selected === symbol ? 'selected' : undefined;

  // After finishing a page: turn to the next page, or on the last page jump
  // back to the first page that still has empty spots.
  continueBuild = () => {
    if (!this.isLastBuildPage) {
      this.nextBuildPage();
      return;
    }
    const open = this.lines.findIndex((_, i) => !this.isLineDone(i));
    if (open >= 0) this.turnBuildTo(open);
  };

  get nextIsReady() {
    return this.buildPageDone && !this.allPlaced;
  }

  singAgain = () => {
    this.step = 'listen';
    this.turnTo(0);
    this.startSinging();
  };

  // ── Questions, one at a time ─────────────────────────────────────────────
  get questionCount() {
    return this.choiceBoards.length;
  }

  get currentQuestion() {
    const board = this.choiceBoards[this.qIndex];
    return board ? [board] : [];
  }

  get questionLabel() {
    return `Question ${this.qIndex + 1} of ${this.questionCount}`;
  }

  get questionPct() {
    const n = this.questionCount || 1;
    return `${Math.round(((this.qIndex + 1) / n) * 100)}%`;
  }

  get autoReadQuestions() {
    return this.level !== 'advanced';
  }

  get isFirstQuestion() {
    return this.qIndex <= 0;
  }

  get isLastQuestion() {
    return this.qIndex >= this.questionCount - 1;
  }

  nextQuestion = () => {
    stopSpeaking();
    if (this.isLastQuestion) {
      this.questionsDone = true;
      speak('All done! Great answering!');
    } else {
      this.qIndex = this.qIndex + 1;
    }
  };

  prevQuestion = () => {
    stopSpeaking();
    if (this.qIndex > 0) this.qIndex = this.qIndex - 1;
  };

  askAgain = () => {
    this.qIndex = 0;
    this.questionsDone = false;
  };

  // ── Worksheet PDF ────────────────────────────────────────────────────────
  @tracked pdfMessage = '';

  downloadPdf = dropTask(async () => {
    this.pdfMessage = '';
    const model = this.args.model as AacActivity;
    const questions = this.choiceBoards.map((b) => {
      const choices = boardChoices(b);
      const answer = choices.find((c) => c.isCorrect);
      return {
        question: b.question ?? '',
        frame: b.sentenceFrame || undefined,
        choices: choices
          .filter((c) => c.symbol)
          .map((c) => ({ label: choiceText(c), image: symbolImage(c.symbol) })),
        textChoices: choices.filter((c) => !c.symbol).map(choiceText),
        open: Boolean(b.openEnded),
        answer: answer && choiceText(answer),
      };
    });
    const withPictures = this.showPictures;
    const lines = this.lines.map((l) => ({
      text: l.text,
      words: l.words.map((w) => ({
        text: w.text,
        image: withPictures && w.key ? symbolImage(w.symbol) : undefined,
        breakBefore: w.breakBefore,
      })),
    }));
    const puzzles = this.addPuzzles
      ? {
          words: this.puzzleWords,
          difficulty: PUZZLE_DIFFICULTY[this.level] ?? 'easy',
          crossword: this.level !== 'aac',
        }
      : undefined;
    const usesPictures =
      withPictures ||
      questions.some((q) => q.choices.length) ||
      (puzzles && puzzles.difficulty !== 'hard');
    try {
      const { missingPictures } = await downloadWorksheet({
        title: model.cardTitle ?? 'Questions',
        subtitle: model.occasion ?? undefined,
        levelLabel: this.levelName,
        lines,
        questions,
        answerKeyOwnPage: this.keyOnOwnPage,
        cutStrip: this.cutStrip,
        puzzles,
        credit: usesPictures ? ARASAAC_CREDIT : undefined,
      });
      this.pdfMessage = missingPictures
        ? `Your PDF is downloading, but ${missingPictures} of its pictures could not be loaded and print as empty boxes. Check the internet connection and try again.`
        : 'Your PDF is downloading.';
    } catch (e) {
      this.pdfMessage =
        e instanceof Error ? e.message : 'Sorry, the PDF could not be made.';
    }
  });

  // One word per song picture, spelled as the song spells it ("MUFFINS"),
  // with its line blanked out as the crossword clue.
  get puzzleWords(): PuzzleWord[] {
    const seen = new Set<AacSymbol>();
    const words: PuzzleWord[] = [];
    this.lines.forEach((line, n) => {
      for (const w of line.keyWords) {
        if (!w.symbol || seen.has(w.symbol)) continue;
        seen.add(w.symbol);
        const word = w.text.replace(/[^A-Za-z]/g, '').toUpperCase();
        if (word.length < 3 || word.length > 12) continue;
        const blanked = line.words
          .map((x) =>
            x.symbol === w.symbol
              ? x.text.replace(/[A-Za-z']+/, '______')
              : x.text,
          )
          .join(' ');
        // A line that is only this word ("Thanksgiving, Thanksgiving")
        // would leave nothing but blanks, so point to the line instead.
        const clue = /[A-Za-z]/.test(blanked)
          ? blanked
          : `The word that fills line ${n + 1} of the song`;
        words.push({ word, image: symbolImage(w.symbol), clue });
      }
    });
    return words;
  }

  startDownload = () => {
    this.downloadPdf.perform().then(() => {
      // Long enough to read, then it leaves the top bar.
      setTimeout(() => {
        if (!this.downloadPdf.isRunning) this.pdfMessage = '';
      }, 12000);
    });
  };

  // ── Talk: core words and song words, each in fixed, grouped spots ────────
  get songSymbols() {
    const inSong = new Set<AacSymbol>();
    for (const l of this.lines) {
      for (const w of l.words) if (w.symbol) inSong.add(w.symbol);
    }
    return inSong;
  }

  get talkSymbols() {
    const inSong = this.songSymbols;
    const wantSong = this.talkTab === 'song';
    return boardSort(this.vocabulary.filter((s) => inSong.has(s) === wantSong));
  }

  get talkColumns() {
    return Math.max(4, Math.ceil(this.talkSymbols.length / 3));
  }

  setTalkTab = (value: string) => {
    this.talkTab = value;
  };

  get stripText() {
    return this.strip.map((s) => symbolSpeech(s)).join(' ');
  }

  addToStrip = (symbol: AacSymbol) => {
    this.strip = [...this.strip, symbol];
    speak(symbolSpeech(symbol));
  };

  speakStrip = () => {
    if (this.strip.length) speak(this.stripText);
  };

  deleteLast = () => {
    this.strip = this.strip.slice(0, -1);
  };

  clearStrip = () => {
    this.strip = [];
  };

  <template>
    <article
      class='activity level-{{this.level}} step-{{this.step}}'
      style={{cssVar talk-cols=this.talkColumns q-pct=this.questionPct}}
      {{stopWhenHidden this.stopIfPlaying}}
      data-activity
      data-test-activity
    >
      <header class='play-bar'>
        <div class='title-block'>
          {{#if this.siteHome}}
            <a class='site-home' href={{this.siteHome}}>
              <ArrowLeftIcon width='14' height='14' aria-hidden='true' />
              All songs
            </a>
          {{/if}}
          {{#if @model.occasion}}
            <span class='kicker'>{{@model.occasion}}</span>
          {{/if}}
          <h1 class='title'><@fields.cardTitle /></h1>
        </div>
        <SegmentedControl
          @options={{STEPS}}
          @value={{this.step}}
          @onValueChange={{this.setStep}}
          @label='Steps'
          class='steps'
          data-test-steps
        />
        <div class='bar-tools'>
          <SegmentedControl
            @options={{LEVELS}}
            @value={{this.level}}
            @onValueChange={{this.pickLevel}}
            @label='Level'
            class='level-switch'
            data-test-level
          />
          <div class='bar-pdf-wrap'>
            <Button
              @tone='neutral'
              @appearance='outlined'
              @disabled={{this.downloadPdf.isRunning}}
              class='bar-btn'
              aria-label='Download the {{this.levelName}} worksheet (PDF)'
              {{on 'click' this.startDownload}}
            >
              <DownloadIcon width='18' height='18' aria-hidden='true' />
              <span class='bar-pdf-label'>{{if
                  this.downloadPdf.isRunning
                  'Making…'
                  'PDF'
                }}</span>
            </Button>
            {{#if this.pdfMessage}}
              {{#unless this.panelOpen}}
                <span
                  class='bar-pdf-status'
                  role='status'
                >{{this.pdfMessage}}</span>
              {{/unless}}
            {{/if}}
          </div>
          <button
            type='button'
            class='grown-ups'
            aria-label='Grown-ups: press and hold to open'
            aria-haspopup='dialog'
            data-test-grown-ups
            title='Grown-ups: press and hold'
            {{holdToOpen this.openPanel this.showHoldHint}}
          >
            <LockIcon width='18' height='18' aria-hidden='true' />
          </button>
          {{#if this.holdHint}}
            <span class='hold-hint' role='status'>Grown-ups: press and hold</span>
          {{/if}}
        </div>
      </header>

      <div class='stage'>
        {{#if (eq this.step 'listen')}}
          <section class='step-body listen'>
            <div class='controls'>
              {{#if this.isPlaying}}
                <Button
                  @tone='danger'
                  @appearance='accent'
                  @shape='pill'
                  class='big-btn'
                  {{on 'click' this.stopReading}}
                >
                  <SquareIcon width='24' height='24' aria-hidden='true' />
                  Stop
                </Button>
              {{else}}
                <Button
                  @tone='success'
                  @appearance='accent'
                  @shape='pill'
                  class='big-btn'
                  {{on 'click' this.startSinging}}
                >
                  <MusicIcon width='26' height='26' aria-hidden='true' />
                  {{if this.isChant 'Chant along' 'Sing along'}}
                </Button>
                <Button
                  @tone='neutral'
                  @appearance='outlined'
                  @shape='pill'
                  class='mid-btn'
                  {{on 'click' this.startReading}}
                >
                  <PlayIcon width='20' height='20' aria-hidden='true' />
                  Read to me
                </Button>
              {{/if}}
              <span class='page-count'>{{this.pageLabel}}</span>
            </div>

            {{#if this.pageCount}}
              {{! template-lint-disable no-invalid-interactive }}
              <div
                class='book {{if this.isPlaying "playing"}}'
                tabindex='0'
                role='group'
                aria-roledescription='flip book'
                aria-label={{this.pageLabel}}
                {{on 'keydown' this.onBookKey}}
                {{swipePages this.nextPage this.prevPage}}
              >
                {{#each this.listenPages key='key' as |line|}}
                  <div
                    class='page fit flip-{{this.flipDirection}}'
                    {{fitPage (concat line.key this.level)}}
                  >
                    <div class='page-line' data-page-line>
                      {{#each line.words as |word|}}
                        {{#if word.breakBefore}}
                          <span class='row-break' aria-hidden='true'></span>
                        {{/if}}
                        <button
                          type='button'
                          class='word-col
                            {{if word.key "has-pic"}}
                            {{if (eq this.activeIndex word.index) "active"}}'
                          style={{cssVar
                            tile-color=(wordClassColor word.symbol.wordClass)
                          }}
                          {{on 'click' (fn this.sayWord word)}}
                        >
                          <span class='bounce' aria-hidden='true'></span>
                          <span class='pic-cell'>
                            {{#if (and word.key this.showPictures)}}
                              <span class='page-pic'>
                                <img
                                  src={{symbolImage word.symbol}}
                                  alt=''
                                  draggable='false'
                                />
                              </span>
                            {{/if}}
                          </span>
                          <span class='word-text'>{{word.text}}</span>
                          <span class='key-bar' aria-hidden='true'></span>
                        </button>
                      {{/each}}
                    </div>
                    <button
                      type='button'
                      class='line-speaker'
                      aria-label='Read this page'
                      {{on 'click' (fn this.sayLine line)}}
                    >
                      <Volume2Icon width='24' height='24' aria-hidden='true' />
                    </button>
                  </div>
                {{/each}}
                {{#unless this.isFirstPage}}
                  <button
                    type='button'
                    class='edge prev'
                    aria-label='Previous page'
                    {{on 'click' this.prevPage}}
                  >
                    <ChevronLeftIcon
                      width='34'
                      height='34'
                      aria-hidden='true'
                    />
                  </button>
                {{/unless}}
                {{#unless this.isLastPage}}
                  <button
                    type='button'
                    class='edge next'
                    aria-label='Next page'
                    {{on 'click' this.nextPage}}
                  >
                    <ChevronRightIcon
                      width='34'
                      height='34'
                      aria-hidden='true'
                    />
                  </button>
                {{/unless}}
              </div>

              <nav class='dots' aria-label='Pages'>
                {{#each this.lines as |_line i|}}
                  <button
                    type='button'
                    class={{this.dotState i this.page false}}
                    aria-label={{this.dotLabel i}}
                    aria-current={{if (eq i this.page) 'page'}}
                    {{on 'click' (fn this.goToPage i)}}
                  ></button>
                {{/each}}
              </nav>
            {{else}}
              <p class='empty'>Add the lines of the song or story to start.</p>
            {{/if}}

            {{#if this.showYourTurn}}
              <div class='banner' role='status'>
                <SparklesIcon width='28' height='28' aria-hidden='true' />
                <p>{{this.turnCopy}}</p>
                <Button
                  @tone='success'
                  @appearance='accent'
                  @shape='pill'
                  class='mid-btn'
                  {{on 'click' this.goBuild}}
                >
                  Let's go
                  <ArrowRightIcon width='20' height='20' aria-hidden='true' />
                </Button>
              </div>
            {{/if}}
          </section>
        {{/if}}

        {{#if (eq this.step 'build')}}
          {{#if this.allPlaced}}
            <section class='step-body celebrate'>
              <span class='confetti c1' aria-hidden='true'></span>
              <span class='confetti c2' aria-hidden='true'></span>
              <span class='confetti c3' aria-hidden='true'></span>
              <span class='confetti c4' aria-hidden='true'></span>
              <span class='confetti c5' aria-hidden='true'></span>
              <span class='confetti c6' aria-hidden='true'></span>
              <div class='finish-card' role='status'>
                <div class='finish-badge'>
                  <PartyPopperIcon width='64' height='64' aria-hidden='true' />
                </div>
                <h2>You finished the book!</h2>
                <p class='finish-sub'>{{this.pageCount}}
                  of
                  {{this.pageCount}}
                  pages — every one is done.</p>
                <div class='stars' aria-hidden='true'>
                  {{#each this.lines as |_line|}}
                    <span class='star'><StarIcon
                        width='20'
                        height='20'
                        fill='currentColor'
                      /></span>
                  {{/each}}
                </div>
                <Button
                  @tone='primary'
                  @appearance='accent'
                  @shape='pill'
                  class='big-btn'
                  {{on 'click' this.goAsk}}
                >
                  <CircleHelpIcon width='28' height='28' aria-hidden='true' />
                  Go to questions
                </Button>
                <div class='finish-more'>
                  <Button
                    @tone='neutral'
                    @appearance='outlined'
                    @shape='pill'
                    class='mid-btn'
                    @disabled={{this.downloadPdf.isRunning}}
                    {{on 'click' this.startDownload}}
                  >
                    <DownloadIcon width='20' height='20' aria-hidden='true' />
                    {{if
                      this.downloadPdf.isRunning
                      'Making PDF…'
                      'Download worksheet (PDF)'
                    }}
                  </Button>
                  <Button
                    @tone='neutral'
                    @appearance='outlined'
                    @shape='pill'
                    class='mid-btn'
                    {{on 'click' this.singAgain}}
                  >
                    <MusicIcon width='20' height='20' aria-hidden='true' />
                    Sing it again
                  </Button>
                </div>
                {{#if this.pdfMessage}}
                  <p class='pdf-message' role='status'>{{this.pdfMessage}}</p>
                {{/if}}
              </div>
            </section>
          {{else if (eq this.keyWords.length 0)}}
            <section class='step-body'>
              <p class='empty'>No pictures to place yet. Add picture words to
                this song to play.</p>
            </section>
          {{else}}
            <section class='step-body build'>
              <div class='status-row'>
                <span class='page-count'>{{this.buildPageLabel}}</span>
                <span class='mini-dots' aria-label={{this.doneLabel}}>
                  {{#each this.lines as |_line i|}}
                    <button
                      type='button'
                      class={{this.dotState i this.buildPage true}}
                      aria-label={{this.dotLabel i}}
                      {{on 'click' (fn this.goToBuildPage i)}}
                    >
                      {{#if (this.isLineDone i)}}
                        <CheckIcon width='12' height='12' aria-hidden='true' />
                      {{/if}}
                    </button>
                  {{/each}}
                </span>
                {{#if this.nextIsReady}}
                  <span class='great' role='status'>{{if
                      this.buildPageIsEmpty
                      'Nothing to place here. Turn the page'
                      'Great job! Turn the page'
                    }}
                    <ArrowRightIcon
                      width='18'
                      height='18'
                      aria-hidden='true'
                    /></span>
                {{else}}
                  <span class='done-count'>{{this.doneLabel}}</span>
                {{/if}}
              </div>

              <div class='book compact'>
                {{#each this.buildPages key='key' as |line|}}
                  <div class='page flip-{{this.flipDirection}}'>
                    <div class='page-line' data-page-line>
                      {{#each line.words as |word|}}
                        {{#if word.breakBefore}}
                          <span class='row-break' aria-hidden='true'></span>
                        {{/if}}
                        <div
                          class='word-col
                            {{if word.key "has-pic"}}
                            {{if (eq this.activeIndex word.index) "active"}}'
                          style={{cssVar
                            tile-color=(wordClassColor word.symbol.wordClass)
                          }}
                        >
                          <span class='pic-cell'>
                            {{#if word.key}}
                              {{#if this.wordMode}}
                                {{#if this.showPictures}}
                                  <span class='page-pic'>
                                    <img
                                      src={{symbolImage word.symbol}}
                                      alt=''
                                      draggable='false'
                                    />
                                  </span>
                                {{/if}}
                              {{else if (this.isPlaced word.index)}}
                                <span class='page-pic just-placed'>
                                  <img
                                    src={{symbolImage word.symbol}}
                                    alt=''
                                    draggable='false'
                                  />
                                  <span class='placed-check' aria-hidden='true'>
                                    <CheckIcon width='16' height='16' />
                                  </span>
                                </span>
                              {{else}}
                                <button
                                  type='button'
                                  class='slot
                                    {{if this.selected "ready"}}
                                    {{if
                                      (eq this.shakeIndex word.index)
                                      "shake"
                                    }}'
                                  data-slot-index={{word.index}}
                                  data-slot-symbol={{word.symbol.id}}
                                  aria-label='Empty picture spot for {{word.text}}'
                                  {{on 'click' (fn this.tapSlot word)}}
                                >
                                  {{#if this.showHints}}
                                    <img
                                      class='ghost-hint'
                                      src={{symbolImage word.symbol}}
                                      alt=''
                                      draggable='false'
                                    />
                                  {{/if}}
                                </button>
                              {{/if}}
                            {{/if}}
                          </span>
                          {{#if (and word.key this.wordMode)}}
                            {{#if (this.isPlaced word.index)}}
                              <span
                                class='word-text placed-word just-placed'
                              >{{word.text}}</span>
                            {{else}}
                              <button
                                type='button'
                                class='word-text word-slot
                                  {{if this.selected "ready"}}
                                  {{if
                                    (eq this.shakeIndex word.index)
                                    "shake"
                                  }}'
                                style={{cssVar slot-ch=(this.slotWidth word)}}
                                data-slot-index={{word.index}}
                                data-slot-symbol={{word.symbol.id}}
                                aria-label={{this.slotLabel line word}}
                                data-test-word-slot={{word.index}}
                                {{on 'click' (fn this.tapSlot word)}}
                              >
                                {{#if this.showHints}}
                                  <span class='ghost-word'>{{word.text}}</span>
                                {{/if}}
                              </button>
                            {{/if}}
                          {{else}}
                            <span class='word-text'>{{word.text}}</span>
                          {{/if}}
                          <span class='key-bar' aria-hidden='true'></span>
                        </div>
                      {{/each}}
                    </div>
                  </div>
                {{/each}}
                {{#unless this.isFirstBuildPage}}
                  <button
                    type='button'
                    class='edge prev'
                    aria-label='Previous page'
                    {{on 'click' this.prevBuildPage}}
                  >
                    <ChevronLeftIcon
                      width='32'
                      height='32'
                      aria-hidden='true'
                    />
                  </button>
                {{/unless}}
                {{#if this.nextIsReady}}
                  <button
                    type='button'
                    class='edge next ready-next'
                    aria-label='Next page'
                    {{on 'click' this.continueBuild}}
                  >
                    <ChevronRightIcon
                      width='34'
                      height='34'
                      aria-hidden='true'
                    />
                  </button>
                {{else}}
                  {{#unless this.isLastBuildPage}}
                    <button
                      type='button'
                      class='edge next quiet'
                      aria-label='Skip to next page'
                      {{on 'click' this.nextBuildPage}}
                    >
                      <ChevronRightIcon
                        width='30'
                        height='30'
                        aria-hidden='true'
                      />
                    </button>
                  {{/unless}}
                {{/if}}
              </div>

              <div
                class='shelf'
                role='group'
                aria-label='Cards to place'
                data-shelf
              >
                <p class='shelf-label'>{{this.bankLabel}}</p>
                <div class='shelf-tiles'>
                  {{#if this.buildPageDone}}
                    <p class='shelf-done'>
                      <CheckIcon width='24' height='24' aria-hidden='true' />
                      {{if
                        this.buildPageIsEmpty
                        'Nothing to place on this page.'
                        'This page is done!'
                      }}
                    </p>
                  {{else if this.wordMode}}
                    {{#each this.wordBank as |item|}}
                      <button
                        type='button'
                        class='word-card
                          {{if (eq this.selected item.symbol) "selected"}}'
                        aria-pressed={{if
                          (eq this.selected item.symbol)
                          'true'
                        }}
                        {{on 'click' (fn this.selectFromBank item.symbol)}}
                        {{dragToSlot item.symbol this.tryPlace}}
                      >{{item.text}}</button>
                    {{/each}}
                  {{else}}
                    {{#each this.pageBank as |symbol|}}
                      <SymbolTile
                        @symbol={{symbol}}
                        @size='m'
                        @state={{this.bankState symbol}}
                        @onActivate={{this.selectFromBank}}
                        {{dragToSlot symbol this.tryPlace}}
                      />
                    {{/each}}
                  {{/if}}
                </div>
              </div>
            </section>
          {{/if}}
        {{/if}}

        {{#if (eq this.step 'choose')}}
          <section class='step-body ask'>
            {{#if this.questionsDone}}
              <div class='finish-card small' role='status'>
                <div class='finish-badge'>
                  <PartyPopperIcon width='52' height='52' aria-hidden='true' />
                </div>
                <h2>All done!</h2>
                <p class='finish-sub'>You answered every question.</p>
                <div class='finish-more'>
                  <Button
                    @tone='primary'
                    @appearance='accent'
                    @shape='pill'
                    class='big-btn'
                    {{on 'click' this.goTalk}}
                  >
                    <MessageCircleIcon
                      width='26'
                      height='26'
                      aria-hidden='true'
                    />
                    Talk about it
                  </Button>
                </div>
                <div class='finish-more'>
                  <Button
                    @tone='neutral'
                    @appearance='outlined'
                    @shape='pill'
                    class='mid-btn'
                    @disabled={{this.downloadPdf.isRunning}}
                    {{on 'click' this.startDownload}}
                  >
                    <DownloadIcon width='20' height='20' aria-hidden='true' />
                    {{if
                      this.downloadPdf.isRunning
                      'Making PDF…'
                      'Download worksheet (PDF)'
                    }}
                  </Button>
                  <Button
                    @tone='neutral'
                    @appearance='outlined'
                    @shape='pill'
                    class='mid-btn'
                    {{on 'click' this.askAgain}}
                  >
                    <RotateCcwIcon width='20' height='20' aria-hidden='true' />
                    Ask again
                  </Button>
                </div>
                {{#if this.pdfMessage}}
                  <p class='pdf-message' role='status'>{{this.pdfMessage}}</p>
                {{/if}}
              </div>
            {{else if this.questionCount}}
              <div class='q-progress'>
                <span class='page-count'>{{this.questionLabel}}</span>
                <span
                  class='q-bar'
                  role='progressbar'
                  aria-valuemin='1'
                  aria-valuemax={{this.questionCount}}
                  aria-valuenow={{add this.qIndex 1}}
                  aria-label='Questions'
                ><span class='q-fill'></span></span>
              </div>
              {{#each this.currentQuestion key='id' as |board|}}
                <div class='q-card'>
                  <ChoiceBoardPlayer
                    @board={{board}}
                    @autoRead={{this.autoReadQuestions}}
                    @hideLevel={{true}}
                  />
                </div>
              {{/each}}
              <div class='q-nav'>
                {{#unless this.isFirstQuestion}}
                  <Button
                    @tone='neutral'
                    @appearance='outlined'
                    @shape='pill'
                    class='mid-btn'
                    {{on 'click' this.prevQuestion}}
                  >
                    <ArrowLeftIcon width='20' height='20' aria-hidden='true' />
                    Back
                  </Button>
                {{/unless}}
                <Button
                  @tone='primary'
                  @appearance='accent'
                  @shape='pill'
                  class='big-btn next-q'
                  {{on 'click' this.nextQuestion}}
                >
                  {{if this.isLastQuestion 'Finish' 'Next question'}}
                  <ArrowRightIcon width='24' height='24' aria-hidden='true' />
                </Button>
              </div>
            {{else}}
              <p class='empty'>No questions for the
                {{this.levelName}}
                level yet.</p>
            {{/if}}
          </section>
        {{/if}}

        {{#if (eq this.step 'talk')}}
          <section class='step-body talk'>
            <div class='message-bar'>
              <button
                type='button'
                class='message'
                aria-label={{if
                  this.strip.length
                  this.stripText
                  'My message is empty'
                }}
                {{on 'click' this.speakStrip}}
              >
                {{#each this.strip as |symbol|}}
                  <span
                    class='msg-tile'
                    style={{cssVar
                      tile-color=(wordClassColor symbol.wordClass)
                    }}
                  >
                    <img src={{symbolImage symbol}} alt='' />
                    <span>{{symbol.label}}</span>
                  </span>
                {{else}}
                  <span class='msg-empty'>Tap pictures to make a message</span>
                {{/each}}
              </button>
              <button
                type='button'
                class='speak-btn'
                {{on 'click' this.speakStrip}}
              >
                <Volume2Icon width='32' height='32' aria-hidden='true' />
                Speak
              </button>
              <button
                type='button'
                class='tool-btn'
                {{on 'click' this.deleteLast}}
              >
                <DeleteIcon width='26' height='26' aria-hidden='true' />
                Delete
              </button>
              <button
                type='button'
                class='tool-btn'
                {{on 'click' this.clearStrip}}
              >
                <XIcon width='26' height='26' aria-hidden='true' />
                Clear
              </button>
            </div>
            <SegmentedControl
              @options={{TALK_TABS}}
              @value={{this.talkTab}}
              @onValueChange={{this.setTalkTab}}
              @label='Word sets'
              class='talk-tabs'
            />
            <div class='talk-grid'>
              {{#each this.talkSymbols as |symbol|}}
                <SymbolTile
                  @symbol={{symbol}}
                  @fill={{true}}
                  @onActivate={{this.addToStrip}}
                />
              {{else}}
                <p class='empty'>No words here yet.</p>
              {{/each}}
            </div>
          </section>
        {{/if}}
      </div>

      <footer class='credit-line'>
        <PictureCredit @symbols={{this.vocabulary}} />
      </footer>

      <SegmentedControl
        @options={{STEPS}}
        @value={{this.step}}
        @onValueChange={{this.setStep}}
        @label='Steps'
        class='steps steps-bottom'
        data-test-steps
      />

      {{! Always in the page, closed or not, so the browser can hand focus back
          to the button that opened it. }}
      <Drawer
        @open={{this.panelOpen}}
        @onClose={{this.closePanel}}
        @label='Grown-ups'
        class='panel'
        {{on 'keydown' this.keepEscape}}
        data-test-panel
      >
        <:title>
          <div class='sheet-head'>
            <LockIcon width='22' height='22' aria-hidden='true' />
            <h2>Grown-ups</h2>
            <IconButton
              @label='Close'
              @icon={{XIcon}}
              @shape='pill'
              class='bar-btn'
              {{on 'click' this.closePanel}}
              data-test-panel-close
            />
          </div>
        </:title>
        <:default>
          <div class='sheet'>
            <section class='sheet-section'>
              <h3>Level</h3>
              <SegmentedControl
                @options={{LEVELS}}
                @value={{this.level}}
                @onValueChange={{this.pickLevel}}
                @label='Level'
                class='level-switch'
              />
            </section>

            <section class='sheet-section'>
              <h3>Play</h3>
              <Checkbox
                @checked={{this.showHints}}
                @onCheckedChange={{this.setHints}}
                class='check'
              ><span class='check-label'>Show hint outlines in empty spots</span></Checkbox>
              <Button
                @tone='neutral'
                @appearance='outlined'
                @shape='pill'
                class='mid-btn'
                {{on 'click' this.askReset}}
                data-test-start-over
              >
                <RotateCcwIcon width='18' height='18' aria-hidden='true' />
                Start over…
              </Button>
            </section>

            <section class='sheet-section'>
              <h3>Worksheet</h3>
              <Button
                @tone='neutral'
                @appearance='outlined'
                @shape='pill'
                @disabled={{this.downloadPdf.isRunning}}
                class='mid-btn'
                {{on 'click' this.startDownload}}
              >
                <DownloadIcon width='18' height='18' aria-hidden='true' />
                {{if
                  this.downloadPdf.isRunning
                  'Making PDF…'
                  (concat 'Download ' this.levelName ' questions (PDF)')
                }}
              </Button>
              <Checkbox
                @checked={{this.keyOnOwnPage}}
                @onCheckedChange={{this.setKeyPage}}
                class='check'
              ><span class='check-label'>Answer key on its own last page</span></Checkbox>
              <Checkbox
                @checked={{this.cutStrip}}
                @onCheckedChange={{this.setCutStrip}}
                class='check'
              ><span class='check-label'>Add a cut-and-glue picture page</span></Checkbox>
              <Checkbox
                @checked={{this.addPuzzles}}
                @onCheckedChange={{this.setPuzzles}}
                class='check'
              ><span class='check-label'>{{if
                    (eq this.level 'aac')
                    'Add a find-the-words puzzle'
                    'Add word puzzles (find the words + crossword)'
                  }}</span></Checkbox>
              {{#if this.pdfMessage}}
                <p class='pdf-message' role='status'>{{this.pdfMessage}}</p>
              {{/if}}
            </section>

            {{#if @model.teacherNotes}}
              <details class='sheet-section notes'>
                <summary>Tips for this song</summary>
                <@fields.teacherNotes />
              </details>
            {{/if}}
            <details class='sheet-section notes'>
              <summary>How Little Voices works</summary>
              <GrownUpGuide />
            </details>
          </div>
        </:default>
      </Drawer>

      <AlertDialog
        @open={{if this.pendingLevel true false}}
        @title='Switch to {{this.pendingLevelName}}?'
        @description='{{this.doneLabel}}. Switching starts Play over.'
        @cancelLabel='Keep {{this.levelName}}'
        @confirmLabel='Switch level'
        @onConfirm={{this.confirmLevel}}
        @onCancel={{this.cancelLevel}}
        data-test-confirm-level
      />
      <AlertDialog
        @open={{this.confirmReset}}
        @title='Start the whole book over?'
        @description='{{this.doneLabel}}. This clears every placed card.'
        @cancelLabel='Keep going'
        @confirmLabel='Start over'
        @onConfirm={{this.resetBuild}}
        @onCancel={{this.cancelReset}}
        @onOpenChange={{this.cancelReset}}
        data-test-confirm-reset
      />
    </article>

    <style scoped>
      .activity {
        --pic-h: clamp(5.5rem, 13cqi, 9rem);
        container-type: inline-size;
        position: relative;
        min-height: 100%;
        display: flex;
        flex-direction: column;
        background-color: var(--background);
        color: var(--foreground);
      }
      button {
        font: inherit;
      }
      button:focus-visible,
      summary:focus-visible,
      .book:focus-visible {
        outline: 3px solid var(--ring);
        outline-offset: 3px;
      }

      /* ── Play bar ── */
      .play-bar {
        position: sticky;
        top: 0;
        z-index: 5;
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 0.5rem 1rem;
        min-height: 4rem;
        box-sizing: border-box;
        padding: 0.5rem 1.125rem;
        background-color: var(--card);
        border-bottom: 2px solid var(--border);
      }
      .grown-ups {
        position: relative;
        flex: none;
        display: grid;
        place-items: center;
        width: 2.5rem;
        height: 2.5rem;
        padding: 0;
        border-radius: 0.625rem;
        border: 1.5px solid var(--border);
        background-color: var(--card);
        color: var(--muted-foreground);
        cursor: pointer;
        overflow: hidden;
        touch-action: none;
        user-select: none;
        -webkit-user-select: none;
      }
      .grown-ups::after {
        content: '';
        position: absolute;
        left: 0;
        bottom: 0;
        height: 0.25rem;
        width: 0;
        background-color: var(--primary);
      }
      .grown-ups[data-holding]::after {
        width: 100%;
        transition: width 700ms linear;
      }
      .hold-hint {
        position: absolute;
        right: 0;
        top: 3rem;
        width: max-content;
        z-index: 9;
        padding: 0.5rem 0.75rem;
        border-radius: 0.625rem;
        background-color: var(--tooltip);
        color: var(--tooltip-foreground);
        font-size: 0.9375rem;
        font-weight: 700;
      }
      .title-block {
        flex: 1 1 12rem;
        min-width: 0;
        display: flex;
        flex-direction: column;
      }
      .site-home {
        display: inline-flex;
        align-items: center;
        gap: 0.25rem;
        width: max-content;
        margin-bottom: 0.125rem;
        color: var(--muted-foreground);
        font-size: 0.8125rem;
        font-weight: 700;
        text-decoration: none;
      }
      .site-home:hover {
        color: var(--primary-ink);
        text-decoration: underline;
      }
      .kicker {
        font-size: 0.75rem;
        font-weight: 700;
        letter-spacing: 0.06em;
        text-transform: uppercase;
        color: var(--primary-ink);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .title {
        font-weight: 700;
        font-size: 1.375rem;
        line-height: 1.15;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .bar-tools {
        position: relative;
        flex: none;
        display: flex;
        align-items: center;
        gap: 0.5rem;
      }
      .bar-pdf-wrap {
        position: relative;
        flex: none;
      }
      .bar-pdf-status {
        position: absolute;
        right: 0;
        top: 3rem;
        z-index: 9;
        width: max-content;
        max-width: 18rem;
        padding: 0.5rem 0.75rem;
        border-radius: 0.625rem;
        background-color: var(--tooltip);
        color: var(--tooltip-foreground);
        font-size: 0.875rem;
        font-weight: 700;
      }

      .stage {
        flex: 1 1 auto;
        display: flex;
        flex-direction: column;
      }
      .step-body {
        flex: 1 1 auto;
        box-sizing: border-box;
        padding: 1rem 1.5rem 1.25rem;
        display: flex;
        flex-direction: column;
        gap: 0.875rem;
      }

      /* ── Shared controls, sized for small hands ── */
      .steps {
        --pretui-seg-h: 3rem;
        --pretui-seg-px: 1rem;
        --boxel-ui-label-font-size: var(--boxel-font-size);
        flex: none;
      }
      .steps-bottom {
        display: none;
      }
      .level-switch,
      .talk-tabs {
        --pretui-seg-h: 2.75rem;
        --boxel-ui-label-font-size: var(--boxel-font-size);
        width: fit-content;
      }
      .bar-btn {
        font-size: var(--boxel-font-size);
        --pretui-button-h: 2.75rem;
      }
      .big-btn {
        font-size: 1.5rem;
        font-weight: 700;
        --pretui-button-h: 4rem;
        --pretui-button-px: 1.75rem;
      }
      .mid-btn {
        font-size: 1.0625rem;
        font-weight: 700;
        --pretui-button-h: 3.125rem;
        --pretui-button-px: 1.25rem;
      }
      .credit-line {
        padding: 0 1.5rem 1rem;
      }
      .page-count {
        font-size: 1.0625rem;
        font-weight: 700;
        color: var(--muted-foreground);
        white-space: nowrap;
      }
      .empty {
        font-size: 1.125rem;
        color: var(--muted-foreground);
      }

      /* ── Listen ── */
      .controls {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 0.75rem 0.875rem;
      }
      .controls .page-count {
        margin-left: auto;
      }
      .book {
        position: relative;
        display: flex;
        outline: none;
        touch-action: pan-y;
        perspective: 100rem;
      }
      .page {
        position: relative;
        flex: 1 1 auto;
        min-height: clamp(19rem, 40cqi, 26rem);
        box-sizing: border-box;
        padding: 1.625rem 6rem 1.375rem;
        border-radius: 0.5rem 1.625rem 1.625rem 0.5rem;
        background:
          linear-gradient(90deg, var(--muted), transparent 2.5rem), var(--card);
        box-shadow:
          inset 6px 0 0 var(--border),
          6px 6px 0 -1px var(--muted),
          12px 12px 0 -2px var(--border),
          var(--shadow-xl);
        display: flex;
        align-items: center;
        justify-content: center;
        transform-origin: left center;
        backface-visibility: hidden;
      }
      /* Listen pages are all one height, and fitPage
         shrinks a long verse to fit instead of letting the page grow. */
      .page.fit {
        --page-h: clamp(19rem, 40cqi, 26rem);
        height: var(--page-h);
        min-height: 0;
        overflow: hidden;
      }
      .level-advanced .page.fit {
        --page-h: clamp(14rem, 28cqi, 19rem);
      }
      .page.flip-next {
        animation: flip-next 420ms cubic-bezier(0.2, 0.7, 0.3, 1);
      }
      .page.flip-prev {
        animation: flip-prev 420ms cubic-bezier(0.2, 0.7, 0.3, 1);
        transform-origin: right center;
      }
      .page-line {
        display: flex;
        flex-wrap: wrap;
        align-items: flex-end;
        justify-content: center;
        gap: 0.75rem clamp(0.5rem, 1.4cqi, 1rem);
      }
      .row-break {
        flex-basis: 100%;
        height: 0;
      }
      .line-speaker {
        position: absolute;
        left: 1.375rem;
        bottom: 1rem;
        width: 3rem;
        height: 3rem;
        border-radius: 50%;
        border: 2px solid var(--border);
        background-color: var(--card);
        color: var(--muted-foreground);
        display: grid;
        place-items: center;
        cursor: pointer;
      }
      .word-col {
        display: grid;
        grid-template-rows: 1.375rem var(--pic-h) auto 0.375rem;
        justify-items: center;
        align-items: end;
        gap: 0.375rem;
        min-width: 2.5rem;
        padding: 0 0.125rem;
        border: none;
        border-radius: 0.75rem;
        background-color: transparent;
        color: inherit;
        cursor: pointer;
        transition: opacity 160ms ease;
      }
      div.word-col {
        cursor: default;
      }
      .book.playing .word-col:not(.active) {
        opacity: 0.55;
      }
      .bounce {
        width: 1.125rem;
        height: 1.125rem;
        border-radius: 50%;
        background-color: var(--primary);
        visibility: hidden;
      }
      .word-col.active .bounce {
        visibility: visible;
        animation: bob 0.8s ease-in-out infinite;
      }
      .pic-cell {
        display: grid;
        place-items: end center;
        height: var(--pic-h);
        min-height: 0;
      }
      .page-pic {
        position: relative;
        display: grid;
        place-items: center;
        box-sizing: border-box;
        width: calc(var(--pic-h) * 5 / 6);
        height: var(--pic-h);
        padding: 0.5rem;
        border: 0.3rem solid var(--tile-color);
        border-radius: 1rem;
        background-color: var(--card);
        transition:
          transform 160ms ease,
          box-shadow 160ms ease;
      }
      .page-pic img {
        border-radius: var(--boxel-border-radius-sm);
        background-color: white;
        width: 100%;
        height: 100%;
        min-height: 0;
        object-fit: contain;
      }
      .word-col.active .page-pic {
        transform: translateY(-0.5rem) scale(1.08);
        box-shadow:
          0 0 0 0.35rem color-mix(in oklch, var(--tile-color) 45%, transparent),
          var(--shadow-lg);
      }
      .word-text {
        font-size: clamp(1.5rem, 3.8cqi, 3rem);
        font-weight: 700;
        line-height: 1.1;
        padding: 0.125rem 0.375rem;
        border-radius: 0.5rem;
      }
      .word-col.active .word-text {
        background: color-mix(in oklch, var(--primary) 30%, var(--card));
      }
      .key-bar {
        width: 72%;
        height: 0.375rem;
        border-radius: 0.1875rem;
        background-color: transparent;
      }
      .has-pic .key-bar {
        background-color: var(--tile-color);
      }
      .level-advanced .pic-cell,
      .level-advanced .bounce {
        display: none;
      }
      .level-advanced .word-col {
        grid-template-rows: auto 0.375rem;
      }
      .level-advanced .word-text {
        font-size: clamp(2rem, 5.2cqi, 4rem);
      }
      .level-advanced .page {
        min-height: clamp(14rem, 28cqi, 19rem);
      }
      .level-regular {
        --pic-h: clamp(4rem, 9cqi, 6.5rem);
      }
      .edge {
        position: absolute;
        top: 50%;
        transform: translateY(-50%);
        width: 4rem;
        height: 4rem;
        border-radius: 50%;
        display: grid;
        place-items: center;
        cursor: pointer;
        z-index: 2;
      }
      .edge.prev {
        left: 1rem;
        border: 3px solid var(--border);
        background-color: var(--card);
        color: var(--muted-foreground);
      }
      .edge.next {
        right: 1rem;
        border: none;
        background-color: var(--primary);
        color: var(--primary-foreground);
        box-shadow: var(--shadow-md);
      }
      .edge.next.quiet {
        border: 3px solid var(--border);
        background-color: var(--card);
        color: var(--muted-foreground);
        box-shadow: none;
      }
      .edge.next.ready-next {
        background-color: var(--success);
        color: var(--success-foreground);
        box-shadow: var(--shadow-md);
        animation: nudge 1.1s ease-in-out infinite;
      }
      .dots {
        display: flex;
        flex-wrap: wrap;
        justify-content: center;
        gap: 0.625rem;
      }
      .dot {
        width: 1.25rem;
        height: 1.25rem;
        padding: 0;
        border-radius: 50%;
        border: 3px solid var(--muted-foreground);
        background-color: var(--card);
        color: var(--success-foreground);
        display: grid;
        place-items: center;
        cursor: pointer;
      }
      .dot.done {
        border-color: var(--success);
        background-color: var(--success);
      }
      .dot.current {
        border-color: var(--ring);
        background-color: var(--primary);
        box-shadow: 0 0 0 4px
          color-mix(in oklch, var(--primary) 30%, transparent);
      }
      .banner {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 0.75rem 1rem;
        padding: 0.875rem 1.125rem;
        border-radius: 1.125rem;
        background: color-mix(in oklch, var(--success) 14%, var(--card));
        color: var(--success-ink);
      }
      .banner p {
        flex: 1 1 14rem;
        font-size: 1.375rem;
        font-weight: 700;
      }

      /* ── Play (Your turn) ── */
      .status-row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        gap: 0.625rem 1rem;
        min-height: 2.125rem;
      }
      .mini-dots {
        display: flex;
        gap: 0.5rem;
        align-items: center;
      }
      .mini-dots .dot {
        width: 1.375rem;
        height: 1.375rem;
      }
      .done-count {
        margin-left: auto;
        font-size: 1rem;
        font-weight: 700;
        color: var(--success-ink);
      }
      .great {
        margin-left: auto;
        display: inline-flex;
        align-items: center;
        gap: 0.375rem;
        padding: 0.375rem 0.875rem;
        border-radius: 62.4375rem;
        background: color-mix(in oklch, var(--success) 14%, var(--card));
        color: var(--success-ink);
        font-size: 1.125rem;
        font-weight: 700;
      }
      .book.compact {
        --pic-h: clamp(5rem, 11cqi, 7.5rem);
      }
      .level-regular .book.compact {
        --pic-h: clamp(3.75rem, 8cqi, 5.5rem);
      }
      .book.compact .page {
        min-height: 0;
        height: auto;
        padding: 1.375rem 5.75rem 1.25rem;
      }
      .book.compact .word-col {
        grid-template-rows: var(--pic-h) auto 0.375rem;
      }
      .book.compact .bounce {
        display: none;
      }
      .level-advanced .book.compact .word-col {
        grid-template-rows: auto 0.375rem;
      }
      .level-advanced .book.compact .page {
        padding: 2.125rem 5.75rem;
      }
      .slot {
        position: relative;
        display: grid;
        place-items: center;
        box-sizing: border-box;
        width: calc(var(--pic-h) * 5 / 6);
        height: var(--pic-h);
        overflow: hidden;
        border: 0.3rem dashed var(--muted-foreground);
        border-radius: 1rem;
        background: color-mix(in oklch, var(--tile-color) 10%, var(--card));
        cursor: pointer;
        transition:
          transform 140ms ease,
          background 140ms ease;
      }
      .slot.ready,
      .word-slot.ready {
        border-color: var(--ring);
      }
      .slot[data-drag-over],
      .word-slot[data-drag-over] {
        transform: scale(1.08);
        border-style: solid;
        border-color: var(--success);
        background: color-mix(in oklch, var(--success) 14%, var(--card));
        box-shadow: 0 0 0 6px
          color-mix(in oklch, var(--success) 18%, transparent);
      }
      .slot.shake,
      .word-slot.shake {
        animation: wiggle 420ms ease;
      }
      .ghost-hint {
        width: 80%;
        height: 80%;
        object-fit: contain;
        opacity: 0.22;
        pointer-events: none;
      }
      .placed-check {
        position: absolute;
        top: -0.625rem;
        right: -0.625rem;
        width: 1.75rem;
        height: 1.75rem;
        border-radius: 50%;
        background-color: var(--success);
        color: var(--success-foreground);
        border: 3px solid var(--card);
        display: grid;
        place-items: center;
      }
      .just-placed {
        animation: pop 260ms ease-out;
      }
      .word-slot {
        display: inline-grid;
        place-items: center;
        min-width: calc(var(--slot-ch, 5) * 0.62em + 0.6em);
        height: 1.35em;
        padding: 0 0.2em;
        border: 0.2rem dashed var(--muted-foreground);
        border-radius: 0.5rem;
        background-color: var(--card);
        color: inherit;
        cursor: pointer;
      }
      .ghost-word {
        opacity: 0.25;
      }
      .placed-word {
        color: var(--success-ink);
      }
      .shelf {
        display: flex;
        align-items: center;
        gap: 1.375rem;
        min-height: 12rem;
        box-sizing: border-box;
        padding: 0.875rem 1.625rem;
        border-radius: 1.375rem;
        background-color: var(--muted);
        box-shadow: inset 0 3px 0 var(--border);
      }
      .shelf-label {
        flex: 0 1 15rem;
        font-size: 1.125rem;
        font-weight: 700;
        line-height: 1.35;
        color: var(--foreground);
      }
      .shelf-tiles {
        flex: 1 1 0;
        display: flex;
        flex-wrap: wrap;
        justify-content: center;
        align-items: center;
        gap: 1.375rem;
      }
      .shelf-done {
        display: flex;
        align-items: center;
        gap: 0.5rem;
        font-size: 1.375rem;
        font-weight: 700;
        color: var(--success-ink);
      }
      .word-card {
        padding: 0.4em 0.9em;
        border: 0.22rem solid var(--muted-foreground);
        border-radius: 0.9rem;
        background-color: var(--card);
        color: var(--foreground);
        font-size: clamp(1.4rem, 3.4cqi, 2.3rem);
        font-weight: 700;
        cursor: grab;
        touch-action: none;
        user-select: none;
        -webkit-user-select: none;
        box-shadow: 0 3px 0 var(--muted-foreground);
      }
      .word-card.selected {
        outline: 0.25rem solid var(--ring);
        outline-offset: 0.15rem;
      }
      .word-card[data-dragging] {
        opacity: 0.4;
      }

      /* ── Finish celebration ── */
      .celebrate {
        position: relative;
        align-items: center;
        justify-content: center;
        overflow: hidden;
        min-height: 36rem;
      }
      .finish-card {
        position: relative;
        width: min(44rem, 100%);
        box-sizing: border-box;
        padding: 2.125rem 2.5rem 1.875rem;
        border-radius: 2rem;
        background-color: var(--card);
        box-shadow:
          0 0 0 4px var(--border),
          var(--shadow-xl);
        display: flex;
        flex-direction: column;
        align-items: center;
        gap: 1.125rem;
        text-align: center;
      }
      .finish-card.small {
        align-self: center;
        margin-top: 1.5rem;
      }
      .finish-card h2 {
        font-weight: 700;
        font-size: clamp(2rem, 5cqi, 3.2rem);
        line-height: 1.05;
      }
      .finish-badge {
        width: 8rem;
        height: 8rem;
        border-radius: 50%;
        background-color: var(--muted);
        border: 6px solid var(--primary);
        color: var(--primary-ink);
        display: grid;
        place-items: center;
        animation: pop 420ms ease-out;
      }
      .finish-sub {
        margin: -0.375rem 0 0;
        font-size: 1.25rem;
        color: var(--muted-foreground);
      }
      .stars {
        display: flex;
        flex-wrap: wrap;
        justify-content: center;
        gap: 0.5rem;
      }
      .star {
        width: 2.375rem;
        height: 2.375rem;
        border-radius: 50%;
        background-color: var(--success);
        color: var(--success-foreground);
        display: grid;
        place-items: center;
      }
      .finish-more {
        display: flex;
        flex-wrap: wrap;
        justify-content: center;
        gap: 0.75rem;
      }
      .pdf-message {
        font-size: 1rem;
        font-weight: 700;
        color: var(--success-ink);
      }
      .confetti {
        position: absolute;
        border-radius: 0.375rem;
        animation: drift 3.2s ease-in-out infinite;
      }
      .c1 {
        left: 8%;
        top: 12%;
        width: 1.375rem;
        height: 1.375rem;
        border-radius: 50%;
        background-color: var(--chart-1);
      }
      .c2 {
        left: 14%;
        top: 72%;
        width: 1rem;
        height: 2.125rem;
        background-color: var(--chart-2);
        transform: rotate(28deg);
      }
      .c3 {
        right: 10%;
        top: 16%;
        width: 1.125rem;
        height: 2.25rem;
        background-color: var(--chart-3);
        transform: rotate(-24deg);
      }
      .c4 {
        right: 8%;
        top: 66%;
        width: 1.5rem;
        height: 1.5rem;
        border-radius: 50%;
        background-color: var(--chart-4);
      }
      .c5 {
        left: 22%;
        top: 40%;
        width: 0.875rem;
        height: 1.875rem;
        background-color: var(--chart-5);
        transform: rotate(-36deg);
      }
      .c6 {
        right: 22%;
        top: 44%;
        width: 1rem;
        height: 1rem;
        border-radius: 50%;
        background-color: var(--primary);
      }

      /* ── Ask (questions) ── */
      .q-progress {
        display: flex;
        align-items: center;
        gap: 1rem;
      }
      .q-bar {
        flex: 1 1 0;
        height: 0.875rem;
        border-radius: 0.4375rem;
        background-color: var(--muted);
        overflow: hidden;
      }
      .q-fill {
        display: block;
        width: var(--q-pct, 0%);
        height: 100%;
        border-radius: 0.4375rem;
        background-color: var(--primary);
        transition: width 260ms ease;
      }
      .q-card {
        border-radius: 1.625rem;
        box-shadow: var(--shadow-lg);
        animation: slide-in 280ms ease-out;
      }
      .q-nav {
        display: flex;
        align-items: center;
        gap: 0.75rem;
      }
      .q-nav .next-q {
        margin-left: auto;
      }

      /* ── Talk ── */
      .message-bar {
        display: flex;
        gap: 0.625rem;
        min-height: 6rem;
      }
      .message {
        flex: 1 1 0;
        min-width: 0;
        display: flex;
        align-items: center;
        gap: 0.5rem;
        padding: 0.5rem 0.625rem;
        border-radius: 1.125rem;
        border: 3px solid var(--border);
        background-color: var(--card);
        overflow-x: auto;
        cursor: pointer;
      }
      .msg-tile {
        flex: none;
        width: 4.625rem;
        height: 5.375rem;
        box-sizing: border-box;
        padding: 0.25rem;
        border-radius: 0.75rem;
        border: 3px solid var(--tile-color);
        display: flex;
        flex-direction: column;
        align-items: center;
        font-size: 0.8125rem;
        font-weight: 700;
      }
      .msg-tile img {
        border-radius: var(--boxel-border-radius-sm);
        background-color: white;
        width: 3.5rem;
        height: 3.5rem;
        object-fit: contain;
      }
      .msg-empty {
        padding: 0 0.625rem;
        font-size: 1.1875rem;
        color: var(--muted-foreground);
      }
      .speak-btn {
        flex: none;
        width: 9.375rem;
        border-radius: 1.125rem;
        border: none;
        background-color: var(--success);
        color: var(--success-foreground);
        font-size: 1.5rem;
        font-weight: 700;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 0.25rem;
        box-shadow: var(--shadow-md);
        cursor: pointer;
      }
      .tool-btn {
        flex: none;
        width: 6rem;
        border-radius: 1.125rem;
        border: 3px solid var(--border);
        background-color: var(--card);
        color: var(--foreground);
        font-size: 1rem;
        font-weight: 700;
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 0.25rem;
        cursor: pointer;
      }
      .talk-grid {
        flex: none;
        height: clamp(17rem, 34cqi, 23rem);
        display: grid;
        grid-template-rows: repeat(3, minmax(0, 1fr));
        grid-template-columns: repeat(var(--talk-cols, 6), minmax(0, 1fr));
        grid-auto-flow: column;
        gap: 0.75rem;
      }

      /* ── Grown-up panel ── */
      .panel {
        --pretui-drawer-size: 30rem;
        font-size: var(--boxel-font-size);
      }
      .sheet-head {
        display: flex;
        align-items: center;
        gap: 0.625rem;
      }
      .sheet-head h2 {
        flex: 1;
        font-weight: 700;
        font-size: 1.625rem;
      }
      .sheet {
        display: grid;
        gap: 1.5rem;
        /* room for focus rings inside the drawer's clipped scroll area */
        padding: 0.375rem;
      }
      .sheet-section h3 {
        font-weight: 700;
        font-size: var(--boxel-font-size-sm);
        color: var(--foreground);
      }
      .check {
        width: 1.5rem;
        height: 1.5rem;
      }
      .check-label {
        padding-block: var(--boxel-sp-2xs);
        font-size: var(--boxel-font-size);
        font-weight: 700;
        color: var(--foreground);
      }
      .sheet-section {
        display: flex;
        flex-direction: column;
        gap: 0.75rem;
      }
      .notes summary {
        font-size: 1.0625rem;
        font-weight: 700;
        cursor: pointer;
      }

      /* ── Mid width: the step tabs move to their own row under the title ── */
      @container (max-width: 1140px) {
        .play-bar .steps {
          order: 10;
          flex: 1 1 100%;
          display: grid;
          grid-template-columns: repeat(4, minmax(0, 1fr));
        }
      }

      /* ── Phone / narrow ── */
      @container (max-width: 640px) {
        .play-bar {
          padding: 0.5rem 0.75rem;
        }
        .bar-pdf-label {
          display: none;
        }
        .play-bar .steps {
          display: none;
        }
        .steps-bottom {
          display: grid;
          position: sticky;
          bottom: 0;
          z-index: 6;
          grid-template-columns: repeat(4, minmax(0, 1fr));
          gap: 0.375rem;
          padding: 0.5rem 0.625rem 0.75rem;
          background-color: var(--card);
          border-top: 2px solid var(--border);
        }
        .step-body {
          padding: 0.875rem 0.75rem 1.125rem;
        }
        .page {
          padding: 1.25rem 2.125rem 4.375rem;
        }
        .book.compact .page {
          padding: 0.75rem 2.125rem;
          height: auto;
          min-height: 13rem;
        }
        .edge {
          width: 3.25rem;
          height: 3.25rem;
        }
        .edge.prev {
          left: -0.375rem;
        }
        .edge.next {
          right: -0.375rem;
        }
        .shelf {
          flex-direction: column;
          align-items: stretch;
          padding: 0.75rem;
        }
        .shelf-label {
          flex: none;
        }
        .message-bar {
          flex-wrap: wrap;
        }
        .message {
          flex-basis: 100%;
          min-height: 6rem;
        }
        .speak-btn,
        .tool-btn {
          flex: 1 1 0;
          height: 4.5rem;
        }
        .talk-grid {
          grid-auto-flow: row;
          grid-template-rows: none;
          grid-template-columns: repeat(3, minmax(0, 1fr));
          grid-auto-rows: 8.5rem;
        }
      }

      @keyframes flip-next {
        from {
          transform: rotateY(-75deg);
          opacity: 0.3;
        }
        to {
          transform: rotateY(0);
          opacity: 1;
        }
      }
      @keyframes flip-prev {
        from {
          transform: rotateY(75deg);
          opacity: 0.3;
        }
        to {
          transform: rotateY(0);
          opacity: 1;
        }
      }
      @keyframes bob {
        0%,
        100% {
          transform: translateY(0);
        }
        50% {
          transform: translateY(-0.5rem);
        }
      }
      @keyframes nudge {
        0%,
        100% {
          transform: translateY(-50%) translateX(0);
        }
        50% {
          transform: translateY(-50%) translateX(0.375rem);
        }
      }
      @keyframes wiggle {
        0%,
        100% {
          transform: translateX(0);
        }
        25% {
          transform: translateX(-0.375rem);
        }
        75% {
          transform: translateX(0.375rem);
        }
      }
      @keyframes pop {
        from {
          transform: scale(0.6);
        }
        to {
          transform: scale(1);
        }
      }
      @keyframes drift {
        0%,
        100% {
          translate: 0 0;
        }
        50% {
          translate: 0 -0.75rem;
        }
      }
      @keyframes slide-in {
        from {
          opacity: 0;
          transform: translateX(1.875rem);
        }
        to {
          opacity: 1;
          transform: translateX(0);
        }
      }
      @media (prefers-reduced-motion: reduce) {
        .page.flip-next,
        .page.flip-prev,
        .edge.next.ready-next,
        .word-col.active .bounce,
        .slot.shake,
        .word-slot.shake,
        .just-placed,
        .finish-badge,
        .confetti,
        .q-card {
          animation: none;
        }
      }
    </style>
  </template>
}

export class AacActivity extends CardDef {
  static displayName = 'AAC Activity';
  static icon = BookOpenIcon;
  static prefersWideFormat = true;

  @field title = contains(StringField);
  // A short label above the title: "October · Song".
  @field occasion = contains(StringField);
  // One entry per line of the song or story, read and rebuilt in order.
  @field lines = containsMany(StringField);
  // Pictures for the story words plus core words for the Talk board.
  @field vocabulary = linksToMany(() => AacSymbol);
  @field choiceBoards = linksToMany(() => AacChoiceBoard);
  @field teacherNotes = contains(MarkdownField);
  // The level the activity opens at; the grown-up can switch any time.
  @field defaultLevel = contains(LevelField);
  // The tune Sing along plays; Skip to My Lou when empty.
  @field tune = contains(TuneField);
  // Where the activity shows up in the Activity Library.
  @field month = contains(MonthField);
  @field categories = containsMany(CategoryField);
  // A storybook picture for the library tile; upload any image in Edit.
  @field coverImage = linksTo(() => ImageDef);
  // A 1200×630 PNG of the cover for link previews (social sites can't show
  // SVG); the cover is used when this is empty.
  @field shareImage = linksTo(() => ImageDef);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: AacActivity) {
      return (
        this.cardInfo?.name?.trim() ||
        this.title?.trim() ||
        `Untitled ${AacActivity.displayName}`
      );
    },
  });

  static isolated = ActivityIsolated;

  // Page title and share-preview tags; the storybook cover is the picture.
  static head = class Head extends Component<typeof AacActivity> {
    get description() {
      const kind = this.args.model?.occasion?.trim();
      return `${kind ? kind + '. ' : ''}A sing-along with AAC pictures, a flip book, picture games and questions at three levels.`;
    }
    get image() {
      return (
        this.args.model?.shareImage?.url ?? this.args.model?.coverImage?.url
      );
    }
    get pageURL() {
      return this.args.model?.id ?? '';
    }
    <template>
      {{! template-lint-disable no-forbidden-elements }}
      <title>{{@model.cardTitle}}</title>
      <meta name='description' content={{this.description}} />
      <meta property='og:type' content='website' />
      <meta property='og:title' content={{@model.cardTitle}} />
      <meta property='og:description' content={{this.description}} />
      {{#if this.pageURL}}
        <meta property='og:url' content={{this.pageURL}} />
      {{/if}}
      {{#if this.image}}
        <meta property='og:image' content={{this.image}} />
        <meta property='og:image:alt' content={{@model.cardTitle}} />
        <meta name='twitter:image' content={{this.image}} />
        <meta name='twitter:card' content='summary_large_image' />
      {{else}}
        <meta name='twitter:card' content='summary' />
      {{/if}}
      <meta name='twitter:title' content={{@model.cardTitle}} />
      <meta name='twitter:description' content={{this.description}} />
    </template>
  };

  static embedded = class Embedded extends Component<typeof AacActivity> {
    get firstLine() {
      return buildLines(this.args.model as AacActivity)[0];
    }
    <template>
      <div class='preview'>
        {{#if @model.occasion}}<p class='kicker'>{{@model.occasion}}</p>{{/if}}
        <h3><@fields.cardTitle /></h3>
        {{#if this.firstLine}}
          <div class='line'>
            {{#each this.firstLine.words as |word|}}
              <span class='w'>
                <span class='p'>
                  {{#if word.key}}
                    <img src={{symbolImage word.symbol}} alt='' />
                  {{/if}}
                </span>
                <span>{{word.text}}</span>
              </span>
            {{/each}}
          </div>
        {{/if}}
      </div>
      <style scoped>
        .preview {
          display: grid;
          gap: 0.5rem;
          padding: 1rem;
          background-color: var(--card);
          color: var(--card-foreground);
        }
        .kicker {
          font-size: 0.75rem;
          font-weight: 800;
          letter-spacing: 0.08em;
          text-transform: uppercase;
          color: var(--primary-ink);
        }
        h3 {
          font-size: 1.3rem;
          font-weight: 700;
        }
        .line {
          display: flex;
          flex-wrap: wrap;
          gap: 0.5rem;
          align-items: flex-end;
        }
        .w {
          display: grid;
          justify-items: center;
          font-weight: 800;
          font-size: 1.05rem;
        }
        .p {
          height: 2.75rem;
          display: grid;
          place-items: end center;
        }
        .p img {
          border-radius: var(--boxel-border-radius-sm);
          background-color: white;
          height: 2.5rem;
          object-fit: contain;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof AacActivity> {
    get pictures() {
      const seen = new Set<string>();
      const out: string[] = [];
      for (const line of buildLines(this.args.model as AacActivity)) {
        for (const w of line.keyWords) {
          const src = symbolImage(w.symbol);
          if (src && !seen.has(src)) {
            seen.add(src);
            out.push(src);
          }
        }
      }
      return out.slice(0, 3);
    }
    get cover() {
      return this.args.model?.coverImage?.url;
    }
    get meta() {
      const pages = (this.args.model?.lines ?? []).filter(Boolean).length;
      return `${pages} pages · 3 levels`;
    }
    <template>
      <div class='fit'>
        {{#if this.cover}}
          <div class='cover' aria-hidden='true'>
            <img src={{this.cover}} alt='' />
          </div>
        {{else}}
          <div class='pics' aria-hidden='true'>
            {{#each this.pictures as |src|}}
              <img src={{src}} alt='' />
            {{else}}
              <BookOpenIcon width='32' height='32' />
            {{/each}}
          </div>
        {{/if}}
        <div class='text'>
          {{#if @model.occasion}}
            <div class='eyebrow'>{{@model.occasion}}</div>
          {{/if}}
          <div class='title'><@fields.cardTitle /></div>
          <div class='meta'>{{this.meta}}</div>
        </div>
      </div>
      <style scoped>
        .fit {
          width: 100%;
          height: 100%;
          display: grid;
          grid-template-rows: minmax(0, 1.6fr) minmax(0, 1fr);
          background-color: var(--card);
          color: var(--card-foreground);
          overflow: hidden;
        }
        .pics {
          min-height: 0;
          display: flex;
          align-items: center;
          justify-content: center;
          gap: 6%;
          padding: 0.5rem 0.625rem;
          background-color: var(--muted);
          overflow: hidden;
        }
        .cover {
          min-height: 0;
          overflow: hidden;
          background-color: var(--muted);
        }
        .cover img {
          display: block;
          width: 100%;
          height: 100%;
          object-fit: cover;
        }
        .pics img {
          border-radius: var(--boxel-border-radius-sm);
          background-color: white;
          min-width: 0;
          max-width: 30%;
          max-height: 100%;
          object-fit: contain;
        }
        .text {
          min-height: 0;
          padding: 0.5rem 0.75rem;
          display: flex;
          flex-direction: column;
          gap: 0.125rem;
          overflow: hidden;
        }
        .eyebrow {
          font-size: 0.6875rem;
          font-weight: 700;
          letter-spacing: 0.06em;
          text-transform: uppercase;
          color: var(--primary-ink);
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
        .title {
          font-size: 1.0625rem;
          font-weight: 700;
          line-height: 1.15;
          overflow: hidden;
          display: -webkit-box;
          -webkit-line-clamp: 2;
          -webkit-box-orient: vertical;
        }
        .meta {
          font-size: 0.75rem;
          color: var(--muted-foreground);
          white-space: nowrap;
        }
        @container fitted-card (aspect-ratio > 1.6) {
          .fit {
            grid-template-rows: none;
            grid-template-columns: minmax(0, 0.9fr) minmax(0, 1.1fr);
          }
          .text {
            justify-content: center;
          }
        }
        @container fitted-card (height <= 80px) {
          .meta,
          .eyebrow {
            display: none;
          }
        }
      </style>
    </template>
  };
}
