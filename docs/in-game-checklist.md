# In-game checklist

What the headless tests cannot prove. Copy the folder to `Interface/AddOns/Mummer` and walk this list on each client: Retail, Mists of Pandaria Classic, Classic Era, Wrath/Cata Classic as released, TBC Anniversary and the Forever client. Tick per client.

## Loading

- [ ] The addon loads without errors and no Lua error popup appears (turn on script errors with `/console scriptErrors 1`).
- [ ] `/run print(select(4, GetBuildInfo()))` matches the TOC interface line on the Forever client.
- [ ] A new character starts with the four starter scenes: Greeting, Farewell, Combat, Tavern.

## Speaking

- [ ] `/mum Greeting` speaks a line.
- [ ] A triggered Say line outdoors goes out on the next key release and on the next world click, and not without one.
- [ ] The Speak key option: with it on, only the binding sends a held line.
- [ ] Nothing is sent after 8 seconds of a line being held.
- [ ] A triggered line in a dungeon sends at once.
- [ ] `/mum log` explains a lost roll (chance, cooldown, and so on).
- [ ] A line containing "|" (for example "this | that") is said with the pipe and no "Invalid escape code" error.
- [ ] A Party scene played while not in a group says nothing and `/mum` reports that you are not in that group.
- [ ] A cross-realm player's name (a whisper or emote from another realm, or a cast at them) is spoken without the realm.
- [ ] A `/reload` in combat loads without errors and the speak key still works once combat ends.

## Moments (each fires once)

- [ ] Mount and dismount.
- [ ] Entering a new zone.
- [ ] Arriving by portal, hearthstone or boat fires the zone moment for the place you arrive in, about six seconds after the loading screen, once; a `/reload` in the same city does not.
- [ ] Targeting an NPC; the distance band on `target.npc` behaves (near, far) out of combat for an NPC that is not in your group (CheckInteractDistance brackets: 10, 11, 28 yards).
- [ ] Low health on Retail: in combat, where health values are hidden, the game's red low-health edge (`LowHealthFrame`) appearing fires the low-health moment once.
- [ ] Combat inside an instance (a dungeon pull with kills) runs with no Lua errors, and a kill moment fires where the combat log is readable.
- [ ] Casting a spell (a cast at a target names the target).
- [ ] Gathering: herbs, mining ore, fishing. The gathering spell ids were written from memory in Tasks 10 and 12: verify each fires the gather moment.
- [ ] Eating and drinking: the Food and Drink aura detection (Tasks 10 and 12, from memory) fires the eat moment once.
- [ ] Emote at me (have another player emote at you).
- [ ] Hearthing: `HEARTHSTONE_BOUND` is received when you set your hearth at an inn and the hearth moment still works.
- [ ] A holiday moment: the calendar holiday read does not move or open the calendar UI.
- [ ] Level up gives the level in `{player.level}`.

## Pacing

- [ ] `/mum pace quiet`, `moderate`, `chatty` and `custom` each change how often lines fire (try combat and spell casts over a few minutes).

## With MyRolePlay

- [ ] The RP name appears in a line.
- [ ] Going OOC silences the addon; going IC resumes it.
- [ ] Switching MRP profile switches the voice for a linked profile.

## Premades

- [ ] The class set can be turned on and off and leaves your own scenes alone.
- [ ] Each class scene below is created, and its moment fires on the named spell. A scene whose spell the client does not know is silently left out. The ids were chosen from memory with no network access, so confirm each one resolves to the intended name (`/run print(GetSpellInfo(ID))` or `C_Spell.GetSpellName(ID)`).

