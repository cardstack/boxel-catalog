import {
  Command,
  PlanBuilder,
  canonicalModuleKey,
  planInstanceInstall,
  planModuleInstall,
  rri,
  type Loader,
} from '@cardstack/runtime-common';

import {
  CardDef,
  contains,
  containsMany,
  field,
  realmURL,
} from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';

import GetCardCommand from '@cardstack/boxel-host/tools/get-card';
import ReadBinaryFileCommand from '@cardstack/boxel-host/tools/read-binary-file';
import ReadSourceCommand from '@cardstack/boxel-host/tools/read-source';

const CATALOG = '@cardstack/catalog/';
// The catalog's own app and its Install, Remix and Submit commands. They run
// from the catalog for everyone, so a listing may use them where they are.
const CATALOG_APP = /^@cardstack\/catalog\/(catalog-app\/|commands\/listing-)/;

// The spec type each kind of listing exists to give people. Kinds that aren't
// here (a skill, a theme) don't need one of their own.
const KIND_SPECS: Record<string, string[]> = {
  AppListing: ['app', 'card'],
  CardListing: ['card'],
  FieldListing: ['field'],
  ComponentListing: ['component'],
};

export class CheckListingInput extends CardDef {
  @field listingId = contains(StringField, {
    description: 'The URL of the listing card to check',
  });
}

export class CheckListingResult extends CardDef {
  // Each one stops the listing from working for someone else.
  @field problems = containsMany(StringField);
  // Each one works, but the author should decide if it is meant.
  @field warnings = containsMany(StringField);
  // The files a person who installs the listing gets.
  @field installs = containsMany(StringField);
  // Packages from outside Boxel's own that the installed code imports.
  @field packages = containsMany(StringField);
}

