# Mummer

Mummer gives your World of Warcraft character a voice. You write the lines your character would say, gather them into scenes, and Mummer speaks them at fitting moments: when you mount up, enter a city, target an innkeeper, win a duel. Or hold a key, flick the mouse towards a scene on the context wheel, and let go.

It is for roleplayers who want their character to talk without typing every line, and who never want to hear the same line twice running or spam a busy fight. With MyRolePlay, Total RP 3, Kinship or XRP loaded, lines can use RP names and pronouns, and Mummer goes quiet while you are Out Of Character.

## What's new in 4.0.0

### Give someone a turn to answer

Create an **Offer** scene that asks “Need a room?” and a **Price** scene that says “Two silver, {target.name}.” Open **Offer** and select **When**. Under **Conversation replies**, enter `how much`, select **Price** and click **Add reply**. Target a player and use `/mum Offer`. For two minutes after you speak, only that player can trigger the timed reply. Each player has a separate turn. A new scene spoken to that player replaces their turn.

Uncheck **Only after this scene** before adding a rule to listen to everyone nearby. Existing rules keep this behavior. Replies match whole words in nearby speech, yells and emotes. The longest matching phrase gets the first chance. Allow 30 seconds between automatic replies to the same player. Outdoor public lines still wait for your input.

Export the **whole voice** to share linked scenes. Import skips automatic replies unless you enable them. Single-scene exports omit links. Use **Delete** beside a rule to remove it.

### Let the audience decide the ending

Paste this into Stage and rehearse it as the judge. Let the audience make its case, then choose a scene on the prompter or type `/mumplay choose 2` for exile. Hover over a choice to read its full scene name.

```text
JUDGE: How do you find the accused?
[@choose Pardon / Exile]
# Pardon
JUDGE: You are free to go.
[@go Finale]
# Exile
JUDGE: Leave the city by dawn.
# Finale
JUDGE: Court dismissed.
```

Give each destination a unique heading later in the script. Separate two to four choices with `/`. Use `[@go Finale]` to skip other branches or `[@end]` to finish immediately. The director needs 4.0 to run a branching play. Actors still confirm their own lines.

### Tune your reactions

- Under **I meet someone again**, set minimum previous meetings and full days apart. Zero leaves a filter off. Five previous meetings means the sixth encounter can qualify.
- Add **Someone gestures at me** to a scene and clear **Mirror incoming gestures** to answer a wave with your own bow. Scripts keep their own emotes.
- Click **Test** or use `/mum test <scene>` to sample an eligible line or read all script steps locally. Times are the earliest possible cues. Live targets, random choices and key presses can change the result. Commands appear as text only.

## The Mummer window

### A rebuilt EllesmereUI-inspired menu

The window now opens to an **Overview** dashboard with live metric cards, session activity, and four quick-reach switches, beside a grouped left rail (`MENU`, `WORLD`, `CONNECT`) with live count badges and a character/voice switcher card. **Scenes** displays your scenes as a filterable 2-column card grid with sample line previews and inline enable switches. **Voice & Accent**, **Pacing**, **Context Wheel**, **Integrations**, and **Profiles & Themes** each have dedicated rich-panel views, while **Stage**, **Favors**, **Activity**, **Journal**, and **Places & Keys** stay one click away.

### Toggles, filled sliders, segmented tabs and selector cards

Settings use animated pill toggles, filled-track sliders with editable value badges and min/max labels, gliding segmented controls, and styled selector cards for dialects, themes, and voices.

### Polish, in every theme

Every existing theme stays pickable from visual mini-window cards in **Profiles & Themes** (Automatic, Storybook, Modern Dark, Blizzard, and EllesmereUI when installed), and all panels, badges, toggles, sliders and cards re-skin live. Turn on **Reduce motion** and every animation stops at once; a setting always applies the moment you click.

Older releases are listed in [CHANGELOG.md](CHANGELOG.md).

## Features

