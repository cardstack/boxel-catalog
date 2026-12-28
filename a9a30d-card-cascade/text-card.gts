// Text: the plainest card on a board. You type into it and its words go out
// on one port, ready for any card that takes text (a prompt, a message, a
// file's contents). The board's version of a string box.
import { CardDef, Component, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import { on } from '@ember/modifier';
import TypeIcon from '@cardstack/boxel-icons/type';

class TextView extends Component<typeof TextCard> {
  edit = (ev: Event) => {
    this.args.model.text = (ev.target as HTMLTextAreaElement).value;
  };
  <template>
    <div class='text-card'>
      <textarea
        aria-label='Text'
        placeholder='Type the words to send down the line…'
        value={{@model.text}}
        data-text-card
        {{on 'input' this.edit}}
      ></textarea>
    </div>
    <style scoped>
      .text-card {
        height: 100%;
        box-sizing: border-box;
        padding: 8px;
        background: #fff;
      }
      textarea {
        width: 100%;
        height: 100%;
        min-height: 60px;
        box-sizing: border-box;
        resize: none;
        border: 1px solid #d4d8de;
        border-radius: 6px;
        padding: 8px 10px;
        font:
          14px/1.45 Inter,
          system-ui,
          sans-serif;
        color: #111;
      }
      textarea:focus-visible {
        outline: 2px solid #3b82f6;
        outline-offset: 1px;
      }
    </style>
  </template>
}

export class TextCard extends CardDef {
  static displayName = 'Text';
  static icon = TypeIcon;
  // IN when nothing feeds it, OUT when it's where words end up (the board works it out)
  static cascadeLabels = { text: 'the text' };

  @field text = contains(TextAreaField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: TextCard) {
      const t = (this.text ?? '').trim().split('\n')[0];
      return t ? (t.length > 40 ? `${t.slice(0, 40)}…` : t) : 'Text';
    },
  });

  static isolated = TextView;
  static embedded = TextView;
  static fitted = TextView;
}
