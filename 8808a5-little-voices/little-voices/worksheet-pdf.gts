// Builds a printable question worksheet as a PDF and downloads it. Uses
// jsPDF from cdnjs, loaded on first use so cards that never print pay nothing.

const JSPDF_URL =
  'https://cdnjs.cloudflare.com/ajax/libs/jspdf/2.5.1/jspdf.umd.min.js';
// The published hash of that exact file: the browser refuses anything else.
const JSPDF_INTEGRITY =
  'sha512-qZvrmS2ekKPF2mSznTQsxqPgnpkI4DNTlrdUmTzrDgektczlKNRRhy5X5AAOnx5S09ydFYWWNSfcEqDTTHgtNA==';

export interface WorksheetChoice {
  label: string;
  image?: string;
}

export interface WorksheetQuestion {
  question: string;
  frame?: string;
  choices: WorksheetChoice[];
  textChoices: string[];
  open: boolean;
  answer?: string;
}

export interface WorksheetWord {
  text: string;
  // Drawn above the word (AAC and Regular key words).
  image?: string;
  // Starts a new row, like a line break on the song page.
  breakBefore?: boolean;
}

export interface WorksheetLine {
  text: string;
  words?: WorksheetWord[];
}

export interface PuzzleWord {
  // Capital letters only: "TURKEY".
  word: string;
  image?: string;
  // The song line with this word blanked out, for crossword clues.
  clue?: string;
}

export interface WorksheetPuzzles {
  words: PuzzleWord[];
  // easy: small find-the-words grid with pictures. medium: adds diagonals
  // and a crossword with picture clues. hard: backwards words too, and
  // crossword clues without pictures.
  difficulty: 'easy' | 'medium' | 'hard';
  crossword: boolean;
}

export interface Worksheet {
  title: string;
  subtitle?: string;
  levelLabel: string;
  lines: WorksheetLine[];
  questions: WorksheetQuestion[];
  // Put the answer key on its own last page so it can be left off.
  answerKeyOwnPage?: boolean;
  // Add a page of picture squares to cut out and glue into the answers.
  cutStrip?: boolean;
  // Add a find-the-words page and (optionally) a crossword page.
  puzzles?: WorksheetPuzzles;
  credit?: string;
}

let loading: Promise<any> | undefined;

function loadJsPdf(): Promise<any> {
  const existing = (window as any).jspdf?.jsPDF;
  if (existing) return Promise.resolve(existing);
  loading ??= new Promise((resolve, reject) => {
    const fail = () => {
      loading = undefined;
      reject(
        new Error(
          'Could not load the PDF maker. Check the internet connection.',
        ),
      );
    };
    const script = document.createElement('script');
    script.src = JSPDF_URL;
    script.integrity = JSPDF_INTEGRITY;
    script.crossOrigin = 'anonymous';
    script.async = true;
    script.onload = () => {
      const JsPdf = (window as any).jspdf?.jsPDF;
      if (JsPdf) resolve(JsPdf);
      else fail();
    };
    script.onerror = fail;
    document.head.appendChild(script);
  });
  return loading;
}

// Fetches a picture and redraws it onto a white square, returned as JPEG.
// Re-encoding sidesteps PNG variants (palette + transparency) that jsPDF
// otherwise embeds as blank boxes, and keeps the file small.
async function imageData(url: string): Promise<string | undefined> {
  try {
    const response = await fetch(url, {
      credentials: 'omit',
      signal: AbortSignal.timeout(8000),
    });
    if (!response.ok) return undefined;
    const bitmap = await createImageBitmap(await response.blob());
    const size = 320;
    const canvas = document.createElement('canvas');
    canvas.width = size;
    canvas.height = size;
    const ctx = canvas.getContext('2d');
    if (!ctx) return undefined;
    ctx.fillStyle = '#ffffff';
    ctx.fillRect(0, 0, size, size);
    const scale = Math.min(size / bitmap.width, size / bitmap.height);
    const w = bitmap.width * scale;
    const h = bitmap.height * scale;
    ctx.drawImage(bitmap, (size - w) / 2, (size - h) / 2, w, h);
    bitmap.close?.();
    return canvas.toDataURL('image/jpeg', 0.9);
  } catch {
    return undefined;
  }
}

