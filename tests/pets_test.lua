-- Pet care and companions (Moments/Life.lua), after Manners: a hunter's pet growing hungry on
-- Classic Era, and a companion pet called out where the pet journal says which.
local test = guardedTest

local function setup(flavor)
  MOCK.flavor = flavor or "retail"
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Tester-TestRealm")
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Pets")
  ns.Store.addLine(scene.id, "Hold on, {pet.name}.")
  local calls, real = {}, ns.Moments.fire
  ns.Moments.fire = function(momentType, ctx, match)
    calls[#calls + 1] = momentType
    return real(momentType, ctx, match)
  end
  return ns, scene, calls
end

local function add(ns, scene, kind)
  local m = ns.Store.addMoment(kind, scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
end

local function count(calls, kind)
  local n = 0
  for _, c in ipairs(calls) do if c == kind then n = n + 1 end end
  return n
end

test("a hunter's pet falling from happy to content, then unhappy, fires each step", function()
  local ns, scene, calls = setup("era")
  WORLD.petHappiness = 3
  WORLD.pet = { name = "Rex", guid = "Pet-0-1" }
  add(ns, scene, "self.petHungry")
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(6)
  WORLD.petHappiness = 2
  fire("UNIT_HAPPINESS", "pet")
  eq(count(calls, "self.petHungry"), 1)
  WORLD.petHappiness = 3
  fire("UNIT_HAPPINESS", "pet")
  eq(count(calls, "self.petHungry"), 1, "cheering up is not hunger")
  WORLD.petHappiness = 1
  fire("UNIT_HAPPINESS", "pet")
  eq(count(calls, "self.petHungry"), 2)
end)

test("the hungry pet moment is not offered where pets have no happiness", function()
  local ns = setup("retail")
  local found = false
  for _, def in ipairs(ns.Moments.types()) do if def.type == "self.petHungry" then found = true end end
  eq(found, false)
end)

test("a companion called out fires once, and the same one again does not", function()
  local ns, scene, calls = setup("retail")
  add(ns, scene, "self.companionOut")
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(6)
  WORLD.companion = { guid = "BattlePet-0-1", name = "Whiskers" }
  fire("COMPANION_UPDATE", "CRITTER")
  eq(count(calls, "self.companionOut"), 1)
  fire("COMPANION_UPDATE", "CRITTER")
  eq(count(calls, "self.companionOut"), 1)
  -- Put away for a mount, then back: the same companion.
  WORLD.companion = nil
  fire("COMPANION_UPDATE", "CRITTER")
  WORLD.companion = { guid = "BattlePet-0-1", name = "Whiskers" }
  fire("COMPANION_UPDATE", "CRITTER")
  fire("PLAYER_ENTERING_WORLD", false, false)
  fire("COMPANION_UPDATE", "CRITTER")
  eq(count(calls, "self.companionOut"), 1, "back after a mount or a loading screen")
  WORLD.companion = { guid = "BattlePet-0-2", name = "Whiskers" }
  fire("COMPANION_UPDATE", "CRITTER")
  eq(count(calls, "self.companionOut"), 2)
end)
