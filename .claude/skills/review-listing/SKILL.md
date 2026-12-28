---
name: review-listing
description: Review a Boxel catalog listing for completeness — does it show well in the catalog, does it arrive whole and working when someone installs it, and can a person or an agent tell how to use it — and return a verdict with evidence per check. Use when the user types /review-listing, or says "review the listing", "review this listing PR", "is this listing complete", "is it ready to list", "check the listing", "listing review", "what is this listing missing", "is it standalone", or names a listing file, a boxel-catalog PR or branch that adds or changes a listing. Argument: a listing path or URL, a PR number, a branch, or "all" (e.g. "/review-listing 1107", "/review-listing 46f065-popover").
---

# Review Listing

A listing is complete when three readers are served:

- **The browser** finds it in the catalog and knows from the tile and the page what they would get.
- **The taker** installs or remixes it and gets something that works, with nothing left behind in the catalog.
- **The agent** finds its specs in a search and can use the code from the description alone.

You review; you change nothing and post nothing unless asked. Every check ends as **pass**, **fail**, or **not run**, with the evidence beside it. A check you could not run is "not run", never "pass".

## 1. Resolve what to review

- **Listing path or folder:** read it in this checkout; change nothing.
- **PR or branch:** `gh pr diff <n> --repo cardstack/boxel-catalog --name-only`, keep the `*Listing/*.json` files, and check the PR head out in a throwaway worktree: `git fetch origin pull/<n>/head && git worktree add --detach <dir> FETCH_HEAD` (this works for a fork's PR too). Never switch the user's checkout, and remove the worktree when the review is done (`git worktree remove <dir>`).
- **"all":** say the count first; run only step 2 unless asked for more.

## 2. Run the static check

```sh
python3 -I .claude/skills/review-listing/check.py <catalog-root> <listing.json>...
```

Run the script from this checkout; `<catalog-root>` is the tree under review (this checkout, or the PR's worktree). Listing paths are relative to `<catalog-root>`, as `gh pr diff --name-only` prints them, not to where you run the script. Every BLOCK is a fail. Read each WARN and decide; do not paste them through. What it knows, from `packages/runtime-common/catalog.ts` and the catalog's `commands/listing-install.ts`: install copies **the module of each linked spec** and **the module of each example, supporting card and card they link to**, byte for byte, keeping their paths. It follows no imports and rewrites none. `catalog.ts` is in the boxel repo, so the script cannot notice when `planModuleInstall` or `planInstanceInstall` change there: re-read those two functions on boxel `main` before you report a "breaks after install" BLOCK. So:

- A copied module that imports an uncopied one **by relative path** breaks after install. Fail.
- A copied module that imports **through `@cardstack/catalog/…`** keeps running the catalog's code. It works, but the taker cannot change that part, and a spec linked for it installs a copy nothing uses. Report it as "tied to the catalog", name the file, and say whether the importing file is this listing's own or shared with other listings (a shared file is a decision for the user, not a fix to make quietly).
- `info` lines list outside packages and hard-coded hosts. A package the app does not provide, or a host the code calls (an API, a proxy, AI credits), is a dependency the listing must declare in its summary or readme.

## 3. Is it worth listing

- **One job.** Say the job in one sentence without "and". If you cannot, it is two listings or an app.
- **Not already there.** Compare with every other listing of the same kind, and with the Pret UI specs (`Spec/*.json` adopting `pretui-component`) by name and description. Built on a Pret UI component: fine. Same name, different job: rename. Same job: fail, unless the summary says what this one does that the other does not.
- **Built from what exists.** For each card and field the listing defines, name the concept (a person, a money amount, a status, a date, a picture, a line item, a survey question) and search the base realm and this repo's `cards/` and `fields/` for it, as the `catalog-reuse` skill from the `boxel-skills` plugin describes. A concept kept as plain text or redefined when a shared type covers it is a fail: name the type to reuse. A type the listing rightly had to write is a pass; say what you searched for.
- **Right kind.** The listing class matches what the taker gets (the script checks a spec of that type is linked).

## 4. The shop window

- **Name and summary:** the summary is written for the person who would take the listing, not for its builder. Its first sentence says the job with the person in it ("Track every applicant from first email to offer"), then what they bring, then what they get. It does not open with the card's name or "A card that", and it does not describe the machinery (cards, specs, fields, components, exports, realms). The name says what the person does with it, and never contains "Definition" or "Card". The first 90 characters are all a tile shows. Quote each line that breaks one of these. Rewrite only if asked.
- **True:** every claim in the summary and readme (a variant, an argument, a format, a behaviour) is in the source. Grep for each; a claim you cannot find is a fail.
- **Thumbnail and images:** Read them. They must show this listing's own example, be legible at tile size, and carry no account name, email or private workspace.
- **Categories and tags:** same ones its nearest siblings use, so it turns up beside them in a filter.
- **Examples:** at least two, different enough to show range (a variant, a state, a size), with believable data. **The first example is the one install opens and remix starts from**, so it must be the best one, not the first one made.

## 5. Can they use it

For each linked spec the taker would import (not internal helpers):

- The description says what it is for in one sentence a search would match.
- The readme has the import line, the smallest working usage, and the arguments or fields. Check each named argument against the signature in the source.
- For a card or app whose use is not obvious from opening it, a linked Skill or a readme section says how to start.

## 6. Seen rendered

- Capture each example in fitted format at 396 by 176 and read the image. On the listing page the examples sit two to a row with a minimum height of 11rem (176px) and a width that follows the panel (`.examples-grid` in `catalog-app/listing/listing.gts`); 396 is a fixed width chosen so that two reviewers get the same capture. A tile is incomplete when it shows an error, a placeholder icon, an empty title, or text cut mid-word. The first two examples matter most: the Summary panel shows them without a click. This needs the listing deployed or a local realm; on an unmerged PR without a local stack it is "not run".
- Open each example isolated and in edit. No error card, no blank region, nothing clipped. This is where an example with missing linked data shows up.

## 7. Installed

The only proof of "standalone". In a running app, with `boxel-skills:catalog-listing`, install into a scratch workspace made for the purpose. Then check: the example opens, no indexing errors (`boxel-cli:indexing-errors`), and the installed files match what step 2 predicted. Ask before deleting the scratch workspace. No running app or no listing deployed: "not run".

## 8. If it is a PR

- Adds or edits only what the listing needs; no file moved or renamed (paths are other listings' import addresses).
- No file from boxel's `packages/catalog/test-subset.json` touched without a paired boxel PR (`catalog-pairing`).
- boxel-catalog is public: no ticket ids, realm URLs or account names in the files, title or body.

## 9. Report

Lead with the verdict, then the table.

- **Not complete:** any fail. List what to fix, worst first.
- **Complete on paper:** no fail, but step 6 or 7 not run. Say which, and what it would take to run it.
- **Complete:** steps 2 to 7 pass with evidence.

| Check | Result | Evidence |
|---|---|---|

Mark each finding as **this listing's** (its own files) or **inherited** (a shared file other listings also use). For several listings, one row per listing first, then the detail for the ones that fail. End with anything left on the machine (worktrees, scratch workspaces).

## Changing the script

When `check.py` raises a false alarm, fix the script, not the report: run it over every listing on `main` before and after, and keep the change only if no real finding disappears. Then run `python3 -I .claude/skills/review-listing/test_check.py`, and add a case there for the rule you changed.
