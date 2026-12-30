import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { modifier } from 'ember-modifier';
import type { CardContext, CardDef } from '@cardstack/base/card-api';
import CoordinateField from '@cardstack/base/coordinate';
import {
  baseCardRef,
  chooseCard,
  codeRef,
  searchEntryWireQueryFromQuery,
  specRef,
  type SearchEntryWireQuery,
} from '@cardstack/runtime-common';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Button } from '@cardstack/pretui/components/button';
import { IconButton } from '@cardstack/pretui/components/icon-button';
import { Input } from '@cardstack/pretui/components/input';
import PlusIcon from '@cardstack/boxel-icons/plus';
import TrashIcon from '@cardstack/boxel-icons/trash-2';
import XIcon from '@cardstack/boxel-icons/x';
import {
  SLIDE_HEIGHT,
  SLIDE_WIDTH,
  SlideArea,
  SlideTile,
  boxOf,
  boxStyle,
  getComponent,
  type Box,
} from './tiles';

// @ts-ignore import.meta is provided by the host
const here: string = import.meta.url;

const DRAG_TYPE = 'application/x-boxel-slide-card';
const GRID = 5;
const MIN_WIDTH = 100;
const MIN_HEIGHT = 40;
// what a card starts at when it is dropped; its edges are dragged from there
const NEW_WIDTH = 400;
const NEW_HEIGHT = 275;
// the sides a handle pulls
const HANDLES = ['n', 'e', 's', 'w', 'nw', 'ne', 'se', 'sw'];

const clamp = (n: number, min: number, max: number) =>
  Math.max(min, Math.min(max, n));
const toGrid = (n: number) => Math.round(n / GRID) * GRID;

// inside the slide, on the grid
function settle(b: Box): Box {
  let width = clamp(b.width, MIN_WIDTH, SLIDE_WIDTH);
  let height = clamp(b.height, MIN_HEIGHT, SLIDE_HEIGHT);
  return {
    width,
    height,
    x: clamp(toGrid(b.x), 0, SLIDE_WIDTH - width),
    y: clamp(toGrid(b.y), 0, SLIDE_HEIGHT - height),
  };
}

// the box with the named sides pulled by this much; the others stay put
function stretch(b: Box, sides: string, dx: number, dy: number): Box {
  let { x, y, width, height } = b;
  let right = x + width;
  let bottom = y + height;
  if (sides.includes('w')) x = clamp(toGrid(x + dx), 0, right - MIN_WIDTH);
  if (sides.includes('n')) y = clamp(toGrid(y + dy), 0, bottom - MIN_HEIGHT);
  if (sides.includes('e')) {
    right = clamp(toGrid(right + dx), x + MIN_WIDTH, SLIDE_WIDTH);
  }
  if (sides.includes('s')) {
    bottom = clamp(toGrid(bottom + dy), y + MIN_HEIGHT, SLIDE_HEIGHT);
  }
  return { x, y, width: right - x, height: bottom - y };
}

type Point = { x: number; y: number };
const newBox = (at: Point) =>
  settle({
    x: at.x - NEW_WIDTH / 2,
    y: at.y - NEW_HEIGHT / 2,
    width: NEW_WIDTH,
    height: NEW_HEIGHT,
  });

type Tiled = CardDef & { tiles: SlideTile[] };

interface Deck {
  slide: () => CardDef | undefined;
  // whether tiles can be placed on this slide, and if not, why
  refusal: (slide: CardDef) => string | undefined;
  load: (id: string) => Promise<unknown> | undefined;
  save: (id: string) => void;
}

// What is being arranged, shared by the palette beside the stage and the
// layer over the slide.
export class TileEditor {
  @tracked active = false;
  @tracked selected: number | null = null;
  // the tile under the pointer as it moves; saved when it is let go
  @tracked draft: Box | null = null;
  // where the card being dragged in would land, and the card once it is loaded
  @tracked landing: Box | null = null;
  @tracked carried: CardDef | undefined;
  @tracked problem: string | undefined;

  private deck: Deck;

  constructor(deck: Deck) {
    this.deck = deck;
  }

  get slide(): Tiled | undefined {
    let slide = this.deck.slide();
    return slide && !this.deck.refusal(slide) ? (slide as Tiled) : undefined;
  }
  get refusal() {
    let slide = this.deck.slide();
    return slide ? this.deck.refusal(slide) : undefined;
  }
  get tiles() {
    return this.slide?.tiles ?? [];
  }
  get selectedTile() {
    return this.selected === null ? undefined : this.tiles[this.selected];
  }

