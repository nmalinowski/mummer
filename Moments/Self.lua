local _, ns = ...

-- Self moments: login, resurrection, stealth, forms, pets, drink, AFK, eating and levels. Lua 5.1 only.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for something that was already true when the addon loaded or the world was entered.
local Client, Moments = ns.Client, ns.Moments

local LOGIN_DELAY = 6

-- A string the addon may read, or nil (Client.readString: a hidden value reads as nil).
local readString = Client.readString

-- A value that is on or off at world entry and changes later; fires on the change into "wanted".
-- read() gives the current boolean. Returns the listener to call on the changing event.
local function transition(read, wanted, fire)
  local previous
  Client.listen("PLAYER_ENTERING_WORLD", function() previous = read() end)
  return function()
    local now = read()
    local before = previous
    previous = now
    if before ~= nil and before ~= now and now == wanted then fire({}) end
  end
end

-- self.login ------------------------------------------------------------------------------------------

Moments.define({
  type = "self.login", group = "self", family = "milestone", label = "MOMENT_self.login",
  sentence = Moments.plain("MOMENT_SENTENCE_self.login"),
  available = function() return Client.supports("PLAYER_ENTERING_WORLD") end,
  start = function(fire)
    Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin)
      if isInitialLogin then Client.after(LOGIN_DELAY, function() fire({}) end) end
    end)
  end,
})

-- self.resurrect --------------------------------------------------------------------------------------

Moments.define({
  type = "self.resurrect", group = "self", family = "alarm", label = "MOMENT_self.resurrect",
  sentence = Moments.plain("MOMENT_SENTENCE_self.resurrect"),
  available = function() return Client.supports("PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST") end,
  start = function(fire)
    local wasDead = false
    local function ghost() return UnitIsGhost and Client.readable(UnitIsGhost("player")) and true or false end
    local function returned()
      if not wasDead then return end
      wasDead = false
      fire({})
    end
    Client.listen("PLAYER_ENTERING_WORLD", function() wasDead = (Client.readable(UnitIsDead("player")) or ghost()) and true or false end)
    Client.listen("PLAYER_DEAD", function() wasDead = true end)
    -- PLAYER_ALIVE also fires when the spirit is released or on login while still a corpse; only a living player counts.
    Client.listen("PLAYER_ALIVE", function() if not ghost() and not Client.readable(UnitIsDead("player")) then returned() end end)
    Client.listen("PLAYER_UNGHOST", returned)
  end,
})

-- self.stealth ----------------------------------------------------------------------------------------

Moments.define({
  type = "self.stealth", group = "self", family = "routine", label = "MOMENT_self.stealth",
  sentence = Moments.plain("MOMENT_SENTENCE_self.stealth"),
  available = function() return Client.supports("UPDATE_STEALTH") and Client.has("IsStealthed") end,
  start = function(fire)
    Client.listen("UPDATE_STEALTH", transition(function() return Client.readable(IsStealthed()) and true or false end, true, fire))
  end,
})

-- self.shapeshift -------------------------------------------------------------------------------------

-- The name of the form at index. Retail answers a spell id, the other clients the name itself.
local function formName(index)
  if not GetShapeshiftFormInfo then return nil end
  local ok, _, olderClientName, _, spellId = pcall(GetShapeshiftFormInfo, index)
  if not ok then return nil end
  olderClientName = readString(olderClientName)
  if olderClientName and olderClientName ~= "" then return olderClientName end
  return Client.spellName(Client.readNumber(spellId))
end

Moments.define({
  type = "self.shapeshift", group = "self", family = "routine", label = "MOMENT_self.shapeshift",
  sentence = function(filters)
    local form = Moments.filterText(filters, "form")
    return ns.L("MOMENT_SENTENCE_self.shapeshift" .. (form and "Named" or ""), form)
  end,
  filters = { { key = "form", kind = "text", default = "", label = "FILTER_form" } },
  available = function() return Client.supports("UPDATE_SHAPESHIFT_FORM") and Client.has("GetShapeshiftForm") end,
  start = function(fire)
    -- The form index now (0 for none), or nil when the client hides it.
    local function form()
      local index = GetShapeshiftForm()
      if Client.isSecret(index) then return nil end
      return Client.readNumber(index) or 0
    end
    local previous   -- the form index at the last look; nil before the world is entered
    Client.listen("PLAYER_ENTERING_WORLD", function() previous = form() end)
    Client.listen("UPDATE_SHAPESHIFT_FORM", function()
      local now = form()
      if now == nil then return end   -- hidden: judged at the next readable look
      local before = previous
      previous = now
      if before == nil or now == 0 or now == before then return end
      local name = formName(now)
      fire({ form = name }, function(filters)
        local wanted = filters and filters.form
        if type(wanted) ~= "string" or wanted == "" then return true end
        return name ~= nil and name:lower():find(wanted:lower(), 1, true) ~= nil
      end)
    end)
  end,
})

