import { Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import { Entry } from './entry';

// One player in a golf day. Draw by `playerName` for a prize, or by `flight` to draw whole flights, such as a tee-off order.

class Line extends Component<typeof GolfEntry> {
  <template>
    <div class='line'>
      <strong class='key'>{{@model.cardTitle}}</strong>
      <span class='rest'>
        {{#if @model.flight}}<span>{{@model.flight}}</span>{{/if}}
        {{#if @model.club}}<span>{{@model.club}}</span>{{/if}}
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

export class GolfEntry extends Entry {
  static displayName = 'Golf Entry';

  @field playerName = contains(StringField);
  @field flight = contains(StringField);
  @field club = contains(StringField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: GolfEntry) {
      return this.playerName?.trim() || 'Untitled Golf Entry';
    },
  });

  static embedded = Line;
  static fitted = Line;
}
