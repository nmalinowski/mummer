local _, ns = ...

-- Presence moments: whether the character is alone, in company, or in a crowd. Presence is
-- inferred from the players heard speaking or emoting nearby (a rolling window of unique chat
-- senders) and from group membership. A player who never speaks or emotes is invisible to this:
-- the game offers no way to enumerate nearby strangers. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments

local POLL_SECONDS = 1
local pollers, resetters, ticker = {}, {}, nil
local PRESENT_SECONDS = 60
local ALONE_SECONDS = 30
local CROWD_THRESHOLD = 5

local heard = {}        -- [fullName] = GetTime() of their last word or emote
local groupMembers = {} -- [fullName] = true for each party/raid member
local groupCount = 0

local partyUnits, raidUnits = {}, {}
for i = 1, 4 do partyUnits[i] = "party" .. i end
for i = 1, 40 do raidUnits[i] = "raid" .. i end

local function rebuildGroup()
  wipe(groupMembers)
  groupCount = 0
  if not (IsInGroup and Client.readable(IsInGroup())) then return end
  local units = IsInRaid and Client.readable(IsInRaid()) and raidUnits or partyUnits
  for _, unit in ipairs(units) do
    if Client.readable(UnitExists(unit)) and Client.readBool(UnitIsPlayer(unit))
        and Client.readBool(UnitIsUnit(unit, "player")) == false then
      local name = ns.Comm.fullName(UnitName(unit))
      if name and not groupMembers[name] then
        groupMembers[name] = true
        groupCount = groupCount + 1
      end
    end
  end
end

-- Prune once per tick even when no presence moments are enabled.
local function presentCount()
  local now, count = GetTime(), groupCount
  for name, at in pairs(heard) do
    if now - at > PRESENT_SECONDS then
      heard[name] = nil
    elseif not groupMembers[name] then
      count = count + 1
    end
  end
  return count
end

local PRESENCE_TYPES = { "social.alone", "social.company", "social.crowd", "social.aloneAgain" }
local anyWanted = false

local function refreshWanted()
  local active = false
  if ns.Store and ns.Store.ready() then
    for i = 1, #PRESENCE_TYPES do
      if Moments.wanted(PRESENCE_TYPES[i]) then active = true break end
    end
  end
  if not active and anyWanted then
    wipe(heard)
    for i = 1, #resetters do resetters[i]() end
  end
  anyWanted = active
end

