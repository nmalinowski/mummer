local _, ns = ...

-- Threshold moments: my gold reaches an amount, my class power fills up, and a buff on me starts
-- or ends. Lua 5.1 only. Each one reads its value silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for something that was already true when the world was entered.
local Client, Moments = ns.Client, ns.Moments

local readString = Client.readString
local COPPER_PER_GOLD = 10000
local GOLD_DEFAULT = 100
local MAX_AURAS = 255   -- a safe upper bound: the scan stops at the last aura

-- self.goldReached ------------------------------------------------------------------------------------

local function money()
  if type(GetMoney) ~= "function" then return nil end
  local ok, value = pcall(GetMoney)
  return ok and Client.readNumber(value) or nil
end

Moments.define({
  type = "self.goldReached", group = "self", family = "milestone", label = "MOMENT_self.goldReached",
  sentence = function(filters)
    return ns.L("MOMENT_SENTENCE_self.goldReached", Moments.filterNumber(filters, "gold") or GOLD_DEFAULT)
  end,
  filters = { { key = "gold", kind = "number", min = 1, max = 9999999, default = GOLD_DEFAULT, label = "FILTER_gold" } },
  available = function() return Client.supports("PLAYER_MONEY") and Client.has("GetMoney") end,
  start = function(fire)
    local last
    Client.listen("PLAYER_ENTERING_WORLD", function() last = money() end)
    Client.listen("PLAYER_MONEY", function()
      local now = money()
      local before = last
      last = now
      if not now or not before or now <= before or not Moments.wanted("self.goldReached") then return end
      fire({}, function(filters)
        local goal = (Moments.filterNumber(filters, "gold") or GOLD_DEFAULT) * COPPER_PER_GOLD
        return before < goal and now >= goal
      end)
    end)
  end,
})

-- self.powerFull --------------------------------------------------------------------------------------

-- The class powers that fill up, by the token UNIT_POWER_UPDATE names and their power index.
local POWERS = {
  COMBO_POINTS = 4, SOUL_SHARDS = 7, HOLY_POWER = 9, CHI = 12, ARCANE_CHARGES = 16, ESSENCE = 19,
}

local function readPower(index)
  return UnitPower("player", index), UnitPowerMax("player", index)
end

-- The power's amount now and its most, or nil when the client will not say.
local function powerAmount(index)
  local ok, now, most = pcall(readPower, index)
  if not ok then return nil end
  now, most = Client.readNumber(now), Client.readNumber(most)
  if not now or not most or most <= 0 then return nil end
  return now, most
end

Moments.define({
  type = "self.powerFull", group = "self", family = "combat", label = "MOMENT_self.powerFull",
  sentence = Moments.plain("MOMENT_SENTENCE_self.powerFull"), tags = { "combat" },
  available = function()
    return Client.supports("UNIT_POWER_UPDATE") and Client.has("UnitPower") and Client.has("UnitPowerMax")
  end,
  start = function(fire)
    local full = {}   -- [token] = whether it was full at the last look
    Client.listen("PLAYER_ENTERING_WORLD", function()
      for token, index in pairs(POWERS) do
        local now, most = powerAmount(index)
        full[token] = now ~= nil and now >= most
      end
    end)
    Client.listenUnit("UNIT_POWER_UPDATE", "player", function(unit, token)
      local index = unit == "player" and POWERS[token]
      if not index then return end
      local now, most = powerAmount(index)
      if not now then return end
      local was = full[token]
      full[token] = now >= most
      if was == false and now >= most and Moments.wanted("self.powerFull") then fire({}) end
    end)
  end,
})

-- self.auraGained and self.auraEnded ------------------------------------------------------------------

-- One helpful aura's name (nil, true past the last). One function for every look, not a new
-- closure for each aura of each scan.
local function auraNameAt(modern, i)
  if modern then
    local data = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
    if not data then return nil, true end
    return readString(data.name), false
  end
  local auraName = UnitAura("player", i, "HELPFUL")
  if not auraName then return nil, true end
  return readString(auraName), false
end

-- The names of the player's helpful auras as a set, or nil when the client will not say (a hidden
-- name skips the whole look, so a hidden aura never reads as one that ended).
local function auraSet()
  local modern = Client.has("C_UnitAuras.GetAuraDataByIndex")
  if not modern and type(UnitAura) ~= "function" then return nil end
  local set = {}
  for i = 1, MAX_AURAS do
    local ok, name, done = pcall(auraNameAt, modern, i)
    if not ok then return nil end
    if done then break end
    if not name then return nil end
    set[name] = true
  end
  return set
end

local function matches(name, filters)
  local wanted = filters and filters.name
  if type(wanted) ~= "string" or wanted == "" then return true end
  return name:lower():find(wanted:lower(), 1, true) ~= nil
end

-- One aura watcher per moment: gained fires for a name that appears, ended for one that goes.
local function auraMoment(momentType, gained)
  Moments.define({
    type = momentType, group = "self", family = "routine", label = "MOMENT_" .. momentType,
    sentence = function(filters)
      local name = Moments.filterText(filters, "name")
      return ns.L("MOMENT_SENTENCE_" .. momentType .. (name and "Named" or ""), name)
    end,
    filters = { { key = "name", kind = "text", default = "", label = "FILTER_buffName" } },
    available = function()
      return Client.supports("UNIT_AURA", "PLAYER_ENTERING_WORLD")
        and (Client.has("C_UnitAuras.GetAuraDataByIndex") or Client.has("UnitAura"))
    end,
    start = function(fire)
      local previous
      -- No scan runs while the moment is off, and the state is forgotten then, so the first look
      -- after it is switched on only seeds it.
      local function wanted()
        if Moments.wanted(momentType) then return true end
        previous = nil
        return false
      end
      Client.listen("PLAYER_ENTERING_WORLD", function() if wanted() then previous = auraSet() end end)
      -- Retail hides aura names in combat, which leaves no state: the auras at its end are the
      -- baseline, so the first change after the fight is heard rather than only seeding it.
      Client.listen("PLAYER_REGEN_ENABLED", function()
        if not wanted() then return end
        local now = auraSet()
        if now then previous = now end
      end)
      Client.listenUnit("UNIT_AURA", "player", function(unit, info)
        if unit ~= "player" or not wanted() then return end
        if previous and not Client.auraListChanged(info) then return end   -- only a refresh: no name came or went
        local now = auraSet()
        local before = previous
        previous = now
        if not now or not before then return end
        -- Gained: names in now that were not before. Ended: names before that are not now.
        local older, newer = before, now
        if not gained then older, newer = now, before end
        local changed = {}
        for name in pairs(newer) do
          if not older[name] then changed[#changed + 1] = name end
        end
        if #changed == 0 then return end
        -- One look is one chance to speak, however many auras changed at once (dying, a loading
        -- screen, a raid buff ending): a roll per aura would make a line nearly certain. Each moment
        -- takes the first changed aura its name filter accepts; {buff} names it.
        table.sort(changed)
        local function firstAccepted(filters)
          for _, name in ipairs(changed) do
            if matches(name, filters) then return name end
          end
        end
        local ctx = { buffName = changed[1] }
        fire(ctx, function(filters)
          local name = firstAccepted(filters)
          if not name then return false end
          -- fireNow runs this match again for the candidate it is about to evaluate, so the aura
          -- recorded here is the one of the moment that speaks, not of the last one gathered.
          ctx.buffName = name
          return true
        end)
      end)
    end,
  })
end

auraMoment("self.auraGained", true)
auraMoment("self.auraEnded", false)
