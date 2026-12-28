local _, ns = ...

-- Travel moments: places, resting, mounts, flights, swimming, instances, hearthstone and steps.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for something that was already true when the addon loaded or the world was entered. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments

-- One ticker serves every poll in this file.
local POLL_SECONDS = 0.5
local pollers, ticker = {}, nil
local function poll(fn)
  pollers[#pollers + 1] = ns.Guard.wrap(fn, "Travel.poll")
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

local function momentById(id)
  for _, moment in ipairs(savedMoments()) do
    if moment.id == id then return moment end
  end
end

local function contains(text, wanted)
  if type(wanted) ~= "string" or wanted == "" then return true end
  return type(text) == "string" and text:lower():find(wanted:lower(), 1, true) ~= nil
end

local function clamp(value, low, high, default)
  value = tonumber(value) or default
  return math.max(low, math.min(high, value))
end

-- The first value of a game API, or nil when it is missing or the client hides the value (Retail 12
-- hides some, such as the speed, while casting): a hidden value is never tested or counted.
local function api(name, ...)
  local fn = _G[name]
  if type(fn) ~= "function" then return nil end
  return Client.readable((fn(...)))
end

-- Watch a yes/no reading on the poll. The first reading, and the one at every world entry, is silent.
local function watch(momentType, read, onChange)
  local previous
  Client.listen("PLAYER_ENTERING_WORLD", function()
    previous = Moments.wanted(momentType) and read() or nil
  end)
  poll(function()
    if not Moments.wanted(momentType) then previous = nil return end
    local now = read()
    local before = previous
    previous = now
    if before ~= nil and now ~= before then onChange(now, before) end
  end)
end

-- A world entry that is not a login or reload (a portal, the hearthstone, a boat) is judged once it
-- has settled: after the 5 second settling rule, like travel.instance.
local ARRIVAL_DELAY = 6

-- travel.zone ------------------------------------------------------------------------------

local function readPlace()
  local zone = GetRealZoneText and GetRealZoneText() or ""
  if zone == "" and GetZoneText then zone = GetZoneText() or "" end
  return { zone = zone, district = GetSubZoneText and GetSubZoneText() or "" }
end

local function placeFits(filters, here)
  filters = filters or {}
  return contains(here.zone, filters.zone) and contains(here.district, filters.district)
end

local MAX_ARRIVAL_DELAY = 60

local function delayOf(filters)
  return clamp(filters and filters.delay, 0, MAX_ARRIVAL_DELAY, 0)
end

local zoneDef
-- Whether moving from before to after is an arrival for this moment: the place newly matches, or
-- the zone changed and matches, or, where pacing asks for every district, a district change in a
-- matching zone when the moment names no district.
local function arrives(moment, before, after)
  local filters = moment.filters or {}
  if not placeFits(filters, after) then return false end
  if before.zone ~= after.zone or not placeFits(filters, before) then return true end
  local named = type(filters.district) == "string" and filters.district ~= ""
  if named or after.district == "" or after.district == before.district then return false end
  local _, _, everyDistrict = ns.Pacing.timing(moment, zoneDef)
  return everyDistrict == true
end

zoneDef = {
  type = "travel.zone", group = "travel", family = "place", label = "MOMENT_travel.zone",
  sentence = function(filters)
    local zone, district = Moments.filterText(filters, "zone"), Moments.filterText(filters, "district")
    local delay = Moments.filterNumber(filters, "delay")
    local text = zone and ns.L("MOMENT_SENTENCE_travel.zoneNamed", zone) or ns.L("MOMENT_SENTENCE_travel.zone")
    if district then text = text .. ns.L("MOMENT_SENTENCE_travel.zoneDistrict", district) end
    if delay and delay > 0 then text = text .. ns.L("MOMENT_SENTENCE_travel.zoneDelay", delay) end
    return text
  end,
  filters = {
    { key = "zone", kind = "text", default = "", label = "FILTER_zone" },
    { key = "district", kind = "text", default = "", label = "FILTER_district" },
    { key = "delay", kind = "number", min = 0, max = MAX_ARRIVAL_DELAY, default = 0, label = "FILTER_delay" },
  },
  -- Read-only: the player is in a place this moment names. A moment that names none holds nowhere in particular.
  holds = function(filters)
    if not (Moments.filterText(filters, "zone") or Moments.filterText(filters, "district")) then return false end
    return placeFits(filters, readPlace())
  end,
  available = function() return Client.supports("ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS") end,
  start = function(fire)
    local here              -- where the player is; nil until the world is entered
    local waiting = {}      -- [momentId] = token of the delayed arrival still pending
    local settling          -- token of a world entry still settling; zone events wait for it
    local changed           -- the zone event handler, defined below

    -- A login or reload takes the place as it is and says nothing. Any other world entry keeps the
    -- place from before the loading screen and, once settled, compares: a portal to a new city is an arrival.
    Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin, isReloadingUi)
      wipe(waiting)
      if isInitialLogin or isReloadingUi or not here then
        here, settling = readPlace(), nil
        return
      end
      local mine = {}
      settling = mine
      Client.after(ARRIVAL_DELAY, function()
        if settling ~= mine then return end
        settling = nil
        changed()
      end)
    end)

    changed = function()
      if settling then return end
      local after = readPlace()
      local before = here
      if not before or after.zone == "" then return end
      if before.zone == after.zone and before.district == after.district then return end
      here = after
      local arrivedAt = GetTime()

      for id in pairs(waiting) do
        local moment = momentById(id)
        if not (moment and moment.enabled and placeFits(moment.filters, after)) then waiting[id] = nil end
      end

      local arrivedNow = {}   -- [filters] = true for the arrivals that speak without a delay
      for _, moment in ipairs(savedMoments()) do
        if moment.type == "travel.zone" and moment.enabled and arrives(moment, before, after) then
          local delay = delayOf(moment.filters)
          if delay > 0 then
            local token, id = {}, moment.id
            waiting[id] = token
            Client.after(delay, function()
              if waiting[id] ~= token then return end
              waiting[id] = nil
              local later = momentById(id)
              local current = readPlace()
              if not (later and later.enabled and placeFits(later.filters, current)) then return end
              -- The arrival's time, not now: a dungeon arrival the instance moment spoke for stays its.
              fire({ zone = current.zone, district = current.district, arrivedAt = arrivedAt },
                function(filters) return filters == later.filters end)
            end)
          else
            arrivedNow[moment.filters] = true
          end
        end
      end
      if next(arrivedNow) then
        fire({ zone = after.zone, district = after.district }, function(filters) return arrivedNow[filters] == true end)
      end
    end
    Client.listen("ZONE_CHANGED_NEW_AREA", changed)
    Client.listen("ZONE_CHANGED", changed)
    Client.listen("ZONE_CHANGED_INDOORS", changed)
  end,
}
Moments.define(zoneDef)

