import {
  CardDef,
  Component,
  FieldDef,
  contains,
  containsMany,
  linksTo,
  field,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import { concat } from '@ember/helper';
import { on } from '@ember/modifier';
import { htmlSafe } from '@ember/template';
import { tracked } from '@glimmer/tracking';
import { action } from '@ember/object';
import { eq } from '@cardstack/boxel-ui/helpers';
import { Alert } from '@cardstack/pretui/components/alert';
import { Button } from '@cardstack/pretui/components/button';
import SourceCode from '@cardstack/boxel-icons/source-code';
import RetrySubmissionWorkflowCommand from '@cardstack/boxel-host/commands/retry-submission-workflow';
import ShowCardCommand from '@cardstack/boxel-host/commands/show-card';

import { Listing } from '../catalog-app/listing/listing';
import { PrCard } from '../pr-card/pr-card';
import { PrCiStatusField } from '../pr-card/fields/ci-status-field';
import { PrReviewStatusField } from '../pr-card/fields/review-status-field';
import type { GithubEventCard } from '../github-event/github-event';
import { LintWarningField, LintWarnings } from './lint-warnings';

import {
  renderPrActionLabel,
  buildCiItems,
  buildLatestReviewByReviewer,
  computeLatestReviewState,
  buildGithubEventCardRef,
  searchEventQuery,
  buildRealmHrefs,
} from '../pr-card/utils';

// ── Step status types ──

type StepStatus =
  | 'completed'
  | 'current'
  | 'upcoming'
  | 'blocked'
  | 'in-progress';

export interface ResolvedStep {
  key: string;
  label: string;
  description: string;
  status: StepStatus;
  statusDetail?: string;
}

export interface WorkflowState {
  steps: ResolvedStep[];
  currentStepIndex: number;
  progressPercent: number;
  overallStatus: 'not-started' | 'in-progress' | 'blocked' | 'completed';
}

// ── Step definitions ──

const STEP_DEFINITIONS = [
  {
    key: 'choose-listing',
    label: 'Choose a Listing',
    description: 'Select the card, field, skill, or theme listing to submit',
  },
  {
    key: 'create-pr',
    label: 'Create PR',
    description: 'Create a GitHub pull request for the selected listing',
  },
  {
    key: 'ci-checks',
    label: 'CI Checks',
    description: 'Automated checks must pass before merge',
  },
  {
    key: 'reviewer-approve',
    label: 'Reviewer Approve',
    description: 'A reviewer with write access must approve the PR',
  },
  {
    key: 'merge-catalog',
    label: 'Merge into Catalog',
    description: 'The PR is merged and the listing is live in the catalog',
  },
];

// ── Helper: resolve live workflow state ──

// GitHub's own pull_request events for the branch prove the PR exists even
// when the workflow card's prCard link never saved.
export function hasPullRequest(
  prCardLinked: boolean,
  hasPullRequestEvent: boolean,
): boolean {
  return prCardLinked || hasPullRequestEvent;
}

export function resolveSubmissionWorkflowState(
  hasListing: boolean,
  hasPr: boolean,
  _prActionLabel: string | null,
  ciAllPassed: boolean,
  ciHasFailure: boolean,
  ciInProgress: boolean,
  ciIsLoading: boolean,
  reviewState: string | null,
  isMerged: boolean,
  isClosed: boolean,
  lintStatus: string | null,
  lintErrors: string[],
  prCreationError: string | null,
  failedStep: string | null,
): WorkflowState {
  let steps: ResolvedStep[] = [];
  let firstIncomplete = -1;

  for (let i = 0; i < STEP_DEFINITIONS.length; i++) {
    let def = STEP_DEFINITIONS[i];
    let completed = false;
    let blocked = false;
    let inProgress = false;
    let statusDetail: string | undefined;

    switch (def.key) {
      case 'choose-listing':
        completed = hasListing;
        break;
      case 'create-pr': {
        // A retry re-runs lint with the prior attempt's PrCard still linked,
        // and a github-pr failure records its error after the PrCard exists —
        // active and failed signals must outrank the link.
        let lintActive = lintStatus === 'in-progress';
        let lintFailed = lintStatus === 'failed';
        let prFailed = !!(prCreationError || failedStep);
        completed = hasPr && !lintActive && !lintFailed && !prFailed;
        if (lintActive) {
          inProgress = true;
          statusDetail = hasPr ? 'Re-running lint…' : 'Linting files...';
        } else if (lintFailed) {
          blocked = true;
          statusDetail = `${lintErrors.length} unfixable lint error${lintErrors.length === 1 ? '' : 's'}`;
        } else if (prFailed) {
          blocked = true;
          if (failedStep === 'collect-files') {
            statusDetail = 'Collecting files failed';
          } else if (failedStep === 'create-pr-card') {
            statusDetail = 'Creating PR card failed';
          } else if (failedStep === 'lint') {
            statusDetail = 'Lint failed';
          } else {
            statusDetail = 'PR creation failed';
          }
        } else if (!hasPr && lintStatus === 'passed') {
          inProgress = true;
          statusDetail = 'Creating PR...';
        }
        break;
      }
      case 'ci-checks':
        completed = hasPr && ciAllPassed;
        blocked = hasPr && ciHasFailure;
        if (hasPr && ciInProgress) {
          inProgress = true;
          statusDetail = 'Checks are running...';
        } else if (hasPr && ciIsLoading && !ciAllPassed && !ciHasFailure) {
          inProgress = true;
          statusDetail = 'Loading check status...';
        }
        break;
      case 'reviewer-approve':
        completed = hasPr && reviewState === 'approved';
        blocked = hasPr && reviewState === 'changes_requested';
        break;
      case 'merge-catalog':
        completed = isMerged;
        blocked = isClosed && !isMerged;
        break;
    }

    let status: StepStatus;
    if (completed) {
      status = 'completed';
    } else if (inProgress) {
      status = 'in-progress';
      if (firstIncomplete === -1) firstIncomplete = i;
    } else if (blocked) {
      status = 'blocked';
      if (firstIncomplete === -1) firstIncomplete = i;
    } else if (firstIncomplete === -1) {
      status = 'current';
      firstIncomplete = i;
    } else {
      status = 'upcoming';
    }

    steps.push({
      key: def.key,
      label: def.label,
      description: def.description,
      status,
      statusDetail,
    });
  }

  if (firstIncomplete === -1) {
    firstIncomplete = STEP_DEFINITIONS.length;
  }

  let completedCount = steps.filter((s) => s.status === 'completed').length;
  let total = steps.length;
  let progressPercent = Math.round((completedCount / total) * 100);

  let overallStatus: WorkflowState['overallStatus'];
  if (completedCount === total) {
    overallStatus = 'completed';
  } else if (steps.some((s) => s.status === 'blocked')) {
    overallStatus = 'blocked';
  } else if (completedCount > 0) {
    overallStatus = 'in-progress';
  } else {
    overallStatus = 'not-started';
  }

  return {
    steps,
    currentStepIndex: firstIncomplete,
    progressPercent,
    overallStatus,
  };
}

// ── Participant field ──

export class SubmissionParticipantField extends FieldDef {
  static displayName = 'Submission Participant';
  @field name = contains(StringField);
  @field role = contains(StringField);
  @field initials = contains(StringField);

  static embedded = class Embedded extends Component<typeof this> {
    <template>
      <div class='participant'>
        <span class='participant-avatar'>{{@model.initials}}</span>
        <div class='participant-info'>
          <span class='participant-name'>{{@model.name}}</span>
          <span class='participant-role'>{{@model.role}}</span>
        </div>
      </div>
      <style scoped>
        .participant {
          display: flex;
          align-items: center;
          gap: 0.5rem;
        }
        .participant-avatar {
          width: 1.75rem;
          height: 1.75rem;
          border-radius: 50%;
          background-color: var(--card);
          color: var(--card-foreground);
          display: flex;
          align-items: center;
          justify-content: center;
          font-size: 0.625rem;
          font-weight: 800;
          flex-shrink: 0;
        }
        .participant-info {
          display: flex;
          flex-direction: column;
          min-width: 0;
        }
        .participant-name {
          font-size: 0.75rem;
          font-weight: 600;
          color: var(--foreground);
        }
        .participant-role {
          font-size: 0.6875rem;
          color: var(--primary-ink);
        }
      </style>
    </template>
  };
}

// ── Isolated ──
class Isolated extends Component<typeof SubmissionWorkflowCard> {
  // ── Realm & card ref for live queries ──
  get realmHrefs() {
    return buildRealmHrefs(this.args.model[realmURL]?.href);
  }

  get githubEventCardRef() {
    return buildGithubEventCardRef(
      // @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
      import.meta.url,
      '../github-event/github-event',
    );
  }

  get prBranchName() {
    return (
      this.args.model.prCard?.branchName ?? this.args.model.branchName ?? null
    );
  }

  // ── Event queries ──
  get pullRequestEventQuery() {
    return searchEventQuery(
      this.githubEventCardRef,
      this.prBranchName,
      'pull_request',
    );
  }

  get checkRunEventQuery() {
    return searchEventQuery(
      this.githubEventCardRef,
      this.prBranchName,
      'check_run',
    );
  }

  get checkSuiteEventQuery() {
    return searchEventQuery(
      this.githubEventCardRef,
      this.prBranchName,
      'check_suite',
    );
  }

  get prReviewEventQuery() {
    return searchEventQuery(
      this.githubEventCardRef,
      this.prBranchName,
      'pull_request_review',
    );
  }

  // ── Live queries ──
  prEventData = this.args.context?.getCards(
    this,
    () => this.pullRequestEventQuery,
    () => this.realmHrefs,
    { isLive: true },
  );

  checkRunEventData = this.args.context?.getCards(
    this,
    () => this.checkRunEventQuery,
    () => this.realmHrefs,
    { isLive: true },
  );

  checkSuiteEventData = this.args.context?.getCards(
    this,
    () => this.checkSuiteEventQuery,
    () => this.realmHrefs,
    { isLive: true },
  );

  prReviewEventData = this.args.context?.getCards(
    this,
    () => this.prReviewEventQuery,
    () => this.realmHrefs,
    { isLive: true },
  );

  // ── Derived PR state ──
  get latestPrEvent(): GithubEventCard | null {
    return (this.prEventData?.instances[0] as GithubEventCard) ?? null;
  }

  get prActionLabel() {
    let event = this.latestPrEvent;
    return renderPrActionLabel(
      event?.action,
      event?.payload?.pull_request?.merged,
    );
  }

  get isMerged() {
    return this.prActionLabel === 'Merged';
  }

  get isClosed() {
    let label = this.prActionLabel;
    return label === 'Closed' || label === 'Merged';
  }

  get catalogListingUrl(): string | null {
    if (!this.isMerged) return null;
    let listing = this.args.model.listing;
    if (!listing?.id) return null;

    let listingRealmHref = listing[realmURL]?.href;
    if (!listingRealmHref) return null;

    let relativePath = listing.id.startsWith(listingRealmHref)
      ? listing.id.slice(listingRealmHref.length)
      : listing.id;

    let catalogRealmUrl = this.args.model.catalogRealmUrl;
    if (!catalogRealmUrl) return null;

    let base = catalogRealmUrl.endsWith('/')
      ? catalogRealmUrl
      : catalogRealmUrl + '/';
    return `${base}${relativePath}`;
  }

  // ── CI state ──
  get ciItems() {
    return buildCiItems(
      this.checkRunEventData?.instances ?? [],
      this.checkSuiteEventData?.instances ?? [],
    );
  }

  get ciAllPassed() {
    return (
      this.ciItems.length > 0 &&
      this.ciItems.every((i) => i.state === 'success')
    );
  }

  get ciHasFailure() {
    return this.ciItems.some((i) => i.state === 'failure');
  }

  get ciInProgress() {
    return this.ciItems.some((i) => i.state === 'in_progress');
  }

  get ciIsLoading() {
    return (
      (this.checkRunEventData?.isLoading ||
        this.checkSuiteEventData?.isLoading) ??
      false
    );
  }

  // ── Review state ──
  get latestReviewByReviewer() {
    return buildLatestReviewByReviewer(this.prReviewEventData?.instances ?? []);
  }

  get reviewState() {
    return computeLatestReviewState(this.latestReviewByReviewer);
  }

  // ── Workflow resolution ──
  get hasPr(): boolean {
    return hasPullRequest(!!this.args.model.prCard, !!this.latestPrEvent);
  }

  get workflowState(): WorkflowState {
    return resolveSubmissionWorkflowState(
      !!this.args.model.listing,
      this.hasPr,
      this.prActionLabel,
      this.ciAllPassed,
      this.ciHasFailure,
      this.ciInProgress,
      this.ciIsLoading,
      this.reviewState,
      this.isMerged,
      this.isClosed,
      this.args.model.lintStatus ?? null,
      this.args.model.lintErrors ?? [],
      this.args.model.prCreationError ?? null,
      this.args.model.failedStep ?? null,
    );
  }

  get overallStatusLabel(): string {
    switch (this.workflowState.overallStatus) {
      case 'completed':
        return 'Completed';
      case 'blocked':
        return 'Blocked';
      case 'in-progress':
        return 'In Progress';
      default:
        return 'Not Started';
    }
  }

  get lastStepIndex(): string {
    return String(this.workflowState.steps.length - 1);
  }

  get overallStatusTone(): string {
    switch (this.workflowState.overallStatus) {
      case 'completed':
        return 'success';
      case 'blocked':
        return 'danger';
      case 'in-progress':
        return 'active';
      default:
        return 'neutral';
    }
  }

  get isSourceListing(): boolean {
    return (
      !!this.args.model.listing &&
      !this.args.model.listing[realmURL]?.pathname?.includes('/catalog/')
    );
  }

  // ── Lint warnings ──
  get lintWarnings(): LintWarningField[] {
    return this.args.model.lintWarnings ?? [];
  }

  get showLintWarnings(): boolean {
    let { lintStatus } = this.args.model;
    return (
      this.lintWarnings.length > 0 &&
      (lintStatus === 'passed' || lintStatus === 'failed')
    );
  }

  // ── Retry support ──
  @tracked isRetrying = false;

  get canRetry(): boolean {
    return (
      !!this.args.context?.commandContext &&
      !!this.args.model.id &&
      !!this.args.model.roomId &&
      (!!this.args.model.prCreationError ||
        this.args.model.lintStatus === 'failed' ||
        !!this.args.model.failedStep)
    );
  }

  viewCatalogListing = () => {
    let url = this.catalogListingUrl;
    let commandContext = this.args.context?.commandContext;
    if (!url || !commandContext) return;
    new ShowCardCommand(commandContext).execute({
      cardId: url,
      format: 'isolated',
    });
  };

  @action
  async retrySubmission() {
    let commandContext = this.args.context?.commandContext;
    let workflowCardId = this.args.model.id;
    if (!commandContext || !workflowCardId || this.isRetrying) {
      return;
    }
    this.isRetrying = true;
    try {
      await new RetrySubmissionWorkflowCommand(commandContext).execute({
        workflowCardId,
      });
    } finally {
      this.isRetrying = false;
    }
  }

  <template>
    <div class='sw-layout'>

      {{! ── Main content ── }}
      <main class='sw-main'>
        <header class='sw-header'>
          <div class='sw-header-left'>
            <h1 class='sw-title'>{{@model.title}}</h1>
            <span
              class={{concat 'sw-status-pill ' this.overallStatusTone}}
            >{{this.overallStatusLabel}}</span>
          </div>
          {{#if @model.submittedBy}}
            <span class='sw-submitted-by'>by {{@model.submittedBy}}</span>
          {{/if}}
        </header>

        {{! ── Step tracker ── }}
        <div class='sw-steps'>
          {{#each this.workflowState.steps key='key' as |step idx|}}
            <div class={{concat 'sw-step ' step.status}}>
              <div class='sw-step-indicator'>
                {{#if (eq step.status 'completed')}}
                  <div class='sw-step-icon completed'>
                    <svg
                      width='12'
                      height='12'
                      viewBox='0 0 24 24'
                      fill='none'
                      stroke='currentColor'
                      stroke-width='3'
                    ><polyline points='20 6 9 17 4 12' /></svg>
                  </div>
                {{else if (eq step.status 'in-progress')}}
                  <div class='sw-step-icon in-progress'>
                    <div class='sw-step-spinner'></div>
                  </div>
                {{else if (eq step.status 'current')}}
                  <div class='sw-step-icon current'>
                    <div class='sw-step-pulse'></div>
                  </div>
                {{else if (eq step.status 'blocked')}}
                  <div class='sw-step-icon blocked'>
                    <svg
                      width='12'
                      height='12'
                      viewBox='0 0 24 24'
                      fill='none'
                      stroke='currentColor'
                      stroke-width='3'
                    ><line x1='18' y1='6' x2='6' y2='18' /><line
                        x1='6'
                        y1='6'
                        x2='18'
                        y2='18'
                      /></svg>
                  </div>
                {{else}}
                  <div class='sw-step-icon upcoming'>
                    <div class='sw-step-dot'></div>
                  </div>
                {{/if}}
                {{#if (eq idx this.lastStepIndex)}}
                  {{! last step, no connector }}
                {{else}}
                  <div class={{concat 'sw-step-connector ' step.status}}></div>
                {{/if}}
              </div>
              <div class='sw-step-content'>
                <div class='sw-step-label'>{{step.label}}</div>
                <div class='sw-step-description'>{{step.description}}</div>

                {{#if step.statusDetail}}
                  <div class={{concat 'sw-step-status-detail ' step.status}}>
                    {{#if (eq step.status 'in-progress')}}
                      <span class='sw-status-spinner-small'></span>
                    {{/if}}
                    {{step.statusDetail}}
                  </div>
                {{/if}}

                {{! ── Step detail cards ── }}
                {{#if (eq step.key 'choose-listing')}}
                  {{#if @model.listing}}
                    <div class='sw-fitted-card-container'>
                      {{#if this.isSourceListing}}
                        <span class='sw-source-badge'>
                          <SourceCode class='sw-source-icon' />
                          Source Listing
                        </span>
                      {{/if}}
                      <@fields.listing @format='fitted' />
                    </div>
                  {{/if}}
                {{/if}}

                {{#if (eq step.key 'create-pr')}}
                  {{#if (eq @model.lintStatus 'failed')}}
                    <Alert
                      class='sw-step-detail'
                      @tone='danger'
                      @title='Unfixable lint errors'
                      data-test-lint-errors
                    >
                      {{#each @model.lintErrors as |err|}}
                        <div class='sw-lint-error-line'>{{err}}</div>
                      {{/each}}
                    </Alert>
                  {{/if}}
                  {{#if @model.prCreationError}}
                    <Alert
                      class='sw-step-detail'
                      @tone='danger'
                      @title='PR creation failed'
                    >
                      <div class='sw-lint-error-line'>
                        {{@model.prCreationError}}
                      </div>
                    </Alert>
                  {{/if}}
                  {{#if this.canRetry}}
                    <div class='sw-step-detail sw-retry'>
                      <Button
                        @tone='primary'
                        @appearance='accent'
                        @busy={{this.isRetrying}}
                        @busyLabel='Retrying…'
                        {{on 'click' this.retrySubmission}}
                      >Retry</Button>
                    </div>
                  {{/if}}
                  {{#if (eq @model.lintStatus 'passed')}}
                    {{#if @model.lintFixedCount}}
                      <div class='sw-step-detail sw-lint-info'>
                        Auto-fixed
                        {{@model.lintFixedCount}}
                        file{{#if (eq @model.lintFixedCount 1)}}{{else}}s{{/if}}
                      </div>
                    {{/if}}
                  {{/if}}
                  {{#if this.showLintWarnings}}
                    <LintWarnings
                      class='sw-step-detail'
                      @warnings={{this.lintWarnings}}
                      @total={{@model.lintWarningCount}}
                      @lintFailed={{eq @model.lintStatus 'failed'}}
                    />
                  {{/if}}
                  {{#if @model.prCard}}
                    <div class='sw-step-detail sw-embedded-card-container'>
                      <@fields.prCard @format='embedded' />
                    </div>
                  {{/if}}
                {{/if}}

                {{#if (eq step.key 'ci-checks')}}
                  {{#if this.hasPr}}
                    <div class='sw-step-detail'>
                      <@fields.ciStatus />
                    </div>
                  {{/if}}
                {{/if}}

                {{#if (eq step.key 'reviewer-approve')}}
                  {{#if this.hasPr}}
                    <div class='sw-step-detail'>
                      <@fields.reviewStatus />
                    </div>
                  {{/if}}
                {{/if}}

                {{#if (eq step.key 'merge-catalog')}}
                  {{#if this.catalogListingUrl}}
                    <div class='sw-step-detail sw-catalog-link'>
                      <Button
                        @tone='primary'
                        @appearance='accent'
                        {{on 'click' this.viewCatalogListing}}
                      >View listing in catalog</Button>
                    </div>
                  {{/if}}
                {{/if}}
              </div>
            </div>
          {{/each}}
        </div>
      </main>

      {{! ── Sidebar ── }}
      <aside class='sw-sidebar'>
        {{! Progress donut }}
        <div class='sw-progress-section'>
          <div
            class={{concat 'sw-donut ' this.overallStatusTone}}
            style={{htmlSafe
              (concat '--pct:' this.workflowState.progressPercent ';')
            }}
          >
            <span
              class='sw-donut-pct'
            >{{this.workflowState.progressPercent}}%</span>
            <span class='sw-donut-label'>complete</span>
          </div>
        </div>

        {{! Step summary }}
        <div class='sw-sidebar-section'>
          <div class='sw-sidebar-heading'>Steps</div>
          {{#each this.workflowState.steps key='key' as |step|}}
            <div class={{concat 'sw-sidebar-step ' step.status}}>
              {{#if (eq step.status 'completed')}}
                <span class='sw-sidebar-icon completed'>
                  <svg
                    width='10'
                    height='10'
                    viewBox='0 0 24 24'
                    fill='none'
                    stroke='currentColor'
                    stroke-width='3'
                  ><polyline points='20 6 9 17 4 12' /></svg>
                </span>
              {{else if (eq step.status 'in-progress')}}
                <span class='sw-sidebar-icon in-progress'><span
                    class='sw-sidebar-spinner-small'
                  ></span></span>
              {{else if (eq step.status 'current')}}
                <span class='sw-sidebar-icon current'><span
                    class='sw-sidebar-dot current'
                  ></span></span>
              {{else if (eq step.status 'blocked')}}
                <span class='sw-sidebar-icon blocked'>
                  <svg
                    width='10'
                    height='10'
                    viewBox='0 0 24 24'
                    fill='none'
                    stroke='currentColor'
                    stroke-width='3'
                  ><line x1='18' y1='6' x2='6' y2='18' /><line
                      x1='6'
                      y1='6'
                      x2='18'
                      y2='18'
                    /></svg>
                </span>
              {{else}}
                <span class='sw-sidebar-icon upcoming'><span
                    class='sw-sidebar-dot upcoming'
                  ></span></span>
              {{/if}}
              <span class='sw-sidebar-step-label'>{{step.label}}</span>
            </div>
          {{/each}}
        </div>

        {{! Participants }}
        {{#if @model.participants.length}}
          <div class='sw-sidebar-section'>
            <div class='sw-sidebar-heading'>Participants</div>
            {{#each @model.participants as |p|}}
              <div class='sw-sidebar-participant'>
                <span class='sw-sidebar-avatar'>{{p.initials}}</span>
                <div class='sw-sidebar-participant-info'>
                  <span class='sw-sidebar-participant-name'>{{p.name}}</span>
                  <span class='sw-sidebar-participant-role'>{{p.role}}</span>
                </div>
              </div>
            {{/each}}
          </div>
        {{/if}}

        {{! Linked cards }}
        <div class='sw-sidebar-section'>
          <div class='sw-sidebar-heading'>Linked Cards</div>
          {{#if @model.listing}}
            <div class='sw-sidebar-fitted-card'>
              {{#if this.isSourceListing}}
                <span class='sw-source-badge'>
                  <SourceCode class='sw-source-icon' />
                  Source Listing
                </span>
              {{/if}}
              <@fields.listing @format='fitted' />
            </div>
          {{/if}}
          {{#if @model.prCard}}
            <div class='sw-sidebar-fitted-card'>
              <@fields.prCard @format='fitted' />
            </div>
          {{/if}}
          {{#unless @model.listing}}
            {{#unless @model.prCard}}
              <div class='sw-sidebar-empty'>No cards linked yet</div>
            {{/unless}}
          {{/unless}}
        </div>
      </aside>

    </div>

    <style scoped>
      /* ── Layout ── */
      .sw-layout {
        --font: ui-sans-serif, system-ui, -apple-system, 'Segoe UI', sans-serif;

        display: grid;
        grid-template-columns: minmax(0, 1fr) 17.5rem;
        height: 100%;
        width: 100%;
        font-family: var(--font);
        overflow: hidden;
        background-color: var(--canvas);
        color: var(--foreground);
      }

      /* ── Main content ── */
      .sw-main {
        display: flex;
        flex-direction: column;
        overflow-y: auto;
        border-right: 1px solid var(--border);
      }

      .sw-header {
        display: flex;
        align-items: center;
        justify-content: space-between;
        padding: 1.25rem 1.5rem;
        border-bottom: 1px solid var(--border);
        flex-shrink: 0;
      }
      .sw-header-left {
        display: flex;
        align-items: center;
        gap: 0.75rem;
        min-width: 0;
      }
      .sw-title {
        margin: 0;
        font-size: 1rem;
        font-weight: 700;
        color: var(--foreground);
        white-space: nowrap;
        overflow: hidden;
        text-overflow: ellipsis;
      }
      .sw-status-pill {
        font-size: 0.625rem;
        font-weight: 700;
        letter-spacing: 0.04em;
        text-transform: uppercase;
        padding: 0.1875rem 0.625rem;
        border-radius: 62.4375rem;
        flex-shrink: 0;
      }
      .sw-status-pill.success {
        background-color: color-mix(in oklch, var(--success) 12%, transparent);
        color: var(--success-ink);
      }
      .sw-status-pill.danger {
        background-color: color-mix(
          in oklch,
          var(--destructive) 10%,
          transparent
        );
        color: var(--destructive-ink);
      }
      .sw-status-pill.active {
        background-color: color-mix(in oklch, var(--primary) 10%, transparent);
        color: var(--primary-ink);
      }
      .sw-status-pill.neutral {
        background-color: var(--card);
        color: var(--primary-ink);
      }

      .sw-submitted-by {
        font-size: 0.75rem;
        color: var(--primary-ink);
        flex-shrink: 0;
      }

      /* ── Step tracker ── */
      .sw-steps {
        padding: 1.75rem 1.5rem;
        display: flex;
        flex-direction: column;
      }

      .sw-step {
        display: flex;
        gap: 1rem;
        min-height: 5rem;
      }
      .sw-step:last-child {
        min-height: auto;
      }

      .sw-step-indicator {
        display: flex;
        flex-direction: column;
        align-items: center;
        flex-shrink: 0;
        width: 1.75rem;
      }

      .sw-step-icon {
        width: 1.75rem;
        height: 1.75rem;
        border-radius: 50%;
        display: flex;
        align-items: center;
        justify-content: center;
        flex-shrink: 0;
        position: relative;
      }
      .sw-step-icon.completed {
        background-color: var(--success);
        color: var(--success-foreground);
      }
      .sw-step-icon.current {
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
      .sw-step-icon.blocked {
        background-color: var(--destructive);
        color: var(--destructive-foreground);
      }
      .sw-step-icon.in-progress {
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
      .sw-step-icon.upcoming {
        background-color: var(--card);
        color: var(--card-foreground);
        border: 2px solid var(--border);
      }

      .sw-step-spinner {
        width: 0.875rem;
        height: 0.875rem;
        border: 2px solid var(--border);
        border-top-color: var(--border);
        border-radius: 50%;
        animation: stepSpin 0.8s linear infinite;
      }

      .sw-step-pulse {
        width: 0.625rem;
        height: 0.625rem;
        border-radius: 50%;
        background-color: var(--card);
        color: var(--card-foreground);
        animation: stepPulse 2s ease-in-out infinite;
      }

      .sw-step-dot {
        width: 0.5rem;
        height: 0.5rem;
        border-radius: 50%;
        background-color: var(--border);
      }

      .sw-step-connector {
        flex: 1;
        width: 2px;
        min-height: 1.25rem;
        margin: 0.25rem 0;
      }
      .sw-step-connector.completed {
        background-color: var(--success);
        color: var(--success-foreground);
      }
      .sw-step-connector.current {
        background: linear-gradient(to bottom, var(--primary), var(--border));
      }
      .sw-step-connector.in-progress {
        background: linear-gradient(to bottom, var(--primary), var(--border));
      }
      .sw-step-connector.blocked {
        background: linear-gradient(to bottom, var(--card), var(--border));
      }
      .sw-step-connector.upcoming {
        background-color: var(--border);
      }

      .sw-step-content {
        flex: 1;
        min-width: 0;
        padding-bottom: 1.5rem;
      }
      .sw-step:last-child .sw-step-content {
        padding-bottom: 0;
      }

      .sw-step-label {
        font-size: 0.875rem;
        font-weight: 600;
        color: var(--foreground);
        margin-bottom: 2px;
      }
      .sw-step.completed .sw-step-label {
        color: var(--primary-ink);
      }
      .sw-step.upcoming .sw-step-label {
        color: var(--primary-ink);
      }

      .sw-step-description {
        font-size: 0.75rem;
        color: var(--primary-ink);
        line-height: 1.4;
      }

      /* ── Step status detail ── */
      .sw-step-status-detail {
        display: flex;
        align-items: center;
        gap: 0.375rem;
        margin-top: 0.375rem;
        font-size: 0.75rem;
        font-weight: 600;
        line-height: 1.4;
      }
      .sw-step-status-detail.in-progress {
        color: var(--primary-ink);
      }
      .sw-step-status-detail.blocked {
        color: var(--destructive-ink);
      }

      .sw-status-spinner-small {
        width: 0.75rem;
        height: 0.75rem;
        border: 2px solid color-mix(in oklch, var(--primary) 25%, transparent);
        border-top-color: var(--primary);
        border-radius: 50%;
        animation: stepSpin 0.8s linear infinite;
        flex-shrink: 0;
      }

      /* ── Step detail cards ── */
      .sw-step-detail {
        margin-top: 0.625rem;
      }

      .sw-fitted-card-container {
        position: relative;
        max-width: 22.5rem;
        height: 11.25rem;
        border-radius: 0.625rem;
        border: 1px solid var(--border);
        box-shadow: 0 2px 8px
          color-mix(in oklch, var(--shadow-color) 6%, transparent);
        margin-top: 0.9375rem;
        overflow: visible;
      }

      .sw-fitted-card-container > :not(.sw-source-badge) {
        border-radius: inherit;
        overflow: hidden;
      }

      .sw-source-badge {
        position: absolute;
        top: -0.625rem;
        right: 0.625rem;
        display: flex;
        align-items: center;
        justify-content: center;
        gap: 0.1875rem;
        background-color: var(--warning);
        color: var(--warning-foreground);
        font: 600 var(--boxel-font-sm);
        padding: 0.1875rem 0.625rem;
        border-radius: 0.25rem;
        z-index: 15;
        white-space: nowrap;
        letter-spacing: 0.1px;
        text-transform: uppercase;
        font-size: 0.625rem;
        box-shadow: 0 2px 4px
          color-mix(in oklch, var(--warning) 20%, transparent);
        border: none;
      }

      .sw-source-icon {
        width: 0.625rem;
        height: 0.625rem;
        flex-shrink: 0;
      }

      .sw-embedded-card-container {
        max-width: 100%;
        border-radius: 0.625rem;
        overflow: hidden;
        border: 1px solid var(--border);
        box-shadow: 0 2px 8px
          color-mix(in oklch, var(--shadow-color) 6%, transparent);
      }

      .sw-lint-error-line {
        font-family: var(--font-mono);
        padding: var(--boxel-sp-6xs) 0;
        overflow-wrap: break-word;
      }
      .sw-lint-info {
        font-size: 0.75rem;
        color: var(--success-ink);
        font-weight: 600;
      }

      /* ── Sidebar ── */
      .sw-sidebar {
        display: flex;
        flex-direction: column;
        background-color: var(--sidebar);
        color: var(--sidebar-foreground);
        overflow-y: auto;
      }

      .sw-progress-section {
        display: flex;
        align-items: center;
        justify-content: center;
        padding: 1.5rem 1rem 1.25rem;
        border-bottom: 1px solid var(--border);
        background-color: var(--card);
        color: var(--card-foreground);
      }

      .sw-donut {
        --pct: 0;
        width: 6.875rem;
        height: 6.875rem;
        border-radius: 50%;
        background:
          radial-gradient(closest-side, var(--card) 72%, transparent 74%),
          conic-gradient(var(--ring) calc(var(--pct) * 1%), var(--card) 0);
        display: flex;
        flex-direction: column;
        align-items: center;
        justify-content: center;
        box-shadow: 0 8px 24px
          color-mix(in oklch, var(--shadow-color) 6%, transparent);
      }

      .sw-donut-pct {
        font-size: 1.25rem;
        font-weight: 800;
        color: var(--foreground);
        line-height: 1;
      }
      .sw-donut-label {
        font-size: 0.625rem;
        color: var(--primary-ink);
        letter-spacing: 0.04em;
      }

      /* ── Sidebar sections ── */
      .sw-sidebar-section {
        padding: 1rem;
        border-bottom: 1px solid var(--border);
        background-color: var(--card);
        color: var(--card-foreground);
      }
      .sw-sidebar-heading {
        font-size: 0.625rem;
        font-weight: 700;
        letter-spacing: 0.08em;
        text-transform: uppercase;
        color: var(--primary-ink);
        margin-bottom: 0.625rem;
      }

      /* ── Sidebar steps ── */
      .sw-sidebar-step {
        display: flex;
        align-items: center;
        gap: 0.5rem;
        padding: 0.3125rem 0;
      }

      .sw-sidebar-icon {
        width: 1.125rem;
        height: 1.125rem;
        border-radius: 50%;
        display: flex;
        align-items: center;
        justify-content: center;
        flex-shrink: 0;
      }
      .sw-sidebar-icon.completed {
        background-color: var(--success);
        color: var(--success-foreground);
      }
      .sw-sidebar-icon.in-progress {
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
      .sw-sidebar-icon.current {
        background-color: var(--primary);
        color: var(--primary-foreground);
      }
      .sw-sidebar-icon.blocked {
        background-color: var(--destructive);
        color: var(--destructive-foreground);
      }

      .sw-sidebar-spinner-small {
        width: 0.5rem;
        height: 0.5rem;
        border: 1.5px solid var(--border);
        border-top-color: var(--border);
        border-radius: 50%;
        animation: stepSpin 0.8s linear infinite;
      }
      .sw-sidebar-icon.upcoming {
        border: 2px solid var(--border);
      }

      .sw-sidebar-dot {
        width: 0.375rem;
        height: 0.375rem;
        border-radius: 50%;
      }
      .sw-sidebar-dot.current {
        background-color: var(--card);
        color: var(--card-foreground);
      }
      .sw-sidebar-dot.upcoming {
        background-color: var(--border);
      }

      .sw-sidebar-step-label {
        font-size: 0.75rem;
        color: var(--foreground);
      }
      .sw-sidebar-step.completed .sw-sidebar-step-label {
        color: var(--primary-ink);
        text-decoration: line-through;
        opacity: 0.7;
      }
      .sw-sidebar-step.in-progress .sw-sidebar-step-label {
        font-weight: 700;
        color: var(--primary-ink);
      }
      .sw-sidebar-step.current .sw-sidebar-step-label {
        font-weight: 700;
      }
      .sw-sidebar-step.upcoming .sw-sidebar-step-label {
        color: var(--primary-ink);
      }

      /* ── Sidebar participants ── */
      .sw-sidebar-participant {
        display: flex;
        align-items: center;
        gap: 0.5rem;
        padding: 0.3125rem 0;
      }
      .sw-sidebar-avatar {
        width: 1.75rem;
        height: 1.75rem;
        border-radius: 50%;
        background-color: var(--card);
        color: var(--card-foreground);
        display: flex;
        align-items: center;
        justify-content: center;
        font-size: 0.625rem;
        font-weight: 800;
        flex-shrink: 0;
      }
      .sw-sidebar-participant-info {
        display: flex;
        flex-direction: column;
        min-width: 0;
      }
      .sw-sidebar-participant-name {
        font-size: 0.75rem;
        font-weight: 600;
        color: var(--foreground);
      }
      .sw-sidebar-participant-role {
        font-size: 0.6875rem;
        color: var(--primary-ink);
      }

      /* ── Sidebar linked cards ── */
      .sw-sidebar-fitted-card {
        position: relative;
        height: 4.375rem;
        border-radius: 0.5rem;
        border: 1px solid var(--border);
        margin-bottom: 0.375rem;
        overflow: visible;
      }

      .sw-sidebar-fitted-card > :not(.sw-source-badge) {
        border-radius: inherit;
        overflow: hidden;
      }
      .sw-sidebar-empty {
        font-size: 0.75rem;
        color: var(--primary-ink);
      }

      /* ── Animations ── */
      @keyframes stepSpin {
        to {
          transform: rotate(360deg);
        }
      }
      @keyframes stepPulse {
        0%,
        100% {
          opacity: 1;
          transform: scale(1);
        }
        50% {
          opacity: 0.6;
          transform: scale(0.85);
        }
      }

      /* ── Catalog link ── */
      .sw-catalog-link {
        margin-top: 0.5rem;
      }

      /* ── Responsive ── */
      @media (max-width: 800px) {
        .sw-layout {
          grid-template-columns: 1fr;
          background-color: var(--canvas);
          color: var(--foreground);
        }
        .sw-sidebar {
          display: none;
          background-color: var(--sidebar);
          color: var(--sidebar-foreground);
        }
      }
    </style>
  </template>
}

// ── Main Card ──
export class SubmissionWorkflowCard extends CardDef {
  static displayName = 'Submission Workflow';
  static prefersWideFormat = true;

  // ── Identity ──
  @field title = contains(StringField);
  @field submittedBy = contains(StringField);

  // ── Submission data ──
  @field roomId = contains(StringField);
  @field branchName = contains(StringField);
  @field catalogRealmUrl = contains(StringField);

  // ── Links to real cards ──
  @field listing = linksTo(() => Listing, {
    searchable: ['categories', 'images', 'license', 'skills', 'specs', 'tags'],
  });
  @field prCard = linksTo(() => PrCard, { searchable: true });

  // ── Lint status ──
  @field lintStatus = contains(StringField); // 'pending' | 'in-progress' | 'passed' | 'failed'
  @field lintErrors = containsMany(StringField);
  @field lintFixedCount = contains(NumberField);
  // Definition warnings, which never stop a submission. The list may hold only
  // the first of them; lintWarningCount is how many there were.
  @field lintWarnings = containsMany(LintWarningField);
  @field lintWarningCount = contains(NumberField);

  @field prCreationError = contains(StringField);
  // 'collect-files' | 'lint' | 'create-pr-card' | 'github-pr'
  @field failedStep = contains(StringField);

  // ── Participants ──
  @field participants = containsMany(SubmissionParticipantField);

  // ── Computed title ──
  @field cardTitle = contains(StringField, {
    computeVia: function (this: SubmissionWorkflowCard) {
      return this.title ?? this.listing?.name ?? 'Submission Workflow';
    },
  });

  // ── Status fields (reuse PR card field components) ──
  @field ciStatus = contains(PrCiStatusField, {
    computeVia: function (this: SubmissionWorkflowCard) {
      let bn = this.prCard?.branchName ?? this.branchName;
      let f = new PrCiStatusField();
      f.branchName = bn;
      return f;
    },
  });

  @field reviewStatus = contains(PrReviewStatusField, {
    computeVia: function (this: SubmissionWorkflowCard) {
      let bn = this.prCard?.branchName ?? this.branchName;
      let f = new PrReviewStatusField();
      f.branchName = bn;
      return f;
    },
  });

  // ── Isolated: Full workflow view ──

  static isolated = Isolated;

  // ── Fitted: Compact tile ──

  static fitted = class Fitted extends Component<
    typeof SubmissionWorkflowCard
  > {
    get hasListing() {
      return !!this.args.model.listing;
    }

    get hasPr() {
      return !!this.args.model.prCard;
    }

    get listingName() {
      return this.args.model.listing?.name ?? 'No listing';
    }

    get stepCount() {
      return STEP_DEFINITIONS.length;
    }

    // Simplified progress without live queries for the fitted card
    get basicProgress(): number {
      let completed = 0;
      if (this.hasListing) completed++;
      if (this.hasPr) completed++;
      return Math.round((completed / this.stepCount) * 100);
    }

    get statusLabel(): string {
      if (!this.hasListing) return 'Not Started';
      if (!this.hasPr) return 'Listing Selected';
      return 'PR Created';
    }

    <template>
      <div class='sw-fitted'>
        <div class='sw-fitted-top'>
          <span class='sw-fitted-status'>{{this.statusLabel}}</span>
          <div
            class='sw-fitted-ring'
            style={{htmlSafe (concat '--pct:' this.basicProgress ';')}}
          ></div>
        </div>
        <div class='sw-fitted-title'>{{@model.title}}</div>
        <div class='sw-fitted-subtitle'>{{this.listingName}}</div>
        {{#if @model.submittedBy}}
          <div class='sw-fitted-meta'>
            <svg
              width='12'
              height='12'
              viewBox='0 0 24 24'
              fill='none'
              stroke='currentColor'
              stroke-width='2'
            ><path d='M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2' /><circle
                cx='12'
                cy='7'
                r='4'
              /></svg>
            {{@model.submittedBy}}
          </div>
        {{/if}}
      </div>

      <style scoped>
        .sw-fitted {
          width: 100%;
          height: 100%;
          box-sizing: border-box;
          background: linear-gradient(
            160deg,
            color-mix(in oklch, var(--card) 72%, var(--shadow-color)) 0%,
            color-mix(in oklch, var(--card) 88%, var(--shadow-color)) 50%,
            var(--card) 100%
          );
          color: var(--card-foreground);
          padding: 0.875rem 1rem;
          display: flex;
          flex-direction: column;
          font-family:
            ui-sans-serif,
            system-ui,
            -apple-system,
            'Segoe UI',
            sans-serif;
          overflow: hidden;
        }
        .sw-fitted-top {
          display: flex;
          align-items: center;
          justify-content: space-between;
          margin-bottom: 0.5rem;
        }
        .sw-fitted-status {
          font-size: 0.5625rem;
          font-weight: 700;
          letter-spacing: 0.06em;
          text-transform: uppercase;
          padding: 2px 0.4375rem;
          border-radius: 0.25rem;
          background-color: color-mix(
            in oklch,
            var(--primary) 18%,
            transparent
          );
          color: var(--primary-ink);
        }
        .sw-fitted-ring {
          --pct: 0;
          --track-c: var(--hover);
          width: 1.75rem;
          height: 1.75rem;
          border-radius: 50%;
          flex-shrink: 0;
          background:
            radial-gradient(closest-side, var(--card) 64%, transparent 66%),
            conic-gradient(
              var(--primary) calc(var(--pct) * 1%),
              var(--track-c) 0
            );
        }
        .sw-fitted-title {
          font-size: 0.8125rem;
          font-weight: 700;
          color: var(--card-foreground);
          margin-bottom: 2px;
          line-height: 1.35;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
        .sw-fitted-subtitle {
          font-size: 0.6875rem;
          color: color-mix(in oklch, var(--card-foreground) 40%, transparent);
          margin-bottom: 0.5rem;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
        .sw-fitted-meta {
          display: flex;
          align-items: center;
          gap: 0.3125rem;
          font-size: 0.6875rem;
          color: color-mix(in oklch, var(--card-foreground) 35%, transparent);
          margin-top: auto;
        }
      </style>
    </template>
  };

  // ── Embedded: Inline summary ──

  static embedded = class Embedded extends Component<
    typeof SubmissionWorkflowCard
  > {
    get listingName() {
      return this.args.model.listing?.name ?? 'No listing';
    }

    get hasListing() {
      return !!this.args.model.listing;
    }

    get hasPr() {
      return !!this.args.model.prCard;
    }

    get basicProgress(): number {
      let completed = 0;
      if (this.hasListing) completed++;
      if (this.hasPr) completed++;
      return Math.round((completed / STEP_DEFINITIONS.length) * 100);
    }

    <template>
      <div class='sw-embed'>
        <span class='sw-embed-pill'>Submission</span>
        <span class='sw-embed-title'>{{@model.title}}</span>
        <div class='sw-embed-ring-wrap'>
          <div
            class='sw-embed-ring'
            style={{htmlSafe (concat '--pct:' this.basicProgress ';')}}
          ></div>
          <span class='sw-embed-pct'>{{this.basicProgress}}%</span>
        </div>
      </div>

      <style scoped>
        .sw-embed {
          display: flex;
          align-items: center;
          gap: 0.5rem;
          padding: 0.625rem 0.875rem;
          background: linear-gradient(
            135deg,
            color-mix(in oklch, var(--card) 78%, var(--shadow-color)) 0%,
            var(--card) 100%
          );
          color: var(--card-foreground);
          border-radius: 0.625rem;
          font-family:
            ui-sans-serif,
            system-ui,
            -apple-system,
            sans-serif;
        }
        .sw-embed-pill {
          font-size: 0.5625rem;
          font-weight: 700;
          letter-spacing: 0.06em;
          text-transform: uppercase;
          padding: 2px 0.375rem;
          border-radius: 0.25rem;
          flex-shrink: 0;
          background-color: color-mix(
            in oklch,
            var(--primary) 18%,
            transparent
          );
          color: var(--primary-ink);
        }
        .sw-embed-title {
          font-size: 0.8125rem;
          font-weight: 700;
          flex: 1;
          min-width: 0;
          white-space: nowrap;
          overflow: hidden;
          text-overflow: ellipsis;
        }
        .sw-embed-ring-wrap {
          display: flex;
          align-items: center;
          gap: 0.25rem;
          flex-shrink: 0;
        }
        .sw-embed-ring {
          --pct: 0;
          --track-c: var(--hover);
          width: 1.25rem;
          height: 1.25rem;
          border-radius: 50%;
          background:
            radial-gradient(closest-side, var(--card) 65%, transparent 67%),
            conic-gradient(
              var(--primary) calc(var(--pct) * 1%),
              var(--track-c) 0
            );
        }
        .sw-embed-pct {
          font-size: 0.625rem;
          color: color-mix(in oklch, var(--card-foreground) 50%, transparent);
        }
      </style>
    </template>
  };
}
