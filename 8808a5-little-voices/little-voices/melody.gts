// Sing-along player: plays a tune with a soft music-box sound and calls back
// on each word's beat so the words can light up karaoke-style. The browser
// voice cannot sing pitches, so the tune carries the song and people sing.

type Note = [midi: number, beats: number];

const G3 = 55;
const A3 = 57;
const B3 = 59;
const C4 = 60;
const D4 = 62;
const E4 = 64;
const F4 = 65;
const FS4 = 66;
const G4 = 67;
const A4 = 69;
const BB4 = 70;
const B4 = 71;
const C5 = 72;
const D5 = 74;
const E5 = 76;
const F5 = 77;

export interface Tune {
  label: string;
  // One phrase per line of lyrics, each lasting two bars of 4/4 including
  // any pickup notes and the claps in `claps`.
  phrases: Note[][];
  // Beats of clapping after each phrase ("…clap your hands" clap clap).
  claps?: number[];
  // Bass notes under each phrase, played in order as [midi, beats].
  bass: Note[][];
  bpm: number;
  // Each phrase is one bar sung twice ("Frère Jacques, Frère Jacques"): the
  // line's two halves, split at its middle comma, each fit the bar.
  echo?: boolean;
  // A spoken rhyme, not a song: each syllable is a wood-block tap on its
  // beat (pitches are ignored) over a drum beat, with no melody.
  chant?: boolean;
}

// "Skip to My Lou", traditional American folk tune (public domain), in C.
export const SKIP_TO_MY_LOU: Tune = {
  label: 'Skip to My Lou',
  phrases: [
    [
      [E4, 2],
      [C4, 2],
      [E4, 1],
      [E4, 0.5],
      [E4, 0.5],
      [G4, 2],
    ], // Lou, Lou, skip to my Lou
    [
      [D4, 2],
      [B3, 2],
      [D4, 1],
      [D4, 0.5],
      [D4, 0.5],
      [F4, 2],
    ], // Lou, Lou, skip to my Lou
    [
      [E4, 2],
      [C4, 2],
      [E4, 1],
      [E4, 0.5],
      [E4, 0.5],
      [G4, 2],
    ], // Lou, Lou, skip to my Lou
    [
      [D4, 1],
      [E4, 0.5],
      [F4, 0.5],
      [E4, 1],
      [D4, 1],
      [C4, 2],
      [C4, 2],
    ], // Skip to my Lou, my darling (2 3 4 3 2 1 1)
  ],
  // I, I / V, V / I, I / V, I
  bass: [
    [
      [48, 4],
      [48, 4],
    ],
    [
      [43, 4],
      [43, 4],
    ],
    [
      [48, 4],
      [48, 4],
    ],
    [
      [43, 4],
      [48, 4],
    ],
  ],
  bpm: 104,
};