  toggle = () => {
    this.active = !this.active;
    this.select(null);
  };
  stop = () => {
    this.active = false;
    this.select(null);
  };
  select = (i: number | null) => {
    this.selected = i;
    this.draft = null;
    this.problem = undefined;
  };
  boxAt = (i: number): Box =>
    this.draft && i === this.selected ? this.draft : boxOf(this.tiles[i]);

  private open = async (id: string) => {
    let card = (await this.deck.load(id)) as CardDef | undefined;
    // the store answers a failed load with an error document, not a card
    return card && 'cardInfo' in card ? card : undefined;
  };
  private lifted: string | undefined;
  // a drag from the palette began: load the card so it shows over the slide
  lift = async (id: string) => {
    this.lifted = id;
    this.carried = undefined;
    // a card that will not load is reported when it is dropped
    let card = await this.open(id).catch(() => undefined);
    if (this.lifted === id) this.carried = card;
  };
  hover = (at: Point | null) => {
    this.landing = at && newBox(at);
  };

  // adds the card with this id, centred on a point of the slide
  add = async (
    id: string,
    at = { x: SLIDE_WIDTH / 2, y: SLIDE_HEIGHT / 2 },
  ) => {
    let slide = this.slide;
    if (!slide) return;
    let box = newBox(at);
    this.problem = undefined;
    this.landing = box;
    if (this.lifted !== id) this.carried = undefined;
    try {
      let card = await this.open(id);
      if (!card) throw new Error('not a card');
      slide.tiles = [
        ...(slide.tiles ?? []),
        new SlideTile({
          card,
          coordinate: new CoordinateField({ x: box.x, y: box.y }),
          width: box.width,
          height: box.height,
        }),
      ];
      this.save(slide);
      if (slide === this.slide) this.select(slide.tiles.length - 1);
    } catch {
      this.problem = 'That card could not be opened, so it was not added.';
    } finally {
      this.landing = null;
    }
  };
  place = (i: number, box: Box) => {
    let slide = this.slide;
    let tile = this.tiles[i];
    this.draft = null;
    if (!slide || !tile) return;
    let to = settle(box);
    tile.coordinate = new CoordinateField({ x: to.x, y: to.y });
    tile.width = to.width;
    tile.height = to.height;
    this.save(slide);
  };
  // takes the tile off the slide; the card itself is kept
  remove = (i: number | null) => {
    let slide = this.slide;
    if (!slide || i === null) return;
    slide.tiles = this.tiles.filter((_t, j) => j !== i);
    this.select(null);
    this.save(slide);
  };
  removeSelected = () => this.remove(this.selected);

  private save(slide: CardDef) {
    if (slide.id) this.deck.save(slide.id);
  }
}

// focus follows the selection, so the arrow keys work on a tile just added
const focusWhen = modifier((el: HTMLElement, [selected]: [boolean]) => {
  if (selected && !el.contains(document.activeElement)) {
    el.focus({ preventScroll: true });
  }
});

