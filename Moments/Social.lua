local _, ns = ...

-- Social moments: emotes and words aimed at the player, groups, trades and duels. Lua 5.1 only.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for something that was already true when the addon loaded or the world was entered.
-- Chat text can be unreadable by addons (restricted values); an unreadable message is ignored.
local Client, Moments = ns.Client, ns.Moments

local DUEL_REQUEST_SECONDS = 60

local function bare(name)
  if type(name) ~= "string" then return nil end
  return (name:gsub("%-.*$", ""))
end

local function readable(value)
  if _G.issecretvalue and _G.issecretvalue(value) then return false end
  return true
end

-- A chat string the addon may read, or nil.
local function readString(value)
  local ok, text = pcall(function()
    if type(value) ~= "string" or not readable(value) then return nil end
    return value
  end)
  return ok and text or nil
end

local function myName()
  return bare((UnitName("player")))
end

local function isMe(sender)
  local mine = myName()
  return mine ~= nil and bare(sender) == mine
end

-- The unit token a name stands for, or nil.
local function unitFor(name)
  local wanted = bare(name)
  if not wanted or wanted == "" then return nil end
  for _, unit in ipairs({ "target", "mouseover" }) do
    if UnitExists(unit) and bare((UnitName(unit))) == wanted then return unit end
  end
end

local function isWordChar(char)
  return char:find("^[%w_]") ~= nil or char:byte() >= 128
end

-- Whole-word, case-insensitive: the word is not touched by a letter, digit or UTF-8 byte on either side.
local function hasWord(text, word)
  if type(word) ~= "string" or word == "" then return false end
  text, word = text:lower(), word:lower()
  local pos = 1
  while true do
    local a, b = text:find(word, pos, true)
    if not a then return false end
    local before, after = a > 1 and text:sub(a - 1, a - 1), b < #text and text:sub(b + 1, b + 1)
    if not (before and isWordChar(before)) and not (after and isWordChar(after)) then return true end
    pos = a + 1
  end
end

-- Pattern from a client global string -----------------------------------------------------------------

