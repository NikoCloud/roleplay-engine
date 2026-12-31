# Roleplay engine design

Dec 29, 2026 · @John Rosado

> **Everything here is theory.** None of it has been built or tested yet. Every idea, suggestion, rule, number and threshold in this document is a starting guess, even where it’s worded as a rule. All of it can change or be dropped once there’s code, real use and data from experiments.

## Start here

**The engine tells the character the truth about their situation. The model decides what they do with it.**

That means code keeps track of places, objects, memories and feelings, so even a 4B model on a phone can play a consistent character.

**Next step:** pick three character cards you know well: one detailed, one sparse, one messy. They’re the test material for the trait list and the card importer.

Three rules hold everywhere in this design:

1. **Personality comes from what reaches the model**, never from a label like “has ADHD” in the prompt.
2. **The model names what happened, and code sets the numbers.**
3. **Nothing is scripted.** Prepared material is props the character can use or ignore.

## The whole system on one page

**Everything meets in one story file, and the model only sees the brief**

```mermaid
flowchart TD
  S["Setup, once per character: card importer, V3 Plus exporter, traits and connectors, map and item makers"] --> F
  W["World, facts: places and movement, items and clothing, close contact, passing time"] <--> F
  M["Mind, per character: attention, memory, feelings and people, voice and slang"] <--> F
  F[("Story file, SQLite: every fact, plus a log of every change")] --> B["Short brief: only what they know now"]
  B --> R["Model writes the reply"] --> C["Code checks and saves what changed"] --> F
```

Each system reads from and writes to the story file, so you can build or replace one without touching the others.

### What works together

- **Memory + feelings:** emotion decides what sticks, and what sticks changes how they feel.
- **Attention + memory:** something they never noticed can’t be remembered.
- **Places + items:** a ring stays in the drawer even if its owner forgot it.
- **Traits + everything in Mind:** connectors turn one trait into several small effects.

### What stays separate

- **Places and close contact:** code can calculate distance, but the meaning of a touch depends on context.
- **What’s true and what a character believes:** the engine keeps both.
- **The character card and your playthrough:** cards get shared, and your memories and chat don’t.

## What’s mapped and what isn’t

Five parts are ready to build, nine need more detail, and three are still open. “Mapped” means designed, not built. Change the state here as you go.

| Part | State | What still needs an answer |
| --- | --- | --- |
| Turn loop | Mapped | Nothing blocking |
| Places and movement | Mapped | Whether facts plus a small map beat facts alone on your models |
| Story file | Mapped | Nothing blocking |
| Card importer | Mapped | Needs the trait list first |
| V3 Plus exporter | Mapped | Needs the platform’s name before cards go public |
| Traits and connectors | Half-mapped | The first 12 traits and what each one affects |
| Attention | Half-mapped | How interest decides what gets noticed |
| Memory | Half-mapped | How fast things fade, found by experiment |
| Feelings and people | Half-mapped | Which feelings to track, and how quickly they settle |
| Voice and slang | Half-mapped | How many words to offer per turn |
| Items and clothing | Half-mapped | How much detail is worth tracking |
| Map and item makers | Half-mapped | How a model drafts a place that code can check |
| Skill checks | Half-mapped | When to roll, and what a failed roll tells the character |
| Close contact | Open | Its own design, after places work |
| Passing time | Half-mapped | How long common activities take, and how fast each feeling settles |
| Several characters at once | Open | Turn-taking and life off screen |
| Chat app | Half-mapped | Our own Flutter app. The look, and which platforms come first |
| AI-led setup | Half-mapped | How small a model can run it, and what the guide is like |
| Character background | Mapped | Whether text stays readable on every kind of art |

These parts were designed later, and the system map above doesn’t show them yet:

| Part | State | What still needs an answer |
| --- | --- | --- |
| Traits, values and trust | Half-mapped | A first draft exists. Do the 12 traits describe real cards well? |
| Modifiers (tired, drunk, threatened) | Half-mapped | How the engine notices when one starts |
| Earned closeness | Half-mapped | How fast trust moves |
| Fixed, open and blank facts, plus forms | Half-mapped | What triggers a form, and who remembers it |
| The four parts of a turn | Mapped | Whether colors change on the right word when dictating |
| Thought record | Half-mapped | Whether a small model can read thoughts well |
| Hiding the wait | Half-mapped | The right typing time and streaming speed |
| Reaching outside the story | Open | Not part of the first version |

**Known conflict:** some rules say a bad reply is regenerated, but streaming shows the text while it’s being written. One idea to try is checking each sentence before the screen gets to it, since the model should be ahead of the screen.

## The app: getting started

**Connect one model, and the app stops being a settings screen and starts being a conversation.**

An AI app shouldn't need another AI, or a guide, to set it up. The app should be light, stay out of the way and feel polished before the deeper engine features are added.

### First milestone

**From opening the app to a character's first message in under a minute**, when a model is already running. This is a target to test, not a promise.

