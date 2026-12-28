local _, ns = ...

-- A shuffle bag per scene: every enabled line plays once before any plays again,
-- and a refill never opens with the line that just played. Run-time only. Lua 5.1 only.
local Rotation = {}

ns.random = ns.random or function(n) return math.random(n) end

local bags = {}   -- [sceneId] = { queue = { Line, ... }, pos = 1 }
local lasts = {}  -- [sceneId] = id of the line played last; survives edits, not voice switches

local function bagFor(sceneId)
  local bag = bags[sceneId]
  if not bag then bag = { queue = {}, pos = 1 }; bags[sceneId] = bag end
  return bag
end

local function refill(bag, scene)
  local queue = {}
  for _, line in ipairs(scene.lines) do
    if line.enabled then queue[#queue + 1] = line end
  end
  for i = #queue, 2, -1 do
    local j = ns.random(i)
    queue[i], queue[j] = queue[j], queue[i]
  end
  if #queue > 1 and lasts[scene.id] and queue[1].id == lasts[scene.id] then
    local j = 1 + ns.random(#queue - 1)   -- a random later position
    queue[1], queue[j] = queue[j], queue[1]
  end
  bag.queue, bag.pos = queue, 1
end

-- The line the bag holds next, filling it first when empty. Does not consume.
local function head(bag, scene)
  if bag.pos > #bag.queue then refill(bag, scene) end
  return bag.queue[bag.pos]
end

function Rotation.peek(scene, accept)
  if not scene then return nil end
  local bag = bagFor(scene.id)
  local first = head(bag, scene)
  if not accept then return first end
  -- Sample the rest of this bag, then the earlier lines if playback would need a refill.
  -- Rehearsal never consumes a refusal or reshuffles the player's remaining lines.
  for offset = 0, #bag.queue - 1 do
    local line = bag.queue[(bag.pos - 1 + offset) % #bag.queue + 1]
    if accept(line) then return line end
  end
end

-- accept(line) -> boolean lets the caller refuse a line; refused lines are consumed.
-- Gives up only once every enabled line has been refused in this call.
function Rotation.next(scene, accept)
  if not scene then return nil end
  local bag = bagFor(scene.id)
  local enabled = 0
  for _, line in ipairs(scene.lines) do
    if line.enabled then enabled = enabled + 1 end
  end
  local refused, refusedCount, deferred = {}, 0, {}
  -- Draws can straddle a refill, so allow up to two bags' worth before giving up.
  for _ = 1, enabled * 2 do
    local line = head(bag, scene)
    if not line then return nil end
    -- The line said last can head a fresh bag when a refused line ended the old one: it moves
    -- further down this bag, once, so another line that fits is said first.
    if line.id == lasts[scene.id] and not deferred[line.id] and bag.pos < #bag.queue then
      deferred[line.id] = true
      local j = bag.pos + ns.random(#bag.queue - bag.pos)
      bag.queue[bag.pos], bag.queue[j] = bag.queue[j], bag.queue[bag.pos]
      line = bag.queue[bag.pos]
    end
    bag.pos = bag.pos + 1
    if not accept or accept(line) then
      lasts[scene.id] = line.id   -- the line said, not one refused on the way to it
      return line
    end
    if not refused[line.id] then
      refused[line.id] = true
      refusedCount = refusedCount + 1
      if refusedCount >= enabled then return nil end
    end
  end
  return nil
end

-- Drops the scene's bag; the last line played is remembered so an edit cannot cause a repeat.
function Rotation.reset(sceneId)
  bags[sceneId] = nil
end

-- A scene's bag goes when its lines or the scene change. Every bag starts afresh when another voice
-- becomes active. A voice edit (its dialect, its words, a rename, a pack imported into it) keeps
-- them: an imported scene has a new id and so a bag of its own, and forgetting the line just said
-- would let it come straight round again.
ns.Bus.on("store.changed", function(what, _, id)
  if what == "lines" or what == "scene" then
    bags[id] = nil
  elseif what == "active" then
    bags, lasts = {}, {}
  end
end)

ns.Rotation = Rotation
