import GlimmerComponent from '@glimmer/component';
import { htmlSafe } from '@ember/template';
import { StringField } from '@cardstack/base/card-api';
import enumField from '@cardstack/base/enum';
import { stateColor, type Hue } from '@cardstack/catalog/components/state-pill';

interface DotOption {
  value: string;
  label: string;
}

interface DotAtomSignature {
  Args: { model?: string | null };
}

/**
 * The atom and embedded view of an enum field with these options: a 7px dot in
 * the value's hue plus its label (no pill), so a table cell can render the
 * field's own format.
 */
export function dotEnumView(
  options: DotOption[],
  hues: Record<string, Hue>,
): typeof StringField.atom {
  class DotAtom extends GlimmerComponent<DotAtomSignature> {
    get label(): string {
      let v = this.args.model;
      if (v == null || v === '') {
        return '—';
      }
      return options.find((o) => o.value === v)?.label ?? String(v);
    }
    get dotStyle() {
      let hue = this.args.model ? hues[this.args.model] : undefined;
      return htmlSafe(
        `background: ${hue ? stateColor(hue).ring : 'var(--muted-foreground)'}`,
      );
    }
    <template>
      <span class='dot-enum'><span
          class='dot'
          style={{this.dotStyle}}
          aria-hidden='true'
        ></span>{{this.label}}</span>
      <style scoped>
        @layer PretComponent {
          .dot-enum {
            display: inline-flex;
            align-items: center;
            gap: var(--boxel-sp-2xs);
            max-inline-size: 100%;
            font-weight: 600;
            white-space: nowrap;
            color: var(--foreground);
          }
          .dot {
            flex: none;
            inline-size: 0.4375rem;
            block-size: 0.4375rem;
            border-radius: 50%;
          }
        }
      </style>
    </template>
  }

  // DotAtom reads only @model; the field's format slots expect the full field args
  return DotAtom as unknown as typeof StringField.atom;
}

/**
 * Builds an enum field whose atom and embedded views are `dotEnumView`, for
 * realms whose cards already call it. Don't call it in a new definition: a
 * class that a function returns can't be read from its source, so every card
 * that holds one can only be indexed in a browser. Call `enumField` directly
 * and extend the result:
 *
 * ```ts
 * const TeamStatusEnum = enumField(StringField, {
 *   displayName: 'Team Status',
 *   options: TEAM_STATUS_OPTIONS,
 * });
 *
 * export class TeamStatusField extends TeamStatusEnum {
 *   static atom = dotEnumView(TEAM_STATUS_OPTIONS, TEAM_STATUS_HUES);
 *   static embedded = this.atom;
 * }
 * ```
 *
 * `displayName` is a string literal. The edit view is `enumField`'s dropdown.
 */
export function dotEnumField(
  config: { options: DotOption[]; displayName?: string },
  hues: Record<string, Hue>,
): typeof StringField {
  let Base = enumField(StringField, config);

  return class DotEnumField extends Base {
    static atom = dotEnumView(config.options, hues);
    static embedded = this.atom;
  };
}

export { DotLabel } from '../shared/compact-sheet';