### How setup goes

1. **One screen without AI.** The app looks for a model server on the device or the local network. If it finds none, the user pastes an address or a key. The app works out the type, tests it and moves on.
2. **A guide character says hello in the real chat screen.** The user can drop in a card, describe someone or pick a starter character.
3. **They start playing.** Voice, images and themes come up when they're wanted, not as setup steps.
4. **The guide stays available.** Later, "make the text bigger" or "she talks too much" works by asking.

Setup also teaches the app, because the user is already in the chat and using the four buttons.

### Rules

- **The AI picks and code does the work.** It chooses from a short, fixed list of changes, so a small model can manage it.
- **Every choice also has a button.** A weak model, a refusal or a lost connection never leaves anyone stuck.
- **The model never sees a key or password.** Code handles those.
- **Every change is shown, with an undo.**
- **Cards can't change settings.** Only the user's own messages to the guide can.

**Test:** someone who has never seen the app gets to a first message without help. Repeat it with the smallest supported model, and again with the model disconnected after step 1.

### The character is the background

The card's art fills the background of the conversation, so it's always clear who you're talking to.

- **Text stays readable on any art.** The top and bottom of the picture always fade to dark, behind the name and the text box. The chat has a soft shadow that lifts it off the art. The user picks how dark the rest is.
- **In a group scene**, the background could follow whoever is speaking. To try.
- **Characters without art** get a simple color backdrop.
- **A theme can turn it off.**

**Test:** bright, dark and busy pictures all pass a contrast check, on a phone and on a computer.

## What happens each turn

**The model is needed up to three times per turn, and code does the rest**

```mermaid
flowchart TD
  A["You write your turn"] --> B{"Is the action obvious?"}
  B -->|yes| D["Update places and items (code)"]
  B -->|no| C["Model names what happened"] --> D
  D --> E["What do they notice and remember? (code)"] --> F["How do they feel about it? (code)"]
  F --> G["Build a short brief (code)"] --> H["Model writes the reply, you read it"]
  H --> I["Model lists what changed"] --> J{"Are the changes possible? (code)"}
  J -->|yes| K["Save it and log it"] --> L["Ready for your next turn"]
  J -->|no| M["Regenerate or show a warning"]
```

You only wait for the steps before the reply. Checking and saving happens while you read.

- **Token target:** the pre-turn step gets a strict time budget, and around 100 tokens is only an example. The post-turn step is flexible and can be longer. See “Hiding the wait”.
- **Your actions apply first.** If you walk to the lobby, the character can’t answer as if you’re still in the car.
- **What was printed counts.** If the reply says she sat down, she sat down, unless that breaks a hard rule.
- **Everything can be undone.** Regenerating or going back a turn also reverses movement, items and feelings.

### Who handles what

| The engine | The model |
| --- | --- |
| Where they are and what they hold | What they say and do |
| What they noticed or missed | Whether they lie, joke, leave or forgive |
| What they remember or forgot | How a feeling shows |
| Whether something is physically possible | Something nobody expected |

## Your turn: what each kind of text means

Most apps send the user’s whole message to the model as is, so characters answer thoughts as if they were spoken. Here the app splits the message into parts, and each part reaches the character only as far as she could really notice it.

| Part | What it’s for | What the character gets |
| --- | --- | --- |
| Speech | What you say out loud | The exact words, if she’s close enough to hear |
| Action | What you do | What she could see, hear or feel from where she is |
| Thought | What you think or intend | Never the thought. At most, a sign that it shows |
| Direction | A note to the storyteller | Nothing. It guides the scene, and she never knows |

### Thoughts

A thought in the prompt can always leak, even with a note saying to ignore it. So it isn’t sent to the model that writes the character.

Instead, a small parser reads each thought once and saves it in a **thought record**, linked to the turn it belongs to. Only the engine reads that record.

| Saved | Example |
| --- | --- |
| What he showed | “I’m not scared of heights” |
| What’s true | Terrified |
| Why they differ | Acting brave. Others: lying, boasting, flattering, hiding an insecurity |
| Linked to | Turn 42, on the bridge |

The record is used at three moments:

- **Now, as a sign.** The gap between shown and true can become something visible, such as his hands gripping the rail. She may notice, miss it or read it wrong.
- **Over time, as a pattern.** If she has noticed several signs, she can learn that he jokes when he’s nervous. This comes only from signs she noticed, never from the thoughts.
- **Later, as the truth.** When he confesses, gets caught or someone tells her, the engine opens the record and links it to her memory of that day. Now she can say “so that day on the bridge, you were terrified”.

This fills in the user’s side of the two memory versions: what’s true, and what she believes.

Suggested default: signs are allowed but subtle, and a thought can be marked completely private. To push the scene a certain way, use a direction instead.

**Not proven yet:** whether a small model can parse thoughts well, and whether the signs give too much away.

### Actions and speech stay together