-- travel.subzone ------------------------------------------------------------------------------

-- A subzone (district) change within the same zone: entering a tavern, a temple district, a
-- neighborhood. Fires on every district change on its own, with a name filter. A new subzone
-- must hold for SUBZONE_SETTLE seconds before it counts, so boundary flicker does not fire.
local SUBZONE_SETTLE = 2

Moments.define({
  type = "travel.subzone", group = "travel", family = "place", label = "MOMENT_travel.subzone",
  sentence = function(filters)
    local name = Moments.filterText(filters, "name")
    return name and ns.L("MOMENT_SENTENCE_travel.subzoneNamed", name) or ns.L("MOMENT_SENTENCE_travel.subzone")
  end,
  filters = {
    { key = "name", kind = "text", default = "", label = "FILTER_subzoneName" },
  },
  available = function() return Client.has("GetSubZoneText") end,
  start = function(fire)
    local here, pending, pendingAt
    Client.listen("PLAYER_ENTERING_WORLD", function()
      here = Client.readString(GetSubZoneText()) or ""
      pending, pendingAt = nil, nil
    end)
    poll(function()
      if not Moments.wanted("travel.subzone") then here, pending, pendingAt = nil, nil, nil return end
      local now = Client.readString(GetSubZoneText()) or ""
      -- The first look after the moment is switched on only seeds: standing in a district is not
      -- entering it, so re-enabling the moment (or switching back to a voice that has it) is silent.
      if here == nil then here, pending, pendingAt = now, nil, nil return end
      if now == here then pending, pendingAt = nil, nil return end
      if now == pending then
        if pendingAt and GetTime() - pendingAt >= SUBZONE_SETTLE then
          local before = here
          here = now
          pending, pendingAt = nil, nil
          if before ~= now and now ~= "" then
            fire({ subzone = now }, function(filters)
              return contains(now, filters and filters.name)
            end)
          end
        end
      else
        pending, pendingAt = now, GetTime()
      end
    end)
  end,
})

