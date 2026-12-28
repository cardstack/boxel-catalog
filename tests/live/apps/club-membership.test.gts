import { click, waitUntil } from '@ember/test-helpers';
import { getService } from '@universal-ember/test-support';
import { module, test } from 'qunit';

import {
  setupLocalIndexing,
  setupOnSave,
  setupAuthEndpoints,
  setupUserSubscription,
  setupAcceptanceTestRealm,
  SYSTEM_CARD_FIXTURE_CONTENTS,
  visitOperatorMode,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { setupApplicationTest } from '@cardstack/host/tests/helpers/setup';

import { rri } from '@cardstack/runtime-common';

import type { Member } from '../../../cards/club-membership/member';
import type { Booking } from '../../../cards/events/booking';

// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const realmURL = 'http://test-realm/club-membership/';
const clubModule = `${catalogRealmURL}cards/club-membership/club-membership`;
const memberModule = `${catalogRealmURL}cards/club-membership/member`;
const matchModule = `${catalogRealmURL}cards/club-membership/match`;
const bookingModule = `${catalogRealmURL}cards/events/booking`;
const contactModule = `${catalogRealmURL}cards/crm/contact`;
const attendanceModule = `${catalogRealmURL}cards/club-membership/commands/record-attendance-command`;
const ledgerRef = {
  module: rri(`${catalogRealmURL}cards/loyalty/loyalty-account`),
  name: 'PointsTransaction',
};

function club(clubName = 'Example FC') {
  return {
    data: {
      type: 'card',
      attributes: { clubName },
      meta: { adoptsFrom: { module: clubModule, name: 'ClubMembership' } },
    },
  };
}

function link(id: string) {
  return { links: { self: `${realmURL}${id}` } };
}

function contact(firstName: string) {
  return {
    data: {
      type: 'card',
      attributes: { firstName },
      meta: { adoptsFrom: { module: contactModule, name: 'Contact' } },
    },
  };
}

function booking(
  attributes: Record<string, unknown>,
  { holder, event }: { holder?: string; event: string },
) {
  return {
    data: {
      type: 'card',
      attributes: { quantity: 2, ...attributes },
      relationships: {
        event: link(event),
        ...(holder ? { holder: link(holder) } : {}),
      },
      meta: { adoptsFrom: { module: bookingModule, name: 'Booking' } },
    },
  };
}

function member(
  memberNumber: string,
  tier: string,
  pointsBalance: number,
  { holder, status = 'Active' }: { holder?: string; status?: string } = {},
) {
  return {
    data: {
      type: 'card',
      attributes: { memberNumber, tier, status, pointsBalance },
      ...(holder ? { relationships: { holder: link(holder) } } : {}),
      meta: { adoptsFrom: { module: memberModule, name: 'Member' } },
    },
  };
}

function match(opponent: string) {
  return {
    data: {
      type: 'card',
      attributes: {
        opponent,
        homeAway: 'Home',
        competition: 'League',
        kind: 'Match',
        status: 'Scheduled',
        startsAt: '2099-09-12T14:00:00.000Z',
        ticketsSold: 100,
        capacity: { total: 1000, unit: 'seats', allocations: [] },
      },
      meta: { adoptsFrom: { module: matchModule, name: 'Match' } },
    },
  };
}

function clubText(): string {
  return (
    document.querySelector('[data-test-app="club-membership"]')?.textContent ??
    ''
  );
}

export function runTests() {
  module('Acceptance | Catalog | apps - club membership', function (hooks) {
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
          [{ id: `${realmURL}ClubMembership/main`, format: 'isolated' }],
        ],
      });
      await waitUntil(
        () =>
          Boolean(document.querySelector('[data-test-app="club-membership"]')),
        { timeout: 30000 },
      );
    }

    test('it opens the dashboard on the sample season', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ClubMembership/main.json': club(),
          'Member/gold.json': member('TEST-0001', 'Gold', 1200),
          'Member/silver.json': member('TEST-0002', 'Silver', 300),
          'Match/riverton.json': match('Riverton Rovers'),
        },
      });
      await open();
      await waitUntil(
        () =>
          document
            .querySelector('[data-test-fixture-row]')
            ?.textContent?.includes('Riverton Rovers'),
        { timeout: 30000 },
      );

      assert.ok(
        clubText().includes('Example FC'),
        'the masthead names the club',
      );
      assert
        .dom('[data-test-tiers]')
        .exists('the dashboard shows the tier breakdown');
      assert
        .dom('[data-test-next-fixture]')
        .exists('the dashboard leads with the next fixture');
    });

    test('it renders an empty realm without a next fixture', async function (assert) {
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ClubMembership/main.json': club(),
        },
      });
      await open();
      await waitUntil(
        () => Boolean(document.querySelector('[data-test-no-fixture]')),
        { timeout: 30000 },
      );

      assert.dom('[data-test-fixture-row]').doesNotExist('no fixture row');
    });

    test('the console counts what is owed and shows the box office tally', async function (assert) {
      let event = 'Match/riverton';
      await setupAcceptanceTestRealm({
        realmURL,
        mockMatrixUtils,
        contents: {
          ...SYSTEM_CARD_FIXTURE_CONTENTS,
          'ClubMembership/main.json': club('  '),
          'Match/riverton.json': match('Riverton Rovers'),
          'Booking/paid.json': booking({ paymentStatus: 'Paid' }, { event }),
          'Booking/unpaid.json': booking(
            { paymentStatus: 'Unpaid' },
            { event },
          ),
          'Booking/waived.json': booking(
            { paymentStatus: 'Waived' },
            { event },
          ),
          'Booking/refunded.json': booking(
            { paymentStatus: 'Refunded' },
            { event },
          ),
          'Booking/new.json': booking({}, { event }),
        },
      });
      await open();
      await waitUntil(
        () =>
          document
            .querySelector('[data-test-stat="Bookings"]')
            ?.textContent?.includes('5'),
        { timeout: 30000 },
      );

      assert
        .dom('[data-test-stat="Unpaid"]')
        .includesText('2', 'Unpaid and not-yet-set count; the others do not');
      assert
        .dom('[data-test-club-mark]')
        .hasText('CM', 'a blank club name falls back to the app name');

      await click('[data-test-tab="fixtures"]');
      assert
        .dom('[data-test-sold="Riverton Rovers"]')
        .hasText('100', 'bookings are not added to the tickets sold');

      await visitOperatorMode({
        stacks: [[{ id: `${realmURL}${event}`, format: 'isolated' }]],
      });
      await waitUntil(
        () =>
          document
            .querySelector('[data-test-booking-hint]')
            ?.textContent?.includes('10 tickets'),
        { timeout: 30000 },
      );
      assert
        .dom('[data-test-booking-hint]')
        .hasText('10 tickets · 2 unpaid', 'the Match page counts the same');
    });

    module('record attendance', function (hooks) {
      hooks.beforeEach(async function () {
        let event = 'Match/riverton';
        await setupAcceptanceTestRealm({
          realmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            'Contact/ana.json': contact('Ana'),
            'Contact/ben.json': contact('Ben'),
            'Match/riverton.json': match('Riverton Rovers'),
            'Member/ana.json': member('TEST-0001', 'Gold', 1200, {
              holder: 'Contact/ana',
            }),
            'Member/ben.json': member('TEST-0002', 'Silver', 300, {
              holder: 'Contact/ben',
            }),
            'Member/no-holder.json': member('TEST-0003', 'Silver', 300),
            'Member/ana-closed.json': member('TEST-0004', 'Gold', 1200, {
              holder: 'Contact/ana',
              status: 'Closed',
            }),
            'Booking/ana.json': booking(
              { reference: 'BK-1', rsvp: 'Waitlisted' },
              { event, holder: 'Contact/ana' },
            ),
            'Booking/no-holder.json': booking(
              { reference: 'BK-2', rsvp: 'Waitlisted' },
              { event },
            ),
          },
        });
        await visitOperatorMode({ stacks: [[]] });
      });

      async function card<T>(id: string): Promise<T> {
        return (await getService('store').get(`${realmURL}${id}`)) as T;
      }

      // The command checks cards with their class, so it must come from the
      // loader the store builds them with.
      async function record(bookingId: string, memberId: string) {
        let { default: RecordAttendanceCommand } = (await getService(
          'loader-service',
        ).loader.import(attendanceModule)) as { default: any };
        return await new RecordAttendanceCommand(
          getService('tool-service').commandContext,
        ).execute({
          booking: await card(bookingId),
          member: await card(memberId),
          realm: realmURL,
        });
      }

      async function ledger() {
        return await getService('store').search(
          { filter: { type: ledgerRef } },
          [realmURL],
        );
      }

      for (let [label, bookingId, memberId, problem] of [
        ['another member', 'ana', 'ben', /is not held by/],
        ['a member with no holder', 'ana', 'no-holder', /has no holder/],
        ['a booking with no holder', 'no-holder', 'ana', /has no holder/],
      ] as [string, string, string, RegExp][]) {
        test(`it refuses ${label} and writes nothing`, async function (assert) {
          let balance = (await card<Member>(`Member/${memberId}`))
            .pointsBalance;
          await assert.rejects(
            record(`Booking/${bookingId}`, `Member/${memberId}`),
            problem,
          );

          let after = await card<Booking>(`Booking/${bookingId}`);
          assert.notOk(after.checkedInAt, 'not checked in');
          assert.strictEqual(after.rsvp, 'Waitlisted', 'RSVP unchanged');
          assert.strictEqual(
            (await card<Member>(`Member/${memberId}`)).pointsBalance,
            balance,
            'balance unchanged',
          );
          assert.strictEqual((await ledger()).length, 0, 'no points row');
        });
      }

      test('it checks the holder in and credits their points', async function (assert) {
        let result = await record('Booking/ana', 'Member/ana');

        assert.strictEqual(result.pointsAwarded, 100, '50 at home, twice Gold');
        assert.ok((await card<Booking>('Booking/ana')).checkedInAt);
        assert.strictEqual(
          (await card<Member>('Member/ana')).pointsBalance,
          1300,
        );
        assert.strictEqual((await ledger()).length, 1, 'one points row');
      });

      test('it undoes the check-in when the credit fails', async function (assert) {
        await assert.rejects(
          record('Booking/ana', 'Member/ana-closed'),
          /closed account/,
        );

        let after = await card<Booking>('Booking/ana');
        assert.notOk(after.checkedInAt, 'the booking can be checked in again');
        assert.strictEqual(after.rsvp, 'Waitlisted', 'the RSVP is restored');
        assert.strictEqual((await ledger()).length, 0, 'no points row');
      });
    });
  });
}
