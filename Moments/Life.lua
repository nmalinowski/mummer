local _, ns = ...

-- Life moments: a pet dies, is hurt or levels up, mana runs low, a friend comes online, a new spell
-- is learned, a reputation rises, the bags fill up, a boss falls, and a critical hit or an interrupt
-- of the player's own. Each is read from an event the client has, or is left out where it lacks it,
-- and nothing fires for what was already so when the world was entered. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments
local readString, readNumber = Client.readString, Client.readNumber

local function crossesBelow(share, before, now) return before >= share and now < share end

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
local LOW_MANA_DEFAULT = 20   -- percent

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
    return ns.L("MOMENT_SENTENCE_combat.lowMana", Moments.filterNumber(filters, "below") or LOW_MANA_DEFAULT)
  end, tags = { "combat" },
  filters = { { key = "below", kind = "number", min = 5, max = 90, default = LOW_MANA_DEFAULT, label = "FILTER_below" } },
  available = function() return Client.supports("UNIT_POWER_UPDATE") and Client.has("UnitPowerMax") end,
  start = function(fire)
    local last
    Client.listen("PLAYER_ENTERING_WORLD", function() last = manaShare() end)
    Client.listenUnit("UNIT_POWER_UPDATE", "player", function(unit, kind)
      if unit ~= "player" then return end
      if kind ~= nil then
        kind = Client.readString(kind)
        if kind ~= "MANA" then return end
      end
      if not Moments.wanted("combat.lowMana") then last = nil return end
      local now = manaShare()
      local before = last
      last = now
      if not now or not before or now >= before then return end
      local voice = ns.Store.ready() and ns.Store.voice()
      local hit = false
      if voice then
        for _, moment in ipairs(voice.moments) do
          if moment.type == "combat.lowMana" and moment.enabled then
            local below = (Moments.filterNumber(moment.filters, "below") or LOW_MANA_DEFAULT) / 100
            if crossesBelow(below, before, now) then hit = true break end
          end
        end
      end
      if not hit then return end
      fire({}, function(filters)
        local below = (Moments.filterNumber(filters, "below") or LOW_MANA_DEFAULT) / 100
        return crossesBelow(below, before, now)
      end)
    end)
  end,
})

-- social.friendOnline ---------------------------------------------------------------------------------

-- The client's own "[Name] has come online." line, read with its own format string so it works in
-- any game language. The name inside the player link is the friend's.

-- The friends already online are announced as the world loads; those don't count.
local FRIENDS_SETTLE_SECONDS = 10

-- Whether name is on my friends list. Where the client can't say, everyone the message names counts.
local function isFriend(name)
  local friendList = rawget(_G, "C_FriendList")
  if type(friendList) ~= "table" then return true end
  local count = type(rawget(friendList, "GetNumFriends")) == "function" and Client.readNumber(friendList.GetNumFriends())
  local friendInfo = rawget(friendList, "GetFriendInfoByIndex")
  if not count or type(friendInfo) ~= "function" then return true end
  local wanted = name:gsub("%-.*$", ""):lower()
  for i = 1, count do
    local ok, friend = pcall(friendInfo, i)
    local friendName = ok and type(friend) == "table" and Client.readString(friend.name)
    if friendName and friendName:gsub("%-.*$", ""):lower() == wanted then return true end
  end
  return false
end

