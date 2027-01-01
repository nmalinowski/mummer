# Changelog

## 4.0.4

- **Scene scripts.** Scripts can no longer run Mummer's play commands. Mummer skips a mistyped command such as `/dice-typo` without running `/dice` or saying it in chat.
- **Waiting lines.** Empty script steps no longer ask for a key press. A script with every step skipped leaves the scene ready to play again.
- **Most used.** Scenes on cooldown, blocked by chat restrictions or canceled before the first line no longer add to the count. A script counts once when it finishes.
- **Wheel key.** If the game blocks keyboard capture, Set key stops listening. The editor tells you when it cannot change the key or save it for the next session.
- **Wheel editor.** Hover over a slot to read its full scene name or emote command alongside the editing hint.
- **Performance.** The wheel reads the pointer once per frame while it moves. The editor reuses slot details when counting slots and starting a drag.

## 4.0.3

- **Stage cues.** A dismissed line stays put away when the cast updates. Cue again disappears if someone else takes the role. Restarting the play brings back the opening cue.
- **Character names.** If the game hides your name, Stage asks you to try again instead of leaving a play half open. Unassigned rehearsal lines still advance on their own.
- **Play commands.** Extra words after commands such as `/mumplay end` or `/mumplay skip` now show usage and leave the play alone. Places honors countdowns shorter than a second.
- **Waiting lines.** Hover over a shortened line on the waiting card to read it in full. The card and prompter update their hints when you change the Speak key.
- **Performance.** The prompter looks up your name once per scan of the cast or script. Stage skips chat sender lookups when it can follow the actor by addon messages.

## 4.0.2

- **Delayed lines.** Scripts stop if their group channel becomes unavailable. Waiting pet lines and scripts stop if the pet disappears or its name changes.
- **Random commands.** A typo after `/mum random` now shows usage without saying a line.
- **Wheel emotes.** When the game closes chat, the wheel and quick menus explain why an emote cannot play and leave Most used unchanged.
- **Wheel controls.** If combat starts with the wheel open, Mummer waits until the game allows it to release the page keys. The wheel stays on screen when pages change, and hidden tabs no longer turn pages.
- **Saved pages.** If a saved wheel page is missing, the remaining names stay with their slots.
- **Performance.** The wheel skips suggestion checks on pages without enabled scenes and stops polling page keys during combat lockdown.

## 4.0.1

- **Quiet instances.** Delayed automatic lines and emotes now respect quiet settings when you enter an instance. You can still play scenes manually.
- **Weekly goals.** Mummer repairs damaged counts and streaks on login without losing valid progress.
- **Stage.** Join now checks that the offer is still open and the director is still in your group. Late updates from before a director's move can no longer resume a paused play or change its cast.
- **Countdowns.** Mistyped `/mumplay places` arguments no longer start a countdown. Fractional seconds display rounded up.
- **Prompter.** Hover over a branch choice to read the full scene name. A new offer no longer inherits the role you selected for another play. Resuming a play without branch data no longer causes a Lua error.
- **Performance.** Short messages skip chat splitting. The prompter reuses the scene list and refreshes every second only during a countdown or while waiting for a running play to load.

## 4.0.0

- **Conversations.** Add and remove phrase replies under When. Timed replies listen to the player you addressed for two minutes. Voice packs carry the links, and you choose whether to import them.
- **Branching plays.** Directors can choose between later scenes, rejoin a shared ending or finish early. Rehearsal uses the same choices. Invalid destinations are flagged before curtain up.
- **Reunions.** Set minimum previous meetings and days apart on “I meet someone again.”
- **Gestures.** Turn off mirroring to keep a line or scene's own emote.
- **Silent rehearsal.** Test skips ineligible lines and shows a full script timeline, including emotes, waits and skipped commands.
- **Saved data.** Account schema 5 preserves existing rules as global replies. Conversation state lasts only for the session. Character data and the Stage message format are unchanged.
- **Stage, slash & import safety:** Starting a places countdown during a running play now clears any held line on the Prime card instead of leaving it stale. Stage branching lookups guard against missing route tables, `Slash.testScene` guards against `ScenePage` being absent, and voice pack reply imports skip missing scene targets instead of storing nil ids.
- **Moments accuracy:** Disabling one of multiple "A crowd gathers" moments now clears its threshold state so re-enabling it while already in a crowd does not fire immediately, and simultaneous crowd thresholds now batch into one fire so specificity ranking applies.
- **Performance:** Addon message reception (`Comm.receive`), tongue chat filtering (`Tongue.filter`), and the tongue channel listener now short-circuit before running Retail 12 secret-value checks on unrelated messages. `Comm.inGroup` avoids roster table allocations when solo, `Replies.said` avoids empty-table allocation on scenes without reply rules, and `spell.cast`, `gather`, `combat.lowMana`, `self.petLowHealth`, `travel.mount`/`dismount`/`flight`/`swim`, `travel.steps`, and `progress.skill` skip work and allocations when disabled or when no threshold is crossed.
- **UI polish:** The Import/Export dialog now indents its action bar and "Include replies" checkbox to match the dialog padding instead of sitting flush against the left border. Background store or persona updates no longer silently uncheck "Include replies" while the Import dialog is open, and pressing Enter in the When reply phrase input now submits the rule.

## 3.4.3

- **Retail 12, tongues & chat safety:** `Favours.wears` now skips Retail 12 secret aura entries instead of aborting the buff scan early, so later readable buffs are still detected. Multi-part split or tongue messages sent from a party, raid, or instance leader now normalize `*_LEADER` chat types before calling `SendChatMessage`. `Tongue.join` now uses `DEFAULT_CHAT_FRAME:RemoveChannel` on modern clients where `ChatFrame_RemoveChannel` is absent, and `Dialect.affect` guards control token markers consistently with dialect and manner passes.
- **Moments accuracy:** `social.buffed` no longer seeds an empty baseline when an initial aura scan is unreadable, preventing pre-existing buffs from firing as newly gained on the next update. `self.resurrect` no longer clears death state when `PLAYER_ALIVE` fires on login while still a corpse. `combat.lowHealth` clears spent thresholds when disabled or while health is hidden so re-enabling after recovery fires again, and `world.holiday` now substitutes the matched holiday name into `{holiday}` when multiple holidays are active.
- **Performance:** Dialect shielding hoists a single replacement closure and skips URL, marker, pipe, parenthesis, and asterisk passes when absent; dialect matching avoids empty-list allocations and lowercases once per rewrite. `Variables.resolve` skips cache and pattern work on plain lines without `{...}` variables, `Tongue.filter` short-circuits non-Mummer channel messages before reading channel ids, `Services` avoids duplicate class/enabled checks in chat listeners, and `combat.kill` reads `CombatLogGetCurrentEventInfo()` once per kill and skips classification work when disabled.
- **UI polish:** Custom pacing inputs now ignore `OnEditFocusLost` during Enter/Escape and revert on Escape instead of double-committing or saving cancelled edits. `UI.Surface` reflows wrapped subtitles on resize so card bodies do not overlap, `UI.Badge` (`ok` tone) and detected `IntegrationsView` monograms now maintain contrast in the Storybook theme, `UI.Slider` aligns `valueText` with the track when min/max captions are shown without a value box, `Sidebar` clears its voice button hover border on hide, `SettingsView` guards nil section offsets during tab switches, and conflicting `RIGHT` anchors in `StageSchedule`, `FavoursView`, `OverviewView`, `ScenesView`, and `ProfilesView` were aligned to prevent vertical stretching or overlap.

## 3.4.2

