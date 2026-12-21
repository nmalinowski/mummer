-- Goals (Core/Achievements.lua) and Manners when it is installed (Integrations/Manners.lua).
local test = guardedTest

local function mannersAddon()
  local callbacks, opened = {}, {}
  MannersAPI = {
    RegisterCallback = function(_, event, fn, owner) callbacks[event] = { fn = fn, owner = owner } return true end,
    IsModuleEnabled = function(_, id) return id == "services" end,
    OpenLedger = function() opened[#opened + 1] = true return true end,
  }
  C_AddOns.IsAddOnLoaded = function(name) return name == "Manners" end
  return function(event, ...) local c = callbacks[event]; c.fn(c.owner, ...) end, opened
end

local function loaded(withManners, before)
  local ns = fresh()
  if before then before() end
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Tester-TestRealm")
  ns.Bus.emit("addon.loaded")
  local fireManners, opened
  if withManners then fireManners, opened = mannersAddon() end
  fire("PLAYER_LOGIN")
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(6)
  return ns, fireManners, opened
end

local function done()
  MannersAPI = nil
  C_AddOns.IsAddOnLoaded = nil
end

test("a deed counts toward its goals, a goal reached prints once, and points give a rank", function()
  local ns = loaded()
  local A = ns.Achievements
  printed()
  ns.Bus.emit("favour.returned", "Bob-TestRealm")
  eq(A.count("returned"), 1)
  truthy(A.reached("kind1"))
  eq(printed()[1], ns.L("GOAL_REACHED", ns.L.GOAL_kind1, 1))
  eq(A.points(), 10)
  eq(A.rankName(), ns.L.RANK_1)
  for _ = 1, 9 do ns.Bus.emit("favour.returned", "Bob-TestRealm") end
  truthy(A.reached("kind10"))
  eq(A.points(), 35)
  eq(A.rankName(), ns.L.RANK_2)
  truthy(table.concat(printed(), "\n"):find(ns.L("GOAL_RANK", ns.L.RANK_2), 1, true))
end)

test("the three weekly goals change on Monday, and a week with all three done keeps the streak", function()
  local ns = loaded()
  local A = ns.Achievements
  local goals = A.weekly()
  eq(#goals, 3)
  for _, goal in ipairs(goals) do
    for _ = 1, goal.count do A.add(goal.deed) end
  end
  truthy(A.weekDone())
  local week = A.weekNumber()
  eq(A.weekNumber(345600), 0, "the first Monday after 1970 starts week 0")
  eq(A.weekNumber(345600 + 604799), 0)
  eq(A.weekNumber(345600 + 604800), 1)
  A.weekNumber = function() return week + 1 end
  local next = A.weekly()
  truthy(next[1].key ~= goals[1].key, "a new week, new goals")
  eq(A.streak(), 1)
  eq(A.weekDone(), false)
  A.weekNumber = function() return week + 3 end
  eq(A.streak(), 0, "a week missed starts again")
end)

test("plays finished and plays scheduled count", function()
  local ns = loaded()
  ns.Bus.emit("stage.changed", "ended")
  ns.Bus.emit("showing.added", 1)
  eq(ns.Achievements.count("plays"), 1)
  eq(ns.Achievements.count("scheduled"), 1)
end)

test("the Goals page shows this week, every goal and the rank", function()
  local ns = loaded()
  ns.Bus.emit("favour.returned", "Bob-TestRealm")
  ns.Window.open("favours")
  ns.FavoursView.page("goals")
  truthy(findText(ns.FavoursView.frame, ns.L("GOAL_SUMMARY", ns.L.RANK_1, 10)))
  local items = ns.FavoursView.goalItems()
  eq(#items, 2 + 3 + #ns.Achievements.GOALS)
  local first
  for _, item in ipairs(items) do if item.goal and item.goal.key == "kind1" then first = item end end
  eq(ns.FavoursView.goalSide(first), ns.L.GOAL_DONE)
end)

test("with Manners on, Mummer's card stays off and Manners' favours speak and count", function()
  local ns, fireManners, opened = loaded(true)
  truthy(ns.Manners.present())
  truthy(ns.Manners.handlesServices())
  eq(ns.Favours.enabled(), false)
  local scene = ns.Store.addScene("Back")
  ns.Store.addLine(scene.id, "For you, {target.name}.")
  local m = ns.Store.addMoment("social.buffedBack", scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  sent()
  fireManners("Favour.Settled", "Bob", { at = 1 }, nil, 1459)
  eq(sent()[1].text, "For you, Bob.")
  eq(ns.Achievements.count("returned"), 1)
  fireManners("Favour.Settled", "Ann", nil, nil, 1459)
  eq(ns.Achievements.count("returned"), 1, "a buff given first is no favour returned")
  fireManners("Favour.Received", { name = "Bob" })
  eq(ns.Achievements.count("received"), 1)
  fireManners("Ask.Sent", "Bob")
  eq(ns.Achievements.count("asked"), 1)
  ns.Window.open("favours")
  truthy(ns.FavoursView.manners.frame:IsShown())
  click(ns.FavoursView.mannersLedger.frame)
  eq(#opened, 1)
  done()
end)

test("Manners installed but not enabled changes nothing", function()
  local ns = loaded(false, function()
    MannersAPI = { RegisterCallback = function() error("not this") end }
    C_AddOns.IsAddOnLoaded = function() return false end
  end)
  eq(ns.Manners.present(), false)
  eq(ns.Favours.enabled(), true)
  done()
end)
