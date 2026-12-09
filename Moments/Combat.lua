local _, ns = ...

-- Combat moments: enter, leave, low health, death and kills. Lua 5.1 only.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for something that was already true when the addon loaded or the world was entered.
local Client, Moments = ns.Client, ns.Moments

local function always() return true end

Moments.define({
  type = "combat.enter", group = "combat", family = "combat", label = "MOMENT_combat.enter",
  sentence = Moments.plain("MOMENT_SENTENCE_combat.enter"), tags = { "combat" },
  holds = function() return Client.readable(UnitAffectingCombat("player")) and true or false end,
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
      if Client.readable(UnitIsDead("player")) then return end   -- dying ends combat too; death has its own moment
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

-- Health may be a hidden (secret) value: then it is unknown and nothing fires.
local function healthPercent()
  local max = Client.readNumber(UnitHealthMax("player"))
  local health = Client.readNumber(UnitHealth("player"))
  if not max or not health or max <= 0 then return nil end
  return health / max * 100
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

    Client.listenUnit("UNIT_HEALTH", "player", function(unit)
      if unit ~= "player" then return end
      if Client.healthHidden() then previous = nil return end
      local now = healthPercent()
      local before = previous
      previous = now
      if not now or not before or Client.readable(UnitIsDead("player")) then return end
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

local LOOK_UNITS = { "target", "mouseover" }

local function classificationOf(guid)
  for i = 1, #LOOK_UNITS do
    local unit = LOOK_UNITS[i]
    if UnitExists(unit) and Client.readString(UnitGUID(unit)) == guid then return Client.readString(UnitClassification(unit)), unit end
  end
end

-- A kill's details, read only once the subevent says PARTY_KILL. Values the client hides are never touched.
local function partyKill()
  local ok, _, _, _, sourceGuid, _, _, _, destGuid, destName = pcall(CombatLogGetCurrentEventInfo)
  if not ok then return nil end
  sourceGuid, destGuid, destName = Client.readString(sourceGuid), Client.readString(destGuid), Client.readString(destName)
  if not (sourceGuid and destGuid and destName) or sourceGuid ~= Client.readString(UnitGUID("player")) then return nil end
  return destGuid, destName
end

local KILL = "PARTY_KILL"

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
  -- The combat log is closed to addons on Retail 12 and the Forever client (Client.closed: it is
  -- never registered there) and unreadable where CombatLogGetCurrentEventInfo is gone; there the
  -- moment does not exist.
  available = function() return Client.supports("COMBAT_LOG_EVENT_UNFILTERED") and Client.has("CombatLogGetCurrentEventInfo") end,
  start = function(fire)
    -- Runs for every combat-log event in a raid: the subevent alone is read (a hidden one is never
    -- compared), and anything but a kill returns at once.
    Client.listen("COMBAT_LOG_EVENT_UNFILTERED", function()
      local ok, _, subevent = pcall(CombatLogGetCurrentEventInfo)   -- a restricted log reads as nothing
      if not ok or Client.readable(subevent) ~= KILL then return end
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