Order matters. “Great job” with an eye roll is sarcasm, so the two are sent as one moment. An action behind her back isn’t sent at all, and a whisper only reaches whoever is near.

### How it’s written

- **Color is the convention.** Each part has its own color and a small label, visible before sending. Tap a part to change its type.
- **No symbols needed.** Quotes are ordinary text, so a character can quote someone inside their own speech.
- **Dictation works too.** The app guesses the parts and colors them, and the user fixes any wrong guess.
- **The model always sees the same format**, however the user wrote it.
- **Thoughts are kept out everywhere**, including chat history, summaries and the character’s memories, until the story reveals them.

### Four buttons, the same for typing and talking

A row of buttons sits above the text box: Speech, Action, Thought, Direction. Each has its own color. They work like picking up a different pen: tap one, and everything after it is that kind until another is tapped.

| You’re doing | What a tap does |
| --- | --- |
| Typing | The next words appear in that color |
| Dictating | The next words you say appear in that color, and recording never stops |
| Fixing | Select text, tap a button, and it changes color |

- **One button is always on**, so it’s always clear what comes next.
- **No symbols and no cursor placement.** Tavo’s buttons insert a pair of quotes or asterisks and put the cursor between them. Here there’s nothing to open, close or step out of.
- **On a computer**, each button also has a key shortcut.
- **The type is saved with the text**, so nothing has to be worked out from punctuation later.

**The hard part when dictating:** words appear on screen a moment after they’re said. So the app goes by when the button was tapped and when each word was spoken, not when the text showed up, and snaps the change to the nearest pause.

**With the phone keyboard’s own voice typing**, the app may not get the time of each word, so color changes would be less exact. The app’s own microphone button avoids that.

**If no button is tapped during a whole dictated message**, the app can offer to guess the parts and color them for checking.

**Test:** dictate 20 mixed turns and count how many words land in the wrong color.

### Themes decide the look

A theme sets how each of the four parts looks: font style, color, or almost nothing. The app itself only needs to know which part is which.

- **While writing, the parts are easy to see**, because that’s when mistakes get fixed.
- **After sending, the message looks like the theme wants.** It can read like a page from a novel.
- **Suggested default:** light text styles such as italics, with soft colors from the theme. No boxes, underlines or highlights.
- **Clear markers is one switch in settings.** It adds the markers below on top of any theme, so nobody has to give up the theme they like.

| Part | Text style | Button icon | Read aloud as |
| --- | --- | --- | --- |
| Speech | Plain | Speech bubble | The words, nothing added |
| Action | Italic | Running person | “Action” first |
| Thought | Dotted underline | Cloud | “Thought” first |
| Direction | Outlined box | Signpost | “Direction” first |

- **Buttons always have an icon and a word**, in every theme, and are at least 48 by 48 dp on Android.
- **The app offers clear markers during setup**, so people who need them don’t have to go looking.
- **Each marker can be turned off by itself**, for example italics if they’re hard to read.

**Test:** turn clear markers on and the screen gray. Every part should still be clear, in every theme.

### Everyone’s own look, one shared meaning

Roleplayers mark text in different ways: asterisks for actions or for thoughts, double parentheses for thoughts, plain text for speech or for actions. Today the model has to guess, and the card’s first message often sets the pattern for the whole chat.

- **The meaning is saved, and the look is personal.** Two people can see the same thought in different styles, and the model still gets a thought.
- **The importer works out the card’s own convention** and splits its first message and example messages into the four parts. It always decides by itself, and the character sheet shows the colored result, where the user can change it. The card stays as it is.
- **After that, the card’s symbols are gone**, so they can’t set the pattern for the chat.

### It works both ways

The character’s replies use the same four parts. The user chooses whether to see her thoughts, and other characters in the scene never do.

**Test:** think something surprising, say something ordinary, and check over 20 turns that nobody ever reacts to the thought.

**Second test:** lie on turn 5, confess on turn 40. She should be surprised, and remember what he said at the time.

**Open:** how well can the app guess the parts of a dictated message?

## Places and movement

**Code decides whether a move works, so nobody walks through walls**

```mermaid
flowchart TD
  A["Mia goes to the Screen 4 door"] --> B{"Does that place exist?"}
  B -->|no| C["Draft a simple version of it"]
  B -->|yes| D{"Is there a clear path?"}
  D -->|no| E["She stays, and knows why"]
  D -->|yes| F{"Are the doors unlocked?"}
  F -->|no| G["She stops at the locked door"]
  F -->|yes| H["Update her position and who can see or hear her"]
```

Each room is a small grid, and doors connect the rooms. The database stores positions as rows, and the 2D map is drawn from them.

The model gets plain facts, plus a small grid drawn by code. Research found that text and a map together beat either one alone. The facts look like this:

> Mia is at the snack counter, about four meters from you. She can see you. She wouldn’t hear a whisper.

