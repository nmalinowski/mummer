-- Social and self moments. Each test drives the mocked client events and checks what the
-- detector handed to Moments.fire, and what then came out of the chat.

local function setup(only)
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Aria-TestRealm")
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello there")
  local calls, real = {}, ns.Moments.fire
  -- Calls of the moment asked for, or of every moment but the meetings: an aimed emote or words
  -- naming the player are also meeting signals, and the meeting tests ask for those by name.
  ns.Moments.fire = function(momentType, ctx, match)
    local listed
    if only then listed = only == momentType
    else listed = momentType ~= "social.firstMeet" and momentType ~= "social.meetAgain" end
    if listed then calls[#calls + 1] = { type = momentType, ctx = ctx, match = match } end
    return real(momentType, ctx, match)
  end
  return ns, scene, calls
end

local function add(ns, scene, kind, filters)
  local m = ns.Store.addMoment(kind, scene.id, filters)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  return m
end

local function present(ns, momentType)
  for _, def in ipairs(ns.Moments.types()) do if def.type == momentType then return true end end
  return false
end

-- Enter the world quietly and let the settling window pass.
local function enter(initial, reload)
  fire("PLAYER_ENTERING_WORLD", initial or false, reload or false)
  advance(6)
end

local ALL = { "social.emoteAtMe", "social.nameSpoken", "social.groupJoin", "social.groupLeave", "social.trade",
  "social.duelStart", "social.duelWon", "social.duelLost", "social.gesture", "social.buffed", "social.whisper", "self.login", "self.resurrect", "self.stealth",
  "self.shapeshift", "self.pet", "self.drunk", "self.afkReturn", "self.eat", "self.levelUp", "self.idle" }

test("every def has the pacing family the table gives, a label and a group", function()
  local ns = setup()
  local families = {
    ["social.emoteAtMe"] = "social", ["social.nameSpoken"] = "social", ["social.trade"] = "social",
    ["social.groupJoin"] = "social", ["social.groupLeave"] = "social", ["social.duelStart"] = "social",
    ["social.duelWon"] = "milestone", ["social.duelLost"] = "milestone",
    ["self.login"] = "milestone", ["self.levelUp"] = "milestone", ["self.drunk"] = "milestone",
    ["self.resurrect"] = "alarm", ["self.stealth"] = "routine", ["self.shapeshift"] = "routine",
    ["self.pet"] = "routine", ["self.eat"] = "routine", ["self.afkReturn"] = "routine",
    ["social.gesture"] = "social", ["social.buffed"] = "social", ["social.whisper"] = "social", ["self.idle"] = "routine",
  }
  for momentType, family in pairs(families) do
    local def = ns.Moments.def(momentType)
    truthy(def, momentType .. " is defined")
    eq(def.family, family, momentType)
    truthy(def.group and def.label, momentType .. " group and label")
    truthy(ns.L(def.label) ~= def.label, momentType .. " label is in the locale")
    truthy(ns.L("MOMENT_GROUP_" .. def.group) ~= "MOMENT_GROUP_" .. def.group, momentType .. " group is in the locale")
    for _, f in ipairs(def.filters or {}) do
      truthy(ns.L(f.label) ~= f.label, momentType .. " filter label " .. f.label)
      for _, choice in ipairs(f.choices or {}) do truthy(ns.L("CHOICE_" .. choice) ~= "CHOICE_" .. choice, "choice " .. choice) end
    end
  end
end)

test("every def is available on retail and the five other flavors", function()
  for _, flavor in ipairs({ "retail", "era", "tbc", "wrath", "mop", "forever" }) do
    MOCK.flavor = flavor
    local ns = setup()
    for _, momentType in ipairs(ALL) do eq(present(ns, momentType), true, flavor .. " " .. momentType) end
  end
end)

test("a def whose event the client rejects is unavailable and nothing errors", function()
  MOCK.rejected = { CHAT_MSG_TEXT_EMOTE = true, TRADE_SHOW = true, PLAYER_LEVEL_UP = true, UPDATE_STEALTH = true,
    UNIT_PET = true, GROUP_ROSTER_UPDATE = true, START_TIMER = true }
  local ns = setup()
  for _, momentType in ipairs({ "social.emoteAtMe", "social.trade", "self.levelUp", "self.stealth", "self.pet",
      "social.groupJoin", "social.groupLeave", "social.duelStart" }) do
    eq(present(ns, momentType), false, momentType)
  end
  eq(present(ns, "social.nameSpoken"), true)
  eq(present(ns, "self.login"), true)
  eq(#printed(), 0)
end)

test("a def whose API or client string is missing is unavailable and nothing errors", function()
  MOCK.missingApis = { IsStealthed = true, UnitIsAFK = true, DUEL_WINNER_KNOCKOUT = true, DRUNK_MESSAGE_SELF3 = true,
    GetShapeshiftForm = true, UnitAura = true, C_UnitAuras = true }
  local ns = setup()
  for _, momentType in ipairs({ "self.stealth", "self.afkReturn", "social.duelWon", "social.duelLost", "self.drunk",
      "self.shapeshift", "self.eat" }) do
    eq(present(ns, momentType), false, momentType)
  end
  eq(present(ns, "social.emoteAtMe"), true)
  eq(#printed(), 0)
end)

-- social.emoteAtMe ----------------------------------------------------------------------------------

test("emoteAtMe fires for an emote naming the player, with the sender as the target", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.emoteAtMe")
  enter()
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at Tester.", "Bob")
  eq(#calls, 1); eq(calls[1].type, "social.emoteAtMe"); eq(calls[1].ctx.targetName, "Bob")
  eq(#sent(), 1)
end)

test("emoteAtMe fires for an emote that says you, whole word only", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.emoteAtMe")
  add(ns, scene, "social.gesture")   -- a detector looks only while its moment is switched on
  enter()
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", "Bob")
  eq(#calls, 2, "the emote and the wave gesture both fire")
  eq(calls[1].type, "social.emoteAtMe"); eq(calls[2].type, "social.gesture")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob mourns the youth of the land.", "Bob")
  eq(#calls, 2, "youth is not you: neither fires")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob dances.", "Bob")
  eq(#calls, 2, "an emote at nobody")
end)

test("emoteAtMe ignores emotes the player sent, with or without a realm suffix", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.emoteAtMe")
  enter()
  fire("CHAT_MSG_TEXT_EMOTE", "Tester waves at you.", "Tester")
  fire("CHAT_MSG_TEXT_EMOTE", "Tester waves at Tester.", "Tester-TestRealm")
  eq(#calls, 0)
end)

test("emoteAtMe sets targetUnit when the sender is the target", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.emoteAtMe")
  WORLD.target = { name = "Bob", guid = "Player-1-0002" }
  enter()
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", "Bob-OtherRealm")
  eq(calls[1].ctx.targetUnit, "target")
  eq(calls[1].ctx.targetName, "Bob-OtherRealm")
end)

test("the emote filter is a part match on the emote text", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.emoteAtMe", { emote = "wave" })
  enter()
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", "Bob")
  eq(calls[1].match({ emote = "wave" }), true)
  eq(calls[1].match({ emote = "WAVES" }), true)
  eq(calls[1].match({ emote = "bow" }), false)
  eq(calls[1].match({ emote = "" }), true)
  eq(calls[1].match({}), true)
end)

test("emoteAtMe ignores a message the client hides, and a message that is not text", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.emoteAtMe")
  enter()
  _G.issecretvalue = function(v) return v == "SECRET" end
  fire("CHAT_MSG_TEXT_EMOTE", "SECRET", "Bob")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", "SECRET")
  _G.issecretvalue = nil
  fire("CHAT_MSG_TEXT_EMOTE", nil, "Bob")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", nil)
  eq(#calls, 0)
  eq(#printed(), 0)
end)

-- social.nameSpoken ---------------------------------------------------------------------------------

test("nameSpoken fires on Say, Yell and Emote naming the player, case-insensitively", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.nameSpoken")
  enter()
  fire("CHAT_MSG_SAY", "Hello tester, well met", "Bob")
  fire("CHAT_MSG_YELL", "TESTER!", "Bob")
  fire("CHAT_MSG_EMOTE", "Bob looks for Tester.", "Bob")
  eq(#calls, 3)
  eq(calls[1].type, "social.nameSpoken"); eq(calls[1].ctx.targetName, "Bob")
end)

test("nameSpoken matches whole words only", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.nameSpoken")
  enter()
  fire("CHAT_MSG_SAY", "The testers are here", "Bob")
  fire("CHAT_MSG_SAY", "Contested ground", "Bob")
  eq(#calls, 0)
  fire("CHAT_MSG_SAY", "Hey, Tester. Hi", "Bob")
  eq(#calls, 1)
end)

test("nameSpoken also matches the RP first name from the provider", function()
  local ns, scene, calls = setup()
  ns.Persona.setProvider({ myName = function() return "Aria Windrider" end })
  add(ns, scene, "social.nameSpoken")
  enter()
  fire("CHAT_MSG_SAY", "Good day, Aria!", "Bob")
  eq(#calls, 1)
  fire("CHAT_MSG_SAY", "Good day, Windrider!", "Bob")
  eq(#calls, 1, "the first word only")
end)

test("nameSpoken skips an honorific at the start of the RP name and hears the full name", function()
  local ns, scene, calls = setup()
  ns.Persona.setProvider({ myName = function() return "Sir Aldric Vane" end })
  add(ns, scene, "social.nameSpoken")
  enter()
  fire("CHAT_MSG_SAY", "Yes, sir, right away.", "Bob")
  eq(#calls, 0, "a title alone is not the player's name")
  fire("CHAT_MSG_SAY", "Well met, Aldric.", "Bob")
  eq(#calls, 1, "the first name after the title")
  fire("CHAT_MSG_SAY", "All hail Sir Aldric Vane!", "Bob")
  eq(#calls, 2, "the whole RP name")
end)

test("nameSpoken ignores the player's own messages", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.nameSpoken")
  enter()
  fire("CHAT_MSG_SAY", "I am Tester", "Tester")
  fire("CHAT_MSG_SAY", "I am Tester", "Tester-TestRealm")
  eq(#calls, 0)
end)

test("the words filter adds to the name: either one matches, and a moment without words needs the name", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.nameSpoken", { words = "dragon, wyrm" })
  add(ns, scene, "social.nameSpoken")
  enter()
  fire("CHAT_MSG_SAY", "A Wyrm approaches!", "Bob")
  eq(#calls, 1)
  eq(calls[1].match({ words = "dragon, wyrm" }), true)
  eq(calls[1].match({ words = "elf" }), false)
  eq(calls[1].match({}), false, "no name was spoken")
  fire("CHAT_MSG_SAY", "Tester, look", "Bob")
  eq(#calls, 2)
  eq(calls[2].match({}), true)
  eq(calls[2].match({ words = "dragon" }), true, "the name still counts once words is set")
  eq(calls[2].match({ words = "look" }), true)
  fire("CHAT_MSG_SAY", "Nothing of note", "Bob")
  eq(#calls, 2, "nothing matched at all")
end)

test("the RP first name also counts once words is set", function()
  local ns, scene, calls = setup()
  ns.Persona.setProvider({ myName = function() return "Aria Windrider" end })
  add(ns, scene, "social.nameSpoken", { words = "dragon" })
  enter()
  fire("CHAT_MSG_SAY", "Well met, Aria", "Bob")
  eq(#calls, 1)
  eq(calls[1].match({ words = "dragon" }), true)
  eq(calls[1].match({ words = "" }), true)
end)

test("nameSpoken skips text the client hides and never errors", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.nameSpoken")
  enter()
  _G.issecretvalue = function(v) return v == "SECRET" end
  fire("CHAT_MSG_SAY", "SECRET", "Bob")
  fire("CHAT_MSG_SAY", "Hello Tester", "SECRET")
  _G.issecretvalue = nil
  fire("CHAT_MSG_SAY", nil, nil)
  fire("CHAT_MSG_YELL", 42, {})
  eq(#calls, 0)
  eq(#printed(), 0)
end)

-- groups, trade, duels ------------------------------------------------------------------------------

test("groupJoin and groupLeave fire when IsInGroup changes, once each", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.groupJoin"); add(ns, scene, "social.groupLeave")
  enter()
  fire("GROUP_ROSTER_UPDATE")
  eq(#calls, 0)
  WORLD.group = true
  fire("GROUP_ROSTER_UPDATE"); fire("GROUP_ROSTER_UPDATE")
  eq(#calls, 1); eq(calls[1].type, "social.groupJoin")
  WORLD.group = false
  fire("GROUP_ROSTER_UPDATE"); fire("GROUP_ROSTER_UPDATE")
  eq(#calls, 2); eq(calls[2].type, "social.groupLeave")
end)

test("groups: being in a group when the world is entered does not fire a join", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.groupJoin"); add(ns, scene, "social.groupLeave")
  WORLD.group = true
  enter()
  fire("GROUP_ROSTER_UPDATE")
  eq(#calls, 0)
  WORLD.group = false
  fire("GROUP_ROSTER_UPDATE")
  eq(#calls, 1); eq(calls[1].type, "social.groupLeave")
end)

test("trade fires on TRADE_SHOW with the partner as the target", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.trade")
  WORLD.npc = { name = "Bob", guid = "Player-1-0002" }
  enter()
  fire("TRADE_SHOW")
  eq(#calls, 1); eq(calls[1].type, "social.trade")
  eq(calls[1].ctx.targetName, "Bob"); eq(calls[1].ctx.targetUnit, "npc")
  eq(#sent(), 1)
end)

test("duelStart fires when the countdown starts after a request, once", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelStart")
  enter()
  fire("START_TIMER", 0, 3, 3)
  eq(#calls, 0, "no duel was requested")
  fire("DUEL_REQUESTED", "Bob")
  eq(#calls, 0, "a request alone is not a duel")
  fire("START_TIMER", 0, 3, 3)
  eq(#calls, 1); eq(calls[1].type, "social.duelStart"); eq(calls[1].ctx.targetName, "Bob")
  fire("START_TIMER", 0, 2, 3)
  eq(#calls, 1)
end)

test("duelStart hears only the PvP countdown, not a group countdown or a keystone's", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelStart")
  enter()
  fire("DUEL_REQUESTED", "Bob")
  fire("START_TIMER", 2, 10, 10)   -- PlayerCountdown: /countdown in a group
  fire("START_TIMER", 1, 10, 10)   -- ChallengeModeCountdown
  eq(#calls, 0)
  fire("START_TIMER", MOCK.secret(), 3, 3)
  eq(#calls, 0, "a hidden type is not taken for a duel")
  fire("START_TIMER", 0, 3, 3)
  eq(#calls, 1, "the request still stands for the duel's own countdown")
  eq(#printed(), 0)
end)

test("duelStart also fires for a duel to the death, where the client has one", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelStart")
  enter()
  fire("DUEL_TO_THE_DEATH_REQUESTED", "Bob")
  fire("START_TIMER", 0, 3, 3)
  eq(#calls, 1); eq(calls[1].ctx.targetName, "Bob")
  MOCK.rejected = { DUEL_TO_THE_DEATH_REQUESTED = true }   -- a client without it
  local ns2 = setup()
  eq(present(ns2, "social.duelStart"), true)
  eq(#printed(), 0)
end)

test("duelStart also fires for a duel the player asked for", function()
  StartDuel = function() end
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelStart")
  enter()
  WORLD.target = { name = "Carol", guid = "Player-1-0003" }
  StartDuel("target")
  fire("START_TIMER", 0, 3, 3)
  eq(#calls, 1); eq(calls[1].ctx.targetName, "Carol"); eq(calls[1].ctx.targetUnit, "target")
  StartDuel("Dave-OtherRealm")
  fire("START_TIMER", 0, 3, 3)
  eq(#calls, 2); eq(calls[2].ctx.targetName, "Dave")
  StartDuel = nil
  eq(#printed(), 0)
end)

test("a declined or finished duel request does not start a duel later", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelStart")
  enter()
  fire("DUEL_REQUESTED", "Bob")
  fire("DUEL_FINISHED")
  fire("START_TIMER", 0, 3, 3)
  eq(#calls, 0)
  fire("DUEL_REQUESTED", "Bob")
  advance(120)
  fire("START_TIMER", 0, 3, 3)
  eq(#calls, 0, "a stale request is dropped")
end)

test("duelWon and duelLost read the client's own duel string", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelWon"); add(ns, scene, "social.duelLost")
  enter()
  fire("CHAT_MSG_SYSTEM", "Tester has defeated Bob in a duel.")
  eq(#calls, 1); eq(calls[1].type, "social.duelWon"); eq(calls[1].ctx.targetName, "Bob")
  advance(11)
  fire("CHAT_MSG_SYSTEM", "Bob has defeated Tester in a duel.")
  eq(#calls, 2); eq(calls[2].type, "social.duelLost"); eq(calls[2].ctx.targetName, "Bob")
  fire("CHAT_MSG_SYSTEM", "Bob has defeated Carol in a duel.")
  fire("CHAT_MSG_SYSTEM", "Something else entirely")
  eq(#calls, 2)
end)

test("a duel won or lost by retreat fires too", function()
  MOCK.globals = { DUEL_WINNER_RETREAT = "%2$s has fled from %1$s in a duel." }
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelWon"); add(ns, scene, "social.duelLost")
  enter()
  fire("CHAT_MSG_SYSTEM", "Bob has fled from Tester in a duel.")
  eq(#calls, 1); eq(calls[1].type, "social.duelWon"); eq(calls[1].ctx.targetName, "Bob")
  advance(11)
  fire("CHAT_MSG_SYSTEM", "Tester has fled from Bob in a duel.")
  eq(#calls, 2); eq(calls[2].type, "social.duelLost"); eq(calls[2].ctx.targetName, "Bob")
  fire("CHAT_MSG_SYSTEM", "Bob has fled from Carol in a duel.")
  eq(#calls, 2)
  eq(#printed(), 0)
end)

test("the duel pattern copes with magic characters and a client's own word order", function()
  MOCK.globals = { DUEL_WINNER_KNOCKOUT = "%2$s (loser) lost to %1$s! [duel]" }
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelWon")
  enter()
  fire("CHAT_MSG_SYSTEM", "Bob (loser) lost to Tester! [duel]")
  eq(#calls, 1); eq(calls[1].ctx.targetName, "Bob")
end)

test("duel detection ignores a message the client hides", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelWon")
  enter()
  _G.issecretvalue = function(v) return v == "SECRET" end
  fire("CHAT_MSG_SYSTEM", "SECRET")
  _G.issecretvalue = nil
  fire("CHAT_MSG_SYSTEM", nil)
  eq(#calls, 0); eq(#printed(), 0)
end)

-- self moments --------------------------------------------------------------------------------------

test("login fires 6 seconds after an initial login only", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.login")
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(5)
  eq(#calls, 0)
  advance(1.5)
  eq(#calls, 1); eq(calls[1].type, "self.login")
  eq(#sent(), 1, "login is exempt from the settling window")
  fire("PLAYER_ENTERING_WORLD", false, true)
  advance(10)
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(10)
  eq(#calls, 1)
end)

test("resurrect fires after having been dead, and not for a ghost", function()
  local ns, scene, calls = setup("self.resurrect")
  add(ns, scene, "self.resurrect")
  enter()
  fire("PLAYER_ALIVE")
  fire("PLAYER_UNGHOST")
  eq(#calls, 0, "never dead")
  fire("PLAYER_DEAD")
  WORLD.player.ghost = true
  fire("PLAYER_ALIVE")
  eq(#calls, 0, "released to a ghost")
  WORLD.player.ghost = false
  fire("PLAYER_UNGHOST")
  eq(#calls, 1); eq(calls[1].type, "self.resurrect")
  fire("PLAYER_UNGHOST")
  eq(#calls, 1, "once per death")
  fire("PLAYER_DEAD")
  fire("PLAYER_ALIVE")
  eq(#calls, 2, "resurrected by another player")
end)

test("stealth fires when stealth begins, not while it holds and not at world entry", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.stealth")
  WORLD.stealthed = true
  enter()
  fire("UPDATE_STEALTH")
  eq(#calls, 0, "already stealthed")
  WORLD.stealthed = false
  fire("UPDATE_STEALTH")
  eq(#calls, 0)
  WORLD.stealthed = true
  fire("UPDATE_STEALTH"); fire("UPDATE_STEALTH")
  eq(#calls, 1); eq(calls[1].type, "self.stealth")
end)

test("shapeshift fires on a new non-zero form and the form filter is a part match", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.shapeshift", { form = "bear" })
  WORLD.spells[5487] = { name = "Bear Form" }
  WORLD.spells[768] = { name = "Cat Form" }
  WORLD.forms = { { name = "Bear Form", spell = 5487 }, { name = "Cat Form", spell = 768 } }
  enter()
  fire("UPDATE_SHAPESHIFT_FORM")
  eq(#calls, 0, "no form")
  WORLD.form = 1
  fire("UPDATE_SHAPESHIFT_FORM"); fire("UPDATE_SHAPESHIFT_FORM")
  eq(#calls, 1); eq(calls[1].type, "self.shapeshift"); eq(calls[1].ctx.form, "Bear Form")
  eq(calls[1].match({ form = "bear" }), true)
  eq(calls[1].match({ form = "CAT" }), false)
  eq(calls[1].match({}), true)
  WORLD.form = 0
  fire("UPDATE_SHAPESHIFT_FORM")
  eq(#calls, 1, "leaving a form is not a shapeshift")
  WORLD.form = 2
  fire("UPDATE_SHAPESHIFT_FORM")
  eq(#calls, 2); eq(calls[2].ctx.form, "Cat Form")
end)

test("shapeshift reads the form name on the clients that return it directly", function()
  for _, flavor in ipairs({ "era", "wrath" }) do
    MOCK.flavor = flavor
    local ns, scene, calls = setup()
    add(ns, scene, "self.shapeshift")
    WORLD.forms = { { name = "Dire Bear Form" } }
    enter()
    WORLD.form = 1
    fire("UPDATE_SHAPESHIFT_FORM")
    eq(calls[1].ctx.form, "Dire Bear Form", flavor)
  end
end)

test("shapeshift does not fire for a form held when the world was entered", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.shapeshift")
  WORLD.forms = { { name = "Cat Form", spell = 768 } }
  WORLD.form = 1
  enter()
  fire("UPDATE_SHAPESHIFT_FORM")
  eq(#calls, 0)
end)

test("pet fires when a pet newly appears, and not for one present at world entry", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.pet")
  WORLD.pet = { name = "Rex", guid = "Pet-1-0001" }
  enter()
  fire("UNIT_PET", "player")
  eq(#calls, 0)
  WORLD.pet = nil
  fire("UNIT_PET", "player")
  eq(#calls, 0)
  WORLD.pet = { name = "Rex", guid = "Pet-1-0001" }
  fire("UNIT_PET", "target")
  eq(#calls, 0, "another unit's pet")
  fire("UNIT_PET", "player")
  eq(#calls, 1); eq(calls[1].type, "self.pet")
  fire("UNIT_PET", "player")
  eq(#calls, 1)
end)

test("pet stays quiet for the same pet back after a flight, a vehicle or my death, and speaks for a new one", function()
  local ns, scene, calls = setup("self.pet")
  add(ns, scene, "self.pet")
  WORLD.pet = { name = "Rex", guid = "Pet-1-0001" }
  enter()
  local function away(set, unset)
    set(); WORLD.pet = nil
    fire("UNIT_PET", "player")   -- the game puts the pet away
    advance(90)
    unset(); WORLD.pet = { name = "Rex", guid = "Pet-1-0001" }
    fire("UNIT_PET", "player")   -- and brings it back
  end
  away(function() WORLD.taxi = true end, function() WORLD.taxi = false end)
  eq(#calls, 0, "after a flight path")
  away(function() WORLD.vehicle = true end, function() WORLD.vehicle = false end)
  eq(#calls, 0, "after a vehicle")
  away(function() WORLD.player.dead = true end, function() WORLD.player.dead = false end)
  eq(#calls, 0, "after I died and came back")
  away(function() WORLD.player.ghost = true end, function() WORLD.player.ghost = false end)
  eq(#calls, 0, "after I ran back as a ghost")
  WORLD.taxi = true; WORLD.pet = nil
  fire("UNIT_PET", "player")
  WORLD.taxi = false; WORLD.pet = { name = "Fang", guid = "Pet-1-0002" }
  fire("UNIT_PET", "player")
  eq(#calls, 1, "another pet after the flight")
  WORLD.taxi = true; WORLD.pet = nil
  fire("UNIT_PET", "player")
  advance(301)
  WORLD.taxi = false; WORLD.pet = { name = "Fang", guid = "Pet-1-0002" }
  fire("UNIT_PET", "player")
  eq(#calls, 2, "called again long after")
  WORLD.pet = nil
  fire("UNIT_PET", "player")   -- dismissed
  WORLD.pet = { name = "Fang", guid = "Pet-1-0002" }
  fire("UNIT_PET", "player")
  eq(#calls, 3, "dismissed and called again")
  WORLD.pet = nil
end)

test("drunk fires for each drunk message and the stage filter picks the stage", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.drunk", { stage = "smashed" })
  enter()
  fire("CHAT_MSG_SYSTEM", "You feel tipsy.")
  eq(#calls, 1); eq(calls[1].type, "self.drunk"); eq(calls[1].ctx.stage, "tipsy")
  eq(calls[1].match({ stage = "tipsy" }), true)
  eq(calls[1].match({ stage = "smashed" }), false)
  eq(calls[1].match({ stage = "any" }), true)
  eq(calls[1].match({}), true)
  fire("CHAT_MSG_SYSTEM", "You feel drunk.")
  eq(calls[2].ctx.stage, "drunk")
  fire("CHAT_MSG_SYSTEM", "You feel completely smashed.")
  eq(calls[3].ctx.stage, "smashed")
  eq(calls[3].match({ stage = "smashed" }), true)
  fire("CHAT_MSG_SYSTEM", "You feel sober again.")
  eq(#calls, 3, "sobering up is not a drunk moment")
end)

test("afkReturn fires when AFK goes from true to false", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.afkReturn")
  WORLD.player.afk = true
  enter()
  fire("PLAYER_FLAGS_CHANGED", "player")
  eq(#calls, 0, "still afk")
  WORLD.player.afk = false
  fire("PLAYER_FLAGS_CHANGED", "target")
  eq(#calls, 0, "another unit")
  fire("PLAYER_FLAGS_CHANGED", "player")
  eq(#calls, 1); eq(calls[1].type, "self.afkReturn")
  fire("PLAYER_FLAGS_CHANGED", "player")
  eq(#calls, 1)
  WORLD.player.afk = true
  fire("PLAYER_FLAGS_CHANGED", "player")
  WORLD.player.afk = false
  fire("PLAYER_FLAGS_CHANGED", "player")
  eq(#calls, 2)
end)

local function eatSetup()
  local ns, scene, allCalls = setup()
  local calls, real = {}, ns.Moments.fire
  ns.Moments.fire = function(t, ctx, m)
    if t == "self.eat" then calls[#calls + 1] = { type = t, ctx = ctx, match = m } end
    return real(t, ctx, m)
  end
  WORLD.spells[433] = { name = "Food" }
  WORLD.spells[430] = { name = "Drink" }
  return ns, scene, calls
end

test("eat fires once when a Food aura appears, not on every UNIT_AURA", function()
  local ns, scene, calls = eatSetup()
  add(ns, scene, "self.eat")
  enter()
  WORLD.auras = { { name = "Mark of the Wild", icon = "Interface\\Icons\\Spell_Nature_Regeneration" } }
  fire("UNIT_AURA", "player")
  eq(#calls, 0)
  WORLD.auras[2] = { name = "Food", icon = "Interface\\Icons\\INV_Misc_Fork&Knife" }
  fire("UNIT_AURA", "player"); fire("UNIT_AURA", "player")
  eq(#calls, 1); eq(calls[1].type, "self.eat")
  eq(calls[1].match({ kind = "food" }), true)
  eq(calls[1].match({ kind = "drink" }), false)
  eq(calls[1].match({ kind = "any" }), true)
  WORLD.auras[3] = { name = "Rejuvenation", icon = "x" }
  fire("UNIT_AURA", "player")
  eq(#calls, 1, "an unrelated aura changes nothing")
  WORLD.auras = {}
  fire("UNIT_AURA", "player")
  WORLD.auras = { { name = "Food", icon = "x" } }
  fire("UNIT_AURA", "player")
  eq(#calls, 2, "eating again")
end)

test("eat skips the aura scan in combat and never hears another unit's auras", function()
  local ns, scene, calls = eatSetup()
  add(ns, scene, "self.eat")
  enter()
  local scans, real = 0, C_UnitAuras.GetAuraDataByIndex
  C_UnitAuras.GetAuraDataByIndex = function(...) scans = scans + 1 return real(...) end
  fire("UNIT_AURA", "raid4"); fire("UNIT_AURA", "party1")
  eq(scans, 0, "other units' auras are not scanned")
  WORLD.combat = true
  WORLD.auras = { { name = "Food", icon = "x" } }
  fire("UNIT_AURA", "player")
  eq(scans, 0, "no scan in combat"); eq(#calls, 0)
  WORLD.combat = false
  fire("UNIT_AURA", "player")
  truthy(scans > 0); eq(#calls, 1)
end)

test("an aura update that only refreshes durations or stacks is not scanned", function()
  local ns, scene, calls = setup()
  for _, kind in ipairs({ "social.buffed", "self.eat", "self.auraGained", "self.auraEnded" }) do add(ns, scene, kind) end
  WORLD.auras = { { name = "Mark of the Wild", spellId = 1126, auraInstanceID = 5 } }
  enter()
  fire("UNIT_AURA", "player")   -- every watcher now has its state
  local scans, real = 0, C_UnitAuras.GetAuraDataByIndex
  C_UnitAuras.GetAuraDataByIndex = function(...) scans = scans + 1 return real(...) end
  fire("UNIT_AURA", "player", { isFullUpdate = false, updatedAuraInstanceIDs = { 5 } })
  eq(scans, 0, "a refreshed buff added and removed nothing")
  fire("UNIT_AURA", "player", MOCK.secret())
  truthy(scans > 0, "hidden update info is looked at"); scans = 0
  fire("UNIT_AURA", "player", { isFullUpdate = true })
  truthy(scans > 0, "a full update is looked at"); scans = 0
  fire("UNIT_AURA", "player")
  truthy(scans > 0, "no update info (older clients) is looked at"); scans = 0
  WORLD.auras[2] = { name = "Food", spellId = 433, auraInstanceID = 6 }
  WORLD.auras[3] = { name = "Power Word: Fortitude", spellId = 21562, auraInstanceID = 7, isFromPlayerOrPlayerPet = true }
  fire("UNIT_AURA", "player", { addedAuras = { WORLD.auras[2], WORLD.auras[3] } })
  truthy(scans > 0, "an added aura is looked at")
  eq(#calls, 3, "eat, aura gained and the buff each heard it")
  scans = 0
  WORLD.auras[2], WORLD.auras[3] = nil, nil
  fire("UNIT_AURA", "player", { removedAuraInstanceIDs = { 6, 7 } })
  truthy(scans > 0, "a removed aura is looked at")
  eq(#calls, 4, "the buffs ended")
  C_UnitAuras.GetAuraDataByIndex = real
  WORLD.auras = nil
  eq(#printed(), 0)
end)

test("eating broken off by a fight fires again when the player sits to eat after it", function()
  local ns, scene, calls = eatSetup()
  add(ns, scene, "self.eat")
  enter()
  WORLD.auras = { { name = "Food", icon = "x" } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1)
  WORLD.combat = true
  fire("PLAYER_REGEN_DISABLED")
  WORLD.auras = {}                -- attacked: the player stands up and the Food aura goes, in combat
  fire("UNIT_AURA", "player")
  WORLD.combat = false
  fire("PLAYER_REGEN_ENABLED")
  advance(3)
  WORLD.auras = { { name = "Food", icon = "x" } }
  fire("UNIT_AURA", "player")
  eq(#calls, 2, "sitting down to eat after the fight")
end)

test("eat seeds silently from the first readable look when the entry look was unreadable", function()
  local ns, scene, calls = eatSetup()
  add(ns, scene, "self.eat")
  WORLD.auras = { { name = "SECRET", icon = "x" } }
  _G.issecretvalue = function(v) return v == "SECRET" end
  enter()
  fire("UNIT_AURA", "player")
  eq(#calls, 0, "still unreadable")
  _G.issecretvalue = nil
  WORLD.auras = { { name = "Food", icon = "x" } }
  fire("UNIT_AURA", "player")
  eq(#calls, 0, "the first readable look only seeds the state")
  WORLD.auras = {}
  fire("UNIT_AURA", "player")
  WORLD.auras = { { name = "Drink", icon = "x" } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1)
  eq(calls[1].match({ kind = "drink" }), true)
end)

test("eat tells Drink from Food and ignores other units", function()
  local ns, scene, calls = eatSetup()
  add(ns, scene, "self.eat")
  enter()
  WORLD.auras = { { name = "Drink", icon = "x" } }
  fire("UNIT_AURA", "target")
  eq(#calls, 0)
  fire("UNIT_AURA", "player")
  eq(#calls, 1)
  eq(calls[1].match({ kind = "drink" }), true)
  eq(calls[1].match({ kind = "food" }), false)
end)

test("eat recognizes a Food & Drink aura as both, by its name in the client's language", function()
  local ns, scene, calls = eatSetup()
  WORLD.spells[192002] = { name = "Speis & Trank" }
  add(ns, scene, "self.eat")
  enter()
  WORLD.auras = { { name = "Speis & Trank", icon = 134062 } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1)
  eq(calls[1].match({ kind = "food" }), true)
  eq(calls[1].match({ kind = "drink" }), true)
end)

test("eat recognizes a known Food or Drink spell by its id whatever the aura is called", function()
  local ns, scene, calls = eatSetup()
  add(ns, scene, "self.eat")
  enter()
  WORLD.auras = { { name = "Gourmet Feast", spellId = 435, icon = 134062 } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1)
  eq(calls[1].match({ kind = "food" }), true)
  eq(calls[1].match({ kind = "drink" }), false)
end)

test("eat ignores an aura it cannot name as Food or Drink, whatever its icon", function()
  local ns, scene, calls = eatSetup()
  add(ns, scene, "self.eat")
  enter()
  WORLD.auras = { { name = "Well Fed", icon = 136000 }, { name = "Gourmet Feast", icon = "Interface\\Icons\\INV_Misc_Fork&Knife" } }
  fire("UNIT_AURA", "player")
  eq(#calls, 0)
  eq(#printed(), 0)
end)

test("eat does not fire for food already being eaten at world entry", function()
  local ns, scene, calls = eatSetup()
  add(ns, scene, "self.eat")
  WORLD.auras = { { name = "Food", icon = "x" } }
  enter()
  fire("UNIT_AURA", "player")
  eq(#calls, 0)
end)

test("eat skips silently where aura data is restricted", function()
  local ns, scene, calls = eatSetup()
  add(ns, scene, "self.eat")
  enter()
  WORLD.auras = { { name = "SECRET", icon = "x" } }
  _G.issecretvalue = function(v) return v == "SECRET" end
  fire("UNIT_AURA", "player")
  _G.issecretvalue = nil
  eq(#calls, 0); eq(#printed(), 0)
end)

test("eat works on every flavor's aura API", function()
  for _, flavor in ipairs({ "retail", "era", "mop", "forever" }) do
    MOCK.flavor = flavor
    local ns, scene, calls = eatSetup()
    add(ns, scene, "self.eat")
    enter()
    WORLD.auras = { { name = "Food", icon = "x" } }
    fire("UNIT_AURA", "player")
    eq(#calls, 1, flavor)
  end
end)

test("levelUp fires with the new level in ctx, and {player.level} reads it", function()
  local ns, scene, calls = setup()
  ns.Store.addLine(scene.id, "Level {player.level}!")
  add(ns, scene, "self.levelUp")
  enter()
  fire("PLAYER_LEVEL_UP", 61)
  eq(#calls, 1); eq(calls[1].type, "self.levelUp"); eq(calls[1].ctx.level, 61)
  eq(ns.Variables.resolve("{player.level}", calls[1].ctx), "61", "UnitLevel still says 60")
end)

test("a moment fires from a type and says its line end to end", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.pet")
  enter()
  WORLD.pet = { name = "Rex", guid = "Pet-1-0001" }
  fire("UNIT_PET", "player")
  local out = sent()
  eq(#out, 1); eq(out[1].text, "Hello there")
end)

test("hidden names and forms read as unknown and raise no error", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.emoteAtMe"); add(ns, scene, "social.trade"); add(ns, scene, "self.shapeshift")
  add(ns, scene, "social.gesture")
  WORLD.forms = { { name = "Cat Form", spell = 768 } }
  WORLD.spells[768] = { name = "Cat Form" }
  WORLD.target = { name = MOCK.secret(), guid = "Player-1-0002" }
  enter()
  WORLD.player.name = MOCK.secret()   -- the client hides your own name
  MOCK.secretChecks = 0
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", "Bob")
  truthy(MOCK.secretChecks >= 2, "the hidden names were checked")
  eq(#calls, 2, "the emote and the wave gesture both fire")
  eq(calls[1].ctx.targetName, "Bob")
  eq(calls[1].ctx.targetUnit, nil, "a hidden target name matches no one")
  WORLD.npc = { name = MOCK.secret(), guid = "Player-1-0003" }
  fire("TRADE_SHOW")
  eq(#calls, 3); eq(calls[3].type, "social.trade"); eq(calls[3].ctx.targetName, nil)
  WORLD.form = MOCK.secret()
  fire("UPDATE_SHAPESHIFT_FORM")
  eq(#calls, 3, "a hidden form is not a shapeshift")
  WORLD.form = 1
  fire("UPDATE_SHAPESHIFT_FORM")
  eq(#calls, 4); eq(calls[4].ctx.form, "Cat Form")
  eq(#printed(), 0, "no error from a hidden value")
end)

-- social.gesture and self.idle ------------------------------------------------------------------------

test("a gesture at the player fires with its kind, and the filter picks the gesture", function()
  local ns, scene, calls = setup("social.gesture")
  -- Echo disabled: this test checks gesture detection and filtering, not the echo emote.
  ns.Store.updateScene(scene.id, { echoGesture = false })
  add(ns, scene, "social.gesture", { kind = "wave" })
  enter()
  fire("CHAT_MSG_TEXT_EMOTE", "Bob bows to you.", "Bob")
  eq(#calls, 1); eq(calls[1].ctx.gesture, "bow"); eq(calls[1].ctx.targetName, "Bob")
  eq(calls[1].match({ kind = "bow" }), true)
  eq(calls[1].match({ kind = "wave" }), false)
  eq(calls[1].match({ kind = "any" }), true)
  eq(#sent(), 0, "the wave moment did not say for a bow")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", "Bob")
  eq(#calls, 2); eq(calls[2].ctx.gesture, "wave")
  eq(#sent(), 1)
  fire("CHAT_MSG_TEXT_EMOTE", "Bob dances.", "Bob")
  eq(#calls, 2, "a gesture at nobody does not fire")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", "Tester")
  eq(#calls, 2, "own gestures do not fire")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob salutes you.", "Bob")
  eq(#calls, 3); eq(calls[3].ctx.gesture, "salute")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob laughs at you.", "Bob")
  eq(#calls, 4); eq(calls[4].ctx.gesture, "laugh")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob sticks his tongue out at you.", "Bob")
  eq(#calls, 5); eq(calls[5].ctx.gesture, "rude")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob nods at you.", "Bob")
  eq(#calls, 6); eq(calls[6].ctx.gesture, "nod")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob points at you.", "Bob")
  eq(#calls, 7); eq(calls[7].ctx.gesture, "point")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob claps for you.", "Bob")
  eq(#calls, 8); eq(calls[8].ctx.gesture, "clap")
end)

test("standing idle fires after the minutes, moving resets the count", function()
  local ns, scene, calls = setup("self.idle")
  add(ns, scene, "self.idle", { minutes = 1 })
  WORLD.speed = 0
  enter()
  advance(30)
  eq(#calls, 0, "not idle long enough yet")
  advance(45)
  eq(#calls, 1)
  WORLD.speed = 7
  advance(10)
  WORLD.speed = 0
  advance(30)
  eq(#calls, 1, "moving reset the idle count")
  advance(45)
  eq(#calls, 2, "idle again fires again")
  eq(#printed(), 0)
end)

test("standing idle: a minutes filter of 0 from a pack is held to one minute", function()
  local ns, scene, calls = setup("self.idle")
  local m = add(ns, scene, "self.idle", { minutes = 1 })
  m.filters.minutes = 0   -- as an imported pack can carry it: only the editor holds it to 1 to 30
  WORLD.speed = 0
  enter()
  advance(30)
  eq(#calls, 0, "not on every look")
  advance(45)
  eq(#calls, 1)
  advance(30)
  eq(#calls, 1, "and not again on the next look")
end)

test("a cast the client hides still counts as doing something, and raises no error", function()
  local ns, scene, calls = setup("self.idle")
  add(ns, scene, "self.idle", { minutes = 1 })
  WORLD.speed = 0
  UnitCastingInfo = function() return MOCK.secret() end
  enter()
  advance(90)
  eq(#calls, 0, "casting, though the spell is hidden")
  UnitCastingInfo = function() return nil end
  advance(30); advance(65)
  eq(#calls, 1)
  UnitCastingInfo = nil
  eq(#printed(), 0)
end)

-- social.buffed: whose aura it is --------------------------------------------------------------------

test("buffed on modern clients needs a player other than you as the caster", function()
  local ns, scene, calls = setup("social.buffed")
  add(ns, scene, "social.buffed")
  WORLD.party1 = { name = "Bob", guid = "Player-1-0002" }
  WORLD.auras = {}
  enter()
  WORLD.auras = { { name = "Zone Blessing", spellId = 1001 } }
  fire("UNIT_AURA", "player")
  eq(#calls, 0, "an aura with no caster comes from the zone, a quest or an item")
  WORLD.auras = { { name = "Zone Blessing", spellId = 1001 }, { name = "Totem Aura", spellId = 1002, sourceUnit = "party1", isFromPlayerOrPlayerPet = false } }
  fire("UNIT_AURA", "player")
  eq(#calls, 0, "a creature's aura is not someone's gift")
  WORLD.auras = { { name = "Zone Blessing", spellId = 1001 }, { name = "Totem Aura", spellId = 1002 }, { name = "Mine", spellId = 1003, sourceUnit = "player", isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(#calls, 0, "my own")
  WORLD.auras = { { name = "Zone Blessing", spellId = 1001 }, { name = "Totem Aura", spellId = 1002 }, { name = "Mine", spellId = 1003 },
    { name = "Blessing of Wisdom", spellId = 19740, sourceUnit = "party1", isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1); eq(calls[1].ctx.buffName, "Blessing of Wisdom"); eq(calls[1].ctx.targetName, "Bob"); eq(calls[1].ctx.targetUnit, "party1")
  WORLD.auras = { { name = "Hidden", spellId = 1004, sourceUnit = MOCK.secret(), isFromPlayerOrPlayerPet = MOCK.secret() } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1, "a caster the client hides is skipped")
  WORLD.party1 = nil
  eq(#printed(), 0)
end)

test("buffed on a client with only UnitAura still fires, as it cannot name the caster", function()
  MOCK.flavor = "era"
  local ns, scene, calls = setup("social.buffed")
  add(ns, scene, "social.buffed")
  WORLD.auras = {}
  enter()
  WORLD.auras = { { name = "Power Word: Fortitude", icon = 135987 } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1); eq(calls[1].ctx.buffName, "Power Word: Fortitude")
  eq(#printed(), 0)
end)

test("buffed fires for a passing player's buff though the client gives no unit for the caster", function()
  local ns, scene, calls = setup("social.buffed")
  add(ns, scene, "social.buffed")
  WORLD.auras = {}
  enter()
  -- A stranger out of your group, not targeted, no nameplate: no sourceUnit, but a player's aura.
  WORLD.auras = { { name = "Power Word: Fortitude", spellId = 21562, isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1, "someone cast it on you")
  eq(calls[1].ctx.buffName, "Power Word: Fortitude"); eq(calls[1].ctx.targetName, nil); eq(calls[1].ctx.targetUnit, nil)
  WORLD.auras = { { name = "Power Word: Fortitude", spellId = 21562, isFromPlayerOrPlayerPet = true }, { name = "Zone Blessing", spellId = 1001, isFromPlayerOrPlayerPet = false } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1, "an aura no player cast is still not a gift")
  eq(#printed(), 0)
end)

test("a buff cast on me after a fight fires, while one picked up in the fight stays silent", function()
  local ns, scene, calls = setup("social.buffed")
  add(ns, scene, "social.buffed")
  WORLD.auras = {}
  enter()
  WORLD.combat = true
  fire("PLAYER_REGEN_DISABLED")
  WORLD.auras = { { name = "Battle Shout", spellId = 6673, isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  WORLD.combat = false
  fire("PLAYER_REGEN_ENABLED")
  advance(3)
  eq(#calls, 0, "a buff from the fight is part of the baseline")
  WORLD.auras = { { name = "Battle Shout", spellId = 6673, isFromPlayerOrPlayerPet = true },
    { name = "Power Word: Fortitude", spellId = 21562, isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1, "the first buff after the fight is someone's gift")
  eq(calls[1].ctx.buffName, "Power Word: Fortitude")
end)

test("buffed on a client with only UnitAura skips an aura no player cast", function()
  MOCK.flavor = "era"
  local ns, scene, calls = setup("social.buffed")
  add(ns, scene, "social.buffed")
  WORLD.auras = {}
  enter()
  local real = UnitAura
  UnitAura = function(u, i)
    local a = u == "player" and WORLD.auras and WORLD.auras[i]
    if a then return a.name, a.icon, 0, nil, 0, 0, a.sourceUnit, false, false, a.spellId, false, false, a.castByPlayer end
  end
  WORLD.auras = { { name = "Zone Blessing", spellId = 1001, castByPlayer = false } }
  fire("UNIT_AURA", "player")
  eq(#calls, 0, "a zone's aura")
  WORLD.auras = { { name = "Zone Blessing", spellId = 1001, castByPlayer = false }, { name = "Mark of the Wild", spellId = 1126, castByPlayer = true } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1); eq(calls[1].ctx.buffName, "Mark of the Wild")
  UnitAura = real
  eq(#printed(), 0)
end)

test("duelStart arms for /duel typed with no name, which challenges the target", function()
  StartDuel = function() end
  local ns, scene, calls = setup()
  add(ns, scene, "social.duelStart")
  enter()
  WORLD.target = { name = "Carol", guid = "Player-1-0003" }
  StartDuel("")   -- the /duel slash command passes its (empty) text
  fire("START_TIMER", 0, 3, 3)
  eq(#calls, 1); eq(calls[1].ctx.targetName, "Carol"); eq(calls[1].ctx.targetUnit, "target")
  StartDuel = nil
  eq(#printed(), 0)
end)

-- Meetings: a roleplay signal, never a click; never in an instance or with my group --------------------

local function vexTarget(extra)
  local vex = { name = "Vex", sex = 3, class = "WARRIOR", classLocal = "Warrior",
    race = "Orc", raceLocal = "Orc", level = 60, guid = "Player-1-0009" }
  for k, v in pairs(extra or {}) do vex[k] = v end
  WORLD.target = vex
  fire("PLAYER_TARGET_CHANGED")
  return vex
end

local function meetings(ns)
  add(ns, ns.Store.addScene("Meeting"), "social.firstMeet")
  local again = ns.Store.addScene("Again")
  ns.Store.addLine(again.id, "Again")
  add(ns, again, "social.meetAgain")
end

test("a first meeting picks a line for people not met before, though the meeting is counted before the line is chosen", function()
  local ns = setup()
  local scene = ns.Store.addScene("Meeting")
  ns.Store.addLine(scene.id, "We have not met.", nil, { metBefore = false })
  ns.Store.addLine(scene.id, "Good to see you again.", nil, { metBefore = true })
  add(ns, scene, "social.firstMeet")
  add(ns, scene, "social.meetAgain")
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(10)
  vexTarget()
  fire("CHAT_MSG_TEXT_EMOTE", "Vex bows before you.", "Vex")
  local list = sent()
  eq(#list, 1, "firstMeet spoke")
  eq(list[1].text, "We have not met.")
  advance(400)
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex")
  list = sent()
  eq(#list, 1, "meetAgain spoke")
  eq(list[1].text, "Good to see you again.")
end)

test("clicking on a player is no meeting, however often the target changes", function()
  local ns, _, calls = setup("social.firstMeet")
  meetings(ns)
  enter()
  for _ = 1, 5 do
    vexTarget()
    WORLD.target = { name = "Kobold", guid = "Creature-0-1" }
    fire("PLAYER_TARGET_CHANGED")
    advance(400)
  end
  vexTarget()
  eq(#calls, 0)
  eq(ns.Memory.countForName("Vex"), 0, "nobody remembered")
  eq(#sent(), 0)
end)

test("someone aiming an emote at me, or saying my name, is a meeting", function()
  local ns, _, calls = setup("social.firstMeet")
  meetings(ns)
  enter()
  vexTarget()
  fire("CHAT_MSG_TEXT_EMOTE", "Vex dances.", "Vex")
  eq(#calls, 0, "an emote at nobody")
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex-TestRealm")
  eq(#calls, 1)
  eq(calls[1].ctx.targetName, "Vex"); eq(calls[1].ctx.targetUnit, "target"); eq(calls[1].ctx.metBefore, false)
  -- Someone not targeted who says my name in /say: a meeting, with no unit for them.
  fire("CHAT_MSG_SAY", "Good evening.", "Bob")
  eq(#calls, 1, "words without my name")
  fire("CHAT_MSG_SAY", "Good evening, Tester.", "Bob")
  eq(#calls, 2); eq(calls[2].ctx.targetName, "Bob"); eq(calls[2].ctx.targetUnit, nil)
  -- My RP first name in an /e counts too.
  ns.Persona.setProvider({ myName = function() return "Sir Aldric Vane" end })
  advance(6)   -- my names are asked for again every few seconds
  fire("CHAT_MSG_EMOTE", "nods to Aldric.", "Carol")
  eq(#calls, 3); eq(calls[3].ctx.targetName, "Carol")
end)

test("my own emote aimed at a player, or my words with a player near me targeted, is a meeting", function()
  local ns, _, calls = setup("social.firstMeet")
  meetings(ns)
  enter()
  fire("CHAT_MSG_SAY", "Hello there.", "Tester")
  eq(#calls, 0, "words with nobody targeted")
  vexTarget({ interactYards = 40 })
  fire("CHAT_MSG_TEXT_EMOTE", "You dance.", "Tester")
  eq(#calls, 0, "an emote not aimed at them")
  fire("CHAT_MSG_SAY", "Hello there.", "Tester")
  eq(#calls, 0, "too far away to hear /say")
  fire("CHAT_MSG_TEXT_EMOTE", "You wave at Vex.", "Tester")
  eq(#calls, 1, "a game emote reaches them at any distance it names them")
  eq(calls[1].ctx.targetName, "Vex"); eq(calls[1].ctx.targetUnit, "target")
  WORLD.target = { name = "Bob", guid = "Player-1-0002", interactYards = 5 }
  fire("PLAYER_TARGET_CHANGED")
  fire("CHAT_MSG_EMOTE", "tips her hat.", "Tester-TestRealm")
  eq(#calls, 2); eq(calls[2].ctx.targetName, "Bob")
  -- An NPC targeted is nobody met.
  WORLD.target = { name = "Guard", guid = "Creature-0-2", interactYards = 5 }
  fire("PLAYER_TARGET_CHANGED")
  fire("CHAT_MSG_SAY", "Evening.", "Tester")
  eq(#calls, 2)
end)

test("nobody is met inside an instance, and nothing is remembered there", function()
  local ns, _, calls = setup("social.firstMeet")
  meetings(ns)
  enter()
  for _, kind in ipairs({ "party", "raid", "pvp", "arena", "scenario" }) do
    WORLD.instance, WORLD.instanceType = true, kind
    vexTarget({ interactYards = 5 })
    fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex")
    fire("CHAT_MSG_TEXT_EMOTE", "You wave at Vex.", "Tester")
    fire("CHAT_MSG_SAY", "Ready?", "Tester")
    fire("CHAT_MSG_SAY", "Heal me, Tester!", "Bob")
  end
  eq(#calls, 0)
  eq(ns.Memory.countForName("Vex"), 0); eq(ns.Memory.countForName("Bob"), 0)
  WORLD.instance, WORLD.instanceType = false, nil
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex")
  eq(#calls, 1, "back in the world, a wave is a meeting")
end)

test("people in my party or raid are never met, strangers still are", function()
  local ns, _, calls = setup("social.firstMeet")
  meetings(ns)
  enter()
  WORLD.group = true
  WORLD.party1 = { name = "Vex", guid = "Player-1-0009" }
  vexTarget({ interactYards = 5 })
  fire("CHAT_MSG_TEXT_EMOTE", "Vex thanks you.", "Vex-TestRealm")
  fire("CHAT_MSG_TEXT_EMOTE", "You cheer at Vex.", "Tester")
  fire("CHAT_MSG_SAY", "Over here.", "Tester")
  eq(#calls, 0, "a party member")
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", "Bob")
  eq(#calls, 1, "a passer-by outside the group"); eq(calls[1].ctx.targetName, "Bob")
  WORLD.party1 = nil
  WORLD.raid = true
  WORLD.raid17 = { name = "Carol", guid = "Player-1-0003" }
  fire("CHAT_MSG_TEXT_EMOTE", "Carol salutes you.", "Carol")
  eq(#calls, 1, "a raid member")
  WORLD.group, WORLD.raid, WORLD.raid17 = false, false, nil
  fire("CHAT_MSG_TEXT_EMOTE", "Carol salutes you.", "Carol")
  eq(#calls, 2, "once the group is gone")
end)

test("signals from one person a few minutes apart are one encounter", function()
  local ns = setup()
  meetings(ns)
  enter()
  local calls, real = {}, ns.Moments.fire
  ns.Moments.fire = function(t, ctx, m)
    if t == "social.firstMeet" or t == "social.meetAgain" then calls[#calls + 1] = { type = t, ctx = ctx } end
    return real(t, ctx, m)
  end
  vexTarget()
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex")
  for _ = 1, 4 do
    advance(240)   -- the conversation goes on, a signal every four minutes
    fire("CHAT_MSG_TEXT_EMOTE", "Vex nods at you.", "Vex")
  end
  eq(#calls, 1); eq(calls[1].type, "social.firstMeet"); eq(ns.Memory.countForName("Vex"), 1)
  advance(301)
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex")
  eq(#calls, 2); eq(calls[2].type, "social.meetAgain"); eq(calls[2].ctx.memoryCount, 2)
  eq(ns.Memory.countForName("Vex"), 2)
end)

test("an aimed /wave that is a meeting speaks once: the meeting line, not the wave back", function()
  local ns, scene = setup()
  -- Echo disabled: this test checks rival moment suppression, not the echo emote.
  ns.Store.updateScene(scene.id, { echoGesture = false })
  local meet = ns.Store.addScene("Meeting")
  ns.Store.addLine(meet.id, "Well met, stranger.")
  ns.Store.updateScene(meet.id, { echoGesture = false })
  add(ns, meet, "social.firstMeet")
  local wave = ns.Store.addScene("Wave back")
  ns.Store.addLine(wave.id, "Waving back")
  ns.Store.updateScene(wave.id, { echoGesture = false })
  add(ns, wave, "social.gesture")
  add(ns, scene, "social.emoteAtMe")
  enter()
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex")
  advance(0)
  local out = sent()
  eq(#out, 1); eq(out[1].text, "Well met, stranger.")
  -- The same person waving again in this encounter is no meeting: the wave back speaks.
  advance(10)
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex")
  advance(0)
  out = sent()
  eq(#out, 1); eq(out[1].text, "Waving back")
end)

test("hidden senders and names make no meeting and raise no error", function()
  local ns, _, calls = setup("social.firstMeet")
  meetings(ns)
  enter()
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", MOCK.secret())
  fire("CHAT_MSG_TEXT_EMOTE", MOCK.secret(), "Vex")
  WORLD.target = { name = MOCK.secret(), guid = "Player-1-0009", interactYards = 5 }
  fire("CHAT_MSG_SAY", "Hello.", "Tester")
  eq(#calls, 0)
  eq(#printed(), 0)
end)

-- Idle detectors: no aura scan for a moment nobody has switched on ----------------------------------

test("no aura is scanned while no eat moment is switched on, and one switched on later seeds first", function()
  local ns, scene, calls = eatSetup()
  ns.Store.setSetting("buffBack", false)   -- the buff back card hears every buff too
  WORLD.auras = {}
  enter()
  local scans, real = 0, C_UnitAuras.GetAuraDataByIndex
  C_UnitAuras.GetAuraDataByIndex = function(...) scans = scans + 1 return real(...) end
  WORLD.auras = { { name = "Food", icon = "x" } }
  fire("UNIT_AURA", "player"); fire("PLAYER_REGEN_ENABLED")
  advance(3)
  eq(scans, 0, "nothing switched on: no scan")
  add(ns, scene, "self.eat")
  fire("UNIT_AURA", "player")
  truthy(scans > 0, "scanned once the moment is on")
  eq(#calls, 0, "food being eaten before it was switched on does not fire")
  WORLD.auras = {}
  fire("UNIT_AURA", "player")
  WORLD.auras = { { name = "Food", icon = "x" } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1, "the next meal does")
  C_UnitAuras.GetAuraDataByIndex = real
end)

test("no aura is scanned while no buffed moment is switched on, and one switched on later seeds first", function()
  local ns, scene, calls = setup("social.buffed")
  ns.Store.setSetting("buffBack", false)   -- the buff back card hears every buff too
  WORLD.auras = {}
  enter()
  local scans, real = 0, C_UnitAuras.GetAuraDataByIndex
  C_UnitAuras.GetAuraDataByIndex = function(...) scans = scans + 1 return real(...) end
  WORLD.auras = { { name = "Power Word: Fortitude", spellId = 21562, isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player"); fire("PLAYER_REGEN_ENABLED")
  advance(3)
  eq(scans, 0, "nothing switched on: no scan")
  add(ns, scene, "social.buffed")
  fire("UNIT_AURA", "player")
  truthy(scans > 0, "scanned once the moment is on")
  eq(#calls, 0, "a buff held before it was switched on is not news")
  WORLD.auras = { { name = "Power Word: Fortitude", spellId = 21562, isFromPlayerOrPlayerPet = true },
    { name = "Mark of the Wild", spellId = 1126, isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1); eq(calls[1].ctx.buffName, "Mark of the Wild")
  C_UnitAuras.GetAuraDataByIndex = real
end)

-- Replies name the player who emoted or buffed, never the player using Mummer --------------------------

-- A two-step reply: the first step waits for a key press or click outdoors, and the second is read
-- after it, by which time the mouse or the target may be on the player's own character.
local function heldReply(ns, momentType)
  outdoors(ns)
  local scene = ns.Store.addScene("Reply")
  ns.Store.updateScene(scene.id, { script = ns.Speaker.parseScript("chuckles low.\nHa. Well played, {target.name}.") })
  add(ns, scene, momentType)
  return scene
end

local function pressTwice()
  Mummer_Speak(); advance(0.1)
  Mummer_Speak(); advance(0.1)
end

test("an emote reply read after a click on my own character still names who emoted", function()
  local ns = setup()
  heldReply(ns, "social.emoteAtMe")
  ns.Persona.setProvider({ about = function(unit)
    if UnitIsUnit(unit, "player") then return { name = "Vuzaji Soulowed" } end
  end })
  enter()
  sent()
  WORLD.mouseover = { name = "Bob", guid = "Player-1-0002" }
  fire("CHAT_MSG_TEXT_EMOTE", "Bob chuckles at you.", "Bob")
  WORLD.mouseover = WORLD.player
  pressTwice()
  local list = sent()
  eq(#list, 2)
  eq(list[2].text, "Ha. Well played, Bob.")
  WORLD.mouseover = nil
end)

test("a gesture reply read after I target myself still names who gestured", function()
  local ns = setup()
  heldReply(ns, "social.gesture")
  ns.Persona.setProvider({ about = function(unit)
    if UnitIsUnit(unit, "player") then return { name = "Vuzaji Soulowed" } end
  end })
  enter()
  sent()
  WORLD.target = { name = "Bob", guid = "Player-1-0002" }
  fire("CHAT_MSG_TEXT_EMOTE", "Bob waves at you.", "Bob")
  WORLD.target = WORLD.player
  pressTwice()
  local list = sent()
  eq(#list, 2)
  eq(list[2].text, "Ha. Well played, Bob.")
end)

test("a buff reply names its caster, even once the target moves to me", function()
  local ns, _, calls = setup("social.buffed")
  heldReply(ns, "social.buffed")
  WORLD.target = { name = "Bob", guid = "Player-1-0002" }
  WORLD.auras = {}
  enter()
  sent()
  WORLD.auras = { { name = "Power Word: Fortitude", spellId = 21562, sourceUnit = "target", isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(calls[1].ctx.targetName, "Bob"); eq(calls[1].ctx.targetUnknown, nil)
  WORLD.target = WORLD.player
  pressTwice()
  local list = sent()
  eq(#list, 2)
  eq(list[2].text, "Ha. Well played, Bob.")
end)

test("a buff from a passer-by the client cannot name says the fallback word, not my own name", function()
  local ns, _, calls = setup("social.buffed")
  local scene = ns.Store.addScene("Thanks")
  ns.Store.addLine(scene.id, "My thanks, {target.name}.")
  add(ns, scene, "social.buffed")
  ns.Persona.setProvider({ about = function(unit)
    if UnitIsUnit(unit, "player") then return { name = "Vuzaji Soulowed" } end
  end })
  WORLD.target = WORLD.player   -- I have myself targeted
  WORLD.auras = {}
  enter()
  sent()
  WORLD.auras = { { name = "Power Word: Fortitude", spellId = 21562, isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(#calls, 1)
  eq(calls[1].ctx.targetUnknown, true)
  local list = sent()
  eq(#list, 1)
  eq(list[1].text, "My thanks, friend.")
end)

test("a buff whose caster token is me under another name is my own cast", function()
  local ns, scene, calls = setup("social.buffed")
  add(ns, scene, "social.buffed")
  WORLD.raid3 = WORLD.player
  WORLD.auras = {}
  enter()
  WORLD.auras = { { name = "Arcane Intellect", spellId = 1459, sourceUnit = "raid3", isFromPlayerOrPlayerPet = true } }
  fire("UNIT_AURA", "player")
  eq(#calls, 0, "raid3 is me")
  WORLD.raid3 = nil
end)

test("a busy town's /say asks the roleplay addon for my name at most every few seconds", function()
  local ns = setup()
  local asked = 0
  ns.Persona.setProvider({ myName = function() asked = asked + 1 return "Lady Tess" end })
  enter()
  asked = 0
  for _ = 1, 10 do fire("CHAT_MSG_SAY", "Busy market today", "Bob"); advance(0.2) end
  truthy(asked <= 1, "ten lines in two seconds, one look: " .. asked)
  advance(6)
  fire("CHAT_MSG_SAY", "Well met, Tess", "Bob")
  eq(asked, 2, "looked up again after a while")
  ns.Bus.emit("persona.profileChanged", "Other")
  fire("CHAT_MSG_SAY", "Hello", "Bob")
  eq(asked, 3, "and at once when the profile changes")
  WORLD.instance, WORLD.instanceType = true, "party"
  for _ = 1, 5 do fire("CHAT_MSG_SAY", "Pull the boss", "Bob"); advance(6) end
  eq(asked, 3, "inside a dungeon no meeting is looked for")
  WORLD.instance, WORLD.instanceType = false, nil
end)
-- Joining a party or raid is a meeting with each member ------------------------------------------

local function party(...)
  local names = { ... }
  for i = 1, 4 do
    WORLD["party" .. i] = names[i] and { name = names[i], guid = "Player-1-01" .. i } or nil
  end
  WORLD.group = #names > 0
  fire("GROUP_ROSTER_UPDATE")
end

test("joining a party counts each member once and says one line for the join", function()
  local ns, _, calls = setup("social.firstMeet")
  meetings(ns)
  ns.Store.addLine(ns.Store.scene("Meeting").id, "Well met.")
  enter()
  party("Vex", "Bob")
  eq(ns.Memory.countForName("Vex"), 1); eq(ns.Memory.countForName("Bob"), 1)
  eq(#calls, 1, "one line for the whole join"); eq(calls[1].ctx.targetName, "Vex"); eq(calls[1].ctx.group, true)
  eq(#sent(), 1)
  for _ = 1, 3 do fire("GROUP_ROSTER_UPDATE"); advance(400) end
  eq(ns.Memory.countForName("Vex"), 1, "staying in the group counts once")
  eq(#calls, 1)
  party("Vex", "Bob", "Kira")
  eq(ns.Memory.countForName("Kira"), 1, "a newcomer is counted")
  eq(ns.Memory.countForName("Vex"), 1)
  for i = 1, 4 do WORLD["party" .. i] = nil end
  WORLD.group = false
end)

test("a member who leaves and rejoins, or a new group with old friends, counts again", function()
  local ns, _, calls = setup("social.meetAgain")
  meetings(ns)
  enter()
  party("Vex", "Bob")
  advance(400)
  party("Bob")             -- Vex leaves
  advance(400)
  party("Bob", "Vex")      -- and comes back
  eq(ns.Memory.countForName("Vex"), 2)
  eq(ns.Memory.countForName("Bob"), 1, "Bob never left")
  eq(#calls, 1); eq(calls[1].ctx.targetName, "Vex"); eq(calls[1].ctx.metBefore, true)
  advance(400)
  party()                  -- I leave the group
  advance(400)
  party("Bob")
  eq(ns.Memory.countForName("Bob"), 2, "a new group counts again")
  for i = 1, 4 do WORLD["party" .. i] = nil end
  WORLD.group = false
end)

test("a reload in a group counts nobody again, and a battleground team is no meeting", function()
  local ns, _, calls = setup("social.firstMeet")
  meetings(ns)
  enter()
  party("Vex")
  eq(ns.Memory.countForName("Vex"), 1)
  advance(400)
  fire("PLAYER_ENTERING_WORLD", false, true)   -- a reload, still grouped
  advance(6)
  eq(ns.Memory.countForName("Vex"), 1)
  party()
  WORLD.instance, WORLD.instanceType = true, "pvp"
  WORLD.raid = true
  for i = 1, 10 do WORLD["raid" .. i] = { name = "Pvp" .. i, guid = "Player-2-00" .. i } end
  WORLD.group = true
  fire("GROUP_ROSTER_UPDATE")
  eq(ns.Memory.countForName("Pvp3"), 0, "a battleground team is not counted")
  for i = 1, 10 do WORLD["raid" .. i] = nil end
  WORLD.instance, WORLD.instanceType, WORLD.raid, WORLD.group = false, nil, false, false
  eq(#calls, 1)
end)

test("a dungeon group formed inside is counted, but no line is said in there", function()
  local ns, _, calls = setup("social.firstMeet")
  meetings(ns)
  enter()
  WORLD.instance, WORLD.instanceType = true, "party"
  party("Vex", "Bob")
  eq(ns.Memory.countForName("Vex"), 1)
  eq(#calls, 0, "nothing said in a dungeon")
  party()
  WORLD.instance, WORLD.instanceType = false, nil
end)

test("waving at a roleplayer met for the first time says one line, the roleplayer one", function()
  local ns, _, calls = setup()
  meetings(ns)
  ns.Store.addLine(ns.Store.scene("Meeting").id, "Well met.")
  local rp = ns.Store.addScene("Roleplayer")
  ns.Store.addLine(rp.id, "A fellow storyteller!")
  add(ns, rp, "target.rpFirst")
  ns.Persona.setProvider({ about = function(unit) if UnitName(unit) == "Vex" then return { name = "Vex" } end end })
  enter()
  vexTarget()
  advance(1)
  eq(#sent(), 0, "targeting a roleplayer says nothing")
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex")
  advance(0)
  local list = sent()
  eq(#list, 1, "one line for one wave")
  eq(list[1].text, "A fellow storyteller!")
  eq(ns.Memory.countForName("Vex"), 1, "the meeting is still counted")
end)

test("memory keeps 1,000 people, forgetting the ones seen longest ago, in one pass", function()
  local ns = setup()
  meetings(ns)
  enter()
  local memory = ns.Store.char().memory
  local now = time()
  for i = 1, 1000 do memory["Old" .. i .. "-TestRealm"] = { name = "Old" .. i, count = 1, last = now - 100000 + i } end
  party("Vex", "Bob", "Kira")
  local count = 0
  for _ in pairs(memory) do count = count + 1 end
  eq(count, 1000, "still 1,000")
  eq(memory["Old1-TestRealm"], nil); eq(memory["Old2-TestRealm"], nil); eq(memory["Old3-TestRealm"], nil)
  truthy(memory["Old4-TestRealm"], "only as many as joined are forgotten")
  eq(ns.Memory.countForName("Kira"), 1, "the newcomers are kept")
  for i = 1, 4 do WORLD["party" .. i] = nil end
  WORLD.group = false
end)

test("joining a raid of 39 strangers at the memory limit sorts the memory once, not once a member", function()
  local ns = setup()
  meetings(ns)
  enter()
  local memory = ns.Store.char().memory
  local now = time()
  for i = 1, 1000 do memory["Old" .. i .. "-TestRealm"] = { name = "Old" .. i, count = 1, last = now - 100000 + i } end
  local sorts, realSort = 0, table.sort
  table.sort = function(list, by) sorts = sorts + 1; return realSort(list, by) end
  WORLD.group, WORLD.raid = true, true
  for i = 1, 39 do WORLD["raid" .. i] = { name = "Stranger" .. i, guid = "Player-1-02" .. i } end
  fire("GROUP_ROSTER_UPDATE")
  table.sort = realSort
  local count = 0
  for _ in pairs(memory) do count = count + 1 end
  eq(sorts, 1)
  eq(count, 1000)
  eq(memory["Old39-TestRealm"], nil); truthy(memory["Old40-TestRealm"])
  eq(ns.Memory.countForName("Stranger39"), 1, "every newcomer is kept")
  for i = 1, 39 do WORLD["raid" .. i] = nil end
  WORLD.group, WORLD.raid = false, false
end)

test("a group join's meeting line says when we last met, not today", function()
  local ns, _, calls = setup("social.meetAgain")
  meetings(ns)
  enter()
  ns.Store.char().memory["Vex-TestRealm"] = { name = "Vex", count = 1, last = time() - 2 * 86400 }
  party("Vex")
  eq(#calls, 1); eq(calls[1].ctx.metBefore, true)
  eq(ns.Variables.resolve("{memory.ago}", calls[1].ctx), "2 days ago")
  for i = 1, 4 do WORLD["party" .. i] = nil end
  WORLD.group = false
end)

test("social.buffed skips a look with a fully hidden aura without truncating baseline and matches a later filtered buff", function()
  local ns, scene, calls = setup()
  add(ns, scene, "social.buffed", { name = "Fortitude" })
  WORLD.auras = {
    { name = "Existing Buff", spellId = 100, sourceUnit = "party1", isFromPlayerOrPlayerPet = true },
    { name = "Second Existing", spellId = 200, sourceUnit = "party1", isFromPlayerOrPlayerPet = true },
  }
  enter()
  -- A fully hidden aura at index 1 must skip the look rather than truncate the baseline.
  WORLD.auras = {
    { name = MOCK.secret(), spellId = MOCK.secret(), sourceUnit = MOCK.secret(), isFromPlayerOrPlayerPet = MOCK.secret() },
    { name = "Second Existing", spellId = 200, sourceUnit = "party1", isFromPlayerOrPlayerPet = true },
  }
  fire("UNIT_AURA", "player")
  -- Restoring the original auras must not fire spurious gains (first readable look re-seeds).
  WORLD.auras = {
    { name = "Existing Buff", spellId = 100, sourceUnit = "party1", isFromPlayerOrPlayerPet = true },
    { name = "Second Existing", spellId = 200, sourceUnit = "party1", isFromPlayerOrPlayerPet = true },
  }
  fire("UNIT_AURA", "player")
  eq(#calls, 0, "hidden aura did not poison baseline")
  -- Two new buffs arrive together: the first misses the name filter, the second matches.
  WORLD.auras[3] = { name = "Mark of the Wild", spellId = 300, isFromPlayerOrPlayerPet = true }
  WORLD.auras[4] = { name = "Power Word: Fortitude", spellId = 400, isFromPlayerOrPlayerPet = true }
  fire("UNIT_AURA", "player")
  eq(#calls, 2)
  eq(calls[1].match({ name = "Fortitude" }), false)
  eq(calls[2].match({ name = "Fortitude" }), true)
end)
