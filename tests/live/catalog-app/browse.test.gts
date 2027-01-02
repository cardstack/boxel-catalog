import {
  blur,
  click,
  find,
  focus,
  waitFor,
  waitUntil,
  fillIn,
  settled,
  triggerEvent,
} from '@ember/test-helpers';

import { getService } from '@universal-ember/test-support';
import { module, test } from 'qunit';

import {
  getRelationshipMembershipState,
  type CardContext,
} from '@cardstack/base/card-api';

import {
  setupLocalIndexing,
  setupOnSave,
  setupRealmCacheTeardown,
  withCachedRealmSetup,
  testRealmURL as nonCatalogRealmURL,
  setupAuthEndpoints,
  setupUserSubscription,
  setupAcceptanceTestRealm,
  SYSTEM_CARD_FIXTURE_CONTENTS,
  visitOperatorMode,
} from '@cardstack/host/tests/helpers';
import { setupMockMatrix } from '@cardstack/host/tests/helpers/mock-matrix';
import { setupApplicationTest } from '@cardstack/host/tests/helpers/setup';

import {
  makeMockCatalogContents,
  makeDestinationRealmContents,
} from '../../helpers/test-fixtures';

import {
  resolveListingActions,
  type SkillActions,
} from '../../../catalog-app/resources/helpers/listing-action-resolver';

import type { Listing } from '../../../catalog-app/listing/listing';
import CollectSubmissionFilesCommand from '../../../commands/collect-submission-files';

// The test file is served from the catalog realm, so its own URL tells us
// where the realm is without needing an env var. This file lives in the
// catalog-app/ subdirectory, so we go up one level to reach the realm root.
// @ts-expect-error import.meta is valid ESM but TS detects .gts as CJS
const catalogRealmURL: string = new URL('../../../', import.meta.url).href;
const testDestinationRealmURL = `http://test-realm/test2/`;
// A realm URL ending with /catalog/ so isRemixableRealm returns true
const catalogRealmMockURL = `http://test-realm/catalog/`;

//listing
const authorListingId = `${nonCatalogRealmURL}Listing/author`;
const catalogRealmAuthorListingId = `${catalogRealmMockURL}Listing/author`;
const personListingId = `${nonCatalogRealmURL}Listing/person`;
const clipListingId = `${nonCatalogRealmURL}Listing/clip`;
const clipOnlyListingId = `${nonCatalogRealmURL}Listing/clip-only`;
const clipLongListingId = `${nonCatalogRealmURL}Listing/clip-long`;
const clipBigListingId = `${nonCatalogRealmURL}Listing/clip-big`;
const emptyListingId = `${nonCatalogRealmURL}Listing/empty`;
const pirateSkillListingId = `${nonCatalogRealmURL}SkillListing/pirate-skill`;
const incompleteSkillListingId = `${nonCatalogRealmURL}Listing/incomplete-skill`;
const threeExamplesListingId = `${testDestinationRealmURL}Listing/three-examples`;
const heroCatalogId = `${testDestinationRealmURL}hero-catalog`;
const threeExampleIds = [
  `${nonCatalogRealmURL}author/Author/example`,
  `${nonCatalogRealmURL}blog-post/BlogPost/example`,
  `${nonCatalogRealmURL}photo-post/PhotoPost/example`,
];

// The app's elements around `selector` that are scrolled down.
function scrolledAncestors(selector: string) {
  let scrolled: string[] = [];
  let el = find(selector)!.parentElement;
  while (el && el.id !== 'ember-testing') {
    if (el.scrollTop > 0) {
      scrolled.push(`${el.className}: ${el.scrollTop}px`);
    }
    el = el.parentElement;
  }
  return scrolled;
}

// Answers the reduced-motion query with `reduceMotion` until the returned
// function is called.
function stubReducedMotion(reduceMotion: boolean) {
  let originalMatchMedia = window.matchMedia;
  window.matchMedia = (query: string) =>
    query === '(prefers-reduced-motion: reduce)'
      ? ({
          matches: reduceMotion,
          media: query,
          onchange: null,
          addEventListener() {},
          removeEventListener() {},
          addListener() {},
          removeListener() {},
          dispatchEvent: () => false,
        } as MediaQueryList)
      : originalMatchMedia.call(window, query);
  return () => {
    window.matchMedia = originalMatchMedia;
  };
}

