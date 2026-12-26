local _, ns = ...

-- Item moments: receiving, equipping and using items. Receiving fires from the chat the game
-- prints for loot and quest rewards; equipping from the equipment-change event, debounced so a
-- rapid gear swap is one event; using from a successful cast of a consumable. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments

local readString = Client.readString

local function contains(text, wanted)
  if type(wanted) ~= "string" or wanted == "" then return true end
  return type(text) == "string" and text:lower():find(wanted:lower(), 1, true) ~= nil
end

-- The quality names {item.quality} speaks and the quality filter matches, by the client's number.
-- Artifact (6) and heirloom (7) loots name too, where the table once stopped at legendary.
local QUALITY_NAMES = { [0] = "poor", "common", "uncommon", "rare", "epic", "legendary",
  [6] = "artifact", [7] = "heirloom" }

-- self.itemReceived ------------------------------------------------------------------------------

Moments.define({
  type = "self.itemReceived", group = "self", family = "routine", label = "MOMENT_self.itemReceived",
  sentence = function(filters)
    local name = Moments.filterText(filters, "item")
    local quality = Moments.filterChoice(filters, "quality")
    local text = name and ns.L("MOMENT_SENTENCE_self.itemReceivedNamed", name)
      or ns.L("MOMENT_SENTENCE_self.itemReceived")
    if quality and quality ~= "any" then
      text = text .. ns.L("MOMENT_SENTENCE_self.itemQuality", ns.L("QUALITY_" .. quality))
    end
    return text
  end,
  filters = {
    { key = "item", kind = "text", default = "", label = "FILTER_itemName" },
    { key = "quality", kind = "choice", default = "any",
      choices = { "any", "poor", "common", "uncommon", "rare", "epic", "legendary" },
      label = "FILTER_itemQuality" },
  },
  available = function()
    return Client.supports("CHAT_MSG_LOOT") or Client.supports("CHAT_MSG_SYSTEM")
  end,
  start = function(fire)
    local SYSTEM_RECEIPT_STRINGS = {
      { "ERR_QUEST_REWARD_ITEM_MULT_IS", 2 },
      { "ERR_QUEST_REWARD_ITEM_S", 1 },
      { "LOOT_ITEM_CREATED_SELF_MULTIPLE", 1 },
      { "LOOT_ITEM_CREATED_SELF", 1 },
    }
    local systemMatchers
    local function systemReceiptLink(message)
      if not systemMatchers then
        systemMatchers = {}
        for _, entry in ipairs(SYSTEM_RECEIPT_STRINGS) do
          local match = Moments.matcherFor(_G[entry[1]])
          if match then systemMatchers[#systemMatchers + 1] = { match = match, pos = entry[2] } end
        end
      end
      for _, entry in ipairs(systemMatchers) do
        local found = entry.match(message)
        if found and type(found[entry.pos]) == "string" then return found[entry.pos] end
      end
    end

    local function heard(message, loot)
      if not Moments.wanted("self.itemReceived") then return end
      local text = readString(message)
      if not text then return end
      text = loot and Moments.ownLootLink(text) or systemReceiptLink(text)
      local itemLink = text and (text:match("|c%x%x%x%x%x%x%x%x|Hitem:.-|h%[.-%]|h|r")
        or text:match("|cnIQ%d+:|Hitem:.-|h%[.-%]|h|r") or text:match("|Hitem:.-|h%[.-%]|h"))
      local name = itemLink and itemLink:match("|Hitem:.-|h%[(.-)%]|h")
      if not name then return end
      local quality = QUALITY_NAMES[Moments.itemQuality(itemLink)]
      fire({ itemName = name, itemQuality = quality }, function(filters)
        if not contains(name, filters and filters.item) then return false end
        local wanted = filters and filters.quality
        if wanted == nil or wanted == "" or wanted == "any" then return true end
        return quality == wanted
      end)
    end
    if Client.supports("CHAT_MSG_LOOT") then Client.listen("CHAT_MSG_LOOT", function(text) heard(text, true) end) end
    if Client.supports("CHAT_MSG_SYSTEM") then Client.listen("CHAT_MSG_SYSTEM", function(text) heard(text, false) end) end
  end,
})

-- self.itemEquipped -----------------------------------------------------------------------------

local EQUIP_DEBOUNCE = 2
local EQUIP_SLOTS = 19

local function equippedNames(slots)
  local names = {}
  for slot = 1, EQUIP_SLOTS do
    local link = slots[slot] and readString(GetInventoryItemLink("player", slot))
    if link then
      local name = link:match("%[(.-)%]")
      if name then names[#names + 1] = name end
    end
  end
  return names
end

Moments.define({
  type = "self.itemEquipped", group = "self", family = "routine", label = "MOMENT_self.itemEquipped",
  sentence = function(filters)
    local name = Moments.filterText(filters, "item")
    return name and ns.L("MOMENT_SENTENCE_self.itemEquippedNamed", name)
      or ns.L("MOMENT_SENTENCE_self.itemEquipped")
  end,
  filters = {
    { key = "item", kind = "text", default = "", label = "FILTER_itemName" },
  },
  available = function()
    return Client.supports("PLAYER_EQUIPMENT_CHANGED") and Client.has("GetInventoryItemLink")
  end,
  start = function(fire)
    local pending
    local function settle()
      if not pending then return end
      local left = pending.due - GetTime()
      if left > 0 then Client.after(left, settle) return end
      local slots = pending.slots
      pending = nil
      if not Moments.wanted("self.itemEquipped") then return end
      local names = equippedNames(slots)
      if #names == 0 then return end
      fire({ itemName = table.concat(names, ", ") }, function(filters)
        for _, name in ipairs(names) do
          if contains(name, filters and filters.item) then return true end
        end
        return false
      end)
    end
    Client.listen("PLAYER_ENTERING_WORLD", function() pending = nil end)
    Client.listen("PLAYER_EQUIPMENT_CHANGED", function(slot, equipped)
      slot = Client.readNumber(slot)
      if not slot or slot < 1 or slot > EQUIP_SLOTS or not Moments.wanted("self.itemEquipped") then return end
      if not pending then
        pending = { slots = {} }
        Client.after(EQUIP_DEBOUNCE, settle)
      end
      pending.slots[slot] = Client.readable(equipped) ~= false
      pending.due = GetTime() + EQUIP_DEBOUNCE
    end)
  end,
})

-- self.itemUsed ---------------------------------------------------------------------------------

local CONSUMABLE_SPELL_IDS = {
  [929] = true, [1512] = true, [3928] = true, [11671] = true, [17351] = true,
  [17352] = true, [17353] = true, [28787] = true, [33092] = true, [43569] = true,
  [53761] = true, [67776] = true, [79870] = true, [105706] = true, [128562] = true,
  [3385] = true, [3827] = true, [11672] = true, [17355] = true, [17356] = true,
  [17357] = true, [28786] = true, [33093] = true, [43570] = true, [53762] = true,
  [3275] = true, [3276] = true, [5159] = true, [5160] = true, [10839] = true,
  [10840] = true, [18608] = true, [23787] = true, [27030] = true, [27031] = true,
  [45400] = true, [50299] = true, [74997] = true, [102694] = true, [159916] = true,
  [17539] = true, [17538] = true, [11474] = true, [11475] = true, [28518] = true,
  [28521] = true, [33721] = true, [53758] = true, [53760] = true, [67016] = true,
  [433] = true, [434] = true, [435] = true, [437] = true, [7128] = true,
  [7129] = true, [7130] = true, [18125] = true, [18141] = true, [18142] = true,
  [18194] = true, [18221] = true, [22730] = true, [26503] = true, [26504] = true,
  [34410] = true, [43730] = true, [43731] = true, [57301] = true, [57302] = true,
  [65413] = true, [65414] = true, [65415] = true, [65416] = true, [87959] = true,
}

local CONSUMABLE_NAME_HINTS = { "potion", "elixir", "flask", "bandage" }

local function isConsumable(spellId, spellName)
  if spellId and CONSUMABLE_SPELL_IDS[spellId] then return true end
  if type(spellName) ~= "string" then return false end
  local lower = spellName:lower()
  for _, hint in ipairs(CONSUMABLE_NAME_HINTS) do
    if lower:find(hint, 1, true) then return true end
  end
  return false
end

Moments.define({
  type = "self.itemUsed", group = "self", family = "routine", label = "MOMENT_self.itemUsed",
  sentence = function(filters)
    local name = Moments.filterText(filters, "item")
    return name and ns.L("MOMENT_SENTENCE_self.itemUsedNamed", name)
      or ns.L("MOMENT_SENTENCE_self.itemUsed")
  end,
  filters = {
    { key = "item", kind = "text", default = "", label = "FILTER_itemName" },
  },
  available = function() return Client.supports("UNIT_SPELLCAST_SUCCEEDED") end,
  start = function(fire)
    -- Modern clients send (unit, castGUID, spellID); older ones (unit, spell, rank, lineID, spellID).
    Client.listenUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(unit, _, spellId, _, olderSpellId)
      if unit ~= "player" or not Moments.wanted("self.itemUsed") then return end
      local id = Client.readNumber(spellId) or Client.readNumber(olderSpellId)
      local name = id and Client.spellName(id) or nil
      if not isConsumable(id, name) then return end
      fire({ itemName = name or "" }, function(filters)
        return contains(name, filters and filters.item)
      end)
    end)
  end,
})
