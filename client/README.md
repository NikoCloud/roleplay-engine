# The app

One Flutter app for Windows and Android. Engine code goes in `../packages/engine`, which never imports Flutter.

```
flutter run -d windows
flutter analyze
flutter test
```

Windows 600 wide or more get a side rail. Narrower ones get the phone layout, so making the window narrow shows how the phone will look.

## What it does now

- **Models:** any server that speaks the OpenAI format, on your own network or online. Several can be saved, and each chat can pick its own.
- **Characters:** cards from files or links (PNG, JSON, saves), every card field to edit, lorebooks, and a sheet the model sorts out from the card.
- **Chats:** speech, actions, thoughts and directions, rerolls, edits, undo, copies, pictures and documents, and translation.
- **Memory:** what characters remember, who they are with, and saves that carry a story to another device.
- **Tuning:** presets, text rules, quick buttons, themes and reply settings. Everything has a default, so none of it is needed to start.
- **Your data:** it stays on your device. A backup is one file, without the keys of your models.

In any message, opening, lorebook or preset, these are filled in: `{{user}}`, `{{char}}`, `{{roll:2d6+1}}`, `{{random:a,b}}`, `{{pick:a,b}}`, `{{date}}`, `{{time}}`, `{{weekday}}`, `{{isodate}}`, `{{newline}}` and `{{// a note}}`. Dice in a message are thrown once and stay as they fell.
