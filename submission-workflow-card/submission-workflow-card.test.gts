import { click } from '@ember/test-helpers';
import { module, test } from 'qunit';

import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { renderCard } from '@cardstack/host/tests/helpers/render-component';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import { getLoader } from '../tests/helpers/field-test-helpers';
import { LintWarningField } from './lint-warnings';
import {
  SubmissionWorkflowCard,
  hasPullRequest,
  resolveSubmissionWorkflowState,
  type WorkflowState,
} from './submission-workflow-card';

interface ResolveArgs {
  hasListing: boolean;
  hasPr: boolean;
  prActionLabel: string | null;
  ciAllPassed: boolean;
  ciHasFailure: boolean;
  ciInProgress: boolean;
  ciIsLoading: boolean;
  reviewState: string | null;
  isMerged: boolean;
  isClosed: boolean;
  lintStatus: string | null;
  lintErrors: string[];
  prCreationError: string | null;
  failedStep: string | null;
}

function resolve(overrides: Partial<ResolveArgs> = {}): WorkflowState {
  let args: ResolveArgs = {
    hasListing: false,
    hasPr: false,
    prActionLabel: null,
    ciAllPassed: false,
    ciHasFailure: false,
    ciInProgress: false,
    ciIsLoading: false,
    reviewState: null,
    isMerged: false,
    isClosed: false,
    lintStatus: null,
    lintErrors: [],
    prCreationError: null,
    failedStep: null,
    ...overrides,
  };
  return resolveSubmissionWorkflowState(
    args.hasListing,
    args.hasPr,
    args.prActionLabel,
    args.ciAllPassed,
    args.ciHasFailure,
    args.ciInProgress,
    args.ciIsLoading,
    args.reviewState,
    args.isMerged,
    args.isClosed,
    args.lintStatus,
    args.lintErrors,
    args.prCreationError,
    args.failedStep,
  );
}

function step(state: WorkflowState, key: string) {
  let found = state.steps.find((s) => s.key === key);
  if (!found) {
    throw new Error(`no step with key "${key}"`);
  }
  return found;
}

const REFERENCE_URL =
  'https://github.com/cardstack/boxel/blob/main/docs/card-definition-syntax.md#js-compute';

function warnings(count: number): LintWarningField[] {
  return Array.from(
    { length: count },
    (_, i) =>
      new LintWarningField({
        file: 'invoice/invoice.gts',
        line: i + 1,
        message: `Problem ${i + 1}`,
        referenceUrl: REFERENCE_URL,
      }),
  );
}

async function renderSubmission(
  attrs: ConstructorParameters<typeof SubmissionWorkflowCard>[0],
) {
  await renderCard(
    getLoader(),
    new SubmissionWorkflowCard({ title: 'Submit Invoice', ...attrs }),
    'isolated',
  );
}

const WARNINGS = '[data-test-lint-warnings]';
const WARNING_ROW = `${WARNINGS} [data-test-pretui-list-row]`;

