# In-game checklist

What the headless tests cannot prove. Copy the folder to `Interface/AddOns/Mummer` and walk this list on each client: Retail, Mists of Pandaria Classic, Classic Era, Wrath/Cata Classic as released, TBC Anniversary and the Forever client. Tick per client.

## Loading

- [ ] The addon loads without errors and no Lua error popup appears (turn on script errors with `/console scriptErrors 1`).
- [ ] `/run print(select(4, GetBuildInfo()))` matches the TOC interface line on the Forever client.
- [ ] A new character starts with the four starter scenes: Greeting, Farewell, Combat, Tavern.

## Speaking

- [ ] `/mum Greeting` speaks a line.
- [ ] Outdoors, a triggered Say, Yell or Emote line (a spell cast, a target change from a right-click) waits for your next key press or click, then goes out as a real /say, /yell or /e with its emote (/wave and the like) on the next key release and on the next world click, and not without one; no "action blocked" in chat and no ADDON_ACTION_BLOCKED for Mummer in the taint log (`/console taintLog 1`), on every client.
- [ ] Outdoors, a line that is only an emote token (`DoEmote`, or `C_ChatInfo.PerformEmote` where it exists) waits the same way and does the emote on the next key release or click.
- [ ] The Speak key option: with it on, only the binding sends a held line.
- [ ] Nothing is sent after 8 seconds of a line being held (the Settings slider changes it); the Activity view says it was not said in time.
- [ ] If the game blocks a line anyway: the Activity view says "The game blocked the line", the scene's cooldown does not start, debug messages do not say it was sent, and the "blocked" chat notice appears a moment later (printed on the next frame, not inside the game's block handler).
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

## Debug mode and blocked actions

