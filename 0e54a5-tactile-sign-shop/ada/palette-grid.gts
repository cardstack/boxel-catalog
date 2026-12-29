import type { TemplateOnlyComponent } from '@ember/component/template-only';
import { fn } from '@ember/helper';
import { Toggle } from '@cardstack/pretui/components/toggle';
import { SwatchChip } from '@cardstack/pretui/components/swatch-chip';
import type { Palette } from './templates';

// The filament pairs we print with (PALETTES), as the sign pages and Make
// your own show them: the sign color with its letter color on it, by name.
// `active` marks the pair on the sign; picking one calls @onPick with its id.

export type PaletteChoice = Palette & { active: boolean };

interface Signature {
  Args: {
    palettes: PaletteChoice[];
    onPick: (id: string) => void;
    label?: string;
  };
}

export const PaletteGrid: TemplateOnlyComponent<Signature> = <template>
  <div
    class='palette-grid'
    role='group'
    aria-label={{if @label @label 'Colors'}}
  >
    {{#each @palettes key='id' as |p|}}
      <Toggle
        class='palette-chip'
        @appearance='plain'
        @pressedAppearance='outlined'
        @pressed={{p.active}}
        @onPressedChange={{fn @onPick p.id}}
        title={{p.label}}
      >
        <span class='palette-swatch'>
          {{! product colors: printed plastic, the same in light and dark }}
          <SwatchChip @color={{p.backingColor}} @shape='square' @size={{26}} />
          <SwatchChip @color={{p.raisedColor}} @size={{11}} />
        </span>
        <span class='palette-name'>{{p.label}}</span>
      </Toggle>
    {{/each}}
  </div>
  <style scoped>
    .palette-grid {
      display: grid;
      grid-template-columns: repeat(auto-fill, minmax(min(100%, 10rem), 1fr));
      gap: var(--boxel-sp-4xs);
    }
    .palette-chip {
      --pretui-button-px: var(--boxel-sp-xs);
      width: 100%;
      min-width: 0;
      justify-content: flex-start;
      white-space: normal;
      text-align: start;
    }
    .palette-swatch {
      display: grid;
      flex: none;
      place-items: center;
    }
    .palette-swatch > * {
      grid-area: 1 / 1;
    }
    .palette-name {
      min-width: 0;
      line-height: 1.2;
    }
  </style>
</template>;
