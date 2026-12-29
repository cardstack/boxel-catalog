import { Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { Entry } from './entry';

// One raffle ticket sold. Draw by `ticketNumber`: someone holding three tickets has three chances.

class Line extends Component<typeof RaffleTicket> {
  <template>
    <div class='line'>
      <strong class='key'>{{@model.cardTitle}}</strong>
      <span class='rest'>
        {{#if @model.buyer}}<span>{{@model.buyer}}</span>{{/if}}
        {{#if @model.className}}<span>{{@model.className}}</span>{{/if}}
      </span>
    </div>
    <style scoped>
      .line {
        display: grid;
        align-content: center;
        height: 100%;
        box-sizing: border-box;
        padding: var(--boxel-sp-xs) var(--boxel-sp);
        overflow: hidden;
      }
      .key {
        font-size: var(--boxel-font-size-lg);
        font-weight: 700;
        line-height: 1.25;
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .rest {
        display: flex;
        gap: var(--boxel-sp);
        min-width: 0;
        color: var(--muted-foreground);
        font-size: var(--boxel-font-size-sm);
        line-height: 1.3;
        white-space: nowrap;
        overflow: hidden;
      }
    </style>
  </template>
}

export class RaffleTicket extends Entry {
  static displayName = 'Raffle Ticket';

  @field ticketNumber = contains(StringField);
  @field buyer = contains(StringField);
  @field className = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: RaffleTicket) {
      return this.ticketNumber?.trim() || 'Untitled Raffle Ticket';
    },
  });

  static embedded = Line;
  static fitted = Line;
}
