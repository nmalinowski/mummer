local _, ns = ...

-- Services, after Manners: Services (Manners by Sacha, MIT license): somebody asks in chat for
-- water, a portal or a summon that you can give, and the buff back card (UI/BuffBack.lua) offers
-- it. A click targets them and casts the portal or the summoning ritual; for water it targets
-- them and casts your conjuring spell, and the trade is yours to open. An ask is offered for
-- ASK_SECONDS, and only where you know the spell. With Manners' own Services module on, Mummer
-- leaves this to Manners. Lua 5.1 only.
local Services = {}
local Client = ns.Client
local L = ns.L

Services.ASK_SECONDS = 120

-- What an ask is for, by words in it (enUS; lower case, matched as whole words).
local WORDS = {
  water = { "water", "drink", "drinks", "mana water", "refreshment", "table" },
  portal = { "port", "portal", "porting", "tele", "teleport" },
  summon = { "summon", "summons", "summ", "summoning" },
}
-- Words that make a line an ask. "can" or "any" alone is no ask ("I can port"), but "can I" is.
local ASKING = { "wtb", "lf", "lfm", "need", "anyone", "anybody", "someone", "pls", "plz", "please", "?",
  "can i", "can u", "can you", "can someone", "can anyone", "could i", "could you", "could someone" }

-- Water: the conjuring spells, the best known first (Conjure Refreshment, then Conjure Water).
local WATER = { 190336, 42955, 5504 }
local SUMMON = { 698 }   -- Ritual of Summoning
-- Portals by the words that name where they go.
local IRONFORGE = { 11416 }
local PORTALS = {
  { words = { "sw", "stormwind" }, ids = { 10059 } },
  { words = { "ironforge" }, ids = IRONFORGE },
  { words = { "darn", "darnassus" }, ids = { 11419 } },
  { words = { "exo", "exodar" }, ids = { 32266 } },
  { words = { "org", "orgrimmar", "orgri" }, ids = { 11417 } },
  { words = { "uc", "undercity" }, ids = { 11418 } },
  { words = { "tb", "thunder bluff", "thunderbluff" }, ids = { 11420 } },
  { words = { "smc", "silvermoon" }, ids = { 32267 } },
  { words = { "shatt", "shattrath" }, ids = { 33691, 35717 } },
  { words = { "dal", "dala", "dalaran" }, ids = { 53142 } },
  { words = { "oribos" }, ids = { 344597 } },
  { words = { "vald", "valdrakken" }, ids = { 395289 } },
  { words = { "dornogal" }, ids = { 446534 } },
}

local CHANNELS = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_GUILD", "CHAT_MSG_CHANNEL", "CHAT_MSG_INSTANCE_CHAT",
  "CHAT_MSG_INSTANCE_CHAT_LEADER" }

local function padList(words)
  local out = {}
  for i, word in ipairs(words) do out[i] = " " .. word .. " " end
  return out
end

local ASKING_PADDED = padList(ASKING)
local WORDS_PADDED = {
  water = padList(WORDS.water),
  portal = padList(WORDS.portal),
  summon = padList(WORDS.summon),
}
for _, portal in ipairs(PORTALS) do portal.padded = padList(portal.words) end

local asks = {}   -- newest first: { name, target, kind, spellId, spell, at }

function Services.enabled()
  return ns.Store.ready() and ns.Store.settings().services ~= false and not (ns.Manners and ns.Manners.handlesServices())
end

local function punct(c) return c == "?" and " ? " or " " end
local function padded(text) return " " .. text:lower():gsub("[%p]", punct) .. " " end

local function has(text, words)
  for i = 1, #words do
    if text:find(words[i], 1, true) then return true end
  end
  return false
end

local function firstKnown(ids)
  for _, id in ipairs(ids) do
    local name = Client.knowsSpell(id) and Client.spellName(id)
    if name then return id, name end
  end
  return nil
end

local function portalFor(text, message)
  for _, portal in ipairs(PORTALS) do
    if has(text, portal.padded) then return firstKnown(portal.ids) end
  end
  -- The abbreviation IF also reads as an ordinary word. Prefer any explicit destination.
  if text:find(" to if ", 1, true) or message:find("%f[%a]IF%f[%A]") then return firstKnown(IRONFORGE) end
end

-- What a chat line asks you for: kind, spellId, spell; or nil when it asks nothing you can give.
function Services.read(message)
  local text = padded(message)
  if not has(text, ASKING_PADDED) then return nil end
  if has(text, WORDS_PADDED.summon) then
    local id, name = firstKnown(SUMMON)
    if id then return "summon", id, name end
  end
  if has(text, WORDS_PADDED.portal) then
    local id, name = portalFor(text, message)
    if id then return "portal", id, name end
  end
  if has(text, WORDS_PADDED.water) then
    local id, name = firstKnown(WATER)
    if id then return "water", id, name end
  end
  return nil
end

local function prune(now)
  while #asks > 0 and now - asks[#asks].at > Services.ASK_SECONDS do asks[#asks] = nil end
end

-- The asks still standing, newest first.
function Services.asks()
  prune(GetTime())
  local out = {}
  for i, ask in ipairs(asks) do out[i] = ask end
  return out
end

function Services.letGo(ask)
  for i, one in ipairs(asks) do
    if one == ask then table.remove(asks, i) break end
  end
  ns.Bus.emit("services.changed")
end

-- Somebody's chat line: an ask you can answer becomes one, replacing their earlier one.
function Services.heard(message, sender)
  if not Services.enabled() then return end
  local _, class = UnitClass("player")
  class = Client.readString(class)
  if class ~= "MAGE" and class ~= "WARLOCK" then return end
  message, sender = Client.readString(message), Client.readString(sender)
  if not (message and sender and sender ~= "") then return end
  local kind, spellId, spell = Services.read(message)
  if not kind then return end
  local full = ns.Comm.fullName(sender)
  if full == ns.Comm.me() then return end
  -- A summon brings somebody to you: only for your own party or raid, never a stranger in chat.
  if kind == "summon" and not ns.Comm.inGroup(full) then return end
  local now = GetTime()
  prune(now)
  for i = #asks, 1, -1 do if asks[i].name == full then table.remove(asks, i) end end
  -- Somebody of your own realm is targeted by name alone, as /targetexact finds them.
  local short = sender:match("^([^%-]+)") or sender
  local target = ns.Comm.fullName(short) == full and short or sender
  table.insert(asks, 1, { name = full, target = target, kind = kind, spellId = spellId, spell = spell, at = now })
  ns.Bus.emit("services.changed")
end

-- The macro a press runs for an ask: target them and cast; give your own target back after a
-- portal or a summon. Water stays targeted, for the trade.
function Services.macro(ask, hadTarget)
  local lines = { "/targetexact " .. ask.target, "/cast " .. ask.spell }
  if ask.kind ~= "water" then lines[#lines + 1] = hadTarget and "/targetlasttarget" or "/cleartarget" end
  return table.concat(lines, "\n")
end

for _, event in ipairs(CHANNELS) do
  ns.Client.listen(event, function(message, sender, _, _, _, _, _, id)
    if not Services.enabled() then return end
    if event == "CHAT_MSG_CHANNEL" then
      local _, class = UnitClass("player")
      class = Client.readString(class)
      if class ~= "MAGE" and class ~= "WARLOCK" then return end
      if ns.Tongue.channelData(Client.readString(message), Client.readNumber(id)) then return end
    end
    Services.heard(message, sender)
  end)
end

ns.Services = Services
