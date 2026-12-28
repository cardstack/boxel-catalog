import GlimmerComponent from '@glimmer/component';
import { array } from '@ember/helper';

// ts-ignore, not ts-expect-error: the catalog type check can't find Choreo
// until boxel lists it as a dependency there, and must keep passing after.
// @ts-ignore the host provides this module
import { Choreo } from '@cardstack/choreo';

// The host's own motion timing (its ai-assistant/motion/tokens.ts), which cards
// can't import. Seconds.
const MOVE = 0.28;
const EXIT = 0.18;
const EASE = [0.2, 0.8, 0.2, 1];
const EASE_IN = [0.4, 0, 1, 1];
// A long frame slows the tiles down instead of making them skip ahead.
const MAX_FRAME_STEP = 20;

// The parts of a Choreo sprite read here, until its types resolve.
interface Tile {
  // Where the tile was painted before the change. A tile that just arrived has none.
  initial?: { page: { y: number; height: number } };
  // How far the change moved it within the grid.
  delta?: { x: number; y: number };
}

// Few tiles fit on a screen, so a new order brings most of them in from far
// outside it. Those fade in where they land, because flying them in would only
// be a blur. A tile that was already in view glides.
const wasInView = ({ initial }: Tile) =>
  Boolean(
    initial &&
    initial.page.y < window.innerHeight &&
    initial.page.y + initial.page.height > 0,
  );
const slideX = (tile: Tile) =>
  wasInView(tile) ? [-(tile.delta?.x ?? 0), 0] : [0, 0];
const slideY = (tile: Tile) =>
  wasInView(tile) ? [-(tile.delta?.y ?? 0), 0] : [0, 0];
// Not from 0: a new order can replace every tile on screen at once, and the grid
// would blink empty.
const fadeIn = (tile: Tile) => (wasInView(tile) ? [1, 1] : [0.35, 1]);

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
