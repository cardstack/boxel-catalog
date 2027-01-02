import {
  getRelationshipMembershipState,
  getStore,
  type CardContext,
} from '@cardstack/base/card-api';
import { isCardInstance } from '@cardstack/runtime-common';
import { Listing } from '../../listing/listing';

import UseAiAssistantCommand from '@cardstack/boxel-host/commands/ai-assistant';
import ListingRemixCommand from '@cardstack/catalog/commands/listing-remix';
import ShowCardCommand from '@cardstack/boxel-host/commands/show-card';

// Opens a listing's details on the stack. Takes the id alone so a prerendered
// tile, which has no Listing instance yet, can open its listing too.
export async function viewListing(
  context: CardContext | undefined,
  cardId: string,
): Promise<void> {
  const commandContext = context?.commandContext;
  if (!commandContext) {
    return;
  }
  await new ShowCardCommand(commandContext).execute({
    cardId,
    format: 'isolated',
  });
}

// Opens a listing's first example, for a prerendered tile that has only the
// listing's id. Answers false when there is no example to open.
export async function previewListing(
  context: CardContext | undefined,
  cardId: string,
): Promise<boolean> {
  let listing = await context?.store.get(cardId);
  if (!context || !isCardInstance(listing)) {
    return false;
  }
  let { preview } = resolveListingActions(listing as Listing, context);
  await preview?.();
  return Boolean(preview);
}

// The link to the example a listing's Preview opens, or undefined when it has
// none. Read without loading the example. Skips examples already known to be
// broken, as Preview does.
function previewReferenceOf(listing: Listing) {
  return getRelationshipMembershipState(listing, 'examples').membership?.find(
    ({ kind }) => kind === 'present' || kind === 'not-loaded',
  )?.reference;
}

// The URL of the card a listing's Preview opens, if there is one.
export function previewURLOf(listing: Listing): string | undefined {
  let reference = previewReferenceOf(listing);
  return reference ? getStore(listing).openableURL(reference) : undefined;
}

// Whether a click asks the browser for a new tab, a new window or a download.
export function isModifiedClick(event: Event): boolean {
  let { metaKey, ctrlKey, shiftKey, altKey } = event as MouseEvent;
  return metaKey || ctrlKey || shiftKey || altKey;
}

// Typed available actions mapped to function signatures

export interface BaseAction {
  view: () => Promise<void>;
}
export interface SkillActions extends BaseAction {
  readonly type: 'skill';
  preview: () => Promise<void>;
  addSkillsToRoom?: () => Promise<void>;
  remix?: (realmUrl: string) => Promise<void>;
}

export interface RegularActions extends BaseAction {
  readonly type: 'regular';
  preview?: () => Promise<void>;
  remix?: (realmUrl: string) => Promise<void>;
}

export interface ThemeActions extends BaseAction {
  readonly type: 'theme';
  preview?: () => Promise<void>;
  remix?: (realmUrl: string) => Promise<void>;
}

export type ListingActions = SkillActions | RegularActions | ThemeActions;

// Whether a linksToMany field holds any link. Reading a linksToMany field
// loads every card it links to, so an action's availability is derived from
// the link list, without reading the field.
function hasLinks(
  listing: Listing,
  fieldName: 'examples' | 'specs' | 'skills',
): boolean {
  return Boolean(
    getRelationshipMembershipState(listing, fieldName).membership?.length,
  );
}

// Reads a linksToMany field and waits for the cards it links to.
async function loadLinks<T>(listing: Listing, read: () => T[]): Promise<T[]> {
  read();
  await getStore(listing).loaded();
  return read().filter(Boolean);
}

/**
 * Resolves listing type and returns appropriate action configuration
 */
export function resolveListingActions(
  listing: Listing,
  context: CardContext,
): ListingActions {
  const hasExamples = hasLinks(listing, 'examples');
  const canPreview = Boolean(previewReferenceOf(listing));
  const hasSpecs = hasLinks(listing, 'specs');
  const hasSkills = hasLinks(listing, 'skills');
  const isSkillListing = listing.constructor?.name === 'SkillListing';
  const isThemeListing = listing.constructor?.name === 'ThemeListing';

  // Create appropriate adapter instances
  const cardOrFieldAdapter = new CardOrFieldListingAdapter(context);
  const skillAdapter = new SkillListingAdapter(context);

  // Return typed adapter based on listing condition
  if (isSkillListing) {
    return {
      type: 'skill',
      ...(canPreview && {
        preview: () => skillAdapter.preview(listing),
      }),
      ...(hasSkills && {
        addSkillsToRoom: () => skillAdapter.addSkillsToRoom(listing),
      }),
      ...(hasSkills && {
        remix: (realmUrl: string) => skillAdapter.remix(listing, realmUrl),
      }),
      view: () => skillAdapter.view(listing),
    } as SkillActions;
  }

  if (isThemeListing) {
    return {
      type: 'theme',
      ...(canPreview && {
        preview: () => cardOrFieldAdapter.preview(listing),
      }),
      ...((hasSpecs || hasSkills || hasExamples) && {
        remix: (realmUrl: string) =>
          cardOrFieldAdapter.remix(listing, realmUrl),
      }),
      view: () => cardOrFieldAdapter.view(listing),
    } as ThemeActions;
  }

  return {
    type: 'regular',
    ...(canPreview && {
      preview: () => cardOrFieldAdapter.preview(listing),
    }),
    ...(hasSpecs && {
      remix: (realmUrl: string) => cardOrFieldAdapter.remix(listing, realmUrl),
    }),
    view: () => cardOrFieldAdapter.view(listing),
  } as RegularActions;
}

/**
 * Base adapter class with common functionality - preview and view only
 */
export class BaseListingAdapter {
  context: CardContext;
  // Common action implementations available to all adapters
  constructor(context: CardContext) {
    this.context = context;
  }

  async preview(listing: Listing): Promise<void> {
    const commandContext = this.context.commandContext;
    if (!commandContext) {
      return;
    }
    const [example] = await loadLinks(listing, () => listing.examples ?? []);
    if (!example) throw new Error('No examples available');
    await new ShowCardCommand(commandContext).execute({
      cardId: example.id,
    });
  }

  async view(listing: Listing): Promise<void> {
    if (!listing.id) throw new Error('No listing id available');
    await viewListing(this.context, listing.id);
  }
}

/**
 * Card or Field listing adapter - includes remix
 */
export class CardOrFieldListingAdapter extends BaseListingAdapter {
  async remix(listing: Listing, realmUrl: string): Promise<void> {
    if (!realmUrl) throw new Error('Realm URL required for remix action');
    const commandContext = this.context.commandContext;
    if (!commandContext) throw new Error('Missing commandContext');
    await new ListingRemixCommand(commandContext).execute({
      realm: realmUrl,
      listing: listing,
    });
  }
}

/**
 * Skill listing adapter - includes remix + addSkillsToRoom
 */
export class SkillListingAdapter extends CardOrFieldListingAdapter {
  async addSkillsToRoom(listing: Listing): Promise<void> {
    const commandContext = this.context.commandContext;
    if (!commandContext) throw new Error('Missing commandContext');
    const skills = await loadLinks(listing, () => listing.skills ?? []);
    if (!skills.length) throw new Error('No skills available');
    const useAiAssistantCommand = new UseAiAssistantCommand(commandContext);
    await useAiAssistantCommand.execute({
      skillCards: skills,
      openRoom: true,
    });
  }
}
