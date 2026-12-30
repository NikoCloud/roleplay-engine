# Card importer specification

**Status:** draft. Every card is treated equally.

## Non-negotiable principles

- **No censorship, ranking, or preferential filtering of cards.**
- The same importer, trait extraction, evidence labels and play rules apply to every card.
- Age, NSFW, NSFL, non-consensual and other content are stored as metadata and safety locks, not as reasons to exclude or rank a card.
- A card is never favored because its traits are easier to infer or its content is more explicit.

## Normalization

- Accept V2 and V3 cards and normalize them into one common schema.
- Handle V3 top-level fields and their duplicated `data` fields without double-counting.
- Split multi-character cards into separate per-character records while preserving relationships.

## Evidence labels

Every imported value carries one of:

- `stated` — explicit in the card, with a quote or field reference.
- `inferred` — suggested by behavior, tags, examples or creator notes.
- `guessed` — a default the user can change.
- `not stated` — the card is silent; do not force a value.

## Extraction order

1. Age and content metadata.
2. Fixed, open and blank facts.
3. Traits and values.
4. Voice and slang.
5. Scenario and greetings.
6. Lorebook references and model instructions.
7. Original card retained for export.

## Common output schema

```text
card_id, character_id, spec, age, content_metadata,
facts, traits, values, voice, scenario, greetings,
lorebook_refs, instructions, evidence, original_card
```

The original card is kept for exporting and starting over. The play brief is built from the normalized records, not by resending the whole card every turn.
