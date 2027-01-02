import { CardDef, Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import BooleanField from '@cardstack/base/boolean';
import TextAreaField from '@cardstack/base/text-area';
import { htmlSafe } from '@ember/template';
import InboxIcon from '@cardstack/boxel-icons/inbox';

// A sign someone designed on the public Tactile site and sent in. Visitors
// create these (the realm's policy opens `create` to them, written as the
// realm's acting user); nobody but the realm's own writers reads them.
class SubmissionView extends Component<typeof SignSubmission> {
  get lines() {
    return (this.args.model.tactileText ?? '')
      .split('\n')
      .map((l: string) => l.trim())
      .filter(Boolean);
  }
  get style() {
    let m = this.args.model;
    let ratio = Math.max(
      0.3,
      Math.min(3, (m.widthMm ?? 200) / Math.max(m.heightMm ?? 100, 1)),
    );
    return htmlSafe(
      `--bg: ${m.backingColor ?? '#1f2328'}; --ink: ${m.raisedColor ?? '#f4f1ea'}; --soft: ${m.inlayColor ?? '#c9c2b4'}; --ratio: ${ratio};`,
    );
  }
  <template>
    <article class='submission'>
      <div class='face' style={{this.style}}>
        <div class='text'>
          {{#each this.lines as |line|}}<span>{{line}}</span>{{/each}}
        </div>
        {{#if @model.brailleUnicode}}<div
            class='braille'
          >{{@model.brailleUnicode}}</div>{{/if}}
        {{#if @model.visualText}}<div
            class='visual'
          >{{@model.visualText}}</div>{{/if}}
      </div>
      <div class='meta'>
        <h2>{{if @model.cardTitle @model.cardTitle 'Sign'}}</h2>
        <p>
          {{@model.template}}
          ·
          {{@model.widthMm}}
          ×
          {{@model.heightMm}}
          mm
          {{#if @model.pictogram}}· pictogram {{@model.pictogram}}{{/if}}
          ·
          {{if @model.adaReady 'ADA checks passed' 'ADA checks not passed'}}
        </p>
        {{#if @model.note}}<blockquote>{{@model.note}}</blockquote>{{/if}}
        <p class='when'>Sent {{@model.submittedAt}}</p>
      </div>
    </article>
    <style scoped>
      .submission {
        display: grid;
        grid-template-columns: minmax(8rem, 16rem) 1fr;
        gap: 1.25rem;
        align-items: start;
        padding: 1rem;
        container-type: inline-size;
      }
      .face {
        container-type: inline-size;
        aspect-ratio: var(--ratio);
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        gap: 4cqw;
        padding: 6cqw;
        border-radius: 3cqw;
        background: var(--bg);
        color: var(--ink);
      }
      .text {
        display: grid;
        justify-items: center;
        font-family: Inter, 'Helvetica Neue', Arial, sans-serif;
        font-weight: 500;
        font-size: 9cqw;
        letter-spacing: 0.12em;
        text-transform: uppercase;
      }
      .braille {
        font-size: 7cqw;
      }
      .visual {
        font-size: 4.5cqw;
        color: var(--soft);
      }
      .meta h2 {
        margin: 0 0 0.25rem;
        font-size: 1rem;
      }
      .meta p {
        margin: 0 0 0.5rem;
        font-size: 0.85rem;
        color: var(--muted-foreground, #646a73);
      }
      .meta blockquote {
        margin: 0 0 0.5rem;
        padding-left: 0.75rem;
        border-left: 0;
        font-size: 0.9rem;
      }
      @container (max-width: 30rem) {
        .submission {
          grid-template-columns: 1fr;
        }
      }
    </style>
  </template>
}

export class SignSubmission extends CardDef {
  static displayName = 'Sign Submission';
  static prefersWideFormat = true;
  static icon = InboxIcon;

  @field template = contains(StringField);
  @field tactileText = contains(TextAreaField);
  @field visualText = contains(StringField);
  @field pictogram = contains(StringField);
  @field widthMm = contains(NumberField);
  @field heightMm = contains(NumberField);
  @field backingColor = contains(StringField);
  @field raisedColor = contains(StringField);
  @field inlayColor = contains(StringField);
  @field brailleUnicode = contains(StringField);
  @field adaReady = contains(BooleanField);
  // the sign program and its slider values, so staff can open the exact sign
  @field source = contains(TextAreaField);
  @field paramValues = contains(TextAreaField);
  // what the visitor wrote when sending it
  @field note = contains(TextAreaField);
  @field submittedAt = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: SignSubmission) {
      let first = (this.tactileText ?? '')
        .split('\n')
        .map((l: string) => l.trim())
        .filter(Boolean)
        .join(' ');
      return first ? `${first} sign` : 'Sign submission';
    },
  });

  static isolated = SubmissionView;
  static embedded = SubmissionView;
  static fitted = class Fitted extends Component<typeof SignSubmission> {
    <template>
      <div class='fit'>{{if
          @model.cardTitle
          @model.cardTitle
          'Sign submission'
        }}</div>
      <style scoped>
        .fit {
          height: 100%;
          display: grid;
          place-items: center;
          padding: 0.5rem;
          font-weight: 600;
          font-size: 0.85rem;
          text-align: center;
        }
      </style>
    </template>
  };
}
// touched for re-index
