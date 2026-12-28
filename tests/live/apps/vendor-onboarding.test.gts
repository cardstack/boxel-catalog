import { click, fillIn, waitUntil } from '@ember/test-helpers';
import { module, test } from 'qunit';

import {
  setupLocalIndexing,
  setupOnSave,
  setupAuthEndpoints,
  setupUserSubscription,
  setupAcceptanceTestRealm,
  SYSTEM_CARD_FIXTURE_CONTENTS,
  visitOperatorMode,
  type TestContextWithSave,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { setupApplicationTest } from '@cardstack/host/tests/helpers/setup';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/vendor-onboarding/';
const appModule = `${catalogRealmURL}cards/vendor-onboarding/vendor-onboarding-app`;
const profileModule = `${catalogRealmURL}cards/procurement/vendor-profile`;

function app() {
  return {
    data: {
      type: 'card',
      attributes: { cardInfo: { name: 'Vendor Onboarding' } },
      meta: { adoptsFrom: { module: appModule, name: 'VendorOnboardingApp' } },
    },
  };
}

function profile(
  companyName: string,
  status: string,
  extra: Record<string, unknown> = {},
) {
  return {
    data: {
      type: 'card',
      attributes: {
        companyName,
        status,
        insuranceExpiry: '2099-01-01',
        certifications: [],
        ...extra,
      },
      meta: { adoptsFrom: { module: profileModule, name: 'VendorProfile' } },
    },
  };
}

function appText(): string {
  return (
    document.querySelector('[data-test-app="vendor-onboarding"]')
      ?.textContent ?? ''
  );
}

function profileCount(): string | undefined {
  return document
    .querySelector('[data-test-profile-count]')
    ?.textContent?.replace(/\s+/g, ' ')
    .trim();
}

// Local midnight, `offset` days from today, plus an hour of that day
function day(offset: number, hour = 0): Date {
  let now = new Date();
  return new Date(
    now.getFullYear(),
    now.getMonth(),
    now.getDate() + offset,
    hour,
  );
}

// The yyyy-MM-dd a date field stores
function dateOnly(d: Date): string {
  let pad = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`;
}

function rows(section: string): string[] {
  return [
    ...document.querySelectorAll(
      `[data-test-section="${section}"] [data-test-row]`,
    ),
  ].map((r) => r.textContent?.replace(/\s+/g, ' ').trim() ?? '');
}

export function runTests() {
  module('Acceptance | Catalog | apps - vendor onboarding', function (hooks) {
    setupApplicationTest(hooks);
    setupLocalIndexing(hooks);
    setupOnSave(hooks);

    let mockMatrixUtils = setupMockMatrix(hooks, {
      loggedInAs: '@testuser:localhost',
      activeRealms: [realmURL],
    });

    hooks.beforeEach(function () {
      mockMatrixUtils.createAndJoinRoom({
        sender: '@testuser:localhost',
        name: 'room-test',
      });
      setupUserSubscription();
      setupAuthEndpoints();
    });

    async function open() {
      await visitOperatorMode({
        stacks: [
          [{ id: `${realmURL}VendorOnboardingApp/main`, format: 'isolated' }],
        ],
      });
      await waitUntil(
        () =>
          Boolean(
            document.querySelector('[data-test-app="vendor-onboarding"]'),
          ),
        {
          timeout: 30000,
        },
      );
    }

    test('it lays the sample profiles out on the vetting pipeline', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'VendorOnboardingApp/main.json': app(),
          'VendorProfile/helio.json': profile('Helio Freight', 'intake'),
          'VendorProfile/acme.json': profile('Acme Supply', 'onboarded'),
        },
      });
      await open();
      await waitUntil(() => appText().includes('Helio Freight'), {
        timeout: 30000,
      });

      assert.ok(
        appText().includes('Acme Supply'),
        'both profiles are on the board',
      );
      assert.strictEqual(
        profileCount(),
        '2 profiles',
        'the masthead counts the profiles',
      );
      assert.ok(
        appText().includes('1 profile waiting on your review'),
        'the masthead names what is waiting on the buyer',
      );
    });

    test('it renders an empty realm with a prompt to add a profile', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'VendorOnboardingApp/main.json': app(),
        },
      });
      await open();
      await waitUntil(() => appText().includes('No vendor profiles yet'), {
        timeout: 30000,
      });

      assert.strictEqual(
        profileCount(),
        '0 profiles',
        'the masthead counts no profiles',
      );
    });

    test('it counts days waiting in calendar days', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'VendorOnboardingApp/main.json': app(),
          'VendorProfile/helio.json': profile('Helio Freight', 'intake', {
            lifecycle: { createdAt: day(-1, 23).toISOString() },
          }),
        },
      });
      await open();
      await click('[data-test-tab="review"]');
      await waitUntil(() => rows('review').length === 1, { timeout: 30000 });

      assert
        .dom('[data-test-subtitle]')
        .includesText(
          'oldest has waited 1 day',
          'a profile added late yesterday has waited a day',
        );
    });

    test('it lists a credential as lapsed only once its last day has passed', async function (assert) {
      let certification = (name: string, expiresOn: Date) => ({
        name,
        issuer: 'Registrar',
        expiresOn: dateOnly(expiresOn),
      });
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'VendorOnboardingApp/main.json': app(),
          'VendorProfile/last-day.json': profile('Last Day Ltd', 'approved', {
            insuranceExpiry: dateOnly(day(0)),
            certifications: [certification('ISO 9001', day(0))],
          }),
          'VendorProfile/lapsed.json': profile('Lapsed Ltd', 'approved', {
            insuranceExpiry: dateOnly(day(-1)),
            certifications: [
              certification('ISO 14001', day(-1)),
              certification('ISO 27001', day(0)),
            ],
          }),
          'VendorProfile/uninsured.json': profile('Uninsured Ltd', 'intake', {
            insuranceExpiry: null,
          }),
        },
      });
      await open();
      await click('[data-test-tab="lapsed"]');
      await waitUntil(() => rows('lapsed').length > 0, { timeout: 30000 });

      let lapsed = rows('lapsed');
      assert.strictEqual(lapsed.length, 3, 'one row per lapsed credential');
      assert.ok(
        lapsed.some((r) => /Lapsed Ltd.*Insurance/.test(r)),
        'insurance that ran out yesterday is listed',
      );
      assert.ok(
        lapsed.some((r) => /Lapsed Ltd.*ISO 14001/.test(r)),
        'a certification that ran out yesterday is listed',
      );
      assert.ok(
        lapsed.some((r) => /Uninsured Ltd.*Not on file/.test(r)),
        'missing insurance is listed',
      );
      assert
        .dom('[data-test-subtitle]')
        .includesText(
          '2 profiles with a missing or expired credential',
          'the rows cover the same profiles the compliance check counts',
        );
    });

    test('adding a profile stamps when it was created', async function (this: TestContextWithSave, assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'VendorOnboardingApp/main.json': app(),
        },
      });
      await open();
      let saved: any;
      this.onSave((_url, doc) => {
        saved ??= doc;
      });
      let before = Date.now();
      await click('[data-test-add-profile]');
      await waitUntil(() => saved, { timeout: 30000 });

      let { status, lifecycle } = saved.data.attributes;
      assert.strictEqual(status, 'intake', 'the profile starts at intake');
      let createdAt = new Date(lifecycle.createdAt).getTime();
      assert.ok(
        createdAt >= before && createdAt <= Date.now(),
        'createdAt is the moment the profile was added',
      );
    });

    test('search filters the profiles ready to onboard by vendor and contact', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'VendorOnboardingApp/main.json': app(),
          'VendorProfile/helio.json': profile('Helio Freight', 'approved', {
            contactName: 'Maya Chen',
          }),
          'VendorProfile/acme.json': profile('Acme Supply', 'approved', {
            contactName: 'Tom Reyes',
          }),
        },
      });
      await open();
      await click('[data-test-tab="vendors"]');
      await waitUntil(() => rows('ready').length === 2, { timeout: 30000 });

      await fillIn('[data-test-search] input', 'helio');
      assert.strictEqual(rows('ready').length, 1, 'a vendor name narrows it');
      assert.ok(rows('ready')[0].includes('Helio Freight'));

      await fillIn('[data-test-search] input', 'reyes');
      assert.strictEqual(rows('ready').length, 1, 'a contact name narrows it');
      assert.ok(rows('ready')[0].includes('Acme Supply'));
    });
  });
}
