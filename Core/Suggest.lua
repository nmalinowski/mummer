local _, ns = ...

-- Wheel suggestions: which slot of a page suits the moment the player is in. Pure scoring, read-only
-- and cheap enough for every wheel open and a 0.2 second refresh; it sends nothing. Lua 5.1 only.
local Suggest = {}

local HOLDS_POINTS = 3   -- a moment whose condition holds now counts as much as three matching tags
local WHEEL_SLOTS = 8

local function call(name, ...)
  local fn = _G[name]
  if type(fn) ~= "function" then return nil end
  local ok, value = pcall(fn, ...)
  if ok then return ns.Client.readable(value) end   -- a hidden value reads as nil, "no"
end

-- The tags that describe the player's situation now, as a set.
function Suggest.context()
  local state = {}
  if call("UnitAffectingCombat", "player") then state.combat = true end
  if call("IsResting") then state.rest = true end
  if call("IsInGroup") then state.grouped = true end
  if call("IsMounted") then state.mounted = true end
  if call("UnitIsDead", "player") or call("UnitIsGhost", "player") then state.dead = true end
  if call("UnitExists", "target") then
    if call("UnitCanAttack", "player", "target") then state.hostileTarget = true else state.friendlyTarget = true end
    if call("UnitIsPlayer", "target") then
      if not call("UnitIsUnit", "target", "player") then state.playerTarget = true end
    elseif not (call("UnitExists", "pet") and call("UnitIsUnit", "target", "pet")) then
      state.npcTarget = true
    end
  end
  return state
end

-- The scene's own tags plus those of the defs of its enabled moments, as a set (filled into `into`
-- when one is given, so a ranking can reuse a single table).
function Suggest.sceneTags(scene, into)
  local set = into or {}
  for _, tag in ipairs(scene.tags or {}) do set[tag] = true end
  for _, moment in ipairs(ns.Store.voice().moments) do
    if moment.sceneId == scene.id and moment.enabled then
      local def = ns.Moments.def(moment.type)
      if def and def.tags then
        for _, tag in ipairs(def.tags) do set[tag] = true end
      end
    end
  end
  return set
end

-- The best and second best slot indexes on a page (an index or the page table); nil where nothing scores.
function Suggest.rank(page)
  if type(page) == "number" then page = ns.Store.voice().wheel.pages[page] end
  if type(page) ~= "table" then return nil, nil end
  local scenes, pointsById, tagsById
  for index = 1, WHEEL_SLOTS do
    local slot = page[index]
    local scene = slot and slot.kind == "scene" and ns.Store.scene(slot.id)
    if scene and scene.enabled then
      if not scenes then scenes, pointsById, tagsById = {}, {}, {} end
      scenes[index] = scene
      if not tagsById[scene.id] then
        local set = {}
        for _, tag in ipairs(scene.tags or {}) do set[tag] = true end
        tagsById[scene.id] = set
        pointsById[scene.id] = 0
      end
    end
  end
  if not scenes then return nil, nil end
  local state = Suggest.context()
  state.tags = state   -- what a def's holds(filters, state) reads: state.tags.combat, or the flag itself
  for _, moment in ipairs(ns.Store.voice().moments) do
    local set = moment.enabled and tagsById[moment.sceneId]
    if set then
      local def = ns.Moments.def(moment.type)
      if def then
        if def.holds then
          local ok, holds = pcall(def.holds, moment.filters, state)
          if ok and holds then pointsById[moment.sceneId] = pointsById[moment.sceneId] + HOLDS_POINTS end
        end
        if def.tags then
          for _, tag in ipairs(def.tags) do set[tag] = true end
        end
      end
    end
  end
  local best, second, bestScore, secondScore = nil, nil, 0, 0
  for index = 1, WHEEL_SLOTS do
    local scene = scenes[index]
    if scene then
      local tags = tagsById[scene.id]
      local points = pointsById[scene.id]
      for tag in pairs(tags) do
        if tag ~= "tags" and state[tag] then points = points + 1 end
      end
      if state.combat and tags.combat then points = points * 2 end
      if points > bestScore then
        second, secondScore = best, bestScore
        best, bestScore = index, points
      elseif points > secondScore then
        second, secondScore = index, points
      end
    end
  end
  return best, second
end

-- The slot a center release plays: the best one, or nil.
function Suggest.centre(page)
  if type(page) == "number" then page = ns.Store.voice().wheel.pages[page] end
  local best = Suggest.rank(page)
  return best and page[best] or nil
end

ns.Suggest = Suggest
