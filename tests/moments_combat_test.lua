-- Combat, spell and gather moments. Each test drives the mocked client events and checks what the
-- detector handed to Moments.fire, and what then came out of the chat.

local function setup(only)
  local ns = fresh()
  speakAtOnce(ns)   -- lines are sent at once unless a test primes them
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

local function cast(target, id, guid)
  guid = guid or ("Cast-" .. id)
  fire("UNIT_SPELLCAST_SENT", "player", target, guid, id)
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", guid, id)
end

local function present(ns, momentType)
  for _, def in ipairs(ns.Moments.types()) do if def.type == momentType then return true end end
  return false
end

test("every def has the pacing family the table gives, a label and a group", function()
  local ns = setup()
  local families = { ["combat.enter"] = "combat", ["combat.leave"] = "routine", ["combat.lowHealth"] = "alarm",
    ["combat.death"] = "alarm", ["combat.kill"] = "routine", ["combat.killCount"] = "milestone",
    ["spell.cast"] = "spell", gather = "gather" }
  for momentType, family in pairs(families) do
    local def = ns.Moments.def(momentType)
    truthy(def, momentType .. " is defined")
    eq(def.family, family, momentType)
    truthy(def.group and def.label, momentType .. " group and label")
    truthy(ns.L(def.label) ~= def.label, momentType .. " label is in the locale")
  end
  eq(ns.Moments.def("combat.enter").tags[1], "combat")
  eq(ns.Moments.def("combat.lowHealth").tags[1], "combat")
end)

test("every def is available on retail and the five other flavors", function()
  for _, flavor in ipairs({ "retail", "era", "tbc", "wrath", "mop", "forever" }) do
    MOCK.flavor = flavor
    local ns = setup()
    for _, momentType in ipairs({ "combat.enter", "combat.leave", "combat.lowHealth", "combat.death", "spell.cast", "gather" }) do
      eq(present(ns, momentType), true, flavor .. " " .. momentType)
    end
    eq(present(ns, "combat.kill"), flavor ~= "forever" and flavor ~= "retail", flavor .. " combat.kill")
    eq(present(ns, "combat.killCount"), flavor ~= "forever" and flavor ~= "retail", flavor .. " combat.killCount")
  end
end)

