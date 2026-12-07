# In-game checklist

What the headless tests cannot prove. Copy the folder to `Interface/AddOns/InCharacter` and walk this list on each client: Retail, Mists of Pandaria Classic, Classic Era, Wrath/Cata Classic as released, TBC Anniversary and the Forever client. Tick per client.

## Loading

- [ ] The addon loads without errors and no Lua error popup appears (turn on script errors with `/console scriptErrors 1`).
- [ ] `/run print(select(4, GetBuildInfo()))` matches the TOC interface line on the Forever client.
- [ ] A new character starts with the four starter scenes: Greeting, Farewell, Combat, Tavern.

## Speaking

- [ ] `/inchar Greeting` speaks a line.
- [ ] A triggered Say line outdoors goes out on the next key release and on the next world click, and not without one.
- [ ] The Speak key option: with it on, only the binding sends a held line.
- [ ] Nothing is sent after 8 seconds of a line being held.
- [ ] A triggered line in a dungeon sends at once.
- [ ] `/inchar log` explains a lost roll (chance, cooldown, and so on).

## Moments (each fires once)

- [ ] Mount and dismount.
- [ ] Entering a new zone.
- [ ] Targeting an NPC; the distance band on `target.npc` behaves (near, far).
- [ ] Casting a spell (a cast at a target names the target).
- [ ] Gathering: herbs, mining ore, fishing. The gathering spell ids were written from memory in Tasks 10 and 12: verify each fires the gather moment.
- [ ] Eating and drinking: the Food and Drink aura detection (Tasks 10 and 12, from memory) fires the eat moment once.
- [ ] Emote at me (have another player emote at you).
- [ ] Hearthing: `HEARTHSTONE_BOUND` is received when you set your hearth at an inn and the hearth moment still works.
- [ ] A holiday moment: the calendar holiday read does not move or open the calendar UI.
- [ ] Level up gives the level in `{player.level}`.

## Pacing

- [ ] `/inchar pace quiet`, `moderate`, `chatty` and `custom` each change how often lines fire (try combat and spell casts over a few minutes).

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
