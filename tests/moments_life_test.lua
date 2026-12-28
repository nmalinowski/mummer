-- Life moments: a pet dies, low mana, a friend online, a new spell, a reputation rise,
-- full bags and a boss kill. Each test drives the mocked client events and checks what fired.

local function setup(globals)
  MOCK.globals = globals
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Aria-TestRealm")
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Reaction")
  ns.Store.addLine(scene.id, "Well, then.")
  local calls, real = {}, ns.Moments.fire
  ns.Moments.fire = function(momentType, ctx, match)
    calls[#calls + 1] = { type = momentType, ctx = ctx, match = match }
    return real(momentType, ctx, match)
  end
  return ns, scene, calls
end

local function add(ns, scene, kind, filters)
  local m = ns.Store.addMoment(kind, scene.id, filters)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  return m
end

local function enter()
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(6)
end

local function count(calls, kind)
  local n = 0
  for _, c in ipairs(calls) do if c.type == kind then n = n + 1 end end
  return n
end

local function last(calls, kind)
  for i = #calls, 1, -1 do if calls[i].type == kind then return calls[i] end end
end

test("my pet dies: fires when a living pet dies, not for one already dead", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.petDies")
  WORLD.pet = { name = "Fang", dead = false }
  enter()
  fire("UNIT_HEALTH", "pet")
  eq(count(calls, "self.petDies"), 0)
  WORLD.pet.dead = true
  fire("UNIT_HEALTH", "pet")
  eq(count(calls, "self.petDies"), 1)
  fire("UNIT_HEALTH", "pet")
  eq(count(calls, "self.petDies"), 1)
  -- a pet that was dead when the world was entered does not count
  local ns2, scene2, calls2 = setup()
  add(ns2, scene2, "self.petDies")
  WORLD.pet = { name = "Fang", dead = true }
  enter()
  fire("UNIT_HEALTH", "pet")
  eq(count(calls2, "self.petDies"), 0)
  WORLD.pet = nil
end)

test("my mana runs low: fires when mana crosses below the filter's share", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.lowMana", { below = 20 })
  WORLD.player.mana, WORLD.player.manaMax = 1000, 1000
  enter()
  WORLD.player.mana = 500
  fire("UNIT_POWER_UPDATE", "player", "MANA")
  eq(count(calls, "combat.lowMana"), 0, "no fire when no threshold is crossed")
  WORLD.player.mana = 150
  fire("UNIT_POWER_UPDATE", "player", "MANA")
  eq(count(calls, "combat.lowMana"), 1)
  local call = last(calls, "combat.lowMana")
  truthy(call)
  eq(call.match({ below = 20 }), true)
  eq(call.match({ below = 10 }), false)
  WORLD.player.mana = 100
  fire("UNIT_POWER_UPDATE", "player", "MANA")
  eq(count(calls, "combat.lowMana"), 1, "once on the way down")
  -- rage and the like are not mana
  fire("UNIT_POWER_UPDATE", "player", "RAGE")
  WORLD.player.mana, WORLD.player.manaMax = nil, nil
end)

test("a friend comes online: reads the client's own line, after the login announcements", function()
  local ns, scene, calls = setup({ ERR_FRIEND_ONLINE_SS = "|Hplayer:%s|h[%s]|h has come online." })
  add(ns, scene, "social.friendOnline")
  enter()
  fire("CHAT_MSG_SYSTEM", "|Hplayer:Bors|h[Bors]|h has come online.")
  eq(count(calls, "social.friendOnline"), 0)   -- still inside the login announcements
  advance(10)
  fire("CHAT_MSG_SYSTEM", "|Hplayer:Bors|h[Bors]|h has come online.")
  local call = last(calls, "social.friendOnline")
  truthy(call)
  eq(call.ctx.targetName, "Bors")
  eq(call.match({ name = "bor" }), true)
  eq(call.match({ name = "Vex" }), false)
  fire("CHAT_MSG_SYSTEM", "You are now AFK.")
  eq(count(calls, "social.friendOnline"), 1)
end)

test("a friend comes online: a guildmate who is not on my friends list says nothing", function()
  local friends = { { name = "Bors" } }
  local ns, scene, calls = setup({ ERR_FRIEND_ONLINE_SS = "|Hplayer:%s|h[%s]|h has come online.",
    C_FriendList = { GetNumFriends = function() return #friends end, GetFriendInfoByIndex = function(i) return friends[i] end } })
  add(ns, scene, "social.friendOnline")
  enter()
  advance(10)
  fire("CHAT_MSG_SYSTEM", "|Hplayer:Kira|h[Kira]|h has come online.")
  eq(count(calls, "social.friendOnline"), 0, "a guildmate")
  fire("CHAT_MSG_SYSTEM", "|Hplayer:Bors|h[Bors]|h has come online.")
  eq(count(calls, "social.friendOnline"), 1, "a friend")
end)

test("I learn a new spell: passes the spell's name", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.newSpell")
  WORLD.spells[133] = { name = "Fireball" }
  enter()
  fire("LEARNED_SPELL_IN_SKILL_LINE", 133)
  eq(count(calls, "progress.newSpell"), 0, "a moment later, so a swap that comes with it is seen")
  advance(1)
  local call = last(calls, "progress.newSpell")
  truthy(call)
  eq(call.ctx.spellName, "Fireball")
  eq(ns.Variables.resolve("{spell}", call.ctx), "Fireball")
end)

test("I learn a new spell: not for guild perks, a spec swap or each spell of a trainer visit", function()
  local ns, scene, calls = setup()
  add(ns, scene, "progress.newSpell")
  WORLD.spells[133] = { name = "Fireball" }
  WORLD.spells[134] = { name = "Frostbolt" }
  enter()
  fire("LEARNED_SPELL_IN_SKILL_LINE", 133, 1, true)   -- a guild perk
  advance(2)
  eq(count(calls, "progress.newSpell"), 0, "a guild perk is not the player's spell")
  -- A trainer visit: the first of the burst speaks for all of it.
  fire("LEARNED_SPELL_IN_SKILL_LINE", 133)
  advance(1)
  fire("LEARNED_SPELL_IN_SKILL_LINE", 134)
  advance(1)
  eq(count(calls, "progress.newSpell"), 1)
  eq(last(calls, "progress.newSpell").ctx.spellName, "Fireball")
  advance(10)
  -- A spec swap teaches its spells around the swap's own event: none of them speaks.
  fire("LEARNED_SPELL_IN_SKILL_LINE", 134)
  fire("PLAYER_SPECIALIZATION_CHANGED", "player")
  advance(2)
  eq(count(calls, "progress.newSpell"), 1, "no line for a spec swap")
  advance(12)
  fire("ACTIVE_TALENT_GROUP_CHANGED", 2, 1)
  fire("LEARNED_SPELL_IN_SKILL_LINE", 134)
  advance(2)
  eq(count(calls, "progress.newSpell"), 1, "no line for a dual-spec switch")
end)

test("my reputation rises: reads the faction and the new standing", function()
  local ns, scene, calls = setup({ FACTION_STANDING_CHANGED = "You are now %s with %s." })
  add(ns, scene, "progress.reputation")
  enter()
  fire("CHAT_MSG_SYSTEM", "You are now Honored with Stormwind.")
  local call = last(calls, "progress.reputation")
  truthy(call)
  eq(ns.Variables.resolve("{faction}: {standing}", call.ctx), "Stormwind: Honored")
  eq(call.match({ name = "storm" }), true)
  eq(call.match({ name = "Orgrimmar" }), false)
end)

test("my bags are full: switched on with full bags, the next bag change is not a new fill", function()
  local free = { [0] = 1, 0, 0, 0, 0 }
  local ns, scene, calls = setup({ C_Container = { GetContainerNumFreeSlots = function(bag) return free[bag], 0 end } })
  enter()
  free[0] = 0
  fire("BAG_UPDATE_DELAYED")   -- filled while the moment is off
  add(ns, scene, "world.bagsFull")
  fire("BAG_UPDATE_DELAYED")
  eq(count(calls, "world.bagsFull"), 0, "the bags were already full")
  free[0] = 1
  fire("BAG_UPDATE_DELAYED")
  free[0] = 0
  fire("BAG_UPDATE_DELAYED")
  eq(count(calls, "world.bagsFull"), 1)
end)

test("my bags are full: fires once when the last free slot is filled", function()
  local free = { [0] = 2, 0, 0, 0, 0 }
  local ns, scene, calls = setup({ C_Container = { GetContainerNumFreeSlots = function(bag) return free[bag], 0 end } })
  add(ns, scene, "world.bagsFull")
  enter()
  free[0] = 1
  fire("BAG_UPDATE_DELAYED")
  eq(count(calls, "world.bagsFull"), 0)
  free[0] = 0
  fire("BAG_UPDATE_DELAYED")
  eq(count(calls, "world.bagsFull"), 1)
  fire("BAG_UPDATE_DELAYED")
  eq(count(calls, "world.bagsFull"), 1)
  free[0] = 3
  fire("BAG_UPDATE_DELAYED")
  free[0] = 0
  fire("BAG_UPDATE_DELAYED")
  eq(count(calls, "world.bagsFull"), 2)
end)

test("a special bag's free slots don't keep the bags from counting as full", function()
  local ns, scene, calls = setup({ C_Container = { GetContainerNumFreeSlots = function(bag)
    if bag == 4 then return 10, 8 end   -- an herb bag with room
    return 0, 0
  end } })
  add(ns, scene, "world.bagsFull")
  fire("PLAYER_ENTERING_WORLD", false, false)
  -- entered full: nothing until there was room and it filled again
  fire("BAG_UPDATE_DELAYED")
  eq(count(calls, "world.bagsFull"), 0)
end)

test("we defeat a boss: only on a win, with the boss's name", function()
  local ns, scene, calls = setup()
  add(ns, scene, "combat.bossKill")
  enter()
  fire("ENCOUNTER_END", 1, "Hogger", 1, 5, 0)
  eq(count(calls, "combat.bossKill"), 0)
  fire("ENCOUNTER_END", 1, "Hogger", 1, 5, 1)
  local call = last(calls, "combat.bossKill")
  truthy(call)
  eq(ns.Variables.resolve("{boss}", call.ctx), "Hogger")
  eq(call.match({ name = "hog" }), true)
  eq(call.match({ name = "Ragnaros" }), false)
end)

test("a new moment speaks its scene", function()
  local ns, scene = setup()
  add(ns, scene, "combat.bossKill")
  enter()
  sent()
  fire("ENCOUNTER_END", 1, "Hogger", 1, 5, 1)
  local out = sent()
  eq(#out, 1)
  eq(out[1].text, "Well, then.")
end)

test("my pet is badly hurt: fires when its health crosses below the filter's share", function()
  MOCK.flavor = "era"   -- Retail and the Forever client hide the pet's health (below)
  local ns, scene, calls = setup()
  add(ns, scene, "self.petLowHealth", { below = 30 })
  WORLD.pet = { name = "Fang", dead = false, health = 100, healthMax = 100 }
  enter()
  WORLD.pet.health = 50
  fire("UNIT_HEALTH", "pet")
  eq(count(calls, "self.petLowHealth"), 0, "no fire when no threshold is crossed")
  WORLD.pet.health = 20
  fire("UNIT_HEALTH", "pet")
  eq(count(calls, "self.petLowHealth"), 1)
  local call = last(calls, "self.petLowHealth")
  truthy(call); eq(call.match({ below = 30 }), true); eq(call.match({ below = 10 }), false)
  WORLD.pet.health = 10
  fire("UNIT_HEALTH", "pet")
  eq(count(calls, "self.petLowHealth"), 1, "once on the way down")
  WORLD.pet = nil
end)

test("my pet is badly hurt: unavailable where the client hides the pet's health, and its filter says so", function()
  local function unavailable(ns)
    for _, item in ipairs(ns.Moments.unavailable()) do
      if item.def.type == "self.petLowHealth" then return true end
    end
    return false
  end
  for _, flavor in ipairs({ "retail", "forever", "era", "mop" }) do
    MOCK.flavor = flavor
    local ns = setup()
    local hidden = flavor == "retail" or flavor == "forever"
    eq(unavailable(ns), hidden, flavor)
    if not hidden then
      local filter = ns.Moments.def("self.petLowHealth").filters[1]
      eq(ns.L(filter.label), "Pet health below (%)", "not the low-mana label")
    end
  end
end)

test("my pet levels up: the same pet a level higher, not a new pet", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.petLevelUp")
  WORLD.pet = { name = "Fang", guid = "Pet-1", level = 10 }
  enter()
  WORLD.pet.level = 11
  fire("UNIT_LEVEL", "pet")
  eq(count(calls, "self.petLevelUp"), 1)
  WORLD.pet = { name = "Claw", guid = "Pet-2", level = 30 }
  fire("UNIT_LEVEL", "pet")
  eq(count(calls, "self.petLevelUp"), 1, "a different pet")
  WORLD.pet = nil
end)

test("a critical hit and an interrupt of my own, read from the combat log", function()
  MOCK.flavor = "era"
  local ns, scene, calls = setup()
  add(ns, scene, "combat.crit")
  add(ns, scene, "combat.interrupt")
  enter()
  local me = WORLD.player.guid
  WORLD.cleu = { 1, "SWING_DAMAGE", false, me, "Tester", 0, 0, "Creature-1", "Wolf", 0, 0, 50, 0, 1, 0, 0, 0, false }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  eq(count(calls, "combat.crit"), 0, "not a critical")
  WORLD.cleu = { 1, "SPELL_DAMAGE", false, me, "Tester", 0, 0, "Creature-1", "Wolf", 0, 0, 133, "Fireball", 4, 500, 0, 4, 0, 0, 0, true }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  local call = last(calls, "combat.crit")
  truthy(call); eq(call.ctx.targetName, "Wolf"); eq(call.ctx.spellName, "Fireball")
  WORLD.cleu = { 1, "SWING_DAMAGE", false, "Player-9", "Other", 0, 0, "Creature-1", "Wolf", 0, 0, 50, 0, 1, 0, 0, 0, true }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  eq(count(calls, "combat.crit"), 1, "someone else's critical")
  WORLD.cleu = { 1, "SPELL_INTERRUPT", false, me, "Tester", 0, 0, "Creature-2", "Cultist", 0, 0, 2139, "Counterspell", 64, 686, "Shadow Bolt", 32 }
  fire("COMBAT_LOG_EVENT_UNFILTERED")
  call = last(calls, "combat.interrupt")
  truthy(call); eq(call.ctx.targetName, "Cultist"); eq(call.ctx.spellName, "Shadow Bolt")
  WORLD.cleu = nil
end)

test("the critical hit and interrupt moments do not exist where the combat log is closed", function()
  MOCK.flavor = "retail"
  local ns = setup()
  local missing = {}
  for _, item in ipairs(ns.Moments.unavailable()) do missing[item.def.type] = true end
  truthy(missing["combat.crit"]); truthy(missing["combat.interrupt"])
end)

-- Threshold moments -----------------------------------------------------------------------------------

test("my gold reaches an amount: fires when money climbs past the filter's gold", function()
  local copper = 50 * 10000
  local ns, scene, calls = setup({ GetMoney = function() return copper end })
  add(ns, scene, "self.goldReached", { gold = 100 })
  enter()
  copper = 90 * 10000
  fire("PLAYER_MONEY")
  local call = last(calls, "self.goldReached")
  eq(call.match({ gold = 100 }), false)
  copper = 120 * 10000
  fire("PLAYER_MONEY")
  call = last(calls, "self.goldReached")
  eq(call.match({ gold = 100 }), true)
  eq(call.match({ gold = 50 }), false)    -- already past 50 before this change
  local n = count(calls, "self.goldReached")
  copper = 110 * 10000                  -- spending money never fires
  fire("PLAYER_MONEY")
  eq(count(calls, "self.goldReached"), n)
  eq(ns.Moments.def("self.goldReached").sentence({ gold = 250 }), "My gold reaches 250")
end)

test("my class power fills up: fires once as combo points reach their most", function()
  local power = { [4] = 0 }
  local ns, scene, calls = setup({
    UnitPower = function(_, index) return power[index] or 0 end,
    UnitPowerMax = function(_, index) return index == 4 and 5 or 0 end,
  })
  add(ns, scene, "self.powerFull")
  enter()
  power[4] = 3
  fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
  eq(count(calls, "self.powerFull"), 0)
  power[4] = 5
  fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
  eq(count(calls, "self.powerFull"), 1)
  fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
  eq(count(calls, "self.powerFull"), 1)   -- still full: no second line
  fire("UNIT_POWER_UPDATE", "player", "MANA")
  eq(count(calls, "self.powerFull"), 1)
  power[4] = 0
  fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
  power[4] = 5
  fire("UNIT_POWER_UPDATE", "player", "COMBO_POINTS")
  eq(count(calls, "self.powerFull"), 2)
end)

test("a buff on me starts or ends: fires by name, never for what was there at login", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.auraGained", { name = "ward" })
  add(ns, scene, "self.auraEnded")
  WORLD.auras = { { name = "Well Fed" } }
  enter()
  fire("UNIT_AURA", "player")
  eq(count(calls, "self.auraGained"), 0)
  WORLD.auras = { { name = "Well Fed" }, { name = "Arcane Ward" } }
  fire("UNIT_AURA", "player")
  local call = last(calls, "self.auraGained")
  eq(call.ctx.buffName, "Arcane Ward")
  eq(call.match({ name = "ward" }), true)
  eq(call.match({ name = "fed" }), false)
  WORLD.auras = { { name = "Arcane Ward" } }
  fire("UNIT_AURA", "player")
  eq(last(calls, "self.auraEnded").ctx.buffName, "Well Fed")
  eq(ns.Moments.def("self.auraGained").sentence({ name = "Ward" }), "I gain Ward")
  WORLD.auras = nil
end)

test("a buff on me ends: many buffs at once get one roll, and a named moment takes its own buff", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.auraEnded")
  local named = add(ns, scene, "self.auraEnded", { name = "ward" })
  WORLD.auras = { { name = "Well Fed" }, { name = "Arcane Ward" }, { name = "Fortitude" }, { name = "Mark" } }
  enter()
  fire("UNIT_AURA", "player")
  WORLD.auras = {}   -- dying: every buff ends at once
  fire("UNIT_AURA", "player")
  eq(count(calls, "self.auraEnded"), 1, "one look, one chance to speak")
  local call = last(calls, "self.auraEnded")
  eq(call.match({}), true)
  eq(call.match({ name = "ward" }), true)
  eq(call.match({ name = "nothing" }), false)
  eq(call.ctx.buffName, "Arcane Ward", "the named moment, tried first, names its own buff")
  local said = sent()
  eq(#said, 1, "one line")
  -- With only the unnamed moment, {buff} is the first that ended, by name.
  ns.Store.deleteMoment(named.id)
  WORLD.auras = { { name = "Well Fed" }, { name = "Mark" } }
  fire("UNIT_AURA", "player")
  advance(600)
  WORLD.auras = {}
  fire("UNIT_AURA", "player")
  eq(last(calls, "self.auraEnded").ctx.buffName, "Mark")
  eq(ns.Moments.def("self.auraEnded").sentence({ name = "Ward" }), "Ward ends on me")
  WORLD.auras = nil
end)

test("a buff on me ends right after a fight whose auras were hidden: heard, not only seeded", function()
  local ns, scene, calls = setup()
  add(ns, scene, "self.auraEnded")
  WORLD.auras = { { name = "Well Fed" } }
  enter()
  WORLD.combat = true
  WORLD.auras = { { name = MOCK.secret() }, { name = "Well Fed" } }   -- the client hides auras in combat
  fire("UNIT_AURA", "player")
  WORLD.combat = false
  WORLD.auras = { { name = "Well Fed" }, { name = "Arcane Ward" } }
  fire("PLAYER_REGEN_ENABLED")
  WORLD.auras = { { name = "Arcane Ward" } }
  fire("UNIT_AURA", "player")
  eq(count(calls, "self.auraEnded"), 1, "the first change after the fight")
  eq(last(calls, "self.auraEnded").ctx.buffName, "Well Fed")
  WORLD.auras = nil
  eq(#printed(), 0)
end)