// Same puzzle every time for the same song and level, so a reprint matches
// the copy already handed out.
function seededRandom(text: string) {
  let h = 1779033703 ^ text.length;
  for (let i = 0; i < text.length; i++) {
    h = Math.imul(h ^ text.charCodeAt(i), 3432918353);
    h = (h << 13) | (h >>> 19);
  }
  return () => {
    h = Math.imul(h ^ (h >>> 16), 2246822507);
    h = Math.imul(h ^ (h >>> 13), 3266489909);
    h ^= h >>> 16;
    return (h >>> 0) / 4294967296;
  };
}

type Dir = [dr: number, dc: number];

const WORD_SEARCH: Record<
  WorksheetPuzzles['difficulty'],
  { size: number; max: number; dirs: Dir[] }
> = {
  easy: {
    size: 9,
    max: 6,
    dirs: [
      [0, 1],
      [1, 0],
    ],
  },
  medium: {
    size: 10,
    max: 8,
    dirs: [
      [0, 1],
      [1, 0],
      [1, 1],
    ],
  },
  hard: {
    size: 12,
    max: 10,
    dirs: [
      [0, 1],
      [1, 0],
      [1, 1],
      [-1, 1],
      [0, -1],
      [-1, 0],
    ],
  },
};

interface Placed {
  word: PuzzleWord;
  r: number;
  c: number;
  dr: number;
  dc: number;
}

export function makeWordSearch(
  words: PuzzleWord[],
  difficulty: WorksheetPuzzles['difficulty'],
  rand: () => number,
) {
  const { size, max, dirs } = WORD_SEARCH[difficulty];
  const grid: string[][] = Array.from({ length: size }, () =>
    Array<string>(size).fill(''),
  );
  const placed: Placed[] = [];
  const pool = words.filter((w) => w.word.length <= size).slice(0, max);
  for (const word of [...pool].sort((a, b) => b.word.length - a.word.length)) {
    const letters = word.word;
    for (let tries = 0; tries < 400; tries++) {
      const [dr, dc] = dirs[Math.floor(rand() * dirs.length)];
      const r = Math.floor(rand() * size);
      const c = Math.floor(rand() * size);
      const endR = r + dr * (letters.length - 1);
      const endC = c + dc * (letters.length - 1);
      if (endR < 0 || endR >= size || endC < 0 || endC >= size) continue;
      let fits = true;
      for (let i = 0; i < letters.length; i++) {
        const cell = grid[r + dr * i][c + dc * i];
        if (cell && cell !== letters[i]) {
          fits = false;
          break;
        }
      }
      if (!fits) continue;
      for (let i = 0; i < letters.length; i++) {
        grid[r + dr * i][c + dc * i] = letters[i];
      }
      placed.push({ word, r, c, dr, dc });
      break;
    }
  }
  const filler = 'ABCDEFGHIKLMNOPRSTUWY';
  for (const row of grid) {
    for (let c = 0; c < size; c++) {
      row[c] ||= filler[Math.floor(rand() * filler.length)];
    }
  }
  // Word list in song order, not placement order.
  const found = pool.filter((w) => placed.some((p) => p.word === w));
  return { grid, placed, found };
}

export interface CrosswordEntry {
  word: PuzzleWord;
  r: number;
  c: number;
  across: boolean;
  n: number;
}