- **Scenes and lines.** A scene is a pool of lines with a channel (Say, Yell, Emote, Party, Raid, Instance, Auto or "My pet"), an optional emote and cooldown. Every line is said once before any repeats, and never the same line twice running. Variables such as your target's name, the zone or the time of day are picked from a menu and shown as colored chips; a live preview shows what the next line would say right now.
- **Moments.** Tie a scene to something that happens in the game, written as a sentence: "I enter combat", "I cast a spell", "I gather something", "I enter a place", "I enter a district", "I target a character", "Someone emotes at me", "Someone gestures at me", "I win a duel", "I gain a level", "I turn in a quest", "The weather changes", "I sit by a campfire", "Someone buffs me", "Someone whispers to me", "I stand idle", "I am alone", "Someone is nearby", "A crowd gathers", "I receive an item", "I equip an item", "I use a consumable", "My skill goes up", "I visit the bank", "I visit the auction house", "My pet dies", "My pet is badly hurt", "My pet levels up", "My mana runs low", "I land a critical hit", "I interrupt a spell", "A friend comes online", "I learn a new spell", "My reputation rises", "My bags are full", "We defeat a boss", "My gold reaches an amount", "My class power fills up", "I gain a buff", "A buff on me ends" and many more, each with its own filters. Any moment can be kept to one kind of place: out in the world, in a dungeon, in a raid, or in a battleground or arena. Every moment has a Test button that shows, inside its editor, what would be said; nothing is sent (the scene's own Test prints its next line to your own chat). A moment the client cannot detect is hidden on that client.
- **Voice book.** One window, one page per scene: its lines, its moments and its place on the wheel, all together. The Activity view tells you what was said and why something was not (lost the chance roll, on cooldown, muted, out of character), and its Most used button lists the scenes and emotes you play most, ready to put on a new wheel page. Failed plays do not count. A script counts once when it finishes. Each scene has an icon, chosen from the icon picker, and "Put on an action bar" (or dragging the icon) makes an action bar button that plays it.
- **Context wheel.** Hold the wheel key, point and let go. Eight slots per page, up to ten pages, each holding a scene or an emote with its icon. The wheel lights the scene that best fits the moment, and letting go in the center plays it. Hover over a slot in the Wheel view to read its full name. Name pages there and a ring of page tabs shows inside the wheel; point at a tab for a moment to turn to it. In Settings, a quick tap of the wheel key can play the suggestion (as before) or keep the wheel open so you can click a slot.
- **Pacing presets and a chatter budget.** Quiet, Moderate or Chatty set how often every moment speaks, by family; Custom keeps each moment's own chance and cooldown, and any moment can be pinned to its own timing. On top of that, ordinary and ambient lines spend from a budget that refills over time (a burst of three after quiet still lands, then it settles), so a voice with many moments cannot out-talk its pacing. Alarms and milestones are Urgent and never held back; any moment's priority can be set in its editor. Custom sets how fast the budget refills. Settings > Pacing can also hold automatic lines back where you choose - raids, raids and battlegrounds, or every instance - while the wheel and /mum still speak when you use them.
- **Voices and dialects.** A voice is a whole set of scenes, moments and wheel. Each character starts with its own; switch, duplicate or share them between characters. A voice can also have an accent: Mummer writes lines in plain language and speaks them as any playable race - 30 built-in dialects covering Darkspear and Stranglethorn Troll, Zandalari, Orc, Mag'har, Tauren, Tauren (Moo), Highmountain, Forsaken, Human, Dwarf, Dark Iron Dwarf, Gnome, Mechagnome, Night/Blood/Void Elf, Elf, Nightborne, Draenei, Lightforged, Pandaren, Kul Tiran, Dracthyr, Earthen, Skyborne, Worgen, Goblin, Vulpera and Pirate - each with 200+ dictionary entries and phonetic letter rules, so unlisted words still come out accented. Tauren (Moo) is the playful one: cow puns and herd talk (`hello` becomes `moo-llo`, `amazing` becomes `a-moo-zing`), words that start with "mo" drawn out (`more` becomes `mooore`), and now and then a "Moo." of its own after a sentence, at most one a line. Or build a dialect of your own on its own Dialect page: rows of words and phrases, rows of letter sounds (`th` = `d`, `ing` = `in'`), a search, paste a list, copy a built-in dialect as a starting point, and a live preview; the first rule names it and adds it to the Speech dialect list beside the built-ins. Accent strength (0-100%) and which typed-chat channels it applies to (Say/Yell, emotes, party/raid/instance, guild, whispers) are per voice. It intercepts what you type before it is sent, so no separate accent addon is needed; "Rewrite as I type" dialects each completed word live in the box, or leave it off and the whole line is dialected when you press Enter. Shorthand and common slang are understood as well (`u` becomes `ya` in Troll, `any1` becomes `anyone`, `sus` becomes `suspicious`), and chat links - items, quests, professions, spells, achievements, players, battle.net - are passed through untouched, code and display text alike. In an emote, only the speech in double quotes is dialected; the action around it stays plain so everyone can read it. A voice can also let its body show in its lines, on top of any accent: "Slur my lines when I'm drunk" slurs them more at each stage the game tells you of (tipsy, drunk, smashed), with dragged-out words and hiccups, and "Falter when I'm badly hurt" breaks them up with pauses and stammers below a third of your health. Both are off until you switch them on, and both leave names, links and commands alone.
- **Your pet speaks.** A scene sent to "My pet" is your pet's or companion's: its lines go out as your emote about it (`growls. "Back off."` reads `Name 's Fang growls. "Back off."`), with no accent of yours, and a line in quotes alone becomes `says, "..."`. With no pet or companion out, the scene stays quiet. `{pet.name}` puts your pet's name in any line.
- **Composed and scripted scenes.** A line can be assembled from lead, speech and close pools, so it sounds freshly worded every time; a scene can instead play timed steps in order (say this, wait, emote that). A step can also run a slash command that another addon added, such as one that summons a mount or changes an outfit. Scripts cannot run game commands or Mummer commands such as `/mum` and `/mumplay`. Imports skip command steps. Lines can also carry conditions — only at a level, only in combat, only for strangers or old friends, only in a mood — written as `!level`, `!combat`, `!target`, `!met` and `!moodmin` rows in the line editor.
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
4. Open the Wheel view from the sidebar, put scenes and emotes in its slots and choose a key to hold for the wheel. If the game blocks the change or save, open **Key Bindings** and find **Mummer** under **AddOns**.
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
| `/mum test <scene>` | Rehearse an eligible line or a complete script in your own chat. |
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
| `/mum random` | Say a line from a random scene. Use `/mum random emote` for a random emote. Other arguments show usage without sending anything. |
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
| `/mumplay places [seconds]` | Directors can omit the number for a 10-second countdown, use a fraction such as `0.5`, or use `0` to start immediately. Invalid input leaves the play unchanged. |
| `/mumplay choose <number>` | Choose a branch as director, starting at 1. |
| `/mumplay start`, `pause`, `back`, `skip`, `end` | Directors can start or resume, pause, go back one row, skip one, or end the play. Extra arguments show usage and leave the play unchanged. |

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

If a script loses its group channel during a wait, it stops. This also applies to Auto. A waiting “My pet” line or script stops if the pet disappears or its name changes.

Hover over a shortened line on the waiting card to read the full text. If you change the "Say the waiting line" key, the card and prompter update while the line waits.

## How do plays work with other players?

Every player in the play needs Mummer and must be in the director's party or raid: Mummer's copies talk to each other with addon messages, which the game sends only to a group, a guild or one player. The audience needs nothing: the lines themselves go out in /say, /yell and /e, so everyone nearby sees the play as ordinary chat. A private rehearsal sends them to party or raid chat instead, where only the cast sees them. The game also asks for a key press for every line an addon says outdoors, so a play can never run by itself: when your cue comes, your line waits on the prompter and the waiting line card until you click the card or press the "Say the waiting line" key, however long you take. Any other key or click leaves it waiting, so you can read it first and walk or turn the camera without saying it.

If you dismiss your line, cast updates leave it put away. Click **Cue again** or type `/mumplay cue` to bring it back while the line is still yours.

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