- **Presence & item moments:** Disabling all presence moments or switching to a voice without them now clears stale presence state so re-enabling does not fire immediately. "I receive an item" now matches system messages against item-receipt strings so auction expirations or destroyed-item notices no longer trigger it.
- **Early login, Retail 12 & Cataclysm Classic safety:** Social memory falls back to `GetRealmName()` when `GetNormalizedRealmName()` is not yet populated on login, preventing duplicate bare-name entries. Quiet-instance checks guard against `PLAYER_ENTERING_WORLD` firing before saved data loads, Cataclysm Classic (`WOW_PROJECT_ID == 14`) is now recognized instead of falling back to Retail rules, and `self.powerFull`, `combat.lowMana`, and `world.weather` guard against Retail 12 secret values.
- **Combat Escape handling:** The What's New and First-Run Setup dialogs now register as Escape popups so pressing Escape in combat closes only the dialog without closing the Mummer window underneath.
- **Performance:** `Moments.fire` short-circuits disabled moment types before scheduling rival flush timers, `self.powerFull`, `combat.lowMana`, and `self.petLowHealth` skip power/health API reads when disabled, `self.idle` reuses its tracking table without per-tick allocations, `target.npc` skips redundant 0.5s polling and closure allocations once pending moments are settled, Services checks whether a chat line is a service request before normalizing sender names, and Dialect caches its sorted keep-words list.
- **UI polish:** Changing a button's `kind` now updates its background fill (fixing `DialectView` Words/Sounds tab contrast). `UI.Edit`, `UI.TextArea`, and `UI.Slider` now wire `opts.tooltip` so Pacing custom inputs and the Settings dialect strength slider show hover tooltips. Fixed conflicting vertical text anchors on the Sidebar status line, Journal rows, Scenes card triggers, and Profiles voice cards, made Pacing, Voice & Accent, and Profiles slider/control panels size dynamically so captions do not clip, improved Storybook title bar subtitle contrast, and made the window version badge read the live addon version.

## 3.4.1

- **Overview & Pacing controls:** The Overview quick toggle for "Hide window in combat" and the Pacing "Prime expiry" slider now save their changes instead of silently reverting. Overview session counters and "Last spoke" also refresh live while the window is open.
- **Custom pacing per scene type:** Custom pacing now lets you fine-tune chance (%) and cooldown (s) for each moment family (Spell, Combat, Gather, Place, Target, Social, Alarm, Routine, Milestone) right in the Pacing view, with one-click buttons to copy Quiet, Moderate, or Chatty as a starting point or clear overrides back to per-moment settings.
- **Smarter Quiet & deep-voice chatter control:** Quiet pacing now enforces a 30-second minimum breather between non-urgent lines (45 seconds on deep voices with more than 20 enabled moments; urgent alarms, milestones, and pinned moments keep the 2-second floor). Deep voices on Quiet also cap bursts at 2 tokens, scale down non-urgent chance across all moment types, and refill the chatter budget more slowly so large profiles stay genuinely quiet.
- **Buff back card positioning:** Added **Position card** and **Reset position** buttons to the Favors view that display a draggable visual placeholder of the buff back card (safe to drag with left or right mouse button without casting) so you can place it where you want on screen.
- **Integrations detection:** MyRolePlay no longer appears as detected when uninstalled just because Total RP 3, Kinship RP, or XRP exposes the shared `msp` (LibMSP) global. Manners detection also recognizes `MannersAPI`.
- **Voice & Accent, Profiles, and Storybook theme polish:** Manners options on the Voice & Accent tab now display localized labels instead of raw keys. Selected dialect and voice card titles use the theme accent color so they stay legible in Storybook, and the titlebar master toggle uses the titlebar text color.
- **UI layout & tooltips:** Fixed conflicting vertical text anchors on Sidebar, Overview, Scenes, Voice & Accent, and Profiles cards, plus dynamic heights for the Overview status panels, Manners panel, and Integrations shared toggles panel so controls are not clipped. Restored the voice switcher hover tooltip on the sidebar, wired control-level tooltips and hover borders on segmented controls, and fixed two-column Favorites keybinding row heights when captions wrap.
- **Scene page:** Editing a line from another segment now switches back to the Lines tab automatically, hiding the Lines tab clears any stuck row hover bar, and the pinned "Just now" strip updates immediately on new lines even when the When tab is not active.
- **Early-event & Retail 12 safety:** Services, Favors, and Stage Calendar now guard against chat or calendar events arriving before `ADDON_LOADED`. Addon link clicks and stage line matching handle Retail 12 secret values safely without falsely advancing punctuation-only lines, and `social.friendOnline` ignores stale settle timers across quick zone transitions.
- **Performance:** Total RP 3 and Kinship RP no longer leave 1-second polling tickers running when those addons are not installed. Services skips tongue-channel parsing on chat channels for classes other than Mage and Warlock. Aura gained/ended moments share one `UNIT_AURA` scan and skip Retail 12 combat aura storms, and "Someone buffs me" reuses its aura key table without per-aura allocations on unchanged refreshes.

## 3.4.0

- **EllesmereUI-inspired menu overhaul:** One product-grade window with a titlebar master enable toggle, version pill, character/voice header card, and a 3-group left rail (`MENU`: Overview, Scenes, Voice & Accent, Pacing, Context Wheel; `WORLD`: Stage, Favors, Activity, Journal; `CONNECT`: Integrations, Profiles & Themes, Places & Keys) with live count badges.
- **Overview dashboard:** Four live metric cards (Active scenes, Lines ready, Current accent, Last spoke), two status panels (Armed & listening, Session activity), a `+ New scene` action, and four quick-reach toggles (Auto-speak, In character, Hide window in combat, Pause in instances).
- **Scenes card grid:** Replaces the flat sidebar list with a responsive 2-column grid of styled scene cards featuring category filter pills (`All`, `Social`, `Combat`, `Travel`, `Idle`), search, trigger summary, sample line preview, `Edit lines` button, and inline enable toggle. `ScenePage` adds a `< Scenes` back button and segmented `Lines / When / On the wheel` tabs.
- **Voice & Accent hub:** Segmented hub (`Dialect`, `Tongue`, `Manners`) with selector cards for built-in and custom dialects, live rewrite preview panel, filled-track intensity slider with value badge, typed-chat toggle, and one-click access to the Dialect and Tongue builders.
- **Pacing, Integrations & Profiles/Themes views:** Dedicated `Pacing` view with preset segmented bar and full-width slider cards; `Integrations` view with live detected / not-loaded status cards for Total RP 3, MyRolePlay, Kinship, XRP, and Manners; and `Profiles & Themes` view with visual mini-window theme cards for Automatic, Storybook, Modern Dark, Blizzard, and EllesmereUI, voice switcher cards, and window scale slider.
- **Rich widgets & themes:** Added `UI.Panel`, `UI.Badge`, `cardBg`/`badgeBg` tokens across all themes, animated `UI.Toggle` switches, `UI.Segmented` gliding pills, `UI.Card` selector cards, and filled-track `UI.Slider` controls with value badges and min/max captions. All animations respect Reduce motion.
- **Tongue channel:** The channel Mummer joins to share tongue originals no longer takes channel 1, General's place. It waits until the game's own channels have settled before joining, and a channel an older Mummer left in slot 1 is given up and rejoined behind them. The channel name now ends in a short hash of your realm and faction, so realms whose names read alike after stripping never share a channel by accident.

## 3.3.1

- **Prompter:** The card's once-a-second status refresh now runs only while the card is up — a closed prompter no longer keeps a timer waking every second for nothing — and starts again on the next show. The places countdown and a play arriving piece by piece still update each second while the card is shown.

## 3.3.0

