-- The quiet-instances setting: where automatic lines are held back, and that manual lines still speak.
local test = guardedTest   -- every test here also fails on an error the guard caught and printed

local function setup()
  local ns = fresh()
  speakAtOnce(ns)   -- lines are sent at once unless a test primes them
  ns.Store.load({}, {}, "Aria-TestRealm")
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello there")
  ns.Moments.define({ type = "t.x", group = "test", family = "spell", label = "T_X",
    available = function() return true end, start = function() end })
  return ns, scene
end

local function add(ns, scene)
  local m = ns.Store.addMoment("t.x", scene.id, nil)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  return m
end

local function inside(kind)
  WORLD.instance = true
  WORLD.instanceType = kind
end

local function outside()
  WORLD.instance = false
end

test("off, the default, lets moments speak in a raid", function()
  local ns, scene = setup()
  add(ns, scene)
  eq(ns.Store.settings().quietInstances, "off")
  inside("raid")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
end)

test("raid quiets moments in a raid, not in a dungeon or outside", function()
  local ns, scene = setup()
  add(ns, scene)
  ns.Store.setQuietInstances("raid")
  inside("raid")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0)
  eq(ns.Log.entries()[1].outcome, "quiet")
  inside("party")   -- a dungeon: whereNow says "dungeon"
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
  advance(3)   -- past the 2 s floor after the line just said (sent() drains, so each eq reads one fire)
  outside()
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
end)

test("raidpvp also quiets battlegrounds and arenas", function()
  local ns, scene = setup()
  add(ns, scene)
  ns.Store.setQuietInstances("raidpvp")
  inside("pvp")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0)
  inside("arena")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0)
  inside("raid")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0)
  inside("party")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
end)

test("all quiets every instance, and the world again speaks", function()
  local ns, scene = setup()
  add(ns, scene)
  ns.Store.setQuietInstances("all")
  inside("party")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0)
  inside("raid")
  ns.Moments.fire("t.x", {})
  eq(#sent(), 0)
  outside()
  ns.Moments.fire("t.x", {})
  eq(#sent(), 1)
end)

test("a line played from the wheel or /mum still speaks when moments are quiet", function()
  local ns, scene = setup()
  add(ns, scene)
  ns.Store.setQuietInstances("all")
  inside("raid")
  local outcome = ns.Speaker.play(scene, {})
  eq(outcome, "said")
  eq(#sent(), 1)
end)

test("mute still wins over quiet, and both are logged as themselves", function()
  local ns, scene = setup()
  add(ns, scene)
  ns.Store.setQuietInstances("all")
  ns.Store.setMuted(true)
  inside("raid")
  ns.Moments.fire("t.x", {})
  eq(ns.Log.entries()[1].outcome, "muted")
end)

test("an unknown saved word is repaired to off, and a chosen word is kept", function()
  local ns = fresh()
  ns.Store.load({ settings = { quietInstances = "sometimes" } }, {}, "Aria-TestRealm")
  eq(ns.Store.settings().quietInstances, "off")
  ns.Store.setQuietInstances("raidpvp")
  eq(ns.Store.settings().quietInstances, "raidpvp")
end)

test("the activity log says quiet in this place", function()
  local ns, scene = setup()
  add(ns, scene)
  ns.Store.setQuietInstances("raid")
  inside("raid")
  ns.Moments.fire("t.x", {})
  eq(ns.Log.describe(ns.Log.entries()[1]), ns.L.LOG_QUIET)
end)

test("a line a moment primed outdoors is dropped on loading into a quiet place", function()
  local ns, scene = setup()
  outdoors(ns)   -- outdoors a triggered line waits for a key press instead of going out
  add(ns, scene)
  ns.Store.setQuietInstances("raid")
  outside()
  ns.Moments.fire("t.x", {})
  eq(ns.Prime.pending(), true, "the moment's line waits for the key outdoors")
  inside("raid")
  fire("PLAYER_ENTERING_WORLD")
  eq(ns.Prime.pending(), false, "loading into the raid drops the moment's line")
end)

test("a line the player played themselves still waits after loading into a quiet place", function()
  local ns, scene = setup()
  outdoors(ns)
  ns.Store.setQuietInstances("all")
  outside()
  local outcome = ns.Speaker.play(scene, {})
  eq(outcome, "primed")
  eq(ns.Prime.pending(), true)
  inside("raid")
  fire("PLAYER_ENTERING_WORLD")
  eq(ns.Prime.pending(), true, "a line the player played is kept")
end)
