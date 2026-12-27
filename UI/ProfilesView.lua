local _, ns = ...

-- The Profiles & Themes view: visual theme selector cards for Auto + every registered theme
-- (Storybook, Modern Dark, Blizzard, EllesmereUI when installed) with miniature window previews,
-- voice profile selector cards, and window scale slider. Lua 5.1 only.
local ProfilesView = {}
local P = ProfilesView
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2
local THUMB_MIN = 16
local WHEEL_ROWS = 3
local VOICE_CARD_H = 62

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function inert(s) return ns.ScenePage and ns.ScenePage.inert(s) or tostring(s or "") end

local function scrollRange()
  local bodyH = P.body:GetHeight() or 0
  local view = P.scroll:GetHeight() or 0
  return math.max(0, bodyH - view)
end

local function paintBar()
  local thumb = P.thumb
  local bodyH, view = P.body:GetHeight() or 0, P.scroll:GetHeight() or 0
  local maxScroll = scrollRange()
  if maxScroll <= 0 or view <= 0 or not P.scroll:IsShown() then thumb:Hide() return end
  local thumbH = math.max(THUMB_MIN, view * view / bodyH)
  local offset = (P.scroll:GetVerticalScroll() / maxScroll) * (view - thumbH)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", P.frame, "TOPRIGHT", 0, -offset)
  thumb:SetSize(BAR_W, thumbH)
  thumb:Show()
end

local function scrollTo(offset)
  if not P.scroll then return end
  local maxScroll = scrollRange()
  if offset > maxScroll then offset = maxScroll end
  if offset < 0 then offset = 0 end
  P.scroll:SetVerticalScroll(offset)
  paintBar()
end

local function themeCaption(name)
  if name == "auto" then return L.THEME_CAPTION_AUTO end
  local key = "THEME_CAPTION_" .. string.upper(name)
  return rawget(L, key) or ""
end

local function paintThemeStage(stage, name)
  local def = Theme.get(name == "auto" and Theme.current() or name)
  if not def then return end
  local c = def.colors
  if not stage.bgTex then
    stage.bgTex = stage:CreateTexture(nil, "BACKGROUND")
    stage.bgTex:SetAllPoints(stage)
    stage.titleTex = stage:CreateTexture(nil, "BORDER")
    stage.titleTex:SetPoint("TOPLEFT", stage, "TOPLEFT", 1, -1)
    stage.titleTex:SetPoint("TOPRIGHT", stage, "TOPRIGHT", -1, -1)
    stage.titleTex:SetHeight(10)
    stage.sideTex = stage:CreateTexture(nil, "BORDER")
    stage.sideTex:SetPoint("TOPLEFT", stage.titleTex, "BOTTOMLEFT", 0, 0)
    stage.sideTex:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", 1, 1)
    stage.sideTex:SetWidth(34)
    stage.pillTex = stage:CreateTexture(nil, "ARTWORK")
    stage.pillTex:SetPoint("TOPLEFT", stage.sideTex, "TOPRIGHT", 8, -8)
    stage.pillTex:SetSize(38, 8)
    stage.lineTex = stage:CreateTexture(nil, "ARTWORK")
    stage.lineTex:SetPoint("TOPLEFT", stage.pillTex, "BOTTOMLEFT", 0, -5)
    stage.lineTex:SetSize(56, 4)
  end
  UI.fill(stage.bgTex, c.page[1], c.page[2], c.page[3], c.page[4])
  UI.fill(stage.titleTex, c.title[1], c.title[2], c.title[3], c.title[4])
  UI.fill(stage.sideTex, c.side[1], c.side[2], c.side[3], c.side[4])
  UI.fill(stage.pillTex, c.accent[1], c.accent[2], c.accent[3], c.accent[4])
  UI.fill(stage.lineTex, c.muted[1], c.muted[2], c.muted[3], 0.6)
end

local function paintVoiceCard(card)
  local on = card.selected
  card.panel.accentEdge = on
  card.panel:paint()
  UI.font(card.name, "body")
  card.name:SetTextColor(Theme.color(on and "accent" or "ink"))
  UI.font(card.meta, "small")
  card.meta:SetTextColor(Theme.color("muted"))
  card.badge:setTone(on and "accent" or "muted")
  card.badge.frame:SetShown(on)
end

local function makeVoiceCard(parent)
  local btn = CreateFrame("Button", nil, parent)
  local panel = UI.Surface(btn, { pad = 10 })
  panel.frame:SetAllPoints(btn)
  local body = panel.body
  local card = { frame = btn, panel = panel, selected = false }

  card.badge = UI.Badge(body, { text = L.PROFILES_ACTIVE_BADGE, tone = "accent", height = 16 })
  card.badge.frame:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)

  card.name = body:CreateFontString(nil, "OVERLAY")
  card.name:SetWordWrap(false)
  card.name:SetJustifyH("LEFT")
  card.name:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  card.name:SetPoint("TOPRIGHT", card.badge.frame, "TOPLEFT", -6, 0)

  card.meta = body:CreateFontString(nil, "OVERLAY")
  card.meta:SetWordWrap(false)
  card.meta:SetJustifyH("LEFT")
  card.meta:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -18)
  card.meta:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -18)

  script(btn, "OnClick", function()
    if card.voiceKey and card.voiceKey ~= ns.Store.voice().key then
      ns.Store.useVoice(card.voiceKey)
    end
  end, "ProfilesView.pickVoice")

  UI.restyle(function() paintVoiceCard(card) end)
  return card
