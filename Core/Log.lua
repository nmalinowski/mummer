local _, ns = ...

-- Activity ring buffer: the newest 200 entries. Lua 5.1 only.
local Log = {}

local MAX = 200
local ring, head, size = {}, 0, 0   -- ring[head] is the newest entry; size entries are kept

-- Outcomes that can repeat on every event (a cooldown in a raid); a run of the same one for the
-- same moment is kept as one entry with a count.
local COLLAPSE = { muted = true, ooc = true, paused = true, cooldown = true, global = true, chatter = true, locked = true,
                   noscene = true }

-- The name of the moment an entry is about, or nil when its type has none.
local function momentName(e)
  if e.type == nil then return nil end
  return rawget(ns.L, "MOMENT_" .. tostring(e.type))
end

local ARGS = {
  said = function(e, scene) return scene, tostring(e.text or "") end,
  chance = function(e, scene) return scene, math.floor(tonumber(e.roll) or 0), math.floor(tonumber(e.chance) or 0) end,
  chatter = function(e) return math.ceil(tonumber(e.wait) or 0) end,
  cooldown = function(e, scene) return scene, math.ceil(tonumber(e.wait) or 0) end,
  global = function(e) return math.ceil(tonumber(e.wait) or 0) end,
  primed = function(_, scene) return scene end, expired = function(_, scene) return scene end,
  disabled = function(_, scene) return scene end, nolines = function(_, scene) return scene end,
  muted = function() end, ooc = function() end, paused = function() end,
  noscene = function(e) return momentName(e) end, settling = function() end, nogroup = function(_, scene) return scene end,
  nopet = function(_, scene) return scene end,
  locked = function(_, scene) return scene end, blocked = function(_, scene) return scene end,
}

local function at(age) return ring[(head - age - 1) % MAX + 1] end   -- age 0 is the newest

function Log.add(entry)
  entry.at = entry.at or GetTime()
  entry.wall = entry.wall or time()
  local last = size > 0 and ring[head]
  if last and COLLAPSE[entry.outcome] and last.outcome == entry.outcome and last.momentId == entry.momentId then
    last.count = (last.count or 1) + 1
    last.at, last.wall, last.wait = entry.at, entry.wall, entry.wait
    ns.Bus.emit("log.added", last)
    return last
  end
  head = head % MAX + 1
  ring[head] = entry
  if size < MAX then size = size + 1 end
  ns.Bus.emit("log.added", entry)
  return entry
end

-- Newest first.
function Log.entries()
  local out = {}
  for age = 0, size - 1 do out[age + 1] = at(age) end
  return out
end

-- Call fn(entry) for each entry, newest first, until fn returns true. Nothing is copied.
function Log.newest(fn)
  for age = 0, size - 1 do
    if fn(at(age)) then return end
  end
end

-- Forget every entry. Announces log.cleared.
function Log.clear()
  ring, head, size = {}, 0, 0
  ns.Bus.emit("log.cleared")
end

function Log.latestFor(sceneId)
  for age = 0, size - 1 do
    local entry = at(age)
    if entry.sceneId == sceneId then return entry end
  end
  return nil
end

-- What an entry says happened. count, when given, is used in place of the entry's own (1 or 0 for
-- no "(n times)"), so a caller that shows the count apart need not copy the entry.
function Log.describe(entry, count)
  local outcome = tostring(entry.outcome or "")
  local scene = ns.Store.scene(entry.sceneId)
  local name = scene and scene.name or ns.L("LOG_SCENE_UNKNOWN")
  local args = ARGS[outcome]
  if not args then return ns.L("LOG_UNKNOWN", outcome) end
  local text
  if outcome == "noscene" and not momentName(entry) then
    text = ns.L("LOG_NOSCENE_ANY")   -- no moment to name: an older entry, or a type this version lacks
  elseif outcome == "chatter" and tonumber(entry.wait) == nil then
    text = ns.L("LOG_CHATTER_NEVER")   -- no wait: the budget earns nothing (Custom at 0)
  else
    text = ns.L("LOG_" .. outcome:upper(), args(entry, name))
  end
  count = tonumber(count == nil and entry.count or count)
  if count and count > 1 then text = text .. ns.L("LOG_COUNT", count) end
  return text
end

ns.Log = Log