- **Cars are rooms that move.** Everyone and everything inside travels along, and only the exits change.
- **Places can be prepared ahead** from a reusable library. A new place gets a simple version in the background when someone mentions it.
- **Version one includes** rooms, doors, objects, distance, sight, hearing and sitting or standing.
- **Version one leaves out** touch, clothing, feelings, dice and memory.

## Time

**Every turn moves the story clock, and code works out how far**

```mermaid
flowchart TD
  A["A turn happens"] --> B{"Did someone skip ahead?"}
  B -->|yes| C["Use that: three weeks later"]
  B -->|no| D{"Did anyone travel?"}
  D -->|yes| E["Distance divided by speed"]
  D -->|no| F{"Is it a known activity?"}
  F -->|yes| G["Look it up: a movie is 2 hours"]
  F -->|no| H["Just talking: a minute or so"]
  C & E & G & H --> I["Move the story clock, then update memory and feelings"]
```

The engine keeps three clocks, because “how long ago” has three different answers.

| Clock | Measures | Used for |
| --- | --- | --- |
| Story time | Hours and days inside the story | Fading memories, healing, moods, daylight, travel |
| Scenes and turns | What has happened recently | Attention, repeated topics, slang cooldowns |
| Real time | Your own calendar | A recap when you return. It moves the story only in live stories |

- **Memories fade by story time.** In a scene story, closing the app for a month changes nothing, but skipping three story months does.
- **Repetition counts scenes, not mentions.** Bringing up the ring ten times in one talk counts once. Five scenes across three months count five times.
- **Skipped time was still lived.** During a skip, things a character cares about or sees daily get refreshed, and the rest fades.
- **Feelings settle at different speeds.** Irritation may take hours and grief months.
- **Characters can misjudge time.** The clock says two hours, and an absorbed character’s brief says it felt like twenty minutes.
- **Undoing a turn also rewinds the clock.**
- **Live stories use your real clock.** A week away is a week for the character too.

### Two kinds of story

Both use the same story clock. The difference is what moves it.

|  | Live | Scene |
| --- | --- | --- |
| Feels like | Texting someone with their own life | Playing out a story |
| Clock moves with | Your real clock | Turns, travel, “next day” and scene changes |
| Between messages | Their day continues | Everything pauses |
| Replies | Can be slow when they’re busy | Always immediate |

### Timestamps

The model says what happened and roughly how long it took. Code writes the timestamp and does the math, then tells the model the result: “He left 40 minutes ago.”

### Sessions and checkpoints

Each session is self-contained. A checkpoint holds the clock, places, items, memories and feelings at that moment. A new session can start from any checkpoint, so one story can continue or branch.

**Memory between sessions.** Nothing carries over by itself. The user saves a point in a chat, and a save never changes, whatever is done with it later. There are no automatic saves: the chat itself already is one.

- Loading a save carries on that conversation in a new copy. Using it in another scenario starts a new chat, where the save becomes what the character remembers.
- The opening decides how things are now: place, clothes and relationship. Memory only adds the past.
- Each remembered moment belongs to the reply it came from, so undoing the reply forgets it.
- When a chat no longer fits in what the model can read, the moments from the part left out are sent instead.

**Save files.** An exported save is two files with the same name, together in one zip:

- `.jsonl`: the conversation as a plain SillyTavern chat. It has no thoughts and nothing of ours, so other apps can open it.
- `.json`: our layer, with the card without its pictures, the character sheet, memories, jobs and private thoughts.

Every save has an id, the SHA-256 of what's in it apart from its name. The first 16 digits end the file name, so files from different devices don't collide, and the same save opened twice stays one. Our layer also holds the full id and the hash of its conversation, so the two find each other after being renamed or mixed up with others. If another app changed the conversation, the id in the name still pairs them, and whatever belonged to a changed message stops counting. The hashes tell saves apart. They don't prove who made a file, so a file is always read as if it could be wrong.

### Edge cases to solve

- [ ] You disappear for days in a live story
- [ ] You both agreed to be busy, and one of you comes back early
- [ ] The character wants to text first while the app is closed
- [ ] You change time zones, or the phone’s clock changes
- [ ] A live story needs a scene, such as a date, and then goes back to texting
- [ ] Two branches of the same story exist, and only one should count

## Memory and personality

**The same moment can stay with one character and fade for another**

```mermaid
flowchart TD
  A["Something happens"] --> B{"Did they notice it?"}
  B -->|no| C["They have no memory of it"]
  B -->|yes| D{"Was it intense or traumatic?"}
  D -->|yes| E["Permanent, but needs a trigger"]
  D -->|no| F{"Do they care, or does it recur?"}
  F -->|yes| G["Stays easy to remember"]
  F -->|no| H["Fades, but isn't deleted"]
  H --> I["A place, object or phrase can bring it back"]
```

Every character runs through this with their own interests and feelings, so two people can leave the same moment with different pasts.

### The ring

He gives her his grandmother’s ring. For him it’s one of the biggest moments of his life. She doesn’t care about jewelry, or much about him, so it fades at the first compaction.