// Greedy crossword: longest word across, then each word joins where it
// crosses the most letters without touching its neighbours side by side.
export function makeCrossword(
  words: PuzzleWord[],
  rand: () => number,
  max = 10,
) {
  type Cell = { ch: string; across?: boolean; down?: boolean };
  const cells = new Map<string, Cell>();
  const key = (r: number, c: number) => `${r},${c}`;
  const placed: Omit<CrosswordEntry, 'n'>[] = [];
  const put = (word: PuzzleWord, r: number, c: number, across: boolean) => {
    for (let i = 0; i < word.word.length; i++) {
      const k = key(across ? r : r + i, across ? c + i : c);
      const cell = cells.get(k) ?? { ch: word.word[i] };
      cell[across ? 'across' : 'down'] = true;
      cells.set(k, cell);
    }
    placed.push({ word, r, c, across });
  };
  const crossings = (
    letters: string,
    r: number,
    c: number,
    across: boolean,
  ) => {
    const dr = across ? 0 : 1;
    const dc = across ? 1 : 0;
    if (cells.has(key(r - dr, c - dc))) return -1;
    if (cells.has(key(r + dr * letters.length, c + dc * letters.length)))
      return -1;
    let count = 0;
    for (let i = 0; i < letters.length; i++) {
      const rr = r + dr * i;
      const cc = c + dc * i;
      const cell = cells.get(key(rr, cc));
      if (cell) {
        if (cell.ch !== letters[i] || cell[across ? 'across' : 'down'])
          return -1;
        count++;
      } else if (
        cells.has(key(rr + dc, cc + dr)) ||
        cells.has(key(rr - dc, cc - dr))
      ) {
        return -1;
      }
    }
    return count;
  };

  const pool = [...words].sort((a, b) => b.word.length - a.word.length);
  if (!pool.length)
    return { entries: [] as CrosswordEntry[], rows: 0, cols: 0 };
  put(pool[0], 0, 0, true);
  let rest = pool.slice(1);
  let progress = true;
  while (rest.length && progress && placed.length < max) {
    progress = false;
    for (const word of [...rest]) {
      if (placed.length >= max) break;
      let best:
        | { r: number; c: number; across: boolean; n: number }
        | undefined;
      for (const [k, cell] of cells) {
        const [r0, c0] = k.split(',').map(Number);
        for (let i = 0; i < word.word.length; i++) {
          if (word.word[i] !== cell.ch) continue;
          for (const across of [true, false]) {
            const r = across ? r0 : r0 - i;
            const c = across ? c0 - i : c0;
            const n = crossings(word.word, r, c, across);
            if (
              n > 0 &&
              (!best || n > best.n || (n === best.n && rand() < 0.35))
            ) {
              best = { r, c, across, n };
            }
          }
        }
      }
      if (best) {
        put(word, best.r, best.c, best.across);
        rest = rest.filter((w) => w !== word);
        progress = true;
      }
    }
  }

  const minR = Math.min(...placed.map((p) => p.r));
  const minC = Math.min(...placed.map((p) => p.c));
  const shifted = placed.map((p) => ({ ...p, r: p.r - minR, c: p.c - minC }));
  const rows = Math.max(
    ...shifted.map((p) => p.r + (p.across ? 1 : p.word.word.length)),
  );
  const cols = Math.max(
    ...shifted.map((p) => p.c + (p.across ? p.word.word.length : 1)),
  );
  // Number the starting squares left to right, top to bottom.
  const starts = [...new Set(shifted.map((p) => p.r * cols + p.c))].sort(
    (a, b) => a - b,
  );
  const entries: CrosswordEntry[] = shifted
    .map((p) => ({ ...p, n: starts.indexOf(p.r * cols + p.c) + 1 }))
    .sort((a, b) => a.n - b.n);
  return { entries, rows, cols };
}

function fileName(title: string, level: string) {
  const slug = `${title} ${level} questions`
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-|-$/g, '');
  return `${slug || 'questions'}.pdf`;
}

export interface WorksheetResult {
  // Pictures that could not be loaded, so their boxes print empty.
  missingPictures: number;
}