local function poll(fn, reset)
  pollers[#pollers + 1] = ns.Guard.wrap(fn, "Presence.poll")
  if reset then resetters[#resetters + 1] = ns.Guard.wrap(reset, "Presence.reset") end
  if not ticker then
    ticker = Client.every(POLL_SECONDS, function()
      if not anyWanted then return end
      local count = presentCount()
      for i = 1, #pollers do pollers[i](count) end
    end)
  end
end

-- Chat listeners and the group roster watch, registered once for all presence moments.
local listening = false
local function startListening()
  if listening then return end
  listening = true
  local function hearSender(sender)
    if not anyWanted then return end
    local name = ns.Comm.fullName(sender)
    if not name or name == ns.Comm.me() then return end
    heard[name] = GetTime()
  end
  for _, event in ipairs({ "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE" }) do
    Client.listen(event, function(_, sender) hearSender(sender) end)
  end
  if Client.supports("GROUP_ROSTER_UPDATE") then
    Client.listen("GROUP_ROSTER_UPDATE", rebuildGroup)
  end
  Client.listen("PLAYER_ENTERING_WORLD", function()
    wipe(heard)
    rebuildGroup()
    refreshWanted()
  end)
  ns.Bus.on("store.loaded", refreshWanted)
  ns.Bus.on("store.changed", function(what)
    if what == "moment" or what == "scene" or what == "voice" or what == "active" then refreshWanted() end
  end)
  refreshWanted()
end

-- social.alone -----------------------------------------------------------------------------------

Moments.define({
  type = "social.alone", group = "social", family = "routine", label = "MOMENT_social.alone",
  sentence = Moments.plain("MOMENT_SENTENCE_social.alone"),
  available = function()
    return Client.supports("CHAT_MSG_SAY") or Client.supports("CHAT_MSG_EMOTE")
  end,
  start = function(fire)
    startListening()
    local aloneSince
    local function reset() aloneSince = nil end
    Client.listen("PLAYER_ENTERING_WORLD", reset)
    poll(function(count)
      if not Moments.wanted("social.alone") then aloneSince = nil return end
      if count > 0 then aloneSince = nil return end
      local now = GetTime()
      if not aloneSince then aloneSince = now return end
      if now - aloneSince < ALONE_SECONDS then return end
      aloneSince = now
      fire({ presence = "alone", presentCount = 0 })
    end, reset)
  end,
})

-- social.company ---------------------------------------------------------------------------------

Moments.define({
  type = "social.company", group = "social", family = "social", label = "MOMENT_social.company",
  sentence = Moments.plain("MOMENT_SENTENCE_social.company"),
  available = function()
    return Client.supports("CHAT_MSG_SAY") or Client.supports("CHAT_MSG_EMOTE")
  end,
  start = function(fire)
    startListening()
    local wasAlone
    local function reset() wasAlone = nil end
    Client.listen("PLAYER_ENTERING_WORLD", reset)
    poll(function(count)
      if not Moments.wanted("social.company") then wasAlone = nil return end
      local alone = count == 0
      if wasAlone == true and not alone then
        fire({ presence = "company", presentCount = count })
      end
      wasAlone = alone
    end, reset)
  end,
})

-- social.crowd -----------------------------------------------------------------------------------

local CROWD_MIN, CROWD_MAX, CROWD_DEFAULT = 2, 40, CROWD_THRESHOLD

Moments.define({
  type = "social.crowd", group = "social", family = "social", label = "MOMENT_social.crowd",
  sentence = function(filters)
    local n = Moments.filterNumber(filters, "threshold") or CROWD_DEFAULT
    return ns.L("MOMENT_SENTENCE_social.crowd", n)
  end,
  filters = {
    { key = "threshold", kind = "number", min = CROWD_MIN, max = CROWD_MAX,
      default = CROWD_DEFAULT, label = "FILTER_crowdThreshold" },
  },
  available = function()
    return Client.supports("CHAT_MSG_SAY") or Client.supports("CHAT_MSG_EMOTE")
  end,
  start = function(fire)
    startListening()
    local above = {}
    local function reset() wipe(above) end
    Client.listen("PLAYER_ENTERING_WORLD", reset)
    poll(function(count)
      if not Moments.wanted("social.crowd") then wipe(above) return end
      local crossed
      for _, moment in ipairs(ns.Store.voice().moments) do
        if moment.type == "social.crowd" then
          if not moment.enabled then
            above[moment.id] = nil
          else
            local threshold = Moments.filterNumber(moment.filters, "threshold") or CROWD_DEFAULT
            local isAbove = count >= threshold
            if isAbove and above[moment.id] == false then
              crossed = crossed or {}
              crossed[moment.filters] = true
            end
            above[moment.id] = isAbove
          end
        end
      end
      if crossed then
        fire({ presence = "crowd", presentCount = count }, function(filters)
          return crossed[filters] == true
        end)
      end
    end, reset)
  end,
})

-- social.aloneAgain ------------------------------------------------------------------------------

Moments.define({
  type = "social.aloneAgain", group = "social", family = "routine", label = "MOMENT_social.aloneAgain",
  sentence = Moments.plain("MOMENT_SENTENCE_social.aloneAgain"),
  available = function()
    return Client.supports("CHAT_MSG_SAY") or Client.supports("CHAT_MSG_EMOTE")
  end,
  start = function(fire)
    startListening()
    local wasCompany
    local function reset() wasCompany = nil end
    Client.listen("PLAYER_ENTERING_WORLD", reset)
    poll(function(count)
      if not Moments.wanted("social.aloneAgain") then wasCompany = nil return end
      local company = count > 0
      if wasCompany == true and not company then
        fire({ presence = "alone", presentCount = 0 })
      end
      wasCompany = company
    end, reset)
  end,
})
