local _, ns = ...

-- Combat moments: enter, leave, low health, death and kills. Lua 5.1 only.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for something that was already true when the addon loaded or the world was entered.
local Client, Moments = ns.Client, ns.Moments

local function always() return true end

Moments.define({
  type = "combat.enter", group = "combat", family = "combat", label = "MOMENT_combat.enter",
  sentence = Moments.plain("MOMENT_SENTENCE_combat.enter"), tags = { "combat" },
  holds = function() return UnitAffectingCombat("player") and true or false end,
  available = function() return Client.supports("PLAYER_REGEN_DISABLED") end,
  start = function(fire)
    Client.listen("PLAYER_REGEN_DISABLED", function() fire({}) end)
  end,
})

Moments.define({
  type = "combat.leave", group = "combat", family = "routine", label = "MOMENT_combat.leave",
  sentence = Moments.plain("MOMENT_SENTENCE_combat.leave"),
  available = function() return Client.supports("PLAYER_REGEN_ENABLED") end,
  start = function(fire)
    Client.listen("PLAYER_REGEN_ENABLED", function()
      if UnitIsDead("player") then return end   -- dying ends combat too; death has its own moment
      fire({})
    end)
  end,
})

Moments.define({
  type = "combat.death", group = "combat", family = "alarm", label = "MOMENT_combat.death",
  sentence = Moments.plain("MOMENT_SENTENCE_combat.death"),
  available = function() return Client.supports("PLAYER_DEAD") end,
  start = function(fire)
    Client.listen("PLAYER_DEAD", function() fire({}) end)
  end,
})

local REARM = 10

local function threshold(filters)
  local value = filters and tonumber(filters.threshold)
  if not value then return 30 end
  return math.max(5, math.min(90, value))
end

local function healthPercent()
  local max = UnitHealthMax("player")
  if type(max) ~= "number" or max <= 0 then return nil end
  return UnitHealth("player") / max * 100
end

Moments.define({
  type = "combat.lowHealth", group = "combat", family = "alarm", label = "MOMENT_combat.lowHealth",
  sentence = function(filters)
    return ns.L("MOMENT_SENTENCE_combat.lowHealth", Moments.filterNumber(filters, "threshold") or 30)
  end, tags = { "combat" },
  filters = { { key = "threshold", kind = "number", min = 5, max = 90, default = 30, label = "FILTER_threshold" } },
  available = function() return Client.supports("UNIT_HEALTH", "PLAYER_ENTERING_WORLD") end,
  start = function(fire)
    local previous      -- the last health percent read; nil when not known
    local warned        -- whether the game's own warning was showing at the last look
    local spent = {}    -- [threshold] = true after it fired, until health is above threshold + REARM

    local function baseline()
      wipe(spent)
      previous = (not Client.healthHidden()) and healthPercent() or nil
      warned = Client.lowHealthWarning()
    end
    Client.listen("PLAYER_ENTERING_WORLD", baseline)

    Client.listen("UNIT_HEALTH", function(unit)
      if unit ~= "player" then return end
      if Client.healthHidden() then previous = nil return end
      local now = healthPercent()
      local before = previous
      previous = now
      if not now or not before or UnitIsDead("player") then return end
      for value in pairs(spent) do
        if now >= value + REARM then spent[value] = nil end
      end
      if before <= now then return end
      local crossed, any = {}, false
      for _, moment in ipairs(ns.Store.voice().moments) do
        if moment.type == "combat.lowHealth" and moment.enabled then
          local value = threshold(moment.filters)
          if not spent[value] and before >= value and now < value then any = true end
        end
      end
      if not any then return end
      fire({}, function(filters)
        local value = threshold(filters)
        if spent[value] or not (before >= value and now < value) then return false end
        crossed[value] = true
        return true
      end)
      for value in pairs(crossed) do spent[value] = true end
    end)

    -- Where health is hidden the client's own warning stands in, fired when it appears.
    if Client.flavor == "retail" or Client.flavor == "forever" then   -- elsewhere health is never hidden
      Client.every(1, function()
        local showing = Client.lowHealthWarning()
        if Client.healthHidden() and showing and not warned then fire({}, always) end
        warned = showing
      end)
    end
  end,
})

-- The combat log values we read. A value the client hides from addons is never touched.
local function readable(value)
  if _G.issecretvalue and _G.issecretvalue(value) then return false end
  return true
end

local function classificationOf(guid)
  for _, unit in ipairs({ "target", "mouseover" }) do
    if UnitExists(unit) and UnitGUID(unit) == guid then return UnitClassification(unit), unit end
  end
end

local function partyKill()
  -- Read the subevent alone first; most combat-log events are not kills.
  local ok, _, subevent = pcall(CombatLogGetCurrentEventInfo)
  if not ok or not readable(subevent) or subevent ~= "PARTY_KILL" then return nil end
  local ok2, _, _, _, sourceGuid, _, _, _, destGuid, destName = pcall(CombatLogGetCurrentEventInfo)
  if not ok2 or not (readable(sourceGuid) and readable(destGuid) and readable(destName)) then return nil end
  if type(sourceGuid) ~= "string" or sourceGuid ~= UnitGUID("player") or type(destName) ~= "string" then return nil end
  return destGuid, destName
end

Moments.define({
  type = "combat.kill", group = "combat", family = "routine", label = "MOMENT_combat.kill",
  sentence = function(filters)
    local name = Moments.filterText(filters, "name")
    local rare = filters and filters.rareOnly == true
    return ns.L("MOMENT_SENTENCE_combat.kill" .. (rare and "Rare" or "") .. (name and "Named" or ""), name)
  end,
  filters = {
    { key = "name", kind = "text", default = "", label = "FILTER_name" },
    { key = "rareOnly", kind = "toggle", default = false, label = "FILTER_rareOnly" },
  },
  -- The combat log is unreadable in combat on some clients; there the moment does not exist.
  available = function() return Client.supports("COMBAT_LOG_EVENT_UNFILTERED") and Client.has("CombatLogGetCurrentEventInfo") end,
  start = function(fire)
    Client.listen("COMBAT_LOG_EVENT_UNFILTERED", function()
      local guid, name = partyKill()
      if not guid then return end
      local classification, unit = classificationOf(guid)
      local rare = classification == "rare" or classification == "rareelite"
      fire({ targetName = name, targetUnit = unit }, function(filters)
        local wanted = filters and filters.name
        if type(wanted) == "string" and wanted ~= "" and not name:lower():find(wanted:lower(), 1, true) then return false end
        if filters and filters.rareOnly and not rare then return false end
        return true
      end)
    end)
  end,
})
