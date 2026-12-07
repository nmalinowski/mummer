# Mummer

Mummer gives your World of Warcraft character a voice. You write the lines your character would say, gather them into scenes, and Mummer speaks them at fitting moments: when you mount up, enter a city, target an innkeeper, win a duel. Or hold a key, flick the mouse towards a scene on the context wheel, and let go.

It is for roleplayers who want their character to talk without typing every line, and who never want to hear the same line twice running or spam a busy fight. With MyRolePlay loaded, lines can use RP names and pronouns, and Mummer goes quiet while you are Out Of Character.

<!--
Screenshots to take for this page and the CurseForge page:
1. The scene page in the Storybook theme: lines with variable chips, the live preview, When and On the wheel.
2. The context wheel held open in the world, a suggestion lit and the hub previewing the next line.
3. The moment editor open under a moment row, with a spell filter filled in.
4. Settings: the pacing presets (Quiet, Moderate, Chatty, Custom) and the In character group.
5. The same scene page in Modern Dark, Blizzard and EllesmereUI side by side.
-->

## Features

- **Scenes and lines.** A scene is a pool of lines with a channel (Say, Yell, Emote, Party, Raid, Instance or Auto), an optional emote and cooldown. Every line is said once before any repeats, and never the same line twice running. Variables such as your target's name, the zone or the time of day are picked from a menu and shown as coloured chips; a live preview shows what the next line would say right now.
- **Moments.** Tie a scene to something that happens in the game, written as a sentence: "I enter combat", "I cast a spell", "I gather something", "I enter a place", "I target a character", "Someone emotes at me", "I win a duel", "I gain a level", "I turn in a quest" and many more, each with its own filters. Every moment has a Test button that shows, inside its editor, what would be said; nothing is sent (the scene's own Test prints its next line to your own chat). A moment the client cannot detect is hidden on that client.
- **Voice book.** One window, one page per scene: its lines, its moments and its place on the wheel, all together. The Activity view tells you what was said and why something was not (lost the chance roll, on cooldown, muted, out of character).
- **Context wheel.** Hold the wheel key, point and let go. Eight slots per page, up to ten pages, each holding a scene or an emote. The wheel lights the scene that best fits the moment, and letting go in the centre plays it.
- **Pacing presets.** Quiet, Moderate or Chatty set how often every moment speaks, by family; Custom keeps each moment's own chance and cooldown, and any moment can be pinned to its own timing.
- **Voices.** A voice is a whole set of scenes, moments and wheel. Each character starts with its own; switch, duplicate or share them between characters.
- **Sharing.** Export a voice or a single scene as text and import it on another account; nothing is overwritten without asking.
- **Themes.** Storybook (parchment and ink), Modern Dark, and Blizzard, the game's own look.
- **MyRolePlay.** RP names, titles and pronouns in lines, silence while Out Of Character, and voices that follow your MyRolePlay profile.
- **EllesmereUI.** With EllesmereUI installed, Mummer draws in its look and follows its accent colour.
- **Starter and class scenes.** Four starter scenes (Greeting, Farewell, Combat, Tavern) and optional scenes for your class's signature spells, yours to change.

## Getting started

1. Type `/mum` (or `/mummer`) to open the window.
2. Pick a scene in the list, or add one, and write the lines your character says, one per row. "Paste many" takes a block of text and makes one line of each row.
3. Under When, choose "+ Add a moment" and pick when the scene should speak, for example "I enter combat". Test shows what it would say.
4. Open the Wheel view from the sidebar, put scenes and emotes in its slots and choose a key to hold for the wheel.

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
| `/mum link` | Link your current MyRolePlay profile to the active voice; `/mum link dismiss` carries on without linking. |
| `/mum classes on` | Add the premade scenes for your class (`/mum classes off` removes them). |
| `/mum theme <name>` | Choose a theme: `storybook`, `modern`, `blizzard`, `ellesmere` or `auto`. |
| `/mum gallery` | Show every widget in one window, for checking a theme. |

Key bindings (Key Bindings, AddOns, Mummer): "Open Mummer", "Hold for the wheel" and "Say the waiting line".

## Supported clients

One download runs on all six: Retail (12.x), Mists of Pandaria Classic, Wrath of the Lich King Classic, Burning Crusade Classic (Anniversary), Classic Era and the WoW Forever client (interface 16001). A moment whose game events a client lacks is left out there.

## Why do some lines wait for a key press?

Outdoors, the game only lets an addon Say, Yell or Emote in response to a key press or a mouse click. So when a moment fires outdoors with one of those channels, Mummer holds the line for a few seconds and sends it with your next key press or click (or only on the "Say the waiting line" key, if you prefer, in Settings). If you do nothing it expires and the Activity view says so. Inside dungeons and raids, and on Party, Raid and Instance channels, lines go out at once. The context wheel and `/mum <scene>` are key presses themselves, so they speak at once everywhere.

## MyRolePlay

MyRolePlay is optional. When it is loaded:

- Lines can use your RP name and title and your target's RP name, race, class and pronouns, falling back to the game's own names.
- A voice can be linked to a MyRolePlay profile; switching profile switches voice. Switching to a profile with no linked voice prints a notice with a link (or `/mum link`) and pauses "only in character" moments until you link one or dismiss it.
- Setting your status to Out Of Character silences "only in character" moments; `/mum ic` and `/mum ooc` override it until your status next changes.
- Pronouns come from the target's profile when Mummer recognises them, otherwise they/them and a neutral word you choose per voice ("friend" by default). They are never guessed from a character's looks.

## EllesmereUI

With EllesmereUI installed and its skinning on for Mummer, the "Automatic" theme draws Mummer in EllesmereUI's look and follows its accent colour as you change it. You can still choose another theme in Settings or with `/mum theme`.

## Roadmap

- Let a scene set your MyRolePlay Currently text: tell us if you want it.
- Translations through the CurseForge localisation page (the text is ready for them).

Ideas and moment requests are welcome as GitHub issues.

## For the maintainer

Releases are built by `.github/workflows/release.yml` with the BigWigs packager when a tag such as `v1.0.0` is pushed: it runs the tests, makes a GitHub release with the zip, and uploads to CurseForge (and Wago) only once the project ids are set. Two things to do once:

1. Create the CurseForge project and paste its id into `Mummer.toc`: change the line `# ## X-Curse-Project-ID:` to `## X-Curse-Project-ID: 123456` (your id). For Wago, do the same with `# ## X-Wago-ID:`.
2. Add the repository secret `CF_API_KEY` (a CurseForge API token) under Settings, Secrets and variables, Actions; for Wago also `WAGO_API_TOKEN`.

Then import the phrases from `Locale/enUS.lua` into the CurseForge project's localisation page, so translators can work there; the packager writes their translations into `Locale/locales.lua`. The version in the TOC is `@project-version@`, replaced by the tag when packaged; an unpackaged copy reports "dev".

## Credits and licence

Inspired by SpeakEasy by Finlay McKinnon; Mummer is written from scratch.

Mummer is released under the MIT licence (see `LICENSE`). Want to help? See [CONTRIBUTING.md](CONTRIBUTING.md).
