---
name: card-cascade
description: Use when the user attaches a card and asks to "break it down", explain how it is put together, or show its parts; or when they ask you to build, wire, run, annotate or explain a Card Cascade board.
boxel:
  kind: skill
  tools:
    - codeRef:
        module: ../../commands/break-down
        name: default
    - codeRef:
        module: ../../commands/use-board
        name: default
      requiresApproval: true
    - codeRef:
        module: ../../commands/run-board
        name: default
      requiresApproval: true
---

# Card Cascade

A Card Cascade board (`CardCascade`) is a canvas of cards joined by wires. Every
field of a card is a port: outputs on the right, inputs on the left. A wire says
"this field's value goes into that field". ▶ Run sends values down the wires in
order and lights each step up, with a caption for any step that has an
`explain`.

**Where things are.** Paths below start at the Card Cascade folder (the
one holding `card-cascade.gts`). The catalog listing ships the
node cards (`examples/`, `command-node.gts`, …) and four sample boards under
`samples/`: `samples/bakery-poster`, `samples/owners-pick`,
`samples/image-to-3d` and `samples/fruit-run` (with its wire skins). Boards
and modules named below without `samples/` (the Receipts and Market Watch
boards, the img-to-3d method variants, `design-review-in-place`,
`examples/folder-tools.gts`, `examples/web-research.gts`,
`examples/watchlist.gts`, `examples/stage-light.gts`) live only in the
original Card Cascade workspace. When one isn't there, say so and build from
the description instead of guessing a path.

## Building a board from a request ("make me a flow for…")

Check every board you build against these before you say it's done:

1. **Wire it.** Run follows the lines: a card's input only gets a value if a
   wire brings it. A card that isn't on any line runs on its own, once, with
   whatever is typed into it. A board with no wires is almost never what the
   user meant by "a flow".
2. **One source, many uses.** When several cards share a value (one subject in
   three styles, one product in four ads), put it in one card and wire it
   into each. Never type the same text into several cards: the user would
   have to edit every copy to change it. A Text Template card
   (`examples/text-template`) is a good source for a prompt: its `text`
   output wires into each card's `prompt`.
3. **Lay it out without overlaps.** A node takes `w` × `h` board pixels from
   (`x`, `y`). Cards next to each other need `x` at least the previous
   card's `x + w + 120`; cards stacked in a column need `y` at least the
   previous `y + h + 80`. Sources sit to the left of what they feed.
4. **Fill in `about`**: two or three plain sentences on what the board does
   and how to use it.
5. **Only promise what will happen.** Say "press ▶ Run" only when the wires
   are in place; then say what the user will see.
6. **Label it in plain words.** A board is unfinished until a newcomer can read
   it without knowing field names:
   - **Every arrow gets a note** saying what passes along, in everyday words
     ("the approved posts", "the AI's notes, to read first"). An arrow's note is
     an `intent` wire between the same two cards, next to the real wires:
     `{ "from": "found", "to": "news", "mode": "intent", "explain": "today's
     newly approved posts" }`. It shows on the arrow instead of the field names.
   - **Every card gets an `explain`**: one sentence on its job in this process.
   - Give a node a `label` that says its job ("Write the newsletter") when the
     card's title doesn't.
   - When you write a card type, give it `static cascadeLabels = { field:
     'plain words' }` for any field whose name isn't plain English, and
     `static cascadeMakes = ['…']` if it leaves files or cards behind.
   - A card type with a `cascadeRun` lists its settings in `static
     cascadeInputs = ['…']`: the fields a person sets up (and wires fill).
     Use this board keeps only those when results are left out, so a field
     it doesn't list (what a run writes) never reaches someone else's copy.

## Running a board ("run it", "try it", "what does it make?")

The **Run board** tool presses ▶ Run for the user and waits for the run to
finish, or for a Checkpoint to pause it. It opens the board on screen first
if it isn't showing; the run happens there, in the user's browser. It returns
the run log: one line per step (`ok:`, `fail:`, `held:`, `waiting:`), then
how it ended. Read that back in plain
words, saying what each step made and where any step failed and why.

- AI and picture steps spend the user's credits. Run when the user asks you
  to; when you've just built or changed a board, offer to run it rather than
  running it unasked.
- `waiting:` means a Checkpoint is waiting for a person to decide. The run
  is paused on the board, not over, and carries on by itself once they
  decide. Tell the user who needs to decide and where. Don't decide for them.
  To learn what they decided, call **Run board** again with `readLog: true`:
  it starts nothing and returns that run's log so far. Don't run again to
  find out: a new run asks them again.
- `held:` means the person decided and asked for changes; the line gives
  their reason. Pass it on, offer to make the changes, then run again.
- If the run stops (a `fail:` line, or it ends "Stopped after…"), say which
  step stopped, the reason the log gives, and how to fix it (a blank step:
  fill in what it needs or remove it; a missing input: wire one in), then
  offer to fix it and run again. Never end on the failure alone.
- If the tool says the board is already running somewhere else, ask the user
  before running again with `anyway: true`. Two runs at once overwrite each
  other's cards.
- Don't run in a loop to push a score up. One run per request unless the
  user asks for more.

## Sketch mode: drawing the structure

People often sketch a flow before anything is built. These pieces let a board say what the sketch means, so you don't need workarounds. Use them when you build from a sketch or a description.