export function runTests() {
  module('Acceptance | Catalog | catalog app - browse tests', function (hooks) {
    setupApplicationTest(hooks);
    setupLocalIndexing(hooks);
    setupOnSave(hooks);
    setupRealmCacheTeardown(hooks);

    let mockMatrixUtils = setupMockMatrix(hooks, {
      loggedInAs: '@testuser:localhost',
      activeRealms: [
        nonCatalogRealmURL,
        testDestinationRealmURL,
        catalogRealmMockURL,
      ],
    });

    let { getRoomIds, createAndJoinRoom } = mockMatrixUtils;

    hooks.beforeEach(async function () {
      createAndJoinRoom({
        sender: '@testuser:localhost',
        name: 'room-test',
      });
      setupUserSubscription();
      setupAuthEndpoints();
      // Every test builds these fixtures identically, so the indexed result is
      // cached for the module and restored rather than rebuilt.
      await withCachedRealmSetup(async () => {
        // this setup test realm is pretending to be a mock catalog
        await setupAcceptanceTestRealm({
          realmURL: nonCatalogRealmURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            ...makeMockCatalogContents(nonCatalogRealmURL, catalogRealmURL),
          },
        });
        await setupAcceptanceTestRealm({
          mockMatrixUtils,
          realmURL: testDestinationRealmURL,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            ...makeDestinationRealmContents(),
            // A catalog with a listing in its hero.
            'hero-catalog.json': {
              data: {
                type: 'card',
                relationships: {
                  'featured.0': { links: { self: authorListingId } },
                },
                meta: {
                  adoptsFrom: {
                    module: `${catalogRealmURL}catalog-app/catalog`,
                    name: 'Catalog',
                  },
                },
              },
            },
            // Lives outside the mock catalog realm so the gallery counts there
            // stay as they are.
            'Listing/three-examples.json': {
              data: {
                type: 'card',
                attributes: { name: 'Three Examples' },
                relationships: Object.fromEntries(
                  threeExampleIds.map((id, i) => [
                    `examples.${i}`,
                    { links: { self: id } },
                  ]),
                ),
                meta: {
                  adoptsFrom: {
                    module: `${catalogRealmURL}catalog-app/listing/listing`,
                    name: 'CardListing',
                  },
                },
              },
            },
          },
        });
        // Catalog realm whose URL ends with /catalog/ so isRemixableRealm returns true
        await setupAcceptanceTestRealm({
          realmURL: catalogRealmMockURL,
          mockMatrixUtils,
          contents: {
            ...SYSTEM_CARD_FIXTURE_CONTENTS,
            ...makeMockCatalogContents(catalogRealmMockURL, catalogRealmURL),
          },
        });
      });
    });

    /**
     * Selects a storefront nav tab by its tabId (card, field, skill, …)
     */
    async function selectTab(tabId: string) {
      await waitFor(
        `[data-test-catalog-app] [data-test-storefront-tab="${tabId}"]`,
      );
      await click(
        `[data-test-catalog-app] [data-test-storefront-tab="${tabId}"]`,
      );
    }

    /**
     * Waits for grid to load in the catalog app
     */
    async function waitForGrid() {
      await waitFor('[data-test-cards-grid-cards]');
      await settled();
    }

    /**
     * Waits for the storefront hero (the showcase landing view) to load
     */
    async function waitForShowcase() {
      await waitFor('[data-test-storefront-hero]');
      await settled();
    }

    /**
     * Waits for a card to appear on the grid with optional title verification
     */
    async function waitForCardOnGrid(cardId: string, title?: string) {
      await waitFor(`[data-test-cards-grid-item="${cardId}"]`);
      if (title) {
        await waitFor(
          `[data-test-cards-grid-item="${cardId}"] [data-test-card-title="${title}"]`,
          //its problematic when we are waiting for computed title
          //my recommendation for the purposes of test is to populate the card title in the realm
        );
      }
    }

    /**
     * Waits for a card to appear on the stack with optional title verification
     */
    async function waitForCardOnStack(cardId: string, expectedTitle?: string) {
      await waitFor(
        `[data-test-stack-card="${cardId}"] [data-test-boxel-card-header-title]`,
      );
      if (expectedTitle) {
        await waitFor(
          `[data-test-stack-card="${cardId}"] [data-test-boxel-card-header-title]`,
        );
      }
    }

    async function clickDropdownItem(menuItemText: string) {
      let selector = `[data-test-boxel-dropdown-content] [data-test-boxel-menu-item-text="${menuItemText}"]`;
      await waitFor(selector);
      await click(selector);
    }

    // The hydrated live component replaces the prerendered tile on the same
    // element, so the hydration marker can be awaited on the card itself.
    async function hoverToHydrateCard(cardSelector: string) {
      await waitFor(cardSelector);
      await triggerEvent(cardSelector, 'mouseenter');
      await waitFor(`${cardSelector}[data-test-hydrated-card]`);
    }

    module('listing actions', function (hooks) {
      hooks.beforeEach(async function () {
        await visitOperatorMode({ stacks: [[]] });
      });

      // A card GET side-loads the cards it links to, so they arrive loaded.
      // Dropping the side-load leaves the listing as a prerender holds it:
      // with its links, and none of the cards they point at. The override
      // lasts as long as the test's app, so a reload cannot side-load them.
      async function getListingWithUnloadedLinks(id: string) {
        let cardService = getService('card-service');
        let fetchJSON = cardService.fetchJSON.bind(cardService);
        cardService.fetchJSON = (async (
          url: string | URL,
          args?: Parameters<typeof fetchJSON>[1],
        ) => {
          let doc = await fetchJSON(url, args);
          if (String(url).replace(/\.json$/, '') === id) {
            delete (doc as any)?.included;
          }
          return doc;
        }) as typeof cardService.fetchJSON;
        return (await getService('store').get(id)) as Listing;
      }

      function linkKinds(
        listing: Listing,
        fieldName: 'examples' | 'specs' | 'skills',
      ) {
        return getRelationshipMembershipState(
          listing,
          fieldName,
        ).membership!.map((link) => link.kind);
      }

      function resolveActions(listing: Listing) {
        return resolveListingActions(listing, {
          commandContext: getService('tool-service').commandContext,
        } as CardContext);
      }

      test('resolving the actions of a listing loads none of its links, and preview loads its examples', async function (assert) {
        let listing = await getListingWithUnloadedLinks(authorListingId);
        assert.deepEqual(
          [linkKinds(listing, 'examples'), linkKinds(listing, 'specs')],
          [['not-loaded'], ['not-loaded']],
          'the listing starts with its examples and specs unloaded',
        );

        let actions = resolveActions(listing);
        await getService('store').loaded();
        assert.ok(actions.preview, 'unloaded examples offer preview');
        assert.ok(actions.remix, 'unloaded specs offer remix');
        assert.deepEqual(
          [linkKinds(listing, 'examples'), linkKinds(listing, 'specs')],
          [['not-loaded'], ['not-loaded']],
          'resolving the actions loaded neither examples nor specs',
        );

        await actions.preview!();
        assert.deepEqual(
          linkKinds(listing, 'examples'),
          ['present'],
          'preview loaded the examples',
        );
        await waitForCardOnStack(`${nonCatalogRealmURL}author/Author/example`);
        assert
          .dom(
            `[data-test-stack-card="${nonCatalogRealmURL}author/Author/example"] [data-test-boxel-card-header-title]`,
          )
          .hasText('Author - Mike Dane');
      });

      test('resolving the actions of a skill listing loads none of its skills, and using the skills loads them', async function (assert) {
        let listing = await getListingWithUnloadedLinks(pirateSkillListingId);
        assert.deepEqual(
          linkKinds(listing, 'skills'),
          ['not-loaded'],
          'the listing starts with its skills unloaded',
        );

        let actions = resolveActions(listing) as SkillActions;
        await getService('store').loaded();
        assert.ok(actions.addSkillsToRoom, 'unloaded skills offer use-skills');
        assert.deepEqual(
          linkKinds(listing, 'skills'),
          ['not-loaded'],
          'resolving the actions loaded no skills',
        );

        await actions.addSkillsToRoom!();
        assert.deepEqual(
          linkKinds(listing, 'skills'),
          ['present'],
          'using the skills loaded them',
        );
        await waitFor('[data-room-settled]');
        await click('[data-test-skill-menu][data-test-pill-menu-button]');
        assert
          .dom('[data-test-pill-menu-item]')
          .containsText('Talk Like a Pirate');
      });

      test('a listing with no links offers neither preview nor remix', async function (assert) {
        let listing = (await getService('store').get(
          emptyListingId,
        )) as Listing;
        assert.deepEqual(linkKinds(listing, 'examples'), []);
        let actions = resolveActions(listing);
        assert.strictEqual(actions.preview, undefined);
        assert.strictEqual(actions.remix, undefined);
      });
    });

    module('catalog index', function (hooks) {
      hooks.beforeEach(async function () {
        await visitOperatorMode({
          stacks: [
            [
              {
                id: `${nonCatalogRealmURL}index`,
                format: 'isolated',
              },
            ],
          ],
        });
        await waitForShowcase();
      });

      module('listing fitted', function () {
        test('after clicking "Remix", the listing details open with the remix panel', async function (assert) {
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(authorListingId, 'Author');
          await hoverToHydrateCard(
            `[data-test-cards-grid-item="${authorListingId}"]`,
          );
          // The Remix click bails out until the tile's listing actions are
          // ready; the Preview button only renders once they are, so its
          // presence is the readiness signal.
          await waitFor(
            `[data-test-cards-grid-item="${authorListingId}"] [data-test-listing-fitted-preview]`,
          );
          await click(
            `[data-test-cards-grid-item="${authorListingId}"] [data-test-listing-fitted-remix]`,
          );
          await waitForCardOnStack(authorListingId);
          assert
            .dom(
              `[data-test-stack-card="${authorListingId}"] [data-remix-panel].is-focused`,
            )
            .exists(
              'the detail view opens with its remix panel focused by the remix intent',
            );
        });

        // Opens the author listing through its tile's Remix, with the
        // reduced-motion query answering `reduceMotion`. Returns each scroll
        // made on an element around the remix panel: its behavior, and whether
        // the panel's title was in that element's view before and right after.
        async function remixPanelScrolls(reduceMotion: boolean) {
          let scrolls: {
            behavior: unknown;
            inViewBefore: boolean;
            inViewAfter: boolean;
          }[] = [];
          let restoreMotion = stubReducedMotion(reduceMotion);
          let originalScrollBy = Element.prototype.scrollBy;
          // The panel only scrolls in the one-column layout, which the
          // listing picks when its content is at most 56rem wide. Capping the
          // listing's stack card keeps it under that at any window size, and
          // short enough that the panel starts below the fold.
          let smallStackCard = document.createElement('style');
          smallStackCard.textContent = `[data-test-stack-card="${authorListingId}"] { max-width: 40rem !important; max-height: 25rem !important; }`;
          document.head.append(smallStackCard);
          Element.prototype.scrollBy = function (
            this: Element,
            options?: ScrollToOptions | number,
          ) {
            let scroll = () => originalScrollBy.apply(this, [options] as any);
            let title = this.querySelector('[data-test-remix-title]');
            if (!title) {
              scroll();
              return;
            }
            let inView = () => {
              let view = this.getBoundingClientRect();
              let { top, bottom } = title.getBoundingClientRect();
              return top >= view.top && bottom <= view.bottom;
            };
            let inViewBefore = inView();
            scroll();
            scrolls.push({
              behavior: (options as ScrollToOptions).behavior,
              inViewBefore,
              inViewAfter: inView(),
            });
          };
          try {
            await selectTab('card');
            await waitForGrid();
            await waitForCardOnGrid(authorListingId, 'Author');
            await hoverToHydrateCard(
              `[data-test-cards-grid-item="${authorListingId}"]`,
            );
            await waitFor(
              `[data-test-cards-grid-item="${authorListingId}"] [data-test-listing-fitted-preview]`,
            );
            await click(
              `[data-test-cards-grid-item="${authorListingId}"] [data-test-listing-fitted-remix]`,
            );
            await waitForCardOnStack(authorListingId);
            await waitFor(
              `[data-test-stack-card="${authorListingId}"] [data-remix-panel]`,
            );
          } finally {
            restoreMotion();
            Element.prototype.scrollBy = originalScrollBy;
            smallStackCard.remove();
          }
          return scrolls;
        }

        test('the remix panel scrolls into view smoothly in the one-column layout', async function (assert) {
          let scrolls = await remixPanelScrolls(false);
          assert.deepEqual(
            scrolls.map(({ behavior }) => behavior),
            ['smooth'],
          );
        });

        test('the remix panel scrolls into view instantly when reduced motion is preferred', async function (assert) {
          assert.deepEqual(await remixPanelScrolls(true), [
            { behavior: 'instant', inViewBefore: false, inViewAfter: true },
          ]);
          assert.deepEqual(
            scrolledAncestors(`[data-test-stack-card="${authorListingId}"]`),
            [],
            'nothing outside the listing scrolls',
          );
        });

        test('after clicking "Preview" button, the first example card opens up onto the stack', async function (assert) {
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(authorListingId, 'Author');
          await hoverToHydrateCard(
            `[data-test-cards-grid-item="${authorListingId}"]`,
          );
          await click(
            `[data-test-cards-grid-item="${authorListingId}"] [data-test-listing-fitted-preview]`,
          );
          await waitForCardOnStack(
            `${nonCatalogRealmURL}author/Author/example`,
          );
          assert
            .dom(
              `[data-test-stack-card="${nonCatalogRealmURL}author/Author/example"] [data-test-boxel-card-header-title]`,
            )
            .hasText('Author - Mike Dane');
        });

        test('after clicking "View details", the listing details card opens up onto the stack', async function (assert) {
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(authorListingId, 'Author');
          await hoverToHydrateCard(
            `[data-test-cards-grid-item="${authorListingId}"]`,
          );
          await click(
            `[data-test-cards-grid-item="${authorListingId}"] [data-test-listing-fitted-details]`,
          );
          await waitForCardOnStack(authorListingId);
          assert
            .dom(
              `[data-test-stack-card="${authorListingId}"] [data-test-boxel-card-header-title]`,
            )
            .hasText('CardListing - Author');
        });

        // A tap sends mouseenter and click in one gesture, so the click lands
        // before the tile has hydrated.
        test('clicking a tile before it is hydrated opens the listing details onto the stack', async function (assert) {
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(authorListingId, 'Author');
          assert
            .dom(
              `[data-test-cards-grid-item="${authorListingId}"][data-test-hydrated-card]`,
            )
            .doesNotExist('the tile is still the prerendered HTML');
          await click(`[data-test-card-url="${authorListingId}"]`);
          await waitForCardOnStack(authorListingId);
          assert
            .dom(
              `[data-test-stack-card="${authorListingId}"] [data-test-boxel-card-header-title]`,
            )
            .hasText('CardListing - Author');
        });

        // The host marks a search result it has swapped for the live card.
        function assertPrerendered(assert: Assert, tile: string) {
          assert.dom(`${tile}[data-test-hydrated-card]`).doesNotExist();
          assert
            .dom(tile)
            .hasAttribute('data-hydration', 'none', 'the tile is prerendered');
        }

        // A native button turns Enter into a click, so these cover the keyboard
        // as well as a click made before the tile has hydrated.
        test('clicking "Remix" on a tile before it is hydrated opens the listing details with the remix panel', async function (assert) {
          let tile = `[data-test-cards-grid-item="${authorListingId}"]`;
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(authorListingId, 'Author');
          assertPrerendered(assert, tile);
          await click(`${tile} [data-test-listing-fitted-remix]`);
          await waitForCardOnStack(authorListingId);
          assert
            .dom(
              `[data-test-stack-card="${authorListingId}"] [data-remix-panel].is-focused`,
            )
            .exists('the detail view opens with its remix panel focused');
        });

        test('clicking "Preview" on a tile before it is hydrated opens the first example', async function (assert) {
          let tile = `[data-test-cards-grid-item="${authorListingId}"]`;
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(authorListingId, 'Author');
          assertPrerendered(assert, tile);
          await click(`${tile} [data-test-listing-fitted-preview]`);
          await waitForCardOnStack(
            `${nonCatalogRealmURL}author/Author/example`,
          );
          assert
            .dom(`[data-test-stack-card="${authorListingId}"]`)
            .doesNotExist('the listing details stay closed');
        });

        test('a tile does not hydrate while one of its buttons has focus', async function (assert) {
          let tile = `[data-test-cards-grid-item="${authorListingId}"]`;
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(authorListingId, 'Author');
          await focus(`${tile} [data-test-listing-fitted-details]`);
          await triggerEvent(tile, 'mouseenter');
          await getService('store').loaded();
          await settled();
          assert.dom(`${tile}[data-test-hydrated-card]`).doesNotExist();
          assert
            .dom(`${tile} [data-test-listing-fitted-details]`)
            .isFocused('the button keeps the focus');

          await blur(`${tile} [data-test-listing-fitted-details]`);
          await waitFor(`${tile}[data-test-hydrated-card]`);
        });

        test('a tile does not hydrate between the press and the release of a click', async function (assert) {
          let tile = `[data-test-cards-grid-item="${authorListingId}"]`;
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(authorListingId, 'Author');
          await triggerEvent(tile, 'pointerdown');
          await triggerEvent(tile, 'mouseenter');
          await getService('store').loaded();
          await settled();
          assert.dom(`${tile}[data-test-hydrated-card]`).doesNotExist();

          await triggerEvent(tile, 'click');
          await waitForCardOnStack(authorListingId);
          assert.dom(`[data-test-stack-card="${authorListingId}"]`).exists();
        });

        test('fitted card shows a screenshot when present and a monogram cover when not', async function (assert) {
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(personListingId, 'Person');
          assert
            .dom(
              `[data-test-cards-grid-item="${personListingId}"] [data-test-listing-fitted][data-no-image="false"] .media-img`,
            )
            .exists('a listing with screenshots renders the first one');

          await waitForCardOnGrid(emptyListingId, 'Empty');
          assert
            .dom(
              `[data-test-cards-grid-item="${emptyListingId}"] [data-test-listing-fitted][data-no-image="true"] .monogram`,
            )
            .hasText(
              'E',
              'a listing with no screenshot falls back to its monogram',
            );
        });

        test('preview button appears only when examples exist', async function (assert) {
          await selectTab('card');
          await waitForGrid();
          await waitForCardOnGrid(authorListingId);
          await hoverToHydrateCard(
            `[data-test-cards-grid-item="${authorListingId}"]`,
          );
          assert
            .dom(
              `[data-test-cards-grid-item="${authorListingId}"] [data-test-listing-fitted-preview]`,
            )
            .exists('preview button renders when the listing has examples');

          await waitForCardOnGrid(emptyListingId);
          await hoverToHydrateCard(
            `[data-test-cards-grid-item="${emptyListingId}"]`,
          );
          assert
            .dom(
              `[data-test-cards-grid-item="${emptyListingId}"] [data-test-listing-fitted-preview]`,
            )
            .doesNotExist(
              'preview button is omitted when the listing has no examples',
            );
        });
      });

      module('navigation', function () {
        module('show results as per catalog tab selected', function () {
          test('switch to cards tab', async function (assert) {
            await selectTab('card');
            await waitForGrid();
            assert
              .dom('[data-test-storefront-tab="card"]')
              .hasClass('is-active', 'the Cards tab is selected');
            assert
              .dom('[data-test-storefront-hero]')
              .doesNotExist('the hero is hidden outside the showcase view');
            assert
              .dom('[data-test-catalog-gallery] .gallery-title')
              .hasText('Cards');
          });
        });

        module('filters', function () {
          test('search filters the gallery and hides the hero', async function (assert) {
            await fillIn('[data-test-storefront-search]', 'Person');
            await waitUntil(
              () =>
                document.querySelectorAll(
                  '[data-test-cards-grid-cards] [data-test-cards-grid-item]',
                ).length === 1,
              { timeout: 10_000 },
            );
            assert
              .dom(`[data-test-cards-grid-item="${personListingId}"]`)
              .exists('only the matching listing remains');
            assert
              .dom('[data-test-storefront-hero]')
              .doesNotExist('the hero is hidden while a search is active');
          });

          test('showcase leaves out themes and skills, in search too', async function (assert) {
            await waitUntil(
              () =>
                document.querySelectorAll(
                  '[data-test-cards-grid-cards] [data-test-cards-grid-item]',
                ).length === 12,
              { timeout: 10_000 },
            );
            assert
              .dom('[data-test-cards-grid-item*="ThemeListing/"]')
              .doesNotExist('no theme in the showcase grid');
            assert
              .dom(`[data-test-cards-grid-item="${pirateSkillListingId}"]`)
              .doesNotExist('no skill in the showcase grid');
            assert
              .dom('[data-test-type-pills] input[value="card"]')
              .exists('showcase shows a pill for a type it lists');
            assert
              .dom('[data-test-type-pills] input[value="skill"]')
              .doesNotExist('showcase shows no Skills pill');
            assert
              .dom('[data-test-type-pills] input[value="theme"]')
              .doesNotExist('showcase shows no Themes pill');

            await fillIn('[data-test-storefront-search]', 'Pirate');
            await waitFor('[data-test-no-results]', { timeout: 10_000 });
            assert
              .dom('[data-test-no-results]')
              .exists('a showcase search does not find a skill');
          });

          test('a type pill filters the gallery to that listing type', async function (assert) {
            await click('[data-test-type-pills] input[value="card"]');
            await click('[data-test-type-pills] input[value="skill"]');
            await waitUntil(
              () =>
                document.querySelectorAll(
                  '[data-test-cards-grid-cards] [data-test-cards-grid-item]',
                ).length === 2,
              { timeout: 10_000 },
            );
            assert
              .dom(`[data-test-cards-grid-item="${pirateSkillListingId}"]`)
              .exists();
            assert
              .dom(`[data-test-cards-grid-item="${incompleteSkillListingId}"]`)
              .exists();
            assert
              .dom('[data-test-storefront-tab="skill"]')
              .hasClass('is-active', 'the type pills mirror the nav tabs');
          });

          test('type pills show how many listings each type has', async function (assert) {
            let pill = (key: string) =>
              find(`[data-test-type-pills] input[value="${key}"]`)
                ?.closest('label')
                ?.textContent?.replace(/\s+/g, '');
            await waitUntil(() => /[0-9]/.test(pill('all') ?? ''), {
              timeout: 10_000,
            });
            assert.strictEqual(pill('all'), 'All12', 'as many as the showcase');
            assert.strictEqual(pill('card'), 'Card10');
            assert.strictEqual(pill('field'), 'Field1');
            assert.strictEqual(pill('component'), 'Component0');

            await selectTab('skill');
            await waitUntil(() => pill('skill'), { timeout: 10_000 });
            assert.strictEqual(
              pill('all'),
              'All12',
              'the same from another tab',
            );
            assert.strictEqual(pill('skill'), 'Skill2');
          });

          test('a tab and a search combine', async function (assert) {
            await selectTab('skill');
            await fillIn('[data-test-storefront-search]', 'Pirate');
            await waitUntil(
              () =>
                document.querySelectorAll(
                  '[data-test-cards-grid-cards] [data-test-cards-grid-item]',
                ).length === 1,
              { timeout: 10_000 },
            );
            assert
              .dom(`[data-test-cards-grid-item="${pirateSkillListingId}"]`)
              .exists('only the skill matching the search remains');
          });

          let tileIds = () =>
            [...document.querySelectorAll('[data-test-cards-grid-item]')].map(
              (tile) => tile.getAttribute('data-test-cards-grid-item'),
            );

          let chooseSort = async (label: string) => {
            await click('[data-test-catalog-sort]');
            let option = [
              ...document.querySelectorAll('[role="menuitemradio"]'),
            ].find((item) => item.textContent?.trim() === label);
            await click(option!);
          };

          test('Newest first puts the newest listing at the front', async function (assert) {
            // Neither first nor last by title, so only its age puts it first.
            let newestListingId = `${nonCatalogRealmURL}Listing/middle`;
            // The suite's clock stands still, so it has to move on for this
            // listing to be created later than the fixtures.
            let clock = globalThis as { __boxelNow?: number };
            let pinned = clock.__boxelNow!;
            clock.__boxelNow = pinned + 60_000;
            try {
              await getService('card-service').saveSource(
                new URL(`${newestListingId}.json`),
                JSON.stringify({
                  data: {
                    type: 'card',
                    attributes: { name: 'Middle', cardTitle: 'Middle' },
                    meta: {
                      adoptsFrom: {
                        module: `${catalogRealmURL}catalog-app/listing/listing`,
                        name: 'CardListing',
                      },
                    },
                  },
                }),
                'create-file',
              );
            } finally {
              clock.__boxelNow = pinned;
            }
            await waitForCardOnGrid(newestListingId);

            // A live update appends a new card without moving the ones on
            // screen, so choose the sort again to search in its order.
            await chooseSort('A-Z');
            await waitUntil(() => tileIds().indexOf(newestListingId) > 0, {
              timeout: 10_000,
            });
            await chooseSort('Newest first');
            await waitUntil(() => tileIds()[0] === newestListingId, {
              timeout: 10_000,
            });
            assert.strictEqual(tileIds()[0], newestListingId);
          });

          test('the sort menu orders the gallery by title in either direction', async function (assert) {
            let authorIsBeforePerson = () => {
              let ids = tileIds();
              let author = ids.indexOf(authorListingId);
              let person = ids.indexOf(personListingId);
              return author === -1 || person === -1
                ? undefined
                : author < person;
            };

            assert
              .dom('[data-test-catalog-sort]')
              .hasText('Newest first', 'the menu starts on Newest first');

            await chooseSort('Z-A');
            await waitUntil(() => authorIsBeforePerson() === false, {
              timeout: 10_000,
            });
            assert.dom('[data-test-catalog-sort]').hasText('Z-A');

            await chooseSort('A-Z');
            await waitUntil(() => authorIsBeforePerson() === true, {
              timeout: 10_000,
            });
            assert.dom('[data-test-catalog-sort]').hasText('A-Z');
          });

          test('a non-matching search shows no results and "Show everything" resets', async function (assert) {
            await fillIn('[data-test-storefront-search]', 'asdfasdf');
            await waitFor('[data-test-no-results]', { timeout: 10_000 });
            assert.dom('[data-test-no-results]').exists();

            await click('[data-test-no-results] .clear-link');
            await waitForShowcase();
            assert
              .dom('[data-test-storefront-search]')
              .hasValue('', 'the search input is cleared');
            await waitUntil(
              () =>
                document.querySelectorAll(
                  '[data-test-cards-grid-cards] [data-test-cards-grid-item]',
                ).length === 12,
              { timeout: 10_000 },
            );
            assert
              .dom('[data-test-cards-grid-cards] [data-test-cards-grid-item]')
              .exists({ count: 12 }, 'the full gallery returns');
          });
        });
      });
    });

    module('catalog hero', function () {
      // The page shows stored HTML until the app has started, and a click on a
      // button there does nothing. A link works in both.
      test('"View details" is a link to the listing, and a click opens it on the stack', async function (assert) {
        await visitOperatorMode({
          stacks: [[{ id: heroCatalogId, format: 'isolated' }]],
        });
        let details =
          '[data-test-hero-slide="0"] [data-test-listing-fitted-details]';
        await waitFor(details);
        assert.dom(details).hasTagName('a');
        assert.dom(details).hasAttribute('href', authorListingId);

        await click(details);
        await waitForCardOnStack(authorListingId);
        assert.dom(`[data-test-stack-card="${authorListingId}"]`).exists();
      });

      test('"Browse the catalog" scrolls the catalog and nothing around it', async function (assert) {
        let restoreMotion = stubReducedMotion(true);
        try {
          await visitOperatorMode({
            stacks: [[{ id: heroCatalogId, format: 'isolated' }]],
          });
          await waitFor('[data-test-hero-browse]');
          await waitForGrid();
          let gallery = find('[data-test-catalog-gallery]') as HTMLElement;
          // Tall enough to reach the top however few listings it shows.
          gallery.style.minHeight = '100rem';
          // The catalog scrolls directly below its header.
          let distanceFromTop = () =>
            gallery.getBoundingClientRect().top -
            find('[data-test-storefront-header]')!.getBoundingClientRect()
              .bottom;
          assert.true(distanceFromTop() > 1, 'the gallery starts lower down');

          await click('[data-test-hero-browse]');

          assert.true(
            Math.abs(distanceFromTop()) <= 1,
            `the gallery lands at the top, ${distanceFromTop()}px off`,
          );
          assert.deepEqual(
            scrolledAncestors(`[data-test-stack-card="${heroCatalogId}"]`),
            [],
            'nothing outside the catalog scrolls',
          );
        } finally {
          restoreMotion();
        }
      });
    });

    module('listing isolated', function (hooks) {
      hooks.beforeEach(async function () {
        await visitOperatorMode({
          stacks: [
            [
              {
                id: authorListingId,
                format: 'isolated',
              },
            ],
          ],
        });
      });

      test('listing card shows more options dropdown in stack item', async function (assert) {
        let triggerSelector = `[data-test-stack-card="${authorListingId}"] [data-test-more-options-button]`;
        await waitFor(triggerSelector);
        await click(triggerSelector);
        await waitFor('[data-test-boxel-dropdown-content]');
        assert
          .dom('[data-test-boxel-dropdown-content] [data-test-boxel-menu-item]')
          .exists('Listing card dropdown renders menu items');
        assert
          .dom(
            `[data-test-boxel-dropdown-content] [data-test-boxel-menu-item-text="Generate Example with AI"]`,
          )
          .exists('Generate Example with AI action is present');
      });

      test('the "Catalog" breadcrumb opens the catalog', async function (assert) {
        await click(
          `[data-test-stack-card="${authorListingId}"] [data-test-listing-breadcrumb-catalog]`,
        );
        await waitFor(`[data-test-stack-card="${nonCatalogRealmURL}index"]`);
        assert
          .dom(`[data-test-stack-card="${nonCatalogRealmURL}index"]`)
          .exists('the catalog index opens');
      });

      test('the "Catalog" breadcrumb shows an already open catalog instead of opening a second one', async function (assert) {
        let indexId = `${nonCatalogRealmURL}index`;
        await visitOperatorMode({
          stacks: [
            [
              { id: indexId, format: 'isolated' },
              { id: authorListingId, format: 'isolated' },
            ],
          ],
        });
        await click(
          `[data-test-stack-card="${authorListingId}"] [data-test-listing-breadcrumb-catalog]`,
        );
        // The catalog is under the listing, so showing it closes the listing.
        await waitUntil(
          () =>
            !document.querySelector(
              `[data-test-stack-card="${authorListingId}"]`,
            ),
          { timeout: 10_000 },
        );
        assert
          .dom(`[data-test-stack-card="${indexId}"]`)
          .exists({ count: 1 }, 'the catalog is open once');
      });

      test('remix button is hidden in isolated view when listing is not under catalog realm', async function (assert) {
        assert
          .dom(
            `[data-test-card="${authorListingId}"] [data-test-catalog-listing-action]`,
          )
          .doesNotExist(
            'Remix button should be hidden when listing is not under catalog realm',
          );
      });

      test('remixing a catalog realm listing initiates an ai room with the remix prompt', async function (assert) {
        await visitOperatorMode({
          stacks: [
            [
              {
                id: catalogRealmAuthorListingId,
                format: 'isolated',
              },
            ],
          ],
        });
        let roomsBefore = getRoomIds().length;
        let remixButton = `[data-test-card="${catalogRealmAuthorListingId}"] [data-test-catalog-listing-action="Remix into my realm"]`;
        await waitFor(remixButton);
        await click(remixButton);
        await clickDropdownItem('Test Workspace B');

        await waitUntil(() => getRoomIds().length > roomsBefore, {
          timeout: 30_000,
        });
        const roomId = getRoomIds().pop()!;
        await waitFor(`[data-test-room="${roomId}"][data-test-room-settled]`, {
          timeout: 30_000,
        });
        await waitFor(
          `[data-test-room="${roomId}"] [data-test-ai-message-content]`,
        );
        await settled();
        assert
          .dom(`[data-test-room="${roomId}"] [data-test-ai-message-content]`)
          .containsText(
            'Remix done! Please suggest two example prompts on how to edit this card.',
          );
      });

      test('a failed remix shows an error under the remix button', async function (assert) {
        await visitOperatorMode({
          stacks: [
            [
              {
                id: catalogRealmAuthorListingId,
                format: 'isolated',
              },
            ],
          ],
        });
        // The destination realm refuses the install's write.
        let { virtualNetwork } = getService('network');
        let refuseWrite = async (request: Request) =>
          request.url === `${testDestinationRealmURL}_atomic`
            ? new Response(
                JSON.stringify({ errors: [{ detail: 'write refused' }] }),
                { status: 500 },
              )
            : null;
        virtualNetwork.mount(refuseWrite, { prepend: true });
        try {
          let remixButton = `[data-test-card="${catalogRealmAuthorListingId}"] [data-test-catalog-listing-action="Remix into my realm"]`;
          let remixError = `[data-test-card="${catalogRealmAuthorListingId}"] [data-test-catalog-listing-action-error="Remix into my realm"]`;
          await waitFor(remixButton);
          assert.dom(remixError).doesNotExist();
          await click(remixButton);
          await clickDropdownItem('Test Workspace B');
          await waitFor(remixError, { timeout: 30_000 });
          assert
            .dom(remixError)
            .containsText("Couldn't remix into Test Workspace B");
        } finally {
          virtualNetwork.unmount(refuseWrite);
        }
      });

      test('a remix through either button clears the error a failed remix left on the other', async function (assert) {
        await visitOperatorMode({
          stacks: [
            [
              {
                id: catalogRealmAuthorListingId,
                format: 'isolated',
              },
            ],
          ],
        });
        // The destination realm refuses the install's write.
        let { virtualNetwork } = getService('network');
        let refuseWrite = async (request: Request) =>
          request.url === `${testDestinationRealmURL}_atomic`
            ? new Response(
                JSON.stringify({ errors: [{ detail: 'write refused' }] }),
                { status: 500 },
              )
            : null;
        virtualNetwork.mount(refuseWrite, { prepend: true });
        let listing = `[data-test-card="${catalogRealmAuthorListingId}"]`;
        let titleRowButton = `${listing} [data-test-catalog-listing-action="Remix"]`;
        let titleRowError = `${listing} [data-test-catalog-listing-action-error="Remix"]`;
        let panelButton = `${listing} [data-test-catalog-listing-action="Remix into my realm"]`;
        let panelError = `${listing} [data-test-catalog-listing-action-error="Remix into my realm"]`;
        try {
          await waitFor(panelButton);
          await click(panelButton);
          await clickDropdownItem('Test Workspace B');
          await waitFor(panelError, { timeout: 30_000 });

          // A second failure, through the other button, while the listing is
          // still on screen: the error moves to the button that was used.
          await click(titleRowButton);
          await clickDropdownItem('Test Workspace B');
          await waitFor(titleRowError, { timeout: 30_000 });
          assert
            .dom(panelError)
            .doesNotExist('an attempt through the title row clears the panel');
        } finally {
          virtualNetwork.unmount(refuseWrite);
        }

        // Failed through the title row; now succeed through the panel.
        let roomsBefore = getRoomIds().length;
        await click(panelButton);
        await clickDropdownItem('Test Workspace B');
        await waitUntil(() => getRoomIds().length > roomsBefore, {
          timeout: 30_000,
        });
        await settled();
        assert
          .dom('[data-test-catalog-listing-action-error]')
          .doesNotExist('a remix that succeeded leaves no error on any button');
      });

      test('after clicking "Use Skills" button, the skills is attached to the skill menu', async function (assert) {
        await visitOperatorMode({
          stacks: [
            [
              {
                id: pirateSkillListingId,
                format: 'isolated',
              },
            ],
          ],
        });
        await click('[data-test-listing-use-skills-button]');

        await waitFor('[data-room-settled]');
        await click('[data-test-skill-menu][data-test-pill-menu-button]');
        await waitFor('[data-test-skill-menu]');
        assert.dom('[data-test-skill-menu]').exists('Skill menu is visible');
        assert
          .dom('[data-test-pill-menu-item]')
          .containsText('Talk Like a Pirate')
          .exists('Skill is attached to the skill menu');
      });

      test('after clicking "Preview" button, the first example card opens up onto the stack', async function (assert) {
        await click(
          `[data-test-card="${authorListingId}"] [data-test-listing-preview-button]`,
        );
        await waitForCardOnStack(`${nonCatalogRealmURL}author/Author/example`);
        assert
          .dom(
            `[data-test-stack-card="${nonCatalogRealmURL}author/Author/example"] [data-test-boxel-card-header-title]`,
          )
          .hasText('Author - Mike Dane');
      });

      test('display of sections when viewing listing details', async function (assert) {
        assert
          .dom('[data-test-listing-summary]')
          .containsText('A card for representing an author');
        assert
          .dom('[data-test-listing-publisher]')
          .containsText('@Boxel Publishing');
        assert.dom('[data-test-listing-tags]').containsText('Calculator');
        assert
          .dom(
            '[data-test-listing-summary] [data-test-listing-summary-example]',
          )
          .exists({ count: 1 }, 'examples show on the default Summary tab');
        assert
          .dom('[data-test-listing-tab][tabindex="-1"]')
          .doesNotExist('every tab is in the keyboard Tab order');

        await click('[data-test-listing-tab="Includes"]');
        assert
          .dom('[data-test-listing-includes] [data-test-spec-card]')
          .exists({ count: 1 });

        await click('[data-test-listing-tab="Examples"]');
        assert
          .dom('[data-test-listing-examples] .example-card')
          .exists({ count: 1 });

        await click('[data-test-listing-tab="License"]');
        assert.dom('[data-test-listing-license]').containsText('MIT License');
      });

      test('summary heading names the listing type', async function (assert) {
        assert
          .dom('[data-test-listing-summary-title]')
          .hasText('What this card does');

        for (let [id, heading] of [
          [
            `${nonCatalogRealmURL}FieldListing/contact-link`,
            'What this field does',
          ],
          [`${nonCatalogRealmURL}AppListing/blog-app`, 'What this app does'],
        ]) {
          await visitOperatorMode({
            stacks: [[{ id, format: 'isolated' }]],
          });
          assert.dom('[data-test-listing-summary-title]').hasText(heading);
        }
      });

      test('screenshot thumbnails are named by position and expose which one is showing', async function (assert) {
        await visitOperatorMode({
          stacks: [[{ id: personListingId, format: 'isolated' }]],
        });
        await waitFor('[data-test-listing-thumb="2"]');
        assert
          .dom('[data-test-listing-thumb="0"] img')
          .hasAttribute('alt', 'Screenshot 1 of 3');
        assert
          .dom('[data-test-listing-thumb="1"] img')
          .hasAttribute('alt', 'Screenshot 2 of 3');
        assert
          .dom('[data-test-listing-thumb="2"] img')
          .hasAttribute('alt', 'Screenshot 3 of 3');
        assert
          .dom('[data-test-listing-thumb="0"]')
          .hasAttribute('aria-pressed', 'true');
        assert
          .dom('[data-test-listing-thumb="1"]')
          .hasAttribute('aria-pressed', 'false');
        assert
          .dom('[data-test-listing-thumb="2"]')
          .hasAttribute('aria-pressed', 'false');

        await click('[data-test-listing-thumb="1"]');
        assert
          .dom('[data-test-listing-thumb="0"]')
          .hasAttribute('aria-pressed', 'false');
        assert
          .dom('[data-test-listing-thumb="1"]')
          .hasAttribute('aria-pressed', 'true');
      });

      test('a listing with a video opens on it and switches to a screenshot and back', async function (assert) {
        await visitOperatorMode({
          stacks: [[{ id: clipListingId, format: 'isolated' }]],
        });
        await waitFor('[data-test-listing-video]');
        assert
          .dom('[data-test-listing-video]')
          .hasAttribute(
            'preload',
            'none',
            'nothing is fetched before playback',
          );
        assert
          .dom('[data-test-listing-thumb="video"]')
          .hasAttribute('aria-pressed', 'true');
        assert
          .dom('[data-test-listing-thumb="0"]')
          .hasAttribute('aria-pressed', 'false');

        await click('[data-test-listing-thumb="0"]');
        assert.dom('[data-test-listing-video]').doesNotExist();
        assert
          .dom('[data-test-listing-thumb="0"]')
          .hasAttribute('aria-pressed', 'true');

        await click('[data-test-listing-thumb="video"]');
        assert.dom('[data-test-listing-video]').exists();
      });

      test("a submission collects the listing's video and links it by a relative path", async function (assert) {
        let result = await new CollectSubmissionFilesCommand(
          getService('tool-service').commandContext,
        ).execute({
          listingId: clipListingId,
          listingRealm: nonCatalogRealmURL,
        });
        let files = result.allFileContents ?? [];
        let video = files.find((file) =>
          file.filename?.endsWith('Video/stub.mp4'),
        );
        assert.ok(video?.isBinary, 'the video file is collected');
        assert.strictEqual(
          video?.contents,
          'AAAAEGZ0eXBpc29tAAAAAA==',
          'with its bytes',
        );
        let listing = files.find((file) =>
          file.filename?.endsWith('Listing/clip.json'),
        );
        let link: string =
          JSON.parse(listing?.contents ?? '{}').data?.relationships?.video
            ?.links?.self ?? '';
        assert.strictEqual(
          new URL(link, `http://submission/${listing?.filename}`).pathname,
          `/${video?.filename}`,
          `the listing's relative link (${link}) leads to the collected file`,
        );
        assert.notOk(link.includes('://'), 'the link is relative');
      });

      test('a video longer than the limit is left out', async function (assert) {
        await visitOperatorMode({
          stacks: [[{ id: clipLongListingId, format: 'isolated' }]],
        });
        await waitFor('[data-test-listing-screenshot]');
        assert.dom('[data-test-listing-video]').doesNotExist();
        assert.dom('[data-test-listing-thumb="video"]').doesNotExist();
      });

      test('a video larger than the limit is left out', async function (assert) {
        await visitOperatorMode({
          stacks: [[{ id: clipBigListingId, format: 'isolated' }]],
        });
        await waitFor('[data-test-listing-screenshot]');
        assert.dom('[data-test-listing-video]').doesNotExist();
        assert.dom('[data-test-listing-thumb="video"]').doesNotExist();
      });

      // The fixture clip never has a frame to show, so each wait below runs
      // past the listing's five second start limit.
      test('a video that does not start gives way to the screenshot, unless the visitor asked for it', async function (assert) {
        await visitOperatorMode({
          stacks: [[{ id: clipListingId, format: 'isolated' }]],
        });
        await waitFor('[data-test-listing-video]');
        await waitUntil(
          () => !document.querySelector('[data-test-listing-video]'),
          { timeout: 10_000 },
        );
        assert
          .dom('[data-test-listing-thumb="0"]')
          .hasAttribute('aria-pressed', 'true', 'the screenshot takes over');

        await click('[data-test-listing-thumb="video"]');
        await new Promise((resolve) => setTimeout(resolve, 6000));
        assert
          .dom('[data-test-listing-video]')
          .exists('a video the visitor picked is not timed');
      });

      test('a listing with only a video keeps its player when the video does not start', async function (assert) {
        await visitOperatorMode({
          stacks: [[{ id: clipOnlyListingId, format: 'isolated' }]],
        });
        await waitFor('[data-test-listing-video][autoplay]');
        await waitUntil(
          () => !document.querySelector('[data-test-listing-video][autoplay]'),
          { timeout: 10_000 },
        );
        assert
          .dom('[data-test-listing-video]')
          .hasAttribute('controls', '', 'the visitor can still press play');
      });

      test('a visitor who asked for reduced motion gets a video that waits for them', async function (assert) {
        let originalMatchMedia = window.matchMedia;
        window.matchMedia = (query: string) =>
          query === '(prefers-reduced-motion: reduce)'
            ? ({ matches: true } as MediaQueryList)
            : originalMatchMedia.call(window, query);
        try {
          await visitOperatorMode({
            stacks: [[{ id: clipListingId, format: 'isolated' }]],
          });
          await waitFor('[data-test-listing-video]');
          assert
            .dom('[data-test-listing-video]')
            .doesNotHaveAttribute('autoplay');
          assert
            .dom('[data-test-listing-video]')
            .hasAttribute('controls', '', 'the visitor can press play');
        } finally {
          window.matchMedia = originalMatchMedia;
        }
      });

      test("Summary shows only the first two of a listing's examples", async function (assert) {
        await visitOperatorMode({
          stacks: [[{ id: threeExamplesListingId, format: 'isolated' }]],
        });

        await waitFor('[data-test-listing-summary-example]');
        assert
          .dom(
            '[data-test-listing-summary] [data-test-listing-summary-example]',
          )
          .exists({ count: 2 }, 'Summary stops at two examples');

        await click('[data-test-listing-tab="Examples"]');
        await waitUntil(
          () =>
            document.querySelectorAll(
              '[data-test-listing-examples] [data-test-listing-example]',
            ).length === 3,
          { timeout: 10_000 },
        );
        assert
          .dom('[data-test-listing-examples] [data-test-listing-example]')
          .exists({ count: 3 }, 'the Examples tab shows every example');
      });

      test('listing with spec that has a missing specType groups it under unknown', async function (assert) {
        const unknownListingId = `${nonCatalogRealmURL}Listing/unknown-only`;
        await visitOperatorMode({
          stacks: [
            [
              {
                id: unknownListingId,
                format: 'isolated',
              },
            ],
          ],
        });

        await click('[data-test-listing-tab="Includes"]');
        assert
          .dom('[data-test-listing-includes] [data-test-listing-spec-group]')
          .exists({ count: 1 });
        assert
          .dom('[data-test-listing-spec-group="unknown"]')
          .containsText('Other', 'unknown specs group under the Other label');
        assert
          .dom('[data-test-listing-spec-group="unknown"] [data-test-spec-card]')
          .exists({ count: 1 });
      });

      test('unknown-only listing shows all default fallback texts', async function (assert) {
        const unknownListingId = `${nonCatalogRealmURL}Listing/unknown-only`;
        await visitOperatorMode({
          stacks: [
            [
              {
                id: unknownListingId,
                format: 'isolated',
              },
            ],
          ],
        });

        assert
          .dom('[data-test-listing-summary]')
          .containsText('No summary provided.');
        assert
          .dom('[data-test-listing-summary-example]')
          .doesNotExist('no examples section on Summary without examples');
        assert
          .dom('[data-test-listing-tags]')
          .doesNotExist('tags card is omitted when there are no tags');

        await click('[data-test-listing-tab="Examples"]');
        assert
          .dom('[data-test-listing-examples]')
          .containsText('No examples provided.');

        await click('[data-test-listing-tab="License"]');
        assert
          .dom('[data-test-listing-license]')
          .containsText('Open Remix', 'license falls back to Open Remix');
      });

      test('remix button does not exist when a listing has no specs', async function (assert) {
        await visitOperatorMode({
          stacks: [
            [
              {
                id: emptyListingId,
                format: 'isolated',
              },
            ],
          ],
        });
        await click('[data-test-listing-tab="Includes"]');
        assert
          .dom('[data-test-listing-includes]')
          .containsText('No specs included.');
        assert.dom('[data-test-catalog-listing-action]').doesNotExist();
      });

      test('remix button does not exist when a skill listing has no skills', async function (assert) {
        const emptySkillListingId = incompleteSkillListingId;
        await visitOperatorMode({
          stacks: [
            [
              {
                id: emptySkillListingId,
                format: 'isolated',
              },
            ],
          ],
        });
        assert
          .dom('[data-test-listing-use-skills-button]')
          .doesNotExist(
            'Use Skills button is omitted when the listing has no skills',
          );
        assert.dom('[data-test-catalog-listing-action]').doesNotExist();
      });
    });
  });

  module(
    'Acceptance | Catalog | catalog app - no writable workspace',
    function (hooks) {
      setupApplicationTest(hooks);
      setupLocalIndexing(hooks);
      setupOnSave(hooks);
      setupRealmCacheTeardown(hooks);

      // The catalog is the only realm the user has, and a listing can't be
      // remixed into its own realm.
      let mockMatrixUtils = setupMockMatrix(hooks, {
        loggedInAs: '@testuser:localhost',
        activeRealms: [catalogRealmMockURL],
      });

      hooks.beforeEach(async function () {
        setupUserSubscription();
        setupAuthEndpoints();
        await withCachedRealmSetup(async () => {
          await setupAcceptanceTestRealm({
            realmURL: catalogRealmMockURL,
            mockMatrixUtils,
            contents: {
              ...SYSTEM_CARD_FIXTURE_CONTENTS,
              ...makeMockCatalogContents(catalogRealmMockURL, catalogRealmURL),
            },
          });
        });
        // The listing offers the realms the realm service says the user can
        // write to. The test mocks mint write sessions for realms by default,
        // and sessions left in the browser by earlier tests are restored, so
        // the user is made workspace-less where the listing asks.
        getService('realm').canWrite = () => false;
      });

      let remixButton = `[data-test-card="${catalogRealmAuthorListingId}"] [data-test-catalog-listing-action="Remix into my realm"]`;
      let menu = '[data-test-boxel-dropdown-content]';
      let noWorkspaceItem = `${menu} [data-test-boxel-menu-item-header] [data-test-boxel-menu-item-text="No workspace to remix into"]`;
      let createItem = `${menu} [data-test-boxel-menu-item-text="Create a workspace to remix into"]`;

      async function openRemixMenu() {
        await visitOperatorMode({
          stacks: [[{ id: catalogRealmAuthorListingId, format: 'isolated' }]],
        });
        await waitFor(remixButton);
        await click(remixButton);
      }

      // Waits for the open menu's empty state. When the menu shows something
      // else, the failure says what.
      async function assertEmptyState(assert: Assert) {
        await waitFor(menu);
        try {
          await waitFor(noWorkspaceItem);
        } catch {
          // reported by the assertions below
        }
        let shown = find(menu)?.textContent?.replace(/\s+/g, ' ').trim();
        assert
          .dom(noWorkspaceItem)
          .exists(`the menu says there is no workspace; it shows "${shown}"`);
        assert
          .dom(createItem)
          .exists(`the menu offers to create a workspace; it shows "${shown}"`);
      }

      test('the remix menu offers to create a workspace', async function (assert) {
        await openRemixMenu();
        await assertEmptyState(assert);
        assert
          .dom(`${menu} [data-test-boxel-menu-item]`)
          .exists({ count: 2 }, 'the menu lists no workspace');
      });

      test('the remix menu does not offer to create a workspace while the workspaces are loading', async function (assert) {
        // Holds the listing's workspace list open until released.
        let { default: GetAllRealmMetas } = await getService(
          'loader-service',
        ).loader.import<any>(
          '@cardstack/boxel-host/commands/get-all-realm-metas',
        );
        let execute = GetAllRealmMetas.prototype.execute;
        let release!: () => void;
        let held = new Promise<void>((resolve) => (release = resolve));
        GetAllRealmMetas.prototype.execute = async function (
          this: unknown,
          ...args: unknown[]
        ) {
          await held;
          return execute.apply(this, args);
        };
        try {
          await openRemixMenu();
          assert.dom(`${menu} [data-test-boxel-menu-loading]`).exists();
          assert.dom(noWorkspaceItem).doesNotExist();
          assert.dom(createItem).doesNotExist();
          release();
          await assertEmptyState(assert);
        } finally {
          release();
          GetAllRealmMetas.prototype.execute = execute;
        }
      });

      test('creating a workspace from the remix menu runs the create and reports its failure', async function (assert) {
        // The realm-server mock has no realm-creation endpoint, so the create
        // is stubbed to record the call and refuse it.
        let createRealmCalls: unknown[] = [];
        getService('realm-server').createRealm = async (args: unknown) => {
          createRealmCalls.push(args);
          throw new Error('realm creation refused');
        };
        let createError = `[data-test-card="${catalogRealmAuthorListingId}"] [data-test-catalog-listing-create-workspace-error="Remix into my realm"]`;
        await openRemixMenu();
        await assertEmptyState(assert);
        assert.dom(createError).doesNotExist();
        await click(createItem);
        await waitFor(createError);
        assert.strictEqual(
          createRealmCalls.length,
          1,
          'the create-workspace command ran',
        );
        assert.dom(createError).containsText("Couldn't create a workspace");
      });
    },
  );

  module(
    'Acceptance | Catalog | catalog app - remix into a new workspace',
    function (hooks) {
      setupApplicationTest(hooks);
      setupLocalIndexing(hooks);
      setupOnSave(hooks);
      setupRealmCacheTeardown(hooks);

      let mockMatrixUtils = setupMockMatrix(hooks, {
        loggedInAs: '@testuser:localhost',
        activeRealms: [catalogRealmMockURL, testDestinationRealmURL],
      });

      hooks.beforeEach(async function () {
        mockMatrixUtils.createAndJoinRoom({
          sender: '@testuser:localhost',
          name: 'room-test',
        });
        setupUserSubscription();
        setupAuthEndpoints();
        await withCachedRealmSetup(async () => {
          await setupAcceptanceTestRealm({
            realmURL: catalogRealmMockURL,
            mockMatrixUtils,
            contents: {
              ...SYSTEM_CARD_FIXTURE_CONTENTS,
              ...makeMockCatalogContents(catalogRealmMockURL, catalogRealmURL),
            },
          });
          await setupAcceptanceTestRealm({
            realmURL: testDestinationRealmURL,
            mockMatrixUtils,
            contents: {
              ...SYSTEM_CARD_FIXTURE_CONTENTS,
              ...makeDestinationRealmContents(),
            },
          });
          // The workspace the stubbed create returns. It is served from the
          // start, but is not in the user's workspace list until then.
          await setupAcceptanceTestRealm({
            realmURL: newWorkspaceURL,
            mockMatrixUtils,
            contents: {
              ...SYSTEM_CARD_FIXTURE_CONTENTS,
              ...makeDestinationRealmContents(),
            },
          });
        });
      });

      let newWorkspaceURL = 'http://test-realm/new-workspace/';
      let menu = '[data-test-boxel-dropdown-content]';
      let newWorkspaceItem = `${menu} [data-test-boxel-menu-item-text="New workspace"]`;

      async function openRemixMenu(name: string) {
        let button = `[data-test-card="${catalogRealmAuthorListingId}"] [data-test-catalog-listing-action="${name}"]`;
        await visitOperatorMode({
          stacks: [[{ id: catalogRealmAuthorListingId, format: 'isolated' }]],
        });
        await waitFor(button);
        await click(button);
        await waitFor(newWorkspaceItem);
      }

      for (let name of ['Remix', 'Remix into my realm']) {
        test(`the "${name}" menu ends with a new workspace option`, async function (assert) {
          await openRemixMenu(name);
          let labels = [
            ...document.querySelectorAll(
              `${menu} [data-test-boxel-menu-item-text]`,
            ),
          ].map((el) => el.getAttribute('data-test-boxel-menu-item-text'));
          assert.true(
            labels.length > 1,
            `the workspaces are listed: ${labels.join(', ')}`,
          );
          assert.strictEqual(labels[labels.length - 1], 'New workspace');
          assert.false(labels.includes('No workspace to remix into'));
        });
      }

      test('choosing a new workspace creates it and remixes the listing into it', async function (assert) {
        let createRealmCalls = 0;
        getService('realm-server').createRealm = async () => {
          createRealmCalls++;
          return new URL(newWorkspaceURL);
        };
        await openRemixMenu('Remix into my realm');
        await click(newWorkspaceItem);
        let state = getService('operator-mode-state-service');
        await waitUntil(() => state.state.submode === 'code', {
          timeout: 30_000,
          timeoutMessage: 'the remix did not open code mode',
        });
        await settled();
        assert.strictEqual(createRealmCalls, 1, 'one workspace was created');
        let codePath = String(state.state.codePath);
        assert.true(
          codePath.startsWith(newWorkspaceURL) && codePath.includes('author'),
          `the remixed listing's code is open in the new workspace: ${codePath}`,
        );
      });

      test('while a workspace is being created, neither button starts another', async function (assert) {
        let listing = `[data-test-card="${catalogRealmAuthorListingId}"]`;
        let button = (name: string) =>
          `${listing} [data-test-catalog-listing-action="${name}"]`;
        let createRealmCalls = 0;
        let release!: () => void;
        let held = new Promise<void>((resolve) => (release = resolve));
        getService('realm-server').createRealm = async () => {
          createRealmCalls++;
          await held;
          return new URL(newWorkspaceURL);
        };
        let installs = 0;
        let { virtualNetwork } = getService('network');
        let countInstalls = async (request: Request) => {
          if (request.url === `${newWorkspaceURL}_atomic`) {
            installs++;
          }
          return null;
        };
        virtualNetwork.mount(countInstalls, { prepend: true });
        try {
          await openRemixMenu('Remix');
          // Not awaited while the create is held: a click resolves only once
          // the app settles.
          let clicks = [click(newWorkspaceItem)];
          await waitUntil(() => createRealmCalls === 1 && !find(menu));
          for (let name of ['Remix', 'Remix into my realm']) {
            await waitFor(
              `${button(name)} [data-test-boxel-button-loading-indicator]`,
            );
            clicks.push(click(button(name)));
            await waitFor(newWorkspaceItem);
            clicks.push(click(newWorkspaceItem));
            await waitUntil(() => !find(menu));
          }
          release();
          await Promise.all(clicks);
          let state = getService('operator-mode-state-service');
          await waitUntil(() => state.state.submode === 'code', {
            timeout: 30_000,
            timeoutMessage: 'the remix did not open code mode',
          });
          await settled();
          assert.strictEqual(createRealmCalls, 1, 'one workspace was created');
          assert.strictEqual(installs, 1, 'the listing was remixed once');
        } finally {
          release();
          virtualNetwork.unmount(countInstalls);
        }
      });

      test('while a remix into a workspace is under way, neither button starts another', async function (assert) {
        let button = (name: string) =>
          `[data-test-card="${catalogRealmAuthorListingId}"] [data-test-catalog-listing-action="${name}"]`;
        let createRealmCalls = 0;
        getService('realm-server').createRealm = async () => {
          createRealmCalls++;
          return new URL(newWorkspaceURL);
        };
        let installs = 0;
        let release!: () => void;
        let held = new Promise<void>((resolve) => (release = resolve));
        let { virtualNetwork } = getService('network');
        let holdInstalls = async (request: Request) => {
          if (request.url.endsWith('/_atomic')) {
            installs++;
            await held;
          }
          return null;
        };
        virtualNetwork.mount(holdInstalls, { prepend: true });
        try {
          await openRemixMenu('Remix');
          // Not awaited while the install is held: a click resolves only once
          // the app settles.
          let clicks = [
            click(
              `${menu} [data-test-boxel-menu-item-text="Test Workspace B"]`,
            ),
          ];
          await waitUntil(() => installs === 1 && !find(menu), {
            timeout: 30_000,
          });
          for (let name of ['Remix', 'Remix into my realm']) {
            await waitFor(
              `${button(name)} [data-test-boxel-button-loading-indicator]`,
            );
            clicks.push(click(button(name)));
            await waitFor(newWorkspaceItem);
            clicks.push(click(newWorkspaceItem));
            await waitUntil(() => !find(menu));
          }
          release();
          await Promise.all(clicks);
          await settled();
          assert.strictEqual(createRealmCalls, 0, 'no workspace was created');
          assert.strictEqual(installs, 1, 'the listing was remixed once');
        } finally {
          release();
          virtualNetwork.unmount(holdInstalls);
        }
      });

      test('only the latest failure shows, whichever kind it is', async function (assert) {
        getService('realm-server').createRealm = async () => {
          throw new Error('realm creation refused');
        };
        let { virtualNetwork } = getService('network');
        let refuseWrite = async (request: Request) =>
          request.url === `${testDestinationRealmURL}_atomic`
            ? new Response(
                JSON.stringify({ errors: [{ detail: 'write refused' }] }),
                { status: 500 },
              )
            : null;
        virtualNetwork.mount(refuseWrite, { prepend: true });
        let listing = `[data-test-card="${catalogRealmAuthorListingId}"]`;
        let panelButton = `${listing} [data-test-catalog-listing-action="Remix into my realm"]`;
        let titleRowButton = `${listing} [data-test-catalog-listing-action="Remix"]`;
        let existingItem = `${menu} [data-test-boxel-menu-item-text="Test Workspace B"]`;
        let remixError = '[data-test-catalog-listing-action-error]';
        let createError = '[data-test-catalog-listing-create-workspace-error]';
        try {
          await openRemixMenu('Remix');
          await click(existingItem);
          await waitFor(remixError, { timeout: 30_000 });

          await click(panelButton);
          await waitFor(newWorkspaceItem);
          await click(newWorkspaceItem);
          await waitFor(createError);
          assert.dom(remixError).doesNotExist('the create cleared it');

          await click(titleRowButton);
          await waitFor(existingItem);
          await click(existingItem);
          await waitFor(remixError, { timeout: 30_000 });
          assert.dom(createError).doesNotExist('the remix cleared it');
        } finally {
          virtualNetwork.unmount(refuseWrite);
        }
      });

      test('a failed create keeps the listing open and says so', async function (assert) {
        getService('realm-server').createRealm = async () => {
          throw new Error('realm creation refused');
        };
        let createError = `[data-test-card="${catalogRealmAuthorListingId}"] [data-test-catalog-listing-create-workspace-error="Remix into my realm"]`;
        await openRemixMenu('Remix into my realm');
        await click(newWorkspaceItem);
        await waitFor(createError);
        assert.dom(createError).containsText("Couldn't create a workspace");
      });
    },
  );
}
