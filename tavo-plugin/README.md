# Roleplay Engine Tavo plugin

First-draft Tavo plugin pack for using Tavo as the roleplay-engine starting point.

## Contents

- `manifest.json` — plugin manifest (`.tpg` specVersion 1).
- `entry.js` — sidebar action to open the parameters panel.
- `ui/parameters.html` — editable parameters panel; blank means not set.
- `ui/reroll.html` — per-character-message reroll button; saves a new variant on that message floor.

## Install

1. Zip the folder contents and rename the zip to `.tpg`.
2. In Tavo: **More → Plugins → Install** and select the `.tpg` file.
3. Enable **Advanced Rendering** in the chat.
4. Open the **Parameters** sidebar action or expand the Parameters panel at the bottom of the chat.

## Notes

- The parameters panel currently stores values in `tavo.variable` under `roleplay.parameters`.
- The reroll button builds the prompt from messages before that turn, calls `tavo.text.generate`, and saves the result with `tavo.message.variant.create`.
- This is a first draft; validate the manifest and test in Tavo 1.17+.
