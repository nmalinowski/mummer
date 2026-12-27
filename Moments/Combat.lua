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

local REARM = 10   -- percent: a threshold fires again only once health has climbed this far above it
local LOW_HEALTH_DEFAULT, LOW_HEALTH_MIN, LOW_HEALTH_MAX = 30, 5, 90

local function threshold(filters)
  local value = filters and tonumber(filters.threshold)
  if not value then return LOW_HEALTH_DEFAULT end
  return math.max(LOW_HEALTH_MIN, math.min(LOW_HEALTH_MAX, value))
end

local function crossesDown(value, before, now) return before >= value and now < value end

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
    return ns.L("MOMENT_SENTENCE_combat.lowHealth", Moments.filterNumber(filters, "threshold") or LOW_HEALTH_DEFAULT)
  end, tags = { "combat" },
  filters = { { key = "threshold", kind = "number", min = LOW_HEALTH_MIN, max = LOW_HEALTH_MAX,
                default = LOW_HEALTH_DEFAULT, label = "FILTER_threshold" } },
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
      -- No low-health moment switched on: no work at all, and the next look only seeds, so
      -- switching one on mid-fight cannot read an old percent as a drop.
      if Client.healthHidden() or not Moments.wanted("combat.lowHealth") then
        previous = nil
        wipe(spent)
        return
      end
      local now = healthPercent()
      local before = previous
      previous = now
      if not now or not before or Client.readable(UnitIsDead("player")) then return end
      for value in pairs(spent) do
        if now >= value + REARM then spent[value] = nil end
      end
      if before <= now then return end
      -- No threshold crossed: no fire at all, so a drop that crosses nothing costs one scan and
      -- nothing else (a fire with no candidate is still a fire something heard).
      local any = false
      for _, moment in ipairs(ns.Store.voice().moments) do
        if moment.type == "combat.lowHealth" and moment.enabled then
          local value = threshold(moment.filters)
          if not spent[value] and crossesDown(value, before, now) then any = true break end
        end
      end
      if not any then return end
      -- One drop is one chance: every threshold whose crossing matched is spent until health
      -- climbs back above it, whether the line spoke, was held back or lost its roll.
      local crossed = {}   -- allocated only now, not on every drop
      fire({}, function(filters)
        local value = threshold(filters)
        if spent[value] or not crossesDown(value, before, now) then return false end
        crossed[value] = true
        return true
      end)
      for value in pairs(crossed) do spent[value] = true end
    end)

    -- Where health is hidden the client's own warning stands in, fired when it appears. warned
    -- follows the frame itself, so a warning that was already up never fires once the rest allows.
    if Client.flavor == "retail" or Client.flavor == "forever" then   -- elsewhere health is never hidden
      Client.every(1, function()
        local showing = Client.lowHealthWarning()
        local appeared = showing and not warned
        warned = showing
        if not appeared or not Moments.wanted("combat.lowHealth") then return end
        if Client.healthHidden() and not Client.fullscreenPanel() then fire({}, always) end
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

local PARTY_KILL = "PARTY_KILL"

-- A kill's details, checked only once the subevent says PARTY_KILL. Values the client hides are never touched.
local function partyKill(sourceGuid, destGuid, destName)
  sourceGuid, destGuid, destName = Client.readString(sourceGuid), Client.readString(destGuid), Client.readString(destName)
  if not (sourceGuid and destGuid and destName) then return nil end
  -- My killing blow, or my pet's (a hunter's or a warlock's kills are mostly theirs).
  if sourceGuid ~= Client.readString(UnitGUID("player")) and sourceGuid ~= Client.readString(UnitGUID("pet")) then return nil end
  return destGuid, destName
end

-- A kill is counted on the character here, once, by whichever of combat.kill and combat.killCount
-- hears it first, so both read the tally with this kill in it ({kills}, {killsTotal}).
local lastCounted
local function countKill(stamp, destGuid)
  local char = ns.Store.char()
  if not char then return nil end
  local key = tostring(Client.readable(stamp) or "") .. "|" .. destGuid
  if key ~= lastCounted then
    lastCounted = key
    char.kills = (char.kills or 0) + 1
    char.sessionKills = (char.sessionKills or 0) + 1
  end
  return char
end

-- One combat-log listener serves both kill moments. The log runs for every swing, cast and tick in
-- a raid, so the subevent is read once per event (not once per moment), anything but a kill returns
-- at once, and a kill is read and counted once before each moment hears it.
local killHearers = {}

-- The combat log is closed to addons on Retail 12 and the Forever client (Client.closed: it is
-- never registered there) and unreadable where CombatLogGetCurrentEventInfo is gone; there neither
-- kill moment exists.
local function combatLogReadable()
  return Client.supports("COMBAT_LOG_EVENT_UNFILTERED") and Client.has("CombatLogGetCurrentEventInfo")
end

local function onKill(fn)
  killHearers[#killHearers + 1] = ns.Guard.wrap(fn, "Combat.kill")
  if #killHearers > 1 then return end
  Client.listen("COMBAT_LOG_EVENT_UNFILTERED", function()
    local ok, stamp, subevent, _, sourceGuid, _, _, _, destGuid, destName = pcall(CombatLogGetCurrentEventInfo)   -- a restricted log reads as nothing
    if not ok or Client.readable(subevent) ~= PARTY_KILL then return end
    local guid, name = partyKill(sourceGuid, destGuid, destName)
    if not guid then return end
    local char = countKill(stamp, guid)
    for i = 1, #killHearers do killHearers[i](guid, name, char) end
  end)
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
  available = combatLogReadable,
  start = function(fire)
    onKill(function(guid, name, char)
      if not Moments.wanted("combat.kill") then return end
      local classification, unit = classificationOf(guid)
      local rare = classification == "rare" or classification == "rareelite"
      fire({ targetName = name, targetUnit = unit,
             kills = char and math.floor(char.sessionKills or 0) or 0,
             killsTotal = char and math.floor(char.kills or 0) or 0 }, function(filters)
        local wanted = filters and filters.name
        if type(wanted) == "string" and wanted ~= "" and not name:lower():find(wanted:lower(), 1, true) then return false end
        if filters and filters.rareOnly and not rare then return false end
        return true
      end)
    end)
  end,
})