// The slide's tiles with handles: drop a card anywhere, drag a tile to move
// it, drag any edge or corner to change its size.
export class ArrangeLayer extends GlimmerComponent<{
  Args: { editor: TileEditor };
}> {
  // `sides` are the ones being pulled, or none when the tile is being moved
  grab:
    | {
        tile: HTMLElement;
        pointer: number;
        sides: string;
        px: number;
        py: number;
        box: Box;
      }
    | undefined;

  // One finger, pen or mouse drags at a time; what another does meanwhile is
  // not this drag's. A tile taken off mid-drag lets go of its pointer.
  get dragging() {
    return this.grab?.tile.hasPointerCapture(this.grab.pointer);
  }
  holds = (event: Event) =>
    this.grab?.pointer === (event as PointerEvent).pointerId;

  // a pointer position in slide units
  toSlide = (area: HTMLElement, e: MouseEvent) => {
    let r = area.getBoundingClientRect();
    return {
      x: ((e.clientX - r.left) / r.width) * SLIDE_WIDTH,
      y: ((e.clientY - r.top) / r.height) * SLIDE_HEIGHT,
    };
  };
  areaOf = (el: EventTarget | null) =>
    (el as HTMLElement).closest<HTMLElement>('[data-slide-arrange]')!;

  onDragOver = (event: Event) => {
    let e = event as DragEvent;
    if (!e.dataTransfer?.types.includes(DRAG_TYPE)) return;
    e.preventDefault();
    e.dataTransfer.dropEffect = 'copy';
    this.args.editor.hover(this.toSlide(this.areaOf(e.currentTarget), e));
  };
  onDragLeave = (event: Event) => {
    let to = (event as DragEvent).relatedTarget as Node | null;
    // passing over a tile is not leaving the slide
    if (!this.areaOf(event.currentTarget).contains(to)) {
      this.args.editor.hover(null);
    }
  };
  onDrop = (event: Event) => {
    let e = event as DragEvent;
    let id = e.dataTransfer?.getData(DRAG_TYPE);
    if (!id) return;
    e.preventDefault();
    this.args.editor.add(id, this.toSlide(this.areaOf(e.currentTarget), e));
  };

  deselect = (event: Event) => {
    if (event.target === event.currentTarget && !this.dragging) {
      this.args.editor.select(null);
    }
  };
  start = (i: number, sides: string, event: Event) => {
    let e = event as PointerEvent;
    if (e.button !== 0) return;
    e.stopPropagation();
    if (this.dragging) return;
    let tile = e.currentTarget as HTMLElement;
    let { editor } = this.args;
    if (editor.selected !== i) editor.select(i);
    let at = this.toSlide(this.areaOf(e.currentTarget), e);
    this.grab = {
      tile,
      pointer: e.pointerId,
      sides,
      px: at.x,
      py: at.y,
      box: editor.boxAt(i),
    };
    tile.setPointerCapture(e.pointerId);
  };
  drag = (event: Event) => {
    if (!this.grab || !this.holds(event)) return;
    event.stopPropagation();
    let { sides, px, py, box } = this.grab;
    let at = this.toSlide(
      this.areaOf(event.currentTarget),
      event as PointerEvent,
    );
    let dx = at.x - px;
    let dy = at.y - py;
    this.args.editor.draft = sides
      ? stretch(box, sides, dx, dy)
      : settle({ ...box, x: box.x + dx, y: box.y + dy });
  };
  drop = (i: number, event: Event) => {
    if (!this.holds(event)) return;
    event.stopPropagation();
    this.grab = undefined;
    let { editor } = this.args;
    if (editor.draft) editor.place(i, editor.draft);
  };
  cancel = (event: Event) => {
    if (!this.holds(event)) return;
    this.grab = undefined;
    this.args.editor.draft = null;
  };

  onKey = (i: number, event: Event) => {
    let e = event as KeyboardEvent;
    let { editor } = this.args;
    let step = 2 * GRID;
    let move: Record<string, [number, number]> = {
      ArrowLeft: [-step, 0],
      ArrowRight: [step, 0],
      ArrowUp: [0, -step],
      ArrowDown: [0, step],
    };
    let by = move[e.key];
    if (by) {
      let b = editor.boxAt(i);
      editor.place(
        i,
        e.shiftKey
          ? { ...b, width: b.width + by[0], height: b.height + by[1] }
          : { ...b, x: b.x + by[0], y: b.y + by[1] },
      );
    } else if (e.key === 'Delete' || e.key === 'Backspace') {
      editor.remove(i);
    } else if (e.key === 'Escape') {
      editor.select(null);
    } else {
      return;
    }
    // the deck pages on the arrows, and the host closes the card on Escape
    e.preventDefault();
    e.stopPropagation();
  };

  <template>
    {{! a tile is moved with the pointer or the arrow keys, so it takes focus }}
    {{! template-lint-disable no-invalid-interactive no-pointer-down-event-binding }}
    <SlideArea
      class='layer {{if @editor.landing "over"}}'
      data-slide-arrange
      {{on 'dragover' this.onDragOver}}
      {{on 'dragleave' this.onDragLeave}}
      {{on 'drop' this.onDrop}}
      {{on 'pointerdown' this.deselect}}
    >
      {{#each @editor.tiles as |tile i|}}
        {{#let (@editor.boxAt i) (eq i @editor.selected) as |box selected|}}
          <div
            class='tile {{if selected "selected"}}'
            style={{boxStyle box}}
            role='group'
            tabindex='0'
            aria-label='{{if
              tile.card
              tile.card.cardTitle
              "Missing card"
            }}, {{box.width}} by {{box.height}}'
            data-slide-arrange-tile={{i}}
            {{focusWhen selected}}
            {{on 'pointerdown' (fn this.start i '')}}
            {{on 'pointermove' this.drag}}
            {{on 'pointerup' (fn this.drop i)}}
            {{on 'pointercancel' this.cancel}}
            {{on 'keydown' (fn this.onKey i)}}
          >
            {{#if tile.card}}
              <div class='content' inert>
                {{#let (getComponent tile.card) as |TileCard|}}
                  <TileCard @format='fitted' class='tile-card' />
                {{/let}}
              </div>
            {{else}}
              <p class='missing'>This card is loading, or can’t be found.</p>
            {{/if}}
            {{#each HANDLES as |sides|}}
              <span
                class='handle {{sides}}'
                aria-hidden='true'
                data-slide-arrange-handle={{sides}}
                {{on 'pointerdown' (fn this.start i sides)}}
                {{on 'pointermove' this.drag}}
                {{on 'pointerup' (fn this.drop i)}}
                {{on 'pointercancel' this.cancel}}
              ></span>
            {{/each}}
          </div>
        {{/let}}
      {{/each}}
      {{#if @editor.landing}}
        <div class='landing' style={{boxStyle @editor.landing}} inert>
          {{#if @editor.carried}}
            {{#let (getComponent @editor.carried) as |CarriedCard|}}
              <CarriedCard @format='fitted' class='tile-card' />
            {{/let}}
          {{/if}}
        </div>
      {{/if}}
    </SlideArea>
    <style scoped>
      .layer {
        pointer-events: auto;
        outline: 2px dashed var(--border);
        outline-offset: -2px;
      }
      .layer.over {
        outline-color: var(--ring);
      }
      .tile {
        position: absolute;
        cursor: move;
        touch-action: none;
        user-select: none;
      }
      .tile:hover {
        outline: 2px solid var(--border);
      }
      .tile.selected,
      .tile:focus-visible {
        z-index: 1;
        outline: 3px solid var(--ring);
        outline-offset: 2px;
      }
      .content,
      .tile-card {
        width: 100%;
        height: 100%;
      }
      .missing {
        display: grid;
        place-items: center;
        height: 100%;
        background-color: var(--muted);
        color: var(--muted-foreground);
        text-align: center;
      }
      /* centred on the side or corner it pulls */
      .handle {
        --_handle: 1.5rem;
        position: absolute;
        left: 50%;
        top: 50%;
        width: var(--_handle);
        height: var(--_handle);
        transform: translate(-50%, -50%);
        touch-action: none;
      }
      .n,
      .s {
        width: 100%;
        cursor: ns-resize;
      }
      .e,
      .w {
        height: 100%;
        cursor: ew-resize;
      }
      .n,
      .nw,
      .ne {
        top: 0;
      }
      .s,
      .sw,
      .se {
        top: 100%;
      }
      .w,
      .nw,
      .sw {
        left: 0;
      }
      .e,
      .ne,
      .se {
        left: 100%;
      }
      .nw,
      .ne,
      .se,
      .sw {
        border: 3px solid var(--background);
        border-radius: 50%;
        background-color: var(--ring);
        opacity: 0;
      }
      .nw,
      .se {
        cursor: nwse-resize;
      }
      .ne,
      .sw {
        cursor: nesw-resize;
      }
      .tile:hover .handle,
      .tile.selected .handle {
        opacity: 1;
      }
      .landing {
        position: absolute;
        z-index: 2;
        outline: 3px dashed var(--ring);
        outline-offset: 2px;
        border-radius: var(--radius);
        /* the drop goes to the slide, not to the card shown on the way */
        pointer-events: none;
      }
    </style>
  </template>
}

// Beside the slide while arranging: the cards to drag from.
export class CardPalette extends GlimmerComponent<{
  Args: {
    editor: TileEditor;
    context: CardContext | undefined;
    realm: string | undefined;
    consumingRealm: URL | undefined;
  };
}> {
  @tracked search = '';

  get query(): SearchEntryWireQuery | undefined {
    if (!this.args.realm) return undefined;
    let words = this.search.trim();
    return {
      ...searchEntryWireQueryFromQuery({
        filter: {
          every: [
            { type: baseCardRef },
            { not: { type: codeRef(here, './slide', 'Slide') } },
            { not: { type: specRef } },
            ...(words
              ? [{ on: baseCardRef, contains: { cardTitle: words } }]
              : []),
          ],
        },
        sort: [{ by: 'lastModified', direction: 'desc' }],
        page: { size: 30 },
      }),
      realms: [this.args.realm],
    };
  }

  setSearch = (value: string) => {
    this.search = value;
  };
  browse = async () => {
    let id = await chooseCard(
      { filter: { type: baseCardRef } },
      { consumingRealm: this.args.consumingRealm },
    );
    if (id) await this.args.editor.add(id);
  };
  onDragStart = (id: string, event: Event) => {
    let e = event as DragEvent;
    e.dataTransfer?.setData(DRAG_TYPE, id);
    if (e.dataTransfer) e.dataTransfer.effectAllowed = 'copy';
    this.args.editor.lift(id);
  };
  add = (id: string) => this.args.editor.add(id);
  // the deck pages on space and the arrows; here they work the controls
  keepKeys = (event: Event) => {
    if ((event as KeyboardEvent).key !== 'Escape') event.stopPropagation();
  };

  <template>
    {{! the li is only a drag source; its button does the same by keyboard }}
    {{! template-lint-disable no-invalid-interactive }}
    <aside
      class='palette'
      aria-label='Arrange cards on the slide'
      data-slide-palette
      {{on 'keydown' this.keepKeys}}
    >
      <header class='head'>
        <h3>Arrange</h3>
        <IconButton
          @label='Finish arranging'
          @icon={{XIcon}}
          @size='s'
          @appearance='plain'
          {{on 'click' @editor.stop}}
        />
      </header>
      {{#if @editor.refusal}}
        <p class='note'>{{@editor.refusal}}</p>
      {{else}}
        <p class='note'>Drag a card onto the slide. Drag a tile to move it, or
          any edge or corner to resize it. Arrows move, Shift + arrows resize.</p>
        {{#if @editor.selectedTile}}
          <div class='selected'>
            <Button
              @size='s'
              @tone='danger'
              @appearance='outlined'
              {{on 'click' @editor.removeSelected}}
            ><TrashIcon width='14' height='14' aria-hidden='true' />
              Take off the slide</Button>
          </div>
        {{/if}}
        <div class='find'>
          <Input
            @value={{this.search}}
            @type='search'
            @placeholder='Search cards'
            @onInput={{this.setSearch}}
            aria-label='Search cards in this workspace'
          />
          <Button
            @size='s'
            @tone='neutral'
            @appearance='outlined'
            {{on 'click' this.browse}}
          >Other workspaces…</Button>
        </div>
        {{#if @editor.problem}}
          <p class='note' role='alert'>{{@editor.problem}}</p>
        {{/if}}
        <div class='results'>
          {{#if @context.searchResultsComponent}}
            <@context.searchResultsComponent
              @query={{this.query}}
              @mode='none'
              @overlays={{false}}
              as |results|
            >
              <ul class='cards'>
                {{#each results.entries key='id' as |entry|}}
                  {{#unless entry.isError}}
                    <li
                      class='card'
                      draggable='true'
                      data-slide-palette-card={{entry.id}}
                      {{on 'dragstart' (fn this.onDragStart entry.id)}}
                    >
                      <div class='preview' inert>
                        <entry.component class='preview-card' />
                      </div>
                      <IconButton
                        @label='Add to the slide'
                        @icon={{PlusIcon}}
                        @size='s'
                        {{on 'click' (fn this.add entry.id)}}
                      />
                    </li>
                  {{/unless}}
                {{else}}
                  <li class='note'>{{if
                      results.isLoading
                      'Loading cards…'
                      'No cards match.'
                    }}</li>
                {{/each}}
              </ul>
            </@context.searchResultsComponent>
          {{/if}}
        </div>
      {{/if}}
    </aside>
    <style scoped>
      .palette {
        --_palette-width: 17rem;
        flex: 0 0 var(--_palette-width);
        display: flex;
        flex-direction: column;
        min-height: 0;
        overflow-y: auto;
        border-left: 1px solid var(--border);
        background-color: var(--card);
        color: var(--card-foreground);
      }
      .head {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      h3 {
        font-size: var(--boxel-font-size);
        font-weight: 700;
      }
      .selected {
        display: grid;
        padding: 0 var(--boxel-sp-sm) var(--boxel-sp-xs);
      }
      .find {
        display: grid;
        gap: var(--boxel-sp-xs);
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
      }
      .results {
        padding: var(--boxel-sp-4xs) var(--boxel-sp-sm) var(--boxel-sp-sm);
      }
      .cards {
        display: grid;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: 0;
        list-style: none;
      }
      .card {
        display: grid;
        grid-template-columns: minmax(0, 1fr) auto;
        align-items: center;
        gap: var(--boxel-sp-4xs);
        cursor: grab;
      }
      /* a Double Strip, the size every fitted card has a view for */
      .preview {
        height: 4.0625rem;
      }
      .preview-card {
        width: 100%;
        height: 100%;
      }
      .note {
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-xs);
      }
    </style>
  </template>
}
