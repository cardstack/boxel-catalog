// What happens when an image arrives, is moved, or gets new notes. Shared by
// the board and the image's own page so both teach Reverie the same way.
import { BoardGroup } from '../fields/board-group';
import {
  BOARD_IMAGE_PAGE,
  groupNameOf,
  groupOf,
  learnFromMove,
  learnFromNote,
  newGroupKey,
  placeImage,
  readMainColours,
  saveCard,
  withRule,
  type PlaceInput,
} from './reverie';

function imageFacts(image: any): PlaceInput['image'] {
  return {
    title: image.title ?? '',
    notes: image.notes ?? '',
    tags: [...(image.tags ?? [])],
    place: image.place ?? '',
    people: [...(image.people ?? [])],
    takenOn: image.takenOn ? String(image.takenOn).slice(0, 10) : '',
    colours: [...(image.mainColours ?? [])],
  };
}

function placeInput(image: any, board: any): PlaceInput {
  return {
    sortingSkill: board?.sortingSkill?.instructions ?? '',
    preferences: board?.preferencesSkill?.instructions ?? '',
    boardPurpose: board?.purpose ?? '',
    groups: (board?.groups ?? []).map((g: any) => ({
      name: g.name,
      description: g.description,
    })),
    image: imageFacts(image),
  };
}

/** Finds a group by name, adding it (as the AI's) when it is new. */
async function ensureGroup(
  toolContext: unknown,
  board: any,
  name: string,
  colour: string | undefined,
  madeBy: 'ai' | 'me',
) {
  let groups: any[] = board.groups ?? [];
  let found = groups.find(
    (g) => (g.name ?? '').toLowerCase() === name.toLowerCase(),
  );
  if (found) return found.name as string;
  board.groups = [
    ...groups,
    new BoardGroup({
      name,
      key: newGroupKey(),
      colour: colour ?? null,
      madeBy,
      order: groups.length,
    }),
  ];
  await saveCard(toolContext, board);
  return name;
}

// Who places each image. Every placement claims the image when it starts,
// and only the claim it holds when its answer comes back may place it. The
// user's own move outranks new notes, and notes outrank an automatic sort:
// a newer claim takes over unless the one it would replace still holds a
// higher rank and hasn't finished. So a move always stands (it gives way
// only to a later move), notes saved while a move is saving suggest no
// group, and a sort still asking about older notes stands down.
type Owner = 'me' | 'note' | 'sort';
const RANK: Record<Owner, number> = { sort: 1, note: 2, me: 3 };
interface Claim {
  by: Owner;
  done: boolean;
}
const claims = new WeakMap<object, Claim>();

function claim(image: any, by: Owner): Claim {
  let mine: Claim = { by, done: false };
  let held = claims.get(image);
  // a claim that never takes over: it holds nothing, so it places nothing
  if (held && !held.done && RANK[held.by] > RANK[by]) return mine;
  claims.set(image, mine);
  return mine;
}
const holds = (image: any, mine: Claim) => claims.get(image) === mine;

// A group made in the edit form has no key until something is placed in it.
// One save gives it its key: placements into that group meanwhile wait for
// the same save, and if it fails the group goes back to having no key, so a
// retry saves it again instead of trusting a key the saved board lacks.
const keySaves = new WeakMap<object, Promise<void>>();
function keyFor(toolContext: unknown, board: any, group: any): Promise<void> {
  let saving = keySaves.get(group);
  if (saving) return saving;
  if (group.key) return Promise.resolve();
  let before = group.key;
  group.key = newGroupKey();
  saving = Promise.resolve(saveCard(toolContext, board)).then(
    () => {
      keySaves.delete(group);
    },
    (e) => {
      keySaves.delete(group);
      group.key = before;
      throw e;
    },
  );
  keySaves.set(group, saving);
  return saving;
}

/**
 * Puts an image in the named group, recording the group's key as well as
 * its name so a later rename keeps the image there. A group without a key
 * gets one first, and the board is saved before the image, so the saved
 * image never names a key the saved board doesn't have. Returns false when
 * the placement no longer holds the image.
 */
