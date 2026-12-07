local _, ns = ...

local Client = {}

local FLAVORS = { [1] = "retail", [2] = "era", [5] = "tbc", [11] = "wrath", [19] = "mop" }

local function detectFlavor()
  local id = WOW_PROJECT_ID
  if id == (WOW_PROJECT_CAMELOT or 18) then return "forever" end
  return FLAVORS[id] or "retail"
end

Client.flavor = detectFlavor()

-- Walk a dotted global path ("C_ChatInfo.SendChatMessage") without erroring; true if it exists.
function Client.has(path)
  local node = _G
  for part in string.gmatch(path, "[^%.]+") do
    if type(node) ~= "table" then return false end
    node = node[part]
    if node == nil then return false end
  end
  return true
end

function Client.chat(text, channel)
  if Client.has("C_ChatInfo.SendChatMessage") then
    C_ChatInfo.SendChatMessage(text, channel)
  elseif SendChatMessage then
    SendChatMessage(text, channel)
  end
end

function Client.emote(token)
  if Client.has("C_ChatInfo.PerformEmote") then
    C_ChatInfo.PerformEmote(token)
  elseif DoEmote then
    DoEmote(token)
  end
end

-- Outdoor say/yell/emote need a hardware event; instances and an unrestricted client do not.
function Client.chatNeedsHardware()
  if IsInInstance and IsInInstance() then return false end
  if Client.has("C_ChatInfo.AreOutgoingAddonChatMessagesRestricted")
      and not C_ChatInfo.AreOutgoingAddonChatMessagesRestricted() then
    return false
  end
  return true
end

local frame, handlers

local function ensureFrame()
  if frame then return end
  handlers = {}
  frame = CreateFrame("Frame")
  frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do list[i](...) end
  end)
end

-- Register fn for a client event. Returns false (registering nothing) if the client rejects the event.
function Client.listen(event, fn)
  ensureFrame()
  if not handlers[event] then
    if not pcall(frame.RegisterEvent, frame, event) then return false end
    handlers[event] = {}
  end
  local list = handlers[event]
  list[#list + 1] = ns.Guard.wrap(fn, "Client:" .. tostring(event))
  return true
end

function Client.after(seconds, fn)
  return C_Timer.After(seconds, ns.Guard.wrap(fn, "Client.after"))
end

function Client.every(seconds, fn)
  return C_Timer.NewTicker(seconds, ns.Guard.wrap(fn, "Client.every"))
end

-- Health values are hidden from addons in combat on retail and the newest client.
function Client.healthHidden()
  if Client.flavor ~= "retail" and Client.flavor ~= "forever" then return false end
  return UnitAffectingCombat("player") and true or false
end

-- True when the client accepts every named event, so a detector can report itself unavailable.
local probe
function Client.supports(...)
  if not probe then probe = CreateFrame("Frame") end
  for i = 1, select("#", ...) do
    local event = select(i, ...)
    if not pcall(probe.RegisterEvent, probe, event) then return false end
    pcall(probe.UnregisterEvent, probe, event)
  end
  return true
end

-- The game's own low-health warning (the red screen edge), for where health values are hidden.
function Client.lowHealthWarning()
  local frame = _G.LowHealthFrame
  if type(frame) ~= "table" or type(frame.IsShown) ~= "function" then return false end
  local ok, shown = pcall(frame.IsShown, frame)
  return ok and shown and true or false
end

-- The client's own name for a spell id, or nil.
function Client.spellName(id)
  if type(id) ~= "number" then return nil end
  if Client.has("C_Spell.GetSpellName") then
    local ok, name = pcall(C_Spell.GetSpellName, id)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
  if Client.has("C_Spell.GetSpellInfo") then
    local ok, info = pcall(C_Spell.GetSpellInfo, id)
    if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then return info.name end
  end
  if GetSpellInfo then
    local ok, name = pcall(GetSpellInfo, id)
    if ok and type(name) == "string" and name ~= "" then return name end
  end
end

ns.Client = Client
