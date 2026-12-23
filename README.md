# Mummer

Mummer gives your World of Warcraft character a voice. You write the lines your character would say, gather them into scenes, and Mummer speaks them at fitting moments: when you mount up, enter a city, target an innkeeper, win a duel. Or hold a key, flick the mouse towards a scene on the context wheel, and let go.

It is for roleplayers who want their character to talk without typing every line, and who never want to hear the same line twice running or spam a busy fight. With MyRolePlay, Total RP 3, Kinship or XRP loaded, lines can use RP names and pronouns, and Mummer goes quiet while you are Out Of Character.

New in 3.1.0: your character can hold a conversation, notice when you are alone or in company, answer a wave with a wave, react to items, and speak to the district you walk into — and deep voices get smarter pacing so they never out-talk their settings.

## What's new in 3.1.0

### Conversational replies

A scene can carry **reply rules**: when someone nearby says a word or phrase, a linked scene is spoken in answer. "Hello, stranger" gets a greeting back; "what brings you here?" gets your character's answer. Whole-word matching, a per-sender cooldown and a pair loop guard keep conversations from running away, and replies spend from the chatter budget like any other line.

Replies follow the same two-second gap as moments. They stay quiet while you are muted, paused, out of character or in a performance or rehearsal. A reply cannot replace a line you chose yourself.

### Presence moments

"I am alone", "Someone is nearby", "A crowd gathers around me" and "I am alone again" fire from the players heard speaking or emoting nearby and from your group roster, so a character can speak to solitude or company. On by default. A player who never speaks or emotes is invisible to this — the game offers no way to enumerate nearby strangers.

### Gesture echo

A scene wired to "Someone gestures at me" answers a wave with a wave, a bow with a bow, a salute with a salute. The echo replaces the line's own emote (one key press sends one emote outdoors). On by default; each scene can opt out.

### Item moments

"I receive an item" listens for your own loot and rewards, with filters for name and quality. Use `{item.name}` and `{item.quality}` in its lines. "I equip an item" groups a gear swap into one event. Its name filter and `{item.name}` apply only to the items you put on. "I use a consumable" can filter potions, food, flasks and bandages by name.

### Subzone triggers

"I enter a district" fires when the subzone changes within a zone — a tavern, a temple district, a neighborhood — with a name filter and a two-second settle against boundary flicker.

### Smarter pacing for deep voices

A voice with many moments wired no longer out-talks its presets. Chance is diluted by how many moments share a trigger type, the chatter budget earns more slowly as the total grows, and a trigger type that just spoke is briefly less likely to speak again. Small voices behave exactly as before.

### New variables

`{item.name}`, `{item.quality}`, `{presence.count}`, `{presence.state}` and `{gesture}` join the existing set.

## What's new in 3.0.0

Mummer 3.0.0 is the biggest release yet: your whole group can now put on a play together, buffing back from Manners comes built in, and Mummer works with more of the addons roleplayers already use.

### Plays for the whole group

- **Stage a play together.** Put on Hamlet, Romeo and Juliet or a guild drama of your own with your party or raid. Each player is cast in a role, follows the script on a prompter, and says their own lines when their cue comes. As each line is said, everyone's place moves on.
- **Write or paste a script** on the new Stage page: `ROMEO: But soft...`, emotes and yells, stage directions and scene headings. Long speeches are split into chat-sized lines for you.
- **Direct the show.** Cast roles from your group, call places with a countdown everyone sees, pause, go back, skip or jump to a scene. Any role nobody plays is read by the director.
- **Perform in public.** The cast groups up so their lines stay in step, but every line goes out in /say, /yell or /e, so anyone nearby can watch, with or without Mummer.
- **Rehearse in private.** Run the same play with every line in party or raid chat, for the cast alone. Or rehearse on your own, as one role or reading it through, with nothing said aloud.
- **Read before you speak.** Your line waits on its card until you click it or press the "Say the waiting line" key, so walking or turning the camera never says it by mistake.
- **Put it on the calendar.** The Schedule tab makes a calendar event for a showing, for the players you name or as a guild sign-up, and can let the invited actors invite more people.
- An example scene from Romeo and Juliet to try it with, and `/mumplay` to run everything from chat.

### Courtesy, after Manners

- **Buff them back in one click.** When somebody buffs you, a small card in Mummer's own theme names them and the buff you can give back. A click, or the "Buff them back" key, targets them, casts it and gives your own target back.
- **A favor ledger** keeps who buffed, raised or cured you and what became of each, and `/mum ask` politely asks your target for a buff you lack.
- **Thank-you moments** for whoever resurrects or cures you, and class lines in your own accent for when you buff someone back.
- **Blessings by class**: a paladin picks the blessing each class gets first.
- **Services**: when somebody in chat asks for water, a portal or a summon you can give, the same card offers it.
- **Goals**: goals for good manners and for plays, three weekly goals each Monday, and six ranks to climb.