-- rest, mounts, flight, swimming ---------------------------------------------------------------

Moments.define({
  type = "travel.rest", group = "travel", family = "place", label = "MOMENT_travel.rest",
  sentence = Moments.plain("MOMENT_SENTENCE_travel.rest"), tags = { "rest" },
  holds = function() return api("IsResting") and true or false end,
  available = function() return Client.supports("PLAYER_UPDATE_RESTING") and Client.has("IsResting") end,
  start = function(fire)
    local resting, settling
    local function look()
      local now = api("IsResting") and true or false
      local before = resting
      resting = now
      if now and before == false then fire({}) end
    end
    -- As travel.zone: a login or reload is silent; a hearth into an inn is judged once settled.
    Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin, isReloadingUi)
      if isInitialLogin or isReloadingUi or resting == nil then
        resting, settling = api("IsResting") and true or false, nil
        return
      end
      local mine = {}
      settling = mine
      Client.after(ARRIVAL_DELAY, function()
        if settling ~= mine then return end
        settling = nil
        look()
      end)
    end)
    Client.listen("PLAYER_UPDATE_RESTING", function() if not settling then look() end end)
  end,
})

-- A flight path counts as mounted to the client; it is travel.flight, not a mount.
local function mounted() return (api("IsMounted") and not api("UnitOnTaxi", "player")) and true or false end

Moments.define({
  type = "travel.mount", group = "travel", family = "routine", label = "MOMENT_travel.mount",
  sentence = Moments.plain("MOMENT_SENTENCE_travel.mount"),
  available = function() return Client.has("IsMounted") end,
  start = function(fire)
    watch("travel.mount", mounted, function(now) if now then fire({}) end end)
  end,
})

Moments.define({
  type = "travel.dismount", group = "travel", family = "routine", label = "MOMENT_travel.dismount",
  sentence = Moments.plain("MOMENT_SENTENCE_travel.dismount"),
  available = function() return Client.has("IsMounted") end,
  start = function(fire)
    -- Leaving my mount for a flight path is the flight's to speak for, not a dismount.
    watch("travel.dismount", mounted, function(now) if not now and not api("UnitOnTaxi", "player") then fire({}) end end)
  end,
})

Moments.define({
  type = "travel.flight", group = "travel", family = "routine", label = "MOMENT_travel.flight",
  sentence = Moments.plain("MOMENT_SENTENCE_travel.flight"),
  available = function() return Client.has("UnitOnTaxi") end,
  start = function(fire)
    watch("travel.flight", function() return api("UnitOnTaxi", "player") and true or false end, function(now) if now then fire({}) end end)
  end,
})

local SWIM_SECONDS = 30

Moments.define({
  type = "travel.swim", group = "travel", family = "routine", label = "MOMENT_travel.swim",
  sentence = Moments.plain("MOMENT_SENTENCE_travel.swim"),
  available = function() return Client.has("IsSwimming") end,
  start = function(fire)
    local last
    watch("travel.swim", function() return api("IsSwimming") and true or false end, function(now)
      if not now then return end
      local at = GetTime()
      if last and at - last < SWIM_SECONDS then return end
      last = at
      fire({})
    end)
  end,
})