- **Tongue builder:** A tongue's word replacement is now a full builder page (Settings > Voices > Open the tongue builder): rows of whole words and phrases, each replaced as written, with a search, paste, a share code and a live preview. A rule wins over the scramble word list, which still covers every word no rule names; a phrase matches whole words with nothing but whitespace between them, and the longest from wins. Rules travel in the `!MUMT1:` share code and in voice packs — an older Mummer reads a code with rules as its name and words alone — and a voice saved before rules existed keeps working, its rules empty.
- **Wheel settings:** The tab centers its card — the wheel preview on top, with the page name, the key binding and the buttons centered under it — and the preview scales to fit its box at every wheel size.
- **Settings window:** Resize the window and every section re-flows to the new width. The page is checked at the narrowest and widest sizes: no section overflows sideways or overlaps its text, and the wheel tab stays centered at any width.
- **Quiet in instances:** A new setting under Settings > Pacing holds automatic lines back where you choose — raids, raids and battlegrounds, or every instance. Moments say nothing there; the wheel and /mum still speak when you use them.
- **Moments:** "I enter a district" and "I sit by a campfire" no longer speak for a place you were already in when you switch the moment on or change to a voice that has it. The first look only seeds, as the other moments do.
- **Low health:** "My health is low" does no work at all while no such moment is switched on, and a drop that crosses no threshold no longer allocates or fires.
- **Buffs:** When several "I gain a buff" or "I lose a buff" moments answer one aura change, `{buff}` names the aura of the moment that speaks, not another moment's aura.
- **Line conditions:** A line's target condition (friend, enemy, met before) reads the person a reply, whisper or meeting names, not whoever you happen to be targeting.
- **Older clients:** "I gather", "I use a consumable", the buff tracker and favor casting read the spell id from the older spellcast event arguments too, so these moments fire where they once stayed silent. On those clients a gather is heard at the cast's success rather than its send.
- **Items:** `{item.quality}` names artifact and heirloom loots instead of staying blank.
- **Voice changes:** Switching voices clears pending tongue codes, unfinished pastes and rule searches so you cannot overwrite the new voice with a paste meant for the old one.
- **Whispers:** The checkbox for typed whispers now starts unchecked, as whisper effects are off until you choose them.
- **Dialect and tongue builders:** Searches no longer copy the whole dictionary and now say when no rules match. Share explains when a dictionary is too large for a code or a tongue still needs a name, word or complete rule.
- **Plays:** Mummer queues each script once instead of one piece at a time. If a piece fails or chat locks, it stops sending the rest. The prompter forgets incomplete transfers after two minutes without a new piece.
- **Group chat:** A whispered message the game throttles no longer empties the group's chat allowance and stalls the messages queued behind it.
- **Performance:** The group roster scan reuses its unit list instead of building one per update, the record of recent meetings stops growing after a while, and "Someone says my name" parses its word lists once instead of per message heard.
- **Wheel:** What the pointer is on is re-checked when the pointer moves rather than every frame, and the wheel's edges stay crisp when you change its size while it is open.
- **Dialect page:** The preview lays the page out again when the transformed sample rewraps, so it no longer draws over the box above it. At narrow window widths the search box gets its own row instead of sitting under the action buttons.
- **Prompter:** Start, Company and Leave say what they do on hover, like the other buttons.
- **Drunk and hurt speech:** Drunk slurring and "I get drunk" now match the game's drunkenness messages (tipsy, drunk, smashed and sobering up) instead of reading them backwards. Hurt faltering stays off while a fullscreen panel is open, and speech checks handle secret values on Retail 12 safely.
- **Typed chat and tongues:** Split messages sent from the chat box pass the numeric language id instead of its name. Live typing resets after a split message clears the box, and pressing Enter no longer splits chat links, color codes or asides. Battle.net whispers stay out of tongues, outgoing tongue whispers decode for the sender, and automatic lines in a tongue wait for a key press inside instances too.
- **Emotes and variables:** Emote lines without quoted speech stay out of tongues instead of scrambling the action text. Single-word script steps accept underscored slash commands. Capitalized variable chips such as `{Target.they}` display properly, and control characters are stripped from resolved lines.
- **Packs, import and saved data:** Exporting and importing a voice keeps each scene's gesture-echo setting, remaps reply targets when replacing scenes, and preserves default typed-chat channels on older voice packs. Word lists, dialect rules and share codes clean control characters and escapes consistently. Saved favor ledgers keep their order without quadratic work on load.
- **Macros, slash commands and places:** Placing a scene on an action bar checks character macros first and no longer overwrites an account-wide macro with the same name. `/mum personality off` applies in a single update, and place-based voice switching waits until saved data is loaded.
- **Plays and calendar:** Casting an actor before they finish joining keeps the cast and sends the script when they join. Late lines cannot advance a play that is not running, and recasting clears dropped-line state. Calendar scheduling falls back when the calendar time API is missing, closes background-opened events on early exit, and wraps time controls onto a second row at narrow widths.
- **Favors, services and goals:** Classic clients no longer hang when checking whether a player already wears a buff, and asking for a buff respects client-specific and mana-only rules. Service requests also listen on instance leader chat, and weekly goal streaks count the current completed week without an off-by-one shift.
- **Moments and RP addons:** Hidden buffs no longer hide later auras from "Someone buffs me", and duel win and loss moments check every client message cleanly. "I sit by a campfire" seeds without speaking on login or voice changes, and "I receive an item" reads quality from the exact item link. Yielding Kinship, MyRolePlay or XRP to a higher-priority RP addon now cancels their polling tickers on live clients, and setting XRP's Currently text reports success accurately.
- **Protected actions and keyboard capture:** First-time client blocks on events, keyboard hooks or Escape handling are caught right away. A blocked hook no longer leaves keyboard capture active or retries blocked bindings in a loop.
- **More performance:** Drunk checks, conversational replies, wheel suggestions, favor ledgers, service keyword matching and hot-path moment handlers skip redundant work and allocations when inactive. Endless waiting lines and idle transfer dialogs stop running unnecessary timers and per-frame updates, and redundant UI refresh listeners are removed.
- **UI polish:** Tooltips show when hovering text inputs and multi-line boxes, and Escape closes the context wheel, paste dialog and script editor. The Escape menu button copies atlas textures properly, and the buff-back and prompter cards end drags safely on combat or hide. The setup dialog wraps long keybinding labels without overlapping rows, and the Favors page no longer overlaps its Manners notice with the summary or carries scroll position across tabs. Stage, Dialect, Tongue, Wheel, Settings, Icon Picker and Emote/Scene pickers also clear stale hover, focus, rename and paste state when switching views or hiding.

## 3.2.0

- **Settings:** Jump to a section from the menu at the top. The pacing table has alternating rows, and the voice settings group speech effects, tongues and chat channels separately. About no longer shows the SpeakEasy callout.
- **Wheel:** Settings now has a Wheel section with a preview of the page you last edited. You can change the size, quick tap and page tabs, bind a key or open the editor. The editor shows the page name and how many slots you filled.
- **Motion:** A ripple marks the opening of the wheel and each page turn. A light follows your selection without moving the slots. Choose Reduce motion under Settings > Wheel to skip the animations and Settings fades.
- **Speech:** Parentheses and text between asterisks stay as you typed them. Add words or phrases to a voice to keep them intact through accents, manners and tongues, even as you type.
- **Manners:** A voice can stutter, lisp, hiss or growl at light, moderate or full strength. Manners leave capitalized names alone. Drunk and hurt still follow the game.
- **Long lines:** Mummer splits long messages into pieces of at most 255 bytes on the same key press. It keeps links and asides together when they fit. Long words and lines that grow after variable substitution keep their endings.
- **Share codes:** Copy a custom dialect as a `!MUMD1:` code or a tongue as a `!MUMT1:` code. Mummer rejects damaged codes. Importing a tongue does not switch it on.
- **Tongues:** Write a word list to scramble your speech. Other Mummer players understand more as their fluency grows. The director decides whether actors can use tongues during a play.
- **Chat privacy:** For Say, Yell and Emote, Mummer also sends the original text to a shared realm channel. Anyone in that channel can read it. Instance chat originals stay in the instance group, even if you also belong to a home party.

## 3.1.2

- **Slash commands:** A scene can no longer start with Ask, Favors, or Favours. `/mum ask`, `/mum favors`, and `/mum favours` keep their own jobs. A scene already saved under one of those names becomes "Scene ..." on the next login.
- **Names:** Chat and the group roster now spell a realm the same way. A space, hyphen, or dot in the realm name no longer makes one player count as two. Presence, replies, favors, and asks use that spelling. A favor or a memory saved under the old spelling stays as it was.
- **Plays:** When you direct a play and `/mumplay pause` or `/mumplay back` cannot run from where the play is, Mummer says the play cannot do that just now. Someone who is not the director still hears that only the director can.

## 3.1.1

- **Conversational replies:** Replies stay quiet while muted, paused, out of character or on stage. They respect the delay after a loading screen and the two-second gap between lines. A reply no longer replaces a line you chose or plays after you remove its rule.
- **Voices:** Duplicating a voice now keeps its reply rules linked to the copied scenes, even after a reload.
- **Presence:** Players with the same name on different realms count separately and have separate reply cooldowns. Presence moments share one count per second, and Mummer forgets old speakers even when no presence moment is active.
- **Items:** “I receive an item” ignores other players’ loot and recognizes quality on newer item links. “I equip an item” checks only the slots you changed, once per gear swap. Taking gear off no longer triggers it.
- **Buff back:** The close button no longer overlaps the card’s text. If you change themes in combat, the card waits until combat ends to resize.