-- self.pet --------------------------------------------------------------------------------------------

-- The game puts the pet away by itself for a flight path, a vehicle or the player's death, and brings
-- the same pet back after; that pet never left, so its return within this long is not a new pet.
local PET_AWAY_SECONDS = 300

-- Whether the client answers yes to fn("player"); false when fn is missing or the answer is hidden.
local function playerIs(fn)
  if type(fn) ~= "function" then return false end
  return Client.readable((fn("player"))) and true or false
end

-- Whether the game, not the player, has just put the pet away.
local function petPutAway()
  return playerIs(rawget(_G, "UnitOnTaxi")) or playerIs(rawget(_G, "UnitInVehicle"))
    or playerIs(rawget(_G, "UnitHasVehicleUI")) or playerIs(rawget(_G, "UnitIsDead"))
    or playerIs(rawget(_G, "UnitIsGhost"))
end

local function petName()
  if not Client.readable(UnitExists("pet")) then return nil end
  return readString((UnitName("pet")))
end

Moments.define({
  type = "self.pet", group = "self", family = "routine", label = "MOMENT_self.pet",
  sentence = Moments.plain("MOMENT_SENTENCE_self.pet"),
  available = function() return Client.supports("UNIT_PET") end,
  start = function(fire)
    local present   -- whether a pet was there at the last look; nil before the world is entered
    local name      -- the pet's name at the last look, while one was there
    local away      -- { name, at } of the pet the game put away, until it is back or a new one comes
    Client.listen("PLAYER_ENTERING_WORLD", function()
      present = Client.readable(UnitExists("pet")) and true or false
      name = petName()
    end)
    Client.listenUnit("UNIT_PET", "player", function(unit)
      if unit ~= "player" then return end
      local now = Client.readable(UnitExists("pet")) and true or false
      local before, lastName = present, name
      present, name = now, petName()
      if before and not now then
        away = (lastName and petPutAway()) and { name = lastName, at = GetTime() } or nil
        return
      end
      if before ~= false or not now then return end
      local back = away and name == away.name and GetTime() - away.at < PET_AWAY_SECONDS
      away = nil
      if not back then fire({}) end
    end)
  end,
})

-- self.drunk ------------------------------------------------------------------------------------------

-- In WoW's GlobalStrings, DRUNK_MESSAGE_SELF1 is sobering up and SELF2..4 are tipsy, drunk, smashed.
local STAGES = { [2] = "tipsy", [3] = "drunk", [4] = "smashed" }

