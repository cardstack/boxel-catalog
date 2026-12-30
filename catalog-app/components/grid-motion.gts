import GlimmerComponent from '@glimmer/component';
import { array } from '@ember/helper';

import { Choreo, type Sprite } from '@cardstack/choreo';

// The host's own motion timing (its ai-assistant/motion/tokens.ts), which cards
// can't import. Seconds.
const MOVE = 0.28;
const EXIT = 0.18;
const EASE = [0.2, 0.8, 0.2, 1];
const EASE_IN = [0.4, 0, 1, 1];
// A long frame slows the tiles down instead of making them skip ahead.
const MAX_FRAME_STEP = 20;

// Few tiles fit on a screen, so a new order brings most of them in from far
// outside it. Those fade in where they land, because flying them in would only
// be a blur. A tile that was already in view glides.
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
// Starts most of the way there: a new order can replace every tile on screen at
// once, and from a low opacity the whole grid blinks. A tile already in view may
// still be fading in from an earlier change, so it carries on from the opacity it
// has.
const fadeIn = (tile: Sprite) => (wasInView(tile) ? 1 : [0.7, 1]);

interface Signature {
  Args: {
    // Lands changes at once, with no motion.
    still?: boolean;
  };
  Blocks: { default: [] };
  Element: HTMLDivElement;
}

// Animates a grid whose tiles carry `{{motion id=… role='tile'}}`. Nothing waits
// on it, and tiles outside the window take no part. When the reader prefers
// reduced motion the tiles land at once and only the fades play.
export class GridMotion extends GlimmerComponent<Signature> {
  <template>
    <Choreo
      @idle={{@still}}
      @maxFrameStep={{MAX_FRAME_STEP}}
      ...attributes
      as |c|
    >
      {{yield}}
      <c.Parallel>
        <c.Tween
          @of={{c.onstage (c.removed 'tile')}}
          @opacity={{0}}
          @duration={{EXIT}}
          @ease={{EASE_IN}}
        />
        <c.Tween
          @of={{array
            (c.onstage (c.moved 'tile'))
            (c.onstage (c.inserted 'tile'))
          }}
          @x={{slideX}}
          @y={{slideY}}
          @opacity={{fadeIn}}
          @duration={{MOVE}}
          @ease={{EASE}}
        />
      </c.Parallel>
    </Choreo>
  </template>
}
