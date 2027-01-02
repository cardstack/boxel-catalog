// Todo: one thing to do. Today queries these and shows them in two lists, Content and Engagement.
import {
  CardDef,
  Component,
  field,
  contains,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import BooleanField from '@cardstack/base/boolean';
import DateTimeField from '@cardstack/base/datetime';
import { PromoChannel } from './channels';

class TodoEmbedded extends Component<typeof Todo> {
  <template>
    <div class='t {{if @model.done "done"}}'>
      <span><b>{{@model.step}}</b> {{@model.what}}</span>
      {{#if @model.where}}<span class='m'>{{@model.where}}</span>{{/if}}
    </div>
    <style scoped>
      .t {
        display: grid;
        gap: 2px;
        padding: 10px 12px;
        font-size: 15px;
      }
      .done span {
        text-decoration: line-through;
      }
      .m {
        font-size: 13px;
        color: var(--fw-muted, #5f5d57);
      }
    </style>
  </template>
}

export class Todo extends CardDef {
  static displayName = 'Todo';

  /** "Create card" or "Write post" (Content: make it, then post it), or "Engage" (reply, answer, no link). */
  @field step = contains(StringField);
  @field what = contains(StringField);
  /** The channel card, when it is one of ours (Plan › Channels). */
  @field channel = linksTo(PromoChannel);
  /** Anywhere else, in words: "X @boxel_ai", "Threads". */
  @field postOn = contains(StringField);
  @field done = contains(BooleanField);
  @field doneAt = contains(DateTimeField);

  @field where = contains(StringField, {
    computeVia: function (this: Todo) {
      return this.channel?.name ?? this.postOn ?? null;
    },
  });
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Todo) {
      return [this.step, this.what].filter(Boolean).join(': ') || 'Todo';
    },
  });

  static embedded = TodoEmbedded;
}
