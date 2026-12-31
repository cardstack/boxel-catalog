import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  field,
  linksTo,
  linksToMany,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import enumField from '@cardstack/base/enum';
import { codeRef } from '@cardstack/runtime-common';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import { eq } from '@cardstack/boxel-ui/helpers';
import { FieldContainer } from '@cardstack/boxel-ui/components';
import UsersIcon from '@cardstack/boxel-icons/users';
import IdBadgeIcon from '@cardstack/boxel-icons/id-badge';
import { FunnelBoard } from './funnel-board';
import { Leaderboard } from './leaderboard';
import { ReferralPartner } from './referral-partner';
import { Director } from './director';

// @ts-ignore import.meta is host-supported
const here: string = import.meta.url;

export const ROLE_GROUPS = [
  'Leadership Team',
  'Membership Committee',
  'Visitor Hosts',
  'Leadership Support Team',
  'Launch & Growth Directors',
  'Executive Directors',
];

// One chapter role and who holds it. Change the member here and every slide
// that names the role (leadership, secretary's report, ...) follows.
export class ChapterRole extends FieldDef {
  static displayName = 'Chapter Role';
  static icon = IdBadgeIcon;

  @field title = contains(StringField);
  @field group = contains(enumField(StringField, { options: ROLE_GROUPS }));
  @field member = linksTo(() => ReferralPartner);
  // directors' roles are held by a Director card, not a member
  @field director = linksTo(() => Director);