export function runTests() {
  module('Rendering | submission workflow lint warnings', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    test('a pass with no warnings shows no warnings', async function (assert) {
      await renderSubmission({ lintStatus: 'passed', lintWarnings: [] });
      assert.dom(WARNINGS).doesNotExist();
    });

    test('a card saved without the warnings fields shows no warnings', async function (assert) {
      await renderSubmission({ lintStatus: 'passed', lintFixedCount: 2 });
      assert.dom().includesText('Auto-fixed 2 files');
      assert.dom(WARNINGS).doesNotExist();
    });

    test('a pass with one warning says where it is and that it stopped nothing', async function (assert) {
      await renderSubmission({
        lintStatus: 'passed',
        lintWarnings: warnings(1),
      });
      assert.dom(WARNINGS).includesText('1 definition warning');
      assert.dom(WARNINGS).doesNotIncludeText('1 definition warnings');
      assert.dom(WARNINGS).includesText('Warnings don’t stop a submission.');
      assert.dom(WARNING_ROW).exists({ count: 1 });
      assert.dom(WARNING_ROW).includesText('invoice/invoice.gts, line 1');
      assert.dom(WARNING_ROW).includesText('Problem 1');
      assert.dom(`${WARNING_ROW} a`).hasAttribute('href', REFERENCE_URL);
      assert.dom('[data-test-lint-warnings-toggle]').doesNotExist();
      assert.dom('[data-test-lint-warnings-partial]').doesNotExist();
    });

    test('a long list opens and closes', async function (assert) {
      await renderSubmission({
        lintStatus: 'passed',
        lintWarnings: warnings(6),
      });
      assert.dom(WARNINGS).includesText('6 definition warnings');
      assert.dom(WARNING_ROW).exists({ count: 5 });
      assert
        .dom('[data-test-lint-warnings-toggle]')
        .hasText('Show all 6')
        .hasAttribute('aria-expanded', 'false');

      await click('[data-test-lint-warnings-toggle]');
      assert.dom(WARNING_ROW).exists({ count: 6 });
      assert
        .dom('[data-test-lint-warnings-toggle]')
        .hasText('Show fewer')
        .hasAttribute('aria-expanded', 'true');

      await click('[data-test-lint-warnings-toggle]');
      assert.dom(WARNING_ROW).exists({ count: 5 });
    });

    test('a list that was cut short says how many warnings there were', async function (assert) {
      await renderSubmission({
        lintStatus: 'passed',
        lintWarnings: warnings(3),
        lintWarningCount: 40,
      });
      assert.dom(WARNINGS).includesText('40 definition warnings');
      assert
        .dom('[data-test-lint-warnings-partial]')
        .hasText('This card lists the first 3 of 40 warnings.');
    });

    test('a failure shows its errors apart from its warnings', async function (assert) {
      await renderSubmission({
        lintStatus: 'failed',
        lintErrors: ['invoice/invoice.gts:9:3 [no-undef] boom'],
        lintWarnings: warnings(2),
      });
      assert.dom('[data-test-lint-errors]').includesText('boom');
      assert.dom('[data-test-lint-errors]').doesNotIncludeText('Problem 1');
      assert.dom(WARNING_ROW).exists({ count: 2 });
      assert
        .dom(WARNINGS)
        .includesText('Only the lint errors stopped this submission.');
      assert.dom().includesText('1 unfixable lint error');
    });

    test('warnings from an earlier run are hidden while lint runs again', async function (assert) {
      await renderSubmission({
        lintStatus: 'in-progress',
        lintWarnings: warnings(2),
      });
      assert.dom(WARNINGS).doesNotExist();
    });
  });

  module('Unit | submission workflow state resolver', function () {
    module('baseline flow', function () {
      test('empty state starts at choose-listing', function (assert) {
        let state = resolve();
        assert.strictEqual(step(state, 'choose-listing').status, 'current');
        assert.strictEqual(step(state, 'create-pr').status, 'upcoming');
        assert.strictEqual(state.overallStatus, 'not-started');
        assert.strictEqual(state.progressPercent, 0);
      });

      test('listing chosen makes create-pr the current step', function (assert) {
        let state = resolve({ hasListing: true });
        assert.strictEqual(step(state, 'choose-listing').status, 'completed');
        assert.strictEqual(step(state, 'create-pr').status, 'current');
        assert.strictEqual(state.currentStepIndex, 1);
      });

      test('lint in progress before any PrCard exists', function (assert) {
        let state = resolve({ hasListing: true, lintStatus: 'in-progress' });
        let createPr = step(state, 'create-pr');
        assert.strictEqual(createPr.status, 'in-progress');
        assert.strictEqual(createPr.statusDetail, 'Linting files...');
      });

      test('lint failure blocks with an error count', function (assert) {
        let state = resolve({
          hasListing: true,
          lintStatus: 'failed',
          lintErrors: ['error one', 'error two'],
        });
        let createPr = step(state, 'create-pr');
        assert.strictEqual(createPr.status, 'blocked');
        assert.strictEqual(createPr.statusDetail, '2 unfixable lint errors');
        assert.strictEqual(state.overallStatus, 'blocked');
      });

      test('single lint error is not pluralized', function (assert) {
        let state = resolve({
          hasListing: true,
          lintStatus: 'failed',
          lintErrors: ['error one'],
        });
        assert.strictEqual(
          step(state, 'create-pr').statusDetail,
          '1 unfixable lint error',
        );
      });

      test('lint passed without a PrCard means creation is underway', function (assert) {
        let state = resolve({ hasListing: true, lintStatus: 'passed' });
        let createPr = step(state, 'create-pr');
        assert.strictEqual(createPr.status, 'in-progress');
        assert.strictEqual(createPr.statusDetail, 'Creating PR...');
      });

      test('collect-files failure names the failed step', function (assert) {
        let state = resolve({ hasListing: true, failedStep: 'collect-files' });
        let createPr = step(state, 'create-pr');
        assert.strictEqual(createPr.status, 'blocked');
        assert.strictEqual(createPr.statusDetail, 'Collecting files failed');
      });

      test('create-pr-card failure names the failed step', function (assert) {
        let state = resolve({
          hasListing: true,
          failedStep: 'create-pr-card',
          prCreationError: 'PR creation failed: boom',
        });
        assert.strictEqual(
          step(state, 'create-pr').statusDetail,
          'Creating PR card failed',
        );
      });

      test('linked PrCard with a clean run completes create-pr', function (assert) {
        let state = resolve({
          hasListing: true,
          hasPr: true,
          lintStatus: 'passed',
        });
        assert.strictEqual(step(state, 'create-pr').status, 'completed');
        assert.strictEqual(step(state, 'ci-checks').status, 'current');
      });

      test('ci flags drive the ci-checks step once a PrCard exists', function (assert) {
        let base = { hasListing: true, hasPr: true, lintStatus: 'passed' };
        assert.strictEqual(
          step(resolve({ ...base, ciIsLoading: true }), 'ci-checks').status,
          'in-progress',
          'loading state while checks are fetched',
        );
        assert.strictEqual(
          step(resolve({ ...base, ciInProgress: true }), 'ci-checks').status,
          'in-progress',
          'running checks',
        );
        assert.strictEqual(
          step(resolve({ ...base, ciAllPassed: true }), 'ci-checks').status,
          'completed',
          'all checks green',
        );
        assert.strictEqual(
          step(resolve({ ...base, ciHasFailure: true }), 'ci-checks').status,
          'blocked',
          'a failing check blocks',
        );
      });
    });

    module('retry with a linked PrCard (CS-12421)', function () {
      test('re-running lint shows in-progress instead of completed', function (assert) {
        let state = resolve({
          hasListing: true,
          hasPr: true,
          lintStatus: 'in-progress',
        });
        let createPr = step(state, 'create-pr');
        assert.strictEqual(createPr.status, 'in-progress');
        assert.strictEqual(createPr.statusDetail, 'Re-running lint…');
      });

      test('lint failure on retry blocks even though the PrCard is linked', function (assert) {
        let state = resolve({
          hasListing: true,
          hasPr: true,
          lintStatus: 'failed',
          lintErrors: ['error one', 'error two', 'error three'],
        });
        let createPr = step(state, 'create-pr');
        assert.strictEqual(createPr.status, 'blocked');
        assert.strictEqual(createPr.statusDetail, '3 unfixable lint errors');
        assert.strictEqual(state.overallStatus, 'blocked');
      });

      test('github-pr failure blocks the step so the icon agrees with the error box', function (assert) {
        let state = resolve({
          hasListing: true,
          hasPr: true,
          lintStatus: 'passed',
          prCreationError: 'PR creation failed: 401 from GitHub',
          failedStep: 'github-pr',
        });
        let createPr = step(state, 'create-pr');
        assert.strictEqual(createPr.status, 'blocked');
        assert.strictEqual(createPr.statusDetail, 'PR creation failed');
      });

      test('progress and current step regress while the retry runs', function (assert) {
        let clean = resolve({
          hasListing: true,
          hasPr: true,
          lintStatus: 'passed',
        });
        let retrying = resolve({
          hasListing: true,
          hasPr: true,
          lintStatus: 'in-progress',
        });
        assert.true(
          retrying.progressPercent < clean.progressPercent,
          `progress dips during the re-run (${retrying.progressPercent} < ${clean.progressPercent})`,
        );
        assert.strictEqual(
          retrying.currentStepIndex,
          1,
          'create-pr is the active step again',
        );
      });
    });

    module('tail states', function () {
      test('merged submission completes every step', function (assert) {
        let state = resolve({
          hasListing: true,
          hasPr: true,
          lintStatus: 'passed',
          ciAllPassed: true,
          reviewState: 'approved',
          isMerged: true,
        });
        assert.deepEqual(
          state.steps.map((s) => s.status),
          ['completed', 'completed', 'completed', 'completed', 'completed'],
        );
        assert.strictEqual(state.overallStatus, 'completed');
        assert.strictEqual(state.progressPercent, 100);
      });

      test('closed-without-merge blocks the merge step', function (assert) {
        let state = resolve({
          hasListing: true,
          hasPr: true,
          lintStatus: 'passed',
          ciAllPassed: true,
          isClosed: true,
        });
        assert.strictEqual(step(state, 'merge-catalog').status, 'blocked');
      });
    });

    module('PR found by its GitHub events', function () {
      test('a pull_request event counts as a PR without a prCard link', function (assert) {
        assert.true(hasPullRequest(false, true));
        assert.true(hasPullRequest(true, false));
        assert.false(hasPullRequest(false, false));
      });

      test('an unlinked submission with a merged PR completes every step', function (assert) {
        let state = resolve({
          hasListing: true,
          hasPr: hasPullRequest(false, true),
          lintStatus: 'passed',
          ciAllPassed: true,
          reviewState: 'approved',
          isMerged: true,
        });
        assert.deepEqual(
          state.steps.map((s) => s.status),
          ['completed', 'completed', 'completed', 'completed', 'completed'],
        );
      });
    });
  });
}
