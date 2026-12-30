# Roleplay engine market research

Dec 29, 2026 · @John Rosado

## Does this already exist?

**Most of the pieces exist. I didn’t find them combined into something a person can simply open and roleplay with.**

- **The main idea is taken.** Several projects already let code run the world while the model only acts and writes.
- **The closest engine is SimToProse.** It has perception, memory, feelings, a story clock and small prompts, but it’s built to write novels, not to chat.
- **The closest memory system is MemPalace**, a SillyTavern extension where each character remembers different things.
- **The gap is putting it together:** card import, playable chat, one story clock and personality that changes memory, working on small models.

So this is less of an invention than it felt like, and more of a product nobody has finished.

## Your ideas against what exists

| Your idea | Already out there? | Best example | What’s missing |
| --- | --- | --- | --- |
| Code runs the world, model writes | Yes | [SimToProse](https://github.com/amatayomosley-web/SimToProse), [Role-Play-Engine](https://github.com/Ocisly14/Role-Play-Engine) | Neither is a simple chat app |
| 2D map and movement | Yes | [Silly Map](https://github.com/Jeka201216/Silly-Map) has grids, rooms and pathfinding | I saw no sight or hearing rules in its code |
| Clothes, items, mood trackers | Yes, many | [Chronicle](https://github.com/Myrkr146/chronicle-sillytavern), [RPG Companion](https://github.com/SpicyMarinara/rpg-companion-sillytavern) | The model still decides most values |
| Each character remembers differently | Yes | [MemPalace](https://github.com/ShinRalexis/Silly-Tavern-MemPalace-Extension) | Its fading is set by memory type, not personality |
| Personality changes memory itself | In research | [PersMem](https://arxiv.org/abs/2609.34372) | I found no public code |
| Who knows what, and false beliefs | Yes | [Smart Memory](https://github.com/senjinthedragon/Smart-Memory) | Off by default on small local setups |
| Story clock and skipping ahead | Yes | [Talemate](https://github.com/vegu-ai/talemate), SimToProse | Rarely tied to forgetting in a chat app |
| Live companion that texts first | Yes | Nomi, Kindroid | Closed and hosted |
| Card fills in the engine’s settings | Barely | MemPalace reads a card and lists 5 to 7 things the character notices | No full trait import found |
| ADHD or time blindness through context | Not found |  |  |
| Tuned engine settings that travel in a card | Not found |  |  |

## The three to study

### SimToProse: closest engine

Its rule is almost word for word yours: the engine computes every value, and the model acts, judges and writes. Prompts get direction, never numbers.

- **Has:** perception limits, per-character memory, fading, bonds, wounds and a story clock measured in minutes.
- **Prompt size:** about 2,200 tokens per character turn, by its own measurement.
- **Stops at:** it directs characters for a novel. Its README says no real book has been finished with it yet, and false beliefs aren’t built.
- **License:** Apache 2.0, so you can reuse parts with credit.

### MemPalace: closest memory

It scores each memory by similarity, how much it matters to that character, freshness and how often it’s recalled. The same scene can weigh 0.2 for one character and 0.9 for another.

- **Has:** repeated thoughts that become lasting traits, which is a form of character drift.
- **Stops at:** fading runs in days, and the code I read uses the real clock. That’s LME’s old problem.
- **License:** MIT.

### Role-Play-Engine: closest world

One tick is one minute in the world. Characters never see the raw state, only a paragraph of what they can perceive.

- **Has:** movement along connected places, weather, vehicles as places, and memories written by the characters.
- **Stops at:** it’s a simulation you control and watch, and its setup asks for a cloud model key and PostgreSQL.
- **License:** MIT.

## The three apps Niko already uses

### OOC: it sells a premise

[OOC](https://www.itechguides.com/ooc-interactive-stories-how-play-credits-and-event-rewards-work/) comes from the team behind the Korean company Wrtn. Players enter a story world, and creators build its rules.

| Creators can set | How it works |
| --- | --- |
| Up to 7 stats per starting setup | Plain-language rules say when each one rises or falls |
| Low, middle and high levels | The story can branch on a stat |
| Up to 10 endings | Each can have conditions |
| Keyword Book | Facts appear when a keyword comes up |

- **The key difference:** guides describe the [AI deciding](https://sekin.in/ooc-playable-anime-explained-interactive-stories-credits-and-event-rewards/) when stats change and endings trigger. In your engine, the model names the event and code sets the value.
- **Known weak spot:** a [competitor’s review](https://www.isekaizero.ai/blog/ooc-review) cites players saying it forgets details in long sessions.
- **Creator pay:** one [guide](https://vgkami.com/how-to-play-ooc-stories-and-claim-the-event-rewards/) reports $200 plus 5% of paid credits for a story bought as an Original. Check OOC’s own terms before relying on it.
- **Idea to borrow later:** premise packs, with a goal, a deadline and world rules. The story clock and map can already enforce most of that, and the characters stay unscripted.

### Tavo: possibly the place to build it

[Tavo](https://play.google.com/store/apps/details?id=app.bitbear.tav) is a mobile roleplay app that reads V1, V2 and V3 cards, including `.charx`. It also has a [plugin system](https://docs.tavoai.dev/en/guides/plugin-development/) that lines up with this design.

| The engine needs | Tavo offers plugins |
| --- | --- |
| Pre-turn step | `generation:prepare`, which runs before each reply and can add hidden context |
| Post-turn step | `generation:success`, which can edit the reply before it’s saved |
| State that persists | Variables saved with each chat |
| Tiny multiple-choice questions | A decision tool for yes/no, choice and rating questions |
| Memory search | Local vector collections and embeddings |
| Undo | Events when messages are edited or deleted |

**Already on its [plugin hub](https://hub.tavoai.dev/?lang=en-US):**

- **Summaryception:** layered memory with a story clock. It hides old messages from the model, so controlled forgetting looks possible.
- **Raven Favor System:** favor, trust and desire, with code enforcing limits and cooling over time.
- **PUSYA SOCIAL:** a phone inside the story, where characters text first and get jealous.
- **Relationship Tracker:** affection, desire and trust for each character.

I didn’t see a plugin that combines places, per-character memory and personality through context. I read the first page of the hub, not every plugin.

**Limits:** Tavo is closed source, the post-reply hook allows five seconds, and whether plugins run while a chat is closed isn’t documented. Removing older messages directly from a request isn’t documented either, so test hiding them first.

### Chatbox: a general AI chat app

[Chatbox](https://github.com/chatboxai/chatbox) connects to many models and stores data on the device. I found no character card, lorebook or roleplay memory code in its public version. It’s useful for talking to models, but it isn’t a base for this engine.

## Walls other people already hit

### Maps: send the grid and the facts

A [2026 study](https://arxiv.org/html/2604.14641v1) tested spatial questions using a text description, an ASCII map, or both. Both together won for every standard model it tested.

| Model | Text only | ASCII only | Both |
| --- | --- | --- | --- |
| Qwen2.5-7B | 42.0% | 39.9% | 55.5% |
| Qwen3-30B-A3B | 75.0% | 83.2% | 83.7% |
| Llama-3-70B | 71.7% | 75.3% | 78.4% |
| GPT-4.1 | 85.8% | 90.1% | 92.8% |

- **The smallest model gained the most from having both.**
- **Never let the model draw the map.** Drawing first made the standard models worse. Code should draw it.
- **It isn’t a perfect match.** Their text needed working out, while your facts arrive already solved, so your own test still matters.

### Small models: ask tiny questions

Chronicle’s author found that small models mangle one big block of structured data. It asks for one value at a time, and code keeps the structure. The author says this works on models around 20B, so a 4B still needs testing.

### Post-turn: maybe skip the extra call

SimToProse has the character’s own reply include short event tags, so nothing has to guess afterward what happened. That could remove one model call per turn.

### Fading: one formula for everything

SimToProse uses a single rule for memories, bonds, wounds and moods:

```latex
value = rest + (value - rest) \times retention^{elapsed}
```

Only the resting point, the speed and the clock change.

### Live mode: back off when ignored

[Nomi and Kindroid](https://mysoftly.ai/guides/what-happens-when-you-stop-talking-to-your-ai-companion) wait longer after each unanswered message and support quiet hours at night. You can copy that for the app while the character stays as dramatic as she likes.

### Phones: watch the number of calls

[GARP](https://arxiv.org/html/2611.11064v1) runs characters with moods, personality and forgetting on a 3B model, but reports about 13 seconds per generation on a consumer GPU. Fewer calls matter more than clever ones.

## What to do with this

### Where you can stand out

1. **Setup in one step.** Every close project needs manual authoring, a server or several extensions.
2. **Personality as context, not labels.** PersMem supports the idea, but its gain was modest: 6.7 points over picking memories evenly. It has to be felt in play, not just claimed.
3. **Proof on small models.** I found no roleplay project that publishes how much its engine closes the gap between small and large models.
4. **Portable, tuned characters** through V3 Plus.

### Changes to the design

- Give the model a small map and plain facts together.
- Replace the post-turn data block with tiny questions, and test event tags inside the reply.
- Use one fading formula everywhere.
- Start from existing parts for maps and memory instead of a blank page.

### First step

Before building, spend an evening in SillyTavern with MemPalace, Silly Map and Chronicle running together. If that already feels close, build an extension that connects them. If it feels clumsy, you’ll know exactly what your engine has to fix.

**The faster route may be Tavo.** A small plugin could test one idea on a phone, without building a chat app first. Start with places: track where everyone is, then add those facts before each reply.

### Watch the licenses

- **Easier to reuse:** SimToProse (Apache 2.0), and MemPalace, Role-Play-Engine and [Covel](https://github.com/ackness/covel) (MIT). Keep their notices.
- **Share-alike:** Chronicle, Smart Memory, RPG Companion and Talemate use AGPL. If you ship or host something built on their code, you generally have to share your source too.

## What I checked and what I couldn’t

I read the public code or docs of SimToProse, Role-Play-Engine, MemPalace, Silly Map, Chronicle, Smart Memory, RPG Companion, [Horae](https://github.com/SenriYuki/SillyTavern-Horae) and Talemate. I didn’t run any of them, so claims about how well they work are their authors’.

- **One name I couldn’t match:** Boxstead. It may be spelled differently.
- **SillyTavern’s own drift feature:** I searched its current code and found no built-in feature that tracks fear, intimidation or relationship points. Numbers like that most likely come from a card, a preset or an extension.
- **RisuAI and Agnai:** I only read [comparisons](https://www.promptquorum.com/power-local-llm/sillytavern-vs-agnai-vs-risuai-roleplay). They describe lorebooks and memory, not a world or psychology engine.
- **Backyard AI:** sources disagree. [One review](https://www.promptquorum.com/local-llms/sillytavern-review) says it has shut down.
- **[RolePlay Master](https://lmstudio.ai/hydropix/roleplay-master)** for LM Studio is worth a look. Its file list includes folders for psyche, time and knowledge, but I couldn’t open the code.
- **PersMem:** I read the summary, not the full paper.
- **Nomi and Kindroid:** details come from a third-party guide.
- “Not found” means I didn’t find it in one round of research, not that it doesn’t exist.
