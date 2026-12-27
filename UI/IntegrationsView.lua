local _, ns = ...

-- The Integrations view: live status cards for optional RP addons (Total RP 3, MyRolePlay,
-- Kinship, XRP, Manners) showing real detected / not-loaded state, plus shared roleplay and UI
-- controls below. Lua 5.1 only.
local IntegrationsView = {}
local I = IntegrationsView
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2
local THUMB_MIN = 16
local WHEEL_ROWS = 3
local CARD_H = 122

local ADDONS = {
  {
    key = "trp3", tag = "TRP", name = "INTEGRATION_TRP3", desc = "INTEGRATION_TRP3_DESC",
    detect = function() return rawget(_G, "TRP3_API") ~= nil end,
  },
  {
    key = "mrp", tag = "MRP", name = "INTEGRATION_MRP", desc = "INTEGRATION_MRP_DESC",
    detect = function() return rawget(_G, "mrp") ~= nil or (ns.MyRolePlay and ns.MyRolePlay.present()) end,
  },
  {
    key = "kinship", tag = "KIN", name = "INTEGRATION_KINSHIP", desc = "INTEGRATION_KINSHIP_DESC",
    detect = function() return rawget(_G, "KinshipRP") ~= nil or rawget(_G, "Kinship") ~= nil end,
  },
  {
    key = "xrp", tag = "XRP", name = "INTEGRATION_XRP", desc = "INTEGRATION_XRP_DESC",
    detect = function() return rawget(_G, "xrp") ~= nil end,
  },
  {
    key = "manners", tag = "MAN", name = "INTEGRATION_MANNERS", desc = "INTEGRATION_MANNERS_DESC",
    detect = function() return (ns.Manners and ns.Manners.present()) or rawget(_G, "MannersAPI") ~= nil or rawget(_G, "Manners") ~= nil end,
  },
}

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function scrollRange()
  local bodyH = I.body:GetHeight() or 0
  local view = I.scroll:GetHeight() or 0
  return math.max(0, bodyH - view)
end

local function paintBar()
  local thumb = I.thumb
  local bodyH, view = I.body:GetHeight() or 0, I.scroll:GetHeight() or 0
  local maxScroll = scrollRange()
  if maxScroll <= 0 or view <= 0 or not I.scroll:IsShown() then thumb:Hide() return end
  local thumbH = math.max(THUMB_MIN, view * view / bodyH)
  local offset = (I.scroll:GetVerticalScroll() / maxScroll) * (view - thumbH)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", I.frame, "TOPRIGHT", 0, -offset)
  thumb:SetSize(BAR_W, thumbH)
  thumb:Show()
end

local function scrollTo(offset)
  if not I.scroll then return end
  local maxScroll = scrollRange()
  if offset > maxScroll then offset = maxScroll end
  if offset < 0 then offset = 0 end
  I.scroll:SetVerticalScroll(offset)
  paintBar()
end

local function makeAddonCard(parent, def)
  local panel = UI.Surface(parent, { pad = 10 })
  local body = panel.body
  local card = { def = def, panel = panel, frame = panel.frame }

  local mono = CreateFrame("Frame", nil, body)
  mono:SetSize(32, 32)
  mono:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  card.monoBorder = UI.rounded(mono, { radius = 8, fill = "badgeBg", edge = "line" })
  card.monoText = mono:CreateFontString(nil, "OVERLAY")
  card.monoText:SetPoint("CENTER", mono, "CENTER", 0, 0)
  UI.font(card.monoText, "small")
  card.monoText:SetText(def.tag)

  card.name = body:CreateFontString(nil, "OVERLAY")
  card.name:SetWordWrap(false)
  card.name:SetJustifyH("LEFT")
  card.name:SetPoint("TOPLEFT", mono, "TOPRIGHT", 8, 1)
  card.name:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 1)
  UI.font(card.name, "body")
  card.name:SetText(L[def.name])

  card.status = UI.Badge(body, { text = L.INTEGRATION_NOT_LOADED, tone = "muted", dot = true, height = 16 })
  card.status.frame:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)

  card.desc = body:CreateFontString(nil, "OVERLAY")
  card.desc:SetWordWrap(true)
  card.desc:SetJustifyH("LEFT")
  card.desc:SetJustifyV("TOP")
  card.desc:SetPoint("TOPLEFT", mono, "BOTTOMLEFT", 0, -8)
  card.desc:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
  UI.font(card.desc, "small")
  card.desc:SetText(L[def.desc])

  UI.restyle(function()
    UI.font(card.monoText, "small"); card.monoText:SetTextColor(Theme.color(card.detected and "selInk" or "ink"))
    UI.font(card.name, "body"); card.name:SetTextColor(Theme.color("ink"))
    UI.font(card.desc, "small"); card.desc:SetTextColor(Theme.color("muted"))
    card.monoBorder:setColors(card.detected and "accent" or "line", card.detected and "sel" or "badgeBg")
  end)
  return card
end