test("a def whose event the client rejects is unavailable and nothing errors", function()
  MOCK.rejected = { UNIT_SPELLCAST_SENT = true, PLAYER_DEAD = true, PLAYER_REGEN_DISABLED = true }
  local ns = setup()
  eq(present(ns, "spell.cast"), false)
  eq(present(ns, "gather"), false)
  eq(present(ns, "combat.death"), false)
  eq(present(ns, "combat.enter"), false)
  eq(present(ns, "combat.leave"), true)
  eq(#printed(), 0)
end)

test("combat.enter fires once on PLAYER_REGEN_DISABLED and the line is said", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.enter")
  fire("PLAYER_REGEN_DISABLED")
  eq(#calls, 1); eq(calls[1].type, "combat.enter")
  eq(#sent(), 1)
end)

test("combat.leave fires on PLAYER_REGEN_ENABLED but not when dead", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.leave")
  fire("PLAYER_REGEN_ENABLED")
  eq(#calls, 1); eq(calls[1].type, "combat.leave")
  WORLD.player.dead = true
  fire("PLAYER_REGEN_ENABLED")
  eq(#calls, 1)
end)

test("combat.death fires once on PLAYER_DEAD", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.death")
  fire("PLAYER_DEAD")
  eq(#calls, 1); eq(calls[1].type, "combat.death")
  eq(#sent(), 1)
end)

local function health(value)
  WORLD.player.health = value
  fire("UNIT_HEALTH", "player")
end

test("combat.lowHealth fires once when health crosses below 30 and not again while it stays low", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  WORLD.player.health = 80
  fire("PLAYER_ENTERING_WORLD", false, false)
  health(60); health(40)
  eq(#calls, 0)
  health(29)
  eq(#calls, 1); eq(calls[1].type, "combat.lowHealth")
  health(20); health(10)
  eq(#calls, 1)
end)

test("combat.lowHealth re-arms only above the threshold plus 10", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  WORLD.player.health = 80
  fire("PLAYER_ENTERING_WORLD", false, false)
  health(25)
  eq(#calls, 1)
  health(35); health(25)   -- not yet above 40
  eq(#calls, 1)
  health(41); health(25)
  eq(#calls, 2)
end)

test("combat.lowHealth never fires for health that was already low when the world was entered", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  WORLD.player.health = 15
  fire("PLAYER_ENTERING_WORLD", true, false)
  health(10)
  eq(#calls, 0)
  health(50); health(20)
  eq(#calls, 1)
end)

test("the threshold filter picks the moment that fits the crossing and each threshold re-arms on its own", function()
  local ns, scene, calls = setup()
  local m = add(ns, scene, "combat.lowHealth", { threshold = 50 })
  WORLD.player.health = 80
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(6)   -- past the settling window
  health(60)
  eq(#calls, 0, "60 is not below 50")
  health(45)
  eq(#calls, 1)
  eq(calls[1].match({ threshold = 50 }), false, "already consumed")
  eq(calls[1].match({ threshold = 30 }), false, "45 is not below 30")
  eq(#sent(), 1)
  health(20)
  eq(#calls, 1, "the 50 moment is spent; no 30 moment exists")
  health(80); health(10)   -- 80 is above 60: re-armed
  eq(#calls, 2)
end)

test("combat.lowHealth ignores other units and the dead", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  WORLD.player.health = 80
  fire("PLAYER_ENTERING_WORLD", false, false)
  WORLD.player.health = 10
  fire("UNIT_HEALTH", "target")
  eq(#calls, 0)
  WORLD.player.dead = true
  fire("UNIT_HEALTH", "player")
  eq(#calls, 0)
end)

test("where health is hidden in combat the game's own low-health warning fires it once", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  fire("PLAYER_ENTERING_WORLD", false, false)
  WORLD.combat = true
  WORLD.player.health = 5
  fire("UNIT_HEALTH", "player")   -- hidden: not read
  advance(2)
  eq(#calls, 0)
  WORLD.lowHealth = true
  advance(2)
  eq(#calls, 1); eq(calls[1].type, "combat.lowHealth")
  advance(5)
  eq(#calls, 1)
  WORLD.lowHealth = false; advance(2)
  WORLD.lowHealth = true; advance(2)
  eq(#calls, 2)
end)

test("a low-health warning already showing when the world was entered is not announced", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  WORLD.combat = true
  WORLD.lowHealth = true
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(10)
  eq(#calls, 0)
end)

test("on a client without health hiding the warning frame is ignored", function()
  MOCK.flavor = "era"
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  WORLD.player.health = 80
  fire("PLAYER_ENTERING_WORLD", false, false)
  WORLD.combat = true
  WORLD.lowHealth = true
  advance(10)
  eq(#calls, 0)
  health(10)
  eq(#calls, 1)
end)

test("the warning a full-screen panel brings up in combat is not taken for low health", function()
  -- The game shows the same red edge in combat whenever a full-screen panel (the maximized world
  -- map) is open, at any health.
  local map = {}
  MOCK.globals = { GetUIPanel = function(area) if area == "fullscreen" then return WORLD.fullscreen end end }
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  fire("PLAYER_ENTERING_WORLD", false, false)
  WORLD.combat = true
  WORLD.fullscreen = map
  WORLD.lowHealth = true
  advance(2)
  eq(#calls, 0, "the map's warning")
  WORLD.fullscreen = nil
  advance(2)
  eq(#calls, 0, "the same warning, still showing, once the map closes")
  WORLD.lowHealth = false; advance(2)
  WORLD.lowHealth = true; advance(2)
  eq(#calls, 1, "a warning of its own")
  GetUIPanel = function() error("no panels here") end
  WORLD.lowHealth = false; advance(2)
  WORLD.lowHealth = true; advance(2)
  eq(#calls, 2, "a panel look that fails is no panel")
  eq(#printed(), 0)
end)

test("the warning look costs nothing while no low-health moment is on", function()
  local ns, scene, calls = setup()
  local m = add(ns, scene, "combat.lowHealth")
  ns.Store.updateMoment(m.id, { enabled = false })
  fire("PLAYER_ENTERING_WORLD", false, false)
  WORLD.combat = true
  local looks, real = 0, ns.Client.healthHidden
  ns.Client.healthHidden = function() looks = looks + 1 return real() end
  WORLD.lowHealth = true
  advance(5)
  eq(#calls, 0)
  eq(looks, 0, "no health look for a moment nobody uses")
  ns.Store.updateMoment(m.id, { enabled = true })
  advance(5)
  eq(#calls, 0, "a warning already showing when the moment was switched on")
end)

local function kill(sourceGuid, destGuid, destName)
  WORLD.cleu = { 1, "PARTY_KILL", false, sourceGuid, "Someone", 0, 0, destGuid, destName, 0, 0 }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
end

test("combat.kill fires for the player's party kill with the victim's name", function()
  MOCK.flavor = "mop"   -- a client whose combat log is open
  local ns, scene, calls = setup()
  add(ns, scene, "combat.kill")
  kill("Player-1-0001", "Creature-0-1", "Defias Thug")
  eq(#calls, 1); eq(calls[1].type, "combat.kill")
  eq(calls[1].ctx.targetName, "Defias Thug")
  eq(calls[1].ctx.targetUnit, nil)
  eq(#sent(), 1)
  kill("Player-1-0002", "Creature-0-2", "Wolf")
  WORLD.cleu = { 1, "SWING_DAMAGE", false, "Player-1-0001", "Tester", 0, 0, "Creature-0-3", "Wolf" }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  eq(#calls, 1)
end)

test("combat.kill counts my pet's killing blow as mine", function()
  MOCK.flavor = "mop"
  local ns, scene, calls = setup()
  add(ns, scene, "combat.kill")
  WORLD.pet = { name = "Fang", guid = "Pet-0-0007" }
  kill("Pet-0-0007", "Creature-0-1", "Defias Thug")
  eq(#calls, 1); eq(calls[1].ctx.targetName, "Defias Thug")
  kill("Pet-0-0008", "Creature-0-2", "Wolf")
  eq(#calls, 1, "someone else's pet")
  WORLD.pet = nil
end)

test("{kills} and {killsTotal} in a kill line count the kill being spoken of", function()
  MOCK.flavor = "mop"
  local ns, scene, calls = setup()
  local killed = ns.Store.addScene("Killed")
  ns.Store.addLine(killed.id, "That makes {kills} of {killsTotal}")
  add(ns, killed, "combat.kill")
  sent()
  kill("Player-1-0001", "Creature-0-1", "Wolf")
  eq(calls[1].ctx.kills, 1); eq(calls[1].ctx.killsTotal, 1)
  eq(sent()[1].text, "That makes 1 of 1")
  advance(5)
  kill("Player-1-0001", "Creature-0-2", "Wolf")
  eq(sent()[1].text, "That makes 2 of 2")
  eq(ns.Store.char().sessionKills, 2, "each kill is counted once")
  eq(ns.Store.char().kills, 2)
end)

test("combat.kill sets the unit token when the victim is the target", function()
  MOCK.flavor = "mop"   -- a client whose combat log is open
  local ns, scene, calls = setup()
  add(ns, scene, "combat.kill")
  WORLD.target = { name = "Defias Thug", guid = "Creature-0-1", classification = "rare" }
  kill("Player-1-0001", "Creature-0-1", "Defias Thug")
  eq(calls[1].ctx.targetUnit, "target")
  WORLD.target = nil
  WORLD.focus = { name = "Defias Thug", guid = "Creature-0-1", classification = "rare" }
  kill("Player-1-0001", "Creature-0-1", "Defias Thug")
  eq(calls[2].ctx.targetUnit, nil, "focus is never a targetUnit")
end)

test("combat.kill name filter matches part of the name ignoring case; rareOnly needs a rare", function()
  MOCK.flavor = "mop"   -- a client whose combat log is open
  local ns, scene, calls = setup()
  local named = add(ns, scene, "combat.kill", { name = "thug" })
  kill("Player-1-0001", "Creature-0-1", "Defias Thug")
  eq(calls[1].match({ name = "thug" }), true)
  eq(calls[1].match({ name = "wolf" }), false)
  eq(calls[1].match({}), true)
  eq(calls[1].match({ rareOnly = true }), false, "classification unknown")
  WORLD.target = { name = "Defias Thug", guid = "Creature-0-1", classification = "rareelite" }
  kill("Player-1-0001", "Creature-0-1", "Defias Thug")
  eq(calls[2].match({ rareOnly = true }), true)
  WORLD.target.classification = "elite"
  kill("Player-1-0001", "Creature-0-1", "Defias Thug")
  eq(calls[3].match({ rareOnly = true }), false)
end)

test("combat.kill never reads a secret combat-log value", function()
  MOCK.flavor = "mop"   -- a client whose combat log is open
  local ns, scene, calls = setup()
  add(ns, scene, "combat.kill")
  issecretvalue = function() return true end
  kill("Player-1-0001", "Creature-0-1", "Defias Thug")
  eq(#calls, 0)
  issecretvalue = nil
  CombatLogGetCurrentEventInfo = function() error("restricted") end
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  eq(#calls, 0); eq(#printed(), 0)
  CombatLogGetCurrentEventInfo = nil
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  eq(#calls, 0); eq(#printed(), 0)
end)

test("combat.kill is unavailable where the combat log is closed, and the log is never registered there", function()
  for _, flavor in ipairs({ "retail", "forever" }) do
    MOCK.flavor = flavor
    local ns = setup()
    eq(present(ns, "combat.kill"), false, flavor)
    eq(#MOCK.forbids, 0, flavor .. ": nothing forbidden was tried")
    for _, f in ipairs(MOCK.frames) do eq(f.events.COMBAT_LOG_EVENT_UNFILTERED, nil, flavor) end
    eq(ns.Client.supports("COMBAT_LOG_EVENT_UNFILTERED"), false)
    eq(ns.Client.refusal().why, "closed")
    eq(ns.Client.listen("COMBAT_LOG_EVENT_UNFILTERED", function() end), false)
    eq(#MOCK.forbids, 0, flavor .. ": nor by listen")
  end
  MOCK.flavor = "mop"
  eq(present(setup(), "combat.kill"), true)
  -- A Retail client without secret values (before 12) still probes the event.
  MOCK.flavor = "retail"
  MOCK.missingApis = { issecretvalue = true }
  MOCK.forbidden = {}
  eq(present(setup(), "combat.kill"), true)
end)

test("one read of the combat log serves both kill moments", function()
  MOCK.flavor = "mop"
  local ns, scene, calls = setup()
  add(ns, scene, "combat.kill")
  add(ns, scene, "combat.killCount", { count = 2 })
  local reads, real = 0, CombatLogGetCurrentEventInfo
  CombatLogGetCurrentEventInfo = function(...) reads = reads + 1 return real(...) end
  WORLD.cleu = { 1, "SWING_DAMAGE", false, "Player-1-0001", "Tester", 0, 0, "Creature-0-3", "Wolf" }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  eq(reads, 1, "an ordinary combat-log event is read once, not once per kill moment")
  kill("Player-1-0001", "Creature-0-1", "Wolf")
  advance(3)
  kill("Player-1-0001", "Creature-0-2", "Wolf")
  eq(ns.Store.char().sessionKills, 2, "each kill is counted once")
  local kinds = {}
  for _, c in ipairs(calls) do kinds[c.type] = (kinds[c.type] or 0) + 1 end
  eq(kinds["combat.kill"], 2); eq(kinds["combat.killCount"], 1)
  CombatLogGetCurrentEventInfo = real
end)

test("combat.killCount counts the player's kills and fires every Nth of the session", function()
  MOCK.flavor = "mop"
  local ns, scene, calls = setup("combat.killCount")
  add(ns, scene, "combat.killCount", { count = 3 })
  local char = ns.Store.char()
  eq(char.sessionKills, 0); eq(char.kills, 0)
  kill("Player-1-0001", "Creature-0-1", "Defias Thug")
  kill("Player-1-0002", "Creature-0-2", "Wolf")   -- somebody else's kill does not count
  eq(char.sessionKills, 1); eq(char.kills, 1); eq(#calls, 0)
  kill("Player-1-0001", "Creature-0-2", "Wolf")
  eq(#calls, 0)
  kill("Player-1-0001", "Creature-0-3", "Wolf")
  eq(char.sessionKills, 3); eq(#calls, 1)
  eq(calls[1].ctx.kills, 3); eq(calls[1].ctx.killsTotal, 3); eq(calls[1].ctx.targetName, "Wolf")
  eq(ns.Variables.resolve("{kills} of {killsTotal}", {}), "3 of 3")
  advance(3)
  kill("Player-1-0001", "Creature-0-4", "Wolf")
  kill("Player-1-0001", "Creature-0-5", "Wolf")
  kill("Player-1-0001", "Creature-0-6", "Wolf")
  eq(#calls, 2, "the next three")
  eq(calls[2].ctx.kills, 6)
end)

test("combat.killCount with repeat off fires once, and a fresh login resets the session count only", function()
  MOCK.flavor = "mop"
  local ns, scene, calls = setup("combat.killCount")
  add(ns, scene, "combat.killCount", { count = 2 })
  local moment = ns.Store.voice().moments[1]
  ns.Store.updateMoment(moment.id, { filters = { count = 2, ["repeat"] = false } })
  local char = ns.Store.char()
  kill("Player-1-0001", "Creature-0-1", "Wolf")
  kill("Player-1-0001", "Creature-0-2", "Wolf")
  eq(#calls, 1)
  advance(3)
  kill("Player-1-0001", "Creature-0-3", "Wolf")
  kill("Player-1-0001", "Creature-0-4", "Wolf")
  eq(#calls, 1, "once means once")
  eq(char.kills, 4)
  fire("PLAYER_ENTERING_WORLD", true, false)
  eq(char.sessionKills, 0, "a fresh login starts the session count again")
  eq(char.kills, 4, "the lifetime total stands")
  eq(ns.Variables.resolve("{kills}/{killsTotal}", {}), "0/4")
end)

local function spells()
  WORLD.spells[133] = { name = "Fireball", harmful = true }
  WORLD.spells[2061] = { name = "Flash Heal", helpful = true }
end

test("spell.cast fires on success with the spell name and the target captured at the send", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  WORLD.target = { name = "Defias Thug", hostile = true }
  fire("UNIT_SPELLCAST_SENT", "player", "Defias Thug", "Cast-1", 133)
  eq(#calls, 0, "nothing on the send")
  WORLD.target = nil   -- the target changed before the cast landed
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 133)
  eq(#calls, 1); eq(calls[1].type, "spell.cast")
  eq(calls[1].ctx.spellName, "Fireball")
  eq(calls[1].ctx.targetName, "Defias Thug")
  eq(#sent(), 1)
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 133)
  eq(#calls, 1, "a cast counts once")
end)

test("the on filters use who the cast was sent to, even if the target changes before it lands", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  WORLD.target = { name = "Brother" }
  fire("UNIT_SPELLCAST_SENT", "player", "Brother", "Cast-1", 2061)
  WORLD.target = nil   -- cleared
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 2061)
  WORLD.target = { name = "Thug", hostile = true }
  fire("UNIT_SPELLCAST_SENT", "player", "Thug", "Cast-2", 133)
  WORLD.target = { name = "Someone Else" }   -- replaced
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 133)
  eq(calls[1].ctx.targetName, "Brother"); eq(calls[1].ctx.targetUnit, nil, "that unit is no longer Brother")
  eq(calls[1].match({ on = "friend" }), true); eq(calls[1].match({ on = "enemy" }), false)
  eq(calls[2].ctx.targetName, "Thug"); eq(calls[2].ctx.targetUnit, nil)
  eq(calls[2].match({ on = "enemy" }), true); eq(calls[2].match({ on = "friend" }), false)
  WORLD.target = { name = "Brother" }
  fire("UNIT_SPELLCAST_SENT", "player", "Brother", "Cast-3", 2061)
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 2061)
  eq(calls[3].ctx.targetUnit, "target", "still the same person")
end)

test("a helpful spell sent with no target counts as cast on self; a harmful one does not", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  cast("", 2061, "Cast-1")
  cast("", 133, "Cast-2")
  eq(calls[1].match({ on = "self" }), true)
  eq(calls[1].match({ on = "friend" }), false)
  eq(calls[2].match({ on = "self" }), false)
end)

test("spell.cast sets the unit token when the target is known", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  WORLD.target = { name = "Brother" }
  cast("Brother", 2061)
  eq(calls[1].ctx.targetUnit, "target")
  WORLD.target = nil
  WORLD.mouseover = { name = "Sister" }
  cast("Sister", 2061, "Cast-2")
  eq(calls[2].ctx.targetUnit, "mouseover")
  cast("Nobody", 2061, "Cast-3")
  eq(calls[3].ctx.targetName, "Nobody"); eq(calls[3].ctx.targetUnit, nil)
  cast("", 2061, "Cast-4")
  eq(calls[4].ctx.targetName, nil)
end)

test("spell.cast ignores other units and a success with no send", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  fire("UNIT_SPELLCAST_SENT", "party1", "x", "Cast-9", 133)
  fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-9", 133)
  eq(#calls, 0)
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-10", 133)
  eq(#calls, 0, "a triggered spell (a proc, an item's effect) was not cast by me")
end)

test("a success with no send still counts for a spell I know, and for an auto attack", function()
  MOCK.globals = { IsPlayerSpell = function(id) return id == 133 end }
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  WORLD.spells[75] = { name = "Auto Shot", harmful = true }
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-10", 133)
  eq(#calls, 1)
  eq(calls[1].ctx.spellName, "Fireball")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-11", 75)
  eq(#calls, 2, "the next Auto Shot raises no send")
  eq(calls[2].ctx.autoAttack, true)
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-12", 2061)
  eq(#calls, 2, "a spell I do not know")
end)

test("the spell filter ignores case and rank", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  WORLD.spells[134] = { name = "Fireball(Rank 3)" }
  cast("", 133)
  eq(calls[1].match({ spell = "fireball" }), true)
  eq(calls[1].match({ spell = "  FIREBALL (Rank 2) " }), true)
  eq(calls[1].match({ spell = "Frostbolt" }), false)
  eq(calls[1].match({ spell = "" }), true)
  cast("", 134, "Cast-134")
  eq(calls[2].match({ spell = "Fireball" }), true)
  eq(calls[2].match({ spell = "Fireball rank 1" }), true)
end)

test("the on filter: self includes the player's own name with a realm suffix", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  cast("Tester", 2061, "Cast-1")
  cast("Tester-TestRealm", 2061, "Cast-2")
  cast("Brother", 2061, "Cast-3")
  eq(calls[1].match({ on = "self" }), true)
  eq(calls[2].match({ on = "self" }), true)
  eq(calls[2].ctx.targetUnit, "player")
  eq(calls[3].match({ on = "self" }), false)
  eq(calls[3].match({ on = "any" }), true)
  eq(calls[3].match({}), true)
end)

test("the on filter: friend and enemy come from the target's unit", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  WORLD.target = { name = "Brother" }
  cast("Brother", 2061, "Cast-1")
  WORLD.target = { name = "Thug", hostile = true }
  cast("Thug", 133, "Cast-2")
  cast("Tester", 2061, "Cast-3")
  eq(calls[1].match({ on = "friend" }), true)
  eq(calls[1].match({ on = "enemy" }), false)
  eq(calls[2].match({ on = "friend" }), false)
  eq(calls[2].match({ on = "enemy" }), true)
  eq(calls[3].match({ on = "friend" }), false, "self is not a friend")
  eq(calls[3].match({ on = "enemy" }), false)
end)

test("the kind filter uses C_Spell on retail and the global functions elsewhere", function()
  for _, flavor in ipairs({ "retail", "mop" }) do
    MOCK.flavor = flavor
    local ns, scene, calls = setup("spell.cast")
    spells()
    add(ns, scene, "spell.cast")
    cast("", 133, "Cast-1")
    cast("", 2061, "Cast-2")
    eq(calls[1].match({ kind = "harmful" }), true, flavor)
    eq(calls[1].match({ kind = "helpful" }), false, flavor)
    eq(calls[2].match({ kind = "helpful" }), true, flavor)
    eq(calls[2].match({ kind = "any" }), true, flavor)
  end
end)

test("a spell with a filter is tried before the plain moment", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  local other = ns.Store.addScene("Fire")
  ns.Store.addLine(other.id, "Burn")
  add(ns, scene, "spell.cast")
  add(ns, other, "spell.cast", { spell = "Fireball" })
  cast("", 133)
  eq(sent()[1].text, "Burn")
  advance(20)
  cast("", 2061, "Cast-2")
  eq(sent()[1].text, "Hello there")
end)

test("spell.cast works with the older send and success arguments", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  fire("UNIT_SPELLCAST_SENT", "player", "Fireball", "Rank 3", "Defias Thug")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Fireball", "Rank 3", 17, 133)
  eq(#calls, 1)
  eq(calls[1].ctx.spellName, "Fireball"); eq(calls[1].ctx.targetName, "Defias Thug")
end)

local function autoSpells()
  WORLD.spells[6603] = { name = "Auto Attack", harmful = true }
  WORLD.spells[75] = { name = "Auto Shot", harmful = true }
  WORLD.spells[5019] = { name = "Shoot", harmful = true }
  WORLD.spells[3018] = { name = "Shoot", harmful = true }
  WORLD.spells[2764] = { name = "Throw", harmful = true }
end

test("auto attacks, auto shots, wand and ranged Shoot and Throw are marked as auto attacks", function()
  local ns, scene, calls = setup("spell.cast")
  spells(); autoSpells()
  add(ns, scene, "spell.cast")
  local ids = { 6603, 75, 5019, 3018, 2764, 133 }
  for i, id in ipairs(ids) do
    advance(5)
    cast("", id, "Cast-auto-" .. i)
  end
  eq(#calls, #ids)
  for i = 1, 5 do eq(calls[i].ctx.autoAttack, true, calls[i].ctx.spellName .. " is an auto attack") end
  eq(calls[6].ctx.autoAttack, nil, "Fireball is not")
end)

test("an auto attack is known by its name where the client gives no spell id", function()
  local ns, scene, calls = setup("spell.cast")
  autoSpells()
  add(ns, scene, "spell.cast")
  fire("UNIT_SPELLCAST_SENT", "player", "Auto Shot", "", "Defias Thug")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Auto Shot", "", 17)
  eq(#calls, 1)
  eq(calls[1].ctx.spellName, "Auto Shot")
  eq(calls[1].ctx.autoAttack, true)
end)

-- Ten minutes of casting every three seconds at Quiet, from a moment pinned to always speak.
local function linesOver10Minutes(id, priority)
  local ns, scene = setup("spell.cast")
  spells(); autoSpells()
  ns.Pacing.set("quiet")
  local m = add(ns, scene, "spell.cast")
  ns.Store.updateMoment(m.id, { pinned = true, priority = priority })
  sent()
  local lines = 0
  for i = 1, 200 do
    advance(3)
    cast("", id, "Cast-run-" .. i)
    lines = lines + #sent()
  end
  return lines
end

test("an auto attack costs four times an ordinary line from the chatter budget", function()
  local fireball = linesOver10Minutes(133)
  local shoot, autoShot, melee = linesOver10Minutes(5019), linesOver10Minutes(75), linesOver10Minutes(6603)
  truthy(fireball >= 15, "Fireball speaks about 18 times, got " .. fireball)
  for name, n in pairs({ shoot = shoot, autoShot = autoShot, melee = melee }) do
    truthy(n >= 3 and n <= 5, name .. " speaks about 4 times, got " .. n)
  end
  eq(linesOver10Minutes(5019, "urgent"), 200, "an auto attack the player made urgent still speaks every time")
end)

test("gather fires at the send, once per cast, with the spell name", function()
  local ns, scene, calls = setup("gather")
  WORLD.spells[2366] = { name = "Herb Gathering" }
  add(ns, scene, "gather")
  fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 2366)
  eq(#calls, 1); eq(calls[1].type, "gather")
  eq(calls[1].ctx.spellName, "Herb Gathering")
  eq(#sent(), 1)
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 2366)
  eq(#calls, 1, "the success of a cast already counted")
end)

test("gather fires on the success when the send was missed", function()
  local ns, scene, calls = setup("gather")
  add(ns, scene, "gather")
  WORLD.spells[2575] = { name = "Mining" }
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-5", 2575)
  eq(#calls, 1)
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-5", 2575)
  eq(#calls, 1)
  fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-6", 2575)
  eq(#calls, 2)
end)

test("gather ignores other units and spells that are not gathering", function()
  local ns, scene, calls = setup("gather")
  spells()
  fire("UNIT_SPELLCAST_SENT", "party1", "", "Cast-1", 2366)
  fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-2", 133)
  eq(#calls, 0)
end)

test("the skill filter separates herbalism, mining, skinning and fishing", function()
  local ns, scene, calls = setup("gather")
  add(ns, scene, "gather")
  local ids = { herbalism = 2366, mining = 2575, skinning = 8613, fishing = 7620 }
  local n = 0
  for skill, id in pairs(ids) do
    n = n + 1
    fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-" .. n, id)
    for other in pairs(ids) do eq(calls[n].match({ skill = other }), other == skill, skill .. " vs " .. other) end
    eq(calls[n].match({ skill = "any" }), true)
    eq(calls[n].match({}), true)
  end
end)

test("a gathering spell the id table lacks counts by its localized name", function()
  local ns, scene, calls = setup("gather")
  add(ns, scene, "gather")
  WORLD.spells[2366] = { name = "Herb Gathering" }
  WORLD.spells[987654] = { name = "Herb Gathering" }
  WORLD.spells[555555] = { name = "Herb Gathering Extra" }
  fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 987654)
  eq(#calls, 1)
  eq(calls[1].match({ skill = "herbalism" }), true)
  eq(calls[1].match({ skill = "mining" }), false)
  fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-2", 555555)
  eq(#calls, 1)
end)

test("the gather line is primed at the send and goes out on the release that started the cast", function()
  local ns, scene, calls = setup("gather")
  outdoors(ns)
  WORLD.spells[2366] = { name = "Herb Gathering" }
  add(ns, scene, "gather")
  fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 2366)
  eq(#sent(), 0)
  eq(ns.Log.entries()[1].outcome, "primed")
  ns.Prime.flush()
  eq(#sent(), 1)
end)

test("detector state is not carried over a reload of the addon", function()
  local ns, scene, calls = setup("gather")
  add(ns, scene, "gather")
  WORLD.spells[2366] = { name = "Herb Gathering" }
  fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 2366)
  local ns2, scene2, calls2 = setup()
  add(ns2, scene2, "gather")
  WORLD.spells[2366] = { name = "Herb Gathering" }
  fire("UNIT_SPELLCAST_SENT", "player", "", "Cast-1", 2366)
  eq(#calls2, 1)
end)

test("spell names normalize without backtracking, and the old forms still match", function()
  local ns = setup("spell.cast")
  local plain = ns.Spells.plain
  eq(plain("Fireball (Rank 3)"), "fireball")
  eq(plain("  Fireball rank 3 "), "fireball")
  eq(plain("FIREBALL"), "fireball")
  eq(plain("Rank 3"), "rank 3")
  eq(plain("Mark of the Wild"), "mark of the wild")
  local started = os.clock()
  plain(string.rep("(", 8000)); plain(string.rep("(", 8000) .. ")"); plain(string.rep(" rank", 8000) .. " 1")
  plain(string.rep(" ", 8000) .. "x" .. string.rep(" ", 8000))
  truthy(os.clock() - started < 5, "finishes quickly")
end)

test("a secret health value never fires low health and never errors", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  WORLD.player.health = 80
  fire("PLAYER_ENTERING_WORLD", false, false)
  MOCK.secretChecks = 0
  health(MOCK.secret())
  eq(MOCK.secretChecks, 1, "the detector reached the secret check")
  health(10)
  eq(#calls, 0, "the secret reading leaves the previous reading unknown")
  WORLD.player.healthMax = MOCK.secret()
  MOCK.secretChecks = 0
  health(5)
  truthy(MOCK.secretChecks >= 1, "the secret maximum was checked")
  eq(#calls, 0)
  eq(#printed(), 0)
  MOCK.secretChecks = 0
  eq(ns.Variables.resolve("[{player.health}]", {}), "[]", "the variable is blank")
  truthy(MOCK.secretChecks >= 1, "the variable reached the secret check")
  WORLD.player.healthMax = 100
  health(MOCK.secret())
  MOCK.secretChecks = 0
  eq(ns.Variables.resolve("[{player.health}]", {}), "[]")
  eq(MOCK.secretChecks, 1)
  eq(#printed(), 0)
end)

test("a raid member's health never reaches the low-health detector", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowHealth")
  WORLD.player.health = 80
  fire("PLAYER_ENTERING_WORLD", false, false)
  WORLD.player.health = 10
  fire("UNIT_HEALTH", "raid3")
  eq(#calls, 0)
  fire("UNIT_HEALTH", "player")
  eq(#calls, 1)
end)

test("spell.cast treats a secret target name as no target and never errors", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast", { on = "enemy" })
  add(ns, scene, "spell.cast")
  WORLD.target = { name = MOCK.secret(), hostile = true }
  MOCK.secretChecks = 0
  fire("UNIT_SPELLCAST_SENT", "player", MOCK.secret(), "Cast-9", 133)
  eq(MOCK.secretChecks, 1, "the secret target argument was checked")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-9", 133)
  eq(#calls, 1)
  eq(calls[1].ctx.targetName, nil); eq(calls[1].ctx.targetUnit, nil)
  eq(calls[1].match({ on = "enemy" }), false)
  WORLD.target = { name = MOCK.secret(), hostile = true }
  MOCK.secretChecks = 0
  fire("UNIT_SPELLCAST_SENT", "player", "Defias Thug", "Cast-10", 133)
  truthy(MOCK.secretChecks >= 1, "the secret unit name was checked")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-10", 133)
  eq(#calls, 2); eq(calls[2].ctx.targetUnit, nil, "a secret unit name never matches")
  MOCK.secretChecks = 0
  fire("UNIT_SPELLCAST_SENT", "player", "Wolf", MOCK.secret(), MOCK.secret())
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", MOCK.secret(), MOCK.secret())
  truthy(MOCK.secretChecks >= 4, "secret cast ids and spell ids are checked")
  eq(#calls, 2, "a cast whose ids are hidden is not followed")
  eq(#printed(), 0)
end)

test("spell.cast reads a hidden friend, enemy or helpful answer as unknown and raises no error", function()
  local ns, scene, calls = setup("spell.cast")
  spells()
  add(ns, scene, "spell.cast")
  local friend, attack, helpful = UnitIsFriend, UnitCanAttack, C_Spell.IsSpellHelpful
  local function hidden() return MOCK.secret() end
  UnitIsFriend, UnitCanAttack, C_Spell.IsSpellHelpful = hidden, hidden, hidden
  WORLD.target = { name = "Defias Thug", hostile = true }
  MOCK.secretChecks = 0
  fire("UNIT_SPELLCAST_SENT", "player", "Defias Thug", "Cast-1", 133)
  UnitIsFriend, UnitCanAttack, C_Spell.IsSpellHelpful = friend, attack, helpful
  truthy(MOCK.secretChecks >= 3, "the hidden answers were checked")
  fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 133)
  eq(#calls, 1); eq(calls[1].ctx.targetUnit, "target")
  eq(calls[1].match({ on = "enemy" }), false); eq(calls[1].match({ on = "friend" }), false)
  eq(calls[1].match({ kind = "helpful" }), false); eq(calls[1].match({ kind = "harmful" }), true)
  eq(#printed(), 0)
end)

test("combat.lowHealth clears spent thresholds when disabled so re-enabling after recovery fires again", function()
  local ns, scene, calls = setup("combat.lowHealth")
  local m = add(ns, scene, "combat.lowHealth", { below = 30 })
  WORLD.player.health = 100
  fire("PLAYER_ENTERING_WORLD", false, false)
  health(20)
  eq(#calls, 1)
  ns.Store.updateMoment(m.id, { enabled = false })
  health(100)
  ns.Store.updateMoment(m.id, { enabled = true })
  health(100)   -- seeds previous = 100
  health(20)    -- must fire again, not be blocked by stale spent[30]
  eq(#calls, 2)
end)