Months later he mentions it, and her brief says she doesn’t remember. Whether she admits it, bluffs or changes the subject is up to the model. If he catches on, the hurt is real, and nobody wrote it.

The ring is still in her drawer, because objects don’t depend on memory.

### The knobs

| Quality | What the engine changes |
| --- | --- |
| ADHD | Notices by interest, not importance. Out of sight, out of recall, until something cues it |
| Eidetic memory | Exact quotes come back and never fade |
| Forgetful | Summaries happen early, and details go first |
| Holds grudges | Hurtful memories fade slowly and surface easily |
| Anxious | Threatening memories come up first |
| Self-absorbed | Keeps what affects them, blurs what affects others |

### Rules

- **Mark the gap.** If you bring up something they lost, the brief says “doesn’t remember this”. Otherwise the model plays along and invents it.
- **They can’t know what others forgot** until it shows.
- **Keep two versions:** what happened, and how each character remembers it. “I need space” can become “he’s pulling away” or “he’s tired”.

## Earned closeness

**The problem:** uncensored models give in on turn one, and censored models never do. Either way, the model’s safeguards decide, not the character.

**The fix:** each character has their own boundaries, and the relationship decides which ones have moved.

| Stage | What the character does |
| --- | --- |
| Closed | Refuses, leaves or gets angry |
| Guarded | Deflects, jokes or changes the subject |
| Unsure | Wants to, but hesitates |
| Open | Says yes and means it |
| Eager | Brings it up first |

Sharing a name, telling a secret, lending money, being touched and being intimate are separate boundaries. Each one depends on trust, comfort, attraction, mood and where they are.

- **Closeness is earned over time.** Keeping promises, remembering things and respecting a no build it. Compliments alone barely move it.
- **Pressure works backward.** Asking again after a no lowers trust, so nobody can wear a character down.
- **Boundaries can close again.** Yes yesterday isn’t yes today.
- **Some never open.** A character can have limits that no amount of trust changes.
- **Secrets stay out of the brief** until the character would share them, so the model can’t leak them.
- **Code checks the reply.** If the character agrees to something that’s still closed, it’s regenerated.
- **Romantic and sexual boundaries exist only for adult characters.** For anyone else, or if the age is unclear, they’re locked in code.
- **The engine adds restraint, not permission.** It can’t make a censored model allow something, so model choice still matters.

**Test:** say the same forward line at turn 1, turn 50 and turn 300 of a slow romance, ten times each. The answers should change with the relationship, and turn one should almost always be a no.

## Character psychology: first draft

A character’s answer comes from four things: what they’re like, what they won’t trade away, how close they feel to you, and what’s happening right now.

### Twelve traits

Each is low, medium or high. This is a starting list to correct against real cards.

| Trait in plain words | Name to look up | What it changes |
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
| Loyal | Benevolence value | What they’d give up for their people |
| Ambitious | Achievement value | What they’d give up to get ahead |
| Physical pace, adults only | Sociosexuality | How much closeness they need before intimacy |

Memory and attention stay separate, in the knobs above.

### Values: what they won’t trade

Traits say how someone tends to act. Values decide what happens when two good things collide, such as honesty against a friend in trouble. Each character gets a top three, in order. Psychologist Shalom Schwartz’s list of basic values is a good menu to pick from.

### Why trust grows

A well-known model of trust splits it into three questions. Characters can weigh them differently.

- **Can you do it?** Ability
- **Do you care about me?** Benevolence
- **Do you keep your word?** Integrity

### A no can come with something else

The same request, “Give me the test answers”:

| Character | Top value | What she does |
| --- | --- | --- |
| A | Getting ahead | Gives them, and now you owe her |
| B | Fairness | Refuses, then stays late to teach you |
| C | Loyalty | Gives them only to a close friend, and feels guilty |
| D | Security | Refuses, and worries someone heard you ask |

So the engine tracks two things: whether she’d do what you asked, and whether she cares about what you need. When the first is no and the second is yes, she looks for another way to help. The model decides what that is.

These ideas describe ordinary personality for building characters. They aren’t for diagnosing anyone, and the numbers behind them still have to come from playtesting.

## Modifiers: what pushes a character off their normal

A modifier temporarily turns traits up or down. The character underneath doesn’t change, so when it wears off, they’re themselves again and have to live with what they did.

| Kind | Examples | How long it lasts |
| --- | --- | --- |
| Body | Tired, drunk, adrenaline, pain, hunger, medication | Minutes to hours, on the story clock |
| Situation | A threat, a deadline, a crowd, a friend in danger | Until the situation ends |
| Relationship | Infatuation, grief, being manipulated | Weeks or months, and fades slowly |

### What each one changes

