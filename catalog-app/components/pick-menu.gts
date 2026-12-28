import GlimmerComponent from '@glimmer/component';
import { on } from '@ember/modifier';
import type { ComponentLike } from '@glint/template';

import { Button } from '@cardstack/pretui/components/button';
import { Menu, type MenuSignature } from '@cardstack/pretui/components/menu';
import ChevronDownIcon from '@cardstack/boxel-icons/chevron-down';

interface PickMenuSignature {
  Args: {
    label: string;
    options: { value: string; label: string }[];
    value: string;
    onSelect: (value: string) => void;
    icon: ComponentLike<{ Element: SVGSVGElement }>;
    /** 'icon' shows the icon alone and keeps the choice in the name */
    display?: 'label' | 'icon';
  };
  Element: HTMLButtonElement;
}

// A dropdown that picks exactly one option and shows it on its trigger.
export default class PickMenu extends GlimmerComponent<PickMenuSignature> {
  get items(): MenuSignature['Args']['items'] {
    return this.args.options.map((option) => ({
      kind: 'radio' as const,
      group: this.args.label,
      label: option.label,
      checked: option.value === this.args.value,
      onSelect: () => this.args.onSelect(option.value),
    }));
  }

  get current() {
    return this.args.options.find((o) => o.value === this.args.value)?.label;
  }

  get name() {
    return `${this.args.label}: ${this.current}`;
  }

  <template>
    <Menu @items={{this.items}} @label={{@label}} @align='end'>
      <:trigger as |_open toggle|>
        <Button
          @tone='neutral'
          @appearance='outlined'
          @shape='pill'
          @display={{@display}}
          @icon={{@icon}}
          @label={{this.name}}
          class='pick-trigger'
          aria-label={{this.name}}
          {{on 'click' toggle}}
          ...attributes
        >
          {{this.current}}
          <ChevronDownIcon width='14' height='14' aria-hidden='true' />
        </Button>
      </:trigger>
    </Menu>

    <style scoped>
      /* The same edge as the filter chips beside it. */
      .pick-trigger {
        --pretui-button-edge: var(--border);
      }
    </style>
  </template>
}
