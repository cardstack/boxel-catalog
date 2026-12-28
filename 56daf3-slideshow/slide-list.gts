import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import type { CardDef } from '@cardstack/base/card-api';
import { eq } from '@cardstack/boxel-ui/helpers';
import ChevronUpIcon from '@cardstack/boxel-icons/chevron-up';
import ChevronDownIcon from '@cardstack/boxel-icons/chevron-down';
import TrashIcon from '@cardstack/boxel-icons/trash-2';
import EyeIcon from '@cardstack/boxel-icons/eye';
import EyeOffIcon from '@cardstack/boxel-icons/eye-off';
import XIcon from '@cardstack/boxel-icons/x';
import { inc } from './stage';
import { getComponent } from './tiles';

const dec = (i: number) => i - 1;
const isLast = (i: number, n: number) => i >= n - 1;
const TRANSITIONS = ['fade', 'cut', 'push'];

interface Signature {
  Args: {
    slides: CardDef[];
    index: number;
    // left and bottom are the editing strip; grid is the chooser over the stage
    layout: 'left' | 'bottom' | 'grid';
    canArrange: boolean;
    go: (i: number) => void;
    move: (from: number, to: number) => void;
    remove: (i: number) => void;
    isSkipped: (i: number) => boolean;
    toggleSkip: (i: number) => void;
    // the slide's own transition, '' when it follows the look
    overrideOf: (i: number) => string;
    setTransition: (i: number, value: string) => void;
    close?: () => void;
  };
}

// Every slide as a thumbnail: pick one to go there, drag (or Alt + ↑ ↓) to
// reorder, skip one while presenting, set its transition, or take it out of
// the deck. The same list is the strip beside the stage and the grid over it.
export class SlideList extends GlimmerComponent<Signature> {
  @tracked dragFrom: number | null = null;
  @tracked dropAt: number | null = null;

  get isGrid() {
    return this.args.layout === 'grid';
  }

  close = () => this.args.close?.();
  pick = (i: number) => {
    this.args.go(i);
    if (this.isGrid) this.args.close?.();
  };
  onTransition = (i: number, event: Event) => {
    this.args.setTransition(i, (event.target as HTMLSelectElement).value);
  };
  onDragStart = (i: number, event: Event) => {
    let e = event as DragEvent;
    this.dragFrom = i;
    e.dataTransfer?.setData('text/plain', String(i));
    if (e.dataTransfer) e.dataTransfer.effectAllowed = 'move';
  };
  onDragOver = (i: number, event: Event) => {
    if (this.dragFrom === null) return;
    event.preventDefault();
    this.dropAt = i;
  };
  onDrop = (i: number, event: Event) => {
    event.preventDefault();
    if (this.dragFrom !== null) this.args.move(this.dragFrom, i);
    this.dragFrom = this.dropAt = null;
  };
  onDragEnd = () => {
    this.dragFrom = this.dropAt = null;
  };
  onItemKey = (i: number, event: Event) => {
    let e = event as KeyboardEvent;
    let keys = this.isGrid
      ? ['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight']
      : ['ArrowUp', 'ArrowDown'];
    if (!e.altKey || !keys.includes(e.key)) return;
    e.preventDefault();
    e.stopPropagation();
    let back = e.key === 'ArrowUp' || e.key === 'ArrowLeft';
    this.args.move(i, back ? i - 1 : i + 1);
  };