local function layout()
  if not I.frame then return end
  local pad = Theme.metric("pad")
  local gap = Theme.metric("gap")
  local fullW = I.frame:GetWidth()
  if not fullW or fullW <= 0 then return end
  local viewW = math.max(200, fullW - BAR_W - BAR_GAP)
  local innerW = math.max(180, viewW - 2 * pad)
  I.body:SetWidth(viewW)

  local y = pad
  I.title:setWidth(innerW)
  I.title.frame:ClearAllPoints()
  I.title.frame:SetPoint("TOPLEFT", I.body, "TOPLEFT", pad, -y)
  I.subtitle:setWidth(innerW)
  I.subtitle.frame:ClearAllPoints()
  I.subtitle.frame:SetPoint("TOPLEFT", I.title.frame, "BOTTOMLEFT", 0, -3)
  y = y + I.title.frame:GetHeight() + I.subtitle.frame:GetHeight() + pad + 4

  local cols = innerW >= 540 and 3 or (innerW >= 340 and 2 or 1)
  local colW = (innerW - (cols - 1) * gap) / cols
  for idx, card in ipairs(I.cards) do
    local col = (idx - 1) % cols
    local row = math.floor((idx - 1) / cols)
    card.frame:ClearAllPoints()
    card.frame:SetPoint("TOPLEFT", I.body, "TOPLEFT", pad + col * (colW + gap), -(y + row * (CARD_H + gap)))
    card.frame:SetSize(colW, CARD_H)
  end
  local rows = math.ceil(#I.cards / cols)
  y = y + rows * CARD_H + (rows - 1) * gap + pad

  -- Shared toggles panel
  local sharedPad = I.sharedPanel.pad or pad
  local sharedH = math.max(114, (I.sharedPanel.headerHeight or 30) + 3 * Theme.metric("row") + 12 + sharedPad)
  I.sharedPanel.frame:ClearAllPoints()
  I.sharedPanel.frame:SetPoint("TOPLEFT", I.body, "TOPLEFT", pad, -y)
  I.sharedPanel.frame:SetSize(innerW, sharedH)
  I.icToggle.frame:ClearAllPoints()
  I.icToggle.frame:SetPoint("TOPLEFT", I.sharedPanel.body, "TOPLEFT", 0, 0)
  I.minimapToggle.frame:ClearAllPoints()
  I.minimapToggle.frame:SetPoint("TOPLEFT", I.icToggle.frame, "BOTTOMLEFT", 0, -6)
  I.motionToggle.frame:ClearAllPoints()
  I.motionToggle.frame:SetPoint("TOPLEFT", I.minimapToggle.frame, "BOTTOMLEFT", 0, -6)
  y = y + sharedH + gap

  I.note:setWidth(innerW)
  I.note.frame:ClearAllPoints()
  I.note.frame:SetPoint("TOPLEFT", I.body, "TOPLEFT", pad, -y)
  y = y + I.note.frame:GetHeight() + pad

  I.body:SetHeight(y)
  scrollTo(I.scroll:GetVerticalScroll())
end

function IntegrationsView.refresh()
  if not I.frame then return end
  for _, card in ipairs(I.cards) do
    local detected = card.def.detect() and true or false
    card.detected = detected
    card.status:setText(detected and L.INTEGRATION_DETECTED or L.INTEGRATION_NOT_LOADED)
    card.status:setTone(detected and "ok" or "muted")
    card.monoBorder:setColors(detected and "accent" or "line", detected and "sel" or "badgeBg")
    card.monoText:SetTextColor(Theme.color(detected and "selInk" or "ink"))
  end
  local settings = ns.Store.settings()
  I.icToggle:set(ns.Persona.isIC())
  I.minimapToggle:set(not settings.minimapHidden)
  I.motionToggle:set(settings.reduceMotion and true or false)
  layout()
end

function IntegrationsView.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  I.frame = frame

  local scroll = CreateFrame("ScrollFrame", nil, frame)
  I.scroll = scroll
  scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(BAR_W + BAR_GAP), 0)
  scroll:EnableMouseWheel(true)

  local body = CreateFrame("Frame", nil, scroll)
  I.body = body
  scroll:SetScrollChild(body)

  local thumb = frame:CreateTexture(nil, "OVERLAY")
  I.thumb = thumb
  thumb:Hide()

  I.title = UI.Label(body, { text = L.NAV_INTEGRATIONS, font = "head", color = "ink" })
  I.subtitle = UI.Label(body, { text = L.INTEGRATIONS_SUBTITLE, font = "small", color = "muted", wrap = true })

  I.cards = {}
  for idx, def in ipairs(ADDONS) do
    I.cards[idx] = makeAddonCard(body, def)
  end

  I.sharedPanel = UI.Surface(body, { title = L.INTEGRATIONS_SHARED_TITLE, pad = 12 })
  I.icToggle = UI.Toggle(I.sharedPanel.body, {
    label = L.OVERVIEW_TOGGLE_IC,
    onChange = function(on) ns.Persona.setManual(not on) end,
  })
  I.minimapToggle = UI.Toggle(I.sharedPanel.body, {
    label = L.INTEGRATIONS_MINIMAP_TOGGLE,
    onChange = function(on)
      if ns.Launcher and ns.Launcher.setHidden then ns.Launcher.setHidden(not on) end
    end,
  })
  I.motionToggle = UI.Toggle(I.sharedPanel.body, {
    label = L.INTEGRATIONS_MOTION_TOGGLE,
    onChange = function(on) ns.Store.setSetting("reduceMotion", on) end,
  })

  I.note = UI.Label(body, { text = L.INTEGRATIONS_FOOTNOTE, font = "small", color = "muted", wrap = true })

  script(scroll, "OnMouseWheel", function(_, delta)
    scrollTo(scroll:GetVerticalScroll() - delta * WHEEL_ROWS * Theme.metric("row"))
  end, "IntegrationsView.wheel")
  script(frame, "OnSizeChanged", layout, "IntegrationsView.size")
  UI.restyle(function()
    UI.fillColor(I.thumb, "line")
    layout()
  end)
  return frame
end

ns.Window.view("integrations", {
  build = IntegrationsView.build,
  show = function()
    IntegrationsView.refresh()
    scrollTo(0)
  end,
  refresh = IntegrationsView.refresh,
})

ns.IntegrationsView = IntegrationsView
