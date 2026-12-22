import { realmURL, type CommandContext } from '@cardstack/runtime-common';
import { getCard } from '@cardstack/catalog/utils/find-card';
import {
  booksSettings,
  type BooksSettings,
} from '@cardstack/catalog/cards/accounting/ledger-settings';

/**
 * The books' settings (realm.json → config) of the realm a card lives in, read from
 * inside a command. A card fetched in a command does not load its query-backed
 * `settings` link, so a computed that reads it (ExpenseClaim.currency) falls back to
 * the defaults (USD). This reads the realm's config card directly instead.
 */
export async function realmBooksSettings(
  ctx: CommandContext,
  card: object,
): Promise<BooksSettings> {
  let href = (card as any)?.[realmURL]?.href as string | undefined;
  if (!href) {
    return booksSettings(undefined);
  }
  try {
    let config = await getCard(ctx, new URL('realm', href).href);
    return booksSettings((config as any)?.config);
  } catch {
    return booksSettings(undefined);
  }
}
