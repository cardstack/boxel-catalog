import GlimmerComponent from '@glimmer/component';

import { Choreo, type Sprite } from '@cardstack/choreo';

// The host's own motion timing (its ai-assistant/motion/tokens.ts), which cards
// can't import. Seconds.
const MOVE = 0.28;
const EASE = [0.2, 0.8, 0.2, 1];
// A long frame slows the tiles down instead of making them skip ahead.
const MAX_FRAME_STEP = 20;

// Few tiles fit on a screen, so a new order brings most of them in from far
// outside it. Those land at once, because flying them in would only be a blur. A
// tile that was already in view glides.
const wasInView = ({ initial }: Sprite) =>
  Boolean(
    initial &&
    initial.page.y < window.innerHeight &&
    initial.page.y + initial.page.height > 0,
  );
// How far the change moved a tile within the grid. Leaving Showcase also moves
// the whole grid, up by the height of the hero, and the tiles don't show that.
const slide = (tile: Sprite, axis: 'x' | 'y') =>
  wasInView(tile) && tile.initial && tile.final
    ? [tile.initial.context[axis] - tile.final.context[axis], 0]
    : [0, 0];
const slideX = (tile: Sprite) => slide(tile, 'x');
const slideY = (tile: Sprite) => slide(tile, 'y');

interface Signature {
  Args: {
    // Lands changes at once, with no motion.
    still?: boolean;
  };
  Blocks: { default: [] };
  Element: HTMLDivElement;
}

// Animates a grid whose tiles carry `{{motion id=… role='tile'}}`. Nothing waits
// on it, and tiles outside the window take no part. Tiles that arrive or leave do
// so at once: a new order can replace every tile on screen, and fading them all
// together reads as a flash. When the reader prefers reduced motion, every tile
// lands at once.
export class GridMotion extends GlimmerComponent<Signature> {
  <template>
    <Choreo
      @idle={{@still}}
      @maxFrameStep={{MAX_FRAME_STEP}}
      ...attributes
      as |c|
    >
      {{yield}}
      <c.Tween
        @of={{c.onstage (c.moved 'tile')}}
        @x={{slideX}}
        @y={{slideY}}
        @duration={{MOVE}}
        @ease={{EASE}}
      />
    </Choreo>
  </template>
}
