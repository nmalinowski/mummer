local FLAVORS = { retail = 1, era = 2, tbc = 5, wrath = 11, mop = 19, forever = 18 }

test("flavor follows MOCK.flavor and changes the project id and API presence", function()
  for name, id in pairs(FLAVORS) do
    MOCK.flavor = name
    local ns = fresh()
    eq(WOW_PROJECT_ID, id, name .. " project id")
    eq(ns.Client.flavor, name)
    eq(WOW_PROJECT_CAMELOT, name == "forever" and 18 or nil, name .. " camelot constant")
    eq(ns.Client.has("C_ChatInfo.SendChatMessage"), name == "retail" or name == "forever", name .. " C_ChatInfo")
    eq(ns.Client.has("C_Spell.GetSpellInfo"), name == "retail", name .. " C_Spell")
  end
end)
test("forever is recognized as 18 when the constant is absent", function()
  MOCK.flavor = "forever"
  local ns = fresh()
  WOW_PROJECT_CAMELOT = nil
  local chunk = loadstring(READ_FILE("Core/Client.lua"), "@Core/Client.lua")
  local ns2 = { Guard = ns.Guard }
  chunk("Mummer", ns2)
  eq(ns2.Client.flavor, "forever")
end)
test("has walks globals safely", function()
  local ns = fresh()
  truthy(ns.Client.has("C_Timer.After"))
  eq(ns.Client.has("C_Nope.Thing"), false)
  eq(ns.Client.has("WORLD.zone.deeper"), false)
end)
test("chat uses the namespaced API on retail", function()
  local ns = fresh()
  ns.Client.chat("hello", "SAY")
  local s = sent()
  eq(#s, 1); eq(s[1].via, "C_ChatInfo"); eq(s[1].text, "hello"); eq(s[1].channel, "SAY")
end)
test("chat uses the global on era", function()
  MOCK.flavor = "era"
  local ns = fresh()
  ns.Client.chat("hello", "YELL")
  local s = sent()
  eq(#s, 1); eq(s[1].via, "global"); eq(s[1].channel, "YELL")
end)
test("emote picks the namespaced API when present, else DoEmote", function()
  local ns = fresh()
  ns.Client.emote("WAVE")
  eq(sent()[1].via, "C_ChatInfo")
  MOCK.flavor = "era"
  ns = fresh()
  ns.Client.emote("WAVE")
  local s = sent()
  eq(s[1].via, "global"); eq(s[1].token, "WAVE")
end)
test("chatNeedsHardware is true outdoors, false in an instance, and ignores the addon message restriction", function()
  local ns = fresh()
  eq(ns.Client.chatNeedsHardware(), true)
  MOCK.WORLD.instance = true
  eq(ns.Client.chatNeedsHardware(), false)
  MOCK.WORLD.instance = false
  C_ChatInfo.AreOutgoingAddonChatMessagesRestricted = function() return false end
  eq(ns.Client.chatNeedsHardware(), true, "addon messages being open does not open chat")
end)
test("chatNeedsHardware is true in player housing, which the game counts as an instance", function()
  local ns = fresh()
  for _, kind in ipairs({ "neighborhood", "interior" }) do
    MOCK.WORLD.instance, MOCK.WORLD.instanceType = true, kind
    eq(ns.Client.chatNeedsHardware(), true, kind)
  end
  MOCK.WORLD.instanceType = "party"
  eq(ns.Client.chatNeedsHardware(), false)
  MOCK.WORLD.instance, MOCK.WORLD.instanceType = false, nil
end)
test("chatNeedsHardware is true outdoors on a client without the restriction API", function()
  MOCK.flavor = "era"
  eq(fresh().Client.chatNeedsHardware(), true)
end)
test("listen delivers event arguments and survives a failing handler", function()
  local ns, got = fresh(), nil
  eq(ns.Client.listen("PLAYER_LOGIN", function(a, b) got = a .. b end), true)
  eq(ns.Client.listen("PLAYER_LOGIN", function() error("bad") end), true)
  fire("PLAYER_LOGIN", "x", "y")
  eq(got, "xy"); eq(#printed(), 1)
end)
test("listen rejects an unknown event without erroring", function()
  local ns = fresh()
  local hit = false
  eq(ns.Client.listen("NOT_AN_EVENT", function() hit = true end), false)
  eq(ns.Client.listen("NOT_AN_EVENT", function() hit = true end), false)
  fire("NOT_AN_EVENT")
  eq(hit, false)
end)
test("after and every are guarded timers", function()
  local ns, n = fresh(), 0
  ns.Client.after(5, function() n = n + 1; error("once") end)
  local t = ns.Client.every(2, function() n = n + 10 end)
  advance(5)
  eq(n, 21); eq(#printed(), 1)
  t:Cancel(); advance(10); eq(n, 21)
end)
test("healthHidden is true in combat on retail and forever only", function()
  for name, hidden in pairs({ retail = true, forever = true, era = false, tbc = false, wrath = false, mop = false }) do
    MOCK.flavor = name
    local ns = fresh()
    eq(ns.Client.healthHidden(), false, name .. " out of combat")
    MOCK.WORLD.combat = true
    eq(ns.Client.healthHidden(), hidden, name .. " in combat")
  end
end)
test("supports reports whether the client accepts every named event", function()
  local ns = fresh()
  eq(ns.Client.supports("PLAYER_LOGIN"), true)
  eq(ns.Client.supports("PLAYER_LOGIN", "PLAYER_DEAD"), true)
  eq(ns.Client.supports("PLAYER_LOGIN", "NOT_AN_EVENT"), false)
  eq(ns.Client.supports("NOT_AN_EVENT"), false)
end)
test("lowHealthWarning reads the game's own warning frame and is false without one", function()
  local ns = fresh()
  eq(ns.Client.lowHealthWarning(), false)
  WORLD.lowHealth = true
  eq(ns.Client.lowHealthWarning(), true)
  LowHealthFrame = nil
  eq(ns.Client.lowHealthWarning(), false)
end)
test("spellName reads C_Spell on retail and the global function elsewhere", function()
  for _, flavor in ipairs({ "retail", "era", "mop", "forever" }) do
    MOCK.flavor = flavor
    local ns = fresh()
    WORLD.spells[133] = { name = "Fireball" }
    eq(ns.Client.spellName(133), "Fireball", flavor)
    eq(ns.Client.spellName(999999), nil, flavor)
    eq(ns.Client.spellName(nil), nil, flavor)
  end
end)

test("listenUnit hears only its unit, with and without RegisterUnitEvent", function()
  for _, noUnitEvents in ipairs({ false, true }) do
    MOCK.noUnitEvents = noUnitEvents or nil
    local ns = fresh()
    local heard = {}
    eq(ns.Client.listenUnit("UNIT_HEALTH", "player", function(unit, extra) heard[#heard + 1] = unit .. (extra or "") end), true)
    fire("UNIT_HEALTH", "raid7"); fire("UNIT_HEALTH", "party2")
    fire("UNIT_HEALTH", "player", "!")
    eq(#heard, 1); eq(heard[1], "player!")
    eq(ns.Client.listenUnit("NOT_AN_EVENT", "player", function() end), false, "a rejected event registers nothing")
  end
end)

test("no detector hears another unit's UNIT_HEALTH, UNIT_AURA, casts, pets or flags", function()
  -- The one exception: the pet moments hear their own pet's health and level, and no other unit's.
  fresh().Store.load({}, {}, "Aria-Realm")   -- the detectors start once the saved data is there
  local watched = { UNIT_HEALTH = true, UNIT_AURA = true, UNIT_SPELLCAST_SENT = true, UNIT_SPELLCAST_SUCCEEDED = true,
    UNIT_PET = true, PLAYER_FLAGS_CHANGED = true }
  local seen = {}
  for _, f in ipairs(MOCK.frames) do
    for event in pairs(f.events) do
      if watched[event] then
        seen[event] = true
        local unit = f.units and f.units[event] and f.units[event][1]
        truthy(unit == "player" or ((event == "UNIT_HEALTH" or event == "UNIT_LEVEL") and unit == "pet"), event .. " is registered for the player only")
      end
    end
  end
  for event in pairs(watched) do truthy(seen[event], event .. " is listened to") end
end)

test("readable turns a secret value into nil and leaves others alone", function()
  local ns = fresh()
  eq(ns.Client.readable(MOCK.secret()), nil)
  eq(ns.Client.readString(MOCK.secret()), nil)
  eq(ns.Client.readNumber(MOCK.secret()), nil)
  eq(ns.Client.readable(5), 5); eq(ns.Client.readString("a"), "a"); eq(ns.Client.readNumber(2), 2)
  eq(ns.Client.readString(5), nil); eq(ns.Client.readNumber("5"), nil)
  issecretvalue = nil
  eq(ns.Client.readable(false), false, "a client without secrets reads everything")
  eq(ns.Client.isSecret("x"), false)
  issecretvalue = function() error("restricted") end
  eq(ns.Client.readable("x"), nil, "a failing check reads as secret")
end)

test("the mock secret raises on every use, and the readers never touch it", function()
  local ns = fresh()
  local s = MOCK.secret()
  local uses = {
    function() return s == MOCK.secret() end, function() return s < s end, function() return s <= s end,
    function() return s + 1 end, function() return s .. "x" end, function() return #s end,
    function() return s.x end, function() return s:lower() end, function() s.x = 1 end, function() return s() end,
    function() return tostring(s) end,
  }
  for i, use in ipairs(uses) do eq(pcall(use), false, "use " .. i) end
  MOCK.secretChecks = 0
  eq(ns.Client.readable(s), nil); eq(ns.Client.readString(s), nil); eq(ns.Client.readNumber(s), nil)
  eq(ns.Client.isSecret(s), true)
  eq(MOCK.secretChecks, 4, "each reader asked issecretvalue first")
end)

test("cursorSpellOrItem names the spell or item on the cursor on each client", function()
  -- Retail: the spell id through C_Spell; without one, the spellbook slot through C_SpellBook.
  local ns = fresh()
  WORLD.spells[133] = { name = "Fireball" }
  WORLD.spellBook = { [12] = "Frostbolt" }
  WORLD.items = { [6948] = "Hearthstone" }
  eq(ns.Client.cursorSpellOrItem(), nil, "nothing held")
  WORLD.cursor = { "spell", 12, "spell", 133 }
  eq(ns.Client.cursorSpellOrItem(), "Fireball")
  WORLD.cursor = { "spell", 12, "spell" }
  eq(ns.Client.cursorSpellOrItem(), "Frostbolt")
  WORLD.cursor = { "item", 6948, "|cffffffff|Hitem:6948::::::::60:::::|h[Hearthstone]|h|r" }
  eq(ns.Client.cursorSpellOrItem(), "Hearthstone", "from the link")
  WORLD.cursor = { "item", 6948, "" }
  eq(ns.Client.cursorSpellOrItem(), "Hearthstone", "C_Item.GetItemNameByID")
  WORLD.cursor = { "money", 100 }
  eq(ns.Client.cursorSpellOrItem(), nil)
  -- Classic: GetSpellInfo for the id, GetSpellBookItemName for the slot, GetItemInfo for an item.
  for _, flavor in ipairs({ "era", "tbc", "wrath", "mop" }) do
    MOCK.flavor = flavor
    MOCK.missingApis = { C_Item = true }
    ns = fresh()
    WORLD.spells[133] = { name = "Fireball" }
    WORLD.spellBook = { [12] = "Frostbolt" }
    WORLD.items = { [6948] = "Hearthstone" }
    WORLD.cursor = { "spell", 12, "spell", 133 }
    eq(ns.Client.cursorSpellOrItem(), "Fireball", flavor)
    WORLD.cursor = { "spell", 12, "spell" }
    eq(ns.Client.cursorSpellOrItem(), "Frostbolt", flavor .. " spellbook")
    WORLD.cursor = { "item", 6948, "" }
    eq(ns.Client.cursorSpellOrItem(), "Hearthstone", flavor .. " GetItemInfo")
  end
  MOCK.missingApis = { GetCursorInfo = true }
  ns = fresh()
  eq(ns.Client.cursorSpellOrItem(), nil, "no GetCursorInfo")
end)

test("knowsSpell asks IsPlayerSpell, else C_SpellBook.IsSpellKnown, and is nil where neither can say", function()
  local ns = fresh()
  eq(ns.Client.knowsSpell(26297), nil, "the mocked client has no way to say")
  IsPlayerSpell = function(id) return id == 26297 end
  eq(ns.Client.knowsSpell(26297), true)
  eq(ns.Client.knowsSpell(20554), false)
  eq(ns.Client.knowsSpell("26297"), nil, "not a spell id")
  IsPlayerSpell = nil
  C_SpellBook.IsSpellKnown = function(id) return id == 20554 end
  eq(ns.Client.knowsSpell(20554), true)
  eq(ns.Client.knowsSpell(26297), false)
  C_SpellBook.IsSpellKnown = function() return MOCK.secret() end
  eq(ns.Client.knowsSpell(20554), nil, "a hidden answer says nothing")
  C_SpellBook.IsSpellKnown = function() error("boom") end
  eq(ns.Client.knowsSpell(20554), nil, "a failing API says nothing")
  eq(#printed(), 0)
end)

test("mapName reads the map's own name by the numbering this client uses", function()
  local asked
  local function maps() return { GetMapInfo = function(id) asked = id; return { name = "Map" .. id } end } end
  for flavor, wanted in pairs({ retail = 1, mop = 1, era = 1411, tbc = 1411, wrath = 1411 }) do
    MOCK.flavor = flavor
    MOCK.globals = { C_Map = maps() }
    local ns = fresh()
    eq(ns.Client.mapName({ modern = 1, classic = 1411 }), "Map" .. wanted, flavor)
    eq(asked, wanted, flavor)
  end
  MOCK.flavor = "forever"
  MOCK.globals = { C_Map = maps() }
  asked = nil
  local ns = fresh()
  eq(ns.Client.mapName({ modern = 1, classic = 1411 }), nil, "Forever's own map numbers are not known")
  eq(asked, nil)
  MOCK.flavor = "retail"
  MOCK.globals = { C_Map = { GetMapInfo = function() return nil end } }
  ns = fresh()
  eq(ns.Client.mapName({ modern = 1 }), nil, "no such map")
  eq(ns.Client.mapName({ classic = 1411 }), nil, "no map in this numbering")
  eq(ns.Client.mapName(nil), nil)
  MOCK.globals = { C_Map = { GetMapInfo = function() return { name = MOCK.secret() } end } }
  ns = fresh()
  eq(ns.Client.mapName({ modern = 1 }), nil, "a hidden name reads as none")
  MOCK.globals = nil
  ns = fresh()
  eq(ns.Client.mapName({ modern = 1 }), nil, "no C_Map")
  eq(#printed(), 0)
end)

test("listenUnit makes no new frame for each listener that falls back to a plain registration", function()
  for _, noUnitEvents in ipairs({ true, false }) do
    MOCK.noUnitEvents = noUnitEvents or nil
    local ns = fresh()
    local event = noUnitEvents and "UNIT_HEALTH" or "NOT_AN_EVENT"
    ns.Client.listenUnit(event, "player", function() end)
    local made = #MOCK.frames
    for _ = 1, 5 do ns.Client.listenUnit(event, "player", function() end) end
    eq(#MOCK.frames, made, noUnitEvents and "without RegisterUnitEvent" or "for an event the client rejects")
  end
end)

test("supports, listen and listenUnit refuse newly forbidden events on the first session", function()
  MOCK.forbidden = { QUEST_ACCEPTED = true, UNIT_AURA = true }
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  eq(ns.Client.supports("QUEST_ACCEPTED"), false)
  eq(ns.Client.refusal() and ns.Client.refusal().why, "blocked")
  eq(ns.Client.listen("QUEST_ACCEPTED", function() end), false)
  eq(ns.Client.listenUnit("UNIT_AURA", "player", function() end), false)
end)

test("spellName and lowHealthWarning guard against secret values", function()
  MOCK.globals = {
    C_Spell = { GetSpellInfo = function() return MOCK.secret() end },
    LowHealthFrame = { IsShown = function() return MOCK.secret() end },
  }
  local ns = fresh()
  eq(ns.Client.spellName(12345), nil)
  eq(ns.Client.lowHealthWarning(), false)
end)

test("Cataclysm Classic (project 14) is detected as cata with modern map numbering", function()
  local mapSeen
  MOCK.globals = {
    WOW_PROJECT_ID = 14,
    C_Map = { GetMapInfo = function(id) mapSeen = id; return { name = "Stormwind City" } end },
  }
  local ns = fresh()
  eq(ns.Client.flavor, "cata")
  eq(ns.Client.mapName({ modern = 84, classic = 1453 }), "Stormwind City")
  eq(mapSeen, 84)
end)
