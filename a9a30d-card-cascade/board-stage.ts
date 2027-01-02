// The board as a stage another card can direct. Card Cascade joins the same
// page-wide card registry as the Live Band and Lapis cards (card-actions.ts),
// so an AI host can light the room, spotlight or zoom to a card, open one
// beside the board, and place the cards it makes, without knowing this board
// in advance. Everything here acts on the screen only; nothing is saved
// except where a card is moved, resized or added (the board's own layout).
import { cardActions, type ActionCard, type CardEvent } from './card-actions';

export type Box = { x: number; y: number; w: number; h: number };

// The boards open on this page, for the agent's ▶ Run (commands/run-board).
// Kept apart from the stage actions on purpose: a director card reading those
// shouldn't start a run that spends AI credits.
export type OpenBoard = {
  title: string;
  // runs the board and resolves with what the run log said
  run: (anyway: boolean) => Promise<string>;
  // what the run the agent last started has said, starting nothing
  log: () => string;
};
// One list for the whole page: a board copied with "Use this board" has its
// own copy of this file, and the agent's Run must still find it.
const OPEN = Symbol.for('card-cascade:open-boards');
export const openBoards: Map<string, OpenBoard> = ((globalThis as any)[OPEN] ??=
  new Map<string, OpenBoard>());

// pan and zoom that fit these boxes in the viewport
export function frameView(
  el: HTMLElement | null,
  boxes: Box[],
  fill = 0.9,
  maxZoom = 1.25,
) {
  if (!el || !boxes.length) return null;
  const x0 = Math.min(...boxes.map((b) => b.x));
  const y0 = Math.min(...boxes.map((b) => b.y));
  const x1 = Math.max(...boxes.map((b) => b.x + b.w));
  const y1 = Math.max(...boxes.map((b) => b.y + b.h));
  const zoom = Math.min(
    maxZoom,
    Math.max(
      0.2,
      fill *
        Math.min(
          el.clientWidth / Math.max(1, x1 - x0),
          el.clientHeight / Math.max(1, y1 - y0),
        ),
    ),
  );
  return {
    zoom,
    panX: Math.round(el.clientWidth / 2 - ((x0 + x1) / 2) * zoom),
    panY: Math.round(el.clientHeight / 2 - ((y0 + y1) / 2) * zoom),
  };
}

// what a board has to offer for the stage
export interface StageHost {
  readonly boardId: string;
  readonly boardTitle: string;
  setBackground(color: string): void;
  spotlight(cardId: string, seconds: number): void;
  backgroundNote(): string;
  frameCards(idxs: number[]): void;
  hideNode(idx: number, hidden: boolean): void;
  hiddenNames(): string[];
  showFullscreen(idx: number): void;
  endFullscreen(): void;
  fullscreenName(): string;
  sayOver(text: string, from?: string, seconds?: number, big?: boolean): void;
  names(): string[];
  idxOf(name: string): number;
  idxOfCard(cardId: string): number;
  cardIdAt(idx: number): string;
  layout(): string[];
  zoomNote(): string;
  focusNode(idx: number, seconds: number): void;
  overview(): void;
  openBeside(idx: number, format?: string): void;
  moveNode(idx: number, x: number, y: number): void;
  resizeNode(idx: number, w: number, h: number): void;
  placeBeside(idx: number, near: number): void;
  addCardNear(cardId: string, near: number): Promise<number>;
  replaceCard(at: number, cardId: string): Promise<boolean>;
  removeCards(ids: Set<string>): void;
}

const need = (i: number) => {
  if (i < 0) throw new Error('no such card on the board');
  return i;
};
const secs = (v: unknown, d: number) =>
  Math.min(60, Math.max(4, Number(v) || d));

// the board's entry in the card registry; rebuilt when its cards change
export function stageCard(me: StageHost): ActionCard {
  return {
    id: me.boardId,
    title: me.boardTitle,
    kind: 'the canvas: a Card Cascade board, the screen everyone is watching, with cards laid out (and maybe wired) on it',
    status: () =>
      `${me.backgroundNote()}; ${me.fullscreenName() ? `full screen: ${me.fullscreenName()}; ` : ''}${me.hiddenNames().length ? `hidden: ${me.hiddenNames().join(', ')}; ` : ''}${me.zoomNote()}. Layout: ${me.layout().join('; ')}`,
    state: () => ({ cards: me.names() }),
    // read fresh each time, so the card names always match the board
    get actions() {
      return stageActions(me);
    },
  };
}

