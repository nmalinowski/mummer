local _, ns = ...

-- The Voice & Accent hub: segmented bar switching Dialect (card grid + intensity slider + live
-- preview + typed chat toggles), Tongue (summary + toggle + open builder), and Manners & Speech
-- (manner kind, strength segmented bar, drunk/hurt toggles). Lua 5.1 only.
local VoiceView = {}
local V = VoiceView
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2
local THUMB_MIN = 16
local WHEEL_ROWS = 3
local CARD_H = 74
local MANNER_KINDS = { "none", "stutter", "lisp", "hiss", "growl" }

local activeTab = "dialect"

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function inert(s) return ns.ScenePage and ns.ScenePage.inert(s) or tostring(s or "") end

local function scrollRange()
  local bodyH = V.body:GetHeight() or 0
  local view = V.scroll:GetHeight() or 0
  return math.max(0, bodyH - view)
end

local function paintBar()
  local thumb = V.thumb
  local bodyH, view = V.body:GetHeight() or 0, V.scroll:GetHeight() or 0
  local maxScroll = scrollRange()
  if maxScroll <= 0 or view <= 0 or not V.scroll:IsShown() then thumb:Hide() return end
  local thumbH = math.max(THUMB_MIN, view * view / bodyH)
  local offset = (V.scroll:GetVerticalScroll() / maxScroll) * (view - thumbH)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", V.frame, "TOPRIGHT", 0, -offset)
  thumb:SetSize(BAR_W, thumbH)
  thumb:Show()
end

local function scrollTo(offset)
  if not V.scroll then return end
  local maxScroll = scrollRange()
  if offset > maxScroll then offset = maxScroll end
  if offset < 0 then offset = 0 end
  V.scroll:SetVerticalScroll(offset)
  paintBar()
end

local function sampleFor(voice, dialectName)
  if dialectName == "none" then return L.VOICE_SAMPLE_LINE end
  if ns.Dialect and ns.Dialect.apply then
    local out = ns.Dialect.apply(L.VOICE_SAMPLE_LINE, dialectName, voice.dialectCustom,
      100, voice.dialectWords, voice.dialectSounds, nil, voice.keepWords)
    if type(out) == "string" and out ~= "" then return out end
  end
  return L.VOICE_SAMPLE_LINE
end

local function paintDialectCard(card)
  local on = card.selected
  card.panel.accentEdge = on
  card.panel:paint()
  UI.font(card.title, "body")
  card.title:SetTextColor(Theme.color(on and "accent" or "ink"))
  UI.font(card.quote, "small")
  card.quote:SetTextColor(Theme.color("muted"))
  card.badge:setTone(on and "accent" or "muted")
end

local function makeDialectCard(parent)
  local btn = CreateFrame("Button", nil, parent)
  local panel = UI.Surface(btn, { pad = 8 })
  panel.frame:SetAllPoints(btn)
  local body = panel.body
  local card = { frame = btn, panel = panel, selected = false }

  card.badge = UI.Badge(body, { text = "", tone = "muted", height = 16 })
  card.badge.frame:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 0, 0)

  card.title = body:CreateFontString(nil, "OVERLAY")
  card.title:SetWordWrap(false)
  card.title:SetJustifyH("LEFT")
  card.title:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  card.title:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)

  card.quote = body:CreateFontString(nil, "OVERLAY")
  card.quote:SetWordWrap(false)
  card.quote:SetJustifyH("LEFT")
  card.quote:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
  card.quote:SetPoint("TOPRIGHT", card.title, "BOTTOMRIGHT", 0, -4)

  script(btn, "OnClick", function()
    if card.dialectName then
      ns.Store.updateVoice(ns.Store.voice().key, { dialect = card.dialectName })
    end
  end, "VoiceView.pickDialect")

  UI.restyle(function() paintDialectCard(card) end)
  return card
end

