import { Component, contains, field } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import BriefcaseIcon from '@cardstack/boxel-icons/briefcase';
import { BniPerson, PhotoAdjuster } from './person';

// A BNI director from outside the chapter (launch, growth, executive
// directors, ambassadors). Not a member: no contact sphere, no 30 seconds,
// never on the member lists. The chapter card's roles link to them.
export class Director extends BniPerson {
  static displayName = 'Director';
  static icon = BriefcaseIcon;

  // e.g. Launch Director, Growth Director, Ambassador, Executive Director
  @field position = contains(StringField);
  // e.g. BNI Mont Kiara
  @field organisation = contains(StringField);

  static isolated = class Isolated extends Component<typeof Director> {
    <template>
      <article class='director'>
        <PhotoAdjuster @model={{@model}} />
        <div>
          <p class='position'>{{@model.position}}</p>
          <h1>{{@model.name}}</h1>
          <p class='org'>{{@model.organisation}}</p>
        </div>
      </article>
      <style scoped>
        .director {
          display: flex;
          align-items: flex-start;
          gap: var(--boxel-sp-lg);
          padding: var(--boxel-sp-xl);
        }
        h1,
        p {
          margin: 0;
        }
        .position {
          font-size: var(--boxel-font-size-xs);
          font-weight: 700;
          letter-spacing: var(--boxel-lsp-xxl);
          text-transform: uppercase;
          color: var(--primary, var(--boxel-red));
        }
        .org {
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof Director> {
    <template>
      <div class='tag'>
        <strong>{{@model.name}}</strong>
        <span>{{@model.position}}{{#if @model.organisation}}
            ·
            {{@model.organisation}}{{/if}}</span>
      </div>
      <style scoped>
        .tag {
          display: flex;
          flex-direction: column;
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
          line-height: 1.25;
        }
        span {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof Director> {
    <template>
      <div class='tag'>
        <strong>{{@model.name}}</strong>
        <span>{{@model.position}}</span>
      </div>
      <style scoped>
        .tag {
          height: 100%;
          display: flex;
          flex-direction: column;
          justify-content: center;
          padding: var(--boxel-sp-xs);
          text-align: center;
          line-height: 1.25;
          overflow: hidden;
        }
        strong,
        span {
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        strong {
          font-size: var(--boxel-font-size-sm);
        }
        span {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };
}
