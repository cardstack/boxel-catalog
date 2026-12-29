import Component from '@glimmer/component';
import { fn } from '@ember/helper';
import { on } from '@ember/modifier';
import { Button } from '@cardstack/pretui/components/button';
import { Field } from '@cardstack/pretui/components/field';
import { Input as TextInput } from '@cardstack/pretui/components/input';

// A sign's words, one field per line as they sit on the sign, the same on
// Make your own and the back office's change panel. A blank line is left off
// the sign. The block shows beside "Add a line" (a fit chip, say).

export const MAX_LINES = 3;

interface Signature {
  Args: { lines: string[]; onChange: (lines: string[]) => void; max?: number };
  Blocks: { default: [] };
}

export class WordLines extends Component<Signature> {
  get canAdd() {
    return this.args.lines.length < (this.args.max ?? MAX_LINES);
  }
  label = (i: number) => (i === 0 ? 'Line 1' : `Line ${i + 1}, optional`);
  set = (i: number, v: string) =>
    this.args.onChange(this.args.lines.map((l, j) => (j === i ? v : l)));
  add = () => this.args.onChange([...this.args.lines, '']);
  <template>
    <div class='word-lines'>
      {{#each @lines key='@index' as |line i|}}
        <Field @label={{this.label i}} @reserveMessage={{false}} as |id|>
          <TextInput
            @controlId={{id}}
            @value={{line}}
            @onInput={{fn this.set i}}
          />
        </Field>
      {{/each}}
      <div class='word-lines-row'>
        {{#if this.canAdd}}
          <Button @appearance='outlined' {{on 'click' this.add}}>Add a line</Button>
        {{/if}}
        {{yield}}
      </div>
    </div>
    <style scoped>
      /* the lines read as one group: tight between the fields and before the row */
      .word-lines {
        display: grid;
        gap: var(--boxel-sp-xs);
      }
      .word-lines-row {
        display: flex;
        flex-wrap: wrap;
        align-items: center;
        justify-content: space-between;
        gap: var(--boxel-sp-xs);
      }
    </style>
  </template>
}