-- instances and the hearthstone -------------------------------------------------------------------

local INSTANCE_DELAY = 6   -- after the 5 second settling rule, which would swallow an earlier line

local function instanceKind(kind) return kind == "arena" and "pvp" or kind end

-- Player housing (a neighborhood, or inside a house) is an instance to the client, but it is home:
-- whether the player is inside an instance other than that, and the instance's type.
local HOUSING = { neighborhood = true, interior = true }
local function inInstance()
  local inside, kind = IsInInstance()
  kind = Client.readString(kind)
  if not inside or HOUSING[kind] then return false, kind end
  return true, kind
end

-- Coming back into the instance just left, within half an hour, is the same visit: the run back
-- after a wipe, or a step outside to repair. It does not speak again.
local REENTRY_SECONDS = 1800

-- The instance being entered: its id where the client gives one, else its name; nil if unknown.
local function instanceKey()
  if not GetInstanceInfo then return nil end
  local ok, name, _, _, _, _, _, _, id = pcall(GetInstanceInfo)
  if not ok then return nil end
  id = Client.readNumber(id)
  if id and id ~= 0 then return id end
  return Client.readString(name)
end

Moments.define({
  type = "travel.instance", group = "travel", family = "milestone", label = "MOMENT_travel.instance",
  sentence = function(filters)
    local kind = Moments.filterChoice(filters, "kind")
    return ns.L("MOMENT_SENTENCE_travel.instance" .. (kind and ("_" .. kind) or ""))
  end,
  filters = {
    { key = "kind", kind = "choice", default = "any", choices = { "any", "party", "raid", "pvp", "scenario" }, label = "FILTER_instanceKind" },
  },
  available = function() return Client.supports("PLAYER_ENTERING_WORLD") and Client.has("IsInInstance") end,
  start = function(fire)
    local inside            -- whether the previous world entry was inside an instance
    local token
    local here              -- the instance the player is in, as instanceKey gives it
    local left              -- { key, at } of the instance last left
    Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin, isReloadingUi)
      local insideNow, kind = inInstance()
      local wasInside = inside
      inside = insideNow
      if wasInside and not insideNow and here ~= nil then left = { key = here, at = GetTime() } end
      here = insideNow and instanceKey() or nil
      local mine = {}
      token = mine
      if isInitialLogin or isReloadingUi or wasInside ~= false or not insideNow then return end
      Client.after(INSTANCE_DELAY, function()
        if token ~= mine then return end
        local still, current = inInstance()
        if not still then return end
        local key = instanceKey() or here
        here = key
        if key ~= nil and left and left.key == key and GetTime() - left.at < REENTRY_SECONDS then return end
        current = instanceKind(current or kind)
        fire({ instanceType = current }, function(filters)
          local wanted = filters and filters.kind
          return wanted == nil or wanted == "" or wanted == "any" or wanted == current
        end)
      end)
    end)
  end,
})

Moments.define({
  type = "travel.hearth", group = "travel", family = "milestone", label = "MOMENT_travel.hearth",
  sentence = function(filters)
    local place = Moments.filterText(filters, "place")
    return place and ns.L("MOMENT_SENTENCE_travel.hearthNamed", place) or ns.L("MOMENT_SENTENCE_travel.hearth")
  end,
  filters = { { key = "place", kind = "text", default = "", label = "FILTER_place" } },
  available = function() return Client.supports("HEARTHSTONE_BOUND") and Client.has("GetBindLocation") end,
  start = function(fire)
    Client.listen("HEARTHSTONE_BOUND", function()
      local place = Client.readString(api("GetBindLocation")) or ""
      fire({ place = place }, function(filters) return contains(place, filters and filters.place) end)
    end)
  end,
})

-- travel.campfire -----------------------------------------------------------------------------------

