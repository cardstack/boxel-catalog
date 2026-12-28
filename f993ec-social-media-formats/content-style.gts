import {
  CardDef,
  FieldDef,
  Component,
  field,
  contains,
  containsMany,
  linksToMany,
} from 'https://cardstack.com/base/card-api';
import StringField from 'https://cardstack.com/base/string';
import TextAreaField from 'https://cardstack.com/base/text-area';
import NumberField from 'https://cardstack.com/base/number';
import DateField from 'https://cardstack.com/base/date';
import UrlField from 'https://cardstack.com/base/url';
import enumField from 'https://cardstack.com/base/enum';
import { FittedCard } from '@cardstack/boxel-ui/components';
import { add } from '@cardstack/boxel-ui/helpers';
import { Chip } from '@cardstack/pretui/components/chip';
import ClapperboardIcon from '@cardstack/boxel-icons/clapperboard';
import CircleDotIcon from '@cardstack/boxel-icons/circle-dot';
import { VisualFormat } from './visual-format';

const opts = (values: string[]) => values.map((v) => ({ value: v, label: v }));

const STYLE_STATUSES = [
  { value: 'planned', label: 'Planned' },
  { value: 'trying', label: 'Trying' },
  { value: 'in-use', label: 'In use' },
  { value: 'dropped', label: 'Dropped' },
];

// Where a style is in its life. "Planned" replaces a hand-kept list of planned
// styles: search for status = planned.
const StyleStatusField = enumField(StringField, {
  displayName: 'Style Status',
  icon: CircleDotIcon,
  options: STYLE_STATUSES,
});

const CaptionStyleField = enumField(StringField, {
  displayName: 'Caption Style',
  options: opts(['Word pop', 'Full sentences', 'None']),
});

const LevelField = enumField(StringField, {
  displayName: 'Level',
  options: opts(['Low', 'Medium', 'High']),
});

const MomentumField = enumField(StringField, {
  displayName: 'Momentum',
  options: opts(['Falling', 'Steady', 'Rising']),
});

