import { rri } from '@cardstack/runtime-common';

// The Ticket card's ref, for queries scoped to `realm`. Built from this
// module's own address (not an import, because ticket.gts imports these
// modules back), so it follows the folder wherever the cards are installed.
export function ticketRefIn(realm: string | undefined) {
  // tsc rejects `import.meta` when it type-checks this file as CommonJS; the
  // realm loader always provides it.
  // @ts-ignore
  let here: string = (import.meta as any).url;
  return realm
    ? {
        module: rri(new URL('../ticket', here).href),
        name: 'Ticket',
      }
    : undefined;
}
