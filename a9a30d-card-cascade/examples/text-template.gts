// Text Template: up to four values in, one sentence out. Write the template
// with {a} {b} {c} {d} where the values go.
import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import BracesIcon from '@cardstack/boxel-icons/braces';

export function fillTemplate(
  template: string | undefined,
  values: Record<string, string | undefined>,
) {
  return (template ?? '').replace(
    /\{([abcd])\}/g,
    (_m, k: string) => values[k] ?? '',
  );
}

class TemplateView extends Component<typeof TextTemplate> {
  <template>
    <article class='tpl'>
      <p class='kicker'>Text template</p>
      <p class='src'>{{if
          @model.template
          @model.template
          'Write a template with {a} {b} {c} {d}'
        }}</p>
      <p class='arrow' aria-hidden='true'>↓</p>
      <p class='out'>{{if @model.text @model.text '—'}}</p>
    </article>
    <style scoped>
      .tpl {
        height: 100%;
        box-sizing: border-box;
        padding: 14px 16px;
        background: #fff8e8;
        color: #2b2210;
        font-family: var(--font-sans, 'Inter', system-ui, sans-serif);
      }
      .kicker {
        margin: 0 0 6px;
        font-size: 11px;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: #9a7b33;
      }
      .src {
        margin: 0;
        font-family: 'SF Mono', Menlo, monospace;
        font-size: 12px;
        color: #7a6534;
        white-space: pre-wrap;
      }
      .arrow {
        margin: 2px 0;
        color: #c9a957;
      }
      .out {
        margin: 0;
        font-size: 15px;
        font-weight: 700;
        line-height: 1.35;
        white-space: pre-wrap;
      }
    </style>
  </template>
}

export class TextTemplate extends CardDef {
  static displayName = 'Text Template';
  static icon = BracesIcon;

  @field a = contains(StringField);
  @field b = contains(StringField);
  @field c = contains(StringField);
  @field d = contains(StringField);
  @field template = contains(TextAreaField);
  @field text = contains(StringField, {
    computeVia: function (this: TextTemplate) {
      return fillTemplate(this.template, {
        a: this.a,
        b: this.b,
        c: this.c,
        d: this.d,
      });
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function () {
      return 'Text Template';
    },
  });

  static isolated = TemplateView;
  static embedded = TemplateView;
  static fitted = TemplateView;
}
