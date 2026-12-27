-- World and progress moments, and the checks that cover every moment file. Each test drives the
-- mocked client events and checks what the detector handed to Moments.fire.

local FLAVORS = { "retail", "era", "tbc", "wrath", "mop", "forever" }

local function setup(only)
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Aria-TestRealm")
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello there")
  local calls, real = {}, ns.Moments.fire
  ns.Moments.fire = function(momentType, ctx, match)
    if not only or only == momentType then calls[#calls + 1] = { type = momentType, ctx = ctx, match = match } end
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

-- The pacing table in the shared context: every moment type and its family.
local FAMILY = {
  ["spell.cast"] = "spell", ["combat.enter"] = "combat", ["gather"] = "gather",
  ["travel.zone"] = "place", ["travel.rest"] = "place",
  ["target.npc"] = "target", ["target.rpFirst"] = "target", ["world.vendor"] = "target",
  ["social.emoteAtMe"] = "social", ["social.nameSpoken"] = "social", ["social.trade"] = "social",
  ["social.groupJoin"] = "social", ["social.groupLeave"] = "social", ["social.duelStart"] = "social",
  ["combat.lowHealth"] = "alarm", ["combat.death"] = "alarm", ["self.resurrect"] = "alarm",
  ["combat.leave"] = "routine", ["combat.kill"] = "routine", ["travel.mount"] = "routine",
  ["travel.dismount"] = "routine", ["travel.flight"] = "routine", ["travel.swim"] = "routine",
  ["self.stealth"] = "routine", ["self.shapeshift"] = "routine", ["self.pet"] = "routine",
  ["self.eat"] = "routine", ["self.afkReturn"] = "routine", ["world.mailbox"] = "routine",
  ["progress.questAccept"] = "routine", ["progress.questDone"] = "routine", ["progress.loot"] = "routine",
  ["self.login"] = "milestone", ["self.levelUp"] = "milestone", ["self.drunk"] = "milestone",
  ["travel.hearth"] = "milestone", ["travel.steps"] = "milestone", ["travel.instance"] = "milestone",
  ["world.timeOfDay"] = "milestone", ["world.holiday"] = "milestone", ["progress.achievement"] = "milestone",
  ["social.duelWon"] = "milestone", ["social.duelLost"] = "milestone",
  ["world.weather"] = "routine", ["travel.campfire"] = "routine",
  ["self.idle"] = "routine", ["social.gesture"] = "social",
  ["social.firstMeet"] = "social", ["social.meetAgain"] = "social", ["social.buffed"] = "social",
  ["social.whisper"] = "social",
  ["progress.skill"] = "gather", ["world.bank"] = "routine", ["world.auction"] = "routine",
  ["combat.killCount"] = "milestone",
  ["self.petDies"] = "alarm", ["self.petLowHealth"] = "alarm", ["self.petLevelUp"] = "milestone",
  ["combat.crit"] = "combat", ["combat.interrupt"] = "combat", ["combat.lowMana"] = "alarm", ["social.friendOnline"] = "social",
  ["progress.newSpell"] = "milestone", ["progress.reputation"] = "milestone", ["world.bagsFull"] = "alarm",
  ["combat.bossKill"] = "milestone",
  ["self.goldReached"] = "milestone", ["self.powerFull"] = "combat", ["self.auraGained"] = "routine",
  ["self.auraEnded"] = "routine",
  ["social.resurrected"] = "social", ["social.cured"] = "social", ["social.buffedBack"] = "social",
  ["self.petHungry"] = "alarm", ["self.companionOut"] = "routine",
  ["travel.subzone"] = "place",
  ["self.itemReceived"] = "routine", ["self.itemEquipped"] = "routine", ["self.itemUsed"] = "routine",
  ["social.alone"] = "routine", ["social.company"] = "social", ["social.crowd"] = "social",
  ["social.aloneAgain"] = "routine",
}

local MINE = { "world.timeOfDay", "world.mailbox", "world.vendor", "world.holiday", "progress.questAccept",
  "progress.questDone", "progress.achievement", "progress.loot" }

-- Every moment file ---------------------------------------------------------------------------------

test("every def on every flavor has a real label, group, sentence and the family the table gives", function()
  local seen = {}
  for _, flavor in ipairs(FLAVORS) do
    MOCK.flavor = flavor
    local ns = setup()
    for _, def in ipairs(ns.Moments.types()) do
      seen[def.type] = true
      local where = flavor .. " " .. def.type
      truthy(FAMILY[def.type], where .. " has a row in the pacing table")
      eq(def.family, FAMILY[def.type], where)
      truthy(def.label and ns.L(def.label) ~= def.label, where .. " label is in the locale")
      truthy(def.group and ns.L("MOMENT_GROUP_" .. def.group) ~= "MOMENT_GROUP_" .. def.group, where .. " group is in the locale")
      local defaults = {}
      for _, f in ipairs(def.filters or {}) do
        truthy(ns.L(f.label) ~= f.label, where .. " filter label " .. tostring(f.label))
        defaults[f.key] = f.default
        for _, choice in ipairs(f.choices or {}) do
          truthy(ns.L("CHOICE_" .. choice) ~= "CHOICE_" .. choice, where .. " choice " .. choice)
        end
      end
      local sentence = def.sentence(defaults)
      truthy(type(sentence) == "string" and sentence ~= "", where .. " has a sentence")
      truthy(not sentence:find("MOMENT_SENTENCE_", 1, true), where .. " sentence is a locale key: " .. sentence)
      eq(def.sentence(nil), def.sentence({}), where .. " reads the same with no filters")
      -- A text, number or spell filter set to a marker shows up in the sentence.
      for _, f in ipairs(def.filters or {}) do
        if f.kind == "text" or f.kind == "number" or f.kind == "spell" then
          local marker = f.kind == "number" and ((f.min or 0) + 7) or "Zq9x"
          local said = def.sentence({ [f.key] = marker })
          truthy(said:find(tostring(marker), 1, true), where .. " sentence shows " .. f.key .. ": " .. said)
        end
      end
    end
  end
  for momentType in pairs(FAMILY) do truthy(seen[momentType], momentType .. " is defined on at least one flavor") end
end)

-- Sentences -------------------------------------------------------------------------------------------

local function sentenceOf(ns, momentType, filters) return ns.Moments.def(momentType).sentence(filters or {}) end

test("sentences are in the player's words and reflect the filters that are set", function()
  local ns = setup()
  local function has(text, ...)
    for _, part in ipairs({ ... }) do truthy(text:find(part, 1, true), "'" .. text .. "' should contain " .. part) end
  end
  has(sentenceOf(ns, "target.npc", { name = "innkeeper" }), "I target", "innkeeper")
  has(sentenceOf(ns, "target.npc", { rank = "elite" }), "elite")
  has(sentenceOf(ns, "travel.zone", { zone = "Stormwind", delay = 5 }), "Stormwind", "5")
  has(sentenceOf(ns, "spell.cast", { spell = "Holy Light", on = "friend" }), "Holy Light", "friend")
  has(sentenceOf(ns, "combat.lowHealth", { threshold = 30 }), "30")
  has(sentenceOf(ns, "combat.enter"), "I enter combat")
  eq(sentenceOf(ns, "social.emoteAtMe"), "Someone emotes at me")
  eq(sentenceOf(ns, "travel.zone", {}), "I enter a place")
  eq(sentenceOf(ns, "travel.zone", { zone = "Stormwind", delay = 5 }), "I enter Stormwind, after 5s")
  has(sentenceOf(ns, "gather", { skill = "mining" }), "mine")
  has(sentenceOf(ns, "progress.loot", { quality = "epic" }), "epic")
  has(sentenceOf(ns, "travel.steps", { count = 500, ["repeat"] = false }), "500", "Once")
  eq(ns.L("MOMENT_world.timeOfDay"), "I notice the time of day change")
  eq(ns.L("MOMENT_world.holiday"), "I find a holiday is on")
end)

test("every def without filters has its own sentence string", function()
  local ns = setup()
  for _, def in ipairs(ns.Moments.types()) do
    if not def.filters or #def.filters == 0 then
      local key = "MOMENT_SENTENCE_" .. def.type
      truthy(ns.L(key) ~= key, def.type .. " has " .. key)
    end
  end
end)

-- Which clients have the world and progress moments ---------------------------------------------------

test("every world and progress def is available on every flavor but achievements on era and tbc", function()
  for _, flavor in ipairs(FLAVORS) do
    MOCK.flavor = flavor
    local ns = setup()
    for _, momentType in ipairs(MINE) do
      local expected = not (momentType == "progress.achievement" and (flavor == "era" or flavor == "tbc"))
      eq(present(ns, momentType), expected, flavor .. " " .. momentType)
    end
  end
end)

test("a def whose event the client rejects is unavailable and nothing errors", function()
  MOCK.rejected = { MAIL_SHOW = true, MERCHANT_SHOW = true, QUEST_ACCEPTED = true, QUEST_TURNED_IN = true, CHAT_MSG_LOOT = true }
  local ns = setup()
  for _, momentType in ipairs({ "world.mailbox", "world.vendor", "progress.questAccept", "progress.questDone", "progress.loot" }) do
    eq(present(ns, momentType), false, momentType)
  end
  eq(present(ns, "world.timeOfDay"), true)
  eq(present(ns, "progress.achievement"), true)
  eq(#printed(), 0)
end)

test("a def whose API or client string is missing is unavailable and nothing errors", function()
  MOCK.missingApis = { GetGameTime = true, C_Calendar = true, LOOT_ITEM_PUSHED_SELF = true }
  local ns = setup()
  for _, momentType in ipairs({ "world.timeOfDay", "world.holiday", "progress.loot" }) do
    eq(present(ns, momentType), false, momentType)
  end
  eq(present(ns, "world.mailbox"), true)
  eq(#printed(), 0)
  enter(true)
  advance(60)
  eq(#printed(), 0)
end)

-- world.timeOfDay -------------------------------------------------------------------------------------

test("timeOfDay fires when the hour first reaches 6, 12, 18 and 0 while playing", function()
  local ns, scene, calls = setup("world.timeOfDay")
  add(ns, scene, "world.timeOfDay")
  WORLD.hour = 5
  enter()
  advance(30)
  eq(#calls, 0)
  for _, step in ipairs({ { 6, "dawn" }, { 7, nil }, { 12, "midday" }, { 18, "dusk" }, { 0, "midnight" } }) do
    WORLD.hour = step[1]
    advance(30)
    if step[2] then eq(calls[#calls].ctx.timeOfDay, step[2]) end
  end
  eq(#calls, 4)
  advance(60)
  eq(#calls, 4, "the same hour does not fire again")
end)

test("timeOfDay does not fire on login for an hour that is already past or current", function()
  local ns, scene, calls = setup("world.timeOfDay")
  add(ns, scene, "world.timeOfDay")
  WORLD.hour = 18
  enter(true)
  advance(120)
  eq(#calls, 0)
  WORLD.hour = 19
  advance(30)
  WORLD.hour = 12
  advance(30)
  eq(#calls, 1, "a later crossing still fires")
end)

test("timeOfDay baselines silently again when the world is entered", function()
  local ns, scene, calls = setup("world.timeOfDay")
  add(ns, scene, "world.timeOfDay")
  WORLD.hour = 5
  enter()
  WORLD.hour = 6
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(30)
  eq(#calls, 0)
end)

test("timeOfDay when filter picks the part of the day", function()
  local ns, scene, calls = setup("world.timeOfDay")
  add(ns, scene, "world.timeOfDay", { when = "dusk" })
  WORLD.hour = 17
  enter()
  WORLD.hour = 18
  advance(30)
  eq(#calls, 1)
  eq(calls[1].match({ when = "dusk" }), true)
  eq(calls[1].match({ when = "dawn" }), false)
  eq(calls[1].match({ when = "any" }), true)
  eq(calls[1].match({}), true)
end)

test("timeOfDay says its line", function()
  local ns, scene = setup()
  add(ns, scene, "world.timeOfDay")
  WORLD.hour = 5
  enter()
  WORLD.hour = 6
  advance(30)
  eq(#sent(), 1)
end)

-- world.mailbox, world.vendor -------------------------------------------------------------------------

test("mailbox fires on MAIL_SHOW", function()
  local ns, scene, calls = setup()
  add(ns, scene, "world.mailbox")
  enter()
  fire("MAIL_SHOW")
  eq(#calls, 1); eq(calls[1].type, "world.mailbox")
end)

test("vendor fires with the merchant as the target and filters by name", function()
  local ns, scene, calls = setup()
  add(ns, scene, "world.vendor")
  enter()
  WORLD.npc = { name = "Innkeeper Farley", guid = "Creature-0-1" }
  fire("MERCHANT_SHOW")
  eq(#calls, 1)
  eq(calls[1].ctx.targetName, "Innkeeper Farley")
  eq(calls[1].ctx.targetUnit, "npc")
  eq(calls[1].match({ name = "farley" }), true)
  eq(calls[1].match({ name = "Blacksmith" }), false)
  eq(calls[1].match({}), true)
end)

test("vendor with no readable name only matches an empty name filter and never errors", function()
  local ns, scene, calls = setup()
  add(ns, scene, "world.vendor")
  enter()
  fire("MERCHANT_SHOW")
  eq(#calls, 1)
  eq(calls[1].ctx.targetName, nil)
  eq(calls[1].match({ name = "x" }), false)
  eq(calls[1].match({ name = "" }), true)
  WORLD.npc = { name = "SECRET" }
  _G.issecretvalue = function(v) return v == "SECRET" end
  fire("MERCHANT_SHOW")
  _G.issecretvalue = nil
  eq(#calls, 2); eq(calls[2].ctx.targetName, nil)
  eq(#printed(), 0)
end)

-- world.holiday ---------------------------------------------------------------------------------------

test("holiday fires 6 seconds after login when a holiday is on today, with its title", function()
  local ns, scene, calls = setup("world.holiday")
  add(ns, scene, "world.holiday")
  WORLD.calendar = { { title = "Raid lockout", calendarType = "RAID_LOCKOUT" }, { title = "Winter Veil", calendarType = "HOLIDAY" } }
  fire("PLAYER_ENTERING_WORLD", true, false)
  eq(WORLD.calendarOpened, true, "asked the calendar for its data")
  advance(5)
  eq(#calls, 0)
  advance(1)
  eq(#calls, 1)
  eq(calls[1].ctx.holiday, "Winter Veil")
  eq(calls[1].match({ name = "winter" }), true)
  eq(calls[1].match({ name = "Brewfest" }), false)
  eq(calls[1].match({}), true)
  eq(#sent(), 1)
end)

test("holiday treats no calendar data as no holiday and fires only at login", function()
  local ns, scene, calls = setup("world.holiday")
  add(ns, scene, "world.holiday")
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(10)
  eq(#calls, 0)
  WORLD.calendar = { { title = "Winter Veil", calendarType = "HOLIDAY" } }
  fire("PLAYER_ENTERING_WORLD", false, true)
  advance(10)
  eq(#calls, 0, "a reload or zone change is not a login")
end)

test("holiday guards unreadable and failing calendar data", function()
  local ns, scene, calls = setup("world.holiday")
  add(ns, scene, "world.holiday")
  WORLD.calendar = { { title = "SECRET", calendarType = "HOLIDAY" }, "junk" }
  _G.issecretvalue = function(v) return v == "SECRET" end
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(10)
  eq(#calls, 0)
  _G.issecretvalue = nil
  C_Calendar.GetNumDayEvents = function() error("calendar not ready") end
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(10)
  eq(#calls, 0)
  eq(#printed(), 0)
end)

-- progress.questAccept, progress.questDone --------------------------------------------------------------

test("questAccept fires with the title on retail (id) and the classic clients (log position, id)", function()
  for _, flavor in ipairs({ "retail", "era", "mop" }) do
    MOCK.flavor = flavor
    local ns, scene, calls = setup()
    add(ns, scene, "progress.questAccept")
    enter()
    WORLD.quests = { [77] = "Wolves at the Door" }
    WORLD.questLog = { [3] = "Wolves at the Door" }
    if flavor == "retail" then fire("QUEST_ACCEPTED", 77) else fire("QUEST_ACCEPTED", 3, 77) end
    eq(#calls, 1, flavor)
    eq(calls[1].ctx.questName, "Wolves at the Door", flavor)
    eq(calls[1].match({ name = "wolves" }), true)
    eq(calls[1].match({ name = "bears" }), false)
    eq(calls[1].match({}), true)
  end
end)

test("questDone fires on QUEST_TURNED_IN and remembers the title seen at accept", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.questDone")
  enter()
  fire("QUEST_TURNED_IN", 77, 100, 20)
  eq(#calls, 1); eq(calls[1].type, "progress.questDone")
  eq(calls[1].ctx.questName, nil)
  eq(calls[1].match({ name = "wolves" }), false, "no title to match")
  eq(calls[1].match({}), true)
  WORLD.quests = { [77] = "Wolves at the Door" }
  fire("QUEST_TURNED_IN", 77, 100, 20)
  eq(calls[2].ctx.questName, "Wolves at the Door")
  eq(calls[2].match({ name = "wolves" }), true)
end)

test("a quest accepted and then turned in keeps its title once the log forgets it", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.questAccept")
  add(ns, scene, "progress.questDone")
  enter()
  WORLD.quests = { [5] = "Gold Dust" }
  fire("QUEST_ACCEPTED", 5)
  WORLD.quests = {}
  fire("QUEST_TURNED_IN", 5, 0, 0)
  eq(calls[2].type, "progress.questDone")
  eq(calls[2].ctx.questName, "Gold Dust")
end)

test("Retail world quests and bonus objectives are not quest moments", function()
  MOCK.globals = { C_QuestLog = {
    GetTitleForQuestID = function(id) return WORLD.quests and WORLD.quests[id] end,
    IsWorldQuest = function(id) return id == 50 end,
    IsQuestTask = function(id) return id == 50 or id == 60 end,
  } }
  local ns, scene, calls = setup()
  add(ns, scene, "progress.questAccept")
  add(ns, scene, "progress.questDone")
  enter()
  WORLD.quests = { [50] = "Rare Hunt", [60] = "Bonus Objective", [70] = "A Real Quest" }
  fire("QUEST_ACCEPTED", 50); fire("QUEST_ACCEPTED", 60)
  fire("QUEST_TURNED_IN", 50, 0, 0); fire("QUEST_TURNED_IN", 60, 0, 0)
  eq(#calls, 0, "world quests and task quests are skipped")
  fire("QUEST_ACCEPTED", 70)
  fire("QUEST_TURNED_IN", 70, 0, 0)
  eq(#calls, 2)
  eq(calls[2].ctx.questName, "A Real Quest")
  eq(#printed(), 0)
end)

test("a quest turned in takes its title from the turn-in window when nothing else names it", function()
  for _, flavor in ipairs({ "retail", "era" }) do
    MOCK.flavor = flavor
    local ns, scene, calls = setup()
    add(ns, scene, "progress.questDone")
    enter()
    -- Retail says which quest the window shows; without GetQuestID the title is for the next turn-in.
    local shown = 88
    if flavor == "retail" then GetQuestID = function() return shown end end
    GetTitleText = function() return "Lost in the Woods" end
    fire("QUEST_COMPLETE")
    fire("QUEST_TURNED_IN", 88, 0, 0)
    eq(#calls, 1, flavor)
    eq(calls[1].ctx.questName, "Lost in the Woods", flavor)
    fire("QUEST_TURNED_IN", 90, 0, 0)
    eq(calls[2].ctx.questName, nil, flavor .. ": the title is not reused for another quest")
    shown = 89
    GetTitleText = function() return MOCK.secret() end
    fire("QUEST_COMPLETE")
    fire("QUEST_TURNED_IN", 89, 0, 0)
    eq(calls[3].ctx.questName, nil, flavor .. ": a hidden title reads as none")
    if flavor == "retail" then
      GetTitleText = function() return "Window Quest" end
      shown = 91
      fire("QUEST_COMPLETE")
      fire("QUEST_TURNED_IN", 92, 0, 0)
      eq(calls[4].ctx.questName, nil, "the window showed another quest")
    end
    GetTitleText, GetQuestID = nil, nil
    eq(#printed(), 0)
  end
end)

test("quest events with odd arguments never error", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.questAccept")
  enter()
  fire("QUEST_ACCEPTED")
  fire("QUEST_ACCEPTED", {}, "x")
  WORLD.quests = { [9] = "SECRET" }
  _G.issecretvalue = function(v) return v == "SECRET" end
  fire("QUEST_ACCEPTED", 9)
  _G.issecretvalue = nil
  eq(#printed(), 0)
  eq(calls[#calls].ctx.questName, nil)
end)

-- progress.achievement --------------------------------------------------------------------------------

test("achievement fires on ACHIEVEMENT_EARNED", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.achievement")
  enter()
  fire("ACHIEVEMENT_EARNED", 6)
  eq(#calls, 1); eq(calls[1].type, "progress.achievement")
end)

test("a guild achievement is the guild's, not the player's", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.achievement")
  enter()
  _G.GetAchievementInfo = function(id)
    return id, "Guild Level 25", 10, true, nil, nil, nil, "", 0, "", "", id == 6
  end
  fire("ACHIEVEMENT_EARNED", 6)
  eq(#calls, 0, "a guild achievement says nothing")
  fire("ACHIEVEMENT_EARNED", 7)
  eq(#calls, 1, "the player's own still speaks")
  _G.GetAchievementInfo = nil
  eq(#printed(), 0)
end)

test("several achievements earned together speak once", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.achievement")
  enter()
  fire("ACHIEVEMENT_EARNED", 6)
  advance(1); fire("ACHIEVEMENT_EARNED", 7)
  advance(3); fire("ACHIEVEMENT_EARNED", 8)
  eq(#calls, 1, "a burst of three is one moment")
  advance(30)
  fire("ACHIEVEMENT_EARNED", 9)
  eq(#calls, 2, "a later one speaks again")
end)

test("an achievement the account had already earned does not fire", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.achievement")
  enter()
  fire("ACHIEVEMENT_EARNED", 6, true)
  eq(#calls, 0, "already earned on another character")
  fire("ACHIEVEMENT_EARNED", 7, false)
  eq(#calls, 1)
  advance(30)
  fire("ACHIEVEMENT_EARNED", 8, MOCK.secret())
  eq(#calls, 2, "a hidden flag reads as a new achievement")
  eq(#printed(), 0)
end)

-- progress.loot ---------------------------------------------------------------------------------------

local function link(colour, name) return "|cff" .. colour .. "|Hitem:19019::::::::60:::::|h[" .. (name or "Thunderfury") .. "]|h|r" end

test("loot fires for the player's own loot with the quality from the link color", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.loot")
  enter()
  fire("CHAT_MSG_LOOT", "You receive loot: " .. link("a335ee") .. ".", "Tester")
  fire("CHAT_MSG_LOOT", "You receive item: " .. link("ff8000") .. ".", "Tester")
  fire("CHAT_MSG_LOOT", "You receive loot: " .. link("0070dd") .. "x3.", "Tester")
  eq(#calls, 3)
  eq(calls[1].ctx.quality, 4); eq(calls[2].ctx.quality, 5); eq(calls[3].ctx.quality, 3)
end)

test("loot reads the multiple-item strings first so the link never carries the count", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.loot")
  enter()
  local item = link("a335ee")
  fire("CHAT_MSG_LOOT", "You receive loot: " .. item .. "x3.", "Tester")
  fire("CHAT_MSG_LOOT", "You receive item: " .. item .. "x12.", "Tester")
  fire("CHAT_MSG_LOOT", "You receive loot: " .. item .. ".", "Tester")
  eq(#calls, 3)
  for i = 1, 3 do eq(calls[i].ctx.itemLink, item, "link " .. i) end
end)

test("loot reads the quality from the newer |cnIQ color form", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.loot")
  enter()
  fire("CHAT_MSG_LOOT", "You receive loot: |cnIQ4:|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r.")
  fire("CHAT_MSG_LOOT", "You receive loot: |cnIQ2:|Hitem:19019::::::::60:::::|h[Plain]|h|rx2.")
  eq(#calls, 2)
  eq(calls[1].ctx.quality, 4); eq(calls[2].ctx.quality, 2)
  eq(calls[2].ctx.itemLink, "|cnIQ2:|Hitem:19019::::::::60:::::|h[Plain]|h|r")
end)

test("loot ignores other players' loot and unrelated text", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.loot")
  enter()
  fire("CHAT_MSG_LOOT", "Bob receives loot: " .. link("a335ee") .. ".", "Bob")
  fire("CHAT_MSG_LOOT", "Bob receives item: " .. link("a335ee") .. ".", "Bob")
  fire("CHAT_MSG_LOOT", "Hello there", "Tester")
  eq(#calls, 0)
end)

test("the quality filter means at least that quality and defaults to rare", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.loot")
  enter()
  fire("CHAT_MSG_LOOT", "You receive loot: " .. link("1eff00") .. ".")
  local uncommon = calls[1]
  fire("CHAT_MSG_LOOT", "You receive loot: " .. link("a335ee") .. ".")
  local epic = calls[2]
  eq(uncommon.match({}), false, "default is rare")
  eq(uncommon.match({ quality = "uncommon" }), true)
  eq(uncommon.match({ quality = "rare" }), false)
  eq(epic.match({}), true)
  eq(epic.match({ quality = "rare" }), true)
  eq(epic.match({ quality = "epic" }), true)
  eq(epic.match({ quality = "legendary" }), false)
  eq(ns.Moments.def("progress.loot").filters[1].default, "rare")
end)

test("loot falls back on the client's item data when the link has no known color", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.loot")
  enter()
  local odd = "|cff123456|Hitem:1::::::::60:::::|h[Odd]|h|r"
  WORLD.itemQuality = { [odd] = 4 }
  fire("CHAT_MSG_LOOT", "You receive loot: " .. odd .. ".")
  eq(#calls, 1); eq(calls[1].ctx.quality, 4)
  fire("CHAT_MSG_LOOT", "You receive loot: |cff654321|Hitem:2::::::::60:::::|h[Unknown]|h|r.")
  eq(#calls, 1, "no quality at all: nothing to say")
end)

test("loot skips text the client hides and never errors", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.loot")
  enter()
  _G.issecretvalue = function(v) return v == "SECRET" end
  fire("CHAT_MSG_LOOT", "SECRET")
  _G.issecretvalue = nil
  fire("CHAT_MSG_LOOT", nil)
  fire("CHAT_MSG_LOOT", 42)
  eq(#calls, 0)
  eq(#printed(), 0)
end)

test("a loot moment says its line end to end", function()
  local ns, scene = setup()
  add(ns, scene, "progress.loot", { quality = "epic" })
  enter()
  fire("CHAT_MSG_LOOT", "You receive loot: " .. link("a335ee") .. ".")
  eq(#sent(), 1)
end)

-- world.weather -------------------------------------------------------------------------------------

test("without C_Weather the weather moment is not offered", function()
  local ns = setup()
  eq(present(ns, "world.weather"), false)
end)

test("the weather changing fires with its kind, and the filter picks its kind", function()
  MOCK.flavor = "forever"   -- the only client with C_Weather in the mocks
  local ns, scene, calls = setup("world.weather")
  WORLD.weather = { type = 0, intensity = 0 }
  eq(present(ns, "world.weather"), true)
  add(ns, scene, "world.weather", { kind = "rain" })
  enter(true)
  eq(#calls, 0, "the weather at entry is silent")
  fire("WEATHER_CHANGED")
  eq(#calls, 0, "no change, no fire")
  WORLD.weather.type, WORLD.weather.intensity = 1, 0.5
  fire("WEATHER_CHANGED")
  eq(#calls, 1); eq(calls[1].type, "world.weather")
  eq(calls[1].ctx.weather, "rain"); eq(calls[1].ctx.weatherIntensity, 0.5)
  truthy(calls[1].match({ kind = "rain" })); truthy(calls[1].match({ kind = "any" })); truthy(calls[1].match(nil))
  eq(calls[1].match({ kind = "snow" }), false)
  eq(ns.Variables.resolve("It is {weather}.", calls[1].ctx), "It is rain.")
  WORLD.weather.type = 2
  fire("WEATHER_CHANGED")
  eq(#calls, 2); eq(calls[2].ctx.weather, "snow", "the detector fires; the moment filter turns it away")
  eq(#sent(), 1, "only the rain line was said")
end)

-- world.bank, world.auction and progress.skill -------------------------------------------------------

test("opening the bank fires its moment", function()
  local ns, scene, calls = setup("world.bank")
  add(ns, scene, "world.bank")
  eq(present(ns, "world.bank"), true)
  enter()
  fire("BANKFRAME_OPENED")
  eq(#calls, 1); eq(calls[1].type, "world.bank")
  eq(#printed(), 0)
end)

test("the auction house is offered and fires whether the client calls it SHOW or OPENED", function()
  local ns, scene, calls = setup("world.auction")
  add(ns, scene, "world.auction")
  eq(present(ns, "world.auction"), true)
  enter()
  fire("AUCTION_HOUSE_SHOW")
  eq(#calls, 1); eq(calls[1].type, "world.auction")
  eq(#printed(), 0)
end)

test("a skill-up system message fires with the skill name, rank and a name filter", function()
  local ns, scene, calls = setup("progress.skill")
  eq(present(ns, "progress.skill"), true)
  add(ns, scene, "progress.skill", { name = "herbal" })
  enter()
  fire("CHAT_MSG_SKILL", "Your skill in Herbalism has increased to 125.")
  eq(#calls, 1); eq(calls[1].type, "progress.skill")
  eq(calls[1].ctx.skillName, "Herbalism", "the skill keeps its own case"); eq(calls[1].ctx.skillRank, 125)
  truthy(calls[1].match({ name = "herbal" })); eq(calls[1].match({ name = "mining" }), false)
  eq(ns.Variables.resolve("I trained {skill}.", calls[1].ctx), "I trained Herbalism.")
  fire("CHAT_MSG_SKILL", "Your skill in Mining has increased to 40.")
  eq(#calls, 2, "the detector fires; the moment filter turns it away")
  fire("CHAT_MSG_SKILL", "Nothing interesting happened.")
  eq(#calls, 2, "an unrecognized message does not fire")
  fire("CHAT_MSG_SKILL", MOCK.secret())
  eq(#calls, 2, "a hidden message does not fire")
  eq(#printed(), 0)
end)

test("skill-ups pay like ordinary lines, so a point every few seconds is not a line every few seconds", function()
  local ns, scene, calls = setup("progress.skill")
  ns.Pacing.set("quiet")
  ns.Store.addMoment("progress.skill", scene.id)   -- left to the pacing, as a player adds it
  enter()
  sent()
  local lines = 0
  for i = 1, 60 do
    advance(5)
    fire("CHAT_MSG_SKILL", "Your skill in Swords has increased to " .. i .. ".")
    lines = lines + #sent()
  end
  eq(#calls, 60)
  eq(ns.Pacing.priorityOf({}, ns.Moments.def("progress.skill")), "normal")
  truthy(lines >= 1 and lines <= 3, "five minutes of weapon skill-ups at Quiet say a line or two, got " .. lines)
end)

test("a skill-up is read with the client's own format string, in any language", function()
  MOCK.globals = { ERR_SKILL_UP_SI = "Eure Fertigkeit '%s' hat sich auf %d erhöht." }
  local ns, scene, calls = setup("progress.skill")
  add(ns, scene, "progress.skill")
  enter()
  fire("CHAT_MSG_SKILL", "Eure Fertigkeit 'Kräuterkunde' hat sich auf 75 erhöht.")
  eq(#calls, 1)
  eq(calls[1].ctx.skillName, "Kräuterkunde"); eq(calls[1].ctx.skillRank, 75)
  fire("CHAT_MSG_SKILL", "Your skill in Mining has increased to 40.")
  eq(#calls, 2, "the English wording is the last resort")
  eq(calls[2].ctx.skillName, "Mining")
  eq(#printed(), 0)
end)

test("equipping only matches changed slots and never speaks on removal", function()
  local ns, scene, calls = setup("self.itemEquipped")
  add(ns, scene, "self.itemEquipped", { item = "Hat" })
  enter()
  WORLD.equipped = { [1] = "[Old Hat]", [5] = "[Tunic]", [8] = "[Boots]" }
  fire("PLAYER_EQUIPMENT_CHANGED", 5, true)
  advance(1)
  fire("PLAYER_EQUIPMENT_CHANGED", 8, true)
  advance(1.5)
  eq(#calls, 0)
  advance(1)
  eq(#calls, 1)
  eq(#sent(), 0, "the hat was already on")
  eq(calls[1].ctx.itemName, "Tunic, Boots")
  WORLD.equipped[8] = nil
  fire("PLAYER_EQUIPMENT_CHANGED", 8, false)
  advance(3)
  eq(#calls, 1)
  WORLD.equipped[1] = "[New Hat]"
  fire("PLAYER_EQUIPMENT_CHANGED", 1, true)
  advance(3)
  eq(calls[2].ctx.itemName, "New Hat")
  eq(#sent(), 1)
end)

test("a chat name and a unit name for the same realm spell the same", function()
  local ns = fresh()
  eq(ns.Comm.fullName("Bob-Burning Blade"), "Bob-BurningBlade")
  eq(ns.Comm.fullName("Bob", "Burning Blade"), "Bob-BurningBlade")
  eq(ns.Comm.fullName("Bob-Burning Blade", "Ignored"), "Bob-BurningBlade")
  eq(ns.Comm.fullName("Vex-Burning Blade-Two"), "Vex-BurningBladeTwo")
  eq(ns.Comm.fullName("Bob-Azjol-Nerub"), "Bob-AzjolNerub")
  eq(ns.Comm.fullName("Bob", "Azjol-Nerub"), "Bob-AzjolNerub")
  eq(ns.Comm.fullName("Bob-BurningBlade"), "Bob-BurningBlade")
  eq(ns.Comm.fullName("Bob-Kel'Thuzad"), "Bob-Kel'Thuzad")
  eq(ns.Comm.fullName("Bob"), "Bob-TestRealm")
  eq(ns.Comm.fullName(nil), nil)
end)

test("a grouped speaker whose realm has a space is not counted twice", function()
  local ns, scene, calls = setup("social.crowd")
  add(ns, scene, "social.crowd", { threshold = 2 })
  WORLD.group = true
  WORLD.party1 = { name = "Bob", guid = "Player-1-0002" }
  local real = UnitName
  UnitName = function(u)
    if u == "party1" then return "Bob", "Burning Blade" end
    return real(u)
  end
  enter()
  fire("CHAT_MSG_SAY", "hi", "Bob-Burning Blade")
  advance(1)
  eq(#calls, 0, "Bob is already in the group")
  fire("CHAT_MSG_SAY", "hi", "Ann-OtherRealm")
  advance(1)
  eq(#calls, 1)
  eq(calls[1].ctx.presentCount, 2)
  UnitName = real
end)

test("a crowd counts a group member once and same-named visitors on other realms separately", function()
  local ns, scene, calls = setup("social.crowd")
  add(ns, scene, "social.crowd", { threshold = 2 })
  WORLD.group = true
  WORLD.party1 = { name = "Bob", guid = "Player-1-0002" }
  enter()
  fire("CHAT_MSG_SAY", "hi", "Bob-TestRealm")
  fire("CHAT_MSG_SAY", "hi", "Tester")
  advance(1)
  eq(#calls, 0)
  fire("CHAT_MSG_SAY", "hi", "Bob-OtherRealm")
  advance(1)
  eq(#calls, 1)
  eq(calls[1].ctx.presentCount, 2)
end)

test("item receipt ignores another player's loot and reads modern quality links", function()
  local ns, scene, calls = setup("self.itemReceived")
  add(ns, scene, "self.itemReceived", { quality = "epic" })
  enter()
  fire("CHAT_MSG_LOOT", "Bob receives loot: " .. link("a335ee") .. ".", "Bob")
  eq(#calls, 0)
  fire("CHAT_MSG_LOOT", "You receive item: |cnIQ4:|Hitem:1|h[Fine Hat]|h|rx3.")
  eq(#calls, 1)
  eq(calls[1].ctx.itemName, "Fine Hat")
  eq(calls[1].ctx.itemQuality, "epic")
  eq(#sent(), 1)
end)

test("item receipt filters CHAT_MSG_SYSTEM to item-receipt strings", function()
  local ns, scene, calls = setup("self.itemReceived")
  add(ns, scene, "self.itemReceived")
  enter()
  fire("CHAT_MSG_SYSTEM", "Your auction of " .. link("a335ee") .. " has expired.")
  fire("CHAT_MSG_SYSTEM", "You have destroyed " .. link("a335ee") .. ".")
  eq(#calls, 0)
  fire("CHAT_MSG_SYSTEM", "Received item: " .. link("a335ee") .. ".")
  eq(#calls, 1)
  eq(calls[1].ctx.itemName, "Thunderfury")
  fire("CHAT_MSG_SYSTEM", "Received 3 of item: " .. link("0070dd") .. ".")
  eq(#calls, 2)
  eq(calls[2].ctx.itemQuality, "rare")
end)

test("disabling all presence moments resets stale presence state before re-enabling", function()
  local ns, scene, calls = setup("social.alone")
  local m = add(ns, scene, "social.alone")
  enter()
  advance(20)  -- 25s alone since enter's first tick, not yet 30s
  eq(#calls, 0)
  ns.Store.updateMoment(m.id, { enabled = false })
  advance(10)  -- 35s elapsed total, while disabled
  ns.Store.updateMoment(m.id, { enabled = true })
  advance(1)   -- must re-seed, not fire immediately from stale aloneSince
  eq(#calls, 0)
end)

test("world.holiday binds {holiday} to the matched holiday when multiple are active", function()
  MOCK.globals = {
    C_DateAndTime = { GetCurrentCalendarTime = function() return { monthDay = 15 } end },
    C_Calendar = {
      GetNumDayEvents = function() return 2 end,
      GetDayEvent = function(_, _, i)
        if i == 1 then return { calendarType = "HOLIDAY", title = "Darkmoon Faire" } end
        return { calendarType = "HOLIDAY", title = "Brewfest" }
      end,
    },
  }
  local ns, scene, calls = setup("world.holiday")
  add(ns, scene, "world.holiday", { name = "Brewfest" })
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(7)
  eq(#calls, 1)
  eq(calls[1].match({ name = "Brewfest" }), true)
  eq(calls[1].ctx.holiday, "Brewfest", "{holiday} must name the matched holiday, not titles[1]")
end)
