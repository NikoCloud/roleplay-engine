# Roleplay Engine

**Status:** the app works on Windows and Android, with chat, memories and saves. The deeper parts of the design, such as places, story time and feelings, are still theory until they are built and tested. [What the app does now](client/README.md)

## Core rule

**The engine tells the character the truth about their situation. The model decides what they do with it.**

Code owns the world state and the change log. The model writes dialogue and behavior, including the unexpected.

## What we know we need

- **World state in code:** places, movement, items, clothing, objects, story time and a log of every change.
- **Per-character mind:** attention, memory, feelings, relationships and voice. Memory fades by **story time**, not the real clock.
- **A short brief:** only what the character currently knows. The original card is not resent on every turn.
- **Four input parts:** Speech, Action, Thought and Direction. Thoughts stay out of the character model until the story reveals them.
- **Portable characters:** card import and V3 Plus export, with traits and engine settings traveling in the card while playthrough data stays private.
- **Small-model target:** code keeps the structure; the model names events and writes replies. Up to three model calls per turn is the current design target.
- **Undo and regeneration:** movement, items, feelings and clock changes can be reversed.

## First milestone

**From opening the app to a character's first message in under a minute**, when a model is already running. Connect one model, and the AI helps with the rest of the setup.

## First build order

After the first milestone:

1. Write the first 12 traits and examples.
2. Test the card importer on detailed, sparse and messy cards.
3. Build places and movement: car, lobby and theater.
4. Build the story clock: travel, activities and skipping ahead.
5. Build memory: attention, fading and cues.
6. Build the V3 Plus exporter and test a clean round trip.

## First proofs

- The places test compares chat history only, history plus an ASCII map, history plus plain facts, and history plus both.
- The memory test uses the ring scene: one character remembers the moment and the other does not, without either prompt saying how to feel.
- Small models are the target, not an afterthought.

## Documents

- [Full design](docs/design.md)
- [Market research](docs/market-research.md)
- [Card importer spec](docs/importer-spec.md)
- [Parameter and trait matching](docs/parameter-trait-matching.md)

## Where things live

- `client/`: the app, in Flutter, for Windows and Android
- `packages/engine/`: the engine, in plain Dart
- `app/`: the older chat test page
- `tavo-plugin/`: the older Tavo draft

## Chat test app

Run the stdlib Python server from the repo root:

```bash
python app/server.py
```

Open `http://127.0.0.1:8765/`. On CachyOS, use `HOST=0.0.0.0 python3 app/server.py` and open the box’s tailnet URL on port `8765`. The app includes card import metadata, trait/evidence display, mock replies, and live chat through Radiance. Responses are capped at **2048 tokens**; each assistant reply has a **Reroll** button that regenerates that turn in place with a new seed, preserving later turns. The **Parameters** tab shows every parameter, including unset ones; blank values are omitted from the API request and saved settings live in `app/settings.json`.

## Tavo starting point

Tavo 1.17.1170.0 is installed on Windows. The first-draft plugin pack is in `tavo-plugin/`, packaged as `roleplay-engine.tpg`. Install it in Tavo via **More → Plugins → Install**, then enable **Advanced Rendering**. See `tavo-plugin/README.md` for details.
