-- Goals (Core/Achievements.lua): deeds and who they were for, goals, points and ranks, the weekly
-- goals and their streak, and the plays and showings that count.
local test = guardedTest

local function loaded()
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Tester-TestRealm")
  ns.Bus.emit("addon.loaded")
  fire("PLAYER_ENTERING_WORLD", false, false)
  return ns
end

test("a goal of people counts each person once", function()
  local ns = loaded()
  local A = ns.Achievements
  for _ = 1, 12 do ns.Bus.emit("favour.gift", { name = "Bob" }) end
  eq(A.count("received"), 1, "Bob's buffs all day are one person")
  for i = 1, 9 do ns.Bus.emit("favour.gift", { name = "Friend" .. i }) end
  eq(A.count("received"), 10)
  truthy(A.reached("liked10"))
  ns.Bus.emit("favour.cured", "Ann-TestRealm", "Cleanse")
  ns.Bus.emit("favour.cured", "Ann-TestRealm", "Cleanse")
  eq(A.count("cured"), 1)
end)

test("a deed counted by times counts every time", function()
  local ns = loaded()
  local A = ns.Achievements
  for _ = 1, 5 do ns.Bus.emit("favour.asked", "Bob-TestRealm") end
  eq(A.count("asked"), 5)
  truthy(A.reached("asked5"))
  printed()
  ns.Bus.emit("favour.asked", "Bob-TestRealm")
  eq(#printed(), 0, "a goal reached prints once")
end)

test("this week counts a person again who was counted in an earlier week", function()
  local ns = loaded()
  local A = ns.Achievements
  ns.Bus.emit("favour.returned", "Bob-TestRealm")
  local week = A.weekNumber()
  A.weekNumber = function() return week + 1 end
  ns.Bus.emit("favour.returned", "Bob-TestRealm")
  eq(A.weekCount("returned"), 1, "Bob counts this week")
  eq(A.count("returned"), 1, "but once ever")
end)

test("the ranks follow the points, and the first rank is where every character starts", function()
  local ns = loaded()
  local A = ns.Achievements
  eq(A.rank(0), 1)
  eq(A.rank(29), 1)
  eq(A.rank(30), 2)
  eq(A.rank(10000), #A.RANKS)
  for i = 1, #A.RANKS do truthy(ns.L["RANK_" .. i]) end
  for _, goal in ipairs(A.GOALS) do truthy(ns.L["GOAL_" .. goal.key], goal.key) end
  for _, goal in ipairs(A.WEEKLY) do truthy(ns.L["GOAL_" .. goal.key], goal.key) end
end)

test("a play counts when it is played to its end, not when it is stopped early", function()
  local ns = loaded()
  local id = assert(ns.Store.savePlay(nil, "Short", ns.Play.parse("ROMEO: One.\nJULIET: Two.")))
  -- Stopped at the first line.
  truthy(ns.Stage.direct(id))
  ns.Stage.start()
  ns.Stage.finish()
  eq(ns.Achievements.count("plays"), 0)
  ns.Stage.leave()
  -- Played through.
  truthy(ns.Stage.direct(id))
  ns.Stage.start()
  ns.Prime.flush()
  ns.Prime.flush()
  eq(ns.Stage.current().state, "ended")
  eq(ns.Achievements.count("plays"), 1)
  ns.Stage.start()
  ns.Stage.finish()
  eq(ns.Achievements.count("plays"), 1, "a stopped replay is not a second completion")
end)

test("a showing put on the calendar counts", function()
  local ns = loaded()
  ns.Bus.emit("showing.added", 1)
  eq(ns.Achievements.count("scheduled"), 1)
  truthy(ns.Achievements.reached("season1"))
end)

test("saved deeds, people and goals are repaired", function()
  local ns = fresh()
  local char = { deeds = { returned = 2, bad = "x" }, goals = { kind1 = true, nope = 1 },
    people = { returned = { ["Bob-TestRealm"] = true, [5] = true }, broken = 3 } }
  ns.Store.load({}, char, "Tester-TestRealm")
  eq(char.deeds.bad, nil)
  eq(char.goals.nope, nil)
  eq(char.people.broken, nil)
  truthy(char.people.returned["Bob-TestRealm"])
  eq(char.people.returned[5], nil)
end)

test("a damaged weekly record keeps valid progress and can count new deeds", function()
  local ns = fresh()
  local A = ns.Achievements
  local week = { number = A.weekNumber(), counts = { plays = 2, asked = "bad", cured = -1 },
    people = { received = { Bob = true } }, done = "false", streak = {} }
  ns.Store.load({}, { week = week }, "Tester-TestRealm")
  A.add("asked")
  eq(A.weekCount("asked"), 1)
  eq(A.weekCount("plays"), 2)
  eq(A.weekCount("cured"), 0)
  eq(A.streak(), 0)
  truthy(week.people.received.Bob)
end)

test("streak includes the completed current week and handles a missing deed counter safely", function()
  local ns = loaded()
  local A = ns.Achievements
  eq(A.streak(), 0)
  for _, goal in ipairs(A.weekly()) do
    for i = 1, goal.count do A.add(goal.deed, "Person" .. i .. "-TestRealm") end
  end
  truthy(A.weekDone())
  eq(A.streak(), 1, "completed week counts in streak straight away")
  -- A character who already recorded Bob in people but had their deed count dropped still does not error.
  local c = ns.Store.char()
  c.deeds.returned = nil
  c.people.returned = { ["Bob-TestRealm"] = true }
  local w = A.weekNumber()
  A.weekNumber = function() return w + 1 end
  A.add("returned", "Bob-TestRealm")
  eq(A.weekCount("returned"), 1)
end)
