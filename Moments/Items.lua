local _, ns = ...

-- Item moments: receiving, equipping and using items. Receiving fires from the chat the game
-- prints for loot and quest rewards; equipping from the equipment-change event, debounced so a
-- rapid gear swap is one event; using from a successful cast of a consumable. Lua 5.1 only.
local Client, Moments = ns.Client, ns.Moments

local POLL_SECONDS = 0.5
local pollers, ticker = {}, nil
local function poll(fn)
  pollers[#pollers + 1] = ns.Guard.wrap(fn, "Items.poll")
  if not ticker then
    ticker = Client.every(POLL_SECONDS, function()
      for i = 1, #pollers do pollers[i]() end
    end)
  end
end

local function readString(v) return Client.readString(v) end

local function contains(text, wanted)
  if type(wanted) ~= "string" or wanted == "" then return true end
  return type(text) == "string" and text:lower():find(wanted:lower(), 1, true) ~= nil
end

local QUALITY_BY_COLOR = {
  ["9d9d9d"] = "poor", ["ffffff"] = "common", ["1eff00"] = "uncommon",
  ["0070dd"] = "rare", ["a335ee"] = "epic", ["ff8000"] = "legendary",
}

local function qualityOf(link)
  if type(link) ~= "string" then return nil end
  local color = link:match("|c%x%x(%x%x%x%x%x%x)|Hitem:")
  return color and QUALITY_BY_COLOR[color:lower()] or nil
end

local function itemFromMessage(message)
  if type(message) ~= "string" then return nil end
  if not message:find("|Hitem:", 1, true) then return nil end
  local name = message:match("|Hitem:.-|h%[(.-)%]|h")
  if not name then return nil end
  return name, qualityOf(message)
end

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
    local function heard(message)
      if not Moments.wanted("self.itemReceived") then return end
      local text = readString(message)
      if not text then return end
      local name, quality = itemFromMessage(text)
      if not name then return end
      fire({ itemName = name, itemQuality = quality }, function(filters)
        if not contains(name, filters and filters.item) then return false end
        local wanted = filters and filters.quality
        if wanted == nil or wanted == "" or wanted == "any" then return true end
        return quality == wanted
      end)
    end
    if Client.supports("CHAT_MSG_LOOT") then Client.listen("CHAT_MSG_LOOT", heard) end
    if Client.supports("CHAT_MSG_SYSTEM") then Client.listen("CHAT_MSG_SYSTEM", heard) end
  end,
})

-- self.itemEquipped -----------------------------------------------------------------------------

local EQUIP_DEBOUNCE = 2
local EQUIP_SLOTS = 19

local function equippedNames()
  local names = {}
  for slot = 1, EQUIP_SLOTS do
    local link = readString(GetInventoryItemLink("player", slot))
    if link then
      local name = link:match("%[(.-)%]")
      if name then names[#names + 1] = name end
    end
  end
  return table.concat(names, "\n")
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
    local changedAt
    Client.listen("PLAYER_ENTERING_WORLD", function() changedAt = nil end)
    Client.listen("PLAYER_EQUIPMENT_CHANGED", function()
      if Moments.wanted("self.itemEquipped") then changedAt = GetTime() end
    end)
    poll(function()
      if not changedAt then return end
      if GetTime() - changedAt < EQUIP_DEBOUNCE then return end
      changedAt = nil
      local names = equippedNames()
      if names == "" then return end
      fire({ itemName = names }, function(filters)
        return contains(names, filters and filters.item)
      end)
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
    Client.listenUnit("UNIT_SPELLCAST_SUCCEEDED", "player", function(unit, _, spellId)
      if unit ~= "player" or not Moments.wanted("self.itemUsed") then return end
      local id = Client.readNumber(spellId)
      local name = id and Client.spellName(id) or nil
      if not isConsumable(id, name) then return end
      fire({ itemName = name or "" }, function(filters)
        return contains(name, filters and filters.item)
      end)
    end)
  end,
})