### And more

- **A voice for each place**: pick a voice for the world, dungeons, raids and battlegrounds, and Mummer switches to it as you go.
- **Pet moments**: a hunter's pet growing hungry, and a companion called out to follow you.
- **More addons supported**: XRP joins Total RP 3, Kinship and MyRolePlay, and Mummer works with Manners and Ultimate Calendar. See [Works with](#works-with) below.

Scenes, scripts and moments work exactly as before. See [CHANGELOG.md](CHANGELOG.md) for every detail.

### New in 2.4.7

- **Your lines come first**: a moment never pushes aside a line or script step you started, and pausing moments keeps your own waiting line.
- **Player housing**: neighborhoods and houses count as the open world, for moments and for lines that wait for a key press.
- **Drafts survive**: a moment being edited, Paste many and the script box keep what you typed when the window closes.
- **Clearer accents and safer typing**: words that Troll, Stranglethorn and Dwarf listed twice read as meant, and typed chat is left alone during an encounter's chat lockdown and never cut short.
- Fixes from 2.4.1 to 2.4.6 made meetings need a real hello, gave a waiting line 20 seconds (with a countdown that pauses), sent Party and Raid scenes to the instance channel in finder groups, and added `{player.they}`, `{memory.ago}` and capitalized variables. See [CHANGELOG.md](CHANGELOG.md).

### New in 2.4.0

- **A friendlier wheel**: scenes show their icons (pick one from the icon picker), a quick tap can keep the wheel open to click, and a ring of named pages sits inside it.
- **Scenes at your fingertips**: drag a scene's icon to an action bar for a button that plays it, give up to ten favorite scenes keys of their own, and open the emote search with a key.
- **New moments**: your gold reaches an amount, your combo points or other class power fill up, and a buff starts or ends. Every moment can now be kept to the world, dungeons, raids or battlegrounds.
- **A lore journal** that keeps every zone tale you hear, with `/mum journal`.
- **RP Currently**: a scene can set the Currently text on your Total RP 3 or MyRolePlay profile when it is said.
- **Scripts run other addons' commands**, such as a mount or outfit addon's slash command, as a step.
- **Most used**, a card for the line waiting for a key press, a right-click menu on the minimap button, a first-run setup and a What's new note.

### New in 2.3.0

- **Personality presets**: twelve ready-made personalities, each with six scenes, chosen by you or by the personality traits on your Total RP 3, Kinship or MyRolePlay profile.
- **Zone lore**: three short tales for each of 79 zones, told by `{lore}`, the Local lore scene or `/mum lore`.
- **Eleven new moments**: your pet dies, is badly hurt or levels up, your mana runs low, a friend comes online, you learn a spell, your reputation rises, your bags fill up, you defeat a boss, land a critical hit or interrupt a spell.
- **Critter and corpse reactions**, **keys for a random line, quirk or emote**, a **better emote picker** with moods and favorites, a **data bar launcher**, the window **closing in combat**, and `/mum last`.

### New in 2.2.0

- **Drunk and hurt speech**: a voice can slur its lines more at each stage the game tells you of (tipsy, drunk, smashed) and falter with pauses and stammers when badly hurt, on top of any accent. Both are off until you switch them on in Settings.
- **Your pet speaks**: a scene sent to "My pet" speaks for your pet or companion as your emote about it, and `{pet.name}` puts its name in any line.
- **Fuller allied-race accents**: Nightborne, Void Elf, Worgen, Mechagnome, Kul Tiran, Zandalari, Mag'har, Highmountain, Lightforged, Dracthyr and Earthen have many more words of their own, and Dark Iron Dwarf and Vulpera are new.
- **A lighter Mummer** (2.1.2): moments you haven't switched on no longer cost work in the background, each combat-log event is read once instead of once per kill moment, and a custom dialect's word list is built once.
- **Tauren (Moo)** (2.1.0): a dialect of cow puns, herd talk and the odd "Moo."

### New in 2.0.0

- **Total RP 3 and Kinship**, alongside MyRolePlay: profiles link to voices, names, titles and pronouns come from the followed profile, and setting IC or OOC in Mummer now sets it in the followed addon too. Precedence is Total RP 3, then Kinship, then MyRolePlay.
- **A speech dialect engine**: dialects covering every playable race (including Stranglethorn Troll, Zandalari, Pirate and WoW Forever's Skyborne), each with 200+ dictionary entries and phonetic letter rules; typed chat is dialected before it is sent, with strength, per-channel toggles and an optional "rewrite as I type" mode.
- **The dialect builder**: rows of words and phrases and rows of letter sounds, with a live preview. The first row names the dialect and adds it to the Speech dialect list beside the built-ins.
- **Pacing, reworked**: a chatter budget (a token bucket that refills over time) replaces the flat overall chance roll. Ordinary lines cost from it, ambient lines cost more, urgent moments are free; each moment's priority can be set, and the 10-second gate is now a 2-second floor.
- **Race and class starters**: home-ground and racial scenes for every race, a fused race-and-class scene (such as "Darkspear Priest") played on login, and class scenes installed with the voice.
- **Five scene features**: fragment scenes (@lead/@speech/@close), scripted scenes, social memory, line conditions and a session mood.
- **New moments and variables**: weather, campfire stories, social gestures, buffs, whispers, idle, skill-ups, bank and auction visits, a kill counter, and variables such as `{weather}`, `{buff}`, `{whisper}`, `{skill}`, `{kills}`, `{mood}` and `{memory.times}`.
- **A Mummer button in the Escape menu**, chained below other addons' menu buttons and given room by the menu.

<!--
Screenshots to take for this page and the CurseForge page:
1. The scene page in the Storybook theme: lines with variable chips, the live preview, When and On the wheel.
2. The context wheel held open in the world, a suggestion lit and the hub previewing the next line.
3. The moment editor open under a moment row, with a spell filter filled in.
4. Settings: the pacing presets (Quiet, Moderate, Chatty, Custom) and the In character group.
5. The same scene page in Modern Dark, Blizzard and EllesmereUI side by side.
-->

## Features

- **Scenes and lines.** A scene is a pool of lines with a channel (Say, Yell, Emote, Party, Raid, Instance, Auto or "My pet"), an optional emote and cooldown. Every line is said once before any repeats, and never the same line twice running. Variables such as your target's name, the zone or the time of day are picked from a menu and shown as colored chips; a live preview shows what the next line would say right now.
- **Moments.** Tie a scene to something that happens in the game, written as a sentence: "I enter combat", "I cast a spell", "I gather something", "I enter a place", "I enter a district", "I target a character", "Someone emotes at me", "Someone gestures at me", "I win a duel", "I gain a level", "I turn in a quest", "The weather changes", "I sit by a campfire", "Someone buffs me", "Someone whispers to me", "I stand idle", "I am alone", "Someone is nearby", "A crowd gathers", "I receive an item", "I equip an item", "I use a consumable", "My skill goes up", "I visit the bank", "I visit the auction house", "My pet dies", "My pet is badly hurt", "My pet levels up", "My mana runs low", "I land a critical hit", "I interrupt a spell", "A friend comes online", "I learn a new spell", "My reputation rises", "My bags are full", "We defeat a boss", "My gold reaches an amount", "My class power fills up", "I gain a buff", "A buff on me ends" and many more, each with its own filters. Any moment can be kept to one kind of place: out in the world, in a dungeon, in a raid, or in a battleground or arena. Every moment has a Test button that shows, inside its editor, what would be said; nothing is sent (the scene's own Test prints its next line to your own chat). A moment the client cannot detect is hidden on that client.
- **Voice book.** One window, one page per scene: its lines, its moments and its place on the wheel, all together. The Activity view tells you what was said and why something was not (lost the chance roll, on cooldown, muted, out of character), and its Most used button lists the scenes and emotes you play most, ready to put on a new wheel page. Each scene has an icon, chosen from the icon picker, and "Put on an action bar" (or dragging the icon) makes an action bar button that plays it.
- **Context wheel.** Hold the wheel key, point and let go. Eight slots per page, up to ten pages, each holding a scene or an emote with its icon. The wheel lights the scene that best fits the moment, and letting go in the center plays it. Name pages in the Wheel view and a ring of page tabs shows inside the wheel; point at a tab for a moment to turn to it. In Settings, a quick tap of the wheel key can play the suggestion (as before) or keep the wheel open so you can click a slot.
- **Pacing presets and a chatter budget.** Quiet, Moderate or Chatty set how often every moment speaks, by family; Custom keeps each moment's own chance and cooldown, and any moment can be pinned to its own timing. On top of that, ordinary and ambient lines spend from a budget that refills over time (a burst of three after quiet still lands, then it settles), so a voice with many moments cannot out-talk its pacing. Alarms and milestones are Urgent and never held back; any moment's priority can be set in its editor. Custom sets how fast the budget refills.
- **Voices and dialects.** A voice is a whole set of scenes, moments and wheel. Each character starts with its own; switch, duplicate or share them between characters. A voice can also have an accent: Mummer writes lines in plain language and speaks them as any playable race - 30 built-in dialects covering Darkspear and Stranglethorn Troll, Zandalari, Orc, Mag'har, Tauren, Tauren (Moo), Highmountain, Forsaken, Human, Dwarf, Dark Iron Dwarf, Gnome, Mechagnome, Night/Blood/Void Elf, Elf, Nightborne, Draenei, Lightforged, Pandaren, Kul Tiran, Dracthyr, Earthen, Skyborne, Worgen, Goblin, Vulpera and Pirate - each with 200+ dictionary entries and phonetic letter rules, so unlisted words still come out accented. Tauren (Moo) is the playful one: cow puns and herd talk (`hello` becomes `moo-llo`, `amazing` becomes `a-moo-zing`), words that start with "mo" drawn out (`more` becomes `mooore`), and now and then a "Moo." of its own after a sentence, at most one a line. Or build a dialect of your own on its own Dialect page: rows of words and phrases, rows of letter sounds (`th` = `d`, `ing` = `in'`), a search, paste a list, copy a built-in dialect as a starting point, and a live preview; the first rule names it and adds it to the Speech dialect list beside the built-ins. Accent strength (0-100%) and which typed-chat channels it applies to (Say/Yell, emotes, party/raid/instance, guild, whispers) are per voice. It intercepts what you type before it is sent, so no separate accent addon is needed; "Rewrite as I type" dialects each completed word live in the box, or leave it off and the whole line is dialected when you press Enter. Shorthand and common slang are understood as well (`u` becomes `ya` in Troll, `any1` becomes `anyone`, `sus` becomes `suspicious`), and chat links - items, quests, professions, spells, achievements, players, battle.net - are passed through untouched, code and display text alike. In an emote, only the speech in double quotes is dialected; the action around it stays plain so everyone can read it. A voice can also let its body show in its lines, on top of any accent: "Slur my lines when I'm drunk" slurs them more at each stage the game tells you of (tipsy, drunk, smashed), with dragged-out words and hiccups, and "Falter when I'm badly hurt" breaks them up with pauses and stammers below a third of your health. Both are off until you switch them on, and both leave names, links and commands alone.
- **Your pet speaks.** A scene sent to "My pet" is your pet's or companion's: its lines go out as your emote about it (`growls. "Back off."` reads `Name 's Fang growls. "Back off."`), with no accent of yours, and a line in quotes alone becomes `says, "..."`. With no pet or companion out, the scene stays quiet. `{pet.name}` puts your pet's name in any line.
- **Composed and scripted scenes.** A line can be assembled from lead, speech and close pools, so it sounds freshly worded every time; a scene can instead play timed steps in order (say this, wait, emote that). A step can also run a slash command that another addon added, such as one that summons a mount or changes an outfit; the game's own commands and `/mum` are never run, and steps like these are dropped from scenes you import. Lines can also carry conditions — only at a level, only in combat, only for strangers or old friends, only in a mood — written as `!level`, `!combat`, `!target`, `!met` and `!moodmin` rows in the line editor.
- **Memory and mood.** Mummer remembers the players your character has met: first meetings and reunions are moments of their own (a meeting is an emote or words exchanged out in the world, never just a click, and never with your own group or inside an instance; joining a party or raid counts once as a meeting with each member, and again only if they leave and rejoin; "I meet a roleplayer" takes the same emote or words), and lines can say how often you have met someone or when you last saw them. A session mood, moved by wins, deaths and drinks and settling back to calm, can color lines through `{mood}` and mood conditions.
- **More variables and a kill counter.** `{lore}`, `{boss}`, `{faction}`, `{standing}`, `{weather}`, `{buff}`, `{whisper}`, `{skill}`, `{kills}`, `{killsTotal}`, `{mood}`, `{memory.times}`, `{memory.lastSeen}`, `{memory.ago}`, `{item.name}`, `{item.quality}`, `{presence.count}`, `{presence.state}`, `{gesture}` and your own pronouns `{player.they}`, `{player.them}` and `{player.their}` join the existing variables (write one with a capital, `{Target.they}`, to start a sentence), and "I reach a kill count" fires every Nth kill where the combat log is open to addons.
- **Plays for several players.** The Stage page keeps plays for your whole account: paste or write a script, one row each (`ROMEO: a line`, a row with no name goes on with the same speaker, `JULIET: /e kneels.` for an emote, `/y` for a yell, `[Exit Romeo]` for a stage direction and `# Act 2` for a scene). Stage it, and the play is offered to your party or raid; players with Mummer join, ask for a role, get the play and are cast. When the director starts it, every line waits for the player who plays its role to click its card or press the "Say the waiting line" key, with a prompter showing the line before, the line now and what comes next, and your own lines marked. As each line is said, everyone's place moves on. The director can call places, pause, go back, skip and jump to a scene, and reads any role nobody plays. The cast must be in a group, but the lines are public: they go out in /say, /yell or /e for everyone around, with or without Mummer. Tick "Private rehearsal in group chat" before Stage it to run the play in party or raid chat instead, for the cast alone. Rehearse alone to practice: your lines show only in your chat and the others go by on their own. A play's lines are said in the script's own words unless you tick "Use my accent", and moments keep quiet while a play is on.
- **Sharing.** Export a voice or a single scene as text and import it on another account; nothing is overwritten without asking.
- **Themes.** Storybook (parchment and ink), Modern Dark, and Blizzard, the game's own look.
- **Escape menu button.** A "Mummer" button in the game menu opens straight into Settings, chained below other addons' menu buttons (such as EllesmereUI's) and given room by the menu.
- **MyRolePlay, Total RP 3, Kinship and XRP.** RP names, titles and pronouns in lines, silence while Out Of Character, and voices that follow your roleplay profile. Setting IC or OOC in Mummer (or `/mum ic` / `/mum ooc`) sets it in the followed addon as well. When several are installed, Total RP 3 is followed first, then Kinship, then XRP, then MyRolePlay. A scene's RP Currently box sets the Currently text on your Total RP 3, XRP or MyRolePlay profile each time the scene is said.
- **EllesmereUI.** With EllesmereUI installed, Mummer draws in its look and follows its accent color.
- **Personality presets.** Twelve personalities (Noble, Brute, Scholar, Trickster, Reveler, Mystic, Gentle soul, Mercenary, Nervous wreck, Zealot, Stoic veteran and Outlaw), each six scenes with their moments: a greeting, an arrival line, a battle cry, a victory line, a cry when badly hurt and an idle emote. Pick one in Settings or with `/mum personality`, or tick "Use my RP profile's personality traits" and the traits on your Total RP 3, Kinship or MyRolePlay profile choose it, with your pick as the fallback. Untouched personality scenes are swapped when the personality changes; ones you edited are yours to keep.
- **Small comforts.** A launcher for data bar addons such as Titan Panel, ChocolateBar and Bazooka (when one of them is installed), the window closing itself in combat and coming back after (Settings can turn that off), and `/mum last` to open the line you just said in the editor. Right-click the minimap button for a quick menu of your favorite scenes and the scenes on your wheel (shift-right-click mutes). When a line waits outdoors for your next key press, a small card shows it: click it to say the line, drag it where you like, or drop the line.
- **Emote browser.** The emote picker shows each emote's mood, lists your favorites and recently used emotes first, and narrows to a mood when you type its name (happy, sad, rude and so on). Right-click an emote to make it a favorite.
- **Keys for a whim.** Key bindings (under Mummer in the game's key bindings) say a line from a random scene, show a quirk from the Quirks scene, or do a random emote from your favorites, or from the friendly, happy and silly ones when you have none. Up to ten favorite scenes, chosen in Settings, get keys of their own, and another key opens the emote search.
- **Zone lore.** Three short tales for each of 79 zones and capitals in the Eastern Kingdoms, Kalimdor, Outland, Northrend and Pandaria. `{lore}` puts one in a line, the "Local lore" starter scene tells one in /say (put it on the wheel or give it a moment), and `/mum lore` prints one for you. Every tale you hear goes into the lore journal (the Journal view, or `/mum journal`), zone by zone, so you can see which ones you have yet to hear. Tales are keyed by English zone names, so on other client languages `{lore}` stays empty for now.
- **Starter and class scenes.** Eight starter scenes (Greeting, Farewell, Combat, Tavern, Local lore, Quirks, Critter and Corpse; `/mum starters` adds any a voice lacks), a home-ground and racial scene for every race, a fused race-and-class scene (for example "Darkspear Priest") played on login, and scenes for your class's signature spells - all yours to change. Class scenes come installed with a new voice; `/mum classes off` removes the untouched ones.

## Getting started

Install Mummer from [CurseForge](https://www.curseforge.com/wow/addons/mummer) or from the zip on the GitHub releases page. The first time you open it, a short setup asks for a personality, a dialect and the wheel key; skip it if you like, and `/mum setup` brings it back.


1. Type `/mum` (or `/mummer`), press Escape and choose Mummer, or click the minimap button or the Mummer launcher on your data bar, to open the window.
2. Pick a scene in the list, or add one, and write the lines your character says, one per row. "Paste many" takes a block of text and makes one line of each row.
3. Under When, choose "+ Add a moment" and pick when the scene should speak, for example "I enter combat". Test shows what it would say.
4. Open the Wheel view from the sidebar, put scenes and emotes in its slots and choose a key to hold for the wheel.
5. For an accent, choose a built-in under Speech dialect (Settings, Voices), or open the Dialect page in the sidebar to build your own from words and letter sounds, with the preview underneath.

## Commands

| Command | What it does |
| --- | --- |
| `/mum` | Open or close the window (`/mummer` works everywhere `/mum` does). |
| `/mum <scene>` | Say the next line of a scene, for example `/mum Greeting`. Put it in a macro of your own. |
| `/mum mute` | Turn every moment off, or back on. The wheel and `/mum <scene>` still speak. |
| `/mum ic`, `/mum ooc` | Say you are in character, or out of character (moments marked "only in character" go quiet). |
| `/mum voice <name>` | Switch to another voice; without a name, list them. |
| `/mum pace quiet` | Choose a pacing preset: `quiet`, `moderate`, `chatty` or `custom`. |
| `/mum log` | Print the last ten things Mummer did or did not say, and why. |
| `/mum test <scene>` | Show the scene's next line in your own chat, without saying it. |
| `/mum export` | Export the active voice as text; `/mum export <scene>` exports one scene. |
| `/mum import` | Paste a voice or scene someone shared. |
| `/mum link` | Link your current roleplay profile (MyRolePlay, Total RP 3, Kinship or XRP) to the active voice; `/mum link dismiss` carries on without linking. |
| `/mum classes on` | Add the premade scenes for your class (`/mum classes off` removes them). |
| `/mum personality <name>` | Give this voice a personality preset; `/mum personality` lists them, `profile` takes it from your RP profile's traits and `off` removes it. |
| `/mum lore` | Print a tale about the zone you stand in; `/mum lore say` tells it in /say. |
| `/mum journal` | Open the lore journal: the zone tales you have heard, region by region. |
| `/mum favors` | Open the favor ledger: who buffed, raised or cured you, and what you gave back. |
| `/mum ask` | Whisper your target one polite line asking for a buff their class gives and you lack. |
| `/mum setup` | Open the first-run setup again: personality, dialect and the wheel key. |
| `/mum news` | Show what's new in this release again. |
| `/mum starters` | Add any starter scene this voice doesn't have yet, such as the Local lore, Quirks, Critter and Corpse scenes new in 2.3.0. |
| `/mum random` | Say a line from a scene picked at random; `/mum random emote` does a random emote instead. |
| `/mum quirk` | Play a line from the Quirks scene. |
| `/mum last` | Open the line you said last in the editor, to fix or change it. |
| `/mum theme <name>` | Choose a theme: `storybook`, `modern`, `blizzard`, `ellesmere` or `auto`. |
| `/mum gallery` | Show every widget in one window, for checking a theme. |
| `/mum debug` | Turn debug messages on or off (`/mum debug on`, `/mum debug off`): a chat line for each moment that fires or is skipped and why, and each line sent. `/mum debug report` prints the client, the moments it cannot have and anything the game blocked; `/mum debug reset` forgets what was blocked. |
| `/mum debug menu` | Show what Mummer sees of the Escape menu and its Mummer button (and make the button if it can be made). |
| `/mum debug dialect` | Show what the Dialect page is doing: build it, then report its frame, list and rule counts. |
| `/mumplay` | Show or hide the play prompter (`/mummerplay` works too). |
| `/mumplay stage` | Open the Stage page: your plays, and the company of the play you are in. |
| `/mumplay join`, `/mumplay leave` | Join the play someone in your group offers, or leave the one you are in. |
| `/mumplay cue` | Have your line wait for your key press again after it was put away. |
| `/mumplay places [seconds]` | Director: count down to curtain up (10 seconds unless you give a number). |
| `/mumplay start`, `pause`, `back`, `skip`, `end` | Director: start or go on, pause, go back one row, skip one, or end the play. |

Key bindings (Key Bindings, AddOns, Mummer): "Open Mummer", "Hold for the wheel", "Say the waiting line", "Say a random line", "Show a quirk", "Do a random emote", "Search emotes", "Show or hide the play prompter", "Buff them back", "Ask my target for a buff" and "Favorite scene 1" to "Favorite scene 10". "Say the waiting line" also says your line in a play.

## Works with

Every addon here is optional. Mummer finds it when it is installed and enabled, and works on its own without any of them.

| Addon | What Mummer does with it |
| --- | --- |
| Total RP 3 | RP names, titles and pronouns in lines, quiet while you are out of character, voices that follow your profile, and Currently text set by a scene. |
| Kinship | RP names, titles and pronouns, quiet while out of character, and voices that follow your profile (Retail and Forever). |
| [XRP](https://github.com/wow-rp-addons/XRP) | **New in 3.0.0.** RP names, titles and pronouns, in-character status (Looking for Contact and Storyteller count as in character), Currently text, and profiles linked to voices. |
| MyRolePlay | RP names, titles and pronouns, quiet while out of character, voices that follow your profile, and Currently text. |
| [Manners](https://github.com/fpsacha/Manners) | **New in 3.0.0.** Manners' own button buffs back and Mummer's card steps aside. Mummer still says your buff back lines in your voice, counts your goals from what Manners does and opens Manners' ledger. With its Services module on, Mummer's services step aside too. |
| [Ultimate Calendar](https://www.curseforge.com/wow/addons/ultimatecalendar) | **New in 3.0.0.** On Classic Era, Season of Discovery, Burning Crusade Classic and Forever, scheduling a play opens its event window filled in, with the invites. |
| EllesmereUI | Mummer draws in its look and follows its accent color. |
| Titan Panel, ChocolateBar, Bazooka | A Mummer launcher on your data bar. |

When several roleplay profile addons are installed, Total RP 3 is followed first, then Kinship, then XRP, then MyRolePlay.

## Supported clients

One download runs on all six: Retail (12.x), Mists of Pandaria Classic, Wrath of the Lich King Classic, Burning Crusade Classic (Anniversary), Classic Era and the WoW Forever client (interfaces 16001 and 16002). A moment whose game events a client lacks is left out there: weather and campfire stories need Forever's `C_Weather` and camping auras, and Kinship RP runs on Retail and Forever.

## Why do lines wait for a key press outdoors?

Outdoors, the game only lets an addon /say, /yell or /e straight from a key press or a mouse click; a moment is an event, which does not count. So when a moment fires outdoors with a Say, Yell or Emote scene (or a line that is only an emote such as /wave), Mummer holds the line for your next key press or click and sends it then, on its own channel and with its emote. If you do nothing it expires after 20 seconds, or up to 2 minutes if you choose (Settings, Speaking outdoors: how long, and whether only the "Say the waiting line" key sends it) and the Activity view says so. If the game blocks a line anyway, the Activity view says that too, and the scene's cooldown does not start.

Inside dungeons and raids, and on Party, Raid and Instance channels, lines go out at once as they are. The context wheel and `/mum <scene>` are key presses themselves, so they say and yell aloud at once everywhere.

## How do plays work with other players?

Every player in the play needs Mummer and must be in the director's party or raid: Mummer's copies talk to each other with addon messages, which the game sends only to a group, a guild or one player. The audience needs nothing: the lines themselves go out in /say, /yell and /e, so everyone nearby sees the play as ordinary chat. A private rehearsal sends them to party or raid chat instead, where only the cast sees them. The game also asks for a key press for every line an addon says outdoors, so a play can never run by itself: when your cue comes, your line waits on the prompter and the waiting line card until you click the card or press the "Say the waiting line" key, however long you take. Any other key or click leaves it waiting, so you can read it first and walk or turn the camera without saying it.

- **Where it works**: anywhere out in the world, in cities and in player housing. During a boss fight, a Mythic+ run or a rated match the game closes chat and addon messages to addons, so a play waits until it is over.
- **Trial and veteran accounts** cannot send addon messages since 12.1.7. They can still join when the director casts them: the others follow them by hearing what they say.
- **Horde and Alliance** cannot read each other's /say, only emotes, so a mixed-faction cast reads best in emotes.
- **Big plays** arrive in pieces, within the game's allowance for addon messages, so a long script takes a little while to reach everyone. A player who already keeps the same play gets nothing sent again. Up to 500 rows and 40 roles a play, and 100 plays an account.
- **Sharing a script** outside the game is plain text: copy it from the script box and paste it into a new play.

## How does buffing back work?

When somebody else's buff lands on you and your class has a buff for others (Arcane Intellect, Power Word: Fortitude, Mark of the Wild, a paladin's blessings, Skyfury, Blessing of the Bronze, Battle Shout and the like), the buff back card shows who it was and what you can give them. Click it, or press the "Buff them back" key (Key Bindings, under Mummer), and it targets them, casts your buff and gives your own target back. Its close button lets the favor go; drag it with the right button to move it.

- **Only a key press or a click casts.** The game lets an addon cast only through its own secure button, so the card is Mummer's one secure frame. In a fight the game freezes it: whoever it showed at the pull stays until the fight ends.
- **Targeting is by name**, then your target comes back. Somebody the game has no name for (a passer-by it gives no unit for) cannot be buffed back.
- **A favor is offered for an hour.** Mana-only buffs are not offered to somebody with no mana bar, nor a buff they already wear.
- **The favor ledger** (the Favors page, or `/mum favors`) lists who buffed, raised or cured you and what became of each: owed, returned (and with what), let go or thanked. Cures are heard from the combat log, so on Retail 12 and Forever, where it is closed to addons, they are not kept.
- **Asking**: `/mum ask`, the "Ask my target for a buff" key or the Favors page's Ask my target whispers your target one polite line for a buff their class gives and you lack.
- **Thanks**: the "Someone resurrects me" and "Someone cures me" moments say a line of your choice to whoever did it, as "Someone buffs me" already does.
- **Blessings**: a paladin's Blessings button on the Favors page picks the blessing each class is given first (Might for those who fight with weapons and Wisdom for those who live by mana, until you pick).
- **Services**: when somebody asks in chat for water, a portal or a summon that you can give, the card offers it for two minutes, ahead of any favor. A click casts the portal or the summoning ritual on them; for water it targets them and casts your conjuring spell, and you open the trade.
- **Lines**: `/mum classes on` adds a scene for your class that thanks whoever you buff back, in your voice's accent and with your RP name. The "I buff someone back" moment can say any scene of yours.
- **Goals** (the Favors page's Goals tab): buffing back, being buffed, raised or cured, asking, and finishing and scheduling plays count toward goals. Each goal gives points, the points give a rank (Stranger to Paragon), and three weekly goals change every Monday.
- **With Manners installed and enabled**, its own button buffs back and Mummer's card stays off. Mummer still says your buff back lines in your voice and counts your goals from what Manners does, and the Favors page opens Manners' ledger. With Manners' Services module on, Mummer's services step aside.
- Switch the card or the services off on the Favors page. Buffing back, blessings, services and goals are adapted from Manners by Sacha (MIT license).

## Can Mummer switch voice by itself?

Yes: Settings, "A voice for each place", picks a voice for the world, dungeons, raids, and battlegrounds and arenas. Mummer switches this character to it on going into that kind of place. A voice you choose by hand stays until you go somewhere else, and a place with no voice picked keeps the voice you have.

## How do I put a play on the calendar?

Open the Stage page's Schedule tab, pick the play, the day and the time (realm time, as the calendar shows it), and who it is for: the players you name (Add my group fills in your party or raid) or your guild, as a sign-up event. Tick "Actors may invite others" and the invited players are made the event's moderators once the calendar has it, so they can invite more people.

- **Retail and Mists**: Schedule fills in the event on the game's own calendar, and Save to calendar puts it there. The game lets an addon save an event only from a click, so it is a second button.
- **Classic Era, Season of Discovery, Burning Crusade Classic and Forever**: with [Ultimate Calendar](https://www.curseforge.com/wow/addons/ultimatecalendar) installed, Schedule opens its event window filled in, with the invites, and you press Create there. Without it, Mummer uses the game's calendar functions where the client has them.
- The plays you scheduled are listed on the left until their time has passed. Click one to fill in the form from it again, open its play, or forget it.

## If something is blocked

If the game says Mummer "has been blocked from an action only available to the Blizzard UI", Mummer notes what it was doing at that moment and prints a line saying so. Type `/mum debug report` to see it, with your client's version and build and the moments this client cannot have. A feature the game forbade (a key binding, a keyboard hook, an event) is left off on that game build from then on; `/mum debug reset` lets Mummer try it again. On Retail 12 and the Forever client the combat log is closed to addons, so the kill moments (and the kill counter) are not offered there.

For more detail, type `/console taintLog 1`, `/reload`, play until the message appears, then look in `Logs/taint.log` in your World of Warcraft folder. `/console taintLog 0` turns it off again. Please include the report and the log in a GitHub issue.

## MyRolePlay, Total RP 3, Kinship and XRP

All four are optional. When any is loaded:

- Lines can use your RP name and title and your target's RP name, race, class and pronouns, falling back to the game's own names.
- A voice can be linked to a roleplay profile; switching profile switches voice. Switching to a profile with no linked voice prints a notice with a link (or `/mum link`) and pauses "only in character" moments until you link one or dismiss it.
- Setting your status to Out Of Character silences "only in character" moments; `/mum ic` and `/mum ooc` override it until your status next changes, and set your status in the followed addon too. Out of character, your typed chat keeps no accent.
- A scene with text in its RP Currently box puts that text in your Total RP 3, XRP or MyRolePlay profile's Currently field each time it is said.
- Pronouns come from the target's profile when Mummer recognizes them, otherwise they/them and a neutral word you choose per voice ("friend" by default). They are never guessed from a character's looks.

When several are installed, Total RP 3 is followed first, then Kinship, then XRP, then MyRolePlay. Profiles are followed by name, so renaming a profile in any of them breaks its link until you link it again with `/mum link`. In Total RP 3, pronouns are read from the profile's pronouns misc info entry, and your status is its In Character switch. In Kinship, your status counts as in character while it is In Character or Looking for RP, and other players are read from the MSP fields they broadcast, with Kinship's title-before-the-name put back in front of their name. In XRP, your status counts as in character for In Character, Looking for Contact and Storyteller, and setting IC or OOC in Mummer sets it through XRP's own status.

## EllesmereUI

With EllesmereUI installed and its skinning on for Mummer, the "Automatic" theme draws Mummer in EllesmereUI's look and follows its accent color as you change it. You can still choose another theme in Settings or with `/mum theme`.

## Roadmap

- Translations: every English phrase goes to the CurseForge localization page with each release, and translations made there go into the next one. Help is welcome.

Ideas and moment requests are welcome as GitHub issues.

## Credits and license

Mummer is released under the MIT license (see `LICENSE`). Buffing back, the favor ledger and the class buff list are adapted from [Manners](https://github.com/fpsacha/Manners) by Sacha, also under the MIT license (Copyright (c) 2026 Sacha). Want to help? See [CONTRIBUTING.md](CONTRIBUTING.md).