  <template>
    {{! the li takes drag and Alt+arrow keys; its button is the control }}
    {{! template-lint-disable no-invalid-interactive }}
    <aside
      class='list layout-{{@layout}}'
      aria-label={{if this.isGrid 'All slides' 'Slides'}}
      data-slideshow-panel
    >
      {{#if this.isGrid}}
        <header class='grid-head'>
          <span>All slides · pick one to go there · G or Esc to close</span>
          <button
            type='button'
            class='icon-btn'
            aria-label='Close the slide grid'
            {{on 'click' this.close}}
          ><XIcon width='16' height='16' /></button>
        </header>
      {{/if}}
      <ol class='items'>
        {{#each @slides as |slide i|}}
          <li
            class='item
              {{if (eq i @index) "current"}}
              {{if (eq i this.dropAt) "drop"}}
              {{if (eq i this.dragFrom) "dragging"}}
              {{if (@isSkipped i) "skipped"}}'
            draggable={{if @canArrange 'true' 'false'}}
            {{on 'dragstart' (fn this.onDragStart i)}}
            {{on 'dragover' (fn this.onDragOver i)}}
            {{on 'drop' (fn this.onDrop i)}}
            {{on 'dragend' this.onDragEnd}}
            {{on 'keydown' (fn this.onItemKey i)}}
          >
            <button
              type='button'
              class='thumb'
              aria-label='Go to slide {{inc i}}{{if
                (@isSkipped i)
                " (skipped)"
              }}'
              aria-current={{if (eq i @index) 'step'}}
              {{on 'click' (fn this.pick i)}}
            >
              <span class='num'>{{inc i}}</span>
              <span class='tile' inert>
                {{#if slide}}
                  {{#let (getComponent slide) as |Tile|}}
                    <Tile @format='fitted' />
                  {{/let}}
                {{/if}}
              </span>
            </button>
            {{#if @canArrange}}
              <span class='tools'>
                <button
                  type='button'
                  class='icon-btn'
                  aria-pressed={{if (@isSkipped i) 'true' 'false'}}
                  aria-label={{if
                    (@isSkipped i)
                    'Show slide when presenting'
                    'Skip slide when presenting'
                  }}
                  title={{if
                    (@isSkipped i)
                    'Skipped when presenting'
                    'Skip when presenting'
                  }}
                  {{on 'click' (fn @toggleSkip i)}}
                >
                  {{#if (@isSkipped i)}}
                    <EyeOffIcon width='14' height='14' />
                  {{else}}
                    <EyeIcon width='14' height='14' />
                  {{/if}}
                </button>
                <select
                  class='transition'
                  aria-label='Transition into slide {{inc i}}'
                  title='Transition into this slide'
                  {{on 'change' (fn this.onTransition i)}}
                >
                  <option
                    value=''
                    selected={{eq (@overrideOf i) ''}}
                  >Look</option>
                  {{#each TRANSITIONS as |t|}}
                    <option
                      value={{t}}
                      selected={{eq (@overrideOf i) t}}
                    >{{t}}</option>
                  {{/each}}
                </select>
                <span class='spacer'></span>
                <button
                  type='button'
                  class='icon-btn move'
                  aria-label='Move slide {{inc i}} earlier'
                  disabled={{eq i 0}}
                  {{on 'click' (fn @move i (dec i))}}
                ><ChevronUpIcon width='14' height='14' /></button>
                <button
                  type='button'
                  class='icon-btn move'
                  aria-label='Move slide {{inc i}} later'
                  disabled={{isLast i @slides.length}}
                  {{on 'click' (fn @move i (inc i))}}
                ><ChevronDownIcon width='14' height='14' /></button>
                <button
                  type='button'
                  class='icon-btn remove-btn'
                  aria-label='Remove slide {{inc i}} from the deck'
                  title='Remove from the deck (the slide card is kept)'
                  {{on 'click' (fn @remove i)}}
                ><TrashIcon width='14' height='14' /></button>
              </span>
            {{/if}}
          </li>
        {{/each}}
      </ol>
      {{#if @canArrange}}
        <p class='hint'>Drag a slide, or Alt + arrows, to reorder. The eye skips
          a slide when presenting. The bin takes a slide out of this deck; its
          card is kept.</p>
      {{/if}}
    </aside>

    <style scoped>
      .list {
        flex: 0 0 13rem;
        display: flex;
        flex-direction: column;
        min-height: 0;
        border-right: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
        background: var(--card, var(--boxel-light));
        color: var(--card-foreground, inherit);
        backdrop-filter: var(--slideshow-glass-blur, none);
      }
      .items {
        flex: 1;
        min-height: 0;
        overflow-y: auto;
        display: grid;
        align-content: start;
        gap: var(--boxel-sp-xs);
        margin: 0;
        padding: var(--boxel-sp-sm);
        list-style: none;
      }
      .item {
        position: relative;
        border-radius: var(--radius, var(--boxel-border-radius));
      }
      .item[draggable='true'] {
        cursor: grab;
      }
      .item.dragging {
        opacity: 0.4;
      }
      .item.drop::before {
        content: '';
        position: absolute;
        inset: calc(var(--boxel-sp-5xs) * -1) 0 auto;
        height: 3px;
        border-radius: 999px;
        background: var(--primary, var(--boxel-highlight));
      }
      .thumb {
        display: grid;
        grid-template-columns: 1.25rem 1fr;
        align-items: start;
        gap: var(--boxel-sp-4xs);
        width: 100%;
        padding: 0;
        border: 0;
        background: none;
        color: inherit;
        font: inherit;
        text-align: left;
        cursor: pointer;
      }
      .thumb:focus-visible {
        outline: 2px solid var(--ring, var(--boxel-highlight));
        outline-offset: 2px;
      }
      .num {
        font-size: var(--boxel-font-size-xs);
        font-variant-numeric: tabular-nums;
        color: var(--muted-foreground, var(--boxel-450));
        text-align: right;
      }
      .tile {
        display: block;
        aspect-ratio: 16 / 10;
        overflow: hidden;
        border: 1px solid var(--border, var(--boxel-border-color));
        border-radius: var(--radius, var(--boxel-border-radius));
        background: var(--background, var(--boxel-light));
        pointer-events: none;
      }
      .tile > :deep(*) {
        height: 100%;
      }
      .current .tile {
        border-color: var(--primary, var(--boxel-highlight));
        box-shadow: 0 0 0 2px var(--primary, var(--boxel-highlight));
      }
      .current .num {
        color: var(--foreground, var(--boxel-dark));
        font-weight: 700;
      }
      /* a skipped slide stays in the list, dimmed and struck through */
      .skipped .tile {
        opacity: 0.4;
      }
      .skipped .num {
        text-decoration: line-through;
      }
      /* always visible under the tile, so the tools are found without
         hovering */
      .tools {
        display: flex;
        align-items: center;
        gap: var(--boxel-sp-5xs);
        margin: var(--boxel-sp-5xs) 0 0 calc(1.25rem + var(--boxel-sp-4xs));
      }
      .spacer {
        flex: 1;
      }
      .icon-btn {
        flex-shrink: 0;
        display: grid;
        place-items: center;
        width: 1.5rem;
        height: 1.5rem;
        padding: 0;
        border: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
        border-radius: 999px;
        background: var(--card, var(--boxel-light));
        color: var(--card-foreground, var(--boxel-dark));
        cursor: pointer;
      }
      .icon-btn:disabled {
        opacity: 0.35;
        cursor: default;
      }
      .icon-btn[aria-pressed='true'] {
        border-color: var(--primary, var(--boxel-dark));
        color: var(--primary, var(--boxel-dark));
      }
      .icon-btn:focus-visible,
      .transition:focus-visible {
        outline: 2px solid var(--ring, var(--boxel-highlight));
        outline-offset: 2px;
      }
      .remove-btn:hover,
      .remove-btn:focus-visible {
        color: var(--destructive, var(--boxel-danger));
      }
      .transition {
        min-width: 0;
        height: 1.5rem;
        padding: 0 var(--boxel-sp-5xs);
        border: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
        border-radius: var(--radius, var(--boxel-border-radius));
        background: var(--card, var(--boxel-light));
        color: var(--card-foreground, var(--boxel-dark));
        font: inherit;
        font-size: var(--boxel-font-size-xs);
      }
      .hint {
        margin: 0;
        padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        border-top: 1px solid var(--border, var(--boxel-border-color));
        font-size: var(--boxel-font-size-xs);
        color: var(--muted-foreground, var(--boxel-450));
      }

      /* along the bottom: one row that scrolls sideways, no transition menu */
      .layout-bottom {
        flex: 0 0 auto;
        border-right: 0;
        border-top: 1px solid
          var(--slideshow-rim, var(--border, var(--boxel-border-color)));
      }
      .layout-bottom .items {
        grid-auto-flow: column;
        grid-auto-columns: 9rem;
        overflow-x: auto;
        overflow-y: hidden;
      }
      .layout-bottom .hint,
      .layout-bottom .transition {
        display: none;
      }
      .layout-bottom .tools {
        margin-left: 0;
      }
      /* in a row, earlier is left and later is right */
      .layout-bottom .move :deep(svg),
      .layout-grid .move :deep(svg) {
        rotate: -90deg;
      }

      /* the grid: every slide at once, over the stage */
      .layout-grid {
        position: absolute;
        inset: 0;
        z-index: 5;
        border-right: 0;
      }
      .layout-grid .items {
        grid-template-columns: repeat(auto-fill, minmax(14rem, 1fr));
        gap: var(--boxel-sp);
        padding: var(--boxel-sp-lg);
      }
      .grid-head {
        display: flex;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-sm);
        padding: var(--boxel-sp-sm) var(--boxel-sp-lg);
        border-bottom: 1px solid var(--border, var(--boxel-border-color));
        font-size: var(--boxel-font-size-sm);
        color: var(--muted-foreground, var(--boxel-450));
      }
    </style>
  </template>
}