async function setGroup(
  toolContext: unknown,
  board: any,
  image: any,
  name: string,
  mine: Claim,
): Promise<boolean> {
  if (!holds(image, mine)) return false;
  let group = name
    ? (board?.groups ?? []).find((g: any) => g?.name === name)
    : undefined;
  if (group && (!group.key || keySaves.has(group))) {
    await keyFor(toolContext, board, group);
    if (!holds(image, mine)) return false;
  }
  image.group = name || null;
  image.groupKey = group?.key ?? null;
  return true;
}

/** A group the AI made that no image is in any more goes away. */
async function dropIfEmpty(
  toolContext: unknown,
  board: any,
  name: string,
  moved: any,
) {
  if (!board || !name) return;
  let group = (board.groups ?? []).find((g: any) => g.name === name);
  if (!group || group.madeBy !== 'ai') return;
  // the image was put back in this group meanwhile (a late sort's cleanup)
  if (groupOf(moved, board.groups) === group) return;
  let images = board.images ?? [];
  // a full page means the board may hold images this load didn't read, so
  // an AI group that looks empty here might not be: keep it
  if (images.length >= BOARD_IMAGE_PAGE) return;
  let groups = board.groups ?? [];
  let left = images.some(
    (i: any) => i && i.id !== moved.id && groupNameOf(i, groups) === name,
  );
  if (left) return;
  board.groups = (board.groups ?? []).filter((g: any) => g.name !== name);
  await saveCard(toolContext, board);
}

// One sort per image at a time: the board and the image's own page can both
// start one for a new image, and the second shares the first's answer.
const sorting = new Map<unknown, Promise<boolean>>();

/**
 * Reads an image's colours if needed, asks the AI where it goes, and places
 * it. If the image is moved or gets new notes while the AI is answering, the
 * answer is dropped. Returns whether the AI's answer was used.
 */
export function sortImage(
  toolContext: unknown,
  image: any,
  board: any,
  place: typeof placeImage = placeImage,
): Promise<boolean> {
  let id = image?.id ?? image;
  let under = sorting.get(id);
  if (under) return under;
  let run: Promise<boolean> = sortOnce(toolContext, image, board, place);
  let shared = run.finally(() => {
    if (sorting.get(id) === shared) sorting.delete(id);
  });
  sorting.set(id, shared);
  return shared;
}

async function sortOnce(
  toolContext: unknown,
  image: any,
  board: any,
  place: typeof placeImage,
): Promise<boolean> {
  let mine = claim(image, 'sort');
  try {
    if (!holds(image, mine)) return false;
    if (!(image.mainColours ?? []).length && image.imageUrl) {
      let colours = await readMainColours(image.imageUrl);
      if (!holds(image, mine)) return false;
      if (colours.length) image.mainColours = colours;
    }
    let placed = await place(toolContext, placeInput(image, board));
    if (!holds(image, mine)) return false;
    let name = await ensureGroup(
      toolContext,
      board,
      placed.group,
      image.mainColours?.[0],
      'ai',
    );
    if (!holds(image, mine)) {
      // the group made for this answer may now hold nothing
      await dropIfEmpty(toolContext, board, name, image);
      return false;
    }
    if (!(await setGroup(toolContext, board, image, name, mine))) return false;
    image.aiGroup = name;
    image.placedBy = 'ai';
    image.reason = placed.reason;
    if (!image.title) image.title = placed.title || 'Untitled image';
    image.position = (board.images ?? []).filter(
      (i: any) => groupNameOf(i, board.groups) === name,
    ).length;
    image.lastMovedAt = new Date();
    await saveCard(toolContext, image);
    return true;
  } finally {
    mine.done = true;
  }
}

/**
 * The user moved an image. When it goes somewhere the AI did not put it,
 * Reverie writes one plain rule into the board's preferences skill.
 */
