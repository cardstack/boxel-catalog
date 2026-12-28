import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { htmlSafe } from '@ember/template';
import { modifier } from 'ember-modifier';
import {
  Component,
  contains,
  field,
  type BaseDef,
} from '@cardstack/base/card-api';
import NumberField from '@cardstack/base/number';
import PositionedCardField from '@cardstack/base/positioned-card';
import LayoutDashboardIcon from '@cardstack/boxel-icons/layout-dashboard';

// Every tile is placed on a slide this big, and the whole area is scaled to
// the frame it shows in. A fitted card picks its view from its own size, so a
// fixed area is what keeps a tile on the view it was given: in the small
// editing frame, full screen, and in the PDF alike.
export const SLIDE_WIDTH = 1280;
export const SLIDE_HEIGHT = 800;

export interface Box {
  x: number;
  y: number;
  width: number;
  height: number;
}

// Renders a card in the given format; shared by every view of the deck.
export function getComponent(cardOrField: BaseDef) {
  return cardOrField.constructor.getComponent(cardOrField);
}

// A card placed on a slide, shown in its fitted format at this size. The
// coordinate is the top left corner, in slide units.
export class SlideTile extends PositionedCardField {
  static displayName = 'Slide Tile';
  static icon = LayoutDashboardIcon;
  @field width = contains(NumberField);
  @field height = contains(NumberField);

  static embedded = class Embedded extends Component<typeof SlideTile> {
    <template>
      <p>{{@model.card.cardTitle}}
        <small>{{@model.width}} × {{@model.height}}</small></p>
    </template>
  };
}

export const boxOf = (tile: SlideTile): Box => ({
  x: tile.coordinate?.x ?? 0,
  y: tile.coordinate?.y ?? 0,
  width: tile.width ?? 400,
  height: tile.height ?? 275,
});

export const boxStyle = (b: Box) =>
  htmlSafe(
    `left: ${b.x}px; top: ${b.y}px; width: ${b.width}px; height: ${b.height}px;`,
  );

const tileStyle = (tile: SlideTile) => boxStyle(boxOf(tile));

// Keeps --_slide-area-scale on an element at what makes a SLIDE_WIDTH by
// SLIDE_HEIGHT box fit the element around it.
export const scaleToFit = modifier((area: HTMLElement) => {
  let around = area.parentElement;
  if (!around) return;
  let fit = () => {
    let scale = Math.min(
      around.clientWidth / SLIDE_WIDTH,
      around.clientHeight / SLIDE_HEIGHT,
    );
    area.style.setProperty('--_slide-area-scale', String(scale));
  };
  fit();
  let watch = new ResizeObserver(fit);
  watch.observe(around);
  return () => watch.disconnect();
});

// The slide's area, scaled and centred in whatever positioned box it is put
// in. What goes inside is placed in slide units.
export const SlideArea: TemplateOnlyComponent<{
  Element: HTMLDivElement;
  Blocks: { default: [] };
}> = <template>
  <div class='around'>
    <div class='area' {{scaleToFit}} ...attributes>{{yield}}</div>
  </div>
  <style scoped>
    .around {
      position: absolute;
      inset: 0;
      overflow: hidden;
      /* the words under the tiles stay clickable between them */
      pointer-events: none;
    }
    /* slide units, not layout: these are SLIDE_WIDTH and SLIDE_HEIGHT */
    .area {
      position: absolute;
      left: 50%;
      top: 50%;
      width: 1280px;
      height: 800px;
      transform: translate(-50%, -50%) scale(var(--_slide-area-scale, 1));
    }
  </style>
</template>;

// The tiles of a slide as the audience sees them. While they are being
// arranged the editing layer draws them instead, so the deck hides these
// through --slide-tiles-visibility.
export const SlideTiles: TemplateOnlyComponent<{
  Args: { tiles: SlideTile[] };
}> = <template>
  <SlideArea class='tiles'>
    {{#each @tiles as |tile|}}
      {{#if tile.card}}
        <div class='tile' style={{tileStyle tile}} data-slide-tile>
          {{#let (getComponent tile.card) as |TileCard|}}
            <TileCard @format='fitted' class='tile-card' />
          {{/let}}
        </div>
      {{/if}}
    {{/each}}
  </SlideArea>
  <style scoped>
    .tiles {
      visibility: var(--slide-tiles-visibility, visible);
    }
    .tile {
      position: absolute;
      pointer-events: auto;
    }
    .tile-card {
      width: 100%;
      height: 100%;
    }
  </style>
</template>;
