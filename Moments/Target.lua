local _, ns = ...

-- Target moments: an NPC targeted, and the first roleplayer met this session (by an emote or words,
-- out in the world and outside my group). Lua 5.1 only.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for a target that was already held when the world was entered.
local Client, Moments = ns.Client, ns.Moments

-- One ticker serves every poll in this file.
local POLL_SECONDS = 0.5
local pollers, ticker = {}, nil
local function poll(fn)
  pollers[#pollers + 1] = ns.Guard.wrap(fn, "Target.poll")
  if not ticker then
    ticker = Client.every(POLL_SECONDS, function()
      for i = 1, #pollers do pollers[i]() end
    end)
  end
end

local function savedMoments()
  if not ns.Store.char() then return {} end
  return ns.Store.voice().moments
end

-- Distance ----------------------------------------------------------------------------------------

-- UnitDistanceSquared answers only for group members. For anyone else (an NPC), CheckInteractDistance
-- brackets the distance coarsely. Neither is ever called in combat. Where the client has neither,
-- the band filters are not offered and read as no limit.
local hasSquared, hasInteract = Client.has("UnitDistanceSquared"), Client.has("CheckInteractDistance")
local bandsAvailable = hasSquared or hasInteract

-- CheckInteractDistance indexes, nearest first, with the yards each reaches.
local INTERACT = { { index = 3, yards = 10 }, { index = 2, yards = 11 }, { index = 4, yards = 28 } }
local MAX_BAND_YARDS = 100

-- The distance to the target as low, high yards (equal when exact), or nil when unknown.
local function rangeToTarget()
  if not bandsAvailable or InCombatLockdown() then return nil end
  if hasSquared then
    local ok, squared, checked = pcall(UnitDistanceSquared, "target")
    -- Both results pass the secret check before either is compared.
    squared = ok and not Client.isSecret(checked) and Client.readNumber(squared)
    if squared and checked == false then squared = nil end
    if squared then
      local yards = math.sqrt(squared)
      return yards, yards
    end
  end
  if not hasInteract then return nil end
  local low = 0
  for i = 1, #INTERACT do
    local bracket = INTERACT[i]
    local ok, near = pcall(CheckInteractDistance, "target", bracket.index)
    if not ok or Client.isSecret(near) then return nil end
    if near then return low, bracket.yards end
    low = bracket.yards
  end
  return low, math.huge
end

local function bandOf(filters)
  if not bandsAvailable or not filters then return 0, 0 end
  return math.max(0, tonumber(filters.minYards) or 0), math.max(0, tonumber(filters.maxYards) or 0)
end

-- target.npc ----------------------------------------------------------------------------------------

local RANKS = {
  elite = { elite = true, worldboss = true, rareelite = true },
  rare = { rare = true, rareelite = true },
  normal = { normal = true, trivial = true, minus = true },
}

-- Whether the target is a critter: a wild battle pet where the client can say, else a creature
-- whose type the client names as the locale's word for a critter. A hidden answer is no critter.
local function isCritter()
  if UnitIsWildBattlePet and Client.readBool(UnitIsWildBattlePet("target")) == true then return true end
  if not UnitCreatureType then return false end
  local kind = Client.readString((UnitCreatureType("target")))
  return kind ~= nil and kind == ns.L.CREATURE_CRITTER
end

-- What the NPC target is, or nil when the target is no NPC (none, a player, or the player's own pet).
local function npcTarget()
  -- Whether it is a player or the pet is read first; a hidden answer is unknown and never fires.
  if not UnitExists("target") or Client.readBool(UnitIsPlayer("target")) ~= false then return nil end
  if UnitExists("pet") and Client.readBool(UnitIsUnit("target", "pet")) ~= false then return nil end
  -- A hidden (secret) name or GUID is unknown: such a target never fires.
  local name, guid = Client.readString((UnitName("target"))), Client.readString(UnitGUID("target"))
  if not name or not guid then return nil end
  return {
    name = name,
    guid = guid,
    classification = Client.readString(UnitClassification("target")) or "normal",
    hostile = Client.readBool(UnitCanAttack("player", "target")) == true,
    dead = Client.readBool(UnitIsDead("target")) == true,
    critter = isCritter(),
  }
end

-- What kind of NPC it is for the kind filter: a corpse first (a dead critter is a corpse), then a
-- critter, then hostile (one the player can attack) or friendly.
local function kindOf(npc)
  if npc.dead then return "dead" end
  if npc.critter then return "critter" end
  return npc.hostile and "hostile" or "friendly"
end

local function fits(filters, npc, distance)
  filters = filters or {}
  local wanted = filters.name
  if type(wanted) == "string" and wanted ~= "" and not npc.name:lower():find(wanted:lower(), 1, true) then return false end
  local rank = RANKS[filters.rank]
  if rank and not rank[npc.classification] then return false end
  local kind = filters.kind
  if type(kind) == "string" and kind ~= "" and kind ~= "any" and kind ~= kindOf(npc) then return false end
  -- The band matches only when the whole known range lies inside it.
  local low, high = bandOf(filters)
  if low > 0 or high > 0 then
    local near, far = distance()
    if not near or (low > 0 and near < low) or (high > 0 and far > high) then return false end
  end
  return true
end

local npcFilters = {
  { key = "name", kind = "text", default = "", label = "FILTER_name" },
  { key = "rank", kind = "choice", default = "any", choices = { "any", "elite", "rare", "normal" }, label = "FILTER_rank" },
  { key = "kind", kind = "choice", default = "any", choices = { "any", "friendly", "hostile", "critter", "dead" }, label = "FILTER_npcKind" },
}
if bandsAvailable then
  npcFilters[#npcFilters + 1] = { key = "minYards", kind = "number", min = 0, max = MAX_BAND_YARDS, default = 0, label = "FILTER_minYards" }
  npcFilters[#npcFilters + 1] = { key = "maxYards", kind = "number", min = 0, max = MAX_BAND_YARDS, default = 0, label = "FILTER_maxYards" }
end

Moments.define({
  type = "target.npc", group = "target", family = "target", label = "MOMENT_target.npc",
  sentence = function(filters)
    local name, rank = Moments.filterText(filters, "name"), Moments.filterChoice(filters, "rank")
    local low, high = Moments.filterNumber(filters, "minYards"), Moments.filterNumber(filters, "maxYards")
    local kind = Moments.filterChoice(filters, "kind")
    local text = ns.L("MOMENT_SENTENCE_target.npc", ns.L("MOMENT_SENTENCE_target.npc_" .. (rank or "any")))
    if kind then text = text .. ns.L("MOMENT_SENTENCE_target.npcKind_" .. kind) end
    if name then text = text .. ns.L("MOMENT_SENTENCE_target.npcCalled", name) end
    if low and low > 0 then text = text .. ns.L("MOMENT_SENTENCE_target.npcMin", low) end
    if high and high > 0 then text = text .. ns.L("MOMENT_SENTENCE_target.npcMax", high) end
    return text
  end,
  bandsAvailable = bandsAvailable, tags = { "npcTarget" },
  -- Read-only: whether the NPC targeted now fits these filters. The wheel asks; nothing is fired.
  holds = function(filters)
    local npc = npcTarget()
    return npc ~= nil and fits(filters, npc, rangeToTarget)
  end,
  filters = npcFilters,
  available = function() return Client.supports("PLAYER_TARGET_CHANGED") and Client.has("UnitClassification") end,
  start = function(fire)
    local approach   -- { guid, fired = { [filters] = true }, silent }: one NPC, from targeting it to losing it
    local known, near, far
    local function yards()
      if not known then known, near, far = true, rangeToTarget() end
      return near, far
    end

    local function look(changed)
      if not changed and approach then
        if approach.silent then return end
        local pending = false
        for _, moment in ipairs(savedMoments()) do
          if moment.type == "target.npc" and moment.enabled and not approach.fired[moment.filters] then
            pending = true
            break
          end
        end
        if not pending then return end
      end
      local npc = npcTarget()
      if not npc then approach = nil return end
      if changed and not Moments.wanted("target.npc") then
        approach = { guid = npc.guid, fired = {}, silent = true }
        return
      end
      if changed or not approach or approach.guid ~= npc.guid then approach = { guid = npc.guid, fired = {} } end
      if approach.silent then return end
      known, near, far = false, nil, nil
      local wanted
      for _, moment in ipairs(savedMoments()) do
        if moment.type == "target.npc" and moment.enabled and not approach.fired[moment.filters] then
          if fits(moment.filters, npc, yards) then
            wanted = wanted or {}
            wanted[moment.filters] = true
          end
        end
      end
      if not wanted then return end
      for filters in pairs(wanted) do approach.fired[filters] = true end
      fire({ targetName = npc.name, targetUnit = "target", tags = { (npc.hostile and not npc.dead) and "hostileTarget" or "friendlyTarget" } },
        function(filters) return wanted[filters] == true end)
    end

    Client.listen("PLAYER_ENTERING_WORLD", function()
      local npc = npcTarget()
      approach = npc and { guid = npc.guid, fired = {}, silent = true } or nil
    end)
    Client.listen("PLAYER_TARGET_CHANGED", function() look(true) end)
    -- The poll reads the target twice a second; with no NPC moment switched on it does nothing.
    poll(function() if Moments.wanted("target.npc") then look(false) end end)
  end,
})

-- target.rpFirst --------------------------------------------------------------------------------------

-- The first roleplayer met this session: a meeting signal (an emote or words between us, as for
-- the social meetings in Core/Memory.lua) with a player whose roleplay profile the client can read
-- through a unit token, once per person per login. Targeting someone is not meeting them. Out in
-- the world and outside my group only, as Memory.meet already holds.
Moments.define({
  type = "target.rpFirst", group = "target", family = "target", label = "MOMENT_target.rpFirst",
  sentence = Moments.plain("MOMENT_SENTENCE_target.rpFirst"), tags = { "friendlyTarget" },
  available = function() return Client.supports("CHAT_MSG_TEXT_EMOTE") and Client.has("UnitIsPlayer") end,
  start = function(fire)
    Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin)
      local char = ns.Store.char()
      if char and isInitialLogin then wipe(char.metRP) end
    end)
    ns.Memory.onSignal(function(bareName, key, unit)
      local char = ns.Store.char()
      if not (char and key and unit) or char.metRP[key] then return end
      if not Moments.wanted("target.rpFirst") then return end
      if not ns.Persona.about(unit) then return end   -- no profile known: maybe next time
      char.metRP[key] = true
      fire({ targetName = bareName, targetUnit = unit, tags = { "friendlyTarget" } })
    end)
  end,
})