  // Member groups link a Referral Partner; the two director groups link a
  // Director. Only the picker that fits the group is offered.
  static edit = class Edit extends Component<typeof ChapterRole> {
    get forDirector() {
      return isDirectorGroup(this.args.model.group);
    }
    <template>
      <div class='role-edit'>
        <FieldContainer @label='Title'><@fields.title /></FieldContainer>
        <FieldContainer @label='Group'><@fields.group /></FieldContainer>
        {{#if this.forDirector}}
          <FieldContainer @label='Director'><@fields.director
            /></FieldContainer>
        {{else}}
          <FieldContainer @label='Referral partner'><@fields.member
            /></FieldContainer>
        {{/if}}
      </div>
      <style scoped>
        .role-edit {
          display: grid;
          gap: var(--boxel-sp-xs);
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof ChapterRole> {
    <template>
      <span>{{@model.title}}:
        {{if @model.member.name @model.member.name @model.director.name}}</span>
    </template>
  };
}

// The person behind a role, whether a member or a director.
export function holderOf(role: ChapterRole | undefined) {
  if (!role) return undefined;
  // a member group shows only its Referral Partner, never a stray director
  let director = isDirectorGroup(role.group) ? role.director : undefined;
  let p = isDirectorGroup(role.group) ? director : role.member;
  return {
    title: role.title ?? '',
    name: p?.name ?? '',
    detail: role.member?.classification ?? director?.organisation ?? '',
    photo: p?.photo?.url,
    frame: p?.photoFrame,
  };
}

// roles in these groups are held by directors, the rest by members
export const isDirectorGroup = (group?: string | null) =>
  !!group?.endsWith('Directors');

// One BNI chapter. Its cards (boards, members, leaderboard) live in the
// chapter's own realm next to this card; the queries below search that realm,
// so a new member's board shows up without anyone linking it.
export class Chapter extends CardDef {
  static displayName = 'BNI Chapter';
  static icon = UsersIcon;
  static prefersWideFormat = true;

  @field name = contains(StringField);
  @field leaderboard = linksTo(() => Leaderboard);
  @field boards = linksToMany(() => FunnelBoard, {
    query: {
      filter: { type: codeRef(here, './funnel-board', 'FunnelBoard') },
      sort: [
        {
          by: 'ownerName',
          on: codeRef(here, './funnel-board', 'FunnelBoard'),
          direction: 'asc',
        },
      ],
    },
  });
  @field members = linksToMany(() => ReferralPartner, {
    query: {
      filter: { type: codeRef(here, './referral-partner', 'ReferralPartner') },
      sort: [
        {
          by: 'name',
          on: codeRef(here, './referral-partner', 'ReferralPartner'),
          direction: 'asc',
        },
      ],
    },
  });
  @field directors = linksToMany(() => Director, {
    query: {
      filter: { type: codeRef(here, './director', 'Director') },
      sort: [
        {
          by: 'name',
          on: codeRef(here, './director', 'Director'),
          direction: 'asc',
        },
      ],
    },
  });
  @field roles = containsMany(ChapterRole);
  @field cardTitle = contains(StringField, {
    computeVia: function (this: Chapter) {
      return this.name ? `BNI ${this.name}` : 'BNI Chapter';
    },
  });

  static isolated = class Isolated extends Component<typeof Chapter> {
    get people() {
      return (this.args.model.members ?? []).filter(Boolean);
    }
    get groups() {
      let roles = this.args.model.roles ?? [];
      return ROLE_GROUPS.map((name) => ({
        name,
        roles: roles.filter((r) => r.group === name),
      })).filter((g) => g.roles.length);
    }
    // swapping who holds a role is one pick; the card saves itself
    assign = (role: ChapterRole, event: Event) => {
      let id = (event.target as HTMLSelectElement).value;
      role.member = this.people.find((p) => p.id === id) as ReferralPartner;
    };
    get directorList() {
      return (this.args.model.directors ?? []).filter(Boolean);
    }
    assignDirector = (role: ChapterRole, event: Event) => {
      let id = (event.target as HTMLSelectElement).value;
      role.director = this.directorList.find((d) => d.id === id) as Director;
    };
    <template>
      <article class='chapter'>
        <header>
          <p class='eyebrow'>BNI Chapter</p>
          <h1>{{@model.name}}</h1>
        </header>
        {{#if this.groups.length}}
          <section>
            <h2>Roles</h2>
            <div class='roles'>
              {{#each this.groups as |g|}}
                <div class='role-group'>
                  <h3>{{g.name}}</h3>
                  {{#each g.roles as |role|}}
                    <div class='role'>
                      <span>{{role.title}}</span>
                      {{#if (isDirectorGroup role.group)}}
                        <select
                          aria-label='Who holds {{role.title}}'
                          {{on 'change' (fn this.assignDirector role)}}
                        >
                          <option value=''>— nobody —</option>
                          {{#each this.directorList as |d|}}
                            <option
                              value={{d.id}}
                              selected={{eq d.id role.director.id}}
                            >{{d.name}}</option>
                          {{/each}}
                        </select>
                      {{else}}
                        <select
                          aria-label='Who holds {{role.title}}'
                          {{on 'change' (fn this.assign role)}}
                        >
                          <option value=''>— nobody —</option>
                          {{#each this.people as |p|}}
                            <option
                              value={{p.id}}
                              selected={{eq p.id role.member.id}}
                            >{{p.name}}</option>
                          {{/each}}
                        </select>
                      {{/if}}
                    </div>
                  {{/each}}
                </div>
              {{/each}}
            </div>
          </section>
        {{/if}}
        {{#if @model.leaderboard}}
          <section>
            <h2>Leaderboard</h2>
            <div class='leaderboard'><@fields.leaderboard
                @format='isolated'
              /></div>
          </section>
        {{/if}}
        <section>
          <h2>VCP funnel boards
            <span class='count'>{{@model.boards.length}}</span></h2>
          <div class='grid'><@fields.boards @format='fitted' /></div>
        </section>
        <section>
          <h2>Members <span class='count'>{{@model.members.length}}</span></h2>
          <div class='grid'><@fields.members @format='fitted' /></div>
        </section>
      </article>
      <style scoped>
        .chapter {
          display: grid;
          gap: var(--boxel-sp-xl);
          padding: var(--boxel-sp-xl);
          background: var(--background, var(--boxel-light));
          color: var(--foreground, var(--boxel-dark));
        }
        .eyebrow {
          margin: 0;
          font-size: var(--boxel-font-size-sm);
          font-weight: 600;
          letter-spacing: 0.12em;
          text-transform: uppercase;
          color: var(--muted-foreground, var(--boxel-450));
        }
        h1 {
          margin: 0;
          font-size: var(--boxel-font-size-2xl);
          line-height: 1.1;
        }
        h2 {
          display: flex;
          align-items: center;
          gap: var(--boxel-sp-xs);
          margin: 0 0 var(--boxel-sp);
          font-size: var(--boxel-font-size-lg);
        }
        .roles {
          display: grid;
          grid-template-columns: repeat(auto-fill, minmax(18rem, 1fr));
          gap: var(--boxel-sp-lg);
        }
        .role-group {
          display: grid;
          gap: var(--boxel-sp-xs);
          align-content: start;
        }
        h3 {
          margin: 0;
          font-size: var(--boxel-font-size-sm);
          color: var(--muted-foreground, var(--boxel-450));
        }
        .role {
          display: grid;
          grid-template-columns: 1fr 10rem;
          align-items: center;
          gap: var(--boxel-sp-xs);
          font-size: var(--boxel-font-size-sm);
        }
        .role select {
          min-width: 0;
          padding: var(--boxel-sp-5xs) var(--boxel-sp-xs);
          border: 1px solid var(--border, var(--boxel-border-color));
          border-radius: var(--boxel-border-radius-sm);
          background: var(--card, var(--boxel-light));
          color: var(--card-foreground, var(--boxel-dark));
          font: inherit;
        }
        .count {
          padding: 0 var(--boxel-sp-xs);
          border-radius: 999px;
          background: var(--muted, var(--boxel-100));
          color: var(--muted-foreground, var(--boxel-450));
          font-size: var(--boxel-font-size-sm);
        }
        /* the leaderboard's isolated view sizes to its own content here,
           not to a full-page height that spills over the next section */
        .leaderboard {
          display: flow-root;
        }
        .leaderboard :deep(.field-component-card.isolated-format) {
          height: auto;
        }
        .grid > :deep(.linksToMany-field) {
          display: grid;
          grid-template-columns: repeat(auto-fill, minmax(14rem, 1fr));
          gap: var(--boxel-sp);
        }
        .grid :deep(.linksToMany-itemContainer) {
          height: 6rem;
          margin: 0;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof Chapter> {
    <template>
      <div class='tile'>
        <span class='eyebrow'>BNI Chapter</span>
        <strong>{{@model.name}}</strong>
        <span class='meta'>{{@model.boards.length}}
          boards ·
          {{@model.members.length}}
          members</span>
      </div>
      <style scoped>
        .tile {
          display: flex;
          flex-direction: column;
          justify-content: flex-end;
          gap: var(--boxel-sp-4xs);
          height: 100%;
          padding: var(--boxel-sp-xs) var(--boxel-sp-sm);
          box-sizing: border-box;
          overflow: hidden;
        }
        .eyebrow,
        .meta {
          font-size: var(--boxel-font-size-xs);
          color: var(--muted-foreground, var(--boxel-450));
        }
        strong {
          font-size: var(--boxel-font-size);
          line-height: 1.2;
          overflow: hidden;
          text-overflow: ellipsis;
          white-space: nowrap;
        }
      </style>
    </template>
  };
}
