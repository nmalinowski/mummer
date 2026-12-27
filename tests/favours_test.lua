-- Favors, after Manners: who buffed, raised or cured you (Core/Favours.lua), the buff back card
-- with its secure button (UI/BuffBack.lua), asking politely, the two thanks moments and the
-- Favors view.
local test = guardedTest

local AI, FORT, SHOUT = 1459, 21562, 6673

-- A mage who knows Arcane Intellect, in a party with Bob the priest (party1), in the world.
local function loaded(class, known)
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Tester-TestRealm")
  ns.Bus.emit("addon.loaded")
  WORLD.player.class, WORLD.player.classLocal = class or "MAGE", "Mage"
  WORLD.spells[AI] = { name = "Arcane Intellect", helpful = true }
  WORLD.spells[FORT] = { name = "Power Word: Fortitude", helpful = true }
  WORLD.spells[SHOUT] = { name = "Battle Shout", helpful = true }
  WORLD.known = known or { [AI] = true }
  IsPlayerSpell = function(id) return WORLD.known[id] == true end
  UnitPowerType = function(u) local info = WORLD[u]; return info and info.power or 0 end
  WORLD.group = true
  WORLD.party1 = { name = "Bob", guid = "Player-1-0002", class = "PRIEST", classLocal = "Priest" }
  WORLD.auras = {}
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(6)
  return ns
end