## 3.1.0

The RP Expansion Pack: five new ways for your character to speak, and smarter pacing for deep voices.

- **Conversational replies:** a scene can carry reply rules — when someone nearby says a word or phrase, a linked scene is spoken in answer. Whole-word matching, a per-sender cooldown and a pair loop guard keep conversations from running away. Replies spend from the chatter budget like any other line.
- **Presence moments:** "I am alone", "Someone is nearby", "A crowd gathers" and "I am alone again" fire from the players heard speaking or emoting nearby and from your group roster, so a character can speak to solitude or company. On by default.
- **Gesture echo:** a scene wired to "Someone gestures at me" answers a wave with a wave, a bow with a bow. The echo replaces the line's own emote (one key press sends one emote outdoors). On by default; each scene can opt out.
- **Item moments:** "I receive an item" (from loot, quest and mail chat), "I equip an item" (debounced, so a gear swap is one event) and "I use a consumable" (potions, food, flasks, bandages), each with name and quality filters.
- **Subzone triggers:** "I enter a district" fires when the subzone changes within a zone — a tavern, a temple district, a neighborhood — with a name filter and a two-second settle against boundary flicker.
- **Smarter pacing for deep voices:** a voice with many moments wired no longer out-talks its presets. Chance is diluted by how many moments share a trigger type, the chatter budget earns more slowly as the total grows, and a trigger type that just spoke is briefly less likely to speak again. Small voices behave exactly as before.
- **New variables:** `{item.name}`, `{item.quality}`, `{presence.count}`, `{presence.state}` and `{gesture}`.

## 3.0.3

- **Variable resolution is re-entrancy safe:** a roleplay provider that calls back into Mummer while a line's variables are being resolved can no longer corrupt the lookup cache mid-resolve.
- **Less garbage in hot paths:** group-member lookups and social signal handling reuse their unit-token lists instead of building a new table on every call, and several table-clearing loops now use `wipe`.

## 3.0.2

- **Private rehearsals:** A line queued by a moment before the play can no longer go out in public chat during the countdown or performance.
- **Stage:** Actors who leave and rejoin can receive the script again. If a play is too large to send, Mummer tells the director before offering it. You can still rehearse it alone.
- **Countdowns and replays:** Skipping a row no longer stalls the countdown. Timers from a previous play cannot advance a new one, and stopping a replay early no longer counts as another completed play.
- **Moments:** Choosing Automatic now clears a priority you set by hand.
- **Favors:** Mummer no longer mistakes "if" for Ironforge when someone asks for a portal to another city. Blocked whispers no longer count toward your goals or appear as successful requests.
- **Performance:** Stage reads the group roster once per update and reuses the same script for each actor. Mummer also removes expired service requests from memory.

## 3.0.1

American spelling throughout: Mummer's pages, settings, lines, help and docs now read "favor", "favorite", "color", "center", "gray", "honor", "armor" and so on.

- **The Favors page** is the new name of the Favours page, and `/mum favors` opens it. `/mum favours` still works.
- **Nothing you saved changes:** your favor ledger, favorite scenes, emote favorites, settings and key bindings carry over as they are. Lines you wrote yourself are left exactly as you typed them.
- **The Tauren accent** still turns both "marvelous" and "marvellous" into "moo-velous".

## 3.0.0

The biggest Mummer release yet.

- **Plays for the whole group**: stage a script with your party or raid, each player saying their own role's lines when their cue comes, in public in /say, /yell and /e or as a private rehearsal in group chat. Schedule showings on the calendar.
- **Courtesy, after Manners**: buff people back in one click, a favor ledger, polite asks, thank-you moments, paladin blessings by class, water, portals and summons on request, and goals with weekly goals and ranks.
- **A voice for each place**, switched as you go into dungeons, raids and battlegrounds, and **pet moments**.
- **More addons supported**: XRP Roleplay Profiles (new, alongside Total RP 3, Kinship and MyRolePlay), Manners (works alongside it when installed and enabled) and Ultimate Calendar (scheduling on Classic Era, Season of Discovery, Burning Crusade Classic and Forever).

Scenes, scripts and moments work exactly as before.

**Supported addons in 3.0.0** (all optional)

- **New: XRP Roleplay Profiles**: RP names, titles and pronouns, in-character status, Currently text and profiles linked to voices. Followed after Total RP 3 and Kinship, before MyRolePlay.
- **New: Manners**: when installed and enabled, its button buffs back and Mummer's card steps aside; Mummer still voices your buff back lines, counts your goals and opens Manners' ledger, and its services step aside when Manners' Services module is on.
- **New: Ultimate Calendar**: scheduling a play opens its event window filled in, with the invites.
- Still supported: Total RP 3, Kinship, MyRolePlay, EllesmereUI, and the Titan Panel, ChocolateBar and Bazooka data bars.

**Plays**

