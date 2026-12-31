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

// Every placement (and every new note) bumps an image's count, so a sort
// that was already asking the AI when the user moved the image or rewrote
// its notes can tell its answer is out of date.
const placements = new WeakMap<object, number>();
const placementOf = (image: any) => placements.get(image) ?? 0;

/**
 * Puts an image in the named group, recording the group's key as well as
 * its name so a later rename keeps the image there. A group made in the
 * edit form has no key yet: it gets one here, and then the board is saved
 * before the image, so the saved image never names a key the saved board
 * doesn't have. Returns false when the image was placed again while that
 * save was under way: the later placement stands and the caller stops.
 */
async function setGroup(
  toolContext: unknown,
  board: any,
  image: any,
  name: string,
): Promise<boolean> {
  let mine = placementOf(image) + 1;
  placements.set(image, mine);
  let group = name
    ? (board?.groups ?? []).find((g: any) => g?.name === name)
    : undefined;
  if (group && !group.key) {
    group.key = newGroupKey();
    await saveCard(toolContext, board);
    if (placementOf(image) !== mine) return false;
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

/**
 * Reads an image's colours if needed, asks the AI where it goes, and places
 * it. If the image is moved while the AI is answering, the answer is
 * dropped: the user's choice stands. Returns whether the AI's answer was
 * used.
 */
export async function sortImage(
  toolContext: unknown,
  image: any,
  board: any,
  place: typeof placeImage = placeImage,
): Promise<boolean> {
  let started = placementOf(image);
  let stale = () => placementOf(image) !== started;
  if (!(image.mainColours ?? []).length && image.imageUrl) {
    let colours = await readMainColours(image.imageUrl);
    if (stale()) return false;
    if (colours.length) image.mainColours = colours;
  }
  let placed = await place(toolContext, placeInput(image, board));
  if (stale()) return false;
  let name = await ensureGroup(
    toolContext,
    board,
    placed.group,
    image.mainColours?.[0],
    'ai',
  );
  if (stale()) {
    // the group made for this answer may now hold nothing
    await dropIfEmpty(toolContext, board, name, image);
    return false;
  }
  if (!(await setGroup(toolContext, board, image, name))) return false;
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
  if (!(await setGroup(toolContext, board, image, to))) return undefined;
  image.placedBy = 'me';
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
 * The notes take over the image's placement as soon as they are accepted,
 * so an automatic sort still asking about the old notes is dropped and
 * can't make the newer answer look out of date. If the user moves the image
 * while the AI is answering or while a new group is being saved, the move
 * stands and the AI's group is not used.
 */
export async function saveNotes(
  toolContext: unknown,
  image: any,
  board: any,
  notes: string,
  learn: typeof learnFromNote = learnFromNote,
): Promise<{ moved: boolean; rule: string }> {
  // claim the placement before the first await: an earlier sort sees it
  // and stands down, and a later move still makes this answer stale
  let started = placementOf(image) + 1;
  placements.set(image, started);
  let stale = () => placementOf(image) !== started;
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
    !stale()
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
    if (stale()) {
      // the image was moved meanwhile: a group made for this answer may
      // now hold nothing
      if (!existed) await dropIfEmpty(toolContext, board, name, image);
    } else if (await setGroup(toolContext, board, image, name)) {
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
}