export async function downloadWorksheet(
  sheet: Worksheet,
): Promise<WorksheetResult> {
  const JsPdf = await loadJsPdf();

  // Fetch every picture once, up front.
  const urls = [
    ...new Set(
      [
        ...sheet.questions.flatMap((q) => q.choices.map((c) => c.image)),
        ...sheet.lines.flatMap((l) => (l.words ?? []).map((w) => w.image)),
        ...(sheet.puzzles?.difficulty !== 'hard'
          ? (sheet.puzzles?.words ?? []).map((w) => w.image)
          : []),
      ].filter((u): u is string => Boolean(u)),
    ),
  ];
  const images = new Map<string, string>();
  await Promise.all(
    urls.map(async (u) => {
      const data = await imageData(u);
      if (data) images.set(u, data);
    }),
  );

  const doc = new JsPdf({ unit: 'pt', format: 'letter' });
  const pageW = doc.internal.pageSize.getWidth();
  const pageH = doc.internal.pageSize.getHeight();
  const margin = 48;
  const width = pageW - margin * 2;
  let y = margin;

  const ink = () => doc.setTextColor(29, 29, 27);
  const muted = () => doc.setTextColor(110, 100, 85);
  // A section framed in a box sets these so the frame closes at the bottom
  // of one page and reopens at the top of the next.
  let beforePageBreak: (() => void) | undefined;
  let afterPageBreak: (() => void) | undefined;
  const ensure = (needed: number) => {
    if (y + needed > pageH - margin) {
      beforePageBreak?.();
      doc.addPage();
      y = margin;
      afterPageBreak?.();
    }
  };
  const text = (
    value: string,
    size: number,
    style: 'normal' | 'bold' = 'normal',
    indent = 0,
  ) => {
    doc.setFont('helvetica', style);
    doc.setFontSize(size);
    const rows: string[] = doc.splitTextToSize(value, width - indent);
    const lineH = size * 1.3;
    ensure(rows.length * lineH);
    for (const row of rows) {
      doc.text(row, margin + indent, y + size);
      y += lineH;
    }
  };

  // Header
  doc.setFillColor(253, 235, 211);
  doc.roundedRect(margin, y, width, 74, 10, 10, 'F');
  y += 14;
  muted();
  text(`${sheet.subtitle ?? ''}`.toUpperCase(), 10, 'bold', 16);
  ink();
  text(sheet.title, 26, 'bold', 16);
  y += 18;
  text(`Questions · ${sheet.levelLabel} level`, 14, 'bold');
  y += 6;
  doc.setFont('helvetica', 'normal');
  doc.setFontSize(13);
  doc.text('Name: ______________________________', margin, y + 13);
  doc.text('Date: ______________', margin + width - 150, y + 13);
  y += 32;

  // The song, for reference while answering
  if (sheet.lines.length) {
    let boxTop = y;
    const closeBox = () => {
      doc.setDrawColor(233, 217, 189);
      doc.setLineWidth(1);
      doc.roundedRect(margin, boxTop, width, y + 8 - boxTop, 8, 8, 'S');
    };
    beforePageBreak = closeBox;
    afterPageBreak = () => {
      boxTop = y;
      y += 12;
    };
    y += 12;
    muted();
    text('The song', 10, 'bold', 14);
    ink();
    // Lines with pictures are laid out word by word, each picture centred
    // above its word, wrapping like the song page does.
    const pic = 30;
    const wordGap = 8;
    for (const line of sheet.lines) {
      const words = line.words ?? [];
      const picFor = (w: WorksheetWord) =>
        w.image ? images.get(w.image) : undefined;
      if (!words.some(picFor)) {
        text(line.text, 12, 'normal', 14);
        continue;
      }
      doc.setFont('helvetica', 'normal');
      doc.setFontSize(13);
      const rowWidth = width - 28;
      type Cell = {
        word: WorksheetWord;
        data?: string;
        textW: number;
        cellW: number;
      };
      const rows: Cell[][] = [[]];
      let used = 0;
      for (const word of words) {
        const data = picFor(word);
        const textW = doc.getTextWidth(word.text);
        const cellW = Math.max(textW, data ? pic : 0);
        const row = rows[rows.length - 1];
        if (row.length && (word.breakBefore || used + cellW > rowWidth)) {
          rows.push([]);
          used = 0;
        }
        rows[rows.length - 1].push({ word, data, textW, cellW });
        used += cellW + wordGap;
      }
      for (const row of rows) {
        const withPic = row.some((c) => c.data);
        const h = (withPic ? pic + 3 : 0) + 17;
        ensure(h);
        let x = margin + 14;
        for (const c of row) {
          if (c.data) {
            doc.addImage(c.data, 'JPEG', x + (c.cellW - pic) / 2, y, pic, pic);
          }
          doc.text(c.word.text, x + (c.cellW - c.textW) / 2, y + h - 4);
          x += c.cellW + wordGap;
        }
        y += h + 2;
      }
      y += 4;
    }
    closeBox();
    beforePageBreak = undefined;
    afterPageBreak = undefined;
    y += 28;
  }

  // Questions
  sheet.questions.forEach((q, i) => {
    ensure(q.choices.length ? 150 : 90);
    text(`${i + 1}.  ${q.question}`, 16, 'bold');
    y += 4;
    if (q.frame) {
      text(q.frame.replaceAll('___', '______________'), 15, 'normal', 22);
      y += 4;
    }
    if (q.choices.length) {
      text('Circle your answer.', 14, 'bold', 22);
      const box = 86;
      const gap = 18;
      ensure(box + 30);
      q.choices.forEach((c, j) => {
        const x = margin + 22 + j * (box + gap);
        doc.setDrawColor(201, 191, 166);
        doc.setLineWidth(1.5);
        doc.roundedRect(x, y, box, box + 22, 8, 8, 'S');
        const data = c.image ? images.get(c.image) : undefined;
        if (data) {
          doc.addImage(data, 'JPEG', x + 8, y + 6, box - 16, box - 16);
        }
        doc.setFont('helvetica', 'bold');
        doc.setFontSize(13);
        doc.text(c.label, x + box / 2, y + box + 12, { align: 'center' });
      });
      y += box + 34;
    } else if (q.textChoices.length) {
      text('Circle your answer.', 14, 'bold', 22);
      for (const choice of q.textChoices) {
        ensure(26);
        doc.setDrawColor(150, 140, 120);
        doc.setLineWidth(1.2);
        doc.circle(margin + 30, y + 8, 6, 'S');
        doc.setFont('helvetica', 'normal');
        doc.setFontSize(14);
        const rows: string[] = doc.splitTextToSize(choice, width - 50);
        rows.forEach((row, k) => doc.text(row, margin + 44, y + 13 + k * 17));
        y += Math.max(26, rows.length * 17 + 8);
      }
      y += 10;
    } else if (q.open) {
      doc.setDrawColor(190, 180, 160);
      doc.setLineWidth(0.8);
      for (let k = 0; k < 4; k++) {
        ensure(30);
        y += 28;
        doc.line(margin + 22, y, margin + width, y);
      }
      y += 18;
    }
    y += 10;
  });

  // Word puzzles, each on its own page
  const puzzles = sheet.puzzles;
  const rand = seededRandom(`${sheet.title}|${sheet.levelLabel}`);
  const search =
    puzzles && puzzles.words.length
      ? makeWordSearch(puzzles.words, puzzles.difficulty, rand)
      : undefined;
  const crossword =
    puzzles?.crossword && puzzles.words.length >= 2
      ? makeCrossword(puzzles.words, rand)
      : undefined;
  const picturesInPuzzles = puzzles?.difficulty !== 'hard';

  const drawGrid = (
    grid: string[][],
    x0: number,
    top: number,
    cell: number,
    solved?: Set<string>,
  ) => {
    doc.setDrawColor(201, 191, 166);
    doc.setLineWidth(0.8);
    doc.rect(x0, top, grid.length * cell, grid.length * cell);
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(cell * 0.55);
    grid.forEach((row, r) =>
      row.forEach((ch, c) => {
        const on = !solved || solved.has(`${r},${c}`);
        if (solved && on) {
          doc.setFillColor(253, 224, 180);
          doc.rect(x0 + c * cell, top + r * cell, cell, cell, 'F');
        }
        if (on) ink();
        else doc.setTextColor(200, 192, 178);
        doc.text(ch, x0 + c * cell + cell / 2, top + r * cell + cell * 0.7, {
          align: 'center',
        });
      }),
    );
    ink();
  };

  if (search && search.found.length) {
    doc.addPage();
    y = margin;
    ink();
    text('Find the words!', 24, 'bold');
    y += 2;
    text(
      puzzles!.difficulty === 'hard'
        ? 'The words go across, down, on a slant, and some go backwards. Circle each one.'
        : puzzles!.difficulty === 'medium'
          ? 'The words go across, down or on a slant. Circle each one.'
          : 'The words go across or down. Circle each one, then color its picture.',
      13,
    );
    y += 10;
    const size = search.grid.length;
    const cell = Math.min(36, width / size, 380 / size);
    drawGrid(search.grid, margin + (width - size * cell) / 2, y, cell);
    y += size * cell + 22;
    text('Words to find', 12, 'bold');
    y += 4;
    // With pictures: picture on top, then a tick box and the word under it.
    const perRow = 4;
    const colW = width / perRow;
    const picSize = 46;
    const rowH = picturesInPuzzles ? picSize + 30 : 24;
    search.found.forEach((w, i) => {
      const col = i % perRow;
      if (col === 0 && i > 0) y += rowH;
      ensure(rowH);
      const x = margin + col * colW;
      const data =
        picturesInPuzzles && w.image ? images.get(w.image) : undefined;
      doc.setFont('helvetica', 'bold');
      doc.setFontSize(15);
      const wordW = doc.getTextWidth(w.word);
      const lineW = 20 + wordW;
      const textY = data ? y + picSize + 20 : y + rowH / 2 + 5;
      const startX = data ? x + Math.max(0, (colW - lineW) / 2) : x;
      if (data) {
        doc.addImage(
          data,
          'JPEG',
          x + (colW - picSize) / 2,
          y + 2,
          picSize,
          picSize,
        );
      }
      doc.setDrawColor(150, 140, 120);
      doc.setLineWidth(1.2);
      doc.rect(startX, textY - 11, 12, 12);
      doc.text(w.word, startX + 20, textY);
    });
    y += rowH;
  }

  if (crossword && crossword.entries.length >= 2) {
    doc.addPage();
    y = margin;
    ink();
    text('Song crossword', 24, 'bold');
    y += 2;
    text(
      'Fill in the missing word from the song. Write one letter in each box.',
      13,
    );
    y += 10;
    const { entries, rows, cols } = crossword;
    const cell = Math.min(30, width / cols, 330 / rows);
    const x0 = margin + (width - cols * cell) / 2;
    const top = y;
    const drawn = new Set<string>();
    doc.setDrawColor(90, 80, 65);
    doc.setLineWidth(1);
    for (const e of entries) {
      for (let i = 0; i < e.word.word.length; i++) {
        const r = e.across ? e.r : e.r + i;
        const c = e.across ? e.c + i : e.c;
        if (drawn.has(`${r},${c}`)) continue;
        drawn.add(`${r},${c}`);
        doc.rect(x0 + c * cell, top + r * cell, cell, cell);
      }
    }
    doc.setFont('helvetica', 'bold');
    doc.setFontSize(Math.max(6, cell * 0.3));
    const numbered = new Set<number>();
    for (const e of entries) {
      if (numbered.has(e.n)) continue;
      numbered.add(e.n);
      doc.text(
        String(e.n),
        x0 + e.c * cell + 2,
        top + e.r * cell + cell * 0.32,
      );
    }
    y = top + rows * cell + 22;
    for (const across of [true, false]) {
      const list = entries.filter((e) => e.across === across);
      if (!list.length) continue;
      ensure(40);
      text(across ? 'Across' : 'Down', 14, 'bold');
      y += 2;
      for (const e of list) {
        const data =
          picturesInPuzzles && e.word.image
            ? images.get(e.word.image)
            : undefined;
        const clue = `${e.n}.  ${e.word.clue ?? ''}  (${e.word.word.length} letters)`;
        doc.setFont('helvetica', 'normal');
        doc.setFontSize(13);
        const indent = data ? 40 : 10;
        const rowsText: string[] = doc.splitTextToSize(clue, width - indent);
        const h = Math.max(data ? 36 : 0, rowsText.length * 17 + 6);
        ensure(h);
        if (data) doc.addImage(data, 'JPEG', margin + 6, y, 30, 30);
        rowsText.forEach((row, k) =>
          doc.text(row, margin + indent, y + 14 + k * 17 + (data ? 4 : 0)),
        );
        y += h;
      }
      y += 8;
    }
  }

  // Answer key for grown-ups
  const keyed = sheet.questions
    .map((q, i) => ({ n: i + 1, answer: q.answer }))
    .filter((k) => k.answer);
  if (sheet.cutStrip) {
    const pics = sheet.questions.flatMap((q) => q.choices);
    if (pics.length) {
      doc.addPage();
      y = margin;
      ink();
      text('Cut out the pictures and glue them into your answers.', 16, 'bold');
      y += 10;
      const box = 110;
      const gap = 16;
      const perRow = Math.max(1, Math.floor((width + gap) / (box + gap)));
      pics.forEach((c, i) => {
        const col = i % perRow;
        if (col === 0 && i > 0) y += box + 26 + gap;
        ensure(box + 30);
        const x = margin + col * (box + gap);
        doc.setDrawColor(120, 110, 95);
        doc.setLineWidth(1);
        doc.setLineDashPattern([5, 4], 0);
        doc.rect(x, y, box, box + 22);
        doc.setLineDashPattern([], 0);
        const data = c.image ? images.get(c.image) : undefined;
        if (data) doc.addImage(data, 'JPEG', x + 10, y + 6, box - 20, box - 20);
        doc.setFont('helvetica', 'bold');
        doc.setFontSize(13);
        doc.text(c.label, x + box / 2, y + box + 12, { align: 'center' });
      });
      y += box + 40;
    }
  }

  const puzzleKey = Boolean(search?.found.length || crossword?.entries.length);
  if (keyed.length || puzzleKey) {
    if (sheet.answerKeyOwnPage || puzzleKey) {
      doc.addPage();
      y = margin;
    }
    ensure(60 + keyed.length * 18);
    y += 6;
    doc.setDrawColor(233, 217, 189);
    doc.line(margin, y, margin + width, y);
    y += 14;
    muted();
    text('Answer key (for grown-ups)', 11, 'bold');
    for (const k of keyed) text(`${k.n}. ${k.answer}`, 11);
    if (keyed.length) {
      text('Questions not listed have no single right answer.', 10);
    }
    if (crossword?.entries.length) {
      y += 8;
      text('Crossword', 11, 'bold');
      for (const e of crossword.entries) {
        text(`${e.n} ${e.across ? 'across' : 'down'}: ${e.word.word}`, 11);
      }
    }
    if (search?.found.length) {
      y += 8;
      text('Find the words', 11, 'bold');
      y += 4;
      const solved = new Set<string>();
      for (const p of search.placed) {
        for (let i = 0; i < p.word.word.length; i++) {
          solved.add(`${p.r + p.dr * i},${p.c + p.dc * i}`);
        }
      }
      const size = search.grid.length;
      const cell = 16;
      ensure(size * cell + 10);
      drawGrid(search.grid, margin, y, cell, solved);
      y += size * cell + 10;
    }
    ink();
  }

  if (sheet.credit) {
    const pages = doc.getNumberOfPages();
    for (let p = 1; p <= pages; p++) {
      doc.setPage(p);
      doc.setFont('helvetica', 'normal');
      doc.setFontSize(8);
      muted();
      doc.text(sheet.credit, margin, pageH - 24);
      doc.text(`${p} / ${pages}`, margin + width, pageH - 24, {
        align: 'right',
      });
    }
  }

  doc.save(fileName(sheet.title, sheet.levelLabel));
  return { missingPictures: urls.length - images.size };
}