local function layout()
  if not V.frame then return end
  local pad = Theme.metric("pad")
  local gap = Theme.metric("gap")
  local fullW = V.frame:GetWidth()
  if not fullW or fullW <= 0 then return end
  local viewW = math.max(200, fullW - BAR_W - BAR_GAP)
  local innerW = math.max(180, viewW - 2 * pad)
  V.body:SetWidth(viewW)

  local y = pad
  V.customBtn.frame:ClearAllPoints()
  V.customBtn.frame:SetPoint("TOPRIGHT", V.body, "TOPRIGHT", -pad, -y)
  local headW = math.max(100, innerW - V.customBtn.frame:GetWidth() - gap)
  V.title:setWidth(headW)
  V.title.frame:ClearAllPoints()
  V.title.frame:SetPoint("TOPLEFT", V.body, "TOPLEFT", pad, -y)
  V.subtitle:setWidth(headW)
  V.subtitle.frame:ClearAllPoints()
  V.subtitle.frame:SetPoint("TOPLEFT", V.title.frame, "BOTTOMLEFT", 0, -3)
  y = y + math.max(V.customBtn.frame:GetHeight(), V.title.frame:GetHeight() + V.subtitle.frame:GetHeight() + 4) + pad

  V.tabs.frame:ClearAllPoints()
  V.tabs.frame:SetPoint("TOPLEFT", V.body, "TOPLEFT", pad, -y)
  y = y + V.tabs.frame:GetHeight() + pad

  V.dialectPane:SetShown(activeTab == "dialect")
  V.tonguePane:SetShown(activeTab == "tongue")
  V.mannersPane:SetShown(activeTab == "manners")

  if activeTab == "dialect" then
    V.dialectPane:ClearAllPoints()
    V.dialectPane:SetPoint("TOPLEFT", V.body, "TOPLEFT", pad, -y)
    V.dialectPane:SetWidth(innerW)

    local py = 0
    -- Bottom controls first: Intensity + Live Preview side by side when >= 480
    local intensityPad = V.intensityPanel.pad or 12
    local previewPad = V.previewPanel.pad or 12
    local sliderH = V.intensitySlider.frame:GetHeight() or 36
    local toggleH = V.typedToggle.frame:GetHeight() or Theme.metric("row")
    if innerW >= 480 then
      local halfW = (innerW - gap) / 2
      V.intensityPanel.frame:SetWidth(halfW)
      V.previewPanel.frame:SetWidth(halfW)
      V.intensitySlider.width = math.max(120, halfW - 24)
      V.intensitySlider:paint()
      sliderH = V.intensitySlider.frame:GetHeight() or 36
      V.previewText:setWidth(math.max(100, halfW - 24))
      local intH = (V.intensityPanel.headerHeight or 44) + sliderH + 10 + toggleH + intensityPad
      local prevH = (V.previewPanel.headerHeight or 44) + (V.previewText.frame:GetHeight() or 28) + previewPad
      local ctrlH = math.max(128, intH, prevH)

      V.intensityPanel.frame:ClearAllPoints()
      V.intensityPanel.frame:SetPoint("TOPLEFT", V.dialectPane, "TOPLEFT", 0, -py)
      V.intensityPanel.frame:SetSize(halfW, ctrlH)
      V.intensitySlider.frame:ClearAllPoints()
      V.intensitySlider.frame:SetPoint("TOPLEFT", V.intensityPanel.body, "TOPLEFT", 0, 0)
      V.typedToggle.frame:ClearAllPoints()
      V.typedToggle.frame:SetPoint("TOPLEFT", V.intensitySlider.frame, "BOTTOMLEFT", 0, -10)

      V.previewPanel.frame:ClearAllPoints()
      V.previewPanel.frame:SetPoint("TOPLEFT", V.dialectPane, "TOPLEFT", halfW + gap, -py)
      V.previewPanel.frame:SetSize(halfW, ctrlH)
      V.previewText.frame:ClearAllPoints()
      V.previewText.frame:SetPoint("TOPLEFT", V.previewPanel.body, "TOPLEFT", 0, 0)
      py = py + ctrlH + pad
    else
      V.intensityPanel.frame:SetWidth(innerW)
      V.intensitySlider.width = math.max(120, innerW - 24)
      V.intensitySlider:paint()
      sliderH = V.intensitySlider.frame:GetHeight() or 36
      local intH = math.max(128, (V.intensityPanel.headerHeight or 44) + sliderH + 10 + toggleH + intensityPad)

      V.intensityPanel.frame:ClearAllPoints()
      V.intensityPanel.frame:SetPoint("TOPLEFT", V.dialectPane, "TOPLEFT", 0, -py)
      V.intensityPanel.frame:SetSize(innerW, intH)
      V.intensitySlider.frame:ClearAllPoints()
      V.intensitySlider.frame:SetPoint("TOPLEFT", V.intensityPanel.body, "TOPLEFT", 0, 0)
      V.typedToggle.frame:ClearAllPoints()
      V.typedToggle.frame:SetPoint("TOPLEFT", V.intensitySlider.frame, "BOTTOMLEFT", 0, -10)
      py = py + intH + gap

      V.previewPanel.frame:SetWidth(innerW)
      V.previewText:setWidth(math.max(100, innerW - 24))
      local prevH = math.max(96, (V.previewPanel.headerHeight or 44) + (V.previewText.frame:GetHeight() or 28) + previewPad)
      V.previewPanel.frame:ClearAllPoints()
      V.previewPanel.frame:SetPoint("TOPLEFT", V.dialectPane, "TOPLEFT", 0, -py)
      V.previewPanel.frame:SetSize(innerW, prevH)
      V.previewText.frame:ClearAllPoints()
      V.previewText.frame:SetPoint("TOPLEFT", V.previewPanel.body, "TOPLEFT", 0, 0)
      py = py + prevH + pad
    end

    -- Dialect selector card grid
    local cols = innerW >= 560 and 3 or (innerW >= 340 and 2 or 1)
    local colW = (innerW - (cols - 1) * gap) / cols
    local count = V.dialectCount or 0
    for i = 1, count do
      local card = V.cards[i]
      local col = (i - 1) % cols
      local row = math.floor((i - 1) / cols)
      card.frame:ClearAllPoints()
      card.frame:SetPoint("TOPLEFT", V.dialectPane, "TOPLEFT", col * (colW + gap), -(py + row * (CARD_H + gap)))
      card.frame:SetSize(colW, CARD_H)
      card.frame:Show()
    end
    local rows = math.ceil(count / cols)
    if rows > 0 then py = py + rows * CARD_H + (rows - 1) * gap end
    V.dialectPane:SetHeight(py)
    y = y + py + pad

  elseif activeTab == "tongue" then
    V.tonguePane:ClearAllPoints()
    V.tonguePane:SetPoint("TOPLEFT", V.body, "TOPLEFT", pad, -y)
    V.tonguePane:SetWidth(innerW)
    V.tonguePanel.frame:SetWidth(innerW)
    V.tongueSummary:setWidth(math.max(120, innerW - 24))
    local tPad = V.tonguePanel.pad or 12
    local tContentH = (V.tongueToggle.frame:GetHeight() or Theme.metric("row")) + 8
      + (V.tongueSummary.frame:GetHeight() or 16) + 10
      + (V.openTongueBtn.frame:GetHeight() or Theme.metric("row"))
    local tongueH = math.max(130, (V.tonguePanel.headerHeight or 44) + tContentH + tPad)
    V.tonguePanel.frame:ClearAllPoints()
    V.tonguePanel.frame:SetPoint("TOPLEFT", V.tonguePane, "TOPLEFT", 0, 0)
    V.tonguePanel.frame:SetSize(innerW, tongueH)
    V.tongueToggle.frame:ClearAllPoints()
    V.tongueToggle.frame:SetPoint("TOPLEFT", V.tonguePanel.body, "TOPLEFT", 0, 0)
    V.tongueSummary.frame:ClearAllPoints()
    V.tongueSummary.frame:SetPoint("TOPLEFT", V.tongueToggle.frame, "BOTTOMLEFT", 0, -8)
    V.openTongueBtn.frame:ClearAllPoints()
    V.openTongueBtn.frame:SetPoint("TOPLEFT", V.tongueSummary.frame, "BOTTOMLEFT", 0, -10)
    V.tonguePane:SetHeight(tongueH)
    y = y + tongueH + pad

  elseif activeTab == "manners" then
    local rowH = Theme.metric("row")
    local mPad = V.mannersPanel.pad or pad
    local mH = math.max(180, (V.mannersPanel.headerHeight or 44) + 64 + 3 * rowH + mPad)
    V.mannersPane:ClearAllPoints()
    V.mannersPane:SetPoint("TOPLEFT", V.body, "TOPLEFT", pad, -y)
    V.mannersPane:SetWidth(innerW)
    V.mannersPanel.frame:ClearAllPoints()
    V.mannersPanel.frame:SetPoint("TOPLEFT", V.mannersPane, "TOPLEFT", 0, 0)
    V.mannersPanel.frame:SetSize(innerW, mH)
    V.mannerKindLabel.frame:ClearAllPoints()
    V.mannerKindLabel.frame:SetPoint("TOPLEFT", V.mannersPanel.body, "TOPLEFT", 0, 0)
    V.mannerKindSeg.frame:ClearAllPoints()
    V.mannerKindSeg.frame:SetPoint("TOPLEFT", V.mannerKindLabel.frame, "BOTTOMLEFT", 0, -6)
    V.mannerLevelLabel.frame:ClearAllPoints()
    V.mannerLevelLabel.frame:SetPoint("TOPLEFT", V.mannerKindSeg.frame, "BOTTOMLEFT", 0, -10)
    V.mannerLevelSeg.frame:ClearAllPoints()
    V.mannerLevelSeg.frame:SetPoint("TOPLEFT", V.mannerLevelLabel.frame, "BOTTOMLEFT", 0, -6)
    V.drunkToggle.frame:ClearAllPoints()
    V.drunkToggle.frame:SetPoint("TOPLEFT", V.mannerLevelSeg.frame, "BOTTOMLEFT", 0, -12)
    V.woundToggle.frame:ClearAllPoints()
    V.woundToggle.frame:SetPoint("LEFT", V.drunkToggle.frame, "RIGHT", 16, 0)
    V.mannersPane:SetHeight(mH)
    y = y + mH + pad
  end

  V.body:SetHeight(y)
  scrollTo(V.scroll:GetVerticalScroll())