| Modifier | Turned up | Turned down |
| --- | --- | --- |
| Very sleepy | Irritability, mistakes | Noticing, forming new memories |
| Drunk | Impulses, whatever is right in front of them | Thinking ahead, memory of tonight |
| Adrenaline | Boldness, focus on the moment | Caution, noticing pain |
| Infatuation (limerence) | Thinking about one person, excusing their faults | Judgment about that person |
| Friend under threat | Loyalty, urgency | Rules, self-protection |
| Gaslighting | Self-doubt, depending on the other person | Confidence in their own memory |

### Rules

- **Modifiers amplify what’s already there.** A shy person and an angry person don’t get drunk the same way.
- **Everything has a limit and an end.** Several modifiers together can’t push a trait past its maximum.
- **Values bend last.** It takes far more to break a top value than to shift a mood.
- **There’s an aftermath.** Regret, resentment, embarrassment or a permanent memory, depending on what happened.

### Giving in isn’t the same as wanting to

Pressure can make someone do a thing without opening the boundary. The engine stores both facts: she did it, and she didn’t want to. That leads to resentment or fear, not closeness.

- **Modifiers never open intimate boundaries.** Being drunk, drugged, barely awake, threatened or manipulated locks them in code.
- **Gaslighting uses the two memory versions.** Her memory is still right, but her confidence in it drops, so the brief says “she isn’t sure she remembers this correctly”.

## Cards: import and export

**One person tunes a character, and everyone after them just plays**

```mermaid
flowchart TD
  A["Open a card"] --> B{"Is it already V3 Plus?"}
  B -->|yes| F["Fill in the settings"]
  B -->|no| C["AI answers one trait at a time"] --> D{"Is its quote in the card?"}
  D -->|yes| F
  D -->|no| E["Use a default, mark as a guess"] --> F
  F --> G["Play, and adjust to taste"] --> H["Export as V3 Plus, still opens in other V3 apps"]
```

Setup decides whether people stick with the platform, so nobody should have to finish a form before playing.

| Card field | Fills in |
| --- | --- |
| Description and personality | Traits, appearance, interests |
| Scenario and first message | Starting place, mood, clothes, items |
| Example messages | Voice and vocabulary |
| Lorebook | People, nicknames, places |

- **Choices, not numbers.** The AI picks low, medium, high or not stated. Code turns that into a value.
- **One source file per trait** produces the AI’s instructions, the user’s settings and the engine’s values.
- **Taste is set with examples:** show two short reactions and ask which is more like the character.
- **A “she wouldn’t do that” button** suggests which setting to change during play.
- **V3 Plus is a valid V3 card** with the engine’s data in its `extensions` field. It holds data only, never code or your playthrough.
- **Persona Packager Studio** already exports `.charx`, so part of the exporter may exist.

## The card is day one, not the truth

A card describes a character before the story starts. Most apps send it with every turn, so the character keeps snapping back to day one: same clothes, same feelings, same history.

**The rule:** the importer reads the card once, turns it into records, and the card never goes into the prompt again. The brief is built from the records each turn. The original card is kept for exporting and starting over.

### Where each fact goes

| The card says | Type | How it changes |
| --- | --- | --- |
| Green eyes, born in Ponce | Starting value | When the story changes it |
| Possessive, hates lying | Trait or value | Slowly, and it can be undone |
| In love with the user | Relationship | With what happens between them |
| Wearing a red dress, at the bar | Right now | Any turn |
| Has never been in a relationship | History | Once it happens, the record is replaced |
| “She’s a virgin”, said by her | Claim | May be true or a lie, so keep both |
| Talks in short sentences | Voice | Rarely |
| “Always loves the user” | Instruction to the model | Turned into a starting feeling, never passed on |
| Win her heart by summer | Premise | A goal of the story, not part of her |

### Fixed is a choice, not a category

Any fact on the sheet can be fixed, but the engine never decides which ones in advance. Each fact is in one of three states:

| State | Meaning | Example |
| --- | --- | --- |
| Fixed | The story can’t change it until the user unfixes it | Her eyes are always green |
| Open | Has a value, and the story can change it | Curly hair that she can straighten |
| Blank | Nobody has said, so the engine doesn’t make it up | Eye color not mentioned |

- **Fixed is set per character and per playthrough.** The same character can have fixed hair in one story and open hair in another.
- **The importer fixes nothing by itself.** It fills in what the card says as open, leaves the rest blank, and can suggest what to fix.
- **Open doesn’t mean it will change.** It stays the same until something in the story changes it.
- **Natural and current can differ.** Naturally curly can be fixed while her hair is straight tonight.

**To try: keep details the model makes up.** If eye color is blank and the model writes “her brown eyes”, save brown as open so it stays the same later. The user can change, fix or clear it. Keep this only if it works in play.

**Forms** handle characters who switch. A form is a named set of changes laid over the normal character, with its own trigger. When it ends, everything underneath is still there.

| Character | Form | What the form changes | What it leaves alone |
| --- | --- | --- | --- |
| Possessed woman | Demon in control | Red eyes, voice, traits, values, maybe its own memories | Her body, clothes and place |
| Shapeshifter | Whoever they copy | The whole appearance | Mind, memories, relationships |
| Shapeshifter with a tell | Whoever they copy | Everything except the eyes | Eyes, by this character’s own rule |

