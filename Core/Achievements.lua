local _, ns = ...

-- Goals, after Manners' achievements (Manners by Sacha, MIT license): counts of what this
-- character did (deeds), goals that each want a count of one deed, points for every goal reached
-- and a rank from the points, and three weekly goals that change every Monday. Reaching a goal
-- prints one line. Deeds come from the favors (Core/Favours.lua) and the plays (Core/Stage.lua).
-- A deed done for or by a person (a buff back, a buff, a cure) counts each person once, so "10
-- people" means ten people. A play counts once it was played to its end.
-- Saved per character: charDb.deeds[deed] = count, charDb.people[deed][name] = true, charDb.goals[key]
-- = true, charDb.week = { number, counts, people, done, streak }. Lua 5.1 only.
local Achievements = {}
local L = ns.L

Achievements.DEEDS = { "returned", "received", "raised", "cured", "asked", "plays", "scheduled" }

-- The deeds that count people, not times.
local PEOPLE = { returned = true, received = true, cured = true }
local MAX_PEOPLE = 250   -- names kept for a deed; past the biggest goal, every one just counts

-- Each goal: its key, the deed it counts, how many, and its points. Its name is GOAL_<key>.
Achievements.GOALS = {
  { key = "kind1", deed = "returned", count = 1, points = 10 },
  { key = "kind10", deed = "returned", count = 10, points = 25 },
  { key = "kind50", deed = "returned", count = 50, points = 50 },
  { key = "kind200", deed = "returned", count = 200, points = 100 },
  { key = "liked10", deed = "received", count = 10, points = 10 },
  { key = "liked100", deed = "received", count = 100, points = 50 },
  { key = "raised1", deed = "raised", count = 1, points = 10 },
  { key = "cured5", deed = "cured", count = 5, points = 25 },
  { key = "asked5", deed = "asked", count = 5, points = 10 },
  { key = "plays1", deed = "plays", count = 1, points = 25 },
  { key = "plays10", deed = "plays", count = 10, points = 50 },
  { key = "plays50", deed = "plays", count = 50, points = 100 },
  { key = "season1", deed = "scheduled", count = 1, points = 10 },
  { key = "season10", deed = "scheduled", count = 10, points = 50 },
}

-- The ranks, by the points they start at. Each is named RANK_<n>.
Achievements.RANKS = { 0, 30, 80, 150, 300, 500 }

-- The weekly goals are three from this list, chosen by the week's number.
Achievements.WEEKLY = {
  { key = "w_returned", deed = "returned", count = 5 },
  { key = "w_received", deed = "received", count = 10 },
  { key = "w_plays", deed = "plays", count = 1 },
  { key = "w_asked", deed = "asked", count = 2 },
  { key = "w_scheduled", deed = "scheduled", count = 1 },
  { key = "w_thanked", deed = "raised", count = 1 },
  { key = "w_cured", deed = "cured", count = 2 },
}

local WEEK_SECONDS = 604800
local MONDAY = 345600   -- the first Monday after the epoch (a Thursday), in seconds

local function char() return ns.Store.char() end

-- This week's number, counting Mondays (UTC) since 1970.
function Achievements.weekNumber(at)
  return math.floor(((at or time()) - MONDAY) / WEEK_SECONDS)
end