end

function VoiceView.refresh()
  if not V.frame then return end
  local voice = ns.Store.voice()
  local list = ns.Dialect.list(voice.dialectCustomName)
  V.dialectCount = #list
  local current = voice.dialect or "none"
  for i, item in ipairs(list) do
    local card = V.cards[i]
    if not card then
      card = makeDialectCard(V.dialectPane)
      V.cards[i] = card
    end
    card.dialectName = item.name
    card.selected = (item.name == current)
    card.title:SetText(inert(item.label))
    card.quote:SetText('"' .. inert(sampleFor(voice, item.name)) .. '"')
    local tag = item.name == "none" and L.VOICE_TAG_PLAIN
      or (item.name == "custom" and L.VOICE_TAG_CUSTOM or L.VOICE_TAG_BUILTIN)
    card.badge:setText(tag)
    paintDialectCard(card)
  end
  for i = #list + 1, #V.cards do
    V.cards[i].dialectName = nil
    V.cards[i].frame:Hide()
  end

  if not V.intensitySlider.dragging then
    V.intensitySlider:set(voice.dialectStrength or 100)
  end
  V.typedToggle:set(voice.dialectLive and true or false)

  local preview = ns.Dialect.apply(L.VOICE_PREVIEW_LINE, current, voice.dialectCustom,
    voice.dialectStrength or 100, voice.dialectWords, voice.dialectSounds, nil, voice.keepWords)
  V.previewPanel:setTitle(L("VOICE_PREVIEW_SAYS", inert(voice.name)))
  V.previewText:setText('"' .. inert(preview or L.VOICE_PREVIEW_LINE) .. '"')

  -- Tongue summary
  local tName = voice.tongueName and voice.tongueName ~= "" and inert(voice.tongueName) or L.VOICE_TONGUE_UNNAMED
  local tWords = #(voice.tongueWords or {})
  local tRules = #(voice.tongueRules or {})
  V.tongueToggle:set(voice.tongueOn and true or false)
  V.tongueSummary:setText(L("VOICE_TONGUE_SUMMARY", tName, tWords, tRules))

  -- Manners
  V.mannerKindSeg:set(voice.manner or "none")
  V.mannerLevelSeg:set(voice.mannerLevel or 0)
  V.drunkToggle:set(voice.speechDrunk and true or false)
  V.woundToggle:set(voice.speechHurt and true or false)

  layout()
