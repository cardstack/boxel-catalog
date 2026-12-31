import {
  Component,
  contains,
  field,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import DateField from '@cardstack/base/date';
import UserPlusIcon from '@cardstack/boxel-icons/user-plus';
import { BniPerson } from './person';

export function inviterNames(v: Partial<Visitor>) {
  return (v.invitedBy ?? [])
    .filter(Boolean)
    .map((p) => p.name)
    .join(' & ');
}

// Someone visiting a weekly meeting: a person like the members (name, photo),
// so a visitor who comes back (or joins) keeps one record.
export class Visitor extends BniPerson {
  static displayName = 'Visitor';
  static icon = UserPlusIcon;

  @field profession = contains(StringField);
  @field company = contains(StringField);
  // whoever invited them: members or directors, one or more
  @field invitedBy = linksToMany(() => BniPerson);
  @field visitDate = contains(DateField);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Visitor) {
      return this.name || this.cardInfo?.name || 'Visitor';
    },
  });

  static isolated = class Isolated extends Component<typeof this> {
    <template>
      <article class='visitor'>
        <p class='label'>Visitor</p>
        <h1>{{@model.name}}</h1>
        <p class='what'>{{@model.profession}}{{#if @model.company}}
            ·
            {{@model.company}}{{/if}}</p>
        <dl>
          <dt>Visited</dt>
          <dd>{{#if @model.visitDate}}<@fields.visitDate />{{else}}—{{/if}}</dd>
          <dt>Invited by</dt>
          <dd>{{#let (inviterNames @model) as |names|}}{{if
                names
                names
                '—'
              }}{{/let}}</dd>
        </dl>
      </article>
      <style scoped>
        .visitor {
          display: grid;
          gap: var(--boxel-sp-xs);
          padding: var(--boxel-sp-xl);
        }
        .label {
          margin: 0;
          font-size: var(--boxel-font-size-xs);
          font-weight: 700;
          letter-spacing: var(--boxel-lsp-xxl);
          text-transform: uppercase;
          color: var(--primary, var(--boxel-red));
        }
        h1,
        .what {
          margin: 0;
        }
        .what {
          color: var(--muted-foreground, var(--boxel-450));
        }
        dl {
          display: grid;
          grid-template-columns: auto 1fr;
          gap: var(--boxel-sp-4xs) var(--boxel-sp-sm);
          margin: var(--boxel-sp-sm) 0 0;
        }
        dt {
          font-weight: 700;
        }
        dd {
          margin: 0;
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='row'>
        <strong>{{@model.name}}</strong>
        <span>{{@model.profession}}</span>
      </div>
      <style scoped>
        .row {
          display: flex;
          flex-wrap: wrap;
          gap: var(--boxel-sp-xs);
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
        }
        span {
          color: var(--muted-foreground, var(--boxel-450));
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    <template>
      <div class='tile'>
        <span class='label'>Visitor</span>
        <strong>{{@model.name}}</strong>
        <span class='what'>{{@model.profession}}</span>
      </div>
      <style scoped>
        .tile {
          display: flex;
          flex-direction: column;
          justify-content: center;
          height: 100%;
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
          box-sizing: border-box;
          overflow: hidden;
        }
        .label {
          font-size: var(--boxel-font-size-2xs);
          font-weight: 700;
          text-transform: uppercase;
          color: var(--primary, var(--boxel-red));
        }
        strong,
        .what {
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
        .what {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground, var(--boxel-450));
        }
      </style>
    </template>
  };
}
