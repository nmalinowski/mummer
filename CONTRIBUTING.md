# Contributing to Mummer

Thank you for helping. Bug reports, moment ideas, translations and code are all welcome.

## Setup

You need Node.js (20 or later). The tests run the addon's Lua under Fengari with the game's API mocked, so no Lua install or game client is needed.

```
npm install --no-save --ignore-scripts fengari@0.1.5 pngjs
npm test                                  # every tests/*_test.lua, side by side; each prints ALL PASSED (about three minutes)
node tests/run.js tests/wheel_test.lua    # one file
MUMMER_TEST_JOBS=1 npm test               # every file one after another, in one process
npm run textures                          # rebuild Media/*.tga from tools/make_textures.js
```

To try it in the game, copy the folder to `Interface/AddOns/Mummer` (the folder must be named Mummer) and check in the game what the tests cannot prove.

## How the code is laid out

- **Engine** (`Core/`, `Moments/`, `Data/`, `Integrations/`): saved data (`Store`, validated by `Schema`), rotation, variables, the speaker and pacing, moments, suggestions for the wheel, import and export (`Pack`), slash commands. It knows nothing of frames.
- **UI** (`UI/`): the theme registry and themes, the widgets (`UI/Widgets`), the window and its views, the wheel. The UI reads through the engine and changes saved data only by calling `Store` and friends.
- **The Bus** (`Core/Bus.lua`): engine and UI talk through events such as `store.changed`, `settings.changed` and `theme.changed` (`Bus.on`, `Bus.emit`), never by reaching into each other.
- **`ns.Client`** (`Core/Client.lua`): everything that differs between the six clients goes through it, so the rest of the code never checks the client version itself.
- `Mummer.toc` gives the load order: the Core files, `Core/Init.lua` last of them, then the UI. UI files build nothing until first shown.

## Rules

- Lua 5.1 only in addon files: no `goto`, `//`, bit operators, `utf8` or `table.unpack`.
- No libraries, no XML templates, no secure templates; plain `CreateFrame` and the addon's own widgets. One exception: the buff back card (`UI/BuffBack.lua`) is a `SecureActionButtonTemplate` button, because only the game's secure button may cast a spell from a click. It sets its attributes out of combat only, and nothing else is secure.
- Every function the game calls (scripts, events, timers, bindings, slash commands) is wrapped with `ns.Guard.wrap`. A Lua error popup is a bug.
- Never call a protected function, and never show, move or re-parent anything in a way that taints.
- Every string the player sees comes from `ns.L` (`Locale/enUS.lua`), with format strings rather than joined pieces, so it can be translated. `tests/release_test.lua` fails on a key that is used but missing, or defined but never used.
- An API that may be missing on a client is checked before use.
- Tests first: write the failing test, see it fail, then make it pass. `npm test` must print ALL PASSED for every file.

## Adding a moment

1. Write its definition in the right `Moments/*.lua` file: its family (which pacing row it follows), its filters, its sentence ("I open a mailbox"), and the events it needs on each client. Where a client lacks the events, the moment must be unavailable there rather than fail.
2. Give it a silent baseline at world entry: logging in, reloading or a loading screen must not make it fire by itself.
3. Add its strings to `Locale/enUS.lua` (`MOMENT_<type>`, `MOMENT_SENTENCE_<type>` and any filter choices).
4. Write tests that drive it with mocked game events (see `tests/moments_*_test.lua`): it fires once when it should, not at world entry, and not on a client without its events.
5. Say in the pull request what should be checked in the game.

## Adding a theme

A theme is one token table registered with `ns.Theme.register(name, def)`: colours, fonts, textures and metrics, every key defined (see `UI/Themes/Modern.lua`). Add its label to `Locale/enUS.lua` as `THEME_<NAME>` and its file to `Mummer.toc` after the other themes. Widgets repaint themselves on `theme.changed`; nothing else is needed. Use only fonts and textures every client ships, or ones in `Media/`.

## Translating

Translate on the CurseForge project's localisation page; the packager writes the translations into `Locale/locales.lua` when it builds a release. Do not edit the generated blocks in `Locale/locales.lua`. New English phrases go in `Locale/enUS.lua`, which is the source of every phrase.

## Commits and pull requests

Commit messages are one plain sentence saying what the change does ("Add a mailbox moment"). Keep a pull request to one change, with its tests.

## Reporting a bug

Open a GitHub issue with your client (Retail, Classic Era, ...) and its version, what you did, what you expected, and what happened. If a line was not said, include the output of `/mum log`. If a moment never fires on your client, please say so: some can only be checked in the game.

## Licence

Mummer is MIT licensed. By contributing you agree that your contribution is released under the same licence.