-- Forever's camping: sitting by a campfire carries the Welcoming Campfire aura (refreshed while
-- seated), whether or not the hour of Camp Benefits has been earned yet. Lying in a Cozy Sleeping
-- Bag at the same fire carries Well-Rested instead, and is not sitting by the fire for a story.
local CAMPFIRE_SPELLS = { [1229739] = true, [1289723] = true }   -- Welcoming Campfire
local WELL_RESTED = 429959   -- Cozy Sleeping Bag's Well-Rested; its name comes from the client
local MAX_AURAS = 255   -- a safe upper bound: the scan stops at the last aura
local CAMPFIRE_MINUTES_DEFAULT, CAMPFIRE_MINUTES_MIN, CAMPFIRE_MINUTES_MAX = 5, 1, 60

local wellRestedName   -- the client's name for it, looked up once
local function wellRested(data)
  if Client.readNumber(rawget(data, "spellId")) == WELL_RESTED then return true end
  local name = Client.readString(rawget(data, "name"))
  if name == nil then return false end
  if not wellRestedName then wellRestedName = Client.spellName(WELL_RESTED) end
  return name == (wellRestedName or "Well-Rested")
end

local function byCampfire()
  local auras = _G.C_UnitAuras
  local get = type(auras) == "table" and rawget(auras, "GetAuraDataByIndex")
  if type(get) ~= "function" then return false end
  local seated = false
  for i = 1, MAX_AURAS do
    local ok, data = pcall(get, "player", i, "HELPFUL")
    if not ok or Client.isSecret(data) or type(data) ~= "table" then break end   -- a hidden aura is never read
    if wellRested(data) then return false end   -- in the sleeping bag
    local spellId = Client.readNumber(rawget(data, "spellId"))
    if spellId and CAMPFIRE_SPELLS[spellId] then seated = true end
  end
  return seated
end

Moments.define({
  type = "travel.campfire", group = "travel", family = "routine", label = "MOMENT_travel.campfire",
  sentence = function(filters)
    local every = Moments.filterNumber(filters, "every")
    return every and ns.L("MOMENT_SENTENCE_travel.campfireEvery", every) or ns.L("MOMENT_SENTENCE_travel.campfire")
  end, tags = { "rest" },
  filters = { { key = "every", kind = "number", min = CAMPFIRE_MINUTES_MIN, max = CAMPFIRE_MINUTES_MAX,
                default = CAMPFIRE_MINUTES_DEFAULT, label = "FILTER_everyMinutes" } },
  available = function()
    return Client.flavor == "forever" and Client.has("C_UnitAuras.GetAuraDataByIndex")
  end,
  start = function(fire)
    local seated      -- whether you are by a campfire; nil when not known (switched off, say)
    local lastFire = {}   -- [momentId] = GetTime() of its last story while seated
    local function seedMoments()
      if seated ~= true then return end
      local at = GetTime()
      for _, moment in ipairs(savedMoments()) do
        if moment.type == "travel.campfire" and moment.enabled and not lastFire[moment.id] then
          lastFire[moment.id] = at
        end
      end
    end
    Client.listen("PLAYER_ENTERING_WORLD", function()
      seated, lastFire = nil, {}
    end)
    ns.Bus.on("store.changed", function(what)
      if what == "moment" or what == "voice" or what == "active" then seedMoments() end
    end)
    poll(function()
      -- No aura look twice a second while no campfire moment is switched on.
      if not Moments.wanted("travel.campfire") then seated, lastFire = nil, nil return end
      local now = byCampfire()
      if seated == nil then
        -- The first look after the moment is switched on only seeds: a seat you were already in
        -- is not a sitting down, and the first story waits its usual interval like any other.
        seated, lastFire = now, {}
        seedMoments()
        return
      end
      if now ~= seated then seated, lastFire = now, {} end
      if not seated then return end
      local at, due = GetTime(), nil
      for _, moment in ipairs(savedMoments()) do
        if moment.type == "travel.campfire" and moment.enabled then
          local every = clamp(moment.filters and moment.filters.every,
            CAMPFIRE_MINUTES_MIN, CAMPFIRE_MINUTES_MAX, CAMPFIRE_MINUTES_DEFAULT) * 60
          local last = lastFire[moment.id]
          if not last or at - last >= every then
            lastFire[moment.id] = at
            due = due or {}
            due[moment.filters] = true
          end
        end
      end
      if due then fire({ campfire = true }, function(filters) return due[filters] == true end) end
    end)
  end,
})

