local _, ns = ...

-- Activity ring buffer: the newest 200 entries. Lua 5.1 only.
local Log = {}

local MAX = 200
local list = {}   -- oldest first

local ARGS = {
  said = function(e, scene) return scene, e.text or "" end,
  chance = function(e, scene) return scene, e.roll or 0, e.chance or 0 end,
  cooldown = function(e, scene) return scene, math.ceil(e.wait or 0) end,
  global = function(e) return math.ceil(e.wait or 0) end,
  muted = function() end, ooc = function() end, paused = function() end,
  noscene = function() end, settling = function() end,
}

function Log.add(entry)
  entry.at = entry.at or GetTime()
  entry.wall = entry.wall or time()
  list[#list + 1] = entry
  if #list > MAX then table.remove(list, 1) end
  ns.Bus.emit("log.added", entry)
  return entry
end

-- Newest first.
function Log.entries()
  local out = {}
  for i = #list, 1, -1 do out[#out + 1] = list[i] end
  return out
end

function Log.latestFor(sceneId)
  for i = #list, 1, -1 do
    if list[i].sceneId == sceneId then return list[i] end
  end
  return nil
end

function Log.describe(entry)
  local outcome = tostring(entry.outcome or "")
  local scene = ns.Store.scene(entry.sceneId)
  local name = scene and scene.name or ""
  local args = ARGS[outcome]
  if args then return ns.L("LOG_" .. outcome:upper(), args(entry, name)) end
  return ns.L("LOG_" .. outcome:upper(), name)
end

ns.Log = Log