const withoutComments = (source: string) =>
  source.replace(/\/\*[\s\S]*?\*\//g, '').replace(/^[ \t]*\/\/.*$/gm, '');

// Whether a module exports `name`. It reads the text, so checking a listing
// never runs its code. `export *` could export anything, so it counts.
export function exportsName(source: string, name: string): boolean {
  let code = withoutComments(source);
  let word = name.replace(/[^\w$]/g, '').replace(/\$/g, '\\$&');
  let declared =
    name === 'default'
      ? /\bexport\s+default\b/
      : new RegExp(
          `\\bexport\\s+(?:abstract\\s+|async\\s+)?(?:class|function\\*?|const|let|var|enum)\\s+${word}(?![\\w$])`,
        );
  return (
    declared.test(code) ||
    new RegExp(`\\bexport\\s*\\{[^}]*(?<![\\w$])${word}\\s*[,}]`).test(code) ||
    /\bexport\s+\*\s+from\b/.test(code)
  );
}

// Every address a module needs at run time: static imports and re-exports,
// lazy imports, and files named with `new URL('./x', import.meta.url)`.
// Imports of types alone are left out, since they are gone once it runs.
// ponytail: a text match, so it misses an address built from variables; use a
// real parser if that ever matters.
export function importsOf(source: string): string[] {
  let code = withoutComments(source);
  let found = new Set<string>();
  let statics =
    /^[ \t]*(?:import|export)\s+(?!type\s)(?:([^'";]*?)\sfrom\s+)?['"]([^'"]+)['"]/gm;
  for (let [, names, address] of code.matchAll(statics)) {
    let named = names?.trim().match(/^\{([\s\S]*)\}$/)?.[1];
    let parts = named?.split(',').filter((part) => part.trim());
    if (parts?.length && parts.every((part) => /^\s*type\s/.test(part))) {
      continue;
    }
    found.add(address);
  }
  let lazy =
    /\bimport\(\s*['"]([^'"]+)['"]|\bnew URL\(\s*['"](\.[^'"]+)['"]\s*,\s*import\.meta\.url/g;
  for (let [, module, file] of code.matchAll(lazy)) {
    found.add(module ?? file);
  }
  return [...found];
}

const messageOf = (e: unknown) => (e instanceof Error ? e.message : String(e));

// Works out what installing a listing would copy, with the planner that Install
// and Submit to Catalog use, and reports what would be left behind. It only
// reads. Whether the summary is true and the examples look right is for the
// skill to judge.
export default class CheckListingCommand extends Command<
  typeof CheckListingInput,
  typeof CheckListingResult
> {
  static actionVerb = 'Check listing';
  description =
    'Check a catalog listing without changing it: which files would install, which imports and skill tools would be left behind, broken links, and missing catalog details.';

  requireInputFields = ['listingId'];

  async getInputType() {
    return CheckListingInput;
  }

  protected async run(input: CheckListingInput): Promise<CheckListingResult> {
    let ctx = this.commandContext;
    // The realm's loader puts itself on `import.meta` of each module it runs.
    // @ts-ignore this file only ever runs in that loader
    let loader = (import.meta as any).loader as Loader;
    let network = loader.getVirtualNetwork()!;
    let problems = new Set<string>();
    let warnings = new Set<string>();
    let packages = new Set<string>();

    let resolve = (address: string, base?: string) =>
      network.resolveURL(address, base).href;
    let keyOf = (address: string) => canonicalModuleKey(rri(address), network);
    let getCard = (cardId: string): Promise<CardDef> =>
      new GetCardCommand(ctx).execute({ cardId } as any) as Promise<CardDef>;
    let readText = async (path: string): Promise<string> =>
      (await new ReadSourceCommand(ctx).execute({ path } as any)).content;
    let readData = async (id: string): Promise<any> =>
      JSON.parse(await readText(`${id}.json`)).data;

    let listingId = resolve(input.listingId.trim().replace(/\.json$/, ''));
    let listing = await getCard(listingId);
    let realm = (listing as any)[realmURL]?.href as string;
    let nameOf = (address: string) =>
      address.startsWith(realm) ? address.slice(realm.length) : address;

    let linksOf = (data: any, base: string, fieldName?: string): string[] =>
      Object.entries<any>(data?.relationships ?? {})
        .filter(
          ([key, link]) =>
            typeof link?.links?.self === 'string' &&
            (!fieldName ||
              key === fieldName ||
              key.startsWith(`${fieldName}.`)),
        )
        .map(([, link]) => resolve(link.links.self, base));

    // Follows the links of `ids`, and of the cards they link to when `deep`,
    // as an install does.
    let open = async (ids: string[], from: string, deep = false) => {
      let cards = new Map<string, { card: CardDef; data?: any }>();
      let queue = ids.map((id) => ({ id, from }));
      let seen = new Set<string>();
      for (let next = queue.shift(); next; next = queue.shift()) {
        let { id, from } = next;
        let key = keyOf(id);
        if (seen.has(key)) {
          continue;
        }
        seen.add(key);
        try {
          let card = await getCard(id);
          // A link to a file, such as an image, names its extension.
          let isFile = /\.(?!json$)\w+$/.test(new URL(id).pathname);
          let data = isFile ? undefined : await readData(id);
          cards.set(id, { card, data });
          if (deep) {
            queue.push(
              ...linksOf(data, id).map((link) => ({ id: link, from: id })),
            );
          }
        } catch (e) {
          problems.add(
            `${nameOf(from)} links to ${nameOf(id)}, which does not open: ${messageOf(e)}`,
          );
        }
      }
      return cards;
    };

    let data = await readData(listingId);
    let kind: string = data.meta?.adoptsFrom?.name ?? '';
    let isSkill = kind === 'SkillListing';
    let linked = (fieldName: string) => linksOf(data, listingId, fieldName);

    let specs = await open(linked('specs'), listingId);
    let examples = await open(
      [...linked('examples'), ...linked('supportingCards')],
      listingId,
      true,
    );
    let skills = await open(linked('skills'), listingId);
    await open(
      ['categories', 'tags', 'license', 'publisher'].flatMap(linked),
      listingId,
    );

    // 1. What the catalog shows.
    for (let name of ['name', 'summary']) {
      if (!data.attributes?.[name]?.trim()) {
        problems.add(`The listing has no ${name}`);
      }
    }
    if (isSkill) {
      if (!linked('skills').length) {
        problems.add('The listing links no skill');
      }
      if (linked('examples').length) {
        warnings.add(
          'A skill listing should link no examples: Remix opens the wrong file when a skill is its own example',
        );
      }
    } else {
      if (!linked('specs').length) {
        problems.add(
          'The listing links no specs. Run Update Specs in its menu',
        );
      }
      if (!linked('examples').length) {
        problems.add('The listing links no examples');
      } else if (linked('examples').length === 1 && kind !== 'ThemeListing') {
        warnings.add('The listing has only one example');
      }
    }
    for (let name of ['categories', 'tags']) {
      if (!linked(name).length) {
        warnings.add(`The listing has no ${name}, so filters will not find it`);
      }
    }
    let images = linked('images');
    let thumbnails = linked('cardInfo.cardThumbnail');
    if (!images.length && kind !== 'ThemeListing') {
      warnings.add('The listing has no images');
    }
    if (
      !thumbnails.length &&
      !data.attributes?.cardInfo?.cardThumbnailURL?.trim()
    ) {
      warnings.add('The listing has no thumbnail');
    }
    for (let image of new Set([...images, ...thumbnails])) {
      try {
        await new ReadBinaryFileCommand(ctx).execute({
          fileIdentifier: image,
        } as any);
      } catch (e) {
        problems.add(
          `The image ${nameOf(image)} does not open: ${messageOf(e)}`,
        );
      }
    }

    // 2. What an install copies. A base spec or card is never copied.
    let cardsOf = (opened: typeof specs) =>
      [...opened.values()].map(({ card }) => card);
    let modules: string[] = [];
    let instances: string[] = [];
    try {
      let plan = new PlanBuilder(realm, listing as any, network)
        .addIf(specs.size > 0, (resolver) =>
          planModuleInstall(cardsOf(specs) as any, resolver, network),
        )
        .addIf(examples.size > 0, (resolver) =>
          planInstanceInstall(cardsOf(examples), resolver, network),
        )
        .addIf(skills.size > 0, (resolver) =>
          planInstanceInstall(cardsOf(skills), resolver, network),
        )
        .build();
      modules = plan.modulesToInstall.map(({ sourceModule }) => sourceModule);
      instances = plan.instancesCopy.map(({ sourceCard }) =>
        resolve(sourceCard.id),
      );
    } catch (e) {
      problems.add(
        `An install stops before it copies anything: ${messageOf(e)}`,
      );
    }
    let copied = new Set(modules.map(keyOf));

    // `from` needs the module at `address`: does it arrive with the install?
    let checkArrives = (address: string, from: string, verb: string) => {
      let user = nameOf(from);
      if (
        !address.startsWith('.') &&
        !address.startsWith('/') &&
        !/^https?:/.test(address) &&
        !address.startsWith(CATALOG)
      ) {
        if (!address.startsWith('@cardstack/')) {
          packages.add(
            address
              .split('/')
              .slice(0, address.startsWith('@') ? 2 : 1)
              .join('/'),
          );
        }
        return;
      }
      if (
        /^https?:\/\/(boxel-icons\.boxel\.ai|cardstack\.com)\//.test(address)
      ) {
        return;
      }
      let target = resolve(address, from);
      let isRelative = address.startsWith('.') || address.startsWith('/');
      let spelled = network.unresolveURL(target);
      if (!isRelative && CATALOG_APP.test(spelled)) {
        return;
      } else if (!isRelative && spelled.startsWith(CATALOG)) {
        problems.add(
          `${user} ${verb} ${spelled} at its catalog address, so an installed copy keeps running the catalog's version. Put a copy of it in this listing and use a relative path`,
        );
      } else if (copied.has(keyOf(target))) {
        return;
      } else if (spelled.startsWith('@cardstack/')) {
        return;
      } else if (target.startsWith(realm)) {
        problems.add(
          `${user} ${verb} ${nameOf(target)}, which does not install. Link a spec for it`,
        );
      } else {
        problems.add(
          `${user} ${verb} ${target}, which is in another workspace and does not install`,
        );
      }
    };

    let sources = new Map<string, string>();
    for (let module of modules) {
      try {
        let source = await readText(module);
        sources.set(keyOf(module), source);
        for (let address of importsOf(source)) {
          checkArrives(address, module, 'imports');
        }
      } catch (e) {
        problems.add(`${nameOf(module)} cannot be read: ${messageOf(e)}`);
      }
    }
    for (let [id, { data }] of skills) {
      for (let tool of data?.attributes?.commands ?? []) {
        if (tool?.codeRef?.module) {
          checkArrives(tool.codeRef.module, id, 'uses the tool');
        }
      }
    }

    // 3. Each spec names something real and says what it is.
    let types = new Set<string>();
    for (let [id, { data }] of specs) {
      let { ref, specType, cardDescription, readMe } = data?.attributes ?? {};
      types.add(specType);
      if (!ref?.module || !ref?.name) {
        problems.add(`${nameOf(id)} does not say which code it is for`);
        continue;
      }
      let module = resolve(ref.module, id);
      if (!copied.has(keyOf(module))) {
        continue;
      }
      let source = sources.get(keyOf(module));
      if (source !== undefined && !exportsName(source, ref.name)) {
        problems.add(
          `${nameOf(id)} is for ${ref.name}, which ${nameOf(module)} does not export`,
        );
      }
      if (!cardDescription?.trim()) {
        warnings.add(`${nameOf(id)} has no description`);
      }
      if (!readMe?.trim()) {
        warnings.add(`${nameOf(id)} has no readme`);
      }
    }
    let wanted = KIND_SPECS[kind];
    if (wanted && specs.size && !wanted.some((type) => types.has(type))) {
      problems.add(`A ${kind} needs a spec of type ${wanted.join(' or ')}`);
    }

    return new CheckListingResult({
      problems: [...problems],
      warnings: [...warnings],
      installs: [...new Set([...modules, ...instances])].map(nameOf).sort(),
      packages: [...packages].sort(),
    });
  }
}
