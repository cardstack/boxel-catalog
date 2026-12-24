import GlimmerComponent from '@glimmer/component';
import { tracked } from '@glimmer/tracking';
import { on } from '@ember/modifier';
import { FieldDef, contains, field } from '@cardstack/base/card-api';
import NumberField from '@cardstack/base/number';
import StringField from '@cardstack/base/string';
import UrlField from '@cardstack/base/url';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import { Item } from '@cardstack/pretui/components/item';
import { List } from '@cardstack/pretui/components/list';

const COLLAPSED_COUNT = 5;

// One place in a submitted file where a card or field definition uses a form
// the Node indexer can't read.
export class LintWarningField extends FieldDef {
  static displayName = 'Lint Warning';
  @field file = contains(StringField, {
    description: "The file's path in the submission",
  });
  @field line = contains(NumberField);
  @field message = contains(StringField, {
    description: 'What to change, without the link to the reference',
  });
  @field referenceUrl = contains(UrlField, {
    description: "The rule's entry in the card definition syntax reference",
  });
}

function locationOf(warning: LintWarningField): string {
  return warning.line ? `${warning.file}, line ${warning.line}` : warning.file;
}

interface LintWarningsSignature {
  Args: {
    warnings: LintWarningField[];
    // How many warnings lint found, when that is more than were saved.
    total?: number | null;
    // Whether lint errors stopped the submission these warnings came with.
    lintFailed: boolean;
  };
  Element: HTMLDivElement;
}

export class LintWarnings extends GlimmerComponent<LintWarningsSignature> {
  @tracked private isExpanded = false;

  private get total(): number {
    return Math.max(this.args.total ?? 0, this.args.warnings.length);
  }

  private get title(): string {
    return `${this.total} definition warning${this.total === 1 ? '' : 's'}`;
  }

  private get canCollapse(): boolean {
    return this.args.warnings.length > COLLAPSED_COUNT;
  }

  private get visibleWarnings(): LintWarningField[] {
    return this.isExpanded
      ? this.args.warnings
      : this.args.warnings.slice(0, COLLAPSED_COUNT);
  }

  private get isPartial(): boolean {
    return this.total > this.args.warnings.length;
  }

  private toggleExpanded = () => {
    this.isExpanded = !this.isExpanded;
  };

  <template>
    <div class='lint-warnings' data-test-lint-warnings ...attributes>
      <Alert @tone='warning' @title={{this.title}}>
        {{#if @lintFailed}}
          Only the lint errors stopped this submission.
        {{else}}
          Warnings don’t stop a submission.
        {{/if}}
        Most cards that use a definition listed here still work, but take longer
        to index. “How to fix” says when one doesn’t.
        {{#if this.isPartial}}
          <span data-test-lint-warnings-partial>This card lists the first
            {{@warnings.length}}
            of
            {{this.total}}
            warnings.</span>
        {{/if}}
      </Alert>
      <List
        @items={{this.visibleWarnings}}
        @label='Definition warnings'
        @rowLabel={{locationOf}}
        @bordered={{true}}
      >
        <:item as |warning|>
          <Item @wrap={{true}} @alignStart={{true}}>
            <:title><strong>{{locationOf warning}}</strong></:title>
            <:default>
              <p class='lint-warnings-message'>{{warning.message}}</p>
            </:default>
            <:actions>
              {{#if warning.referenceUrl}}
                <Button
                  @href={{warning.referenceUrl}}
                  @appearance='link'
                  target='_blank'
                  rel='noopener noreferrer'
                  aria-label='How to fix {{locationOf
                    warning
                  }} (opens in a new tab)'
                >How to fix</Button>
              {{/if}}
            </:actions>
          </Item>
        </:item>
      </List>
      {{#if this.canCollapse}}
        <Button
          class='lint-warnings-toggle'
          @tone='neutral'
          @appearance='outlined'
          @size='s'
          aria-expanded={{if this.isExpanded 'true' 'false'}}
          {{on 'click' this.toggleExpanded}}
          data-test-lint-warnings-toggle
        >
          {{#if this.isExpanded}}
            Show fewer
          {{else}}
            Show all
            {{@warnings.length}}
          {{/if}}
        </Button>
      {{/if}}
    </div>
    <style scoped>
      .lint-warnings {
        display: grid;
        gap: var(--boxel-sp-xs);
        min-width: 0;
      }
      .lint-warnings-message {
        overflow-wrap: break-word;
      }
      .lint-warnings-toggle {
        justify-self: start;
      }
    </style>
  </template>
}