- **For each (a frame).** A node with `"frame": "each"` (no card) is a frame. Every node whose middle sits inside its box is in it. ▶ Run runs the cards inside once per thing in its list, in their own arrow order, then carries on. The list is either typed in the frame's `note` (one per line, e.g. "Mei\nSam\nText only") or wired into its `list` input (text, one per line) or its `cards` input. The frame hands each round's thing to the cards inside through its outputs: `item` (the thing as text), `card` (when the list is cards), `number` (1, 2…). Arrows into or out of the cards inside count as the frame's for the run order, so a card after the frame runs once, after every round, with the last round's values. Use it for "for each person / each file / each row". It is not a loop: a loop repeats until something says stop; a frame goes through a list. Toolbar: **+ For each**. Dragging a frame carries the cards inside it.
- **"Then" arrows.** An arrow that only means "after this" and passes nothing: an intent wire with `"then": true`, e.g. `{ "from": "approve", "to": "consent", "mode": "intent", "then": true, "explain": "then, for each person" }`. It sets the order like any intent wire, but it doesn't show "needs wiring" and isn't counted in "Ask the agent to wire N arrows". Never fake a "then" by leaving an intent arrow that needs wiring. On the arrow's chip, **then?** turns it on.
- **Notes on the path are passed over.** An arrow through a note ("not built yet") only sets the order; the run passes over the note.
- **Only at the end of a loop.** A node with `"atEnd": true` that comes after a loop's start waits until the loop has finished, then runs once (save the results once, write the summary once). Use it for every saving or summarising step after a loop. Without it, that step runs every round. In ⚙: "Only at the end of a loop".
- **Rules.** A note with `"frame": "rule"` is a rule for the whole board, like "never for staff or students" or "a face is a reason to ask more, never an answer". It gets a RULE tag and isn't a step. Put rules the person states in rule notes, where they can see them, not hidden inside an AI step's instructions. (An AI step may also follow them, but the rule note is the record.) Read a board's rule notes before changing it, and keep to them.
- **Text vs Note.** A Text card is words that go down an arrow into the next card. A Note is for people; nothing reads it. When a sticky's words should feed a step, make it a Text card. In ⚙ a note has **Turn into Text**.
- **Sketch view.** The board's `sketch: true` (toolbar **✎ Sketch**) hides the "needs wiring" badges and draws intent arrows plain, for drawing before building. When you build from a sketch, you may leave `sketch` as it was; turn it off once everything is wired, if the person agrees.

## Simple view, arrows and the conversation

Boards open in the **Simple** view: cards, arrows and notes, no ports. An arrow
stands for every wire between two cards. The user draws one by dragging a card's
handle onto another card; the board wires what clearly matches (same field
names, goods to goods, or the card into the only card input). When nothing
matches it leaves an **intent** wire: `{ "from": "a", "to": "b", "mode":
"intent", "explain": "this is for debit" }`, shown as a dashed "needs wiring"
arrow. The `explain` is the user's note on what the arrow is for.

When asked to wire the board (or "make the board"):

1. For each intent arrow, read both cards' fields (their code) and the note,
   then add the port wires between the same two cards
   (`{ "from": "a", "fromPort": "amount", "to": "b", "toPort": "debit" }`).
   Keep the intent wire: its note stays as the arrow's label.
2. If no field fits, add a card in between (prefer a small deterministic card
   with computed fields), or ask the user.
3. **Add an entry to the board's `activity`** for what you did:
   `{ "who": "agent", "text": "Wired Bank CSV → Ledger: amount → debit…",
   "touches": "a>b,nodeKey", "at": "<ISO time>" }`. `touches` lists the arrows
   (`from>to`) and node keys you changed; the board lights them up when the user
   hovers your entry. Keep entries short and plain.

The user's own messages and the board's automatic wiring are in `activity`
too (`who`: `you` / `board`); read them for context. `at` is a date-time
(ISO string). The board keeps the newest 60 entries.

The board's `about` field is a few plain sentences on what the board does,
pinned at the top of its Conversation panel. When you build or change what a
board is for, write or update `about` (not an `activity` entry). Keep it to
what someone needs to understand the board at a glance.

The user talks to you from the board's panel in the same chat each time (one
chat per board per person), so earlier messages in this chat are about the
same board.

## "Break it down"

When the user attaches a card and asks you to break it down (or explain how it's
made):

1. **Call the Break down tool** with `cardId` = the attached card's URL and
   `realm` = the workspace the user is working in. Leave `depth` at 2 unless the
   user wants more or less. It saves a new board and returns it: the card on the
   right, the cards linked inside it laid out to its left, each joined by a
   **part** wire into the field it fills. Nothing about the card changes.
2. **Read the card's code** (its module, from `meta.adoptsFrom` in its JSON) so
   you know what each part *does*, not just where it sits.