-- Turns "%1$s has defeated %2$s" into a pattern and the position each capture stands for.
-- Returns nil when the string is missing. The returned function gives the values by position.
local function matcherFor(format)
  if type(format) ~= "string" or format == "" then return nil end
  local parts, order, pos, count = { "^" }, {}, 1, 0
  local function literal(text) parts[#parts + 1] = (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
  while true do
    local at = format:find("%", pos, true)
    if not at then literal(format:sub(pos)) break end
    literal(format:sub(pos, at - 1))
    if format:sub(at + 1, at + 1) == "%" then
      literal("%")
      pos = at + 2
    else
      local _, stop, number, kind = format:find("^(%d*)%$?([sd])", at + 1)
      if not stop then literal("%") pos = at + 1
      else
        count = count + 1
        order[count] = tonumber(number) or count
        parts[#parts + 1] = kind == "d" and "(%d+)" or "(.-)"
        pos = stop + 1
      end
    end
  end
  parts[#parts + 1] = "$"
  local pattern = table.concat(parts)
  return function(message)
    local found = { message:match(pattern) }
    if #found == 0 then return nil end
    local byPosition = {}
    if count == 0 then return byPosition end   -- no placeholders: a match returns the whole text
    for i, value in ipairs(found) do byPosition[order[i]] = value end
    return byPosition
  end
end
Moments.matcherFor = matcherFor   -- Self.lua builds its drunk patterns the same way

-- social.emoteAtMe ----------------------------------------------------------------------------------

Moments.define({
  type = "social.emoteAtMe", group = "social", family = "social", label = "MOMENT_social.emoteAtMe",
  sentence = function(filters)
    local emote = Moments.filterText(filters, "emote")
    return ns.L("MOMENT_SENTENCE_social.emoteAtMe" .. (emote and "Named" or ""), emote)
  end, tags = { "friendlyTarget" },
  filters = { { key = "emote", kind = "text", default = "", label = "FILTER_emote" } },
  available = function() return Client.supports("CHAT_MSG_TEXT_EMOTE") end,
  start = function(fire)
    Client.listen("CHAT_MSG_TEXT_EMOTE", function(text, sender)
      local ok, message, from = pcall(function() return readString(text), readString(sender) end)
      if not ok or not message or not from or from == "" or isMe(from) then return end
      local aimed = hasWord(message, ns.L("YOU")) or hasWord(message, myName())
      if not aimed then return end
      fire({ targetName = from, targetUnit = unitFor(from) }, function(filters)
        local wanted = filters and filters.emote
        if type(wanted) == "string" and wanted ~= "" and not message:lower():find(wanted:lower(), 1, true) then return false end
        return true
      end)
    end)
  end,
})

-- social.nameSpoken -----------------------------------------------------------------------------------

local function listOf(words)
  local out = {}
  if type(words) ~= "string" then return out end
  for word in words:gmatch("[^,]+") do
    word = word:match("^%s*(.-)%s*$")
    if word ~= "" then out[#out + 1] = word end
  end
  return out
end

-- The names the player answers to: the game name and the first word of the RP name.
local function ownNames()
  local names = { myName() }
  local rp = ns.Persona.myName()
  if rp then names[#names + 1] = rp:match("%S+") end
  return names
end

local function anyWord(text, words)
  for _, word in ipairs(words) do
    if hasWord(text, word) then return true end
  end
  return false
end

Moments.define({
  type = "social.nameSpoken", group = "social", family = "social", label = "MOMENT_social.nameSpoken",
  sentence = function(filters)
    local words = Moments.filterText(filters, "words")
    return ns.L("MOMENT_SENTENCE_social.nameSpoken" .. (words and "Words" or ""), words)
  end, tags = { "friendlyTarget" },
  filters = { { key = "words", kind = "text", default = "", label = "FILTER_words" } },
  available = function() return Client.supports("CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE") end,
  start = function(fire)
    local function heard(text, sender)
      local ok, message, from = pcall(function() return readString(text), readString(sender) end)
      if not ok or not message or not from or from == "" or isMe(from) then return end
      local named = anyWord(message, ownNames())
      local any = named
      if not any then
        for _, moment in ipairs(ns.Store.voice().moments) do
          if moment.type == "social.nameSpoken" and moment.enabled and anyWord(message, listOf(moment.filters and moment.filters.words)) then
            any = true
          end
        end
      end
      if not any then return end
      fire({ targetName = from, targetUnit = unitFor(from) }, function(filters)
        local words = listOf(filters and filters.words)
        return named or anyWord(message, words)
      end)
    end
    for _, event in ipairs({ "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE" }) do Client.listen(event, heard) end
  end,
})

-- Groups --------------------------------------------------------------------------------------------

local function groupMoment(momentType, joining)
  Moments.define({
    type = momentType, group = "social", family = "social", label = "MOMENT_" .. momentType, sentence = Moments.plain("MOMENT_SENTENCE_" .. momentType),
    available = function() return Client.supports("GROUP_ROSTER_UPDATE") and Client.has("IsInGroup") end,
    start = function(fire)
      local previous   -- whether the player was in a group at the last look; nil before the world is entered
      Client.listen("PLAYER_ENTERING_WORLD", function() previous = IsInGroup() and true or false end)
      Client.listen("GROUP_ROSTER_UPDATE", function()
        local now = IsInGroup() and true or false
        local before = previous
        previous = now
        if before == nil or before == now then return end
        if now == joining then fire({}) end
      end)
    end,
  })
end
groupMoment("social.groupJoin", true)
groupMoment("social.groupLeave", false)

-- social.trade --------------------------------------------------------------------------------------

Moments.define({
  type = "social.trade", group = "social", family = "social", label = "MOMENT_social.trade",
  sentence = Moments.plain("MOMENT_SENTENCE_social.trade"),
  available = function() return Client.supports("TRADE_SHOW") end,
  start = function(fire)
    Client.listen("TRADE_SHOW", function()
      local name = UnitExists("npc") and UnitName("npc") or nil
      if type(name) == "string" and name ~= "" then
        fire({ targetName = name, targetUnit = "npc" })
      else
        fire({})
      end
    end)
  end,
})

-- Duels ---------------------------------------------------------------------------------------------

Moments.define({
  type = "social.duelStart", group = "social", family = "social", label = "MOMENT_social.duelStart",
  sentence = Moments.plain("MOMENT_SENTENCE_social.duelStart"),
  available = function() return Client.supports("DUEL_REQUESTED", "START_TIMER") end,
  start = function(fire)
    local challenger, asked   -- who challenged, and GetTime() when
    Client.listen("DUEL_REQUESTED", function(name)
      challenger, asked = readString(name), GetTime()
    end)
    if Client.supports("DUEL_FINISHED") then
      Client.listen("DUEL_FINISHED", function() challenger, asked = nil, nil end)
    end
    -- The countdown starts once the duel is accepted.
    Client.listen("START_TIMER", function()
      if not asked then return end
      local name, at = challenger, asked
      challenger, asked = nil, nil
      if GetTime() - at > DUEL_REQUEST_SECONDS then return end
      fire({ targetName = name, targetUnit = name and unitFor(name) or nil })
    end)
  end,
})

local function duelResult(momentType, playerWins)
  Moments.define({
    type = momentType, group = "social", family = "milestone", label = "MOMENT_" .. momentType, sentence = Moments.plain("MOMENT_SENTENCE_" .. momentType),
    available = function()
      return Client.supports("CHAT_MSG_SYSTEM") and matcherFor(_G.DUEL_WINNER_KNOCKOUT) ~= nil
    end,
    start = function(fire)
      local match = matcherFor(_G.DUEL_WINNER_KNOCKOUT)
      Client.listen("CHAT_MSG_SYSTEM", function(text)
        local ok, found = pcall(function()
          local message = readString(text)
          return message and match(message) or nil
        end)
        if not ok or not found then return end
        local winner, loser = found[1], found[2]
        if type(winner) ~= "string" or type(loser) ~= "string" then return end
        local other
        if playerWins and isMe(winner) then other = loser end
        if not playerWins and isMe(loser) then other = winner end
        if not other then return end
        fire({ targetName = other, targetUnit = unitFor(other) })
      end)
    end,
  })
end
duelResult("social.duelWon", true)
duelResult("social.duelLost", false)
