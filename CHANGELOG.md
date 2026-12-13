# Changelog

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