export async function moveImage(
  toolContext: unknown,
  image: any,
  board: any,
  to: string,
): Promise<string | undefined> {
  // the group it is in now: a saved name whose group is gone counts as none,
  // so moving into a new group with that same name still records its key
  let from = groupNameOf(image, board?.groups);
  if (!to || from === to) return undefined;
  let mine = claim(image, 'me');
  try {
    if (!(await setGroup(toolContext, board, image, to, mine)))
      return undefined;
    image.placedBy = 'me';
  } finally {
    // from here on the image is recorded as placed by the user
    mine.done = true;
  }
  image.lastMovedAt = new Date();
  await saveCard(toolContext, image);
  await dropIfEmpty(toolContext, board, from, image);
  if (to === image.aiGroup || image.lessonFor === to) return undefined;

  let skill = board?.preferencesSkill;
  if (!skill) return undefined;
  let groupNotes = (board.images ?? [])
    .filter(
      (i: any) => i && i.id !== image.id && groupNameOf(i, board.groups) === to,
    )
    .map((i: any) => `- ${i.title}${i.notes ? `: ${i.notes}` : ''}`)
    .join('\n');
  let lesson = await learnFromMove(toolContext, {
    preferences: skill.instructions ?? '',
    image: imageFacts(image),
    from: image.aiGroup ?? from,
    to,
    groupNotes,
  });
  if (!lesson.rule) return undefined;
  skill.instructions = withRule(
    skill.instructions ?? '',
    lesson.rule,
    `taught by moving “${image.title}” from ${image.aiGroup || from || 'Just added'} to ${to}`,
    lesson.replaces,
  );
  await saveCard(toolContext, skill);
  image.lessonFor = to;
  await saveCard(toolContext, image);
  return lesson.rule;
}

/**
 * New notes: Reverie re-reads the image, may move it, and may learn a rule.
 * The notes claim the image's placement as soon as they are accepted, so a
 * sort still asking about the old notes stands down. A move by the user
 * always stands: notes saved while a move is still saving keep the note and
 * any rule but suggest no group, and a move made while the AI is answering
 * drops its suggestion.
 */
export async function saveNotes(
  toolContext: unknown,
  image: any,
  board: any,
  notes: string,
  learn: typeof learnFromNote = learnFromNote,
): Promise<{ moved: boolean; rule: string }> {
  // claim before the first await, so an earlier sort sees it at once
  let mine = claim(image, 'note');
  try {
    image.notes = notes;
    await saveCard(toolContext, image);
    if (!board) return { moved: false, rule: '' };
    let out = await learn(toolContext, placeInput(image, board));
    let moved = false;
    let current = groupNameOf(image, board.groups);
    if (
      out.group &&
      out.group !== current &&
      image.placedBy !== 'me' &&
      holds(image, mine)
    ) {
      let existed = (board.groups ?? []).some(
        (g: any) => (g?.name ?? '').toLowerCase() === out.group.toLowerCase(),
      );
      let name = await ensureGroup(
        toolContext,
        board,
        out.group,
        image.mainColours?.[0],
        'ai',
      );
      if (!holds(image, mine)) {
        // the image was moved meanwhile: a group made for this answer may
        // now hold nothing
        if (!existed) await dropIfEmpty(toolContext, board, name, image);
      } else if (await setGroup(toolContext, board, image, name, mine)) {
        image.aiGroup = name;
        image.placedBy = 'ai';
        image.reason = out.reason;
        image.lastMovedAt = new Date();
        moved = true;
      }
    }
    let skill = board.preferencesSkill;
    if (out.rule && skill) {
      skill.instructions = withRule(
        skill.instructions ?? '',
        out.rule,
        `taught by the notes on “${image.title}”`,
      );
      await saveCard(toolContext, skill);
    }
    await saveCard(toolContext, image);
    return { moved, rule: out.rule };
  } finally {
    mine.done = true;
  }
}

/**
 * The notes box after a save: cleared if it still holds what was saved, and
 * kept if the user typed more while Reverie was reading, so that can be
 * saved next.
 */
export function draftAfterSave(
  draft: string | undefined,
  submitted: string,
): string | undefined {
  return draft === submitted ? undefined : draft;
}