-- steps ---------------------------------------------------------------------------------------------

local STEP_YARDS = 1.5
local STEPS_DEFAULT, STEPS_MIN, STEPS_MAX = 1000, 100, 100000

local function onFoot()
  return not (api("IsMounted") or api("IsFlying") or api("IsSwimming") or api("UnitOnTaxi", "player") or api("UnitInVehicle", "player"))
end

local function stepSettings(filters)
  filters = filters or {}
  return clamp(filters.count, STEPS_MIN, STEPS_MAX, STEPS_DEFAULT), filters["repeat"] ~= false
end

-- Whether the steps pass the moment's next milestone (every count steps when it repeats, else count
-- once); moves the moment's state on either way.
local function passesMilestone(state, steps, count, again)
  if again then
    local level = math.floor(steps / count)
    local passed = level > state.level
    state.level = level
    return passed
  end
  if state.done or steps < count then return false end
  state.done = true
  return true
end

local baselines = {}   -- [momentId] = { signature, level, done }: the milestones passed when it was last set

-- A moment created or edited starts from where the count is now, so passed milestones stay passed.
-- Runs at world entry and on store.changed only; the poll builds no strings or tables.
local function baseline(steps)
  local kept = {}
  for _, moment in ipairs(savedMoments()) do
    if moment.type == "travel.steps" then
      local count, again = stepSettings(moment.filters)
      local signature = count .. "|" .. tostring(again) .. "|" .. tostring(moment.enabled)
      local old = baselines[moment.id]
      if old and old.signature == signature then
        kept[moment.id] = old
      else
        kept[moment.id] = { signature = signature, level = math.floor(steps / count), done = steps >= count }
      end
    end
  end
  baselines = kept
end

Moments.define({
  type = "travel.steps", group = "travel", family = "milestone", label = "MOMENT_travel.steps",
  sentence = function(filters)
    local count = Moments.filterNumber(filters, "count") or STEPS_DEFAULT
    local once = filters and filters["repeat"] == false
    return ns.L("MOMENT_SENTENCE_travel.steps" .. (once and "Once" or ""), count)
  end,
  filters = {
    { key = "count", kind = "number", min = STEPS_MIN, max = STEPS_MAX, default = STEPS_DEFAULT, label = "FILTER_count" },
    { key = "repeat", kind = "toggle", default = true, label = "FILTER_repeat" },
  },
  available = function() return Client.has("GetUnitSpeed") end,
  start = function(fire)
    Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin)
      local char = ns.Store.char()
      if not char then return end
      if isInitialLogin then char.steps = 0 end
      baselines = {}
      baseline(char.steps)
    end)
    ns.Bus.on("store.changed", function(what)
      local char = ns.Store.char()
      if char and (what == "moment" or what == "voice" or what == "active") then baseline(char.steps) end
    end)

    poll(function()
      local char = ns.Store.char()
      if not char then return end
      if onFoot() then
        local speed = Client.readNumber(api("GetUnitSpeed", "player")) or 0   -- yards per second
        char.steps = char.steps + speed * POLL_SECONDS / STEP_YARDS
      end
      if not next(baselines) then return end
      local passed   -- made only when a milestone is passed
      for _, moment in ipairs(savedMoments()) do
        local state = baselines[moment.id]
        if moment.type == "travel.steps" and moment.enabled and state then
          local count, again = stepSettings(moment.filters)
          if passesMilestone(state, char.steps, count, again) then
            passed = passed or {}
            passed[moment.filters] = true
          end
        end
      end
      if passed then
        fire({ steps = math.floor(char.steps) }, function(filters) return passed[filters] == true end)
      end
    end)
  end,
})