- **A Stage page** in the window keeps plays for the whole account. Paste or write a script, one row each: `ROMEO: a line`, a row with no name going on with the same speaker, `JULIET: /e kneels.` for an emote, `/y` for a yell, `[Exit Romeo]` for a stage direction and `# Act 2, Scene 1` for a scene. Long speeches are split at spaces into lines that fit one chat message, and the page says what the script holds as you type. Edits stay when the window closes, until you save or revert.
- **Stage it**: the play is offered to your party or raid. Players with Mummer get the offer on their prompter (and a line in chat), join as the role they ask for or any role, and are sent the play; a player who already keeps the same play is not sent it again. The Company page shows every role, who plays it and how many lines it has, and who in the group has the play.
- **Casting**: the director clicks a role to give it to anyone in the group, themselves included, or to nobody, and the director then reads it. A player who leaves the group is uncast, and players who join the group are offered the play.
- **Performing**: when the play reaches a player's line, it waits on the waiting line card with no time running out, as the game asks for a key press or click for every line an addon says outdoors. A play's line goes only with a click on the card or the "Say the waiting line" key, never with any key, so walking or turning the camera says nothing and an actor can read the line first. Once it is said, everyone's place moves on and the next actor's line waits for them. Stage directions and scene headings are shown, never said, and the play moves past them on its own.
- **The prompter**: a card you can drag anywhere shows the line before, the line now and the next three, your own lines marked, and when your line comes. The director's buttons call places (a countdown everyone sees), start, pause and go on, go back, skip and jump to a scene. A line put away (going out of character, switching voice, or chat closed in an encounter) can be cued again.
- **Public performances**: the cast is in a group so their lines stay in step, but each line goes out in /say, /yell or /e, so anyone nearby can watch, with or without Mummer.
- **Private rehearsals**: tick "Private rehearsal in group chat" before Stage it, and the same play runs with every line in party or raid chat (an emote written as *one*), for the cast alone.
- **Rehearse alone**, as one role or reading the play through: your lines wait for your key and show only in your own chat, and the others go by on their own.
- **Use my accent**: a play's lines are said in the script's own words unless you tick it, and then in your voice's accent.
- **Keep a copy** of a play someone else directed, and **an example play** (a short scene from Romeo and Juliet) to try it with.
- **Moments keep quiet** while a play you are in is under way.
- **Buff them back** (after Manners by Sacha, MIT license): when somebody buffs you and you know a buff for others, a card names them and your buff. A click or the new "Buff them back" key targets them, casts it and hands your target back; the close button lets the favor go. It is Mummer's one secure button (the game casts only through one), frozen in a fight. Mana-only buffs skip players with no mana (a druid in cat or bear form still counts as having mana), a favor is offered for an hour, and the macro uses `/targetexact`, so a player whose name starts the same is never buffed by mistake. The card is on for everyone by default, so Mummer now looks at the buffs that land on you even with no "Someone buffs me" scene; switch the card off on the Favors page to stop that. A pet's buff is thanked but owes nothing.
- **The favor ledger**: a Favors page (and `/mum favors`) lists who buffed, raised or cured you and what became of each, with a switch for the card and Clear the ledger.
- **Asking politely**: `/mum ask`, a key binding and the Favors page whisper your target one line asking for a buff their class gives and you lack.
- **New moments**: "Someone resurrects me" and "Someone cures me" (where the combat log is open), naming who did it as `{target.name}`.
- **Blessings by class**: a paladin picks on the Favors page the blessing each class gets first when buffed back.
- **Services**: asks in chat for water, a portal or a summon you can give go on the buff back card for two minutes. A summon is offered only to your own party or raid, and a line counts as an ask only with words such as "need", "please", "anyone" or "can I".
- **Buff back lines**: each class with a buff for others gets a fourth class scene, on the new "I buff someone back" moment, thanking whoever you returned the favor to.
- **A voice for each place**: Settings picks a voice for the world, dungeons, raids and battlegrounds; Mummer switches to it on going in. A voice you choose by hand stays through a /reload.
- **Goals**: a Goals tab with goals for buffing back, being buffed, raised and cured, asking and plays, points, six ranks and three weekly goals each Monday. Goals that name people count each person once, and a play counts once it is played to its end.
- **Pets**: "My pet grows hungry" (a hunter's pet on Classic Era and Burning Crusade) and "My companion comes out" moments.
- **Manners**: with Manners installed and enabled, its own button buffs back, and Mummer voices and counts what it does; with its Services module on, Mummer's services step aside.
- **XRP Roleplay Profiles**: followed like Total RP 3, Kinship and MyRolePlay (after Kinship, before MyRolePlay): RP names, titles and pronouns, in-character status (Looking for Contact and Storyteller count as in character), Currently text and profiles linked to voices.
- **Plays on the calendar**: a Schedule tab on the Stage page makes a calendar event for a play at a day and time (realm time), for players you name (with Add my group) or as a guild sign-up event. "Actors may invite others" makes the invited players the event's moderators once the calendar has it. On Retail and Mists the game's calendar is filled in by Schedule and saved by Save to calendar (the game saves an event only from a click); with Ultimate Calendar installed (Classic Era, Season of Discovery, Burning Crusade Classic, Forever), its own event window opens filled in and you press Create there. The plays you scheduled are listed until their time passes.
- **`/mumplay`** shows or hides the prompter, and `/mumplay stage`, `join`, `leave`, `cue`, `places`, `start`, `pause`, `back`, `skip` and `end` do the rest from chat. A new key binding shows or hides the prompter.

**How it works with the game's rules**

- Mummer's copies talk with addon messages, which the game delivers to a group: everyone in a play must be in the director's party or raid. Messages go out within the game's allowance (about ten at once, then one a second), and a long play is sent to each player by whisper, which the game does not count, falling back to the group where a whisper cannot go.
- During a boss fight, a Mythic+ run or a rated match the game sends no chat or addon messages for addons, so a play waits there.
- Trial and veteran accounts cannot send addon messages since 12.1.7: when the director casts one, the others follow them by what they say.
- Everything a play brings from another player is checked as an imported pack is: read, never run, with escape codes and slash commands left plain text, and every line is shown to you before your key sends it.

## 2.4.7

A third review: your own lines are never pushed aside, drafts survive closing the window, cleaner accents, player housing, and less work on every buff change.

**Your lines and scripts**

- **Moments wait for you:** a moment no longer throws away a line or story step you started that is waiting for your key press, and it waits until your own script has finished. A moment's script that is already playing gives up its next step rather than take your line's place.
- **Pausing moments keeps your own line:** pausing moments now drops only a waiting line a moment chose.
- **`/e` rows in scripts:** saving a script with a row like "/e bows deeply." now says that the row won't play, instead of skipping it silently in play.
- **Emote steps in a row:** back-to-back emote steps in a script are sent a moment apart, so the game doesn't drop them.
- **Lines that start with a number:** the script help explains that "0 2 coppers..." says the number instead of waiting, and such rows keep their "0 " when the script is reopened.
- **A script that hits an error ends:** it no longer counts as still playing, which held every moment back until a reload.
- **Lore you actually told:** a `{lore}` line that waited for a key press and was dropped, or `/mum lore say` while chat is locked, no longer marks its tale as heard.
- **Emote keys in lockdown:** the random emote key and emote search say chat is closed during an encounter or rated match, instead of trying to emote.

**Typed chat and accents**

- **Typed chat in encounters:** while the game locks chat in an encounter or rated match, Mummer leaves what you type alone, so your own lines always send.
- **Long typed lines:** a line your accent would make too long for one message is sent as you typed it, not cut short. "Rewrite as I type" never pushes the box past one message.
- **Clearer accents:** several Troll, Stranglethorn and Dwarf words listed twice with different meanings now read as meant ("I will be right back" no longer comes out as "right now da back").

**Scenes, voices and sharing**

- **Deleting a scene deletes its moments:** the delete question counts the scene's moments, and they go with it, instead of staying hidden and still firing.
- **Personality scenes stay as you left them:** personality scenes you deleted or renamed no longer come back, and the greeting moment is no longer added twice.
- **Action bar buttons follow a renamed scene:** renaming a scene updates its button (after combat if needed), so the button keeps working and picking it up again doesn't make a second one.
- **Exports that can't be imported:** a scene or voice too big for a pack now says which limit it passed (such as 200 lines a scene) instead of making a pack nobody can import.
- **Safer shared scenes:** a shared scene's script can no longer slip in a slash command that would run after you open and save its script, and imported packs keep only real emote names and short fallback words.
- **Less roleplay profile traffic:** a scene's RP Currently text is only sent to MyRolePlay or Total RP 3 when your profile doesn't already say it.

**Moments**

- **Player housing:** going home to your neighborhood or house is no longer "I enter an instance", a dungeon joined from home is announced again, and Say, Yell and Emote lines there wait for a key press as they do outdoors.
- **Low health and the world map:** opening the full-screen world map in a fight no longer sets off "My health drops low" on Retail.
- **Pet low health on Retail:** "My pet is badly hurt" shows as not available where the game hides your pet's health, instead of never firing.
- **Returning pets:** your pet coming back after a flight path, a vehicle or your death is no longer announced as a new pet.
- **Triggered spells:** "I cast a spell" no longer fires for spells the game casts for you, such as procs and item effects.
- **Buffs after combat:** the buff moments hear the first change right after a fight on Retail, and the campfire watch stops cleanly at an aura the game hides.
- **Duels to the death:** "A duel starts" also fires for a duel to the death.
- **Pet health label:** the pet low-health setting reads "Pet health below (%)" instead of "Mana below (%)".

**The window**

- **Unsaved edits survive closing the window:** a moment being edited is saved, and text in Paste many or the script box is still there when you reopen the window, unless you pressed Cancel or Escape.
- **RP Currently stays on its scene:** text you were typing in a scene's RP Currently box is no longer saved onto the next scene you open.
- **Dialect typing stays in its rule:** scrolling, searching, removing, adding, copying, pasting or switching list or voice while typing in the dialect builder no longer sends your next keys into a different rule.
- **Dialect copies and pastes without repeats:** copying a built-in dialect twice, or pasting words you already have, no longer adds second copies, and a full list (1,000 rules) says so.
- **Wheel on a number key or mouse button:** a wheel bound to a bare number key now hears its own release, and Set key takes the middle and side mouse buttons.
- **Quick menu from the addon compartment:** right-clicking Mummer in the addon compartment opens a quick menu that stays open.
- **Typed icon names are checked:** pressing Enter in the icon picker takes a typed name only if the game has that icon, and prefers an exact match.
- **Smaller fixes:** a `|` shows once in the moment editor's Test and on the waiting line card; the emote search key no longer types its own letter into the search; the mouse wheel outside the emote or icon picker no longer zooms the camera; long scene names in Activity are no longer cut short; journal counts never pass a zone's number of tales; and a deleted scene in Most used is named in words.

**Lighter in busy places**

- **Buff changes:** the buff moments no longer rescan every aura when a buff only refreshes its duration or stacks.
- **Raid joins at a full memory:** joining a large group when Mummer's memory of people is full sorts that memory once, not once per member.

**Release**

- **CurseForge notes in markdown**, the WoW Forever beta (interface 16002) in the TOC, and a release that stops when its tag isn't the newest changelog version.

## 2.4.6

Three small fixes found while tidying the code.

- **Campfire stories with many buffs:** on the Forever client, sitting by a campfire is now noticed even when you carry more than 64 other buffs.
- **Saved data notes:** when Mummer repairs saved data, it now says so if it shortened a script's slash command or removed script steps (a script keeps its first ten).
- **No leftover frames:** where the game won't register an event for one unit alone, Mummer no longer makes a new, unused frame each time it starts listening for it.

## 2.4.5

More from the second review: words for your own pronouns, capitals where a sentence starts, the right channel in finder groups, and less work in busy towns.

- **Your own pronouns:** `{player.they}`, `{player.them}` and `{player.their}` read the pronouns on your own Total RP 3, MyRolePlay or Kinship profile, so one voice shared by several characters speaks right for each.
- **Capitals at the start of a sentence:** write a variable with a capital letter, such as `{Target.they} smiles.`, and its word starts with a capital: "She smiles."
- **How long ago:** `{memory.ago}` says "today", "yesterday" or "3 days ago" since you last met your target.
- **Last time we met:** in a meeting line, `{memory.lastSeen}` and `{memory.ago}` now speak of the meeting before this one, not today's. A first meeting has none.
- **Party and Raid scenes in finder groups:** in a group the dungeon finder or raid finder made, with no party of your own, a Party or Raid scene now speaks in the instance channel instead of getting "You aren't in a party".
- **Your pet's kills count:** "I kill an enemy" and the kill counts now count your pet's killing blows as yours.
- **Friends, not guildmates:** "A friend comes online" no longer speaks for a guildmate who isn't on your friends list.
- **A ghost isn't hurt:** a ghost no longer speaks with hurt or badly hurt speech.
- **Scripts with `{lore}`:** a script whose first step tells a tale now says the tale the log shows, and marks only that one heard.
- **The wheel's next line:** a `|` in the line shows as one `|` in the middle of the wheel.
- **Busy towns:** the name and emote moments no longer look at every /say, /yell and /emote while they are switched off. Your own names are asked of your roleplay addon at most every few seconds, and no meeting is looked for inside an instance.

## 2.4.4

Meetings come from roleplay, and a group you join counts as meeting its members.

- **I meet a roleplayer:** no longer fires when you target someone with a roleplay profile. Like the other meetings, it now needs an emote or words between you: they aim an emote at you or say your name in /say or /e, or you aim an emote at them or speak with them targeted. It still fires once per person per login, out in the world and outside your group. When one wave is both, Mummer says the roleplayer line, not the meeting line too.
- **Joining a group is meeting its members:** when you join a party or raid, or someone joins yours, each member counts once as met, and a meeting line ("I meet someone for the first time" or "I meet someone again") speaks once for the join, out in the world. Staying in the group never counts again. A member who leaves and rejoins, or a new group with old friends, counts again. A reload keeps the count, and battleground and arena teams don't count. A dungeon group formed inside is counted without a line.
- **Room for more people:** Mummer now remembers up to 1,000 people per character, up from 200, so a few raids don't push out the friends you meet in town. When it is full, the people seen longest ago are forgotten first, as before.

## 2.4.3

Fixes from a review: shared voices keep their icons, buff moments keep to their pacing, and a few smaller repairs.

- **Shared voices keep their look:** an exported scene or voice now carries each scene's icon and RP Currently text, the wheel's slot icons and its page names. Replacing a scene from an import keeps its favorite scene key and its Most used count, and keeps its icon and Currently text when the pack has none.
- **Action bar buttons stay apart:** two scenes whose names start with the same 16 letters ("Morning greeting" and "Morning greeting (copy)") get a button each. The second is numbered, and no longer takes over the first scene's button.
- **Buff moments keep to their pacing:** "I gain a buff" and "A buff on me ends" get one chance to speak when several buffs change at once, as when you die, zone or a raid buff ends. Before, each buff got its own roll, so a line was almost certain.
- **New spells:** "I learn a new spell" no longer speaks for guild perks, a spec or talent swap, or each spell bought at a trainer: the first new spell in 10 seconds speaks for the rest.
- **Previews stay previews:** the scene page, the wheel and `/mum test` no longer mark a `{lore}` tale as heard in the Journal.
- **`/mum <scene>` in the Activity view:** a scene played by `/mum` or an action bar button now shows in the Activity view and `/mum log`, as the wheel's and the scene keys' do, a waiting line too.
- **Smaller fixes:** "I earn an achievement" no longer speaks for guild achievements; "I stand idle a while" keeps to its 1 to 30 minutes when a pack says otherwise; "My bags are full" no longer speaks on the first bag change after you switch it on with full bags; the campfire watch on WoW Forever rests while no campfire moment is on; the first-run setup shows your own dialect by name; a scene name with a `|` shows once escaped in the middle of the wheel; Paste many and the script box no longer open on top of each other; the Settings page no longer redraws twice for each step of the chatter slider.
- **Translations:** a translated phrase whose `%s` or `%d` codes don't match the English is shown in English instead of raising an error.

## 2.4.2

Replies that name the right player, more time to say a waiting line, and meetings that need a real hello.

- **Replies name the right player:** an automatic reply to an emote or a buff now names the player who emoted or buffed you, never you. A buff from a passer-by the game can't name uses the voice's "Word for my target when I have none" (by default "friend"), not whoever you have targeted.
- **More time for a waiting line:** outdoors, a line now waits 20 seconds for your key press or click, up from 8, and "How long a line waits" in Settings goes up to 2 minutes. The waiting line card counts down the seconds left. The countdown stands still while you type in a box or point at the card, for up to 2 minutes in all. A wait still at the old 8-second default moves to 20; a time you chose stays.
- **Meetings need a hello, not a click:** "I meet someone for the first time" and "I meet someone again" no longer fire when you click on or target a player. A meeting now needs someone to aim an emote at you or say your name in /say or /e, or you to aim an emote at a player you have targeted or speak with one near you targeted. Nobody is met inside a dungeon, raid, battleground, arena or scenario, or in your party or raid, and signals from one person within 5 minutes count as one meeting.
- **I meet a roleplayer:** still fires when you target a roleplayer, but no longer inside an instance or for people in your group.
- **One line for a first wave:** when a stranger's aimed /wave is also a first meeting, Mummer says the meeting line only, not the meeting line and a wave back.

## 2.4.1

`/mum ooc` sets Total RP 3 out of character, and RP Currently reaches Total RP 3.

- **`/mum ooc` and Total RP 3:** `/mum ooc`, the In character box in Settings and the sidebar status now set Total RP 3 to Out of character, so Mummer follows Total RP 3's own status from then on and it lasts through a reload. `/mum ic` puts it back.
- **No accent out of character:** typed chat keeps no accent while you are out of character.
- **RP Currently:** a scene's RP Currently text now reaches Total RP 3. It went through the same broken lookup and never arrived.

## 2.4.0

A friendlier wheel, scenes one key or button away, new moments, a lore journal and RP Currently.

- **Wheel icons:** every scene has an icon, shown on the wheel. Choose it from the icon picker on the scene page or in the Wheel view; filter by name, or type an icon's full name to use one that isn't listed.
- **Tap to keep the wheel open:** a new setting chooses what a quick tap of the wheel key does. "Plays the suggestion" is how it worked before and stays the default. "Keeps the wheel open to click" leaves the wheel up so you can click a slot, and right-click closes it. Holding, pointing and letting go works either way.
- **Named pages:** give each wheel page a short name in the Wheel view. With more than one page, a ring of page tabs shows inside the wheel; point at a tab for a moment to turn to it. Settings can hide the ring.
- **Action bar buttons:** drag a scene's icon to an action bar, or choose "Put on an action bar", for a button that plays the scene. The button is a character macro named for the scene, with its icon, and it can't be made in combat.
- **Favorite scene keys:** choose up to ten favorite scenes in Settings and give each a key under Mummer in the game's Key Bindings. A new "Search emotes" key opens the emote search.
- **The waiting line card:** outdoors, when a line waits for your next key press, a small card shows it. Click the card to say the line, drag it where you like, or drop the line. Settings can turn the card off.
- **Minimap quick menu:** right-click the minimap button for a menu of your favorite scenes and the scenes on your wheel, with mute and open. Mute has moved to shift-right-click.
- **New moments:** "My gold reaches an amount", "My class power fills up" (combo points, soul shards, holy power, chi, arcane charges and essence, where the client has them), "I gain a buff" and "A buff on me ends", each buff moment with an optional name filter.
- **Where:** every moment has a new Where filter: anywhere, out in the world, in a dungeon, in a raid, or in a battleground or arena.
- **Lore journal:** every zone tale you hear is kept in a new Journal view, region by region and zone by zone, with tales you haven't heard yet shown as ???. Open it from the sidebar or with `/mum journal`.
- **RP Currently:** a scene's new RP Currently box sets the Currently text on your Total RP 3 or MyRolePlay profile each time the scene is said. Leave it empty to keep your Currently as it is.
- **Commands in scripts:** a scripted scene's step can run a slash command that another addon added, such as one that summons a mount or changes an outfit. The game's own commands and `/mum` are never run, and these steps are dropped from scenes and voices you import.
- **Most used:** the Activity view's new Most used button lists the scenes and emotes you play most with this voice. Play one from the list, put them all on a new wheel page, or start counting again.
- **First-run setup:** the first time a new account opens Mummer, a short setup asks for a personality, a dialect and the wheel key. Skip it if you like; `/mum setup` brings it back.
- **What's new:** after an update, a short note says what changed, once. `/mum news` shows it again.
- **Translations:** each release now sends every English phrase to the CurseForge localization page, so translators there always have the newest ones.
- **Wago:** the addon file now carries Mummer's Wago project ID, so tagged releases upload to Wago as well as CurseForge.

## 2.3.0

Personalities, local lore, eleven new moments and a better emote picker.

- **Personality presets:** twelve personalities (Noble, Brute, Scholar, Trickster, Reveler, Mystic, Gentle soul, Mercenary, Nervous wreck, Zealot, Stoic veteran and Outlaw). Each gives a voice six scenes with their moments: a greeting, an arrival line, a battle cry, a victory line, a cry when badly hurt and an idle emote. Pick one in Settings or with `/mum personality <name>`. Tick "Use my RP profile's personality traits", or type `/mum personality profile`, and the traits on your Total RP 3, Kinship or MyRolePlay profile choose it, with your own pick kept for when they don't lean far enough. Untouched personality scenes are swapped when the personality changes, and ones you edited stay.
- **Zone lore:** three short tales for each of 79 zones and capitals in the Eastern Kingdoms, Kalimdor, Outland, Northrend and Pandaria. The new variable `{lore}` puts one in a line, the new "Local lore" starter scene tells one in /say, and `/mum lore` prints one for you (`/mum lore say` says it). Tales are keyed by English zone names, so `{lore}` stays empty on other client languages for now.
- **New moments:** "My pet dies", "My pet is badly hurt", "My pet levels up", "My mana runs low", "A friend comes online", "I learn a new spell", "My reputation rises", "My bags are full" and "We defeat a boss", plus "I land a critical hit" and "I interrupt a spell" on the clients where addons can read the combat log. New variables `{boss}`, `{faction}` and `{standing}`.
- **Critters and the fallen:** "I target a character" has a new Kind filter (friendly, hostile, critter or dead), and two new starter scenes use it: Critter, for when you target a rabbit or a squirrel, and Corpse, for a fallen foe.
- **Keys for a whim:** three new key bindings say a line from a random scene, show a quirk, or do a random emote (from your favorites, or else a friendly, happy or silly one). The new Quirks starter scene holds the quirks: little things your character does, like checking their pack again. `/mum random`, `/mum random emote` and `/mum quirk` do the same.
- **Emote picker:** each emote shows its mood, your favorites and recently used emotes come first, and typing a mood's name (happy, sad, rude and so on) narrows the list to it. Right-click an emote to make it a favorite.
- **Small comforts:** a launcher for data bar addons such as Titan Panel, ChocolateBar and Bazooka, when one of them is installed. The window closes when combat starts and comes back when it ends (Settings can turn that off). `/mum last` opens the line you said last in the editor.
- **Starter scenes:** `/mum starters` adds any starter scene a voice doesn't have yet, so voices made before 2.3.0 can get Local lore, Quirks, Critter and Corpse.
- **CurseForge:** the addon file now carries Mummer's CurseForge project ID, so tagged releases upload there.
- **Heads-up:** `/mum starters`, `/mum personality`, `/mum lore`, `/mum random`, `/mum quirk` and `/mum last` are new commands, so a scene whose name starts with one of those words can no longer be played by typing `/mum` and its name. Play it from the window or the wheel instead, or rename it.

## 2.2.0

Three things roleplayers asked for: your character's body in their voice, fuller allied-race accents, and a pet that speaks.

- **Drunk speech:** a voice with "Slur my lines when I'm drunk" on slurs its lines more at each stage the game tells you of, tipsy, drunk and smashed. An "s" turns to "sh", a word drags out its last vowel, a "*hic*" slips in, and a smashed line trails off. It wears off when the game says you're sober, or 20 minutes after the last stage you heard of. Off by default.
- **Hurt speech:** a voice with "Falter when I'm badly hurt" on breaks its lines up with pauses and a stammer below a third of your health, and more so below a sixth. Where the game hides health in combat, its red low-health warning counts. Off by default.
- Both lay over any accent, apply only to Mummer's own lines, and leave names, links, raid markers and commands alone. In an emote only the quoted speech changes. Both are kept with the voice, copied with it and carried in a voice export.
- **Your pet speaks:** a new scene channel, "My pet". Its lines go out as your emote about your pet or companion, after its name, with none of your accent, slur or wounds. A line that is only speech in quotes becomes `says, "..."`. With no pet out the scene says nothing, uses no line, and the log says why. New variable `{pet.name}`.
- **Allied-race accents:** Nightborne, Void Elf, Worgen, Mechagnome, Kul Tiran, Zandalari, Mag'har, Highmountain, Lightforged, Dracthyr and Earthen each have 20 to 40 more words and phrases of their own, and there are two new dialects, Dark Iron Dwarf and Vulpera.

## 2.1.2

A lighter Mummer: less work in the background for moments you haven't switched on.

- **Target moments:** the twice-a-second check of your target no longer reads the NPC you target, or asks your roleplay addon about a player you target, unless an "I target a character" or "I meet a roleplayer" moment is switched on in the voice you're using.
- **Eating and buffs:** your auras are no longer scanned on every aura change unless an "I eat or drink" or "Someone buffs me" moment is switched on. A moment switched on later starts from what you have then, so food you were already eating or a buff you already had doesn't speak.
- **Kills:** on the Classic clients, where addons can read the combat log, every combat-log event is now read once instead of once for each kill moment. In a raid that is hundreds of reads a second saved. Kill counts are unchanged.
- **Dialects:** a voice with its own dialect rules no longer rebuilds and re-sorts its whole word list for every line, every accent layer and, with "Rewrite as I type", every word typed. The list is built once and kept until the dialect or its rules change, and an edited rule still applies straight away.
- **Moments:** an event for a kind of moment you have none of switched on now does no work at all.

## 2.1.1

A bug fix for the Escape menu.

- **The Escape menu:** with EllesmereUI's buttons in the menu, the Mummer button no longer sits on top of the AddOns button. The game's buttons after Shop now move down to make room for Mummer's button as well as EllesmereUI's, and the menu grows to fit both. This works whichever order the two addons set up the menu in, on every client.
- **The Escape menu's height:** the menu no longer runs far too tall, with an empty strip below Return to Game. It is now sized to fit where its buttons sit, rather than grown by Mummer's button each time it was laid out.

## 2.1.0

A new dialect for Tauren who moo.

- **Tauren (Moo):** a new Speech dialect, listed after Highmountain Tauren, for Tauren who moo. Its own word list of about 300 words and phrases turns everyday chat into cow puns and herd talk: `hello` becomes `moo-llo`, `amazing` becomes `a-moo-zing`, `seriously` becomes `moo-riously`, `money` becomes `moolah`, friends are herdmates, eating is grazing, `lol` is `moo-ha-ha` and `grats` is `con-graz-ulations`. Words that start with "mo" are drawn out (`more` becomes `mooore`, `mountain` becomes `mooountain`) and so is any "oo" (`good` becomes `goood`), while short words, a "mo" inside a word and names are left alone. Now and then it adds a "Moo." of its own: after a sentence, echoing its mark ("Ready? Moo?"), or closing a line that ends on a word ("let's go, moo"). That happens on about two lines in five at full accent strength, less at lower strength, at most once a line, never inside a link or raid marker, and not on a line that already moos. It works like every other dialect: on Mummer's own lines, on typed chat in the channels you choose, in emotes (only the quoted speech), with "Rewrite as I type", and slash commands such as `/moo` are left alone. The plain Tauren dialect is unchanged.

## 2.0.2

A pacing and polish release.

- **Auto attacks are quieter:** a moment raised by an auto attack (melee Auto Attack, the hunter's Auto Shot, wand Shoot, bow, gun and crossbow Shoot, and Throw) now costs four times an ordinary line from the chatter budget, since these go off by themselves every swing or shot. At Quiet a moment that speaks on any harmful spell now says about 4 lines in ten minutes of shooting instead of about 18. Other spells cost what they did, and a moment you set to Urgent still speaks every time.
- **Skill-ups are quieter:** "My skill goes up" (formerly "I train a skill") is now paced like gathering and costs an ordinary line from the chatter budget, instead of speaking on almost every weapon, defense or profession point as a free milestone.
- **Dungeon and raid entries:** "I enter an instance" no longer speaks again when you run back into the same instance within half an hour, as after a wipe or a trip out to repair.
- **Achievements:** several achievements earned together (a dungeon run, a chain of levels) now speak once instead of once each.
- **Kill counts:** `{kills}` and `{killsTotal}` in an "I kill an enemy" line now count the kill being spoken of, instead of reading one too low.
- **Held lines:** a line waiting for your key press is dropped if its scene or moment is deleted or switched off meanwhile, a moment's scripted scene stops when its moment is switched off, and a held line that is never said no longer moves the mood.
- **Scripted scenes:** while a moment's script plays, no other moment talks over it (the wheel and `/mum` still can), and muting no longer drops the next step of a script you played from the wheel or `/mum`. A script played from the wheel is logged with how it ended.
- **Meetings:** a first meeting picks a line meant for strangers, and targeting yourself is no longer a meeting.
- **Lines:** editing a voice setting no longer lets the line just said come straight round again, nor does a line whose condition does not fit at a refill. A composed line with only `@speech` or `@close` groups now composes, and a `!level` line on "I gain a level" counts the level just reached.
- **Dungeon arrivals:** a zone moment with a delay no longer speaks a second time for a dungeon the instance moment already spoke for.
- **Moments after a fight:** "I eat or drink" and "Someone buffs me" are heard again after combat, and boarding a flight path while mounted is a flight rather than a dismount.
- **Dialects:** "Rewrite as I type" keeps names and a mid-sentence "I" as Enter does; no dialect says an article twice ("da da village"); copying a built-in brings both its words and its letter sounds; and the Speech dialect list still names your own dialect when its name box is cleared.
- **Wording and screens:** clearer moment sentences ("I loot an item of rare quality or better", "Every 100 kills I make", "My skill goes up"); the pacing page shows lines per minute and explains the chatter budget on every preset; the moment editor shows what Automatic priority means and which pacing row applies; the sidebar says Muted when muted; the two kinds of hold read differently in Activity; empty filters say so; repeated "no scene" rows collapse and name the moment; the moment cooldown box takes four digits with its own tip; and the dialect "Use" tip says what it does.

## 2.0.1

A bug-fix release for every client. Nothing new to learn: what was meant to work now does.

- **Typed chat and the dialect:** Mummer no longer replaces the game's chat functions; it hooks them, so `/cast`, `/use` and macros typed or run in combat are never blocked by it, and an error in the dialect can no longer stop a message being sent. The chat type is read the way the game stores it, so whispers stay plain unless you turn them on, emotes dialect only the quoted speech, the party, raid and guild switches work, and numbered, trade and community channels are left alone. Typed chat is caught through the game's own pre-send event, so whisper windows opened during play are dialected too, and a line the dialect leaves unchanged keeps its full length with item links. "Rewrite as I type" no longer dialects a line twice when you press Enter, a line recalled from chat history goes out as it was, and the accent strength is rolled once per line.
- **Dialect wording:** about 290 dialect words and phrases that never loaded now do, and around 3,800 stray entries that would have mangled common words are removed. Raid markers (`{skull}`), web links, color names and `.` or `!` commands are left untouched; a long line is cut at a whole word without breaking a link; your own rules always win over a built-in word; capitals are kept (`HELLO` stays loud, names such as Thrall are not respelled); accented letters count as letters while dashes, ellipses and curly quotes do not; shorthand typed in capitals (BRB) is not shouted; a word finished after a backspace is dialected whole; and "y" is no longer read as "why". "Goodbye, see you later" no longer says the same farewell twice ("Walk in the Light, walk in the Light") in any dialect. Your own builder rules apply when your own dialect is chosen, as the switch says, and words from the old one-box dictionary carry over as your own dialect, or keep being spoken alongside a built-in dialect you chose. A 2.0.0 voice that spoke builder words with no dialect chosen keeps speaking them.
- **Lines that go out:** a dialect rule or imported voice can no longer put a stray `|` into chat and stop a voice from speaking; a line the game refuses is logged as blocked and starts no cooldown.
- **Memory:** `{memory.times}` and `{memory.lastSeen}` work for players with a roleplay profile, and two characters of the same name on different realms are kept apart.
- **Pacing:** a line that goes unsaid gives back only its own cost, so the chatter budget no longer lets the voice talk more than its pacing.
- **Scripted scenes:** a moment's script stops when you mute, pause or go out of character, and once a step has been heard the script counts as said, so its opening is not repeated. A script played from the wheel or `/mum` whose first step waits no longer loses that step outdoors.
- **Moments that share an action:** the more specific moment now speaks (a gesture before an emote at you, a holiday greeting before the login line, entering a dungeon before entering a zone, stealth before a shapeshift or spell).
- **Every language:** skill-ups, duel results and home-ground zones are read from the game's own text, so they work on non-English clients; duels won by retreat count, and a duel you ask for counts too, including `/duel` typed with no name.
- **Races:** corrected racial spells (Nightborne, Lightforged, Highmountain, Pandaren), racial scenes only for spells your character knows, the Earthen race recognized, Dark Iron Dwarf, Vulpera and Haranir scenes added, and every race and combo emote written so it fits any character.
- **Other moments:** a flight path no longer counts as mounting, world quests and bonus objectives don't trigger quest moments, "someone buffs me" ignores zone and quest auras, eating and drinking are recognized on every client, an account-wide achievement earned before doesn't fire, a buff from a passing player counts again, and "Yes, sir" no longer counts as someone saying your RP name.
- **The window:** Escape in a box gives back what was there instead of saving; a scene rename is kept when you click away; Shift+Enter starts a new row in the line editor; opening another line or moment saves the one you were editing; letting go in the middle of the wheel plays the scene it showed; names with color or link codes are shown as plain text, in the gallery too; switching scenes drops an unsaved moment draft whatever the scroll position; and the voice in use can't be deleted.
- **The Escape menu:** its buttons no longer slide down each time the menu opens, the Mummer button always sits under the right game button, and the Mummer button now appears on the Classic clients too.
- **Mute** now says what it does: moments are silenced, and the wheel and `/mum` still speak.
- **Debug commands:** `/mum menu` and `/mum dialect` are now `/mum debug menu` and `/mum debug dialect`, so scenes whose names start with those words play.
- Scene names are unique regardless of capitals, and imported voices are cleaned to the same standard as edits made in the window, with long names cut to fit and old one-box words kept one rule per row.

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
- Themes: Storybook, Modern Dark and Blizzard, and an EllesmereUI skin that follows its accent color.
- MyRolePlay support: RP names, titles and pronouns, silence while Out Of Character, profile-linked voices.
- Starter scenes and optional class scenes.
- A minimap button and, on Retail, an addon compartment entry.
- Runs on Retail, Mists of Pandaria Classic, Wrath Classic, Burning Crusade Classic, Classic Era and the WoW Forever client.
