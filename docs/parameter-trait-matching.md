# Parameter and trait matching

**Status:** first draft. These mappings are starting guesses and need playtesting.

## Stage 1: card text → traits

Match each card to the 12 traits from `design.md` and assign **low**, **medium**, **high**, or **not stated**.

| Plain trait | Psychological name | What it changes |
| --- | --- | --- |
| Trusts easily | Propensity to trust | How much proof they need before opening up |
| Comfortable being close | Attachment avoidance | Whether closeness feels good or makes them pull away |
| Afraid of losing people | Attachment anxiety | How they read silence, distance and rivals |
| Plays fair | Honesty-humility | Cheating, lying, using people |
| Scares and worries easily | Emotionality | How strongly threats hit and how long they last |
| Outgoing | Extraversion | Who talks first, and how much energy people give them |
| Forgiving | Agreeableness | How fast anger fades, and whether grudges form |
| Disciplined | Conscientiousness | Impulses, promises and following through |
| Curious | Openness | New ideas, risks and unusual requests |
| Loyal | Benevolence value | What they would give up for their people |
| Ambitious | Achievement value | What they would give up to get ahead |
| Physical pace, adults only | Sociosexuality | How much closeness they need before intimacy |

Matching rules:

- Search `personality`, `description`, `creator_notes`, `scenario`, `first_mes`, `mes_example`, and `tags`.
- Label evidence as `stated`, `inferred`, `guessed`, or `not stated`.
- If card text conflicts, flag the conflict; do not silently pick one.
- Split multi-character cards per character where possible.
- Do not censor, rank, or special-case cards by age, NSFW/NSFL status, or format version.

## Stage 2: traits → model sampling parameters

**Principle:** traits mainly change the brief and state transitions. Sampling parameters only handle variation and consistency. They are not a complete personality dial.

Base parameters:

```text
temperature = 1.0
top_p = 1.0
top_k = 0
min_p = 0.005
repetition_penalty = 1.0
max_tokens = 2048
reasoning_effort = low
```

First-draft deltas by trait level:

```text
high:   temperature +0.10, top_p +0.05, repetition_penalty +0.03
medium: temperature +0.05, top_p +0.025, repetition_penalty +0.015
low:    temperature -0.05, top_p -0.025, repetition_penalty -0.015
not stated: no delta
```

Which traits move which parameters:

| Trait | Parameter effect |
| --- | --- |
| Curious / Openness | temperature, top_p |
| Outgoing / Extraversion | temperature, top_p |
| Forgiving / Agreeableness | temperature, small |
| Ambitious / Achievement value | temperature, small |
| Disciplined / Conscientiousness | repetition_penalty |
| Plays fair / Honesty-humility | repetition_penalty |
| Loyal / Benevolence value | repetition_penalty, small |
| All other traits | brief only; no sampling change |

Clamps:

```text
temperature: 0.7 to 1.3
top_p: 0.8 to 1.0
repetition_penalty: 1.0 to 1.1
```

## Test plan

1. Run the matcher on the nine supplied cards and inspect every trait and parameter result.
2. Check that every card gets the same treatment and that missing evidence stays `not stated`.
3. Playtest the same prompt across low/medium/high trait levels and compare replies.
4. If sampling changes do not reliably change behavior, move that trait fully into the brief and remove its parameter delta.