function stageActions(me: StageHost): ActionCard['actions'] {
  const card = (description: string) => ({
    type: 'string' as const,
    enum: me.names(),
    description,
  });
  return [
    {
      name: 'background',
      description:
        'change the board\'s background colour on screen (any CSS colour like seagreen, gold or #3a7bd5; "" goes back to the board\'s own). Nothing is saved',
      params: { color: { type: 'string', description: 'a CSS colour, or ""' } },
      run: (a: any) => me.setBackground(String(a.color ?? '')),
    },
    {
      name: 'spotlight',
      description:
        'dim the room and light one card (a reveal, a solo, a new card); after `seconds` (4 to 60) the room comes back on its own',
      params: {
        card: {
          type: 'string',
          enum: ['', ...me.names()],
          description: 'which card ("" turns the spotlight off)',
        },
        seconds: { type: 'number', min: 4, max: 60 },
      },
      run: (a: any) =>
        me.spotlight(
          a.card ? me.cardIdAt(need(me.idxOf(a.card))) : '',
          secs(a.seconds, 12),
        ),
    },
    {
      name: 'focus',
      description:
        'zoom onto one card so everyone can see it; the view comes back after `seconds` (4 to 60)',
      params: {
        card: card('which card'),
        seconds: { type: 'number', min: 4, max: 60 },
      },
      run: (a: any) =>
        me.focusNode(need(me.idxOf(a.card)), secs(a.seconds, 10)),
    },
    {
      name: 'overview',
      description: 'zoom out to show every card at once',
      run: () => me.overview(),
    },
    {
      name: 'side',
      description:
        'open a card full size beside the board, for something to read or play with',
      params: { card: card('which card') },
      run: (a: any) => me.openBeside(need(me.idxOf(a.card))),
    },
    {
      name: 'beside',
      description:
        'move a card right next to another one, on top of the others',
      params: {
        card: card('which card'),
        next_to: card('the card to put it next to'),
      },
      run: (a: any) =>
        me.placeBeside(need(me.idxOf(a.card)), need(me.idxOf(a.next_to))),
    },
    {
      name: 'move',
      description: 'move a card to x,y (board units, see the layout)',
      params: {
        card: card('which card'),
        x: { type: 'number', min: -4000, max: 8000 },
        y: { type: 'number', min: -4000, max: 8000 },
      },
      run: (a: any) =>
        me.moveNode(need(me.idxOf(a.card)), Number(a.x), Number(a.y)),
    },
    {
      name: 'frame',
      description:
        'move the camera so these cards fill the view together (a group shot)',
      params: {
        cards: {
          type: 'string',
          description: `card names separated by commas (${me.names().join(', ')})`,
        },
      },
      run: (a: any) => {
        const list: string[] = Array.isArray(a.cards)
          ? a.cards
          : String(a.cards ?? '').split(',');
        me.frameCards(list.map((c) => need(me.idxOf(String(c).trim()))));
      },
    },
    {
      name: 'hide',
      description:
        'hide a card (and its arrows) from view, e.g. to reveal it later. On screen only',
      params: { card: card('which card') },
      run: (a: any) => me.hideNode(need(me.idxOf(a.card)), true),
    },
    {
      name: 'unhide',
      description: 'show a hidden card again',
      params: { card: card('which card') },
      run: (a: any) => me.hideNode(need(me.idxOf(a.card)), false),
    },
    {
      name: 'fullscreen',
      description:
        'put one card up full screen over the board (a game, a how-to); people can still use it',
      params: { card: card('which card') },
      run: (a: any) => me.showFullscreen(need(me.idxOf(a.card))),
    },
    {
      name: 'exit-fullscreen',
      description: 'go back to the board from full screen',
      run: () => me.endFullscreen(),
    },
    {
      name: 'say',
      description:
        'float a short line of text over the board for a few seconds (a greeting, a comment from the audience). Keep it short',
      params: {
        text: { type: 'string' },
        from: { type: 'string', description: 'optional name shown before it' },
        seconds: { type: 'number', min: 3, max: 30 },
        big: {
          type: 'boolean',
          description: 'larger text, for a headline moment',
        },
      },
      run: (a: any) =>
        me.sayOver(
          String(a.text ?? ''),
          String(a.from ?? ''),
          Number(a.seconds) || 8,
          !!a.big,
        ),
    },
    {
      name: 'resize',
      description: 'resize a card (board units)',
      params: {
        card: card('which card'),
        w: { type: 'number', min: 160, max: 2400 },
        h: { type: 'number', min: 120, max: 2400 },
      },
      run: (a: any) =>
        me.resizeNode(need(me.idxOf(a.card)), Number(a.w), Number(a.h)),
    },
  ];
}

// how a card that finished something wanted it shown
function present(me: StageHost, idx: number, how?: string) {
  if (idx < 0 || !how || how === 'none') return;
  if (how === 'side') me.openBeside(idx);
  else if (how === 'focus') me.focusNode(idx, 10);
  else if (how === 'spotlight') me.spotlight(me.cardIdAt(idx), 12);
}

// events from cards on this board (the Card Maker's add / replace / remove)
export async function onStageEvent(me: StageHost, e: CardEvent) {
  const d = (e.detail ?? {}) as {
    id?: string;
    near?: string;
    show?: string;
    old?: string;
    ids?: string[];
  };
  if (e.type === 'canvas:replace') {
    const at = me.idxOfCard(String(d.old ?? ''));
    if (at < 0 || !d.id || !(await me.replaceCard(at, d.id))) {
      // the old one isn't up any more: put the new one up like a new card
      cardActions.emit({
        from: e.from,
        type: 'canvas:add',
        detail: { id: d.id, near: d.near, show: d.show },
      });
      return;
    }
    present(me, at, d.show);
  } else if (e.type === 'canvas:remove') {
    const ids = new Set((d.ids ?? []).map(String));
    if (ids.size) me.removeCards(ids);
  } else if (e.type === 'canvas:add') {
    const near = me.idxOfCard(String(d.near ?? ''));
    if (!d.id || near < 0) return;
    let at = me.idxOfCard(d.id);
    if (at < 0) at = await me.addCardNear(d.id, near);
    present(me, at, d.show);
  } else if (e.type === 'card:announce' && d.show && !d.id) {
    // a card showing its own result
    present(me, me.idxOfCard(e.from), d.show);
  }
}