Moments.define({
  type = "self.drunk", group = "self", family = "milestone", label = "MOMENT_self.drunk",
  sentence = function(filters)
    local stage = Moments.filterChoice(filters, "stage")
    return ns.L("MOMENT_SENTENCE_self.drunk" .. (stage and ("_" .. stage) or ""))
  end,
  filters = { { key = "stage", kind = "choice", default = "any", choices = { "any", "tipsy", "drunk", "smashed" }, label = "FILTER_stage" } },
  available = function()
    if not Client.supports("CHAT_MSG_SYSTEM") then return false end
    for i = 1, 4 do
      if not Moments.matcherFor(_G["DRUNK_MESSAGE_SELF" .. i]) then return false end
    end
    return true
  end,
  start = function(fire)
    local exact, matchers = {}, {}
    for i = 2, 4 do
      local raw = rawget(_G, "DRUNK_MESSAGE_SELF" .. i)
      if type(raw) == "string" and raw ~= "" then
        if raw:find("%", 1, true) then
          matchers[#matchers + 1] = { stage = STAGES[i], match = Moments.matcherFor(raw) }
        else
          exact[raw] = STAGES[i]
        end
      end
    end
    Client.listen("CHAT_MSG_SYSTEM", function(text)
      if not Moments.wanted("self.drunk") then return end
      local message = readString(text)
      if not message then return end
      local stage = exact[message]
      if not stage then
        for _, entry in ipairs(matchers) do
          if entry.match(message) then stage = entry.stage break end
        end
      end
      if not stage then return end
      fire({ stage = stage }, function(filters)
        local wanted = filters and filters.stage
        return wanted == nil or wanted == "" or wanted == "any" or wanted == stage
      end)
    end)
  end,
})

-- self.afkReturn --------------------------------------------------------------------------------------

Moments.define({
  type = "self.afkReturn", group = "self", family = "routine", label = "MOMENT_self.afkReturn",
  sentence = Moments.plain("MOMENT_SENTENCE_self.afkReturn"),
  available = function() return Client.supports("PLAYER_FLAGS_CHANGED") and Client.has("UnitIsAFK") end,
  start = function(fire)
    local look = transition(function() return Client.readable(UnitIsAFK("player")) and true or false end, false, fire)
    Client.listenUnit("PLAYER_FLAGS_CHANGED", "player", function(unit) if unit == "player" then look() end end)
  end,
})

-- self.eat --------------------------------------------------------------------------------------------

-- Well-known Food and Drink aura spells, matched by the aura's spell id where the client gives one
-- and by the spells' own names (read from the client, so in every game language). "Food & Drink"
-- is both. Aura icons are file ids, not names, so they say nothing here.
local FOOD_SPELLS = { 433, 434, 435, 192002 }
local DRINK_SPELLS = { 430, 431, 432, 1133, 1135, 1137, 167152, 192002 }
local FOOD_IDS, DRINK_IDS = {}, {}
for _, id in ipairs(FOOD_SPELLS) do FOOD_IDS[id] = true end
for _, id in ipairs(DRINK_SPELLS) do DRINK_IDS[id] = true end

local function nameSet(ids)
  local set, any = {}, false
  for _, id in ipairs(ids) do
    local name = Client.spellName(id)
    if name then set[name:lower()] = true any = true end
  end
  return set, any
end

local foodDrinkNames   -- { food = set, drink = set }, built once the client can name the spells
local function auraNames()
  if foodDrinkNames then return foodDrinkNames end
  local food, haveFood = nameSet(FOOD_SPELLS)
  local drink, haveDrink = nameSet(DRINK_SPELLS)
  if haveFood or haveDrink then foodDrinkNames = { food = food, drink = drink } end
  return foodDrinkNames or { food = {}, drink = {} }
end

-- Whether an aura is food and whether it is drink (both for "Food & Drink").
local function kindOf(name, spellId)
  local known = auraNames()
  local lowered = name:lower()
  return FOOD_IDS[spellId] or known.food[lowered] or false, DRINK_IDS[spellId] or known.drink[lowered] or false
end

-- The name (false when hidden) and spell id of the player's helpful aura at index i, or nil past the
-- last aura.
local function readAura(modern, i)
  if modern then
    local data = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
    if not data then return nil end
    return readString(data.name) or false, Client.readNumber(data.spellId)
  end
  local auraName = UnitAura("player", i, "HELPFUL")
  if not auraName then return nil end
  return readString(auraName) or false, nil
end

local MAX_AURAS = 255   -- a safe upper bound: the scan stops at the last aura

-- Which of food and drink the player's helpful auras show, or nil when the auras cannot be read.
local function eating()
  local state = { food = false, drink = false }
  local modern = Client.has("C_UnitAuras.GetAuraDataByIndex")
  if not modern and not UnitAura then return nil end
  for i = 1, MAX_AURAS do
    local ok, name, spellId = pcall(readAura, modern, i)
    if not ok then return nil end
    if name == nil then break end
    if name == false then return nil end   -- restricted: skip silently
    local food, drink = kindOf(name, spellId)
    if food then state.food = true end
    if drink then state.drink = true end
  end
  return state
end

Moments.define({
  type = "self.eat", group = "self", family = "routine", label = "MOMENT_self.eat",
  sentence = function(filters)
    local kind = Moments.filterChoice(filters, "kind")
    return ns.L("MOMENT_SENTENCE_self.eat" .. (kind and ("_" .. kind) or ""))
  end,
  filters = { { key = "kind", kind = "choice", default = "any", choices = { "any", "food", "drink" }, label = "FILTER_eatKind" } },
  available = function()
    return Client.supports("UNIT_AURA") and (Client.has("C_UnitAuras.GetAuraDataByIndex") or Client.has("UnitAura"))
  end,
  start = function(fire)
    local previous   -- the state at the last good look; nil until one is read
    local entered = false
    -- Every aura scan is skipped while no eat moment is switched on, and the state is forgotten
    -- then: the first look after one is switched on only seeds it, so nothing eaten before fires.
    local function wanted()
      if Moments.wanted("self.eat") then return true end
      previous = nil
      return false
    end
    Client.listen("PLAYER_ENTERING_WORLD", function()
      entered = true
      previous = wanted() and eating() or nil
    end)
    -- Nobody eats in combat, where auras change most: the scan waits until combat ends, and is
    -- taken again then, so food the fight broke off is gone from the state before the next meal.
    Client.listen("PLAYER_REGEN_ENABLED", function()
      if not entered or not wanted() then return end
      local now = eating()
      if now then previous = now end
    end)
    Client.listenUnit("UNIT_AURA", "player", function(unit, info)
      if unit ~= "player" or not entered or not wanted() or Client.readable(UnitAffectingCombat("player")) then return end
      if previous and not Client.auraListChanged(info) then return end   -- only a refresh: nothing eaten
      local now = eating()
      if not now then return end
      local before = previous
      previous = now
      if not before then return end   -- the entry look was unreadable: this one only seeds the state
      local gained = { food = now.food and not before.food, drink = now.drink and not before.drink }
      if not (gained.food or gained.drink) then return end
      fire({ eatKind = gained.drink and "drink" or "food" }, function(filters)
        local wantedKind = filters and filters.kind
        return wantedKind == nil or wantedKind == "" or wantedKind == "any" or gained[wantedKind] == true
      end)
    end)
  end,
})

-- self.idle -------------------------------------------------------------------------------------------

local IDLE_POLL_SECONDS = 5
local IDLE_MINUTES_DEFAULT, IDLE_MINUTES_MIN, IDLE_MINUTES_MAX = 2, 1, 30

-- Doing something: moving, casting or channeling, or in combat. A reading the client hides (the
-- speed while casting on the newest clients) is simply not counted; the cast check covers that case.
local function castingWith(fn)
  if type(fn) ~= "function" then return false end
  local ok, name = pcall(fn, "player")
  -- A cast the client hides is still a cast; the secret is never tested for truth.
  return ok and (Client.isSecret(name) or name ~= nil)
end

local function doingSomething()
  if type(GetUnitSpeed) == "function" then
    local ok, speed = pcall(GetUnitSpeed, "player")
    if ok and (Client.readNumber(speed) or 0) > 0 then return true end
  end
  if Client.readable(UnitAffectingCombat("player")) then return true end
  return castingWith(UnitCastingInfo) or castingWith(UnitChannelInfo)
end

Moments.define({
  type = "self.idle", group = "self", family = "routine", label = "MOMENT_self.idle",
  sentence = function(filters)
    return ns.L("MOMENT_SENTENCE_self.idle", Moments.filterNumber(filters, "minutes") or IDLE_MINUTES_DEFAULT)
  end,
  filters = { { key = "minutes", kind = "number", min = IDLE_MINUTES_MIN, max = IDLE_MINUTES_MAX,
                default = IDLE_MINUTES_DEFAULT, label = "FILTER_minutes" } },
  available = function() return Client.has("GetUnitSpeed") and Client.has("C_Timer.NewTicker") end,
  start = function(fire)
    local idleSince   -- GetTime() when the player last did something; nil while doing something
    local firedAt = {}   -- [momentId] = GetTime() it last fired in this idle stretch
    local function resetIdle()
      idleSince = nil
      if next(firedAt) then wipe(firedAt) end
    end
    Client.listen("PLAYER_ENTERING_WORLD", resetIdle)
    Client.every(IDLE_POLL_SECONDS, function()
      if not ns.Store.ready() then return end
      if not Moments.wanted("self.idle") then
        resetIdle()
        return
      end
      local now = GetTime()
      if doingSomething() then
        resetIdle()
        return
      end
      if not idleSince then idleSince = now return end
      local due
      for _, moment in ipairs(ns.Store.voice().moments) do
        if moment.type == "self.idle" and moment.enabled then
          -- Held to the filter's range: an imported pack's 0 would speak on every look.
          local minutes = tonumber(moment.filters and moment.filters.minutes) or IDLE_MINUTES_DEFAULT
          local waitSeconds = math.max(IDLE_MINUTES_MIN, math.min(IDLE_MINUTES_MAX, minutes)) * 60
          local last = firedAt[moment.id]
          if now - idleSince >= waitSeconds and (not last or now - last >= waitSeconds) then
            firedAt[moment.id] = now
            due = due or {}
            due[moment.filters] = true
          end
        end
      end
      if due then fire({}, function(filters) return due[filters] == true end) end
    end)
  end,
})

-- self.levelUp ----------------------------------------------------------------------------------------

Moments.define({
  type = "self.levelUp", group = "self", family = "milestone", label = "MOMENT_self.levelUp",
  sentence = Moments.plain("MOMENT_SENTENCE_self.levelUp"),
  available = function() return Client.supports("PLAYER_LEVEL_UP") end,
  start = function(fire)
    Client.listen("PLAYER_LEVEL_UP", function(level)
      -- UnitLevel can lag behind this event, so the new level travels in ctx.
      fire({ level = tonumber(Client.readable(level)) })
    end)
  end,
})