-- The name the message announces: the last plain capture, so not the link around it.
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
    local gen = 0
    Client.listen("PLAYER_ENTERING_WORLD", function()
      ready = false
      gen = gen + 1
      local mine = gen
      Client.after(FRIENDS_SETTLE_SECONDS, function()
        if gen == mine then ready = true end
      end)
    end)
    Client.listen("CHAT_MSG_SYSTEM", function(text)
      if not ready or not Moments.wanted("social.friendOnline") then return end
      local message = readString(text)
      local name = message and onlineName(message, matcher)
      if not name then return end
      if not isFriend(name) then return end   -- the game uses the same words for a guildmate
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
    -- A spec or talent swap, a dual-spec switch or a trainer visit teaches many spells at once,
    -- and a guild level teaches guild perks: none of that is learning a spell. A learned spell
    -- speaks a moment later, unless a swap came within SWAP_QUIET seconds either side, and the
    -- first of a burst speaks for all of it.
    local SETTLE, SWAP_QUIET, BURST = 1, 3, 10
    local swappedAt, pending, lastAt
    local function swapped() swappedAt = GetTime() end
    for _, event in ipairs({ "PLAYER_SPECIALIZATION_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "TRAIT_CONFIG_UPDATED" }) do
      if Client.supports(event) then Client.listen(event, swapped) end
    end
    Client.listen(learnEvent(), function(spellId, _, isGuildPerk)
      if Client.readable(isGuildPerk) == true then return end
      if not Moments.wanted("progress.newSpell") then return end
      local now = GetTime()
      if pending or (lastAt and now - lastAt < BURST) then return end
      local id = readNumber(spellId)
      pending = { spellName = id and Client.spellName(id), at = now }
      lastAt = now
      Client.after(SETTLE, function()
        local item = pending
        pending = nil
        if not item then return end
        if swappedAt and math.abs(swappedAt - item.at) <= SWAP_QUIET then return end
        fire({ spellName = item.spellName })
      end)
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

local LAST_BAG = 4   -- bag 0 is the backpack, 1 to 4 the bags worn

local function freeSlots()
  local freeSlotsIn = Client.has("C_Container.GetContainerNumFreeSlots") and C_Container.GetContainerNumFreeSlots
    or rawget(_G, "GetContainerNumFreeSlots")
  if type(freeSlotsIn) ~= "function" then return nil end
  local free = 0
  for bag = 0, LAST_BAG do
    local ok, slots, family = pcall(freeSlotsIn, bag)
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
    Client.listen("PLAYER_ENTERING_WORLD", function() local free = freeSlots(); full = free and free == 0 end)
    Client.listen("BAG_UPDATE_DELAYED", function()
      -- The state is kept while the moment is off, so switching it on with full bags does not
      -- speak on the next bag change.
      local free = freeSlots()
      if free == nil then return end
      local before = full
      full = free == 0
      if before == false and full and Moments.wanted("world.bagsFull") then fire({}) end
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

-- self.petLowHealth -----------------------------------------------------------------------------------

local PET_LOW_HEALTH_DEFAULT = 30   -- percent

-- The pet's health as a share of its most, or nil with no living pet or where the client hides it.
local function petHealthShare()
  if not Client.readable(UnitExists("pet")) or Client.readable(UnitIsDead("pet")) then return nil end
  local most = readNumber(UnitHealthMax("pet"))
  if not most or most <= 0 then return nil end
  local now = readNumber(UnitHealth("pet"))
  if not now then return nil end
  return now / most
end

Moments.define({
  type = "self.petLowHealth", group = "self", family = "alarm", label = "MOMENT_self.petLowHealth",
  sentence = function(filters)
    return ns.L("MOMENT_SENTENCE_self.petLowHealth", Moments.filterNumber(filters, "below") or PET_LOW_HEALTH_DEFAULT)
  end, tags = { "combat" },
  filters = { { key = "below", kind = "number", min = 5, max = 90, default = PET_LOW_HEALTH_DEFAULT, label = "FILTER_petBelow" } },
  -- Clients with secret values hide the pet's health (UnitHealth("pet") is secret), so it could never fire there.
  available = function() return not Client.secretValues() and Client.supports("UNIT_HEALTH", "UNIT_PET") end,
  start = function(fire)
    local last
    local function look()
      if not Moments.wanted("self.petLowHealth") then last = nil return end
      local now = petHealthShare()
      local before = last
      last = now
      if not now or not before or now >= before then return end
      local voice = ns.Store.ready() and ns.Store.voice()
      local hit = false
      if voice then
        for _, moment in ipairs(voice.moments) do
          if moment.type == "self.petLowHealth" and moment.enabled then
            local below = (Moments.filterNumber(moment.filters, "below") or PET_LOW_HEALTH_DEFAULT) / 100
            if crossesBelow(below, before, now) then hit = true break end
          end
        end
      end
      if not hit then return end
      fire({}, function(filters)
        local below = (Moments.filterNumber(filters, "below") or PET_LOW_HEALTH_DEFAULT) / 100
        return crossesBelow(below, before, now)
      end)
    end
    Client.listen("PLAYER_ENTERING_WORLD", function() last = petHealthShare() end)
    Client.listenUnit("UNIT_HEALTH", "pet", look)
    -- A new pet starts afresh: its health is not a drop from the last one's.
    Client.listenUnit("UNIT_PET", "player", function() last = petHealthShare() end)
  end,
})

-- self.petLevelUp -------------------------------------------------------------------------------------

-- The pet's GUID and level, or nil with no pet or where the client hides them.
local function petLevel()
  if not Client.readable(UnitExists("pet")) then return nil, nil end
  return readString(UnitGUID("pet")), readNumber(UnitLevel("pet"))
end

Moments.define({
  type = "self.petLevelUp", group = "self", family = "milestone", label = "MOMENT_self.petLevelUp",
  sentence = Moments.plain("MOMENT_SENTENCE_self.petLevelUp"),
  available = function() return Client.supports("UNIT_LEVEL", "UNIT_PET") end,
  start = function(fire)
    local guid, level
    local function remember() guid, level = petLevel() end
    Client.listen("PLAYER_ENTERING_WORLD", remember)
    Client.listenUnit("UNIT_PET", "player", remember)
    -- The same pet one level or more higher: a pet called or swapped in is not a level-up.
    Client.listenUnit("UNIT_LEVEL", "pet", function()
      local nowGuid, nowLevel = petLevel()
      local beforeGuid, beforeLevel = guid, level
      guid, level = nowGuid, nowLevel
      if not (nowGuid and nowLevel and beforeGuid and beforeLevel) or nowGuid ~= beforeGuid or nowLevel <= beforeLevel then
        return
      end
      if Moments.wanted("self.petLevelUp") then fire({}) end
    end)
  end,
})

-- self.petHungry and self.companionOut ----------------------------------------------------------------
-- Pet care and companions, after Manners by Sacha (MIT license). A hunter's pet on Classic Era and
-- Burning Crusade grows hungry and then unhappy (GetPetHappiness: 3 happy, 2 content, 1 unhappy):
-- the moment fires each time it falls a step, so a line can remind you to feed it (Feed Pet and a
-- food it eats). A companion pet called out to follow you fires the other, where the pet journal
-- says which is out; {pet.name} names either. A companion the game puts away for a mount or a
-- loading screen and brings back is the same one: only another companion fires again.

local function happiness()
  if not (GetPetHappiness and Client.readable(UnitExists("pet"))) then return nil end
  local ok, value = pcall(GetPetHappiness)
  return ok and readNumber(value) or nil
end

Moments.define({
  type = "self.petHungry", group = "self", family = "alarm", label = "MOMENT_self.petHungry",
  sentence = Moments.plain("MOMENT_SENTENCE_self.petHungry"),
  available = function() return Client.has("GetPetHappiness") and Client.supports("UNIT_HAPPINESS", "UNIT_PET") end,
  start = function(fire)
    local last
    local function remember() last = happiness() end
    Client.listen("PLAYER_ENTERING_WORLD", remember)
    Client.listenUnit("UNIT_PET", "player", remember)
    Client.listenUnit("UNIT_HAPPINESS", "pet", function()
      local now, before = happiness(), last
      last = now
      if now and before and now < before and Moments.wanted("self.petHungry") then fire({}) end
    end)
  end,
})

local function companion()
  if not Client.has("C_PetJournal.GetSummonedPetGUID") then return nil end
  local ok, guid = pcall(C_PetJournal.GetSummonedPetGUID)
  guid = ok and readString(guid) or nil
  return guid ~= "" and guid or nil
end

Moments.define({
  type = "self.companionOut", group = "self", family = "routine", label = "MOMENT_self.companionOut",
  sentence = Moments.plain("MOMENT_SENTENCE_self.companionOut"),
  available = function() return Client.has("C_PetJournal.GetSummonedPetGUID") and Client.supports("COMPANION_UPDATE") end,
  start = function(fire)
    local last   -- the companion last out, kept while the game has it put away
    Client.listen("PLAYER_ENTERING_WORLD", function() last = companion() or last end)
    Client.listen("COMPANION_UPDATE", function()
      local now = companion()
      if not now or now == last then return end
      last = now
      if Moments.wanted("self.companionOut") then fire({}) end
    end)
  end,
})

-- combat.crit and combat.interrupt ---------------------------------------------------------------------

-- One combat-log listener serves both. The log runs for every swing and tick in a raid, so with
-- neither moment switched on it reads nothing at all, and otherwise it reads each event once and
-- returns at once for anything but the player's own damage or interrupt. Where the log is closed to
-- addons (Retail 12, Forever) or unreadable, neither moment exists.
local function logOpen()
  return Client.supports("COMBAT_LOG_EVENT_UNFILTERED") and Client.has("CombatLogGetCurrentEventInfo")
end

local DAMAGE = { SWING_DAMAGE = true, RANGE_DAMAGE = true, SPELL_DAMAGE = true }
local INTERRUPT = "SPELL_INTERRUPT"

local hearCrit, hearInterrupt        -- the fire functions, once each moment has started
local wantCrit, wantInterrupt = false, false
local playerGuid

local function refreshWanted()
  wantCrit = hearCrit ~= nil and Moments.wanted("combat.crit")
  wantInterrupt = hearInterrupt ~= nil and Moments.wanted("combat.interrupt")
end

local function onLog()
  if not (wantCrit or wantInterrupt) then return end
  -- One read: the prefix, then the suffix values the two subevents need (Lua 5.1 has no table-free
  -- way to reach the 21st value otherwise). Value 13 is the spell's name on a spell or shot, 16 the
  -- spell an interrupt stopped, and the critical flag is 18 on a swing, 21 on a spell or shot. A
  -- restricted log reads as nothing.
  local ok, _, subevent, _, sourceGuid, _, _, _, _, destName, _, _,
        _, spellNameArg, _, _, stoppedSpellArg, _, swingCritical, _, _, spellCritical = pcall(CombatLogGetCurrentEventInfo)
  if not ok then return end
  subevent = Client.readable(subevent)
  local damage = DAMAGE[subevent]
  if not ((damage and wantCrit) or (subevent == INTERRUPT and wantInterrupt)) then return end
  if not playerGuid then playerGuid = readString(UnitGUID("player")) end
  if not playerGuid or readString(sourceGuid) ~= playerGuid then return end
  if damage then
    local critical = subevent == "SWING_DAMAGE" and swingCritical or spellCritical
    if Client.readable(critical) ~= true then return end
    local spell = subevent ~= "SWING_DAMAGE" and readString(spellNameArg) or nil
    hearCrit({ targetName = readString(destName), spellName = spell })
  else
    -- {spell} is the spell that was stopped, not the one that stopped it.
    hearInterrupt({ targetName = readString(destName), spellName = readString(stoppedSpellArg) })
  end
end

local listening = false
local function listenToLog()
  refreshWanted()
  if listening then return end
  listening = true
  Client.listen("PLAYER_ENTERING_WORLD", function() playerGuid = readString(UnitGUID("player")); refreshWanted() end)
  Client.listen("COMBAT_LOG_EVENT_UNFILTERED", onLog)
  ns.Bus.on("store.changed", function(what)
    if what == "moment" or what == "voice" or what == "active" then refreshWanted() end
  end)
end

Moments.define({
  type = "combat.crit", group = "combat", family = "combat", label = "MOMENT_combat.crit",
  sentence = Moments.plain("MOMENT_SENTENCE_combat.crit"), tags = { "combat" },
  available = logOpen,
  start = function(fire) hearCrit = fire; listenToLog() end,
})

Moments.define({
  type = "combat.interrupt", group = "combat", family = "combat", label = "MOMENT_combat.interrupt",
  sentence = Moments.plain("MOMENT_SENTENCE_combat.interrupt"), tags = { "combat" },
  available = logOpen,
  start = function(fire) hearInterrupt = fire; listenToLog() end,
})
