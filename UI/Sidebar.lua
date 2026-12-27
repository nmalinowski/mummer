local _, ns = ...

-- The window's left rail: a character/voice header card (initial badge, active voice switcher,
-- IC/OOC/Muted status pill, and linked RP profile note) over three grouped navigation sections
-- (MENU, WORLD, CONNECT) with live count badges. Built by the window on first open. Lua 5.1 only.
local Sidebar = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local DOT = 7
local DISC = "Interface\\AddOns\\Mummer\\Media\\disc"
local FALLBACK_WIDTH = 220
local INSET = 8
local AVATAR_SIZE = 28
local NAME_ARROW_GAP = 4
local DOT_TEXT_GAP = 5
local GROUP_HEAD_H = 14
local GROUP_GAP = 6
local NAV_ROW_MAX = 28
local NAV_ROW_MIN = 18

local GROUPS = {
  {
    key = "menu",
    label = "RAIL_GROUP_MENU",
    items = {
      { name = "overview", label = "NAV_OVERVIEW" },
      { name = "scenes", label = "NAV_SCENES", badge = true },
      { name = "voice", label = "NAV_VOICE", badge = true },
      { name = "pacing", label = "NAV_PACING" },
      { name = "wheel", label = "NAV_WHEEL" },
    },
  },
  {
    key = "world",
    label = "RAIL_GROUP_WORLD",
    items = {
      { name = "stage", label = "NAV_STAGE" },
      { name = "favours", label = "NAV_FAVOURS" },
      { name = "activity", label = "NAV_ACTIVITY" },
      { name = "journal", label = "NAV_JOURNAL" },
    },
  },
  {
    key = "connect",
    label = "RAIL_GROUP_CONNECT",
    items = {
      { name = "integrations", label = "NAV_INTEGRATIONS", badge = true },
      { name = "profiles", label = "NAV_PROFILES" },
      { name = "settings", label = "NAV_PLACES_KEYS" },
    },
  },
}

-- Sub-views that highlight a parent rail item.
local NAV_ALIAS = {
  scene = "scenes",
  dialect = "voice",
  tongue = "voice",
}

local selectedId      -- the scene selected in memory for Window.open("scene")
local navCurrent

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function inert(s) return ns.ScenePage and ns.ScenePage.inert(s) or tostring(s or "") end

local function sceneIn(voice, id)
  if id == nil then return false end
  for _, scene in ipairs(voice.scenes) do
    if scene.id == id then return true end
  end
  return false
end

-- "in", "ooc" or "paused", and why it is paused ("muted" or "link").
local function state()
  if ns.Store.settings().muted then return "paused", "muted" end
  if ns.Moments and ns.Moments.paused and ns.Moments.paused() then return "paused", "link" end
  return ns.Persona.isIC() and "in" or "ooc"
end

local function countDetectedIntegrations()
  local n = 0
  if rawget(_G, "TRP3_API") ~= nil then n = n + 1 end
  if rawget(_G, "mrp") ~= nil or (ns.MyRolePlay and ns.MyRolePlay.present()) then n = n + 1 end
  if rawget(_G, "KinshipRP") ~= nil or rawget(_G, "Kinship") ~= nil then n = n + 1 end
  if rawget(_G, "xrp") ~= nil then n = n + 1 end
  if (ns.Manners and ns.Manners.present()) or rawget(_G, "MannersAPI") ~= nil or rawget(_G, "Manners") ~= nil then n = n + 1 end
  return n
end

local function countDialects()
  if ns.Dialect and ns.Dialect.list then
    local list = ns.Dialect.list()
    local n = 0
    for _, item in ipairs(list) do
      if item.name ~= "none" then n = n + 1 end
    end
    return n
  end
  return 0
end

----------------------------------------------------------------------------------------------------
-- Painting and Layout
----------------------------------------------------------------------------------------------------

local function activeNavKey()
  if not navCurrent then return nil end
  return NAV_ALIAS[navCurrent] or navCurrent
