local _, ns = ...

-- Moments added in 2.3.0: a pet dies, mana runs low, a friend comes online, a new spell is learned,
-- a reputation rises, the bags fill up and a boss falls. Each is read from an event every client
-- has, or is left out where the client lacks it, and nothing fires for what was already so when the
-- world was entered. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments
local readString, readNumber = Client.readString, Client.readNumber

-- self.petDies ----------------------------------------------------------------------------------------

local function petDead()
  if not Client.readable(UnitExists("pet")) then return false end
  return Client.readable(UnitIsDead("pet")) and true or false
end

Moments.define({
  type = "self.petDies", group = "self", family = "alarm", label = "MOMENT_self.petDies",
  sentence = Moments.plain("MOMENT_SENTENCE_self.petDies"),
  available = function() return Client.supports("UNIT_HEALTH", "UNIT_PET") end,
  start = function(fire)
    local dead
    local function look()
      if not Moments.wanted("self.petDies") then dead = petDead() return end
      local now = petDead()
      local before = dead
      dead = now
      if before == false and now then fire({}) end
    end
    Client.listen("PLAYER_ENTERING_WORLD", function() dead = petDead() end)
    Client.listenUnit("UNIT_HEALTH", "pet", look)
    Client.listenUnit("UNIT_PET", "player", look)
  end,
})

-- combat.lowMana --------------------------------------------------------------------------------------

local MANA = 0   -- Enum.PowerType.Mana

-- The player's mana as a share of the most they can hold, or nil when they use no mana or the client
-- hides it.
local function manaShare()
  local most = readNumber(UnitPowerMax("player", MANA))
  if not most or most <= 0 then return nil end
  local now = readNumber(UnitPower("player", MANA))
  if not now then return nil end
  return now / most
end

Moments.define({
  type = "combat.lowMana", group = "combat", family = "alarm", label = "MOMENT_combat.lowMana",
  sentence = function(filters)
    return ns.L("MOMENT_SENTENCE_combat.lowMana", Moments.filterNumber(filters, "below") or 20)
  end, tags = { "combat" },
  filters = { { key = "below", kind = "number", min = 5, max = 90, default = 20, label = "FILTER_below" } },
  available = function() return Client.supports("UNIT_POWER_UPDATE") and Client.has("UnitPowerMax") end,
  start = function(fire)
    local last
    Client.listen("PLAYER_ENTERING_WORLD", function() last = manaShare() end)
    Client.listenUnit("UNIT_POWER_UPDATE", "player", function(unit, kind)
      if unit ~= "player" or (kind ~= nil and kind ~= "MANA") then return end
      local now = manaShare()
      local before = last
      last = now
      if not now or not before or not Moments.wanted("combat.lowMana") then return end
      fire({}, function(filters)
        local below = (Moments.filterNumber(filters, "below") or 20) / 100
        return before >= below and now < below
      end)
    end)
  end,
})

-- social.friendOnline ---------------------------------------------------------------------------------

-- The client's own "[Name] has come online." line, read with its own format string so it works in
-- any game language. The name inside the player link is the friend's.
local function onlineName(message, matcher)
  local found = matcher(message)
  if not found then return nil end
  for i = #found, 1, -1 do
    local name = found[i]
    if type(name) == "string" and name ~= "" and not name:find("|", 1, true) then return name end
  end
end

Moments.define({
  type = "social.friendOnline", group = "social", family = "social", label = "MOMENT_social.friendOnline",
  sentence = function(filters)
    local name = Moments.filterText(filters, "name")
    return ns.L("MOMENT_SENTENCE_social.friendOnline" .. (name and "Named" or ""), name)
  end,
  filters = { { key = "name", kind = "text", default = "", label = "FILTER_name" } },
  available = function()
    return Client.supports("CHAT_MSG_SYSTEM") and Moments.matcherFor(_G.ERR_FRIEND_ONLINE_SS) ~= nil
  end,
  start = function(fire)
    local matcher = Moments.matcherFor(_G.ERR_FRIEND_ONLINE_SS)
    local ready = false
    -- The friends who are online already are announced as the world loads; those don't count.
    Client.listen("PLAYER_ENTERING_WORLD", function()
      ready = false
      Client.after(10, function() ready = true end)
    end)
    Client.listen("CHAT_MSG_SYSTEM", function(text)
      if not ready or not Moments.wanted("social.friendOnline") then return end
      local message = readString(text)
      local name = message and onlineName(message, matcher)
      if not name then return end
      fire({ targetName = name }, function(filters)
        local wanted = Moments.filterText(filters, "name")
        return not wanted or name:lower():find(wanted:lower(), 1, true) ~= nil
      end)
    end)
  end,
})

-- progress.newSpell -----------------------------------------------------------------------------------

