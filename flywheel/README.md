# Flywheel

A dashboard for planning a launch on X: research what people are talking about, keep a playbook of what works, and move drafts to approval. **Nothing here posts to X.** A person approves every draft and posts it by hand.

Open `FlywheelApp/home` and work top to bottom:

- **Today**: drafts waiting for you, questions from agents, deliveries to read, ideas to decide.
- **Pulse**: what X is arguing about in your field, over four horizons. Every dot is a sampled post.
- **Research**: ask a question in one line. An agent scopes it into queries and a call budget, a research agent fetches read-only, and the read comes back as an Interpretation.
- **Plan**: every draft by account and day, to launch.
- **Ideas**, **Playbook**, **Network**, **Channels**: things worth changing, the techniques you post by, the accounts and creators you work with, and where you may post.

## Layout

| Path | Holds |
|---|---|
| `app.gts` | The `FlywheelApp` card and the operations that create cards from it |
| `research.gts`, `plan.gts`, `playbook.gts`, `network.gts`, `craft.gts`, `launch.gts`, `channels.gts`, `todo.gts` | The card types |
| `sections/` | One component per section of the app |
| `kit/` | Shared components and helpers; `kit/plot/` is a vendored Observable Plot bundle with its licences |
| `tools/fw.mjs` | A command line for agents, with its test beside it |
| `FlywheelApp/`, `Conversation/`, `PostSample/` and the other card folders | Sample data. Every post, person and number in it is invented |

## Sample data

The cards beside the code are an invented campaign, so the app has something to show. Replace `FlywheelApp/home` with your campaign, your launch date and your targets, and delete the rest as your own research arrives.

Some copy in the app is written for the Boxel team's own accounts (voice presets in `sections/compose.gts`, notes in `sections/playbooks.gts`, figures in `sections/media-evidence.ts`). Change it to yours.

## Agents: `fw`

Every write is a card operation, the same one the app's buttons call, so the realm checks an agent's write the same way as a person's. `tools/fw.mjs` wraps those operations:

```sh
npm i -g @cardstack/boxel-cli     # once; then `boxel profile add` to sign in
node fw.mjs help --realm <url of the folder that holds FlywheelApp/home>
node fw.mjs status --realm <url>  # what is waiting, and for whom
```

`--realm` is the app's folder, not always the realm itself: an installed listing sits in a folder of its own inside your realm, and `fw` finds the realm's root from there. The cards that operations create land at that root, so `fw` prints them by their full URL; pass it back as it is.

`FW_REALM` works in place of `--realm`. `--code` / `FW_CODE` names the folder that holds the card definitions when it is not the same one.

Installing the listing copies the card definitions and the sample cards. It does not copy `fw.mjs`; take it from this folder.

### What an agent may do

`fw` sends the operations an agent needs and refuses the rest: approving, sending back, dropping or recording a post, deciding ideas, planning the week, and raw updates and deletes. **That is a guard against mistakes, not a security boundary.** Whoever can write the realm can call any operation without `fw`, and an approval is recorded under whichever account made it.

To enforce the split, give the agent its own account, let it read the realm but not write it, and link a realm policy that grants that account only the operations `fw` lists under `fw help`. A policy does not limit accounts that can write the realm, so an agent signed in as you can always approve as you. Flywheel does not ship a policy.