end

local function paintNavButton(button, on)
  UI.font(button.label, "body")
  button.label:SetText(L[button.labelKey])
  if on then
    button.bg:setFillRGBA(Theme.color("sel"))
    local ar, ag, ab = Theme.color("accent")
    button.bg:setEdgeRGBA(ar, ag, ab, 0.45)
    button.bg:setShown(true)
    UI.fillColor(button.bar, "accent")
    button.bar:Show()
    button.label:SetTextColor(Theme.color("selInk"))
  elseif button.hovered then
    local ir, ig, ib = Theme.color("ink")
    button.bg:setFillRGBA(ir, ig, ib, 0.06)
    local lr, lg, lb, la = Theme.color("line")
    button.bg:setEdgeRGBA(lr, lg, lb, (la or 1) * 0.7)
    button.bg:setShown(true)
    button.bar:Hide()
    button.label:SetTextColor(Theme.color("ink"))
  else
    button.bg:setShown(false)
    button.bar:Hide()
    local ir, ig, ib = Theme.color("ink")
    button.label:SetTextColor(ir, ig, ib, 0.80)
  end
  if button.badge then
    button.badge:setTone(on and "accent" or "muted")
  end
end

local function navPaint()
  local active = activeNavKey()
  for _, group in ipairs(GROUPS) do
    local header = Sidebar.groupHeaders[group.key]
    if header then
      UI.font(header, "small")
      header:SetText(L[group.label])
      header:SetTextColor(Theme.color("muted"))
    end
    for _, item in ipairs(group.items) do
      local button = Sidebar.nav[item.name]
      if button then
        paintNavButton(button, item.name == active)
      end
    end
  end
end

local function layout()
  local frame = Sidebar.frame
  if not frame then return end
  local gap = Theme.metric("gap")
  local width = frame:GetWidth()
  if width <= 0 then width = FALLBACK_WIDTH end

  UI.font(Sidebar.avatarText, "head")
  Sidebar.avatarText:SetTextColor(Theme.color("btnInk"))
  Sidebar.avatarBorder:setColors("accent", "btn")
  UI.font(Sidebar.voiceName, "body")
  Sidebar.voiceName:SetTextColor(Theme.color("ink"))
  UI.font(Sidebar.voiceArrow, "small")
  Sidebar.voiceArrow:SetTextColor(Theme.color("muted"))
  Sidebar.voiceArrow:SetText(L.GLYPH_DROPDOWN)
  if Sidebar.voiceBg then Sidebar.voiceBg:paint() end
  UI.font(Sidebar.statusText, "small")
  Sidebar.statusText:SetTextColor(Theme.color("muted"))
  UI.fillColor(Sidebar.rule, "line")
  Sidebar.rule:SetWidth(UI.px(1, frame))

  -- Top profile card
  local card = Sidebar.profileCard.frame
  local mrpShown = Sidebar.mrp.frame:IsShown()
  local cardH = mrpShown and 64 or 54
  card:ClearAllPoints()
  card:SetPoint("TOPLEFT", frame, "TOPLEFT", INSET, -INSET)
  card:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -INSET, -INSET)
  card:SetHeight(cardH)

  local body = Sidebar.profileCard.body
  Sidebar.avatar:ClearAllPoints()
  Sidebar.avatar:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  Sidebar.avatar:SetSize(AVATAR_SIZE, AVATAR_SIZE)

  Sidebar.voiceButton:ClearAllPoints()
  Sidebar.voiceButton:SetPoint("TOPLEFT", Sidebar.avatar, "TOPRIGHT", gap, 0)
  Sidebar.voiceButton:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
  Sidebar.voiceButton:SetHeight(18)

  Sidebar.status:ClearAllPoints()
  Sidebar.status:SetPoint("TOPLEFT", Sidebar.voiceButton, "BOTTOMLEFT", 0, -2)
  Sidebar.status:SetPoint("TOPRIGHT", Sidebar.voiceButton, "BOTTOMRIGHT", 0, -2)
  Sidebar.status:SetHeight(14)

  if mrpShown then
    Sidebar.mrp.frame:ClearAllPoints()
    Sidebar.mrp.frame:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -36)
    Sidebar.mrp.frame:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -36)
  end

  -- Compute nav row height so all 3 groups and 12 items always fit cleanly
  local y = INSET + cardH + GROUP_GAP
  local totalItems = 0
  for _, group in ipairs(GROUPS) do totalItems = totalItems + #group.items end
  local frameH = frame:GetHeight()
  local navRow = NAV_ROW_MAX
  if frameH and frameH > 0 then
    local overhead = y + INSET + (#GROUPS * GROUP_HEAD_H) + (#GROUPS * 2) + ((#GROUPS - 1) * GROUP_GAP) + (totalItems * 2)
    local avail = frameH - overhead
    navRow = math.max(NAV_ROW_MIN, math.min(NAV_ROW_MAX, math.floor(avail / totalItems)))
  end

  local navRadius = math.min(8, math.floor(navRow / 2))
  for gi, group in ipairs(GROUPS) do
    local header = Sidebar.groupHeaders[group.key]
    header:ClearAllPoints()
    header:SetPoint("TOPLEFT", frame, "TOPLEFT", INSET + 6, -y)
    header:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -INSET, -y)
    header:SetHeight(GROUP_HEAD_H)
    y = y + GROUP_HEAD_H + 2
    for _, item in ipairs(group.items) do
      local button = Sidebar.nav[item.name]
      button:ClearAllPoints()
      button:SetPoint("TOPLEFT", frame, "TOPLEFT", INSET, -y)
      button:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -INSET, -y)
      button:SetHeight(navRow)
      button.bg:setRadius(navRadius)
      if button.badge then
        local targetH = math.min(16, navRow - 2)
        if button.badge.height ~= targetH then
          button.badge.height = targetH
          button.badge:paint()
        end
      end
      y = y + navRow + 2
    end
    if gi < #GROUPS then y = y + GROUP_GAP end
  end

  navPaint()