end

local function themeEntries()
  local out = { { name = "auto", label = L.THEME_AUTO } }
  for _, entry in ipairs(Theme.list()) do out[#out + 1] = entry end
  return out
end

local function layout()
  if not P.frame then return end
  local pad = Theme.metric("pad")
  local gap = Theme.metric("gap")
  local fullW = P.frame:GetWidth()
  if not fullW or fullW <= 0 then return end
  local viewW = math.max(200, fullW - BAR_W - BAR_GAP)
  local innerW = math.max(180, viewW - 2 * pad)
  P.body:SetWidth(viewW)

  -- Header
  local y = pad
  P.exportBtn.frame:ClearAllPoints()
  P.exportBtn.frame:SetPoint("TOPRIGHT", P.body, "TOPRIGHT", -pad, -y)
  local headW = math.max(100, innerW - P.exportBtn.frame:GetWidth() - gap)
  P.title:setWidth(headW)
  P.title.frame:ClearAllPoints()
  P.title.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  P.subtitle:setWidth(headW)
  P.subtitle.frame:ClearAllPoints()
  P.subtitle.frame:SetPoint("TOPLEFT", P.title.frame, "BOTTOMLEFT", 0, -3)
  y = y + math.max(P.exportBtn.frame:GetHeight(), P.title.frame:GetHeight() + P.subtitle.frame:GetHeight() + 4) + pad

  -- Theme cards panel
  local tCount = P.themeCount or 0
  local tCols = innerW >= 540 and 3 or 2
  local tInnerW = math.max(140, innerW - 24)
  local tColW = (tInnerW - (tCols - 1) * gap) / tCols
  local cardH = Theme.metric("cardH")
  local tRows = math.max(1, math.ceil(tCount / tCols))
  local tPanelH = (P.themePanel.headerHeight or 44) + tRows * cardH + (tRows - 1) * gap + 14
  P.themePanel.frame:ClearAllPoints()
  P.themePanel.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  P.themePanel.frame:SetSize(innerW, tPanelH)
  for i = 1, tCount do
    local card = P.themeCards[i]
    local col = (i - 1) % tCols
    local row = math.floor((i - 1) / tCols)
    card.width = tColW
    card:paint()
    card.frame:ClearAllPoints()
    card.frame:SetPoint("TOPLEFT", P.themePanel.body, "TOPLEFT", col * (tColW + gap), -(row * (cardH + gap)))
    card.frame:Show()
  end
  y = y + tPanelH + pad

  -- Voice profile cards panel
  local vCount = P.voiceCount or 0
  local vCols = innerW >= 460 and 2 or 1
  local vColW = (tInnerW - (vCols - 1) * gap) / vCols
  local vRows = math.max(1, math.ceil(vCount / vCols))
  local vPanelH = (P.voicesPanel.headerHeight or 44) + 32 + vRows * VOICE_CARD_H + (vRows - 1) * gap + 14
  P.voicesPanel.frame:ClearAllPoints()
  P.voicesPanel.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  P.voicesPanel.frame:SetSize(innerW, vPanelH)
  P.newVoiceBtn.frame:ClearAllPoints()
  P.newVoiceBtn.frame:SetPoint("TOPLEFT", P.voicesPanel.body, "TOPLEFT", 0, 0)
  for i = 1, vCount do
    local card = P.voiceCards[i]
    local col = (i - 1) % vCols
    local row = math.floor((i - 1) / vCols)
    card.frame:ClearAllPoints()
    card.frame:SetPoint("TOPLEFT", P.voicesPanel.body, "TOPLEFT", col * (vColW + gap), -(30 + row * (VOICE_CARD_H + gap)))
    card.frame:SetSize(vColW, VOICE_CARD_H)
    card.frame:Show()
  end
  y = y + vPanelH + pad

  -- Window scale panel
  P.scaleSlider.width = math.max(140, innerW - 24)
  P.scaleSlider:paint()
  local scalePad = P.scalePanel.pad or 12
  local scaleH = math.max(92, (P.scalePanel.headerHeight or 44) + (P.scaleSlider.frame:GetHeight() or 36) + scalePad)
  P.scalePanel.frame:ClearAllPoints()
  P.scalePanel.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  P.scalePanel.frame:SetSize(innerW, scaleH)
  P.scaleSlider.frame:ClearAllPoints()
  P.scaleSlider.frame:SetPoint("TOPLEFT", P.scalePanel.body, "TOPLEFT", 0, 0)
  y = y + scaleH + pad

  P.body:SetHeight(y)
  scrollTo(P.scroll:GetVerticalScroll())
end

function ProfilesView.refresh()
  if not P.frame then return end
  local entries = themeEntries()
  local setting = Theme.setting()
  P.themeCount = #entries
  for i, entry in ipairs(entries) do
    local card = P.themeCards[i]
    if not card then
      card = UI.Card(P.themePanel.body, {
        title = entry.label,
        caption = themeCaption(entry.name),
        onClick = function(w)
          if w.themeName then Theme.use(w.themeName) end
        end,
      })
      P.themeCards[i] = card
    end
    card.themeName = entry.name
    card:setTitle(entry.label)
    card:setCaption(themeCaption(entry.name))
    card:setSelected(setting == entry.name)
    paintThemeStage(card.stage, entry.name)
  end
  for i = #entries + 1, #P.themeCards do
    P.themeCards[i].themeName = nil
    P.themeCards[i].frame:Hide()
  end

  local voices = ns.Store.voices()
  local activeKey = ns.Store.voice().key
  P.voiceCount = #voices
  for i, voice in ipairs(voices) do
    local card = P.voiceCards[i]
    if not card then
      card = makeVoiceCard(P.voicesPanel.body)
      P.voiceCards[i] = card
    end
    card.voiceKey = voice.key
    card.selected = (voice.key == activeKey)
    card.name:SetText(inert(voice.name))
    local lineCount = 0
    for _, sc in ipairs(voice.scenes or {}) do lineCount = lineCount + #(sc.lines or {}) end
    card.meta:SetText(L("PROFILES_VOICE_META", #(voice.scenes or {}), lineCount))
    paintVoiceCard(card)
  end
  for i = #voices + 1, #P.voiceCards do
    P.voiceCards[i].voiceKey = nil
    P.voiceCards[i].frame:Hide()
  end

  if not P.scaleSlider.dragging then
    P.scaleSlider:set(ns.Store.settings().window.scale or 1)
  end

  layout()
end

function ProfilesView.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  P.frame = frame
  P.themeCards = {}
  P.voiceCards = {}
  P.themeCount = 0
  P.voiceCount = 0

  local scroll = CreateFrame("ScrollFrame", nil, frame)
  P.scroll = scroll
  scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(BAR_W + BAR_GAP), 0)
  scroll:EnableMouseWheel(true)

  local body = CreateFrame("Frame", nil, scroll)
  P.body = body
  scroll:SetScrollChild(body)

  local thumb = frame:CreateTexture(nil, "OVERLAY")
  P.thumb = thumb
  thumb:Hide()

  P.title = UI.Label(body, { text = L.PROFILES_TITLE, font = "head", color = "ink" })
  P.subtitle = UI.Label(body, { text = L.PROFILES_SUBTITLE, font = "small", color = "muted", wrap = true })
  P.exportBtn = UI.Button(body, {
    text = L.PROFILES_EXPORT_BTN,
    kind = "plain",
    onClick = function() ns.Window.open("settings", "share") end,
  })

  P.themePanel = UI.Surface(body, {
    title = L.PROFILES_THEME_TITLE,
    subtitle = L.PROFILES_THEME_SUB,
    pad = 12,
  })

  P.voicesPanel = UI.Surface(body, {
    title = L.PROFILES_VOICES_TITLE,
    subtitle = L.PROFILES_VOICES_SUB,
    pad = 12,
  })
  P.newVoiceBtn = UI.Button(P.voicesPanel.body, {
    text = L.PROFILES_NEW_VOICE,
    kind = "primary",
    onClick = function()
      local n = #ns.Store.voices() + 1
      local v = ns.Store.newVoice(L("PROFILES_NEW_VOICE_NAME", n))
      if v then ns.Store.useVoice(v.key) end
    end,
  })

  P.scalePanel = UI.Surface(body, {
    title = L.PROFILES_SCALE_TITLE,
    subtitle = L.PROFILES_SCALE_SUB,
    pad = 12,
  })
  P.scaleSlider = UI.Slider(P.scalePanel.body, {
    min = 0.6, max = 1.5, step = 0.05, format = "%.2fx", badge = true,
    minLabel = "0.60x", maxLabel = "1.50x",
    width = 300,
    onChange = function(val, w)
      if not w.dragging then ns.Window.setScale(val) end
    end,
  })
  P.scaleSlider.onDragEnd = function(val) ns.Window.setScale(val) end

  script(scroll, "OnMouseWheel", function(_, delta)
    scrollTo(scroll:GetVerticalScroll() - delta * WHEEL_ROWS * Theme.metric("row"))
  end, "ProfilesView.wheel")
  script(frame, "OnSizeChanged", layout, "ProfilesView.size")
  UI.restyle(function()
    UI.fillColor(P.thumb, "line")
    layout()
  end)
  return frame
end

ns.Window.view("profiles", {
  build = ProfilesView.build,
  show = function()
    ProfilesView.refresh()
    scrollTo(0)
  end,
  refresh = ProfilesView.refresh,
})

ns.ProfilesView = ProfilesView