// "If You're Happy and You Know It", traditional (public domain), in F.
// Each phrase starts on its "If you're" pickup; lines 1, 2 and 4 end with
// two claps where the song leaves room for the action.
export const IF_YOURE_HAPPY: Tune = {
  label: 'If You’re Happy and You Know It',
  phrases: [
    // If you're hap-py and you know it, clap your hands
    [
      [C4, 0.5],
      [C4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
      [E4, 0.5],
      [F4, 0.5],
      [G4, 1],
    ],
    [
      [C4, 0.5],
      [C4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [F4, 0.5],
      [G4, 0.5],
      [A4, 1],
    ],
    // If you're hap-py and you know it, then your face will sure-ly show it
    [
      [A4, 0.5],
      [A4, 0.5],
      [BB4, 0.5],
      [BB4, 0.5],
      [BB4, 0.5],
      [BB4, 0.5],
      [D5, 0.5],
      [D5, 0.5],
      [BB4, 0.5],
      [BB4, 0.5],
      [A4, 0.5],
      [A4, 0.5],
      [A4, 0.5],
      [G4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
    ],
    [
      [F4, 0.5],
      [A4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [F4, 0.5],
      [E4, 0.5],
      [E4, 0.5],
      [D4, 0.5],
      [E4, 0.5],
      [F4, 1],
    ],
  ],
  claps: [2, 2, 0, 2],
  // Pickup beat, then the bar's chord: F | C / C | F / F | Bb F / F | C F
  bass: [
    [
      [48, 1],
      [53, 4],
      [48, 3],
    ],
    [
      [48, 1],
      [48, 4],
      [53, 3],
    ],
    [
      [53, 1],
      [46, 4],
      [53, 3],
    ],
    [
      [53, 1],
      [48, 4],
      [53, 3],
    ],
  ],
  bpm: 100,
};

// "Frère Jacques", traditional French round (public domain), in C.
export const FRERE_JACQUES: Tune = {
  label: 'Frère Jacques',
  phrases: [
    [
      [C4, 1],
      [D4, 1],
      [E4, 1],
      [C4, 1],
    ], // Frè-re Jac-ques
    [
      [E4, 1],
      [F4, 1],
      [G4, 2],
    ], // Dor-mez vous?
    [
      [G4, 0.5],
      [A4, 0.5],
      [G4, 0.5],
      [F4, 0.5],
      [E4, 1],
      [C4, 1],
    ], // Son-nez les ma-ti-nes
    [
      [C4, 1],
      [G3, 1],
      [C4, 2],
    ], // Din, dan, don
  ],
  bass: [
    [
      [48, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [48, 4],
    ],
    [
      [48, 2],
      [43, 2],
      [48, 2],
      [43, 2],
    ],
    [
      [48, 4],
      [48, 4],
    ],
  ],
  bpm: 108,
  echo: true,
};

// "Twinkle, Twinkle, Little Star" (also "Baa, Baa, Black Sheep" and the
// ABC song), traditional French melody (public domain), in C.
export const TWINKLE: Tune = {
  label: 'Twinkle, Twinkle, Little Star',
  phrases: [
    [
      [C4, 1],
      [C4, 1],
      [G4, 1],
      [G4, 1],
      [A4, 1],
      [A4, 1],
      [G4, 2],
    ], // Twin-kle twin-kle lit-tle star
    [
      [F4, 1],
      [F4, 1],
      [E4, 1],
      [E4, 1],
      [D4, 1],
      [D4, 1],
      [C4, 2],
    ], // How I won-der what you are
    [
      [G4, 1],
      [G4, 1],
      [F4, 1],
      [F4, 1],
      [E4, 1],
      [E4, 1],
      [D4, 2],
    ], // Up a-bove the world so high
    [
      [G4, 1],
      [G4, 1],
      [F4, 1],
      [F4, 1],
      [E4, 1],
      [E4, 1],
      [D4, 2],
    ], // Like a dia-mond in the sky
    [
      [C4, 1],
      [C4, 1],
      [G4, 1],
      [G4, 1],
      [A4, 1],
      [A4, 1],
      [G4, 2],
    ],
    [
      [F4, 1],
      [F4, 1],
      [E4, 1],
      [E4, 1],
      [D4, 1],
      [D4, 1],
      [C4, 2],
    ],
  ],
  bass: [
    [
      [48, 4],
      [53, 2],
      [48, 2],
    ],
    [
      [53, 2],
      [48, 2],
      [43, 2],
      [48, 2],
    ],
    [
      [48, 2],
      [53, 2],
      [48, 2],
      [43, 2],
    ],
    [
      [48, 2],
      [53, 2],
      [48, 2],
      [43, 2],
    ],
    [
      [48, 4],
      [53, 2],
      [48, 2],
    ],
    [
      [53, 2],
      [48, 2],
      [43, 2],
      [48, 2],
    ],
  ],
  bpm: 96,
};

// "Old MacDonald Had a Farm", traditional (public domain), in C. Each page
// is a full line with its E-I-E-I-O, so one verse is four pages.
const OLD_MAC_LINE: Note[] = [
  [C4, 1],
  [C4, 1],
  [C4, 1],
  [G3, 1],
  [A3, 1],
  [A3, 1],
  [G3, 2], // Old Mac-Don-ald had a farm
  [E4, 1],
  [E4, 1],
  [D4, 1],
  [D4, 1],
  [C4, 4], // E-I-E-I-O
];
export const OLD_MACDONALD: Tune = {
  label: 'Old MacDonald Had a Farm',
  phrases: [
    OLD_MAC_LINE,
    // And on his farm he had a cow, E-I-E-I-O
    [
      [G3, 1],
      [C4, 1],
      [C4, 1],
      [C4, 1],
      [G3, 1],
      [A3, 1],
      [A3, 1],
      [G3, 1],
      [E4, 1],
      [E4, 1],
      [D4, 1],
      [D4, 1],
      [C4, 4],
    ],
    // With a moo moo here and a moo moo there, here a moo, there a moo,
    // everywhere a moo moo
    [
      [G3, 0.5],
      [G3, 0.5],
      [C4, 1],
      [C4, 1],
      [C4, 1],
      [G3, 0.5],
      [G3, 0.5],
      [C4, 1],
      [C4, 1],
      [C4, 1],
      [C4, 0.5],
      [C4, 0.5],
      [C4, 1],
      [C4, 0.5],
      [C4, 0.5],
      [C4, 1],
      [C4, 0.5],
      [C4, 0.5],
      [C4, 0.5],
      [C4, 0.5],
      [C4, 1],
      [C4, 1],
    ],
    OLD_MAC_LINE,
  ],
  bass: [
    [
      [48, 4],
      [53, 2],
      [48, 2],
      [43, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [53, 2],
      [48, 2],
      [43, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [48, 4],
      [48, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [53, 2],
      [48, 2],
      [43, 4],
      [48, 4],
    ],
  ],
  bpm: 112,
};

// "The Wheels on the Bus", traditional (public domain), in C. Two pages a
// verse: "...go round and round, round and round, round and round" and
// "...go round and round, all through the town".
const WHEELS_LINE: Note[] = [
  [G3, 1],
  [C4, 1],
  [C4, 0.5],
  [C4, 0.5],
  [C4, 1],
  [E4, 1],
  [G4, 1],
  [E4, 1],
  [C4, 1],
];
export const WHEELS_ON_THE_BUS: Tune = {
  label: 'The Wheels on the Bus',
  phrases: [
    [...WHEELS_LINE, [D4, 1], [B3, 1], [G3, 2], [G4, 1], [E4, 1], [C4, 2]],
    [...WHEELS_LINE, [D4, 2], [G3, 1], [G3, 1], [C4, 4]],
  ],
  bass: [
    [
      [48, 4],
      [48, 4],
      [43, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [48, 4],
      [43, 4],
      [48, 4],
    ],
  ],
  bpm: 112,
};

// "Five Little Monkeys" is usually chanted; this is a simple bouncy tune in
// C to carry it. Two pages a verse.
export const FIVE_LITTLE_MONKEYS: Tune = {
  label: 'Five Little Monkeys (bouncy tune)',
  phrases: [
    // Five little monkeys jumping on the bed, one fell off and bumped his head
    [
      [G4, 1],
      [E4, 0.5],
      [E4, 0.5],
      [G4, 1],
      [E4, 0.5],
      [E4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [A4, 0.5],
      [G4, 0.5],
      [E4, 2],
      [F4, 1],
      [F4, 1],
      [F4, 1],
      [D4, 0.5],
      [D4, 0.5],
      [F4, 1],
      [E4, 1],
      [C4, 2],
    ],
    // Mama called the doctor and the doctor said, "No more monkeys jumping on the bed!"
    [
      [G4, 0.5],
      [G4, 0.5],
      [A4, 1],
      [G4, 0.5],
      [E4, 0.5],
      [G4, 0.5],
      [A4, 0.5],
      [G4, 0.5],
      [E4, 0.5],
      [G4, 1],
      [D4, 2],
      [C5, 1],
      [B4, 1],
      [A4, 0.5],
      [A4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [F4, 0.5],
      [D4, 0.5],
      [C4, 3],
    ],
  ],
  bass: [
    [
      [48, 4],
      [48, 4],
      [53, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [43, 4],
      [53, 4],
      [48, 4],
    ],
  ],
  bpm: 116,
};

// "London Bridge", traditional (public domain), in C — the tune most
// classrooms use for "Head, Shoulders, Knees and Toes".
const LONDON_START: Note[] = [
  [G4, 1.5],
  [A4, 0.5],
  [G4, 1],
  [F4, 1],
  [E4, 1],
  [F4, 1],
  [G4, 2],
];
export const LONDON_BRIDGE: Tune = {
  label: 'London Bridge',
  phrases: [
    [...LONDON_START, [D4, 1], [E4, 1], [F4, 2]], // ...knees and toes, knees and toes
    [...LONDON_START, [E4, 1], [F4, 1], [G4, 2]],
    [...LONDON_START], // and eyes and ears and mouth and nose
    [...LONDON_START, [D4, 1], [G4, 1], [C4, 2]],
  ],
  bass: [
    [
      [48, 4],
      [48, 4],
      [43, 4],
    ],
    [
      [48, 4],
      [48, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [48, 4],
      [43, 2],
      [48, 2],
    ],
  ],
  bpm: 108,
};

// "There Is a Tavern in the Town", traditional (public domain), in C — the
// tune "Head, Shoulders, Knees and Toes" is sung to in most US classrooms.
export const TAVERN_IN_THE_TOWN: Tune = {
  label: 'There Is a Tavern in the Town',
  phrases: [
    // Head, shoul-ders, knees and toes, knees and toes
    [
      [G4, 2],
      [A4, 0.5],
      [G4, 0.5],
      [FS4, 0.5],
      [G4, 0.5],
      [E4, 1],
      [G4, 0.5],
      [G4, 0.5],
      [G4, 2],
    ],
    [
      [G4, 2],
      [A4, 0.5],
      [G4, 0.5],
      [FS4, 0.5],
      [G4, 0.5],
      [D4, 1],
      [G4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
    ],
    // and eyes and ears and mouth and nose
    [
      [F4, 0.5],
      [E4, 0.5],
      [D4, 0.5],
      [C4, 1],
      [E4, 1],
      [G4, 1],
      [C5, 1],
      [D5, 0.5],
    ],
    // Head, shoul-ders, knees and toes, knees and toes
    [
      [C5, 0.5],
      [B4, 0.5],
      [C5, 0.5],
      [A4, 1.5],
      [A4, 0.5],
      [B4, 2],
      [B4, 1],
      [B4, 1],
      [C5, 4],
    ],
  ],
  bass: [
    [
      [48, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [43, 2.5],
    ],
    [
      [43, 1.5],
      [48, 4],
      [53, 0.5],
    ],
    [
      [53, 3.5],
      [43, 4],
      [48, 4],
    ],
  ],
  bpm: 112,
};

// "Baa, Baa, Black Sheep": the Twinkle tune with the extra quick notes its
// words need ("have you an-y wool", "one for the mas-ter").
export const BAA_BAA: Tune = {
  ...TWINKLE,
  label: 'Baa, Baa, Black Sheep',
  phrases: [
    [
      [C4, 1],
      [C4, 1],
      [G4, 1],
      [G4, 1],
      [A4, 0.5],
      [A4, 0.5],
      [A4, 0.5],
      [A4, 0.5],
      [G4, 2],
    ],
    [
      [F4, 1],
      [F4, 1],
      [E4, 1],
      [E4, 1],
      [D4, 1],
      [D4, 1],
      [C4, 2],
    ],
    [
      [G4, 1],
      [G4, 0.5],
      [G4, 0.5],
      [F4, 1],
      [F4, 1],
      [E4, 0.5],
      [E4, 0.5],
      [E4, 0.5],
      [E4, 0.5],
      [D4, 2],
    ],
    [
      [G4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
      [F4, 1],
      [E4, 0.5],
      [E4, 0.5],
      [E4, 0.5],
      [E4, 0.5],
      [D4, 2],
    ],
    [
      [C4, 1],
      [C4, 1],
      [G4, 1],
      [G4, 1],
      [A4, 0.5],
      [A4, 0.5],
      [A4, 0.5],
      [A4, 0.5],
      [G4, 2],
    ],
    [
      [F4, 1],
      [F4, 1],
      [E4, 1],
      [E4, 1],
      [D4, 1],
      [D4, 1],
      [C4, 2],
    ],
  ],
};

// "Mary Had a Little Lamb", traditional (public domain), in C. Two pages a
// verse: "...little lamb, little lamb" and "...its fleece was white as snow".
export const MARY_LAMB: Tune = {
  label: 'Mary Had a Little Lamb',
  phrases: [
    [
      [E4, 1],
      [D4, 1],
      [C4, 1],
      [D4, 1],
      [E4, 1],
      [E4, 1],
      [E4, 2],
      [D4, 1],
      [D4, 1],
      [D4, 2],
      [E4, 1],
      [G4, 1],
      [G4, 2],
    ],
    [
      [E4, 1],
      [D4, 1],
      [C4, 1],
      [D4, 1],
      [E4, 1],
      [E4, 1],
      [E4, 1],
      [E4, 1],
      [D4, 1],
      [D4, 1],
      [E4, 1],
      [D4, 1],
      [C4, 4],
    ],
  ],
  bass: [
    [
      [48, 4],
      [48, 4],
      [43, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [48, 4],
      [43, 4],
      [48, 4],
    ],
  ],
  bpm: 112,
};

// "Five Little Ducks", traditional (public domain), in C. Two pages a verse.
export const FIVE_LITTLE_DUCKS: Tune = {
  label: 'Five Little Ducks',
  phrases: [
    // Five little ducks went out one day, over the hill and far away
    [
      [C4, 1],
      [C4, 0.5],
      [C4, 0.5],
      [C4, 1],
      [E4, 1],
      [G4, 0.5],
      [G4, 0.5],
      [E4, 1],
      [C4, 2],
      [D4, 1],
      [D4, 0.5],
      [D4, 0.5],
      [D4, 1],
      [E4, 1],
      [D4, 1],
      [B3, 1],
      [G3, 2],
    ],
    // Mother duck said, "Quack, quack, quack, quack," but only four little ducks came back
    [
      [C4, 0.5],
      [C4, 0.5],
      [C4, 1],
      [C4, 1],
      [E4, 1],
      [G4, 1],
      [E4, 1],
      [C4, 1],
      [C4, 1],
      [D4, 1],
      [D4, 1],
      [G3, 1],
      [B3, 0.5],
      [B3, 0.5],
      [C4, 1],
      [C4, 1],
      [C4, 2],
    ],
  ],
  bass: [
    [
      [48, 8],
      [43, 8],
    ],
    [
      [48, 8],
      [43, 4],
      [48, 4],
    ],
  ],
  bpm: 112,
};

// "The Itsy Bitsy Spider", traditional (public domain), in C, 6/8 (an
// eighth note is half a beat here).
export const ITSY_BITSY_SPIDER: Tune = {
  label: 'The Itsy Bitsy Spider',
  phrases: [
    // The itsy bitsy spider climbed up the water spout
    [
      [G3, 0.5],
      [C4, 1],
      [C4, 0.5],
      [C4, 1],
      [D4, 0.5],
      [E4, 1.5],
      [E4, 1],
      [E4, 0.5],
      [D4, 1],
      [C4, 0.5],
      [D4, 1],
      [E4, 0.5],
      [C4, 3],
    ],
    // Down came the rain and washed the spider out
    [
      [E4, 1.5],
      [E4, 1],
      [F4, 0.5],
      [G4, 1.5],
      [G4, 1.5],
      [F4, 1],
      [E4, 0.5],
      [F4, 1],
      [G4, 0.5],
      [E4, 3],
    ],
    // Out came the sun and dried up all the rain
    [
      [C4, 1.5],
      [C4, 1],
      [D4, 0.5],
      [E4, 1.5],
      [E4, 1.5],
      [D4, 1],
      [C4, 0.5],
      [D4, 1],
      [E4, 0.5],
      [C4, 1.5],
    ],
    // And the itsy bitsy spider climbed up the spout again
    [
      [G3, 1],
      [G3, 0.5],
      [C4, 1],
      [C4, 0.5],
      [C4, 1],
      [D4, 0.5],
      [E4, 1.5],
      [E4, 1],
      [E4, 0.5],
      [D4, 1],
      [C4, 0.5],
      [D4, 1],
      [E4, 0.5],
      [C4, 3],
    ],
  ],
  bass: [
    [
      [48, 3.5],
      [48, 3],
      [43, 3],
      [48, 3],
    ],
    [
      [48, 6],
      [43, 3],
      [48, 3],
    ],
    [
      [48, 6],
      [43, 3],
      [48, 1.5],
    ],
    [
      [48, 4.5],
      [48, 3],
      [43, 3],
      [48, 3],
    ],
  ],
  bpm: 120,
};

// "Row, Row, Row Your Boat", traditional (public domain), in C, 6/8. Two
// pages a verse.
export const ROW_YOUR_BOAT: Tune = {
  label: 'Row, Row, Row Your Boat',
  phrases: [
    // Row, row, row your boat, gently down the stream
    [
      [C4, 1.5],
      [C4, 1.5],
      [C4, 1],
      [D4, 0.5],
      [E4, 1.5],
      [E4, 1],
      [D4, 0.5],
      [E4, 1],
      [F4, 0.5],
      [G4, 3],
    ],
    // Merrily, merrily, merrily, merrily, life is but a dream
    [
      [C5, 0.5],
      [C5, 0.5],
      [C5, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [E4, 0.5],
      [E4, 0.5],
      [E4, 0.5],
      [C4, 0.5],
      [C4, 0.5],
      [C4, 0.5],
      [G4, 1],
      [F4, 0.5],
      [E4, 1],
      [D4, 0.5],
      [C4, 3],
    ],
  ],
  bass: [
    [
      [48, 6],
      [48, 3],
      [43, 3],
    ],
    [
      [48, 3],
      [48, 3],
      [43, 3],
      [48, 3],
    ],
  ],
  bpm: 104,
};

// "Hickory Dickory Dock", traditional (public domain), in C, 6/8. Two pages
// a verse: "...the mouse ran up the clock" and "...hickory, dickory, dock".
export const HICKORY_DICKORY: Tune = {
  label: 'Hickory Dickory Dock',
  phrases: [
    // Hick-o-ry, dick-o-ry, dock, the mouse ran up the clock
    [
      [E4, 0.5],
      [F4, 0.5],
      [G4, 0.5],
      [G4, 0.5],
      [A4, 0.5],
      [B4, 0.5],
      [C5, 3],
      [E4, 0.5],
      [F4, 0.5],
      [G4, 0.5],
      [G4, 1],
      [B4, 0.5],
      [C5, 2.5],
    ],
    // The clock struck one, the mouse ran down, hick-o-ry, dick-o-ry, dock
    [
      [G4, 0.5],
      [C5, 1],
      [C5, 0.5],
      [B4, 1],
      [B4, 0.5],
      [A4, 1],
      [A4, 0.5],
      [G4, 1.5],
      [G4, 0.5],
      [A4, 0.5],
      [G4, 0.5],
      [F4, 0.5],
      [E4, 0.5],
      [D4, 0.5],
      [C4, 3],
    ],
  ],
  bass: [
    [
      [48, 1.5],
      [43, 1.5],
      [48, 3],
      [48, 1.5],
      [43, 1.5],
      [48, 2.5],
    ],
    [
      [48, 0.5],
      [45, 1.5],
      [40, 1.5],
      [41, 1.5],
      [48, 1.5],
      [48, 1.5],
      [43, 1.5],
      [48, 3],
    ],
  ],
  bpm: 100,
};

// "Humpty Dumpty", traditional (public domain), in C, 6/8.
export const HUMPTY_DUMPTY: Tune = {
  label: 'Humpty Dumpty',
  phrases: [
    // Hump-ty Dump-ty sat on a wall
    [
      [E4, 1],
      [G4, 0.5],
      [F4, 1],
      [A4, 0.5],
      [G4, 0.5],
      [A4, 0.5],
      [B4, 0.5],
      [C5, 1.5],
    ],
    // Hump-ty Dump-ty had a great fall
    [
      [E4, 1],
      [G4, 0.5],
      [F4, 1],
      [A4, 0.5],
      [G4, 0.5],
      [E4, 0.5],
      [C4, 0.5],
      [D4, 1.5],
    ],
    // All the king's hor-ses and all the king's men
    [
      [E4, 0.5],
      [E4, 0.5],
      [G4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
      [A4, 0.5],
      [G4, 0.5],
      [A4, 0.5],
      [B4, 0.5],
      [C5, 1.5],
    ],
    // could-n't put Hump-ty to-geth-er a-gain
    [
      [E5, 0.5],
      [E5, 0.5],
      [C5, 0.5],
      [F5, 0.5],
      [F5, 0.5],
      [E5, 0.5],
      [D5, 0.5],
      [C5, 0.5],
      [B4, 0.5],
      [C5, 1.5],
    ],
  ],
  bass: [
    [
      [48, 1.5],
      [53, 1.5],
      [43, 1.5],
      [48, 1.5],
    ],
    [
      [48, 1.5],
      [53, 1.5],
      [48, 1.5],
      [43, 1.5],
    ],
    [
      [48, 1.5],
      [53, 1.5],
      [43, 1.5],
      [48, 1.5],
    ],
    [
      [48, 1.5],
      [53, 1.5],
      [43, 1.5],
      [48, 1.5],
    ],
  ],
  bpm: 100,
};

// "Pat-a-Cake", traditional (public domain), in C.
export const PAT_A_CAKE: Tune = {
  label: 'Pat-a-Cake',
  phrases: [
    // Pat-a-cake, pat-a-cake, ba-ker's man
    [
      [C4, 0.75],
      [E4, 0.25],
      [G4, 1],
      [C4, 0.75],
      [E4, 0.25],
      [G4, 1],
      [G4, 0.5],
      [F4, 1],
      [F4, 2.5],
    ],
    // Bake me a cake just as fast as you can
    [
      [D4, 0.75],
      [E4, 0.25],
      [F4, 1],
      [D4, 0.75],
      [E4, 0.25],
      [F4, 1],
      [F4, 0.5],
      [E4, 1],
      [E4, 0.5],
      [E4, 2],
    ],
    // Pat it and roll it and mark it with a B
    [
      [G4, 0.5],
      [E4, 1],
      [C4, 0.5],
      [G4, 0.5],
      [E4, 1],
      [C4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
      [F4, 0.5],
      [G4, 0.5],
      [A4, 1.5],
    ],
    // and put it in the ov-en for ba-by and me
    [
      [G4, 0.5],
      [C5, 0.75],
      [C5, 0.25],
      [B4, 0.75],
      [A4, 0.25],
      [G4, 0.5],
      [E4, 1],
      [E4, 0.5],
      [F4, 0.5],
      [D4, 0.5],
      [B3, 0.5],
      [C4, 2.5],
    ],
  ],
  bass: [
    [
      [48, 4],
      [43, 4],
    ],
    [
      [43, 4],
      [48, 4],
    ],
    [
      [48, 4],
      [53, 3.5],
    ],
    [
      [53, 0.5],
      [48, 4],
      [43, 2],
      [48, 2],
    ],
  ],
  bpm: 108,
};

// "This Old Man", traditional (public domain), in C. Two pages a verse.
export const THIS_OLD_MAN: Tune = {
  label: 'This Old Man',
  phrases: [
    // This old man, he plays one, he plays knick-knack on my thumb
    [
      [G4, 1],
      [E4, 1],
      [G4, 2],
      [G4, 1],
      [E4, 1],
      [G4, 2],
      [A4, 1],
      [G4, 1],
      [F4, 1],
      [E4, 1],
      [D4, 1],
      [E4, 1],
      [F4, 1],
    ],
    // with a knick-knack, pad-dy whack, give a dog a bone, this old man came roll-ing home
    [
      [E4, 0.5],
      [F4, 0.5],
      [G4, 1],
      [C4, 1],
      [C4, 0.5],
      [C4, 0.5],
      [C4, 1],
      [C4, 0.5],
      [D4, 0.5],
      [E4, 0.5],
      [F4, 0.5],
      [G4, 2],
      [G4, 1],
      [D4, 1],
      [D4, 1],
      [F4, 1],
      [E4, 1],
      [D4, 1],
      [C4, 2],
    ],
  ],
  bass: [
    [
      [48, 4],
      [48, 4],
      [53, 2],
      [50, 2],
      [43, 3],
    ],
    [
      [43, 1],
      [48, 4],
      [48, 4],
      [43, 4],
      [48, 4],
    ],
  ],
  bpm: 116,
};

// "Jack and Jill", traditional (public domain), in C, 6/8.
const JACK_UP: Note[] = [
  [G4, 1],
  [G4, 0.5],
  [G4, 1],
  [G4, 0.5],
  [C5, 1],
  [C5, 0.5],
  [C5, 1],
  [C5, 0.5],
  [D5, 1],
  [D5, 0.5],
  [D5, 1],
  [D5, 0.5],
  [E5, 1.5],
  [C5, 1.5],
];
const JACK_DOWN: Note[] = [
  [G4, 1],
  [G4, 0.5],
  [G4, 1],
  [G4, 0.5],
  [A4, 1],
  [A4, 0.5],
  [A4, 1],
  [A4, 0.5],
  [G4, 1],
  [F4, 0.5],
  [E4, 1],
  [D4, 0.5],
  [C4, 1.5],
  [C4, 1.5],
];
export const JACK_AND_JILL: Tune = {
  label: 'Jack and Jill',
  phrases: [JACK_UP, JACK_DOWN],
  bass: [
    [
      [48, 6],
      [43, 3],
      [48, 3],
    ],
    [
      [48, 3],
      [53, 3],
      [43, 3],
      [48, 3],
    ],
  ],
  bpm: 104,
};

export const TUNES: Record<string, Tune> = {
  'skip-to-my-lou': SKIP_TO_MY_LOU,
  'if-youre-happy': IF_YOURE_HAPPY,
  'frere-jacques': FRERE_JACQUES,
  twinkle: TWINKLE,
  'old-macdonald': OLD_MACDONALD,
  'wheels-on-the-bus': WHEELS_ON_THE_BUS,
  'five-little-monkeys': FIVE_LITTLE_MONKEYS,
  'london-bridge': LONDON_BRIDGE,
  'tavern-in-the-town': TAVERN_IN_THE_TOWN,
  'baa-baa': BAA_BAA,
  'mary-lamb': MARY_LAMB,
  'five-little-ducks': FIVE_LITTLE_DUCKS,
  'itsy-bitsy-spider': ITSY_BITSY_SPIDER,
  'row-your-boat': ROW_YOUR_BOAT,
  'hickory-dickory': HICKORY_DICKORY,
  'humpty-dumpty': HUMPTY_DUMPTY,
  'pat-a-cake': PAT_A_CAKE,
  'this-old-man': THIS_OLD_MAN,
  'jack-and-jill': JACK_AND_JILL,
};

export const TUNE_OPTIONS = Object.entries(TUNES).map(([value, t]) => ({
  value,
  label: t.label,
}));

// Rough syllable count, good enough to fit lyrics to notes.
export function syllables(word: string): number {
  // "E-I-E-I-O" is five sounds, not one.
  if (word.includes('-')) {
    return (
      word
        .split('-')
        .reduce((n, part) => n + (part ? syllables(part) : 0), 0) || 1
    );
  }
  const w = word.toLowerCase().replace(/[^a-z]/g, '');
  if (!w) return 0;
  let count = (w.match(/[aeiouy]+/g) ?? []).length;
  // "couldn't", "didn't", "wasn't": the n't is its own beat (not "don't").
  if (/[^aeiou]n['’]t$/i.test(word.replace(/[^a-z'’]/gi, ''))) count++;
  if (count > 1 && w.endsWith('e') && !w.endsWith('le')) count--;
  // Silent e before a plural or verb s: "comes", "makes" (not "wishes").
  if (count > 1 && /[^aeiouyszxcg]es$/.test(w) && !/(ch|sh)es$/.test(w))
    count--;
  // Silent e in a past tense: "climbed", "washed" (not "needed", "wanted").
  if (count > 1 && /[^aeiouytd]ed$/.test(w)) count--;
  return Math.max(1, count);
}

// Splits a line's words in two at the comma (or other break) nearest its
// middle, by syllable count: "Thanksgiving, | Thanksgiving".
export function splitHalves(words: string[]): [number, number] {
  const counts = words.map(syllables);
  const total = counts.reduce((a, b) => a + b, 0);
  let best = Math.ceil(words.length / 2);
  let bestScore = Infinity;
  let seen = 0;
  words.forEach((w, j) => {
    seen += counts[j];
    if (j === words.length - 1) return;
    const score = Math.abs(total / 2 - seen) - (/[,;!?.]$/.test(w) ? total : 0);
    if (score < bestScore) {
      bestScore = score;
      best = j + 1;
    }
  });
  return [best, words.length - best];
}

// Stretches or squeezes a phrase to `n` notes while keeping its length.
// One extra syllable: split the latest longest note (verse 1: "pump-kin").
// Two or more: turn the start of the phrase into quick pickup notes, so the
// held notes stay on the line's big words and its rhyme at the end
// ("…CORN and AP-ples TOO"). Too few syllables: merge the shortest
// neighbours.
export function fitPhrase(phrase: Note[], n: number): Note[] {
  const notes = phrase.map(([m, b]) => [m, b] as Note);
  if (n <= 0) return notes;
  if (n - notes.length === 1) {
    let longest = notes.length - 1;
    for (let i = notes.length - 1; i >= 0; i--) {
      if (notes[i][1] > notes[longest][1]) longest = i;
    }
    const [m, b] = notes[longest];
    notes.splice(longest, 1, [m, b / 2], [m, b / 2]);
  }
  while (notes.length < n) {
    let at = notes.findIndex(([, b]) => b >= 1);
    if (at < 0) {
      // Everything is already short: halve the longest.
      at = notes.reduce((best, [, b], i) => (b > notes[best][1] ? i : best), 0);
      const [m, b] = notes[at];
      notes.splice(at, 1, [m, b / 2], [m, b / 2]);
      continue;
    }
    const [m, b] = notes[at];
    notes.splice(at, 1, [m, 0.5], [m, b - 0.5]);
  }
  while (notes.length > n) {
    let pair = notes.length - 2;
    for (let i = notes.length - 2; i >= 0; i--) {
      if (notes[i][1] + notes[i + 1][1] < notes[pair][1] + notes[pair + 1][1]) {
        pair = i;
      }
    }
    notes.splice(pair, 2, [
      notes[pair][0],
      notes[pair][1] + notes[pair + 1][1],
    ]);
  }
  return notes;
}

function frequency(midi: number) {
  return 440 * Math.pow(2, (midi - 69) / 12);
}

function chime(
  ctx: AudioContext,
  out: AudioNode,
  midi: number,
  at: number,
  length: number,
  volume: number,
) {
  const tone = ctx.createOscillator();
  const sparkle = ctx.createOscillator();
  const sparkleGain = ctx.createGain();
  const envelope = ctx.createGain();
  tone.type = 'triangle';
  sparkle.type = 'sine';
  tone.frequency.value = frequency(midi);
  sparkle.frequency.value = frequency(midi) * 2;
  sparkleGain.gain.value = 0.25;
  const ring = Math.max(0.3, length * 0.95);
  envelope.gain.setValueAtTime(0.0001, at);
  envelope.gain.exponentialRampToValueAtTime(volume, at + 0.015);
  envelope.gain.exponentialRampToValueAtTime(0.0001, at + ring);
  tone.connect(envelope);
  sparkle.connect(sparkleGain).connect(envelope);
  envelope.connect(out);
  tone.start(at);
  sparkle.start(at);
  tone.stop(at + ring + 0.05);
  sparkle.stop(at + ring + 0.05);
}

// A wood-block tap: one short, bright knock per chanted syllable.
function woodBlock(
  ctx: AudioContext,
  out: AudioNode,
  at: number,
  volume: number,
) {
  const tone = ctx.createOscillator();
  const envelope = ctx.createGain();
  tone.type = 'triangle';
  tone.frequency.setValueAtTime(1050, at);
  tone.frequency.exponentialRampToValueAtTime(820, at + 0.06);
  envelope.gain.setValueAtTime(0.0001, at);
  envelope.gain.exponentialRampToValueAtTime(volume, at + 0.004);
  envelope.gain.exponentialRampToValueAtTime(0.0001, at + 0.09);
  tone.connect(envelope).connect(out);
  tone.start(at);
  tone.stop(at + 0.12);
}

// A soft kick drum: a low thump that keeps the chant's beat.
function drum(ctx: AudioContext, out: AudioNode, at: number, volume: number) {
  const tone = ctx.createOscillator();
  const envelope = ctx.createGain();
  tone.type = 'sine';
  tone.frequency.setValueAtTime(140, at);
  tone.frequency.exponentialRampToValueAtTime(48, at + 0.14);
  envelope.gain.setValueAtTime(0.0001, at);
  envelope.gain.exponentialRampToValueAtTime(volume, at + 0.006);
  envelope.gain.exponentialRampToValueAtTime(0.0001, at + 0.3);
  tone.connect(envelope).connect(out);
  tone.start(at);
  tone.stop(at + 0.35);
}

// A short hand-clap: a burst of filtered noise.
function clap(ctx: AudioContext, out: AudioNode, at: number, volume: number) {
  const length = 0.12;
  const buffer = ctx.createBuffer(
    1,
    Math.ceil(ctx.sampleRate * length),
    ctx.sampleRate,
  );
  const data = buffer.getChannelData(0);
  for (let i = 0; i < data.length; i++) data[i] = Math.random() * 2 - 1;
  const noise = ctx.createBufferSource();
  noise.buffer = buffer;
  const filter = ctx.createBiquadFilter();
  filter.type = 'bandpass';
  filter.frequency.value = 1400;
  filter.Q.value = 0.9;
  const envelope = ctx.createGain();
  envelope.gain.setValueAtTime(volume, at);
  envelope.gain.exponentialRampToValueAtTime(0.0001, at + length);
  noise.connect(filter).connect(envelope).connect(out);
  noise.start(at);
  noise.stop(at + length);
}

export interface SingAlongHandle {
  stop: () => void;
  // true when the song played to the end, false when it was stopped.
  done: Promise<boolean>;
}

// `lines` are the lyric lines, each a list of words. Calls `onWord(i, j)`
// when word j of line i starts. Must be started from a tap or click, since
// browsers only allow sound to begin from a user gesture.
export function playSingAlong(
  lines: string[][],
  onWord: (lineIndex: number, wordIndex: number) => void,
  { tune: tuneKey, bpm }: { tune?: string; bpm?: number } = {},
): SingAlongHandle {
  const tune = TUNES[tuneKey ?? ''] ?? SKIP_TO_MY_LOU;
  const AudioCtor =
    typeof window !== 'undefined'
      ? (window.AudioContext ??
        (window as unknown as { webkitAudioContext?: typeof AudioContext })
          .webkitAudioContext)
      : undefined;
  if (!AudioCtor) {
    return { stop: () => {}, done: Promise.resolve(true) };
  }
  const ctx = new AudioCtor();
  const master = ctx.createGain();
  master.gain.value = 0.8;
  master.connect(ctx.destination);

  const beat = 60 / (bpm ?? tune.bpm);
  const leadIn = 0.4;
  const start = ctx.currentTime + leadIn;
  const timers: ReturnType<typeof setTimeout>[] = [];
  let t = 0; // beats since start

  lines.forEach((words, lineIndex) => {
    const phraseIndex = lineIndex % tune.phrases.length;
    const syllableWords: number[] = [];
    words.forEach((w, j) => {
      for (let k = 0; k < syllables(w); k++) syllableWords.push(j);
    });
    const phrase = tune.phrases[phraseIndex];
    let notes: Note[];
    if (tune.echo) {
      const [first] = splitHalves(words);
      const firstSyllables = syllableWords.filter((j) => j < first).length;
      notes = [
        ...fitPhrase(phrase, firstSyllables),
        ...fitPhrase(phrase, syllableWords.length - firstSyllables),
      ];
    } else {
      notes = fitPhrase(phrase, syllableWords.length);
    }
    const lineStart = t;
    notes.forEach(([midi, beats], k) => {
      const at = start + t * beat;
      if (tune.chant) woodBlock(ctx, master, at, 0.45);
      else chime(ctx, master, midi, at, beats * beat, 0.32);
      const wordIndex = syllableWords[k];
      if (wordIndex !== undefined && syllableWords[k - 1] !== wordIndex) {
        timers.push(
          setTimeout(
            () => onWord(lineIndex, wordIndex),
            (leadIn + t * beat) * 1000,
          ),
        );
      }
      t += beats;
    });
    const claps = tune.claps?.[phraseIndex] ?? 0;
    for (let k = 0; k < claps; k++) {
      clap(ctx, master, start + (t + k) * beat, 0.5);
    }
    t += claps;
    if (tune.chant) {
      // Drum on every beat, a light clap on beats 2 and 4.
      const phraseBeats = tune.bass[phraseIndex].reduce((n, [, b]) => n + b, 0);
      for (let b = 0; b < phraseBeats; b++) {
        const at = start + (lineStart + b) * beat;
        drum(ctx, master, at, b % 4 === 0 ? 0.7 : 0.45);
        if (b % 2 === 1) clap(ctx, master, at, 0.22);
      }
    } else {
      let bassAt = lineStart;
      tune.bass[phraseIndex].forEach(([midi, beats]) => {
        chime(ctx, master, midi, start + bassAt * beat, beats * beat, 0.18);
        bassAt += beats;
      });
    }
  });

  let finish: (completed: boolean) => void = () => {};
  const done = new Promise<boolean>((resolve) => {
    finish = resolve;
  });
  timers.push(
    setTimeout(
      () => {
        finish(true);
        ctx.close().catch(() => {});
      },
      (leadIn + t * beat + 0.3) * 1000,
    ),
  );

  return {
    done,
    stop: () => {
      timers.forEach((x) => clearTimeout(x));
      master.gain.setTargetAtTime(0, ctx.currentTime, 0.05);
      setTimeout(() => ctx.close().catch(() => {}), 200);
      finish(false);
    },
  };
}