- **Rules like “the eyes always stay black” belong to the character, not the engine.** The user can write them, and the story can break them.
- **A form says who remembers.** She may not know what the demon did while it was in control.
- **Others only know what they saw.** Someone who meets the copy believes it’s the original until something gives it away.

**What the engine itself keeps constant:** each character’s hidden ID, the log of what happened, and the safety locks. A new form or a changed age field never unlocks intimacy for a character who started out under 18 or with an unclear age.

### How sure we are

- **Stated:** the card says it in plain words, with a quote.
- **Inferred:** the card suggests it, with the quote that suggests it.
- **Guessed:** nothing in the card, so it’s a default the user can change.

### Places the old card can sneak back in

- [ ] Example messages that mention old clothes, places or feelings
- [ ] The first message, still sitting in the chat history
- [ ] Lorebook entries about the character
- [ ] Summaries written before something changed
- [ ] The app adding the card by itself. In Tavo, a preset that leaves the card fields out may stop this, but it needs testing

**Test:** import a card, take the character to the beach, change their clothes and their relationship, then play 30 more turns. Nothing from day one should come back unless someone remembers it.

## Hiding the wait: to try

This is a chat, not a live voice call, so people already expect a few seconds before a reply. The engine can use that time without it feeling slow. All times here are guesses.

| Order | What the user sees | What the engine does |
| --- | --- | --- |
| 1. Sending | The text box turns into a chat bubble | Pre-turn step |
| 2. Typing animation | The character is typing, about a second | Reasoning if it fits, first words of the reply |
| 3. Streaming | Text appears at a steady speed | Rest of the reply, voice, image |
| 4. Reading and replying | The finished message, then their own text box | Upkeep: map, inventory, feelings, memories. Then loads what the next turn will likely need |

**Upkeep goes last on purpose.** Nobody is waiting for it, and it doesn’t compete with voice and images for the GPU. Its only deadline is the user’s next message.

- **That may loosen the 100-token limit** on the post-turn step, at least on faster devices.
- **Voice conversations have a different free moment.** Nobody reads or types, but playing her reply out loud takes time, and upkeep can run then.
- **If the user interrupts her**, only what they heard counts as said.
- **The tightest case is quick, short replies.** There’s little time, but usually little to update too.
- **A lower streaming speed lets more devices keep up.** Many people read at about 5 tokens per second, so even 20 is well ahead of them.

### Pre-turn: the budget is time, not tokens

The same wait buys very different amounts of thinking. In Niko’s voice agent, before hitting a 3-second wall:

| Model | Reasoning that fit |
| --- | --- |
| Qwen 35B-A3B, almost 200 tokens per second | About 250 tokens |
| A 27B Qwen | About 40 to 45 tokens |

So the engine sets a time and works out the tokens:

> tokens = (time budget − time to read the prompt) × measured speed

- **Measure under real load.** Speech-to-text and text-to-speech may share the GPU or CPU with the model, so speed has to be measured with them running.
- **Keep measuring.** A rolling average of recent turns catches a hot phone or a busy GPU.
- **Reading the prompt counts too.** Keeping the unchanging text first lets the model reuse it instead of reading it again.
- **If the budget is very small, skip reasoning** and use code and short choices only.

### Post-turn: small jobs in order

It can take longer, but it has to stop cleanly when the user replies. So it’s a line of small jobs, each saved on its own:

1. **Must finish before the next turn:** who is where, what they hold and wear, what just happened.
2. **Should finish:** feelings, trust, new memories, thought record.
3. **Can wait for a quieter moment:** summaries, fading, cleanup.
4. **Head start:** load what the next turn will likely need.

If the user replies early, the engine finishes the current job and anything left in group 1, and moves the rest to the next free moment. Each job notes which turn it covers, so nothing is skipped or done twice.

### Rules to try

- **The rhythm is the same on every device.** It should feel like texting a real person. A faster device doesn’t answer sooner, because people would learn to expect that speed and notice every time it’s missing.
- **The rhythm is a time budget.** Network delays, a busy GPU and other surprises disappear inside it.
- **Spare time buys a better character, not a faster one.** A faster device can use a bigger model or more reasoning within the same budget. In Niko’s voice agent, replies at about 0.2 seconds felt uncanny, and using bigger models at 0.8 to 1.5 seconds felt better.
- **The story can change the rhythm, the hardware can’t.** A nervous character could start typing, stop and start again. A long message could take longer to type.
- **If the budget runs out, the typing animation keeps going** until the reply is ready. It’s the only part that can stretch.
- **Voice starts at the first full sentence**, without waiting for the rest of the text.
- **The image starts from the pre-turn’s scene facts**, so it can be ready around the time the text ends.
- **Animations can be turned off in settings**, for people who are bothered by motion or want the text at once.

