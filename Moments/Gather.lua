local _, ns = ...

-- The gather moment: fires once per gathering cast, at the send, so a line primed outdoors goes out
-- on the release of the key or click that started the cast. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments

-- Gathering cast spell ids by skill, every rank and expansion, from the game's public spell data.
-- The name fallback below catches any id this list misses.
local GATHER_SPELL_IDS = {
  herbalism = { 2366, 2368, 3570, 11993, 28695, 50300, 74519, 110413, 158745, 195114, 265819, 309780, 366252, 423395 },
  mining    = { 2575, 2576, 3564, 10248, 29354, 50310, 74517, 102161, 158754, 195122, 265837, 309835, 366260, 423341 },
  skinning  = { 8613, 8617, 8618, 10768, 32678, 50305, 74522, 102216, 158756, 194174, 265861, 308564, 366259, 423342 },
  fishing   = { 7620, 7731, 7732, 18248, 33095, 51294, 88868, 110410, 131474, 158743, 271990, 377895, 405256 },
}

local skillById = {}
for skill, list in pairs(GATHER_SPELL_IDS) do
  for _, id in ipairs(list) do skillById[id] = skill end
end

local KEEP_SECONDS = 60    -- how long a fired cast is remembered, so its second event is not heard again
local skillByName          -- [lower case localized name] = skill, built when first needed
local counted = {}         -- [castGUID] = GetTime() of the cast already fired

local function skillsByName()
  if skillByName then return skillByName end
  local built, any = {}, false
  for id, skill in pairs(skillById) do
    local name = Client.spellName(id)
    if name then built[name:lower()] = skill; any = true end
  end
  if any then skillByName = built end   -- an empty answer may only mean the spell data is not loaded yet
  return built
end

local function skillOf(spellID, name)
  if skillById[spellID] then return skillById[spellID] end
  return name and skillsByName()[name:lower()] or nil
end

Moments.define({
  type = "gather", group = "gather", family = "gather", label = "MOMENT_gather",
  sentence = function(filters)
    local skill = Moments.filterChoice(filters, "skill")
    return ns.L("MOMENT_SENTENCE_gather" .. (skill and ("_" .. skill) or ""))
  end,
  filters = {
    { key = "skill", kind = "choice", default = "any", choices = { "any", "herbalism", "mining", "skinning", "fishing" }, label = "FILTER_skill" },
  },
  available = function() return Client.supports("UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED") end,
  start = function(fire)
    Client.listen("PLAYER_ENTERING_WORLD", function() wipe(counted) end)

    local function gathered(castGUID, spellID)
      if not Moments.wanted("gather") then return end
      local name = Client.spellName(spellID)
      local skill = skillOf(spellID, name)
      if not skill then return end
      local now = GetTime()
      if castGUID then
        if counted[castGUID] then return end
        for guid, at in pairs(counted) do
          if now - at > KEEP_SECONDS then counted[guid] = nil end
        end
        counted[castGUID] = now
      end
      fire({ spellName = name }, function(filters)
        local wanted = filters and filters.skill
        return wanted == nil or wanted == "" or wanted == "any" or wanted == skill
      end)
    end

    -- Event values pass the secret check before they are compared or used as keys.
    -- Modern clients send (unit, target, castGUID, spellID) and (unit, castGUID, spellID); older
    -- ones (unit, spell, rank, target) and (unit, spell, rank, lineID, spellID). An older send
    -- carries no spell id, so those casts are heard at their success instead, once per cast.
    Client.listenUnit("UNIT_SPELLCAST_SENT", "player", function(unit, _, castGUID, spellID)
      castGUID, spellID = Client.readString(castGUID), Client.readNumber(spellID)
      if unit == "player" and spellID then gathered(castGUID, spellID) end
    end)
    Client.listenUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(unit, castOrSpell, spellOrRank, _, olderSpellID)
      if unit ~= "player" then return end
      local spellID = Client.readNumber(spellOrRank)   -- modern: the third value is the spell id
      if spellID then gathered(Client.readString(castOrSpell), spellID) return end
      spellID = Client.readNumber(olderSpellID)         -- older: the spell id comes last
      if spellID then gathered(nil, spellID) end        -- no cast id to remember the send by
    end)
  end,
})
