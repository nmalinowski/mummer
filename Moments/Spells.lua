local _, ns = ...

-- The spell.cast moment: the target is captured when the cast is sent, the moment fires when
-- the cast succeeds. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments

local KEEP_SECONDS = 60

local sent = {}   -- [castGUID or spell name] = { target, spellID, name, at }

local function bare(name)
  if type(name) ~= "string" then return nil end
  return (name:gsub("%-.*$", ""))
end

-- Lower case, without a trailing rank: "Fireball (Rank 3)" and "Fireball rank 3" read as "fireball".
local function plain(name)
  if type(name) ~= "string" then return "" end
  name = name:lower():gsub("%s*%(.-%)%s*$", ""):gsub("%s+rank%s+%d+%s*$", "")
  return (name:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function remember(key, entry)
  local now = GetTime()
  for k, old in pairs(sent) do
    if now - old.at > KEEP_SECONDS then sent[k] = nil end
  end
  entry.at = now
  sent[key] = entry
end

-- The unit token a cast target name stands for, or nil.
local function unitFor(name)
  local wanted = bare(name)
  if not wanted or wanted == "" then return nil end
  for _, unit in ipairs({ "player", "target", "mouseover" }) do
    if UnitExists(unit) and bare((UnitName(unit))) == wanted then return unit end
  end
end

local function helpfulOrHarmful(spellID, name)
  local helpful, harmful
  if Client.has("C_Spell.IsSpellHelpful") and spellID then
    helpful, harmful = C_Spell.IsSpellHelpful(spellID), C_Spell.IsSpellHarmful(spellID)
  elseif IsHelpfulSpell and name then
    helpful, harmful = IsHelpfulSpell(name), IsHarmfulSpell and IsHarmfulSpell(name)
  else
    return nil, nil
  end
  return helpful and true or false, harmful and true or false
end

local function fits(filters, cast)
  filters = filters or {}
  if type(filters.spell) == "string" and filters.spell ~= "" and plain(filters.spell) ~= plain(cast.name) then return false end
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
      if target == "" then target = nil end
      local unit = unitFor(target)
      local helpful, harmful = helpfulOrHarmful(spellID, name)
      local entry = { target = target, unit = unit, spellID = spellID, name = name, helpful = helpful, harmful = harmful }
      entry.self = unit == "player" or (target == nil and helpful == true)
      if unit and unit ~= "player" then
        entry.friend = UnitIsFriend("player", unit) and true or false
        entry.enemy = UnitCanAttack("player", unit) and true or false
      end
      return entry
    end

    -- Modern: (unit, target, castGUID, spellID). Older clients: (unit, spell, rank, target).
    Client.listen("UNIT_SPELLCAST_SENT", function(unit, a, b, c)
      if unit ~= "player" then return end
      if type(c) == "number" then
        remember(b, aim(a, c, Client.spellName(c)))
      else
        remember(a, aim(c, nil, a))
      end
    end)

    -- Modern: (unit, castGUID, spellID). Older clients: (unit, spell, rank, lineID, spellID).
    Client.listen("UNIT_SPELLCAST_SUCCEEDED", function(unit, a, b, c, d)
      if unit ~= "player" then return end
      local spellID = type(b) == "number" and b or (type(d) == "number" and d or nil)
      local entry = sent[a]
      if entry and entry.done then return end   -- this cast already fired
      remember(a, { done = true })
      local name = Client.spellName(spellID) or (entry and entry.name) or (type(b) ~= "number" and type(a) == "string" and not a:find("^Cast%-") and a) or nil
      if not name then return end
      local cast = entry or aim(nil, spellID, name)
      cast.name = name
      -- The unit token is only passed on while that unit is still the one the cast was sent to.
      local unit2 = cast.unit
      if unit2 and not (UnitExists(unit2) and bare((UnitName(unit2))) == bare(cast.target)) then unit2 = nil end
      fire({ spellName = name, targetName = cast.target, targetUnit = unit2 }, function(filters) return fits(filters, cast) end)
    end)
  end,
})