-- Retail 11 renamed the event; each client listens to the one it has.
local function learnEvent()
  if Client.supports("LEARNED_SPELL_IN_SKILL_LINE") then return "LEARNED_SPELL_IN_SKILL_LINE" end
  if Client.supports("LEARNED_SPELL_IN_TAB") then return "LEARNED_SPELL_IN_TAB" end
end

Moments.define({
  type = "progress.newSpell", group = "progress", family = "milestone", label = "MOMENT_progress.newSpell",
  sentence = Moments.plain("MOMENT_SENTENCE_progress.newSpell"),
  available = function() return learnEvent() ~= nil end,
  start = function(fire)
    Client.listen(learnEvent(), function(spellId)
      local id = readNumber(spellId)
      local name = id and Client.spellName(id)
      fire({ spellName = name })
    end)
  end,
})

-- progress.reputation ---------------------------------------------------------------------------------

-- The client's own "You are now Friendly with Stormwind." line (FACTION_STANDING_CHANGED).
Moments.define({
  type = "progress.reputation", group = "progress", family = "milestone", label = "MOMENT_progress.reputation",
  sentence = function(filters)
    local name = Moments.filterText(filters, "name")
    return ns.L("MOMENT_SENTENCE_progress.reputation" .. (name and "Named" or ""), name)
  end,
  filters = { { key = "name", kind = "text", default = "", label = "FILTER_faction" } },
  available = function()
    return Client.supports("CHAT_MSG_SYSTEM") and Moments.matcherFor(_G.FACTION_STANDING_CHANGED) ~= nil
  end,
  start = function(fire)
    local matcher = Moments.matcherFor(_G.FACTION_STANDING_CHANGED)
    Client.listen("CHAT_MSG_SYSTEM", function(text)
      if not Moments.wanted("progress.reputation") then return end
      local message = readString(text)
      local found = message and matcher(message)
      if not found then return end
      local standing, faction = found[1], found[2]
      fire({ standing = standing, faction = faction }, function(filters)
        local wanted = Moments.filterText(filters, "name")
        return not wanted or (faction or ""):lower():find(wanted:lower(), 1, true) ~= nil
      end)
    end)
  end,
})

-- world.bagsFull --------------------------------------------------------------------------------------

local BAGS = 4   -- the backpack (0) and the four bags worn

local function freeSlots()
  local count = Client.has("C_Container.GetContainerNumFreeSlots") and C_Container.GetContainerNumFreeSlots
    or rawget(_G, "GetContainerNumFreeSlots")
  if type(count) ~= "function" then return nil end
  local free = 0
  for bag = 0, BAGS do
    local ok, slots, family = pcall(count, bag)
    slots, family = ok and readNumber(slots), ok and readNumber(family)
    -- Bags for one kind of thing (herbs, soul shards) are left out: a full ore bag is not full bags.
    if slots and (family == nil or family == 0) then free = free + slots end
  end
  return free
end

Moments.define({
  type = "world.bagsFull", group = "world", family = "alarm", label = "MOMENT_world.bagsFull",
  sentence = Moments.plain("MOMENT_SENTENCE_world.bagsFull"),
  available = function()
    return Client.supports("BAG_UPDATE_DELAYED")
      and (Client.has("C_Container.GetContainerNumFreeSlots") or Client.has("GetContainerNumFreeSlots"))
  end,
  start = function(fire)
    local full
    Client.listen("PLAYER_ENTERING_WORLD", function() local f = freeSlots(); full = f and f == 0 end)
    Client.listen("BAG_UPDATE_DELAYED", function()
      if not Moments.wanted("world.bagsFull") then return end
      local free = freeSlots()
      if free == nil then return end
      local before = full
      full = free == 0
      if before == false and full then fire({}) end
    end)
  end,
})

-- combat.bossKill -------------------------------------------------------------------------------------

Moments.define({
  type = "combat.bossKill", group = "combat", family = "milestone", label = "MOMENT_combat.bossKill",
  sentence = function(filters)
    local name = Moments.filterText(filters, "name")
    return ns.L("MOMENT_SENTENCE_combat.bossKill" .. (name and "Named" or ""), name)
  end,
  filters = { { key = "name", kind = "text", default = "", label = "FILTER_name" } },
  available = function() return Client.supports("ENCOUNTER_END") end,
  start = function(fire)
    Client.listen("ENCOUNTER_END", function(_, encounterName, _, _, success)
      if readNumber(success) ~= 1 then return end
      local name = readString(encounterName) or ""
      fire({ boss = name }, function(filters)
        local wanted = Moments.filterText(filters, "name")
        return not wanted or name:lower():find(wanted:lower(), 1, true) ~= nil
      end)
    end)
  end,
})