export class StoryBeat extends FieldDef {
  static displayName = 'Story Beat';
  @field role = contains(StringField);
  @field rule = contains(TextAreaField);
  @field feeling = contains(StringField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <span class='beat'><strong>{{@model.role}}</strong>
        {{@model.rule}}
        {{#if @model.feeling}}<em>— {{@model.feeling}}</em>{{/if}}</span>
      <style scoped>
        .beat strong {
          text-transform: uppercase;
          letter-spacing: var(--boxel-lsp-xs);
        }
      </style>
    </template>
  };
}

export class ReferencePost extends FieldDef {
  static displayName = 'Reference Post';
  @field url = contains(UrlField);
  @field note = contains(StringField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <a href={{@model.url}} target='_blank' rel='noopener noreferrer'>{{if
          @model.note
          @model.note
          @model.url
        }}</a>
      <style scoped>
        a {
          color: var(--primary-ink);
          text-decoration: underline;
        }
      </style>
    </template>
  };
}

// The length chip: "20–30 s", "45 s", "8 s+" or "up to 60 s".
export function lengthLabelFor(
  min?: number | null,
  max?: number | null,
): string | undefined {
  if (min != null && max != null) {
    return min === max ? `${min} s` : `${min}–${max} s`;
  }
  if (min != null) return `${min} s+`;
  if (max != null) return `up to ${max} s`;
  return undefined;
}

const RESEARCH_FIELDS = [
  'checkedOn',
  'saturation',
  'momentum',
  'confidence',
  'effort',
  'evidence',
  'fit',
  'caveats',
] as const;

// True when any research field holds a value, so the Research section shows
// whenever there is something saved to show.
export function hasResearchNotes(
  research?: Partial<Record<(typeof RESEARCH_FIELDS)[number], unknown>> | null,
): boolean {
  return RESEARCH_FIELDS.some((name) => Boolean(research?.[name]));
}

// What we found when we looked into a style before making it.
export class ResearchNotes extends FieldDef {
  static displayName = 'Research Notes';
  @field checkedOn = contains(DateField);
  @field saturation = contains(LevelField);
  @field momentum = contains(MomentumField);
  @field confidence = contains(LevelField);
  @field effort = contains(LevelField);
  @field evidence = contains(TextAreaField);
  @field fit = contains(TextAreaField);
  @field caveats = contains(TextAreaField);

  static embedded = class Embedded extends Component<typeof this> {
    get checkedOnLabel() {
      let d = this.args.model.checkedOn;
      return d
        ? new Date(d).toLocaleDateString('en', {
            year: 'numeric',
            month: 'short',
            day: 'numeric',
            timeZone: 'UTC',
          })
        : '';
    }

    <template>
      <div class='research'>
        <dl class='levels'>
          <div><dt>Saturation</dt><dd>{{if
                @model.saturation
                @model.saturation
                '—'
              }}</dd></div>
          <div><dt>Momentum</dt><dd>{{if
                @model.momentum
                @model.momentum
                '—'
              }}</dd></div>
          <div><dt>Confidence</dt><dd>{{if
                @model.confidence
                @model.confidence
                '—'
              }}</dd></div>
          <div><dt>Effort</dt><dd>{{if
                @model.effort
                @model.effort
                '—'
              }}</dd></div>
        </dl>
        {{#if @model.evidence}}
          <section><h3 class='label'>Evidence</h3>
            <p>{{@model.evidence}}</p></section>
        {{/if}}
        {{#if @model.fit}}
          <section><h3 class='label'>How we'd use it</h3>
            <p>{{@model.fit}}</p></section>
        {{/if}}
        {{#if @model.caveats}}
          <section><h3 class='label'>Caveats</h3>
            <p>{{@model.caveats}}</p></section>
        {{/if}}
        {{#if @model.checkedOn}}
          <p class='checked'>Checked {{this.checkedOnLabel}}</p>
        {{/if}}
      </div>
      <style scoped>
        .research {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-sm);
          font-size: var(--boxel-font-size-sm);
        }
        .levels {
          display: grid;
          grid-template-columns: repeat(auto-fit, minmax(7rem, 1fr));
          gap: var(--boxel-sp-xs);
          margin: 0;
        }
        .levels div {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-5xs);
          padding: var(--boxel-sp-xs);
          border: 1px solid var(--border);
          border-radius: var(--boxel-border-radius-sm);
        }
        .levels dt,
        .label {
          font-size: var(--boxel-font-size-2xs);
          font-weight: 600;
          letter-spacing: var(--boxel-lsp-lg);
          text-transform: uppercase;
          color: var(--muted-foreground);
        }
        .levels dd {
          margin: 0;
          font-weight: 600;
        }
        section {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-4xs);
        }
        p {
          white-space: pre-line;
          overflow-wrap: break-word;
        }
        .checked {
          color: var(--muted-foreground);
        }
      </style>
    </template>
  };
}

export class ContentStyle extends CardDef {
  static displayName = 'Content Style';
  static icon = ClapperboardIcon;

  @field styleName = contains(StringField);
  @field useFor = contains(StringField);
  @field status = contains(StyleStatusField);
  @field minSeconds = contains(NumberField);
  @field maxSeconds = contains(NumberField);
  @field hookRule = contains(TextAreaField);
  @field beats = containsMany(StoryBeat);
  @field captionStyle = contains(CaptionStyleField);
  @field formats = linksToMany(() => VisualFormat);
  @field references = containsMany(ReferencePost);
  @field referenceNote = contains(TextAreaField);
  @field research = contains(ResearchNotes);

  @field lengthLabel = contains(StringField, {
    computeVia: function (this: ContentStyle) {
      return lengthLabelFor(this.minSeconds, this.maxSeconds);
    },
  });

  @field cardTitle = contains(StringField, {
    computeVia: function (this: ContentStyle) {
      return (
        this.cardInfo?.name?.trim() ||
        this.styleName?.trim() ||
        `Untitled ${ContentStyle.displayName}`
      );
    },
  });

  @field cardDescription = contains(StringField, {
    computeVia: function (this: ContentStyle) {
      return this.cardInfo?.summary?.trim() || this.useFor?.trim();
    },
  });

  static isolated = class Isolated extends Component<typeof this> {
    get hasResearch() {
      return hasResearchNotes(this.args.model.research);
    }

    <template>
      <article class='style'>
        <header class='head'>
          <p class='eyebrow'>Content style</p>
          <h1><@fields.cardTitle /></h1>
          {{#if @model.useFor}}<p class='use-for'>{{@model.useFor}}</p>{{/if}}
          <div class='chips'>
            {{#if @model.status}}<Chip
                @label={{statusLabel @model.status}}
                @tone='primary'
              />{{/if}}
            {{#if @model.lengthLabel}}<Chip
                @label={{@model.lengthLabel}}
              />{{/if}}
            {{#if @model.captionStyle}}<Chip
                @label='Captions: {{@model.captionStyle}}'
                @appearance='plain'
              />{{/if}}
          </div>
        </header>

        <div class='body'>
          <div class='rules'>
            {{#if @model.hookRule}}
              <section>
                <h2 class='eyebrow'>Opening line</h2>
                <p class='hook'>{{@model.hookRule}}</p>
              </section>
            {{/if}}
            {{#if @model.beats.length}}
              <section>
                <h2 class='eyebrow'>Story arc</h2>
                <ol class='beats'>
                  {{#each @model.beats as |beat i|}}
                    <li class='beat-step'>
                      <span class='beat-num' aria-hidden='true'>{{add
                          i
                          1
                        }}</span>
                      <div class='beat-body'>
                        <span class='beat-role'>{{beat.role}}</span>
                        {{#if beat.feeling}}
                          <p class='beat-feel'>{{beat.feeling}}</p>
                        {{/if}}
                        <p class='beat-rule'>{{beat.rule}}</p>
                      </div>
                    </li>
                  {{/each}}
                </ol>
              </section>
            {{/if}}
          </div>

          <aside class='side'>
            <section>
              <h2 class='eyebrow'>Visual formats</h2>
              {{#if @model.formats.length}}
                <@fields.formats @format='embedded' />
              {{else}}
                <p class='empty'>No visual formats linked yet.</p>
              {{/if}}
            </section>
            <section>
              <h2 class='eyebrow'>Reference posts</h2>
              {{#if @model.references.length}}
                <ul class='link-list'>
                  {{#each @model.references as |link|}}
                    <li class='ref'>
                      <a
                        href={{link.url}}
                        target='_blank'
                        rel='noopener noreferrer'
                      >{{if link.note link.note link.url}}</a>
                    </li>
                  {{/each}}
                </ul>
                {{#if @model.referenceNote}}
                  <p class='empty'>{{@model.referenceNote}}</p>
                {{/if}}
              {{else}}
                <p class='empty'>No reference posts yet.</p>
              {{/if}}
            </section>
          </aside>
        </div>

        {{#if this.hasResearch}}
          <section class='research' data-test-style-research>
            <h2 class='eyebrow'>Research</h2>
            <@fields.research />
          </section>
        {{/if}}
      </article>

      <style scoped>
        .style {
          height: 100%;
          overflow-y: auto;
          container-type: inline-size;
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-lg);
          padding: var(--boxel-sp-xl);
        }
        .head {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-xs);
        }
        .eyebrow {
          font-size: var(--boxel-font-size-2xs);
          font-weight: 600;
          letter-spacing: var(--boxel-lsp-lg);
          text-transform: uppercase;
          color: var(--muted-foreground);
        }
        .use-for {
          font-size: var(--boxel-font-size-md);
          color: var(--muted-foreground);
        }
        .chips {
          display: flex;
          flex-wrap: wrap;
          align-items: center;
          gap: var(--boxel-sp-2xs);
        }
        .body {
          display: grid;
          grid-template-columns: minmax(0, 1fr) minmax(0, 20rem);
          gap: var(--boxel-sp-xl);
          align-items: start;
        }
        @container (width < 640px) {
          .body {
            grid-template-columns: minmax(0, 1fr);
          }
        }
        .rules,
        .side {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-lg);
          min-width: 0;
        }
        section {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-xs);
        }
        .hook {
          font-size: var(--boxel-font-size-lg);
          font-weight: 600;
          line-height: var(--boxel-line-height-sm);
          overflow-wrap: break-word;
        }
        .beats {
          list-style: none;
          margin: 0;
          padding: 0;
          display: flex;
          flex-direction: column;
        }
        .beat-step {
          display: grid;
          grid-template-columns: 1.75rem minmax(0, 1fr);
          gap: var(--boxel-sp-sm);
          position: relative;
          padding-bottom: var(--boxel-sp);
        }
        .beat-step:not(:last-child)::before {
          content: '';
          position: absolute;
          left: calc(0.875rem - 1px);
          top: 1.75rem;
          bottom: 0;
          border-left: 2px solid var(--border);
        }
        .beat-num {
          display: grid;
          place-items: center;
          width: 1.75rem;
          height: 1.75rem;
          border-radius: 50%;
          background-color: var(--primary);
          color: var(--primary-foreground);
          font-size: var(--boxel-font-size-xs);
          font-weight: 700;
        }
        .beat-body {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-4xs);
          min-width: 0;
        }
        .beat-role {
          font-size: var(--boxel-font-size-2xs);
          font-weight: 700;
          letter-spacing: var(--boxel-lsp-lg);
          text-transform: uppercase;
          color: var(--muted-foreground);
        }
        .beat-feel {
          font-size: var(--boxel-font-size-md);
          font-weight: 600;
          overflow-wrap: break-word;
        }
        .beat-rule {
          font-size: var(--boxel-font-size-sm);
          color: var(--muted-foreground);
          overflow-wrap: break-word;
        }
        .link-list {
          list-style: none;
          margin: 0;
          padding: 0;
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-2xs);
          font-size: var(--boxel-font-size-sm);
          overflow-wrap: break-word;
          min-width: 0;
        }
        .link-list a {
          color: var(--primary-ink);
          text-decoration: underline;
        }
        .empty {
          font-size: var(--boxel-font-size-sm);
          color: var(--muted-foreground);
        }
        .research {
          padding-top: var(--boxel-sp-lg);
          border-top: 1px solid var(--border);
        }
      </style>
    </template>
  };

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='row'>
        <div class='text'>
          <h3 class='title'><@fields.cardTitle /></h3>
          <div class='chips'>
            {{#if @model.status}}<Chip
                @label={{statusLabel @model.status}}
                @tone='primary'
              />{{/if}}
            {{#if @model.lengthLabel}}<Chip
                @label={{@model.lengthLabel}}
              />{{/if}}
            {{#if @model.formats.length}}<Chip
                @label='{{@model.formats.length}} formats'
                @appearance='plain'
              />{{/if}}
          </div>
          {{#if @model.useFor}}<p class='use-for'>{{@model.useFor}}</p>{{/if}}
        </div>
      </div>
      <style scoped>
        .row {
          padding: var(--boxel-sp);
        }
        .text {
          display: flex;
          flex-direction: column;
          gap: var(--boxel-sp-2xs);
          min-width: 0;
        }
        .title {
          overflow-wrap: break-word;
        }
        .chips {
          display: flex;
          flex-wrap: wrap;
          align-items: center;
          gap: var(--boxel-sp-4xs);
        }
        .use-for {
          font-size: var(--boxel-font-size-sm);
          color: var(--muted-foreground);
          display: -webkit-box;
          -webkit-line-clamp: 2;
          -webkit-box-orient: vertical;
          overflow: hidden;
        }
      </style>
    </template>
  };

  static fitted = class Fitted extends Component<typeof this> {
    get beatRoles() {
      return (this.args.model.beats ?? [])
        .map((b) => b?.role)
        .filter(Boolean)
        .join(' → ');
    }

    <template>
      <FittedCard class='cs-fitted' @titleTag='h3'>
        <:eyebrow>{{if @model.status (statusLabel @model.status) ''}}</:eyebrow>
        <:title>{{@model.cardTitle}}</:title>
        <:subtitle>{{@model.lengthLabel}}</:subtitle>
        <:meta>
          <span class='roles'>{{this.beatRoles}}</span>
          <span class='use-for'>{{@model.useFor}}</span>
        </:meta>
        <:footer>
          {{#if @model.formats.length}}
            <span>{{@model.formats.length}} formats</span>
          {{/if}}
          {{#if @model.beats.length}}
            <span>{{@model.beats.length}} beats</span>
          {{/if}}
        </:footer>
      </FittedCard>
      <style scoped>
        .cs-fitted {
          --fc-meta-flex-wrap: wrap;
          --fc-meta-gap: var(--boxel-sp-4xs);
          --fc-meta-align-items: flex-start;
        }
        .roles,
        .use-for {
          flex-basis: 100%;
        }
        .roles {
          font-weight: 600;
          text-transform: uppercase;
          letter-spacing: var(--boxel-lsp-xs);
        }
        .use-for {
          display: none;
          color: var(--muted-foreground);
          -webkit-line-clamp: 3;
          -webkit-box-orient: vertical;
          overflow: hidden;
        }
        @container fitted-card (height >= 200px) {
          .use-for {
            display: -webkit-box;
          }
        }
      </style>
    </template>
  };
}

function statusLabel(value?: string | null): string {
  return STYLE_STATUSES.find((o) => o.value === value)?.label ?? value ?? '';
}