3. **Rewrite the explanations** on the board. The tool writes plain ones ("X is a
   Musician. It fills 'band' on Y"). Replace each node's `explain` with one or
   two sentences about the part's job, in the order a newcomer needs them. The
   whole card (the rightmost node, `stage: true`) gets the summary, and it is
   said last.
4. **Say what it leaves behind.** Side products (files it writes, cards it
   creates, records it keeps) aren't on any port. The tool already adds a
   "Makes ·" note for card types that declare `static cascadeMakes`; for the
   others, look in the code for file writes (`WriteTextFileCommand`,
   `WriteBinaryFileCommand`), new cards (`SaveCardCommand` on a new card,
   `create` operations) and logs, and add a note "Leaves behind · <card>" right
   of the whole card listing each one, plus a sentence in that card's
   `explain`.
5. **Check the greyed steps.** The tool also hangs greyed, skipped pills off
   the whole card for what its code does that the board won't run (Boxel
   commands it imports, its card actions, and anything its type lists in
   `static cascadeUses`), each with a greyed "Makes ·" note when it produces
   something. They're for showing, not running: their arrows are grey and
   dotted and never need wiring. Fix any wording, and remove one only if it's
   plainly noise.
6. **Label the arrows.** Give every part arrow a note (an `intent` wire, see
   "Label it in plain words" above) saying what the part does for the card.
7. **Add notes** where the code does something the structure can't show (a
   timer, an AI call, an event bus, where state lives). A note is a node with
   `note` text and no card. Put it beside the part it's about.
8. **Open the board** for the user and tell them to press ▶ Run: the parts light
   up one by one, each caption is read out, and the whole card is shown last
   (◱ Show puts it full size).

If the user picked a **Spec** or a catalog **Listing**, the tool breaks down the
card it describes instead and leaves a note saying so (pass `unwrap: false` to
break down the Spec or Listing itself). Long lists of parts are stacked in a
**group** node (`cards`: a list of cards, no `card`), and catalog paperwork
(Specs, tags, categories) goes in an "About" group; the user can spread a group
out. Add an `activity` entry when you finish.

Write explanations for someone who has never seen the code. Use plain words,
say what each part is *for*, and keep each one under about 40 words.

## The board's JSON

```json
{
  "data": {
    "type": "card",
    "attributes": {
      "name": "Band, broken down",
      "liveWires": false,
      "wireStyle": "",
      "nodes": [
        { "key": "b1a2b0", "label": "The band", "x": 800, "y": 0, "w": 520, "h": 500,
          "format": "isolated", "scale": 0.7, "ports": "wired", "stage": true,
          "explain": "The band card plays whatever its musicians play…" },
        { "key": "b1a2b1", "label": "Keys", "x": 400, "y": 0, "w": 280, "h": 230,
          "format": "fitted", "scale": 0.8, "ports": "wired",
          "explain": "Keys holds the chords…" },
        { "key": "note1", "label": "Note", "note": "Lapis decides who plays next.",
          "x": 400, "y": 280, "w": 260, "h": 160 }
      ],
      "wires": [
        { "from": "b1a2b1", "fromPort": "self", "to": "b1a2b0", "toPort": "instruments",
          "mode": "part", "explain": "" }
      ]
    },
    "relationships": {
      "nodes.0.card": { "links": { "self": "../Band/main" } },
      "nodes.1.card": { "links": { "self": "../Keys/main" } }
    },
    "meta": { "adoptsFrom": { "module": "../card-cascade", "name": "CardCascade" } }
  }
}
```

- **Nodes**
  - `key`: a short id that wires use. Keep keys unique, and never change a key that a wire uses.
  - `card` (a relationship) or `file`: what the node shows. Use neither for a note.
  - `format`: `isolated`, `embedded`, `fitted`, `edit` or `picture` (images).
  - `ports: "wired"` hides the ports that have no wires.
  - `stage: true` marks the card ◱ Show puts full size. Only one node has it.
  - `explain`: what the run says when it reaches this node.
  - `skip: true`: ▶ Run passes the card by. It takes no new inputs and does no work, and the cards after it use what it already holds (its last result). Use it when the user wants a quicker or cheaper run ("reuse yesterday's search", "skip the critic", "just do one style") instead of deleting cards or wires. A skipped card on no line doesn't run at all. Tell the user which cards you skipped, and that ⚙ → Skip on Run turns them back on.
- **Wires**
  - `fromPort`/`toPort` are field names. `self` is the card itself (the "this card" output).
  - A field inside a list field is `list.field`, for example `nodes.card`.
  - `mode: "part"` means "this card is already part of that one". Run plays it and says its `explain`, but never writes.
  - With no mode, the wire copies the value when it runs.
  - `mode: "loop"` goes back to an earlier card. Run carries it back and repeats every card after that one, up to `rounds` times (1–12), stopping early once the from-card's `until` output (a yes/no field) is on. On round 1 a loop wire carries nothing. A wire drawn back up the board becomes a loop by itself. A loop's arrow can carry a note like any other (an `intent` wire between the same two cards, same direction); the board ignores that note when deciding the run order, so it can't turn the loop into a cycle. Other intent arrows do count towards the order ("run this after that"), so never draw an intent arrow back up the board except as a loop's note.
- **Values**: `format`, `ports` and `mode` only take the values listed
  above (blank means the default).
- **Runs**: after every ▶ Run the board saves a `CascadeRun` card
  (`run-record.gts`) and links it from `lastRun`. Each run's `steps` has, per
  card and round, `work`, `save` and `show` seconds, `calls`, `tokensIn`,
  `tokensOut`, `cost` (US dollars) and `models`; `previous` links the run
  before. Read it when the user asks why a board is slow or expensive.