-- combat.killCount ----------------------------------------------------------------------------------

-- A kill tally: this session's kills and their lifetime total are kept on the character (the session
-- count resets at login, like steps), and this moment fires every Nth kill of the session.
local KILL_COUNT_DEFAULT, KILL_COUNT_MIN, KILL_COUNT_MAX = 10, 2, 100000

local function savedMoments()
  if not ns.Store.char() then return {} end
  return ns.Store.voice().moments
end

local function killSettings(filters)
  filters = filters or {}
  local count = tonumber(filters.count) or KILL_COUNT_DEFAULT
  count = math.max(KILL_COUNT_MIN, math.min(KILL_COUNT_MAX, math.floor(count)))
  return count, filters["repeat"] ~= false
end

-- Whether the session's kills pass the moment's next milestone (every count kills when it repeats,
-- else count once); moves the moment's state on either way.
local function passesMilestone(state, kills, count, again)
  if again then
    local level = math.floor(kills / count)
    local passed = level > state.level
    state.level = level
    return passed
  end
  if state.done or kills < count then return false end
  state.done = true
  return true
end

local killBaselines = {}   -- [momentId] = { signature, level, done }

local function baselineKills(session)
  local kept = {}
  for _, moment in ipairs(savedMoments()) do
    if moment.type == "combat.killCount" then
      local count, again = killSettings(moment.filters)
      local signature = count .. "|" .. tostring(again) .. "|" .. tostring(moment.enabled)
      local old = killBaselines[moment.id]
      if old and old.signature == signature then
        kept[moment.id] = old
      else
        kept[moment.id] = { signature = signature, level = math.floor(session / count), done = session >= count }
      end
    end
  end
  killBaselines = kept
end

Moments.define({
  type = "combat.killCount", group = "combat", family = "milestone", label = "MOMENT_combat.killCount",
  sentence = function(filters)
    local count = Moments.filterNumber(filters, "count") or KILL_COUNT_DEFAULT
    local once = filters and filters["repeat"] == false
    return ns.L("MOMENT_SENTENCE_combat.killCount" .. (once and "Once" or ""), count)
  end,
  filters = {
    { key = "count", kind = "number", min = KILL_COUNT_MIN, max = KILL_COUNT_MAX, default = KILL_COUNT_DEFAULT,
      label = "FILTER_killCount" },
    { key = "repeat", kind = "toggle", default = true, label = "FILTER_repeat" },
  },
  available = combatLogReadable,
  start = function(fire)
    Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin)
      local char = ns.Store.char()
      if not char then return end
      if isInitialLogin then char.sessionKills = 0 end
      killBaselines = {}
      baselineKills(char.sessionKills or 0)
    end)
    ns.Bus.on("store.changed", function(what)
      local char = ns.Store.char()
      if char and (what == "moment" or what == "voice" or what == "active") then baselineKills(char.sessionKills or 0) end
    end)
    onKill(function(guid, name, char)
      if not char then return end
      local _, unit = classificationOf(guid)
      local passed
      for _, moment in ipairs(savedMoments()) do
        local state = killBaselines[moment.id]
        if moment.type == "combat.killCount" and moment.enabled and state then
          local count, again = killSettings(moment.filters)
          if passesMilestone(state, char.sessionKills, count, again) then
            passed = passed or {}
            passed[moment.filters] = true
          end
        end
      end
      if passed then
        fire({ targetName = name, targetUnit = unit, kills = char.sessionKills, killsTotal = char.kills },
          function(filters) return passed[filters] == true end)
      end
    end)
  end,
})