- [ ] Login on Retail 12 and the Forever client shows no "blocked from an action only available to the Blizzard UI" message, and `/mum debug report` lists "I kill an enemy" as not available because the game closes COMBAT_LOG_EVENT_UNFILTERED to addons.
- [ ] `/mum debug report` prints the client flavour, version, build and interface (matching `/run print(GetBuildInfo())`), "Nothing has been blocked." and "Nothing is switched off on this build."
- [ ] `/mum debug` turns debug messages on (and says so); a moment firing prints `Mummer debug: <type> -> <scene>: ...`, a skipped one says why (chance, cooldown, held back, muted, out of character), and a line sent prints its channel, whether it came from a key press, and whether it went as it is or was held for a key press; a line the game blocked says so instead. `/mum debug off` stops them.
- [ ] Settings, Troubleshooting: the "Debug messages" check follows `/mum debug`, and "Show report" prints the same report.
- [ ] If the game does block something: one chat line names the function and what Mummer was doing; the report lists it with the build; after a `/reload` on the same build the feature is left off (for the keyboard hook: a waiting line goes with a click or the Speak key; for the wheel's page keys: pages turn with the mouse wheel; for binding the wheel key: set it in Key Bindings); `/mum debug reset` and a `/reload` try it again.
- [ ] With `/console taintLog 1` and a `/reload`, `Logs/taint.log` names nothing of Mummer's during normal play.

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

A pass over the whole interface before each release, on each client:

- [ ] The window opens with `/mum` in each theme (Storybook, Modern Dark, Blizzard, and EllesmereUI where installed) with nothing drawn outside it.
- [ ] Resize from the grip to the smallest and largest size and change the window scale in Settings: nothing overlaps or is cut off, and the size and scale survive `/reload`.
- [ ] Text entry: typing a line, a scene name and the filter; Escape gives up the box first, then closes what is open; afterwards movement keys move the character.
- [ ] Menus and pickers opened near each screen edge (move the window into each corner) stay on screen.
- [ ] The wheel key: hold opens the wheel at the pointer, letting go chooses and closes it; a tap plays the suggestion or nothing.
- [ ] The wheel in combat: opens, chooses and closes with no "action blocked" message; keys 1 to 9 are left to the action bars.
- [ ] EllesmereUI: changing its accent colour recolours an open Mummer window at once.
- [ ] The minimap button: drag, click, right click and tooltip.
- [ ] Fonts on a non-English client (deDE or frFR for accents; koKR, zhCN, zhTW or ruRU for other scripts): every label draws, no boxes or missing letters.
- [ ] The addon list shows Mummer under the Roleplay category on Retail (`## Category-enUS`); other clients ignore the field.
- [ ] A packaged zip from the release workflow loads, and on a translated client (once translations exist) shows translated text, including the key binding names.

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
- [ ] A text box (`/mum gallery` once it exists) never takes the keyboard by itself, shows its placeholder only while empty and unfocused, and gives the keyboard back on Enter, on Escape (which also puts the old text back) and when its window closes: afterwards movement keys move the character.
- [ ] Pasting a long text with accented or non-Latin letters into a box with a limit leaves whole letters only, never a broken last one, and the cursor ends up somewhere sensible. Typing or inserting a variable into a full box adds nothing and never cuts the end of the text (`EditBox:SetMaxBytes` set one byte above the limit, since the client lets one byte fewer in; `EditBox:Insert` into a full box).
- [ ] A number-only box refuses letters as they are typed (`EditBox:SetNumeric`; where it is missing they vanish a moment after).
- [ ] The multi-line text box grows down as lines are added, scrolls with the mouse wheel and follows the cursor when typing past the bottom (a multi-line `EditBox` sizing itself to its text inside a plain `ScrollFrame`, `OnCursorChanged`, `GetVerticalScrollRange`); a click below the last line focuses it; its byte counter updates as you type and turns red when full.
- [ ] Inserting a variable into the multi-line box puts it at the cursor, also after the box lost focus to the menu (`EditBox:Insert`).
- [ ] A slider follows the mouse while the button is held, stops when it is released even off the slider (`IsMouseButtonDown`), and moves one step per notch of the mouse wheel without also zooming the camera.
- [ ] A menu opens under its button, flips above or to the left at the screen's edges, matches the window's scale, and closes on a click anywhere else, on Escape, and when its window closes.
- [ ] Escape with a menu or a confirm question open closes only that: the window behind stays and the game menu does not open (`Frame:EnableKeyboard`, `SetPropagateKeyboardInput` set per key in `OnKeyDown`). Every other key still works while a menu is open (walk with a menu open).
- [ ] In combat a menu still opens and closes with no "action blocked" message. In combat, Escape with a menu, the emote picker or a question open closes only that and not the window: while one is open the window is out of `UISpecialFrames` and the popup's full-screen frame (`MummerMenuCatcher`, `MummerPickerCatcher`, `MummerConfirmShade`) is in it, so the game's own Escape (`CloseSpecialWindows`) closes the popup; the window goes back in a frame later and the next Escape closes it. Check that no "action blocked" message appears and the game menu does not open.
- [ ] A menu of more than 16 items scrolls with the mouse wheel and its thin scrollbar; a submenu opens beside its item on hover and on click, on the left when there is no room on the right.
- [ ] The confirm question dims the screen, blocks clicks on everything behind it, and sits above the menu and the main window (`FULLSCREEN_DIALOG` strata and frame levels).
- [ ] A long list scrolls three rows per notch, its scrollbar thumb can be dragged and tracks the position, and rows of different heights never overlap or stick out of the list.
- [ ] Chips: a line typed with `|cffff0000red|r` or `a | b` shows exactly as typed, and `{target.name}` shows as its label in the theme's chip colour in square brackets (FontString colour codes, `||` drawn as one pipe).
- [ ] The variable menu (`/mum gallery`, "Insert variable") lists every variable under its heading and scrolls to the last ones.
- [ ] The emote picker lists the client's own emotes (built from the `EMOTE<n>_TOKEN` and `EMOTE<n>_CMD1` globals, n up to 700) in the client's language on every client; typing filters it, Enter takes the first match, Escape and a click elsewhere close it without picking, and afterwards movement keys move the character.
- [ ] The scene picker lists the active voice's scenes and scrolls past 16.
- [ ] `/mum gallery` opens every widget; the window drags, Escape closes it, and its theme dropdown repaints everything at once. `/mum theme modern` (and the other names, and `auto`) switches theme.
- [ ] EllesmereUI (`EllesmereUI.RegisterSkin`, skin facade apiVersion 4): with it installed and its skinning on for Mummer, "auto" draws the EllesmereUI theme from `S.GetAccentColor`, `S.GetPanelColor` and `S.GetFont` after login; changing the accent colour in EllesmereUI's options recolours Mummer at once (`S.OnLooksChanged`); with Mummer turned off under Blizzard Skins+ > Window Skins > Third-Party Addons (and a reload) Mummer draws Storybook and "EllesmereUI" is not offered. Without EllesmereUI no error and no such theme.
- [ ] The window (`/mum`, the "Open Mummer" key binding, the minimap button) opens and closes, also in combat with no "action blocked" message; it sits above other windows (HIGH strata) and below menus and questions.
- [ ] The window moves by its title bar, resizes from the bottom right grip between 720 x 460 and 1400 x 1000 and no further (`Frame:SetResizeBounds`; on a client without it `SetMinResize`/`SetMaxResize`, and the size is held to the limits on release either way), stays on the screen while moved (`SetClampedToScreen`), and comes back at the same place, size and scale after `/reload`.
- [ ] Escape closes the window through `UISpecialFrames`; with the filter box focused the first Escape only lets go of the box, and with the voice menu open it only closes the menu.
- [ ] The sidebar: the voice name opens the voice menu and switching voice redraws the list; the dot and its word follow `/mum ic` and `/mum ooc` and a click switches them; while Paused a click unmutes (muted) or opens Settings' In character group (link-paused), as its tooltip says; "follows MyRolePlay" shows for a voice with a linked profile; a long scene name ends in an ellipsis before the line count; a scene with no lines turned on shows the warning mark; the filter narrows the list as you type.
- [ ] The minimap button sits on the minimap's edge, drags round it with the left button (`RegisterForDrag`, `OnDragStart`/`OnDragStop`; a drag is never a click, also one let go of over the button), keeps its place after `/reload`, opens and closes the window on a left click and mutes or unmutes on a right click (`Button:RegisterForClicks`) without a chat line, and its tooltip (redrawn at once) and the sidebar show the new state. `Window.setScale` keeps the window's top left corner in place on screen. On a square minimap (some UI addons) it may sit off the corner.
- [ ] Where the client has the addon compartment (`AddonCompartmentFrame:RegisterAddon`, Retail; check whether the Classic clients have it), the Mummer entry opens the window on a left click and mutes on a right click; the click's mouse button arrives as `menuInputData.buttonName` or, in the older form, as the second argument.
- [ ] Scene page: a line too long for three rows ends in the client's ellipsis inside its row, and a 255-byte word with no spaces wraps within the page instead of running off it (`FontString:SetNonSpaceWrap`, `SetMaxLines`, a fixed height; where `SetMaxLines` or `GetNumLines` is missing the row height falls back to `GetStringHeight`). The heading's "·" and the "..." menu glyph draw in every theme font.
- [ ] Scene page: the page scrolls with the mouse wheel over any part of it, also over a line row (the rows take no wheel), and the thin bar on the right follows.
- [ ] Scene page: Enter in a line's editor saves without leaving a line break in the text (a multi-line `EditBox` with `OnEnterPressed`; the text is saved with any break turned into a space either way), Escape gives up, and the hover buttons (emote, up, down, delete) stay while the mouse moves from the row onto them (`Frame:IsMouseOver` checked on leaving).
- [ ] Scene page: "Paste many" takes a pasted block of several lines (Ctrl+V of text with line breaks into the multi-line box) and adds one line per row that is not blank.
- [ ] Scene page: the preview under the lines changes as soon as you change target (`PLAYER_TARGET_CHANGED`) and every two seconds while the window is open; "Test" prints to your own chat frame only and nothing is said aloud.
- [ ] Scene page, When: each moment reads as its sentence with the timing in force on the right ("25% · once per 90s", "always"); under a pacing preset a small preset tag shows and its tooltip explains pinning; the dot switches the moment on and off and fills for ten seconds after it speaks; a moment saved on another client whose type this client lacks reads "Not available on this client" and can only be deleted. "+ Add a moment" opens a menu of groups with the types in submenus.
- [ ] Moment editor: opens under its row (above it near the bottom of the screen) and stays on the screen at every window scale, follows the page when it scrolls, and closes on Done (saved), on Escape and when the window closes (not saved). In combat Escape closes it and not the window (it is in `UISpecialFrames` as `MummerMomentEditor`). Test shows what it would say in the editor only: nothing in chat, nothing in Activity.
- [ ] Moment editor, a spell filter: dragging a spell from the spellbook (or an item from the bags) onto the spell box fills in its name and empties the cursor (`OnReceiveDrag`, `GetCursorInfo` returning "spell", index, book, spellID or "item", itemID, link; the name from `C_Spell.GetSpellName`/`GetSpellInfo`, else from the spellbook slot with `C_SpellBook.GetSpellBookItemName(slot, Enum.SpellBookSpellBank.Player)` on Retail 11+ or `GetSpellBookItemName(slot, book)` on Classic; an item's from its link, else `C_Item.GetItemNameByID` or `GetItemInfo`; `ClearCursor`). A click into the box with a spell on the cursor does the same. Check on every client; where `GetCursorInfo` is missing the box takes typing only.
- [ ] Moment editor: scrolling the page until the moment's row is out of view closes the editor without saving; changing `/mum pace` while a scene page is open redraws each row's timing and preset tag at once.
- [ ] Scene page: "On the wheel" lists each page and slot holding the scene (or "Not on the wheel") and when the wheel suggests it; Change opens the Wheel view. The "just now" strip shows the scene's latest activity with "Just now" / "2 min ago", updating as moments fire.
- [ ] Settings > About shows "Mummer dev" from a copy of the repository and "Mummer 1.0.0" (the tag) from a packaged zip on every client: the version is read with `C_AddOns.GetAddOnMetadata` where it exists and the old global `GetAddOnMetadata` elsewhere (Retail has removed the global; check Classic Era, TBC and Wrath still have one of the two).
- [ ] Settings > Speaking outdoors: the explanation, the wait slider, the Speak key check and the binding line are always shown. It shows the key bound to "Say the waiting line" (`GetBindingKey("MUMMER_SPEAK")`, written with `GetBindingText`) on every client, and the "not bound" line when there is none.
- [ ] Activity: times read HH:MM:SS in the player's local time (`date`), new entries arrive while the view is open, and a view scrolled down stays where it is. The window scale slider changes the size only when the thumb is let go, also when the button comes up outside the game window or the view is left mid-drag (the wheel over it changes it at once). The mouse wheel over a slider on a scrolling page scrolls the page, unless the slider was just clicked or is held. A key bound to Speak in Key Bindings while Settings is open shows at once (`UPDATE_BINDINGS`).
- [ ] Settings with MyRolePlay: each profile has a voice dropdown; linking the profile in use to another voice switches to it; opening Settings from a paused sidebar scrolls to In character and "Carry on" lets moments speak.
- [ ] Export (`/mum export`, `/mum export Greeting`, a scene's ... menu, Settings > Share): the window opens with the export dialog over it, the whole pack selected and focused, and Ctrl+C copies all of it (a voice pack of tens of kilobytes too: the box has no length limit, `EditBox:SetMaxBytes(0)`/`SetMaxLetters(0)`). Typing into the box changes nothing. Escape first lets go of the box, then closes the dialog and not the window; in combat Escape closes the dialog (`MummerExportDialog` in `UISpecialFrames`).
- [ ] Import (`/mum import`, Settings > Share): pasting a large voice pack (about 190 KB) with Ctrl+V does not freeze the game, and the summary ("Voice pack: 12 scenes, 30 moments. ...") appears about a third of a second after the paste ends; a damaged paste shows the reason and no buttons. "Add as a new voice" switches to the new voice and shows its first scene, "Add to this voice" adds clashing names with a number, "Replace matching scenes" asks first and redraws an open page with the new lines. One line is printed in chat.
- [ ] MyRolePlay unlinked notice: on Retail and the Forever client the notice's "[Click here]" link (link type `garrmission:mummer:link:<name>`, the profile's name %XX-encoded, `SetItemRef` followed with `hooksecurefunc`, its third argument the mouse button) links the profile it named to the active voice on a left click only (a right or shift click does nothing), says so when that profile has been deleted in MyRolePlay meanwhile, and works for a profile name with spaces, colons or pipes, with no error, no empty tooltip and no "action blocked"; other players' links (items, missions) still work. On the Classic clients the notice names `/mum link` instead; check whether their `SetItemRef` would take the link safely before turning it on there.
- [ ] First run: on an account with no saved Mummer data, `/mum` shows the three-line welcome over the scene page each time until its x is clicked (or something is made or changed with the window open); after that, and after `/reload` and on another character of the account, it does not come back.
- [ ] Wheel: Key Bindings, AddOns, Mummer lists "Hold for the wheel"; holding the key opens the wheel centred on the pointer (kept on the screen near an edge) and letting go chooses and closes it (`runOnUp="true"` hands `keystate` "down" then "up" on all six clients).
- [ ] Wheel: a scene chosen outdoors is said at once from the key's release (a hardware event), with no "waiting line" step; an emote slot does the emote; letting go in the hub plays the lit suggestion or nothing.
- [ ] Wheel: while it is open clicks still reach the game and other windows (the full-screen layer has `EnableMouseWheel(true)` only, `EnableMouse(false)`), and the mouse wheel anywhere turns its pages instead of zooming the camera.
- [ ] Wheel: keys 1 to 9 jump to a page only while it is open, out of combat (`SetOverrideBindingClick` on hidden-mouse named buttons, `ClearOverrideBindings` on close); the action bar keys work again as soon as it closes, also when combat began while it was open (cleared on `PLAYER_REGEN_DISABLED`); no "action blocked" message in combat.
- [ ] Wheel: the rim, the hub and the page dots are round and smooth (Media/ring, Media/disc), the lit slot glows (Media/glow); a long scene name keeps to two lines inside its slot (`SetMaxLines` where the client has it, else cut by the slot's height).
- [ ] Wheel view: the ring shows each slot's scene or emote in place (slot 1 at the top, clockwise); a click opens the menu (scene picker, emote picker, Clear), and dragging a slot onto another swaps them (`RegisterForDrag`, `OnDragStart`/`OnDragStop`, the slot under the pointer found with `Frame:IsMouseOver` as the drag ends). "+ Page" stops at 10; "Remove page" asks when the page holds anything.
- [ ] Wheel view, Set key: the next key pressed, with Shift, Ctrl, Alt or (on a Mac) Command (`IsShiftKeyDown`, `IsControlKeyDown`, `IsAltKeyDown`, `IsMetaKeyDown` where the client has it, written as the game writes them, "ALT-CTRL-SHIFT-G"), is bound to "Hold for the wheel" (`SetBinding`, `SaveBindings(GetCurrentBindingSet())`) and stays bound after `/reload`, on every client. On a Mac check that a Command chord is written in the order the game's own Key Bindings writes it: Mummer assumes "ALT-CTRL-SHIFT-META-G" (Blizzard's `CreateKeyChordStringUsingMetaKeyState` order); if the game writes it otherwise the key will not fire. The new key is bound before the old wheel key is let go, so a refused `SetBinding` keeps the old key; the old wheel key is let go, a key that did something else says what it no longer does (`GetBindingAction`); Escape cancels without binding anything and without closing the window; while it waits no key moves the character (a frame with `EnableKeyboard(true)` and `SetPropagateKeyboardInput(false)`, set out of combat only). In combat Set key and Clear key say to try after combat and nothing is bound; combat beginning while it waits ends the wait (`PLAYER_REGEN_DISABLED`). Mouse buttons cannot be captured: bind those in the game's Key Bindings, which the view shows at once (`UPDATE_BINDINGS`). The minimap button's tooltip names the wheel key.
- [ ] Wheel: holding a number key (say 3, to turn to page 3) while letting go of the wheel key does not fire action button 3 when 3 comes up: the page keys stay bound to the wheel's buttons (registered for "AnyDown" only, so the up does nothing) until no number key is held (`IsKeyDown`, checked each frame after closing; where `IsKeyDown` is missing they are let go of on the next frame). Afterwards 1 to 9 work the action bar again.
- [ ] Wheel: a tap of the wheel key (down and up without moving) near a screen edge or corner plays the lit suggestion or nothing, never a slot: the choice is measured from where the pointer was when the key went down, while the ring itself is moved to stay on screen with the lit slot's glow. Check at a UI scale of 0.75 too.
- [ ] Wheel: it closes on a loading screen, and one left open with the interface hidden (Alt+Z) plays nothing when the key comes up after 15 s. The "Wheel size" slider in Settings, Look changes its size at the next open.
