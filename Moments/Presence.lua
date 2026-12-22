local _, ns = ...

-- Presence moments: whether the character is alone, in company, or in a crowd. Presence is
-- inferred from the players heard speaking or emoting nearby (a rolling window of unique chat
-- senders) and from group membership. A player who never speaks or emotes is invisible to this:
-- the game offers no way to enumerate nearby strangers. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments

local POLL_SECONDS = 1
local pollers, ticker = {}, nil
local function poll(fn)
  pollers[#pollers + 1] = ns.Guard.wrap(fn, "Presence.poll")
  if not ticker then
    ticker = Client.every(POLL_SECONDS, function()
      for i = 1, #pollers do pollers[i]() end
    end)
  end
end

local PRESENT_SECONDS = 60
local ALONE_SECONDS = 30
local CROWD_THRESHOLD = 5

local heard = {}        -- [bareName] = GetTime() of their last word or emote
local groupMembers = {} -- [bareName] = true for each party/raid member

local function bare(name)
  name = Client.readString(name)
  if not name then return nil end
  return (name:gsub("%-.*$", ""))
end

local function myName()
  return bare((UnitName("player")))
end

local function isMe(name)
  local mine = myName()
  return mine ~= nil and name == mine
end

local function rebuildGroup()
  wipe(groupMembers)
  if not (type(IsInGroup) == "function" and Client.readable(IsInGroup())) then return end
  local prefix, count = "party", 4
  if type(IsInRaid) == "function" and Client.readable(IsInRaid()) then prefix, count = "raid", 40 end
  for i = 1, count do
    local unit = prefix .. i
    if UnitExists(unit) and Client.readBool(UnitIsPlayer(unit)) == true
        and Client.readBool(UnitIsUnit(unit, "player")) ~= true then
      local name = bare((UnitName(unit)))
      if name then groupMembers[name] = true end
    end
  end
end

local function presentCount()
  local now = GetTime()
  local count, seen = 0, {}
  for name, at in pairs(heard) do
    if now - at > PRESENT_SECONDS then
      heard[name] = nil
    elseif not isMe(name) and not seen[name] then
      seen[name] = true
      count = count + 1
    end
  end
  for name in pairs(groupMembers) do
    if not seen[name] then
      seen[name] = true
      count = count + 1
    end
  end
  return count
end

-- Chat listeners and the group roster watch, registered once for all presence moments.
local listening = false
local function startListening()
  if listening then return end
  listening = true
  local function hearSender(sender)
    local name = bare(sender)
    if not name or isMe(name) then return end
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
  end)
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
    Client.listen("PLAYER_ENTERING_WORLD", function() aloneSince = nil end)
    poll(function()
      if not Moments.wanted("social.alone") then aloneSince = nil return end
      local count = presentCount()
      if count > 0 then aloneSince = nil return end
      local now = GetTime()
      if not aloneSince then aloneSince = now return end
      if now - aloneSince < ALONE_SECONDS then return end
      aloneSince = now
      fire({ presence = "alone", presentCount = 0 })
    end)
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
    Client.listen("PLAYER_ENTERING_WORLD", function() wasAlone = nil end)
    poll(function()
      if not Moments.wanted("social.company") then wasAlone = nil return end
      local count = presentCount()
      local alone = count == 0
      if wasAlone == true and not alone then
        fire({ presence = "company", presentCount = count })
      end
      wasAlone = alone
    end)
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
    Client.listen("PLAYER_ENTERING_WORLD", function() wipe(above) end)
    poll(function()
      if not Moments.wanted("social.crowd") then wipe(above) return end
      local count = presentCount()
      for _, moment in ipairs(ns.Store.voice().moments) do
        if moment.type == "social.crowd" and moment.enabled then
          local threshold = Moments.filterNumber(moment.filters, "threshold") or CROWD_DEFAULT
          local isAbove = count >= threshold
          if isAbove and above[moment.id] == false then
            fire({ presence = "crowd", presentCount = count }, function(filters)
              return filters == moment.filters
            end)
          end
          above[moment.id] = isAbove
        end
      end
    end)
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
    Client.listen("PLAYER_ENTERING_WORLD", function() wasCompany = nil end)
    poll(function()
      if not Moments.wanted("social.aloneAgain") then wasCompany = nil return end
      local count = presentCount()
      local company = count > 0
      if wasCompany == true and not company then
        fire({ presence = "alone", presentCount = 0 })
      end
      wasCompany = company
    end)
  end,
})
