local _, ns = ...

-- The spell.cast moment: the target is captured when the cast is sent, the moment fires when
-- the cast succeeds. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments

local KEEP_SECONDS = 60

local sent = {}   -- [castGUID or spell name] = { target, spellID, name, at }

-- A name without its realm; nil for a missing or hidden (secret) name.
local function bare(name)
  name = Client.readString(name)
  if not name then return nil end
  return (name:gsub("%-.*$", ""))
end

local BYTE_SPACE, BYTE_TAB, BYTE_CR = 32, 9, 13   -- tab to carriage return are the other spaces
local BYTE_ZERO, BYTE_NINE = 48, 57
local BYTE_CLOSE_PAREN = 41

local function isSpace(byte) return byte == BYTE_SPACE or (byte >= BYTE_TAB and byte <= BYTE_CR) end
local function isDigit(byte) return byte >= BYTE_ZERO and byte <= BYTE_NINE end

-- The position before the run of bytes ending at last that pass test (last itself when none do).
local function skipBack(text, last, test)
  while last > 0 and test(text:byte(last)) do last = last - 1 end
  return last
end

-- Lower case, without a trailing rank: "Fireball (Rank 3)" and "Fireball rank 3" read as "fireball".
-- Plain finds and byte scans only: the text may be a pasted filter of any shape.
local function plain(name)
  if type(name) ~= "string" then return "" end
  local trim = ns.Schema.trim
  name = trim(name:lower())
  if name:byte(-1) == BYTE_CLOSE_PAREN then   -- drop from the first "(" on
    local open = name:find("(", 1, true)
    if open then name = trim(name:sub(1, open - 1)) end
  end
  local beforeDigits = skipBack(name, #name, isDigit)
  if beforeDigits < #name then   -- trailing digits: "<space>rank<space>N"?
    local wordEnd = skipBack(name, beforeDigits, isSpace)
    if wordEnd < beforeDigits and wordEnd >= 4 and name:sub(wordEnd - 3, wordEnd) == "rank" then
      local beforeRank = wordEnd - 4
      local nameEnd = skipBack(name, beforeRank, isSpace)
      if nameEnd < beforeRank then name = name:sub(1, nameEnd) end
    end
  end
  return trim(name)
end

-- A moment's spell filter is normalized once per distinct string, not on every cast.
local PLAIN_CACHE_LIMIT = 256
local plainCache, cached = {}, 0
local function plainFilter(text)
  local hit = plainCache[text]
  if hit then return hit end
  if cached >= PLAIN_CACHE_LIMIT then plainCache, cached = {}, 0 end
  hit = plain(text)
  plainCache[text], cached = hit, cached + 1
  return hit
end

ns.Spells = { plain = plain }

local function remember(key, entry)
  local now = GetTime()
  for oldKey, old in pairs(sent) do
    if now - old.at > KEEP_SECONDS then sent[oldKey] = nil end
  end
  entry.at = now
  sent[key] = entry
end

local CAST_UNITS = { "player", "target", "mouseover" }

-- The unit token a cast target name stands for, or nil.
local function unitFor(name)
  local wanted = bare(name)
  if not wanted or wanted == "" then return nil end
  for i = 1, #CAST_UNITS do
    local unit = CAST_UNITS[i]
    if UnitExists(unit) and bare((UnitName(unit))) == wanted then return unit end
  end
end

local function helpfulOrHarmful(spellID, name)
  local helpful, harmful
  if Client.has("C_Spell.IsSpellHelpful") and spellID then
    helpful = C_Spell.IsSpellHelpful(spellID)
    harmful = Client.has("C_Spell.IsSpellHarmful") and C_Spell.IsSpellHarmful(spellID) or nil
  elseif IsHelpfulSpell and name then
    helpful, harmful = IsHelpfulSpell(name), IsHarmfulSpell and IsHarmfulSpell(name)
  else
    return nil, nil
  end
  return Client.readBool(helpful), Client.readBool(harmful)   -- a hidden answer is nil, unknown
end

-- Auto-repeat attacks: melee Auto Attack, the hunter's Auto Shot, wand Shoot, the Classic bow, gun
-- and crossbow Shoot and Throw. They go off by themselves every swing or shot, so a moment raised by
-- one is marked (ctx.autoAttack) and costs more of the chatter budget (Pacing.cost).
local AUTO_IDS = { 6603, 75, 5019, 3018, 2480, 7918, 7919, 2764 }
local AUTO_ID_SET = {}
for _, id in ipairs(AUTO_IDS) do AUTO_ID_SET[id] = true end
local autoNames   -- the client's own names for them, read once they can all be read

local function isAutoAttack(spellID, name)
  if spellID and AUTO_ID_SET[spellID] then return true end
  if type(name) ~= "string" then return false end
  if not autoNames then
    local names, any = {}, false
    for _, id in ipairs(AUTO_IDS) do
      local known = Client.spellName(id)
      if known then names[known] = true; any = true end
    end
    if any then autoNames = names end
    if names[name] then return true end
  elseif autoNames[name] then
    return true
  end
  local autoRepeat = rawget(_G, "IsAutoRepeatSpell")
  if type(autoRepeat) == "function" then
    local ok, auto = pcall(autoRepeat, name)
    return ok and Client.readBool(auto) == true
  end
  return false
end

local function fits(filters, cast)
  filters = filters or {}
  if type(filters.spell) == "string" and filters.spell ~= "" and plainFilter(filters.spell) ~= cast.plain then return false end
  local on = filters.on
  if on == "self" and not cast.self then return false end
  if on == "friend" and not cast.friend then return false end
  if on == "enemy" and not cast.enemy then return false end
  local kind = filters.kind
  if kind == "helpful" and cast.helpful ~= true then return false end
  if kind == "harmful" and cast.harmful ~= true then return false end
  return true
end

Moments.define({
  type = "spell.cast", group = "spell", family = "spell", label = "MOMENT_spell.cast",
  sentence = function(filters)
    local spell = Moments.filterText(filters, "spell")
    local on, kind = Moments.filterChoice(filters, "on"), Moments.filterChoice(filters, "kind")
    local what = spell or ns.L("MOMENT_SENTENCE_spell.cast_" .. (kind or "any"))
    return ns.L("MOMENT_SENTENCE_spell.cast", what) .. (on and ns.L("MOMENT_SENTENCE_spell.on_" .. on) or "")
  end,
  filters = {
    { key = "spell", kind = "text", default = "", label = "FILTER_spell" },
    { key = "on", kind = "choice", default = "any", choices = { "any", "self", "friend", "enemy" }, label = "FILTER_on" },
    { key = "kind", kind = "choice", default = "any", choices = { "any", "helpful", "harmful" }, label = "FILTER_kind" },
  },
  available = function() return Client.supports("UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED") end,
  start = function(fire)
    Client.listen("PLAYER_ENTERING_WORLD", function() wipe(sent) end)

    -- Who the cast is aimed at is settled here, at the send: by the time it lands the target
    -- may have changed, died or been cleared.
    local function aim(target, spellID, name)
      target = Client.readString(target)
      if target == "" then target = nil end
      local unit = unitFor(target)
      local helpful, harmful = helpfulOrHarmful(spellID, name)
      local entry = { target = target, unit = unit, spellID = spellID, name = name, helpful = helpful, harmful = harmful }
      entry.self = unit == "player" or (target == nil and helpful == true)
      if unit and unit ~= "player" then
        entry.friend = Client.readBool(UnitIsFriend("player", unit)) == true
        entry.enemy = Client.readBool(UnitCanAttack("player", unit)) == true
      end
      return entry
    end

    -- Modern: (unit, target, castGUID, spellID). Older clients: (unit, spell, rank, target).
    -- Every event value passes the secret check before it is compared, typed or used as a key.
    local readable = Client.readable
    Client.listenUnit("UNIT_SPELLCAST_SENT", "player", function(unit, targetOrSpell, castOrRank, spellOrTarget)
      if unit ~= "player" then return end
      if not Moments.wanted("spell.cast") then
        if next(sent) then wipe(sent) end
        return
      end
      targetOrSpell, castOrRank, spellOrTarget = readable(targetOrSpell), readable(castOrRank), readable(spellOrTarget)
      if type(spellOrTarget) == "number" then   -- modern
        local target, castGUID, spellID = targetOrSpell, castOrRank, spellOrTarget
        if castGUID ~= nil then remember(castGUID, aim(target, spellID, Client.spellName(spellID))) end
      elseif targetOrSpell ~= nil then          -- older: keyed by the spell's name
        local spell, target = targetOrSpell, spellOrTarget
        remember(spell, aim(target, nil, spell))
      end
    end)

    -- Modern: (unit, castGUID, spellID). Older clients: (unit, spell, rank, lineID, spellID).
    Client.listenUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(unit, castOrSpell, spellOrRank, _, olderSpellID)
      if unit ~= "player" then return end
      if not Moments.wanted("spell.cast") then
        if next(sent) then wipe(sent) end
        return
      end
      castOrSpell, spellOrRank, olderSpellID = readable(castOrSpell), readable(spellOrRank), readable(olderSpellID)
      if castOrSpell == nil then return end
      local modern = type(spellOrRank) == "number"
      local spellID = modern and spellOrRank or (type(olderSpellID) == "number" and olderSpellID or nil)
      local entry = sent[castOrSpell]
      if entry and entry.done then return end   -- this cast already fired
      remember(castOrSpell, { done = true })
      -- Older clients name the spell themselves; a modern cast GUID ("Cast-...") is never a name.
      local olderName = not modern and type(castOrSpell) == "string" and not castOrSpell:find("^Cast%-") and castOrSpell
      local name = Client.spellName(spellID) or (entry and entry.name) or olderName or nil
      if not name then return end
      local auto = isAutoAttack(spellID or (entry and entry.spellID), name) or nil
      -- Every cast the player starts raises a send first; a modern success with none is a spell the
      -- game set off (a proc, a talent's or an item's effect), unless it is an auto attack's next
      -- swing or a spell the player knows.
      if modern and not entry and not auto and Client.knowsSpell(spellID) ~= true then return end
      local cast = entry or aim(nil, spellID, name)
      cast.name = name
      cast.plain = plain(name)   -- once per cast, whatever the number of moments
      -- The unit token is only passed on while that unit is still the one the cast was sent to.
      local liveUnit = cast.unit
      local liveName = liveUnit and UnitExists(liveUnit) and bare((UnitName(liveUnit)))
      if liveUnit and not (liveName and liveName == bare(cast.target)) then liveUnit = nil end
      fire({ spellName = name, targetName = cast.target, targetUnit = liveUnit, autoAttack = auto },
        function(filters) return fits(filters, cast) end)
    end)
  end,
})