| Class | Scene | Spell id | Intended spell |
| --- | --- | --- | --- |
| WARRIOR | Into the Fray | 100 | Charge |
| WARRIOR | Rally Cry | 6673 | Battle Shout |
| WARRIOR | Thunder Underfoot | 6343 | Thunder Clap |
| PALADIN | A Hand Raised | 633 | Lay on Hands |
| PALADIN | Unbroken Light | 642 | Divine Shield |
| PALADIN | Justice Falls | 853 | Hammer of Justice |
| HUNTER | Marked Quarry | 1130 | Hunter's Mark |
| HUNTER | Playing Dead | 5384 | Feign Death |
| HUNTER | Faithful Companion | 136 | Mend Pet |
| ROGUE | Into the Shade | 1784 | Stealth |
| ROGUE | Quick Feet | 2983 | Sprint |
| ROGUE | Light Fingers | 921 | Pick Pocket |
| PRIEST | Sheltering Light | 17 | Power Word: Shield |
| PRIEST | Gentle Mending | 139 | Renew |
| PRIEST | Return to Us | 2006 | Resurrection |
| SHAMAN | Sky Fury | 403 | Lightning Bolt |
| SHAMAN | Tide of Mending | 331 | Healing Wave |
| SHAMAN | Wolf Spirit | 2645 | Ghost Wolf |
| MAGE | Flame in Hand | 133 | Fireball |
| MAGE | A Step Away | 1953 | Blink |
| MAGE | A Small Transformation | 118 | Polymorph |
| WARLOCK | Shadow Gift | 686 | Shadow Bolt |
| WARLOCK | Whispers in the Dark | 5782 | Fear |
| WARLOCK | A Small Servant | 688 | Summon Imp |
| DRUID | Moonlit Strike | 8921 | Moonfire |
| DRUID | Growing Things | 774 | Rejuvenation |
| DRUID | Wild Blessing | 1126 | Mark of the Wild |
| DEATHKNIGHT | Pulled Close | 49576 | Death Grip |
| DEATHKNIGHT | Cold Resolve | 48707 | Anti-Magic Shell |
| DEATHKNIGHT | Grim Ground | 43265 | Death and Decay |
| MONK | Open Palm | 100780 | Tiger Palm |
| MONK | Tumbling Step | 109132 | Roll |
| MONK | Calm Breath | 116670 | Vivify |
| DEMONHUNTER | Burning Dash | 195072 | Fel Rush |
| DEMONHUNTER | Sharpened Sight | 188501 | Spectral Sight |
| DEMONHUNTER | Wreathed in Fire | 258920 | Immolation Aura |
| EVOKER | Ember and Leaf | 361469 | Living Flame |
| EVOKER | Lifted on Wing | 358267 | Hover |
| EVOKER | Azure Edge | 362969 | Azure Strike |

## UI

- [ ] The addon list shows the Mummer icon (`## IconTexture`, `Media/icon.tga`) on every client that draws one.
- [ ] The TGA textures load: `/run local t=UIParent:CreateTexture() t:SetSize(256,256) t:SetPoint("CENTER") t:SetTexture("Interface\\AddOns\\Mummer\\Media\\logo")` shows the logo, not a green square. Repeat for `parchment`, `ring`, `glow`.
- [ ] Storybook: the parchment tiles with no visible seams (`SetHorizTile`/`SetVertTile`) and takes the page colour.
- [ ] Storybook: the heading font is Morpheus (`Fonts\\MORPHEUS.TTF`) and Modern Dark's is Arial Narrow (`Fonts\\ARIALN.TTF`) on each client; on a non-Latin client (koKR, zhCN, zhTW, ruRU) text still draws, in the client's own font.
- [ ] Blizzard theme: `Interface\\DialogFrame\\UI-DialogBox-Background` draws behind the window on every client.
- [ ] Flat colours draw on every client (`Texture:SetColorTexture`; where it is missing the addon uses `Media/white.tga`).
- [ ] Borders are crisp, even lines at any UI scale (`GetPhysicalScreenSize` pixel snapping; on a client without it borders may blur at odd scales).
- [ ] Switching theme repaints everything at once with no Lua error.
- [ ] Buttons (`/mum gallery` once it exists): hover tints the button and its edge, pressing darkens it and nudges the text, and a caption too long for its button ends in an ellipsis inside the button on every client (`FontString:GetUnboundedStringWidth`; where it is missing a fitted button may come out narrow).
- [ ] A disabled button is faded, ignores clicks and still shows its tooltip (`Button:SetMotionScriptsWhileDisabled`; where it is missing a disabled button has no tooltip).
- [ ] Tooltips appear to the right of the widget under the mouse, wrap long text, and go away on leaving it and when its window closes (`GameTooltip:SetOwner`, `AddLine` with wrap, `IsOwned`).
- [ ] A tooltip on something that is not a button (a label, a row) appears without the frame swallowing clicks meant for what is under it (`Frame:EnableMouseMotion`; where it is missing the frame takes clicks too).
- [ ] A check toggles on a click of its box and of its label, and its mark fills the box evenly.
- [ ] A wrapped label inside a resized area re-flows and keeps its height right (`OnSizeChanged` and `FontString:GetStringHeight`).