- **Layout**: x grows to the right, y grows down. Inputs come in on the left, so put the cards that feed a card to its left. Leave 120px between a card's right edge (`x + w`) and the next column, and 80px between a card's bottom edge (`y + h`) and the card under it. Nodes must never overlap.

## Other things a board can do

- **Live wires** (`liveWires: true`): changes flow down the wires as they happen, with no Run needed.
- **Goods**: when both ends of a wire are fields a card lists in its `static cascadeGoods`, the wire moves stock instead of copying it. ▶ Simulate sends it in trucks. `wireStyle: "road"` draws wires as roads.
  - A goods card can take part through methods on the card class: `cascadeTick(seconds)` grows or uses stock, `cascadeWants(port, onTheWay)` says how much it can take, `cascadeReceive(port, amount)` decides what a delivery does, and `cascadeGives(port, { key, title })` caps what it sends down the road to `key` (0 holds it back). The board calls `cascadeGives` on every tick, so a card can learn its roads from those calls.
  - **Playing Fruit Run**: the supply-chain pieces have their own controls, which show when you hover a piece. A depot can hold its stock or favour one road; the other roads then only get what's over 40% of its store (fields `hold`, `favour`). A shop sets a price of 1 to 9 coins: dearer sells slower, and it earns `price` coins a crate into `earned`. An orchard can rush a harvest: 3× growth for 10 s, then a 30 s cooldown. Each control is also a registry action (depot `hold`/`release`/`favour(road)`, shop `price(coins)`, orchard `rush`), so an AI host or another player can make the same moves.
  - The pieces also have **world actions**, which only the Game Master uses: orchard `weather(factor, seconds)`, shop `crowd(factor, seconds)`, depot `close(road, seconds)`. Each effect counts down in seconds of play.
  - **Ledger** (`examples/ledger.gts`) is the scoreboard: a chalkboard sign showing the day, time left as a sun crossing the top, and coins today against `goal` (fields `goal`, `daySeconds`). It reads the coins from every registry card whose kind starts with "shop" (`state().earned`). The board ticks it, so a day only runs while simulating. It emits `goal-met` and `day-end` events. Actions: `goal(coins)`, `new-day`.
  - **Game Master** (`examples/game-master.gts`) calls an event every `every` seconds of play and announces it with the board's `say`. Events are a storm, a bumper crop, a market day, rain, a heatwave and road works. `mode` is `deck` (built-in events, kinder when you're behind the Ledger's pace, harder when ahead) or `ai` (an OpenRouter `model`, Haiku by default, picks and words the event in its `voice`; it falls back to the deck if the AI fails). It uses only the world actions, never a player's. It also announces the Ledger's goal-met and day-end events. Fields: `mode`, `model`, `every`, `voice`, `quiet`. Actions: `event`, `quiet`, `resume`.