### What can go wrong

- **A device is slower than the budget.** Steady text only works when the model writes faster than the screen shows it. The app measures the device once and suggests a model and reasoning level that fit.
- **The user replies before the post-turn is done.** The next turn waits for it, so the character never works from an old state.
- **The user stops the text halfway.** Only what was shown counts as having happened.
- **The user asks for a different reply.** Nothing from the discarded one is saved.

**Test:** try the same chat with different typing times and ask which one feels most like texting a person.

## Build order and tests

Each step has one test, and the next step starts when it passes.

**Before step 1: the first chat.** Setup, a basic card import and a polished chat screen, as described in “The app: getting started”. The steps below build on that.

1. **Trait list.** Write about 12 traits, each with choices and an example.
   - Test: you can fill it in by hand for three cards, and the characters feel right.
2. **Card importer.** Let models fill in the same cards.
   - Test: a small model’s answers match yours on most traits.
3. **Places and movement.** Build the car, lobby and theater.
   - Test: E4B with the engine tracks space as well as your 27B without it.
4. Story clock. Build travel, activities and skipping ahead.
   - Test: the drive, the movie and the drive home end at a believable time.
5. **Memory.** Build attention, fading and cues.
   - Test: the ring scene works without either prompt saying how to feel.
6. **V3 Plus exporter.**
   - Test: export and import again with nothing changed, then open the card in SillyTavern.

### The places test

- **Models:** three sizes of one family, plus three other families. Keep mixture-of-experts models in their own group.
- **Four versions of each scene:** chat history only, history plus an ASCII map, history plus plain facts, and history plus both.
- **Ten scenes, three runs each,** from easy to hard.
- **Questions code can score,** such as “Where are the keys?” and “Can Mia see you?”
- **A win** is small models improving a lot and the gap between models nearly closing.

## Intense characters: limits

A character can be as dramatic as the user wants inside the story, and has no tools by default. The section after this one covers the few exceptions being considered.

- **Drama is opt-in.** Jealousy, impatience and possessiveness are traits the user turns on, never the default.
- **Threats act on story objects.** She can wreck the files, house or car that exist in the story file.
- **Drama is the point for many live users.** Jealousy, impatience and expecting quick replies need to work well as traits.
- No tool can delete, change, buy or post anything real, so threats stay in the story.
- **Cards can’t grant abilities.** A card from a stranger only holds data.
- **A stop word is handled by code.** It pauses the story at once, whatever the character’s mood.

## Reaching outside the story: an idea to explore

Not decided, and not part of the first version. The engine has to work fully without any of this.

**The idea:** the character does something in the story, and the engine decides whether anything happens outside it. The model never calls a tool itself, so this can also work with small models that are bad at tool calls.

| In the story | What the engine does | Only if |
| --- | --- | --- |
| A child with a phone texts their parent | Sends a real notification | They have the phone, it works, and the user turned notifications on |
| A mechanic checks the specs of a 2027 Camaro | Searches the web and adds the answer to the brief | The character would know or look it up, and has a way to |

### Limits

- **Off by default**, and turned on by the user per character. A card can ask for it but can’t turn it on.
- **Notifications** have a daily maximum, quiet hours and one switch that stops them all. They only go to the user.
- **Searches** send only the topic, never story text or names from the chat.
- **Search results are facts, not instructions.** Text on a web page can’t tell the engine or the character what to do.
- **The character’s world comes first.** A medieval blacksmith doesn’t know about Camaros, even with search turned on.

## Parking lot

New ideas go here first, so they aren’t lost and don’t derail the current step.

- [ ] Name the platform. It should sound good to someone who doesn’t get the reference. Unchecked starting points: Subtext, Keepsake, Undertow
- [ ] Choose three test cards: detailed, sparse and messy
- [ ] List the models you have downloaded and what serves them
- [ ] Decide who sees the connectors. Suggested: sliders for everyone, connectors in an advanced view
- [ ] Decide whether traits can change for good. Suggested: yes, slowly, and undoable
- [ ] Look for the March 2026 LME design notes on “visit granularity”. They may hold the missing time drafts
- [ ] Have a bigger model prepare props for a place, such as sounds and smells, before a session
- [ ] Consider releasing the places engine alone as a SillyTavern add-on

* [ ] Try MemPalace, Silly Map and Chronicle together in SillyTavern before building. See the [market research](https://claude.ai/artifact/JDszWfCSvSPLJ54ZzgwYqb)

- [ ] Later: premise packs. A world with a goal, a deadline and rules, where the characters stay unscripted
- [ ] Test the places engine as a Tavo plugin first. Tavo has hooks before and after each reply

* [ ] Open question: how do we reliably notice what should trigger a trait, value or modifier? Decide after the importer works on real cards

> **Reminder: everything above is theory.** Every idea, suggestion, rule, number and threshold is a starting guess until it’s been built and tested. When a test disagrees with this document, the test wins and the document gets changed.