-- This week's three goals.
function Achievements.weekly()
  local n, list = Achievements.weekNumber(), Achievements.WEEKLY
  local out = {}
  for i = 0, 2 do out[#out + 1] = list[(n * 3 + i) % #list + 1] end
  return out
end

-- The week record, started afresh on a new week: a week with all three done keeps the streak.
local function week()
  local c = char()
  local n = Achievements.weekNumber()
  local w = c.week
  if w and w.number == n then return w end
  local streak = 0
  if w and w.number == n - 1 and w.done then streak = (w.streak or 0) + 1 end
  c.week = { number = n, counts = {}, people = {}, done = false, streak = streak }
  return c.week
end

function Achievements.count(deed) return char().deeds[deed] or 0 end
function Achievements.weekCount(deed) return week().counts[deed] or 0 end
function Achievements.reached(key) return char().goals[key] == true end
function Achievements.streak()
  local w = week()
  return (w.streak or 0) + (w.done and 1 or 0)
end
function Achievements.weekDone() return week().done == true end

function Achievements.points()
  local total = 0
  for _, goal in ipairs(Achievements.GOALS) do
    if Achievements.reached(goal.key) then total = total + goal.points end
  end
  return total
end

-- The rank's number (1 is the first) for these points, or for this character's.
function Achievements.rank(points)
  points = points or Achievements.points()
  local rank = 1
  for i, from in ipairs(Achievements.RANKS) do if points >= from then rank = i end end
  return rank
end

function Achievements.rankName(rank) return L["RANK_" .. (rank or Achievements.rank())] end

local function reach(goal)
  local before = Achievements.rank()
  char().goals[goal.key] = true
  print(L("GOAL_REACHED", L["GOAL_" .. goal.key], goal.count))
  local after = Achievements.rank()
  if after > before then print(L("GOAL_RANK", Achievements.rankName(after))) end
end

local function weekDone(w)
  for _, goal in ipairs(Achievements.weekly()) do
    if (w.counts[goal.deed] or 0) < goal.count then return false end
  end
  return true
end

-- Whether who is new for this deed in record (keeping them when they are). Times, not people, for
-- a deed that counts times or a person not named.
local function firstTime(record, deed, who)
  if not (PEOPLE[deed] and type(who) == "string" and who ~= "") then return true end
  record.people = record.people or {}
  local seen = record.people[deed] or {}
  record.people[deed] = seen
  if seen[who] then return false end
  local count = 0
  for _ in pairs(seen) do count = count + 1 if count >= MAX_PEOPLE then return true end end
  seen[who] = true
  return true
end

-- Count one deed (by or for who, a full name, where it counts people), and reach any goal it
-- completes.
function Achievements.add(deed, who)
  local c = char()
  if not c then return end
  local w = week()
  local new, newThisWeek = firstTime(c, deed, who), firstTime(w, deed, who)
  if not (new or newThisWeek) then return end
  if new then c.deeds[deed] = (c.deeds[deed] or 0) + 1 end
  if newThisWeek then w.counts[deed] = (w.counts[deed] or 0) + 1 end
  if not w.done and weekDone(w) then
    w.done = true
    print(L("GOAL_WEEK_DONE", (w.streak or 0) + 1))
  end
  if new then
    local total = c.deeds[deed] or 0
    for _, goal in ipairs(Achievements.GOALS) do
      if goal.deed == deed and not Achievements.reached(goal.key) and total >= goal.count then reach(goal) end
    end
  end
  ns.Bus.emit("goals.changed", deed)
end

local function fullName(name) return type(name) == "string" and ns.Comm.fullName(name) or nil end

ns.Bus.on("favour.returned", function(name) Achievements.add("returned", fullName(name)) end)
-- With Manners on, its own ears count the buffs you get (Integrations/Manners.lua).
ns.Bus.on("favour.gift", function(info)
  if ns.Manners and ns.Manners.present() then return end
  if type(info) == "table" and info.name then Achievements.add("received", fullName(info.name)) end
end)
ns.Bus.on("favour.raised", function() Achievements.add("raised") end)
ns.Bus.on("favour.cured", function(name) Achievements.add("cured", fullName(name)) end)
ns.Bus.on("favour.asked", function() Achievements.add("asked") end)
-- A play stopped early is no play finished.
ns.Bus.on("stage.changed", function(what)
  if what ~= "ended" then return end
  local session = ns.Stage and ns.Stage.current()
  if session and session.reachedEnd then Achievements.add("plays") end
end)
ns.Bus.on("showing.added", function() Achievements.add("scheduled") end)

ns.Achievements = Achievements