- **Deterministic steps**: for a simple transformation, prefer writing a small card with computed fields over calling an AI. A card with a `cascadeRun(env)` method does its work when the run reaches it.
- **Cards that do work** get `env.round` and `env.rounds` (which loop round this is), and `env.say(text)`, which writes a line to the run log. A card's `cascadeSummary()` gives the short note shown after it runs and in the loop's summary, for example "score 0.62". `static cascadeHide = ['field']` keeps fields a card uses for itself off the board.
- **Use this board** (the ⧉ button, or the `use-board` tool): copies a board, the cards on it and all the code they need into one folder of a workspace, so the copy works on its own and never changes when the original does. Unless `keepResults` is true the copy starts clean: a card that runs on the board keeps only the settings it lists in `static cascadeInputs` (an allow-list, so anything else a run wrote stays behind; a Command keeps the inputs of the command it's set to), inputs a wire fills are left out (the next Run fills them again), and so are the board's run history and any file a wire brought to a file node. Cards the board doesn't run (a post, a note) come whole. The copy highlights its starting cards until its first Run. When a user asks to use or import a board someone shared, call the tool with the board's URL and their workspace, then tell them which cards to change first.
- **Adapted From** (`examples/img-to-3d` AdaptedFrom): when a board copies a process from a public repository, add one with `repo` (owner/name), `pinned` (the commit it was adapted from), `licence`, and `adapted` (which of its steps became which cards, and what was left out). Its "Check for updates" lists the commits since the pin.

## The Design Review board (multi-agent + skills)

Module `examples/design-review.gts`. Toggle nodes hold a choice and feed it to other cards through their `self` output:
- **LLM Model** (`model`: an OpenRouter id, picked from a dropdown on the card) → a Persona's, Synthesizer's or New Card's `llm` input. `llm` is plain text (the base `llm-model` field), so you can also type a model id there; a wire from the LLM Model card hands over its id.
- **Skill section** (`file`: a markdown file, `section`: a heading, blank = the whole file) → any `skills` input (many can feed one card; their text joins the system prompt). It is not Boxel's own Skill card (the kind the AI assistant loads): it cuts one heading out of any markdown file.

Work nodes:
- **Screenshot** (the shared node card, set to `view: "all"`): `card` in → `isolated`, `embedded`, `fitted` pictures. The Persona reads the card's code itself.
- **Persona** (`role`, `focus`, `screenshot`, `llm`, `skills` → `score` out of 10, `review`, `verdict`).
- **Synthesizer** (`personas`, `llm`, `skills`, `passMark` → `feedback`, `score` = the Personas' average, `passed`).
- **New Card** (the shared node card in `mode: "code"`): `source`, `feedback`, `llm`, `skills` → `card` (the newest version) and `code`. In a loop, round 1 passes the source through; later rounds write a new module + card under `design-review/versions/` (the source is never changed). If the new code doesn't load, the model gets two goes at fixing it.
- **Rounds** (the shared node card): `picture` (the isolated shot), `picture2` (the tile), `score`, `feedback`, `card`; one frame per round.

To review a different card: wire it into New Card's `source`. To change the panel: edit the Personas' role and focus, rewire Skill sections, or switch models. To add a reviewer: a new Persona with its own LLM Model and Skill sections, wired `self` → Synthesizer `personas`. When asked "which model is best at X", swap one LLM Model and compare Rounds.

## Rewriting a card in place (✎ rewrite)

Every card on a board has three extra inputs the board adds (they aren't fields on the card): **✎ rewrite** (text: the changes to make), **✎ model** (a model id as text: wire an LLM Model card or type one) and **✎ skills** (Skill section cards). When text arrives on ✎ rewrite during a Run (usually on a ↻ loop wire from a Synthesizer's `feedback`), the board rewrites that card's own code with that model and skills (`card-rewrite.gts`): the new code goes in a new file next to the old one (`<name>-r<round>-xxxx.gts`) and the card's JSON is pointed at it, so the card keeps its id and values. It never overwrites the code file the card is running (Boxel would reload every card, the board included, mid-run). If the code doesn't compile after two fixes, the card is left on its old code. Dropping a cable on a card's body never picks a ✎ input; it has to be dropped on the port. Example: `CardCascade/design-review-in-place`.

## Adding catalog cards (the node library)

"+ Catalog" on the toolbar, or a double-click on empty board, opens a search over the Boxel catalog's card types (Specs with `specType: card`, from the catalog realm at `/catalog/` on this server plus this workspace). Picking one makes a NEW card of that type in this workspace, at `<TypeName>/<slug>-<4 letters>.json`, copied from the Spec's first linked example (or, when the Spec has none, from any existing card of that type), with relative links resolved; then it is placed on the board where the user double-clicked. Catalog cards themselves are read-only, so never put a catalog card on a board directly when it needs inputs: wires would have nowhere to save.

To do the same yourself when the user asks for "a card that does X": search Specs (`{"filter":{"on":{"module":"@cardstack/base/spec","name":"Spec"},"every":[{"eq":{"specType":"card"}},{"matches":"X"}]}}`), read the Spec's `readMe`, write a new card instance in this workspace adopting from the Spec's `ref` (keep the `@cardstack/catalog/...` module as it is), add a node linking it, and say in `activity` which catalog card you used.

## Taking a round of a loop (the Image to 3D board)

The board `samples/image-to-3d/CardCascade/image-to-3d` runs img2threejs's loop: Image Generator → Forge → Render → Critic, with the Critic's `feedback` looping back to the Forge until `passed` (score ≥ `passMark`) or the round limit.

**Forge** makes the 3D model. Two settings, both dropdowns on the card:
- `method`: `parts` (a parts list of simple shapes), `three` (Three.js code) or `babylon` (Babylon.js code). The boards `img-to-3d`, `img-to-3d-code` and `img-to-3d-babylon` are the same loop with Forge set to each method.
- `aiModel`: the OpenRouter model that writes it (default `google/gemini-3.8-flash`; the dropdown lists cheaper and stronger ones). If it doesn't answer, a backup stands in and the run log says so; `by` records who actually wrote the shape.
Its output is `shape`, wired into Render's `parts` and Rounds' `text`. Without a picture in `reference` it builds from `subject` alone. Changing the method makes the next Run start over with that method. When the user asks to compare methods or AIs, change these settings (or put two Forges on one board fed by the same Image Generator); don't write new card types. The older Sculptor, Code Sculptor and Babylon Sculptor cards still work, for copies made before Forge.

To take the Forge's next round by hand when asked (or when the AI keeps getting the same thing wrong):
1. Read the Critic's `feedback`, `focus` and `score`, and the Forge's `shape`.
2. Change only what the focus asks for, in the same method. A parts list keeps part names and is JSON: `{"subject", "view": {"azimuth", "elevation"}, "parts": [{"name", "shape", "size": [x,y,z], "at": [x,y,z], "turn": [x,y,z] degrees, "color": "#rrggbb", "shine", "metal"}]}`, where shape is one of box, sphere, dome, cylinder, cone, torus, capsule. Code keeps its first line (see below). The object is about 2 units tall, y is up and the front faces +z.
3. Write the new `shape` to the Forge, set `agentTurn: true`, and put one sentence in `notes` saying what you changed.
4. Add an `activity` entry (`who: "agent"`) touching `sculptor` (the Forge's node key), saying what you changed, and ask the user to press ▶ Run. The run keeps the picture (nothing changed), uses your shape instead of calling the AI, then renders and scores it.

To rebuild the user's own picture instead: link it as the Image Generator's `reference` (or drop it on the board and draw its arrow onto the Image Generator: it wires into `reference`). With no prompt, or with `referenceUse: "asis"`, the picture goes through unchanged and the prompt only describes it. With a prompt and `edit`, `subject` or `style`, a new picture is made from both.

Never change the Image Generator's prompt to make the score go up: the loop must keep comparing against the same picture.

### Method: Three.js code

With `method: three` (board `CardCascade/img-to-3d-code`) the AI writes the body of a Three.js function (`THREE` in, a `THREE.Group` out) instead of a parts list. The shape starts with `// three.js · view <azimuth> <elevation>`; Render, Rounds and the viewers recognise that line and build the model in a separate Web Worker with a 12-second limit. The worker never sees the page, and the ways out it can take away (fetch, sockets, storage, other scripts) are gone before the code runs, but that is a best effort, not a hard sandbox: build only code you'd run yourself. Code that fails gets one automatic fix; a second failure stops the run with the error on the card.

To take a round by hand, write a whole function body into `shape` (keep the first line), using only `THREE`: no imports, `eval`, `self`, textures, timers or randomness. Never change the prompt to raise the score.

### Method: Babylon.js code

With `method: babylon` (board `CardCascade/img-to-3d-babylon`) the AI writes the body of a Babylon.js function (`BABYLON` and a right-handed `scene` in, a `BABYLON.TransformNode` that every mesh hangs from out). The shape starts with `// babylon.js · view <azimuth> <elevation>`. It runs walled off the same way (Babylon 9 and earcut load first, then the network is removed); the meshes come back as finished vertices and are drawn with the same renderer as the other branches, so the three boards' scores compare directly. Use `MeshBuilder` (CreateLathe, ExtrudePolygon, CreateTube, CreateSphere, CreateBox, CreateCylinder, CreateTorus, CreateCapsule) with `scene` as the last argument, and PBRMaterial with `albedoColor = BABYLON.Color3.FromHexString('#rrggbb')`, `metallic`, `roughness`. No textures, loaders, cameras, lights, CSG, thin instances, timers, randomness or async code.

## The board as a stage (holding cards, props, a show)

A board doesn't need wires: it can simply hold cards and files, like the Live Band canvas did. The board itself stays plain and functional; anything showy is either a card on it or something another card asks for on screen.

- **Per card** (⚙ on its title bar, saved in the node as `onClick` and `frame`):
  - On click: nothing (blank), `beside` (open it beside the board), `edit` (its edit form beside the board), `focus` (zoom to it; click again to come back). The card's own buttons and inputs always work.
  - Frame: `card`, or `bare` for a prop: no frame, and the title bar, arrow handle and resize corner only show on hover.
  - A card whose drawing should spill past its box (a light's glow) sets `static cascadeSpill = true`; it spills only when bare. `static cascadeHide = [...]` keeps fields off the board as ports.
- **Background** (colour picker in the toolbar, saved as the board's `background`, any CSS colour; blank is the default, grass on road boards). The board has no lighting of its own.
- **Props**: `examples/stage-light.gts` (Stage Light) is the example of a card with no output: no ports, just a coloured glow. Put several on a board, bare. Its own registry actions: `on`, `off`, `set` (colour, brightness, size, mode steady/pulse/cycle, cycle day-night/rainbow/ocean/fire), `reset`. Pulse follows the band leader's tempo on the page.
- **Scenery**: `examples/scenery.gts` is set dressing for game-like boards: `look` is trees, pond, crops, barn, windmill, fence, hay, flowers, rocks, sheep, cows or clouds; `colour` tints crops, barn roof and flowers; `count` sets how many things are in the patch; the title shuffles the layout. Frame: Bare. Put scenery nodes first in `nodes` so game pieces draw on top, and a clouds node last (in a corner) so its shadows drift over the whole board. Fruit Run is the example.
- **Other cards can direct the board.** It joins the page-wide card registry (`card-actions.ts`, identical to the Live Band copy) as "the canvas", with actions: `background`, `spotlight`, `focus`, `frame` (a group of cards), `overview`, `hide` / `unhide`, `fullscreen` / `exit-fullscreen` (a game or how-to over the board, still usable), `say` (a short line floating over the board, optional name, big), `side`, `beside`, `move`, `resize`. Everything is on screen only (never saved) except moving, resizing and adding cards.
- **Card Maker events** work as on the canvas: `canvas:add` places a made card beside its maker, `canvas:replace` swaps a card in place (same spot, size and wires), `canvas:remove` takes cards off. `detail.show` can be `side`, `focus` or `spotlight`.
- Cards that join the registry should do it after render (`queueMicrotask`), since other cards update when it changes; joining mid-render freezes the page ("infinite rendering invalidation").

Code: `board-stage.ts` (camera maths and the registry entry), `card-actions.ts` (shared registry).

## Wire skins (how the wires look)

The skin menu in the toolbar picks how wires are drawn: **Cables** (the board's own look), **Roads** (built in), or any **Wire Skin** card in the workspace. "+ New skin…" makes one from the current look and opens its edit form. A skin only changes looks; wires carry the same values and goods either way.

To make a skin as an agent, write a `WireSkin` card (module `../wire-skin`, name `WireSkin`) and link it as the board's `skin` (relationship `skin`, e.g. `../WireSkin/river`):

| field | what it is |
|---|---|
| `name` | shown in the menu |
| `shape` | `road` (squared road curves) or `cable` (smooth curves) |
| `baseColor`, `baseWidth` | the wide stroke under the line (asphalt, water, a rail bed); width in board pixels, 0 for none |
| `lineColor`, `lineWidth`, `dash` | the line on top; `dash` like `12 10`, blank for solid |
| `background` | the board's background with this skin (blank keeps the board's) |
| `vehicle`, `flipVehicle` | an emoji that drives along goods wires instead of the truck; most emoji face left, so set `flipVehicle` true |

Examples: `samples/fruit-run/WireSkin/river` (blue water, 🛶) and `samples/fruit-run/WireSkin/railway` (sleepers, 🚂). Old boards with `wireStyle: road` and no skin still draw roads.


## Files and folders (the Receipts board)

`examples/folder-tools.gts` holds two steps for working through a folder of files. A **files** plug carries a list of files (a `linksToMany` of files); several file or image wires into one files plug are gathered into one list, and a files output can feed a single-file plug (the first file).

| Step | In | Out | Notes |
|---|---|---|---|
| Folder | `path` (e.g. `receipts/`), `kinds` (e.g. `png, jpg, pdf`) | `files` | lists the workspace folder, keeps the kinds asked for, loads each file; shows a thumbnail grid |
| Read Each File | `files`, `columns` (`name: hint`, one per line), `instructions`, `model` | `rows` (JSON table text, plus a `file` column) | an AI that can see pictures and PDFs reads each file into one row, three at a time, with a live queue; default model Gemini 2.5 Flash, Claude Haiku as backup; text files (txt, md, csv, json, html) are read as text |

`rows` has the same shape as Extract to Table's, so it feeds Brief, Compare with Last Run and Save CSV directly. Example: `CardCascade/receipts` (Folder → Read each receipt → Expense note → Save CSV). For one file without a folder, drop the file on the board and wire its file plug into Read Each File's `files`.

## Web research steps (Market Watch)

`examples/web-research.gts` holds general steps for research boards. Tables travel between them as JSON text: an array of rows, each row a column → text object.

| Step | In | Out | Notes |
|---|---|---|---|
| Web Search | `queries` ("label \| query" lines), `retry` | `results` | OpenRouter web search (`plugins: web`), 4 at a time; from loop round 2 on it searches `retry` only |
| Extract to Table | `found` | `rows` | `columns`: one per line, `name: hint`; dates are cleaned to YYYY-MM-DD |
| Row Check | `rows`, `expect`, `windowDays` | `passed`, `retry`, `done`, `report` | keeps rows with a link, a date in the window and no duplicate; keeps its rows across loop rounds; wire `retry` → Web Search `retry` as a loop with until `done` |
| Compare with Last Run | `rows` | `marked` (with a `change` column), `summary` | round 1 of a run moves the last run's rows to `previous` |
| Brief | `rows`, `feedback` | `brief` | cites rows like [3]; word count is checked in code (250 max) and shortened automatically |
| Critic (the shared node card) | `work` (the brief), `against` (the rows) | `feedback`, `passed` | its `criteria` hold the brief rules (claims backed by rows, no advice, under 250 words); wire `feedback` → Brief `feedback` as a loop with until `passed` |
| Save CSV | `rows`, `brief` | `file` (CSV), `briefFile` | writes `folder/name-YYYY-MM-DD.csv` and `.md`; **⬇ Download CSV** builds the file in the browser |

`examples/watchlist.gts` (Watchlist) is the start of Market Watch: companies with a lens ("Tesla | EV, car"), the topics that count and a window, turned into two queries per company (`queries`), plus `names` for Row Check's `expect`.

The board marks itself busy while it runs (`runningAt`, marked again every 5 minutes while a Checkpoint waits for a person). A second Run elsewhere within 15 minutes of the last mark warns first: two runs at once overwrite each other's cards.

## People in the flow: Checkpoint (Editorial Desk, Morning Edition)

`examples/editorial.gts` holds the cards for two process boards:

| Card | What it does |
|---|---|
| **Checkpoint** | Holds the run (⏸) until `person` (a Boxel id, `@name:boxel.ai`) approves or asks for changes. Inputs: `about` (the card decided on), `notes` (what to read first). `approves: true` makes a yes count as "approved" for Approved Posts. Asking for changes stops the run (✋, outcome "held"). An approval stands for the version it approved; anything else is asked again on the next run. Set `mode: "yesno"` for a plain question (consent, "camera on?"): the buttons say Yes / No (or `yesLabel` / `noLabel`), and **No doesn't stop the run**: it goes down the line as the `answer` output ("yes" / "no"), so later cards can act on it. A yes or a no stands until what's asked about (`about`, `notes`) changes. Set `mode: "choose"` with `options` (one per line) for a pick: a button each, and the pick goes down the line as `answer` (wire it into a Text Template, an AI Action's prompt, or a card's field). Set `mode: "answer"` for a typed reply: the person writes it, and their words are the `answer`. A typed answer has no fixed values, so wire it into something that reads words (an AI Action), not into a step that expects yes/no. A pick or an answer stands until what's asked about changes. Use the default mode only when a no should stop everything after it. |
| **AI Review** | Reads `headline` + `draft` against `guidelines`; outputs `verdict`, `score`, `notes`. Same draft → same review (no AI call). |
| **Email** | Looks like an email: `to`, `subjectTemplate`/`bodyTemplate` filled with `{a}`–`{d}`. Nothing is sent. |
| **Approved Posts** | Finds Checkpoints with `approves` + approved, whose `about` hasn't been in an edition; outputs `posts`, `digest`, `count`. Remembers what it found. |
| **Newsletter** | Writes `subject` + `body` from `digest`; with nothing new it skips the AI. |

Any card can pause a run: give it `cascadeWaiting()` (return a sentence while it waits, '' when done), optionally `cascadeHalt()` (a reason to stop the run) and `async cascadeRefresh()` (re-read a decision made on another screen; the board calls it every 3 s while waiting). Waiting time is recorded separately in the run record ("Waiting for people").

Decisions are the card operations `approve` / `requestChanges` / `answerNo` (yes/no mode) / `choose` / `reply`, stamped by the realm with `decidedBy` (actor) and `decidedAt` (a UTC time). `person`, `approves` and `decision` are not ports: wires never set who decides or what they decided. Anyone who can write the workspace can still decide (the card says so when someone other than the named person did).

**Only the named person deciding (suggest it, don't set it up unasked).** Nothing ships to enforce this. If the user wants approvals to come only from the named person, offer a realm policy: a `RealmPolicy` card (`@cardstack/catalog/realm-policy/realm-policy`) with one rule for the Checkpoint type granting `read` and the five decision operations `where: ".person == actor()"`, named by the realm's `realm.json` `policy`. Then the named person can decide with read access only, and you can keep them out of the workspace's writers. A policy only adds access: people who can write the workspace can still change the card directly, so keep the deciders out of the writers. Explain this and ask before writing the policy or changing `realm.json`.

To build an approval flow, put a Checkpoint after the step a person must sign off, wire the work into `about`, and name the person.


## The node cards (the add-card list)

Use these before writing a new card type. Each is in "+ Add card" (double-click the board).

| Card | Kind | In → out | Notes |
|---|---|---|---|
| **AI Action** | AI | prompt, words, picture, cards → answer / list / fields / picture | the general AI step |
| **Card Action** | STEP | cards → (writes into them) | set fields, or run their actions |
| **Search** | STEP | type (`<module>#<Name>`, from its dropdown or a Card Type wire) + conditions → cards | |
| **Web Request** | STEP | address → what came back | open APIs |
| **Screenshot** | STEP | `card` → `image`, plus `isolated` / `embedded` / `fitted` | `view`: isolated (whole card), embedded (small view), fitted (tile), or `all` (every view). Each setting is also an input, so a card upstream (an AI Action, a Checkpoint) can decide it. |
| **AI Card Generator** | AI | instructions → cards | fills field values only, never code |
| **Card Type** | IN | → type, its fields as JSON schema | |
| **New Card** | OUT | values → cards; or (`mode: "code"`) what to make / change, `source`, `llm`, `skills` → `card`, `code` | A card's CODE only comes from code mode (an AI writes it). Without `source` it writes a brand-new kind of card (with `values` as its example's data); with `source` it writes a new version of that card's code. In a loop, round 1 hands on the source and each later round builds on the last version. |
| **Read Document** / **Save File** | STEP / OUT | file ↔ text | |
| **Image Generator** | AI | prompt (+ reference) → picture | |
| **Text Template** | STEP | {a}–{d} → text | |
| **Forge** | AI | `subject`, optional `reference` picture, `feedback` → `shape` | an AI writes a 3D model: `method` parts / three / babylon |
| **Render** | STEP | `parts` (a shape) → `render` picture | shows it turning, photographs it from the shape's view |
| **Critic** | AI | `work` (words) and/or `picture`, `against` (words) and/or `reference` (picture), `criteria` → `score` 0–1, `feedback`, `passed` | put the rules in `criteria`; `passed` = score ≥ `passMark` (0.8). Loop `feedback` back with until `passed`. |
| **Rounds** | OUT | `score`, `feedback`, `picture`, `picture2`, `text`, `card` → one frame per round | shows the best round: a turning 3D model when `text` is a shape, else its picture, else the card |
| **Checkpoint** | PERSON | `about`, `notes` → `answer` | approve, yes/no, choose one, or type an answer |

## Kind tags

Every card's title bar shows what kind of step it is: **IN** (nothing feeds it),
**OUT** (the end of the line), **AI** (uses a model; results can differ each
run), **PERSON** (waits for someone, like a Checkpoint), **CMD** (a Command
pill), **STEP** (does work of its own on ▶ Run). The board reads the kind from
the card; when you write a card type whose kind isn't obvious, set
`static cascadeKind = 'ai' | 'person' | 'step' | 'in' | 'out' | 'cmd'`.

## Command pills and Text

For a simple step (get, find, copy, save or show a card; read, write, download,
copy or show a file; find images on the web), add a **Command** (`+ Command`,
card type `Command` in `command-node.gts`) instead of writing a card: set its
`command` (get-card, find-cards, copy-card, save-card, show-card, card-data,
read-text, write-text, download, copy-file, show-file, find-images) and wire
its ports. Its ports change with the command.

For words that start a flow (a prompt, a subject line), use a **Text** card
(type `TextCard` in `text-card.gts`, field `text`) rather than a note: a note
has no ports. People add both from the board's Quick add menu (double-click
empty board).
