# Changelog

## 2.0.0

A major update. New roleplay addon support, many new moments, a built-in dialect engine that also works on the chat edit box, and a button in the game's Escape menu.

- **Kinship RP support:** alongside Total RP 3 and MyRolePlay; Kinship's profiles can be linked to voices, and its IC / LFRP state keeps out-of-character moments quiet. Precedence is Total RP 3, then Kinship, then MyRolePlay.
- **Pacing, reworked:** the flat overall chance roll is replaced by a chatter budget — a token bucket that refills over time. Ordinary lines cost half a token, ambient lines a whole one, and urgent moments (alarms and milestones by default) are free and never held back; a burst of three can still land after quiet. Each moment's priority can be set in its editor (Automatic follows its kind). The old 10-second global gate is now a 2-second floor for everyone. Custom pacing's slider sets how fast the budget refills.
- **New moments:** weather changes (Forever, `C_Weather`), social gestures aimed at you (wave, bow, salute, laugh, rude gesture, nod, point, cheer, clap), standing idle, sitting by a campfire telling stories (Forever, never from a sleeping bag), training a skill, visiting the bank, and visiting the auction house. Duel wins and losses are detected from the system announcement, with `DUEL_FINISHED` clearing the pending duel.
- **Kill counter:** your kills this session and all told are counted per character (where the combat log is open), with `I reach a kill count` firing every Nth kill and `{kills}` / `{killsTotal}` variables for lines.
- **Fragment scenes:** a line can be composed from lead, speech and close pools (`@lead` / `@speech` / `@close` groups in the line editor, one alternative per row), assembled fresh each time it speaks — write the parts once and the character never quite repeats itself.
- **Scripted scenes:** a scene can instead play timed steps in order (an optional wait in seconds, then a line or an `/emote`, edited in the scene's Script box). Outdoors each step waits for a key press like any line, and the script pauses with it.
- **Social memory:** Mummer remembers the players you have met (per character). `I meet someone for the first time` and `I meet someone again` are moments of their own, and lines can use `{memory.times}` and `{memory.lastSeen}`, or be gated to strangers or old friends only.
- **Line conditions:** a line can carry `!level`, `!combat`, `!target`, `!met` and `!moodmin`/`!moodmax` rows at the top of its editor text, and is only eligible when they fit.
- **Mood:** a decaying session mood, moved by what your character says (kills and wins lift it, death and losses sink it), speakable as `{mood}` and usable in line conditions.
- **More moments:** someone buffs you (a new helpful aura you did not cast, with `{buff}` for lines and a name filter — thank the paladin for your Wisdom specifically), someone whispers to you (`{whisper}`), and first meetings and meetings again.
- **New variable:** `{weather}`, resolved from the moment that noticed the change.
- **Dialects without another addon:** each voice can now speak in every playable race's tongue - Darkspear and Stranglethorn Troll, Zandalari, Orc, Mag'har, Tauren, Highmountain, Forsaken, Human, Dwarf, Gnome, Mechagnome, Night/Blood/Void Elf, Draenei, Lightforged, Pandaren, Kul Tiran, Dracthyr, Earthen, Skyborne, Worgen, Goblin and Pirate - or build a dialect of your own on its own Dialect page: name it, then add rows of whole words and phrases and letter sounds (`th = d`, `ing = in'`), search them, paste a list, copy a built-in dialect to start from, and watch the live preview as you go. Mummer intercepts typed chat **before it is sent** and dialects it there, as well as dialing its own lines, so no separate accent addon is needed - or turn on "Rewrite as I type" to dialect each completed word live in the box (deleting never re-dialects what is already there). Accent strength (0–100%) and per-channel toggles (Say/Yell, Emotes, Party/Raid, Guild, Whispers) are per voice, and every built-in dialect now carries 200+ dictionary entries plus phonetic sound rules, so unlisted words still come out accented. Shorthand and common slang are understood too (`u` becomes `ya` in Troll, `any1` becomes `anyone`, `no cap` becomes `honestly`), and chat links (items, quests, professions, spells, achievements, players, battle.net) are passed through untouched, code and display text alike. In an emote, only the speech in double quotes is dialected; the action around it stays plain so everyone can read it. If you do run a dialect addon that publishes a translator, Mummer can apply it too.
- **Race and class starters:** every race's first voice now begins with its home-ground scene (tied to its starting zone) and a scene for its racial ability, five lines each — including Skyborne, WoW Forever's new race — plus a fused race-and-class scene (for example "Darkspear Priest", five lines in the race's voice naming your class, played on login) covering every playable combination by construction. The class scenes now come pre-installed with a new voice too; `/mum classes off` still removes the untouched ones.
- **In character, both ways:** setting your status in Mummer (`/mum ic` / `/mum ooc` or the Settings switch) now sets it in the followed roleplay addon as well — Total RP 3's status, Kinship's status, or MyRolePlay's FC field.
- **Escape menu button:** a "Mummer" button in the game menu opens straight into Settings.

## 1.2.0

- Total RP 3 support: with Total RP 3 loaded, lines use its RP names, titles, races, classes and pronouns (from the profile's pronouns entry, or the MSP fields a target broadcasts), "only in character" moments follow its In Character status, and voices link to Total RP 3 profiles by name, switching when the profile does. When MyRolePlay and Total RP 3 are both installed, Total RP 3 is followed; MyRolePlay keeps working on its own as before.

## 1.1.0

- Pacing now also has an overall chance: a line that passes its moment's roll still has to pass one roll for the whole voice (25% under Quiet, 50% under Moderate, 75% under Chatty), so a voice with many moments speaks no more often than its pacing means. Custom pacing has its own overall percent in Settings, starting at 100% (no overall roll) until you set one.

## 1.0.1

- Fixed errors while casting on Retail 12 and the Forever client, where the game hides values such as your speed, names, forms and whether a target is a player, a friend or an enemy: Mummer now treats a hidden value as unknown, and a moment that needs it waits for a value it can read.

## 1.0.0

The first release.

- Scenes of lines with a channel, an optional emote and cooldown; every line said once before any repeats, never the same line twice running.
- Variables (target, player, zone, time of day, health, spell, level and more, with RP names and pronouns through MyRolePlay) picked from a menu and shown as chips, with a live preview.
- Moments that speak a scene when something happens: combat, spells, gathering, travel, targets, social, yourself, the world and progress, each with filters, a chance and a cooldown, and a Test button. Moments a client cannot detect are hidden there.
- Pacing presets (Quiet, Moderate, Chatty, Custom) with per-moment pinning.
- Outdoors, where the game lets an addon /say, /yell and /e only from a key press or click, Say, Yell and Emote lines from moments (and lines that are only an emote) wait for your next key press or click and go out then on their own channel, with an optional "Say the waiting line" key. A line the game blocks anyway is shown as blocked in the Activity view and starts no cooldown.
- While the game has chat closed to addons (an encounter or a match on Retail 12), nothing is sent and the Activity view says why.
- Debug mode (`/mum debug`, or Settings, Troubleshooting): a chat line for each moment that fires or is skipped and why, and each line sent. If the game ever blocks Mummer from an action, Mummer notes what it was doing, and `/mum debug report` shows it with the client's version, build and the moments it cannot have; a feature the game forbade is left off on that game build (`/mum debug reset` tries it again).
- On Retail 12 and the Forever client, where the combat log is closed to addons, the kill moment is not offered and the combat log is never registered.
- The voice book window: one page per scene with its lines, moments and wheel place; Activity and Settings views.
- The context wheel: hold a key, point, let go; up to ten pages of eight scenes or emotes, a lit suggestion, pages turned by the mouse wheel or keys 1 to 9.
- Voices: whole sets of scenes per character, linked to MyRolePlay profiles if you like.
- Export and import of voices and scenes as text.
- Themes: Storybook, Modern Dark and Blizzard, and an EllesmereUI skin that follows its accent colour.
- MyRolePlay support: RP names, titles and pronouns, silence while Out Of Character, profile-linked voices.
- Starter scenes and optional class scenes.
- A minimap button and, on Retail, an addon compartment entry.
- Runs on Retail, Mists of Pandaria Classic, Wrath Classic, Burning Crusade Classic, Classic Era and the WoW Forever client.
