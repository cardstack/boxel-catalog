import {
  CardDef,
  Component,
  contains,
  containsMany,
  field,
  linksTo,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import TextAreaField from '@cardstack/base/text-area';
import { on } from '@ember/modifier';
import { fn } from '@ember/helper';
import ShieldCheckIcon from '@cardstack/boxel-icons/shield-check';
import OpenSecureWindowTool from '@cardstack/boxel-host/tools/open-secure-window';
import { Button } from '@cardstack/pretui/components/button';
import { OfficePage, PageHead, StatusLine, Status, Panel } from './office-ui';

// An approval or permission someone has to grant before part of the shop
// works: which card, which operations, why, and one button per operation
// that opens the secure window in the right mode. Each operation's state is
// read live from the host, so the card shows what is still missing.

type Need =
  | 'ready'
  | 'needs-connect'
  | 'needs-approval'
  | 'needs-reapproval'
  | 'credential-rejected'
  | 'needs-admin'
  | 'not-allowed'
  | string;

const STATES: Record<
  string,
  {
    tone: string;
    label: string;
    action?: string;
    mode?: string;
    second?: string;
    secondMode?: string;
  }
> = {
  ready: { tone: 'ok', label: 'Ready' },
  'needs-connect': {
    tone: 'warn',
    label: 'No key shared here yet',
    action: 'Share a key',
    mode: 'share-key',
  },
  'needs-approval': {
    tone: 'warn',
    label: 'Waiting for approval',
    action: 'Approve',
    mode: 'approve',
  },
  'needs-reapproval': {
    tone: 'warn',
    label: 'Changed since you approved it',
    action: 'Review the changes',
    mode: 'review-changes',
  },
  'credential-rejected': {
    tone: 'bad',
    label: 'The service turned the key down',
    action: 'Replace the key',
    mode: 'replace-key',
  },
  // the host also says this to a share's owner when an approval landed as
  // pipelines-only (see the bug report); approving again is the way out
  // and when no key is shared into this realm yet; so offer both
  'needs-admin': {
    tone: 'warn',
    label: 'No key here yet, or not approved',
    action: 'Share a key',
    mode: 'share-key',
    second: 'Approve',
    secondMode: 'approve',
  },
  'not-allowed': { tone: 'bad', label: 'You can’t run this here' },
};

class RequestView extends Component<typeof PermissionRequest> {
  get target(): any {
    return (this.args.model as any).target;
  }

  get items() {
    let target = this.target;
    return (this.args.model.operations ?? [])
      .filter(Boolean)
      .map((op: string) => {
        let need: Need | undefined = target
          ? (this.args.context as any)?.keyReadiness?.(op, target)
          : undefined;
        let state = STATES[need ?? ''] ?? {
          tone: 'off',
          label: target ? 'Checking…' : 'Link the card first',
        };
        return { op, need: need ?? 'unknown', ...state };
      });
  }

  get readyCount() {
    return this.items.filter((i) => i.need === 'ready').length;
  }

  get allReady() {
    return this.items.length > 0 && this.readyCount === this.items.length;
  }

  get realm(): string | undefined {
    let id = String(this.target?.id ?? '');
    let m = /^(https?:\/\/[^/]+\/[^/]+\/[^/]+\/)/.exec(id);
    return m?.[1];
  }

  open = async (op: string, mode: string | undefined) => {
    let context: any = this.args.context;
    let toolContext = context?.toolContext ?? context?.commandContext;
    if (!mode || !toolContext || !this.target) return;
    let reason =
      this.args.model.reason ||
      `Lets ${this.args.model.cardTitle ?? 'this card'} work`;
    let input =
      mode === 'share-key'
        ? { mode, reason, realm: this.realm }
        : { mode, operation: op, reason, cardId: this.target.id };
    await new OpenSecureWindowTool(toolContext).execute(input as any);
  };

  <template>
    <OfficePage>
      <PageHead
        @eyebrow='Back office · Approval needed'
        @title={{@model.title}}
      >{{@model.reason}}</PageHead>
      <StatusLine @label='Status'>
        <Status @tone={{if this.allReady 'ok' 'warn'}}>{{if
            this.allReady
            'All set'
            'Waiting on you'
          }}</Status>
        <Status @tone='off'>{{this.readyCount}}
          of
          {{this.items.length}}
          ready</Status>
        {{#if @model.keyName}}<Status @tone='off'>Key:
            <span class='mono'>{{@model.keyName}}</span></Status>{{/if}}
      </StatusLine>
      <Panel
        @title='What to approve'
        @meta='on {{if
          this.target.cardTitle
          this.target.cardTitle
          "the linked card"
        }}'
      >
        {{#each this.items as |i|}}
          <div class='row op'>
            <Status @tone={{i.tone}}><span
                class='mono ell'
              >{{i.op}}</span></Status>
            <span class='ell'>{{i.label}}</span>
            <span class='acts'>
              {{#if i.action}}
                <Button
                  @size='sm'
                  @appearance='outlined'
                  {{on 'click' (fn this.open i.op i.mode)}}
                >{{i.action}}</Button>
              {{/if}}
              {{#if i.second}}
                <Button
                  @size='sm'
                  @appearance='outlined'
                  {{on 'click' (fn this.open i.op i.secondMode)}}
                >{{i.second}}</Button>
              {{/if}}
            </span>
          </div>
        {{else}}
          <div class='row one'><span class='muted'>No operations listed.</span></div>
        {{/each}}
      </Panel>
      {{#if @model.steps}}
        <Panel @title='How'>
          <div class='row one'><p class='steps'>{{@model.steps}}</p></div>
        </Panel>
      {{/if}}
    </OfficePage>
    <style scoped>
      .mono {
        font-family: var(--font-mono);
        font-size: var(--boxel-font-size-xs);
      }
      .muted {
        color: var(--muted-foreground);
      }
      .ell {
        min-width: 0;
        overflow: hidden;
        text-overflow: ellipsis;
        white-space: nowrap;
      }
      .row {
        display: grid;
        align-items: center;
        column-gap: var(--boxel-sp-sm);
        min-height: 2.25rem;
        padding: var(--boxel-sp-4xs) var(--boxel-sp-sm);
        border-top: 1px solid var(--border);
      }
      .row.one {
        grid-template-columns: minmax(0, 1fr);
      }
      .op {
        grid-template-columns: minmax(0, 1fr) minmax(0, 1.4fr) auto;
      }
      .acts {
        display: inline-flex;
        gap: var(--boxel-sp-4xs);
        justify-content: end;
      }
      .steps {
        margin: var(--boxel-sp-4xs) 0;
        white-space: pre-line;
        line-height: 1.55;
      }
    </style>
  </template>
}

export class PermissionRequest extends CardDef {
  static displayName = 'Permission Request';
  static prefersWideFormat = true;
  static icon = ShieldCheckIcon;

  @field title = contains(StringField);
  @field reason = contains(TextAreaField);
  // the card whose operations need the approval
  @field target = linksTo(CardDef);
  @field operations = containsMany(StringField);
  @field keyName = contains(StringField);
  @field steps = contains(TextAreaField);

  @field cardTitle = contains(StringField, {
    computeVia: function (this: PermissionRequest) {
      return this.title ?? 'Permission request';
    },
  });

  static isolated = RequestView;
}
// touched for re-index
