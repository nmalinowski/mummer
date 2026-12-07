local _, ns = ...

-- Target moments: an NPC targeted, and the first roleplayer met this session. Lua 5.1 only.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for a target that was already held when the world was entered.
local Client, Moments = ns.Client, ns.Moments

-- One 0.5 second ticker serves every poll in this file.
local pollers, ticker = {}, nil
local function poll(fn)
  pollers[#pollers + 1] = ns.Guard.wrap(fn, "Target.poll")
  if not ticker then
    ticker = Client.every(0.5, function()
      for i = 1, #pollers do pollers[i]() end
    end)
  end
end

local function savedMoments()
  if not ns.Store.char() then return {} end
  return ns.Store.voice().moments
end

local function bare(name)
  if type(name) ~= "string" then return nil end
  return (name:gsub("%-.*$", ""))
end

-- Distance ----------------------------------------------------------------------------------------

-- Bands need a range API that works out of combat. Only UnitDistanceSquared is used; where it is
-- missing the band filters are not offered and read as no limit.
local bandsAvailable = Client.has("UnitDistanceSquared")

-- Yards to the target, or nil when unknown. The range API is never called in combat.
local function yardsToTarget()
  if not bandsAvailable or InCombatLockdown() then return nil end
  local ok, squared, checked = pcall(UnitDistanceSquared, "target")
  if not ok or type(squared) ~= "number" or checked == false then return nil end
  if _G.issecretvalue and _G.issecretvalue(squared) then return nil end
  return math.sqrt(squared)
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

-- What the NPC target is, or nil when the target is no NPC (none, a player, or the player's own pet).
local function npcTarget()
  if not UnitExists("target") or UnitIsPlayer("target") then return nil end
  if UnitExists("pet") and UnitIsUnit("target", "pet") then return nil end
  local name = UnitName("target")
  if not name then return nil end
  return {
    name = name,
    guid = UnitGUID("target"),
    classification = UnitClassification("target") or "normal",
    hostile = UnitCanAttack("player", "target") and true or false,
  }
end

local function fits(filters, npc, distance)
  filters = filters or {}
  local wanted = filters.name
  if type(wanted) == "string" and wanted ~= "" and not npc.name:lower():find(wanted:lower(), 1, true) then return false end
  local rank = RANKS[filters.rank]
  if rank and not rank[npc.classification] then return false end
  local low, high = bandOf(filters)
  if low > 0 or high > 0 then
    local yards = distance()
    if not yards or (low > 0 and yards < low) or (high > 0 and yards > high) then return false end
  end
  return true
end

local npcFilters = {
  { key = "name", kind = "text", default = "", label = "FILTER_name" },
  { key = "rank", kind = "choice", default = "any", choices = { "any", "elite", "rare", "normal" }, label = "FILTER_rank" },
}
if bandsAvailable then
  npcFilters[#npcFilters + 1] = { key = "minYards", kind = "number", min = 0, max = 100, default = 0, label = "FILTER_minYards" }
  npcFilters[#npcFilters + 1] = { key = "maxYards", kind = "number", min = 0, max = 100, default = 0, label = "FILTER_maxYards" }
end

Moments.define({
  type = "target.npc", group = "target", family = "target", label = "MOMENT_target.npc",
  sentence = function(filters)
    local name, rank = Moments.filterText(filters, "name"), Moments.filterChoice(filters, "rank")
    local low, high = Moments.filterNumber(filters, "minYards"), Moments.filterNumber(filters, "maxYards")
    local text = ns.L("MOMENT_SENTENCE_target.npc", ns.L("MOMENT_SENTENCE_target.npc_" .. (rank or "any")))
    if name then text = text .. ns.L("MOMENT_SENTENCE_target.npcCalled", name) end
    if low and low > 0 then text = text .. ns.L("MOMENT_SENTENCE_target.npcMin", low) end
    if high and high > 0 then text = text .. ns.L("MOMENT_SENTENCE_target.npcMax", high) end
    return text
  end,
  bandsAvailable = bandsAvailable, tags = { "npcTarget" },
  -- Read-only: whether the NPC targeted now fits these filters. The wheel asks; nothing is fired.
  holds = function(filters)
    local npc = npcTarget()
    return npc ~= nil and fits(filters, npc, yardsToTarget)
  end,
  filters = npcFilters,
  available = function() return Client.supports("PLAYER_TARGET_CHANGED") and Client.has("UnitClassification") end,
  start = function(fire)
    local approach   -- { guid, fired = { [filters] = true }, silent }: one NPC, from targeting it to losing it

    local function look(changed)
      local npc = npcTarget()
      if not npc then approach = nil return end
      if changed or not approach or approach.guid ~= npc.guid then approach = { guid = npc.guid, fired = {} } end
      if approach.silent then return end
      local known, distance
      local function yards()
        if not known then known, distance = true, yardsToTarget() end
        return distance
      end
      local wanted, any = {}, false
      for _, moment in ipairs(savedMoments()) do
        if moment.type == "target.npc" and moment.enabled and not approach.fired[moment.filters] and fits(moment.filters, npc, yards) then
          wanted[moment.filters], any = true, true
        end
      end
      if not any then return end
      for filters in pairs(wanted) do approach.fired[filters] = true end
      fire({ targetName = npc.name, targetUnit = "target", tags = { npc.hostile and "hostileTarget" or "friendlyTarget" } },
        function(filters) return wanted[filters] == true end)
    end

    Client.listen("PLAYER_ENTERING_WORLD", function()
      local npc = npcTarget()
      approach = npc and { guid = npc.guid, fired = {}, silent = true } or nil
    end)
    Client.listen("PLAYER_TARGET_CHANGED", function() look(true) end)
    poll(function() look(false) end)
  end,
})

-- target.rpFirst --------------------------------------------------------------------------------------

local function playerTarget()
  if not UnitExists("target") or not UnitIsPlayer("target") or UnitIsUnit("target", "player") then return nil end
  local name, realm = UnitName("target")
  if not name then return nil end
  return name, (type(realm) == "string" and realm ~= "") and (name .. "-" .. realm) or name
end

Moments.define({
  type = "target.rpFirst", group = "target", family = "target", label = "MOMENT_target.rpFirst",
  sentence = Moments.plain("MOMENT_SENTENCE_target.rpFirst"), tags = { "friendlyTarget" },
  available = function() return Client.supports("PLAYER_TARGET_CHANGED") end,
  start = function(fire)
    -- Silent marks a profile seen at world entry as met without saying anything.
    local function look(silent)
      local char = ns.Store.char()
      local name, key = playerTarget()
      if not (char and name) or char.metRP[key] or not ns.Persona.about("target") then return end
      char.metRP[key] = true
      if not silent then fire({ targetName = name, targetUnit = "target", tags = { "friendlyTarget" } }) end
    end

    Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin)
      local char = ns.Store.char()
      if char and isInitialLogin then wipe(char.metRP) end
      look(true)
    end)
    Client.listen("PLAYER_TARGET_CHANGED", function() look(false) end)
    poll(function() look(false) end)   -- a profile can arrive after the target is picked
  end,
})