-- Bob's buff lands on the player.
local function buffedByBob(name, id)
  WORLD.auras = { { name = name or "Power Word: Fortitude", spellId = id or FORT, sourceUnit = "party1",
    isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
end

local function card(ns)
  local parts, shown = ns.BuffBack.parts()
  return parts, shown
end

test("a buff from somebody you can buff back is owed, and the card offers your buff", function()
  local ns = loaded()
  buffedByBob()
  local owed = ns.Favours.owed()
  eq(#owed, 1)
  eq(owed[1].name, "Bob-TestRealm")
  eq(owed[1].buff, "Power Word: Fortitude")
  truthy(ns.BuffBack.isShown())
  local parts = card(ns)
  eq(parts.frame:GetAttribute("type"), "macro")
  eq(parts.frame:GetAttribute("macrotext"), "/targetexact Bob\n/cast [help] Arcane Intellect\n/cleartarget")
  truthy(findText(parts.frame, ns.L("BUFF_BACK_TITLE", "Bob")))
  truthy(findText(parts.frame, ns.L("BUFF_BACK_TEXT", "Power Word: Fortitude", "Arcane Intellect")))
end)

test("with a target of your own, the macro gives it back", function()
  local ns = loaded()
  WORLD.target = { name = "Wolf", guid = "Creature-0-1", hostile = true }
  buffedByBob()
  eq(card(ns).frame:GetAttribute("macrotext"), "/targetexact Bob\n/cast [help] Arcane Intellect\n/targetlasttarget")
  WORLD.target = nil
  fire("PLAYER_TARGET_CHANGED")
  eq(card(ns).frame:GetAttribute("macrotext"), "/targetexact Bob\n/cast [help] Arcane Intellect\n/cleartarget",
    "a cleared target is not brought back")
end)

test("a shout is cast as it is", function()
  local ns = loaded("WARRIOR", { [SHOUT] = true })
  buffedByBob()
  eq(card(ns).frame:GetAttribute("macrotext"), "/cast Battle Shout")
end)

test("with no buff to give, the favor is only thanked and no card shows", function()
  local ns = loaded("ROGUE", {})
  buffedByBob()
  eq(#ns.Favours.owed(), 0)
  eq(ns.Favours.ledger()[1].state, "thanked")
  truthy(not ns.BuffBack.isShown())
end)

test("a buff that needs mana is not offered to somebody with none", function()
  local ns = loaded()
  WORLD.party1.power = 1   -- rage
  buffedByBob()
  eq(#ns.Favours.owed(), 0, "Arcane Intellect is no use to them")
  eq(ns.Favours.ledger()[1].state, "thanked")
  truthy(not ns.BuffBack.isShown())
end)

test("a press and then the cast mark the favor returned, and the card goes", function()
  local ns = loaded()
  buffedByBob()
  local parts = card(ns)
  parts.frame:GetScript("PreClick")(parts.frame, "LeftButton")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", AI)
  local favour = ns.Favours.ledger()[1]
  eq(favour.state, "returned")
  eq(favour.gave, "Arcane Intellect")
  truthy(not ns.BuffBack.isShown())
end)

test("a cast long after the press, or of another spell, returns nothing", function()
  local ns = loaded()
  buffedByBob()
  local parts = card(ns)
  parts.frame:GetScript("PreClick")(parts.frame, "LeftButton")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", FORT)
  advance(10)
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-2", AI)
  eq(ns.Favours.ledger()[1].state, "owed")
end)

test("the close button lets the favor go", function()
  local ns = loaded()
  buffedByBob()
  click(card(ns).close.frame)
  eq(ns.Favours.ledger()[1].state, "letgo")
  truthy(not ns.BuffBack.isShown())
end)

test("in a fight the card stays as it was, and catches up when the fight ends", function()
  local ns = loaded()
  buffedByBob()
  WORLD.combat = true
  ns.Favours.letGo(ns.Favours.ledger()[1].id)
  truthy(ns.BuffBack.isShown(), "a secure frame is not hidden in combat")
  WORLD.combat = false
  fire("PLAYER_REGEN_ENABLED")
  truthy(not ns.BuffBack.isShown())
end)

test("a favor is owed once per person, and an hour later no longer offered", function()
  local ns = loaded()
  buffedByBob()
  WORLD.auras = {}
  fire("UNIT_AURA", "player")
  buffedByBob()
  eq(#ns.Favours.owed(), 1)
  eq(#ns.Favours.ledger(), 2)
  advance(ns.Favours.OWED_SECONDS + 1)
  eq(#ns.Favours.owed(), 0)
end)

test("with the card switched off, buffs are not kept and the card never shows", function()
  local ns = loaded()
  ns.Store.setSetting("buffBack", false)
  buffedByBob()
  eq(#ns.Favours.ledger(), 0)
  truthy(not ns.BuffBack.isShown())
end)

test("somebody who raises you is kept and thanked by the resurrected moment", function()
  local ns = loaded()
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Thanks")
  ns.Store.addLine(scene.id, "Thank you, {target.name}!")
  local m = ns.Store.addMoment("social.resurrected", scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  WORLD.player.dead = true
  fire("RESURRECT_REQUEST", "Bob")
  advance(3)
  WORLD.player.dead = false
  fire("PLAYER_ALIVE")
  local favour = ns.Favours.ledger()[1]
  eq(favour.kind, "rez")
  eq(favour.name, "Bob-TestRealm")
  local said = sent()
  truthy(said[1] and said[1].text == "Thank you, Bob!", "the thanks names who raised you")
end)

test("an offer long past, or a release to the graveyard, thanks nobody", function()
  local ns = loaded()
  fire("RESURRECT_REQUEST", "Bob")
  advance(200)
  fire("PLAYER_ALIVE")
  eq(#ns.Favours.ledger(), 0)
  fire("RESURRECT_REQUEST", "Bob")
  WORLD.player.ghost = true
  fire("PLAYER_ALIVE")
  eq(#ns.Favours.ledger(), 0)
end)

test("on a client with the combat log, a dispel from another player is a cure", function()
  MOCK.flavor = "era"
  local ns = loaded()
  local scene = ns.Store.addScene("Thanks")
  ns.Store.addLine(scene.id, "My thanks.")
  ns.Store.addMoment("social.cured", scene.id)
  local FRIENDLY, HOSTILE = 0x511, 0x548
  -- An enemy priest purging your buff is no cure.
  WORLD.cleu = { 0, "SPELL_DISPEL", false, "Player-1-0009", "Mean", HOSTILE, 0, "Player-1-0001", "Tester", 0, 0, 527,
    "Dispel Magic", 2, 10938, "Power Word: Fortitude", 2, "BUFF" }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  eq(#ns.Favours.ledger(), 0, "an enemy's purge is not thanked")
  -- A friend's dispel of your own buff is not one either.
  WORLD.cleu = { 0, "SPELL_DISPEL", false, "Player-1-0002", "Bob", FRIENDLY, 0, "Player-1-0001", "Tester", 0, 0, 527,
    "Dispel Magic", 2, 10938, "Power Word: Fortitude", 2, "BUFF" }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  eq(#ns.Favours.ledger(), 0)
  WORLD.cleu = { 0, "SPELL_DISPEL", false, "Player-1-0002", "Bob", FRIENDLY, 0, "Player-1-0001", "Tester", 0, 0, 527,
    "Dispel Magic", 2, 8122, "Psychic Scream", 32, "DEBUFF" }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  local favour = ns.Favours.ledger()[1]
  eq(favour.kind, "cure")
  eq(favour.buff, "Dispel Magic")
  WORLD.cleu = { 0, "SPELL_DISPEL", false, "Player-1-0001", "Tester", 0, 0, "Player-1-0001", "Tester", 0, 0, 527 }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  eq(#ns.Favours.ledger(), 1, "your own dispel is no favor")
end)

test("asking whispers your target one polite line for a buff you lack", function()
  local ns = loaded()
  WORLD.target = { name = "Bob", guid = "Player-1-0002", class = "PRIEST", classLocal = "Priest" }
  sent()
  local ok, message = ns.Favours.ask("target")
  truthy(ok)
  eq(message, ns.L("FAVOUR_ASKED", "Bob", "Power Word: Fortitude"))
  local whisper = sent()[1]
  eq(whisper.channel, "WHISPER")
  eq(whisper.target, "Bob")
  eq(whisper.text, ns.L("FAVOUR_ASK_LINE", "Power Word: Fortitude"))
  WORLD.auras = { { name = "Power Word: Fortitude", spellId = FORT } }
  local _, nothing = ns.Favours.ask("target")
  eq(nothing, ns.L.FAVOUR_ASK_NOTHING, "you already wear it")
  WORLD.target = nil
  local _, nobody = ns.Favours.ask("target")
  eq(nobody, ns.L.FAVOUR_ASK_NOBODY)
end)

test("/mum ask, /mum favors and the older /mum favours", function()
  local ns = loaded()
  printed()
  ns.Slash.handle("ask")
  eq(printed()[1], ns.L.FAVOUR_ASK_NOBODY)
  ns.Slash.handle("favors")
  eq(ns.Window.current(), "favours")
  ns.Window.open("wheel")
  eq(ns.Window.current(), "wheel")
  ns.Slash.handle("favours")
  eq(ns.Window.current(), "favours", "the 3.0.0 spelling still opens the page")
end)

test("the Favors view lists the ledger, lets an owed favor go and clears it", function()
  local ns = loaded()
  buffedByBob()
  ns.Window.open("favours")
  local V = ns.FavoursView
  truthy(findText(V.frame, ns.L("FAVOUR_SUMMARY", 1, 1, 0)))
  local favour = ns.Favours.ledger()[1]
  eq(V.rowText(favour), ns.L("FAVOUR_ROW", "Bob", "Power Word: Fortitude", ns.L.AGO_NOW))
  eq(V.stateText(favour), ns.L.FAVOUR_STATE_OWED)
  local confirm, onYes = ns.UI.Confirm, nil
  ns.UI.Confirm = function(_, _, fn) onYes = fn end
  click(V.clear.frame)
  ns.UI.Confirm = confirm
  truthy(onYes, "clearing asks first")
  onYes()
  eq(#ns.Favours.ledger(), 0)
  truthy(findText(V.frame, ns.L.FAVOUR_EMPTY))
end)

test("saved favors are repaired: the broken are dropped and the newest kept", function()
  local ns = fresh()
  local db = { favours = {
    { id = 2, owner = "Tester-TestRealm", kind = "buff", name = "Bob-TestRealm", buff = "Fortitude", at = 5, state = "owed" },
    { id = 3, owner = "Tester-TestRealm", kind = "dance", name = "Bob-TestRealm", at = 5, state = "owed" },
    { id = 4, owner = "Tester-TestRealm", kind = "rez", name = "", at = 5, state = "thanked" },
  } }
  ns.Store.load(db, {}, "Tester-TestRealm")
  eq(#ns.Store.favours(), 1)
  eq(ns.Store.favours()[1].target, "Bob-TestRealm")
  eq(db.settings.nextFavour, 3)
end)

test("a paladin gives each class its own blessing, and can pick another", function()
  local ns = loaded("PALADIN", { [19740] = true, [19742] = true, [20217] = true })
  WORLD.spells[19740] = { name = "Blessing of Might", helpful = true }
  WORLD.spells[19742] = { name = "Blessing of Wisdom", helpful = true }
  WORLD.spells[20217] = { name = "Blessing of Kings", helpful = true }
  buffedByBob()
  eq(card(ns).frame:GetAttribute("macrotext"), "/targetexact Bob\n/cast [help] Blessing of Wisdom\n/cleartarget",
    "a priest lives by mana")
  ns.Window.open("favours")
  truthy(ns.FavoursView.blessings.frame:IsShown())
  local menu = ns.FavoursView.blessingMenu()
  local priest
  for _, entry in ipairs(menu) do if entry.text == ns.L.FAVOUR_CLASS_PRIEST then priest = entry end end
  eq(#priest.submenu, 3)
  for _, item in ipairs(priest.submenu) do if item.text == "Blessing of Kings" then item.onClick() end end
  ns.BuffBack.refresh()
  eq(card(ns).frame:GetAttribute("macrotext"), "/targetexact Bob\n/cast [help] Blessing of Kings\n/cleartarget")
end)

test("buffing somebody back says a line to them, in your voice", function()
  local ns = loaded()
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Back")
  ns.Store.addLine(scene.id, "A spark of wit for you, {target.name}.")
  local m = ns.Store.addMoment("social.buffedBack", scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  buffedByBob()
  local parts = card(ns)
  parts.frame:GetScript("PreClick")(parts.frame, "LeftButton")
  sent()
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-1", AI)
  local said = sent()
  eq(said[1] and said[1].text, "A spark of wit for you, Bob.")
end)

-- Services: water, portals and summons asked for in chat ------------------------------------------

test("an ask for a portal you know puts it on the card, ahead of a favor", function()
  local ns = loaded("MAGE", { [AI] = true, [10059] = true })
  WORLD.spells[10059] = { name = "Portal: Stormwind", helpful = true }
  buffedByBob()
  fire("CHAT_MSG_SAY", "anyone port to SW please?", "Ann-TestRealm")
  local parts, shown = card(ns)
  truthy(shown.ask)
  eq(parts.frame:GetAttribute("macrotext"), "/targetexact Ann\n/cast Portal: Stormwind\n/cleartarget")
  truthy(findText(parts.frame, ns.L("SERVICE_PORTAL", "Ann")))
  parts.frame:GetScript("PostClick")(parts.frame, "LeftButton")
  local _, after = card(ns)
  truthy(after.favour, "answered: the favor comes back")
end)

test("a summon and water are read, and what you cannot give is not offered", function()
  local ns = loaded("WARLOCK", { [698] = true })
  WORLD.spells[698] = { name = "Ritual of Summoning", helpful = true }
  WORLD.spells[5504] = { name = "Conjure Water", helpful = true }
  eq(ns.Services.read("LF summon to the dungeon pls"), "summon")
  eq(ns.Services.read("wtb water"), nil, "a warlock conjures no water")
  eq(ns.Services.read("I summon the courage"), nil, "no ask in it")
  eq(ns.Services.read("I can sum it up"), nil, "loose words are no ask")
  eq(ns.Services.read("can i get a summon"), "summon")
  eq(ns.Services.read("port to org?"), nil, "no portal known")
  WORLD.known[5504] = true
  eq(ns.Services.read("any water please"), "water")
  fire("CHAT_MSG_WHISPER", "need water pls", "Ann-OtherRealm")
  local parts = card(ns)
  eq(parts.frame:GetAttribute("macrotext"), "/targetexact Ann-OtherRealm\n/cast Conjure Water", "water stays targeted, for the trade")
end)

test("an ask is offered for two minutes, and none with the switch off", function()
  local ns = loaded("WARLOCK", { [698] = true })
  WORLD.spells[698] = { name = "Ritual of Summoning", helpful = true }
  fire("CHAT_MSG_CHANNEL", "summon please", "Stranger-TestRealm")
  eq(#ns.Services.asks(), 0, "no summons for somebody outside your group")
  WORLD.party2 = { name = "Ann", guid = "Player-1-0004" }
  fire("CHAT_MSG_PARTY", "summon please", "Ann-TestRealm")
  eq(#ns.Services.asks(), 1)
  advance(ns.Services.ASK_SECONDS + 1)
  eq(#ns.Services.asks(), 0)
  ns.Store.setSetting("services", false)
  fire("CHAT_MSG_PARTY", "summon please", "Ann-TestRealm")
  eq(#ns.Services.asks(), 0)
  fire("CHAT_MSG_PARTY", "summon please", "Tester-TestRealm")
  eq(#ns.Services.asks(), 0, "never your own")
end)

test("loading screens never start a second timer for the card", function()
  loaded()
  local real, made = C_Timer.NewTicker, 0
  C_Timer.NewTicker = function(delay, ...) if delay == 30 then made = made + 1 end return real(delay, ...) end
  for _ = 1, 3 do fire("PLAYER_ENTERING_WORLD", false, false) end
  eq(made, 0, "the timer from the first loading screen is the only one")
  C_Timer.NewTicker = real
end)

test("a drag that a fight catches is set in place when the fight ends", function()
  local ns = loaded()
  buffedByBob()
  local parts = card(ns)
  local placed = 0
  local clear = parts.frame.ClearAllPoints
  parts.frame.ClearAllPoints = function(self) placed = placed + 1 return clear(self) end
  parts.frame:GetScript("OnDragStart")(parts.frame)
  WORLD.combat = true
  parts.frame:GetScript("OnDragStop")(parts.frame)
  eq(placed, 0, "a secure frame is not set anew in a fight")
  truthy(ns.Store.settings().buffBackAt, "the place is kept")
  WORLD.combat = false
  fire("PLAYER_REGEN_ENABLED")
  truthy(placed > 0, "it is set in place when the fight ends")
end)

test("the game's cast-on-key-down setting reaches the card without a reload", function()
  local ns = loaded()
  buffedByBob()
  local parts = card(ns)
  eq(parts.frame.clicks[1], "LeftButtonUp")
  GetCVarBool = function(name) return name == "ActionButtonUseKeyDown" end
  WORLD.combat = true
  fire("CVAR_UPDATE", "ActionButtonUseKeyDown")
  eq(parts.frame.clicks[1], "LeftButtonUp", "not in a fight")
  WORLD.combat = false
  fire("PLAYER_REGEN_ENABLED")
  eq(parts.frame.clicks[1], "LeftButtonDown")
  GetCVarBool = nil
end)

test("each character keeps its own ledger, and clearing it redraws once", function()
  local ns = loaded()
  for i = 1, 301 do
    ns.Store.addFavour({ owner = "Alt-TestRealm", kind = "buff", name = "P" .. i, target = "P" .. i, at = i, state = "thanked" })
  end
  for i = 1, 3 do
    ns.Store.addFavour({ owner = "Tester-TestRealm", kind = "buff", name = "Q" .. i, target = "Q" .. i, at = i, state = "thanked" })
  end
  eq(#ns.Favours.ledger(), 3, "the busy alt pushed out none of this character's")
  local changes = 0
  ns.Bus.on("store.changed", function(what) if what == "favours" then changes = changes + 1 end end)
  ns.Favours.clear()
  eq(#ns.Favours.ledger(), 0)
  eq(changes, 1)
  eq(#ns.Store.favours(), 300, "the alt's are kept")
end)

test("a druid in cat or bear form still lives by mana", function()
  local ns = loaded()
  WORLD.party1 = { name = "Bob", guid = "Player-1-0002", class = "DRUID", classLocal = "Druid", power = 3 }
  buffedByBob("Mark of the Wild", 1126)
  eq(#ns.Favours.owed(), 1, "energy in cat form, but Arcane Intellect is still of use")
end)

test("a buff from somebody's pet is no favor owed to the pet", function()
  local ns = loaded()
  WORLD.partypet1 = { name = "Imp", guid = "Creature-0-1-2-3-416-0001" }
  WORLD.auras = { { name = "Blood Pact", spellId = 6307, sourceUnit = "partypet1", isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(#ns.Favours.owed(), 0)
  WORLD.partypet1 = nil
end)

test("Horn of Winter is a buff back only where it is a party buff", function()
  for flavor, offered in pairs({ retail = false, mop = true }) do
    MOCK.flavor = flavor
    local ns = loaded("DEATHKNIGHT", { [57330] = true })
    WORLD.spells[57330] = { name = "Horn of Winter", helpful = true }
    local gift = ns.Favours.giftFor("party1")
    eq(gift ~= nil, offered, flavor)
  end
end)

test("a blocked or locked whisper does not count as asking", function()
  local ns = loaded()
  WORLD.target = WORLD.party1
  sent()
  MOCK.forbidden = { SendChatMessage = true }
  local ok, message = ns.Favours.ask()
  eq(ok, nil); eq(message, ns.L.FAVOUR_ASK_FAILED)
  MOCK.forbidden = nil
  WORLD.chatLockdown = true
  eq(ns.Favours.ask(), nil)
  eq(#sent(), 0)
  eq(ns.Achievements.count("asked"), 0)
  WORLD.chatLockdown = false
  truthy(ns.Favours.ask())
  eq(ns.Achievements.count("asked"), 1)
end)

test("the word if does not redirect a portal request to Ironforge", function()
  local ns = loaded("MAGE", { [11416] = true, [53142] = true })
  WORLD.spells[11416] = { name = "Portal: Ironforge" }
  WORLD.spells[53142] = { name = "Portal: Dalaran" }
  local _, id = ns.Services.read("If anyone can, portal to Dalaran please?")
  eq(id, 53142)
  eq(ns.Services.read("If anyone can, portal please?"), nil)
  local _, ironforge = ns.Services.read("port to IF please")
  eq(ironforge, 11416)
end)

test("expired requests are released without dropping a more recent request", function()
  local ns = loaded("MAGE", { [5504] = true })
  WORLD.spells[5504] = { name = "Conjure Water" }
  ns.Services.heard("water please", "Bob")
  advance(60)
  ns.Services.heard("water please", "Ann")
  advance(61)
  local active = ns.Services.asks()
  eq(#active, 1); eq(active[1].name, "Ann-TestRealm")
  -- Filtering the public list alone would retain expired entries in the queue.
  for i = 1, 10 do
    local name, value = debug.getupvalue(ns.Services.asks, i)
    if name == "asks" then eq(#value, 1); return end
  end
  error("request queue not found")
end)

test("the buff back title and text leave the close button clear", function()
  local ns = loaded()
  buffedByBob()
  local parts = card(ns)
  for _, theme in ipairs({ "modern", "storybook", "blizzard" }) do
    truthy(ns.Theme.use(theme))
    eq(overlap(parts.title.frame, parts.close.frame), false, theme)
    eq(overlap(parts.text.frame, parts.close.frame), false, theme)
    truthy(within(parts.hint.frame, parts.frame))
  end
end)

test("a theme change waits until combat ends to resize the secure card", function()
  local ns = loaded()
  buffedByBob()
  local parts = card(ns)
  local height = parts.frame:GetHeight()
  local roomy = ns.Theme.copy("modern")
  roomy.metrics.pad = 24
  ns.Theme.register("roomy", roomy)
  WORLD.combat = true
  truthy(ns.Theme.use("roomy"))
  eq(parts.frame:GetHeight(), height)
  WORLD.combat = false
  fire("PLAYER_REGEN_ENABLED")
  truthy(parts.frame:GetHeight() > height)
end)

test("a tongue's hidden original does not put a service request on the card", function()
  MOCK.globals = { GetChannelName = function() return 4 end }
  local ns = loaded("MAGE", { [5504] = true })
  WORLD.spells[5504] = { name = "Conjure Water", helpful = true }
  fire("CHAT_MSG_CHANNEL", "MUM1:Old:00000000:water please", "Ann", "", "", "", "", 0, 4)
  eq(#ns.Services.asks(), 0)
  fire("CHAT_MSG_CHANNEL", "water please", "Ann", "", "", "", "", 0, 2)
  eq(#ns.Services.asks(), 1)
end)

test("ask skips mana-only buffs for non-mana classes, services hear instance leader, and FavoursView clears Manners controls", function()
  local ns = loaded("WARRIOR", {})
  WORLD.spells[AI] = { name = "Arcane Intellect", helpful = true }
  UnitPowerType = function() return 1 end   -- rage
  WORLD.target = { name = "Bob", class = "MAGE", classLocal = "Mage", guid = "Player-1-0002" }
  eq(ns.Favours.wanted("target"), nil, "a warrior does not ask a mage for Arcane Intellect")
  UnitPowerType = nil

  local ns2 = loaded("MAGE", { [5504] = true })
  WORLD.spells[5504] = { name = "Conjure Water", helpful = true }
  fire("CHAT_MSG_INSTANCE_CHAT_LEADER", "water please", "Lead-TestRealm")
  eq(#ns2.Services.asks(), 1, "instance leader requests are heard")

  -- FavoursView with Manners present: Manners ledger button does not overlap summary.
  local ns3 = loaded()
  ns3.Manners.present = function() return true end
  ns3.Window.open("favours")
  local V = ns3.FavoursView
  eq(overlap(V.mannersLedger.frame, V.summary.frame), false)
  eq(overlap(V.mannersLedger.frame, V.manners.frame), false)
end)

test("Favours.wears skips a secret aura and still finds later non-secret buffs", function()
  local ns = loaded("MAGE", { [AI] = true })
  WORLD.target = { name = "Bob", class = "PRIEST", classLocal = "Priest", guid = "Player-1-0002" }
  local orig = C_UnitAuras.GetAuraDataByIndex
  C_UnitAuras.GetAuraDataByIndex = function(unit, i, filter)
    if i == 1 then return MOCK.secret() end
    if i == 2 then return { name = "Arcane Intellect" } end
    return nil
  end
  local wears = ns.Favours.wears("target", "Arcane Intellect")
  C_UnitAuras.GetAuraDataByIndex = orig
  eq(wears, true, "secret aura at slot 1 must not abort scan for slot 2")
end)