end

function VoiceView.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  V.frame = frame
  V.cards = {}
  V.dialectCount = 0

  local scroll = CreateFrame("ScrollFrame", nil, frame)
  V.scroll = scroll
  scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(BAR_W + BAR_GAP), 0)
  scroll:EnableMouseWheel(true)

  local body = CreateFrame("Frame", nil, scroll)
  V.body = body
  scroll:SetScrollChild(body)

  local thumb = frame:CreateTexture(nil, "OVERLAY")
  V.thumb = thumb
  thumb:Hide()

  V.title = UI.Label(body, { text = L.NAV_VOICE, font = "head", color = "ink" })
  V.subtitle = UI.Label(body, { text = L.VOICE_SUBTITLE, font = "small", color = "muted", wrap = true })
  V.customBtn = UI.Button(body, {
    text = L.VOICE_CUSTOM_BTN,
    kind = "plain",
    onClick = function() ns.Window.open("dialect") end,
  })

  V.tabs = UI.Segmented(body, {
    options = {
      { value = "dialect", text = L.NAV_DIALECT },
      { value = "tongue", text = L.NAV_TONGUE },
      { value = "manners", text = L.VOICE_TAB_MANNERS },
    },
    value = activeTab,
    onChange = function(val)
      activeTab = val
      layout()
      scrollTo(0)
    end,
  })

  -- Dialect pane
  V.dialectPane = CreateFrame("Frame", nil, body)
  V.intensityPanel = UI.Surface(V.dialectPane, {
    title = L.VOICE_INTENSITY_TITLE,
    subtitle = L.VOICE_INTENSITY_SUB,
    pad = 12,
  })
  V.intensitySlider = UI.Slider(V.intensityPanel.body, {
    min = 0, max = 100, step = 5, format = "%d%%", badge = true,
    minLabel = L.VOICE_INTENSITY_MIN, maxLabel = L.VOICE_INTENSITY_MAX,
    width = 200,
    onChange = function(val)
      ns.Store.updateVoice(ns.Store.voice().key, { dialectStrength = val })
    end,
  })
  V.typedToggle = UI.Toggle(V.intensityPanel.body, {
    label = L.VOICE_TYPED_TOGGLE,
    onChange = function(on)
      ns.Store.updateVoice(ns.Store.voice().key, { dialectLive = on })
    end,
  })

  V.previewPanel = UI.Surface(V.dialectPane, {
    title = L.VOICE_PREVIEW_TITLE,
    subtitle = L.VOICE_PREVIEW_SUB,
    pad = 12,
  })
  V.previewText = UI.Label(V.previewPanel.body, { text = "", font = "body", color = "ink", wrap = true })

  -- Tongue pane
  V.tonguePane = CreateFrame("Frame", nil, body)
  V.tonguePanel = UI.Surface(V.tonguePane, {
    title = L.NAV_TONGUE,
    subtitle = L.VOICE_TONGUE_SUB,
    pad = 12,
  })
  V.tongueToggle = UI.Toggle(V.tonguePanel.body, {
    label = L.VOICE_TONGUE_ENABLE,
    onChange = function(on)
      ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = on })
    end,
  })
  V.tongueSummary = UI.Label(V.tonguePanel.body, { text = "", font = "small", color = "muted", wrap = true })
  V.openTongueBtn = UI.Button(V.tonguePanel.body, {
    text = L.VOICE_TONGUE_OPEN,
    kind = "primary",
    onClick = function() ns.Window.open("tongue") end,
  })

  -- Manners pane
  V.mannersPane = CreateFrame("Frame", nil, body)
  V.mannersPanel = UI.Surface(V.mannersPane, {
    title = L.VOICE_TAB_MANNERS,
    subtitle = L.VOICE_MANNERS_SUB,
    pad = 12,
  })
  V.mannerKindLabel = UI.Label(V.mannersPanel.body, { text = L.VOICE_MANNER_KIND, font = "small", color = "muted" })
  local kindOpts = {}
  for _, k in ipairs(MANNER_KINDS) do
    kindOpts[#kindOpts + 1] = { value = k, text = L["SETTINGS_MANNER_" .. string.upper(k)] }
  end
  V.mannerKindSeg = UI.Segmented(V.mannersPanel.body, {
    options = kindOpts,
    onChange = function(val)
      ns.Store.updateVoice(ns.Store.voice().key, { manner = val })
    end,
  })
  V.mannerLevelLabel = UI.Label(V.mannersPanel.body, { text = L.VOICE_MANNER_LEVEL, font = "small", color = "muted" })
  V.mannerLevelSeg = UI.Segmented(V.mannersPanel.body, {
    options = {
      { value = 0, text = L.VOICE_LEVEL_0 },
      { value = 1, text = L.VOICE_LEVEL_1 },
      { value = 2, text = L.VOICE_LEVEL_2 },
      { value = 3, text = L.VOICE_LEVEL_3 },
    },
    onChange = function(val)
      ns.Store.updateVoice(ns.Store.voice().key, { mannerLevel = val })
    end,
  })
  V.drunkToggle = UI.Toggle(V.mannersPanel.body, {
    label = L.VOICE_DRUNK_TOGGLE,
    onChange = function(on) ns.Store.updateVoice(ns.Store.voice().key, { speechDrunk = on }) end,
  })
  V.woundToggle = UI.Toggle(V.mannersPanel.body, {
    label = L.VOICE_WOUND_TOGGLE,
    onChange = function(on) ns.Store.updateVoice(ns.Store.voice().key, { speechHurt = on }) end,
  })

  script(scroll, "OnMouseWheel", function(_, delta)
    scrollTo(scroll:GetVerticalScroll() - delta * WHEEL_ROWS * Theme.metric("row"))
  end, "VoiceView.wheel")
  script(frame, "OnSizeChanged", layout, "VoiceView.size")
  UI.restyle(function()
    UI.fillColor(V.thumb, "line")
    layout()
  end)
  return frame
end

ns.Window.view("voice", {
  build = VoiceView.build,
  show = function(tab)
    if tab == "dialect" or tab == "tongue" or tab == "manners" then
      activeTab = tab
      if V.tabs then V.tabs:set(tab) end
    end
    VoiceView.refresh()
    scrollTo(0)
  end,
  refresh = VoiceView.refresh,
})

ns.VoiceView = VoiceView