end

----------------------------------------------------------------------------------------------------
-- Actions
----------------------------------------------------------------------------------------------------

local function voiceMenu()
  local active = ns.Store.voice()
  local items = {}
  for _, voice in ipairs(ns.Store.voices()) do
    local key = voice.key
    items[#items + 1] = { text = inert(voice.name), checked = key == active.key, onClick = function()
      if key ~= ns.Store.voice().key then ns.Store.useVoice(key) end
    end }
  end
  items[#items + 1] = { divider = true }
  items[#items + 1] = { text = L.MANAGE_VOICES, onClick = function() ns.Window.open("profiles") end }
  UI.Menu.open(Sidebar.voiceButton, items)
end

----------------------------------------------------------------------------------------------------
-- Public
----------------------------------------------------------------------------------------------------

-- The selected scene's id, or nil when the voice has none.
function Sidebar.selected() return selectedId end

-- Select a scene of the active voice. Returns true when it is one.
function Sidebar.select(id)
  if not Sidebar.frame then return false end
  if not sceneIn(ns.Store.voice(), id) then return false end
  selectedId = id
  return true
end

-- Mark the view in front in the rail.
function Sidebar.setNav(name)
  navCurrent = name
  if Sidebar.frame then navPaint() end
end

-- Refresh profile card, status dot, and nav count badges from saved data.
function Sidebar.refresh()
  if not Sidebar.frame then return false end
  local voice = ns.Store.voice()
  local before = selectedId
  if not sceneIn(voice, selectedId) then
    selectedId = voice.scenes[1] and voice.scenes[1].id or nil
  end
  local name = voice.name or "M"
  Sidebar.voiceName:SetText(inert(name))
  Sidebar.avatarText:SetText(string.upper(string.sub(name, 1, 1)))
  local what, why = state()
  Sidebar.statusText:SetText(what == "in" and L.STATUS_IC or what == "ooc" and L.STATUS_OOC
    or why == "muted" and L.STATUS_MUTED or L.STATUS_PAUSED)
  Sidebar.dot:SetTexture(DISC)
  Sidebar.dot:SetVertexColor(Theme.color(what == "in" and "ok" or what == "ooc" and "muted" or "danger"))
  Sidebar.statusWhy = why
  local linked = #(voice.rpProfiles or {}) > 0
  if linked ~= Sidebar.mrp.frame:IsShown() then
    Sidebar.mrp.frame:SetShown(linked)
    layout()
  end
  if Sidebar.nav.scenes and Sidebar.nav.scenes.badge then
    Sidebar.nav.scenes.badge:setText(tostring(#voice.scenes))
  end
  if Sidebar.nav.voice and Sidebar.nav.voice.badge then
    Sidebar.nav.voice.badge:setText(tostring(countDialects()))
  end
  if Sidebar.nav.integrations and Sidebar.nav.integrations.badge then
    Sidebar.nav.integrations.badge:setText(tostring(countDetectedIntegrations()))
  end
  return selectedId ~= before
end

local function buildNavButton(frame, item)
  local button = CreateFrame("Button", nil, frame)
  button.navName = item.name
  button.labelKey = item.label
  button.hovered = false

  -- Drawn directly on button's BACKGROUND and BORDER layers so button.label (OVERLAY) always
  -- renders clearly above the active/hover pill.
  button.bg = UI.rounded(button, { radius = 7, pill = true, fill = "sel", edge = "accent", restyle = false })
  button.bg:setShown(false)

  local bar = button:CreateTexture(nil, "ARTWORK")
  bar:SetPoint("TOPLEFT", button, "TOPLEFT", 3, -4)
  bar:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 3, 4)
  bar:SetWidth(3)
  bar:Hide()
  button.bar = bar

  if item.badge then
    button.badge = UI.Badge(button, { text = "0", tone = "muted", height = 16, minWidth = 22 })
    button.badge.frame:SetPoint("RIGHT", button, "RIGHT", -6, 0)
  end

  button.label = button:CreateFontString(nil, "OVERLAY")
  button.label:SetWordWrap(false)
  button.label:SetJustifyH("LEFT")
  button.label:SetPoint("LEFT", button, "LEFT", 12, 0)
  if button.badge then
    button.label:SetPoint("RIGHT", button.badge.frame, "LEFT", -6, 0)
  else
    button.label:SetPoint("RIGHT", button, "RIGHT", -8, 0)
  end

  script(button, "OnEnter", function()
    button.hovered = true
    paintNavButton(button, item.name == activeNavKey())
  end, "Sidebar.hover")
  script(button, "OnLeave", function()
    button.hovered = false
    paintNavButton(button, item.name == activeNavKey())
  end, "Sidebar.hover")
  script(button, "OnHide", function()
    button.hovered = false
    paintNavButton(button, item.name == activeNavKey())
  end, "Sidebar.hover")
  script(button, "OnClick", function() ns.Window.open(item.name) end, "Sidebar.nav")
  return button
end

-- Build the sidebar on parent; the window sizes and places the frame it returns.
function Sidebar.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  Sidebar.frame = frame
  Sidebar.border = UI.border(frame, nil, "side", "side")
  Sidebar.rule = frame:CreateTexture(nil, "BORDER")
  Sidebar.rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  Sidebar.rule:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  Sidebar.rule:SetWidth(1)

  -- Profile header card
  Sidebar.profileCard = UI.Surface(frame, { pad = 8, radius = 10 })
  local body = Sidebar.profileCard.body

  local avatar = CreateFrame("Frame", nil, body)
  Sidebar.avatar = avatar
  Sidebar.avatarBorder = UI.rounded(avatar, { radius = 8, fill = "btn", edge = "accent" })
  Sidebar.avatarText = avatar:CreateFontString(nil, "OVERLAY")
  Sidebar.avatarText:SetPoint("CENTER", avatar, "CENTER", 0, 0)

  local voiceButton = CreateFrame("Button", nil, body)
  Sidebar.voiceButton = voiceButton
  Sidebar.voiceBg = UI.rounded(voiceButton, { radius = 6, fill = "page", edge = "line", fillAlpha = 0.7 })
  Sidebar.voiceArrow = voiceButton:CreateFontString(nil, "OVERLAY")
  Sidebar.voiceArrow:SetPoint("RIGHT", voiceButton, "RIGHT", -5, 0)
  Sidebar.voiceName = voiceButton:CreateFontString(nil, "OVERLAY")
  Sidebar.voiceName:SetWordWrap(false)
  Sidebar.voiceName:SetJustifyH("LEFT")
  Sidebar.voiceName:SetPoint("LEFT", voiceButton, "LEFT", 6, 0)
  Sidebar.voiceName:SetPoint("RIGHT", Sidebar.voiceArrow, "LEFT", -NAME_ARROW_GAP, 0)
  script(voiceButton, "OnEnter", function() Sidebar.voiceBg:tint("accent") end, "Sidebar.voiceHover")
  script(voiceButton, "OnLeave", function() Sidebar.voiceBg:tint("line") end, "Sidebar.voiceHover")
  script(voiceButton, "OnHide", function() Sidebar.voiceBg:tint("line") end, "Sidebar.voiceHover")
  UI.Tooltip.attach(voiceButton, L.VOICE_MENU_TIP)
  script(voiceButton, "OnClick", voiceMenu, "Sidebar.voices")

  local status = CreateFrame("Button", nil, body)
  Sidebar.status = status
  Sidebar.dot = status:CreateTexture(nil, "ARTWORK")
  Sidebar.dot:SetTexture(DISC)
  Sidebar.dot:SetSize(DOT, DOT)
  Sidebar.dot:SetPoint("LEFT", status, "LEFT", 2, 0)
  Sidebar.statusText = status:CreateFontString(nil, "OVERLAY")
  Sidebar.statusText:SetWordWrap(false)
  Sidebar.statusText:SetJustifyH("LEFT")
  Sidebar.statusText:SetPoint("LEFT", Sidebar.dot, "RIGHT", DOT_TEXT_GAP, 0)
  Sidebar.statusText:SetPoint("RIGHT", status, "RIGHT", 0, 0)
  UI.Tooltip.attach(status, function()
    if Sidebar.statusWhy == "muted" then return L.STATUS_TIP_MUTED end
    if Sidebar.statusWhy == "link" then return L.STATUS_TIP_PAUSED end
    return ns.Persona.isIC() and L.STATUS_TIP_IC or L.STATUS_TIP_OOC
  end)
  script(status, "OnClick", function()
    local _, why = state()
    if why == "muted" then
      ns.Store.setMuted(false)
    elseif why == "link" then
      ns.Window.open("settings", "incharacter")
    else
      ns.Persona.setManual(ns.Persona.isIC())
    end
  end, "Sidebar.status")

  Sidebar.mrp = UI.Label(body, { text = L.FOLLOWS_MRP, font = "small", color = "muted" })
  Sidebar.mrp.frame:Hide()

  Sidebar.groupHeaders = {}
  Sidebar.nav = {}
  for _, group in ipairs(GROUPS) do
    local header = frame:CreateFontString(nil, "OVERLAY")
    header:SetWordWrap(false)
    header:SetJustifyH("LEFT")
    Sidebar.groupHeaders[group.key] = header
    for _, item in ipairs(group.items) do
      Sidebar.nav[item.name] = buildNavButton(frame, item)
    end
  end

  UI.restyle(layout)
  script(frame, "OnSizeChanged", layout, "Sidebar.size")
  return frame
end

ns.Sidebar = Sidebar
