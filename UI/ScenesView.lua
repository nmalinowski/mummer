local _, ns = ...

-- The Scenes view: segmented category filter (All, Social, Combat, Travel, Idle), search box,
-- "+ New scene" button, and a responsive 2-column grid of styled scene cards with sample line
-- preview, "Edit lines" button, and inline enable toggle. Cards are pooled and reused so
-- refreshes never allocate frames or leak restylers. Lua 5.1 only.
local ScenesView = {}
local S = ScenesView
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2
local THUMB_MIN = 16
local WHEEL_ROWS = 3
local CARD_H = 118
local ICON_SIZE = 24
local NO_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local category = "all"
local searchText = ""

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function inert(s) return ns.ScenePage and ns.ScenePage.inert(s) or tostring(s or "") end

local function scrollRange()
  local bodyH = S.body:GetHeight() or 0
  local view = S.scroll:GetHeight() or 0
  return math.max(0, bodyH - view)
end

local function paintBar()
  local thumb = S.thumb
  local bodyH, view = S.body:GetHeight() or 0, S.scroll:GetHeight() or 0
  local maxScroll = scrollRange()
  if maxScroll <= 0 or view <= 0 or not S.scroll:IsShown() then thumb:Hide() return end
  local thumbH = math.max(THUMB_MIN, view * view / bodyH)
  local offset = (S.scroll:GetVerticalScroll() / maxScroll) * (view - thumbH)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", S.frame, "TOPRIGHT", 0, -offset)
  thumb:SetSize(BAR_W, thumbH)
  thumb:Show()
end

local function scrollTo(offset)
  if not S.scroll then return end
  local maxScroll = scrollRange()
  if offset > maxScroll then offset = maxScroll end
  if offset < 0 then offset = 0 end
  S.scroll:SetVerticalScroll(offset)
  paintBar()
end

local function newScene()
  local name, number = L.NEW_SCENE_NAME, 1
  while ns.Store.scene(name) do
    number = number + 1
    name = L("NEW_SCENE_NAME_N", number)
  end
  local scene, err = ns.Store.addScene(name)
  if not scene then print(err) return end
  ns.Window.showScene(scene.id, { rename = true })
end

-- Derive a scene's category and trigger summary from the moments attached to it.
local function sceneMeta(voice, scene)
  local firstMoment
  for _, m in ipairs(voice.moments or {}) do
    if m.sceneId == scene.id then
      firstMoment = m
      break
    end
  end
  local cat = "idle"
  local trigger = L.SCENES_TRIGGER_MANUAL
  if firstMoment and type(firstMoment.type) == "string" then
    local prefix = firstMoment.type:match("^([^%.]+)")
    if prefix == "combat" or prefix == "spell" or prefix == "threshold" or prefix == "target" then
      cat = "combat"
    elseif prefix == "travel" or prefix == "world" or prefix == "gather" then
      cat = "travel"
    elseif prefix == "social" or prefix == "presence" or prefix == "replies" or prefix == "progress" then
      cat = "social"
    else
      cat = "idle"
    end
    local labelKey = "MOMENT_" .. firstMoment.type
    trigger = rawget(L, labelKey) or firstMoment.type
  end
  return cat, trigger
end

local CAT_BADGE = {
  social = "SCENES_CAT_SOCIAL",
  combat = "SCENES_CAT_COMBAT",
  travel = "SCENES_CAT_TRAVEL",
  idle = "SCENES_CAT_IDLE",
}

local function firstEnabledLine(scene)
  local count = 0
  local preview
  for _, line in ipairs(scene.lines or {}) do
    if line.enabled ~= false then
      count = count + 1
      if not preview and type(line.text) == "string" and line.text ~= "" then
        preview = line.text
      end
    end
  end
  return count, preview
end

local function paintCard(card)
  UI.font(card.title, "body")
  card.title:SetTextColor(Theme.color(card.sceneEnabled and "ink" or "muted"))
  UI.font(card.trigger, "small")
  card.trigger:SetTextColor(Theme.color("muted"))
  UI.font(card.quote, "small")
  card.quote:SetTextColor(Theme.color("muted"))
  UI.font(card.count, "small")
  card.count:SetTextColor(Theme.color("muted"))
  card.quoteBorder:setColors("line", "page")
  card.iconBorder:setColors("line", "page")
  card.toggle.width = Theme.metric("toggleW")
  card.toggle:paint()
end

local function makeCard(parent)
  local panel = UI.Surface(parent, { pad = 10 })
  local body = panel.body
  local card = { panel = panel, frame = panel.frame, sceneEnabled = true }

  local iconBox = CreateFrame("Frame", nil, body)
  iconBox:SetSize(ICON_SIZE, ICON_SIZE)
  iconBox:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  card.iconBorder = UI.rounded(iconBox, { radius = 6, fill = "page", edge = "line" })
  card.icon = iconBox:CreateTexture(nil, "ARTWORK")
  card.icon:SetPoint("TOPLEFT", iconBox, "TOPLEFT", 2, -2)
  card.icon:SetPoint("BOTTOMRIGHT", iconBox, "BOTTOMRIGHT", -2, 2)

  card.badge = UI.Badge(body, { text = "", tone = "accent", height = 16 })
  card.badge.frame:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)

  card.title = body:CreateFontString(nil, "OVERLAY")
  card.title:SetWordWrap(false)
  card.title:SetJustifyH("LEFT")
  card.title:SetPoint("TOPLEFT", iconBox, "TOPRIGHT", 8, 1)
  card.title:SetPoint("RIGHT", card.badge.frame, "LEFT", -6, 0)

  card.trigger = body:CreateFontString(nil, "OVERLAY")
  card.trigger:SetWordWrap(false)
  card.trigger:SetJustifyH("LEFT")
  card.trigger:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -2)
  card.trigger:SetPoint("RIGHT", body, "RIGHT", 0, 0)

  local quoteBox = CreateFrame("Frame", nil, body)
  quoteBox:SetHeight(28)
  quoteBox:SetPoint("TOPLEFT", iconBox, "BOTTOMLEFT", 0, -8)
  quoteBox:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, -32)
  card.quoteBox = quoteBox
  card.quoteBorder = UI.rounded(quoteBox, { radius = 6, fill = "page", edge = "line" })
  card.quote = quoteBox:CreateFontString(nil, "OVERLAY")
  card.quote:SetWordWrap(false)
  card.quote:SetJustifyH("LEFT")
  card.quote:SetPoint("LEFT", quoteBox, "LEFT", 6, 0)
  card.quote:SetPoint("RIGHT", quoteBox, "RIGHT", -6, 0)

  card.toggle = UI.Toggle(body, {
    label = "",
    width = Theme.metric("toggleW"),
    onChange = function(on)
      if card.sceneId then ns.Store.updateScene(card.sceneId, { enabled = on }) end
    end,
  })
  card.toggle.frame:ClearAllPoints()
  card.toggle.frame:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)

  card.editBtn = UI.Button(body, {
    text = L.SCENES_EDIT_LINES,
    kind = "plain",
    onClick = function()
      if card.sceneId then ns.Window.showScene(card.sceneId) end
    end,
  })
  card.editBtn.frame:ClearAllPoints()
  card.editBtn.frame:SetPoint("RIGHT", card.toggle.frame, "LEFT", -6, 0)

  card.count = body:CreateFontString(nil, "OVERLAY")
  card.count:SetWordWrap(false)
  card.count:SetJustifyH("LEFT")
  card.count:SetPoint("LEFT", body, "LEFT", 0, 0)
  card.count:SetPoint("BOTTOM", body, "BOTTOM", 0, 4)
  card.count:SetPoint("RIGHT", card.editBtn.frame, "LEFT", -6, 0)

  UI.Tooltip.attach(panel.frame, function()
    if not card.sceneId then return nil end
    local sc = ns.Store.scene(card.sceneId)
    if not sc then return nil end
    local count = firstEnabledLine(sc)
    local text = count == 0 and L.SCENE_NO_LINES_TIP or L("SCENE_LINES_TIP", count)
    if sc.enabled == false then text = L("SCENE_OFF_TIP", text) end
    return text
  end)

  UI.restyle(function() paintCard(card) end)
  return card
end

local function filteredScenes(voice)
  local out = {}
  local needle = (searchText or ""):lower()
  for _, scene in ipairs(voice.scenes or {}) do
    local cat, trigger = sceneMeta(voice, scene)
    local catOk = (category == "all" or cat == category)
    local searchOk = (needle == "" or (scene.name or ""):lower():find(needle, 1, true)
      or trigger:lower():find(needle, 1, true))
    if catOk and searchOk then
      out[#out + 1] = { scene = scene, cat = cat, trigger = trigger }
    end
  end
  return out
end

local function layout()
  if not S.frame then return end
  local pad = Theme.metric("pad")
  local gap = Theme.metric("gap")
  local fullW = S.frame:GetWidth()
  if not fullW or fullW <= 0 then return end
  local viewW = math.max(200, fullW - BAR_W - BAR_GAP)
  local innerW = math.max(180, viewW - 2 * pad)
  S.body:SetWidth(viewW)

  -- Header
  local y = pad
  S.newBtn.frame:ClearAllPoints()
  S.newBtn.frame:SetPoint("TOPRIGHT", S.body, "TOPRIGHT", -pad, -y)
  local headW = math.max(100, innerW - S.newBtn.frame:GetWidth() - gap)
  S.title:setWidth(headW)
  S.title.frame:ClearAllPoints()
  S.title.frame:SetPoint("TOPLEFT", S.body, "TOPLEFT", pad, -y)
  S.subtitle:setWidth(headW)
  S.subtitle.frame:ClearAllPoints()
  S.subtitle.frame:SetPoint("TOPLEFT", S.title.frame, "BOTTOMLEFT", 0, -3)
  y = y + math.max(S.newBtn.frame:GetHeight(), S.title.frame:GetHeight() + S.subtitle.frame:GetHeight() + 4) + pad

  -- Category filter + search row
  S.catSeg.frame:ClearAllPoints()
  S.catSeg.frame:SetPoint("TOPLEFT", S.body, "TOPLEFT", pad, -y)
  local segW = S.catSeg.frame:GetWidth()
  if innerW - segW - gap >= 140 then
    S.search.width = innerW - segW - gap
    S.search:paint()
    S.search.frame:ClearAllPoints()
    S.search.frame:SetPoint("LEFT", S.catSeg.frame, "RIGHT", gap, 0)
    y = y + math.max(S.catSeg.frame:GetHeight(), S.search.frame:GetHeight()) + pad
  else
    y = y + S.catSeg.frame:GetHeight() + gap
    S.search.width = innerW
    S.search:paint()
    S.search.frame:ClearAllPoints()
    S.search.frame:SetPoint("TOPLEFT", S.body, "TOPLEFT", pad, -y)
    y = y + S.search.frame:GetHeight() + pad
  end

  -- Grid of scene cards
  local shown = S.shownCount or 0
  if shown == 0 then
    S.emptyLabel:setWidth(innerW)
    S.emptyLabel.frame:ClearAllPoints()
    S.emptyLabel.frame:SetPoint("TOPLEFT", S.body, "TOPLEFT", pad, -y)
    S.emptyLabel.frame:Show()
    y = y + S.emptyLabel.frame:GetHeight() + pad
  else
    S.emptyLabel.frame:Hide()
    local cols = innerW >= 480 and 2 or 1
    local colW = (innerW - (cols - 1) * gap) / cols
    for i = 1, shown do
      local card = S.pool[i]
      local col = (i - 1) % cols
      local row = math.floor((i - 1) / cols)
      card.frame:ClearAllPoints()
      card.frame:SetPoint("TOPLEFT", S.body, "TOPLEFT", pad + col * (colW + gap), -(y + row * (CARD_H + gap)))
      card.frame:SetSize(colW, CARD_H)
      card.frame:Show()
    end
    local rows = math.ceil(shown / cols)
    y = y + rows * CARD_H + (rows - 1) * gap + pad
  end

  S.body:SetHeight(y)
  scrollTo(S.scroll:GetVerticalScroll())
end

function ScenesView.refresh()
  if not S.frame then return end
  local voice = ns.Store.voice()
  local items = filteredScenes(voice)
  S.shownCount = #items
  for i, entry in ipairs(items) do
    local card = S.pool[i]
    if not card then
      card = makeCard(S.body)
      S.pool[i] = card
    end
    local scene = entry.scene
    card.sceneId = scene.id
    card.sceneEnabled = scene.enabled ~= false
    card.icon:SetTexture(scene.icon or NO_ICON)
    card.title:SetText(inert(scene.name))
    card.trigger:SetText(entry.trigger)
    card.badge:setText(L[CAT_BADGE[entry.cat]] or entry.cat)
    card.badge:setTone(card.sceneEnabled and "accent" or "muted")
    local count, preview = firstEnabledLine(scene)
    card.quote:SetText(preview and ('"' .. inert(preview) .. '"') or L.SCENES_NO_LINES)
    card.count:SetText(count == 0 and (L.GLYPH_WARNING .. " " .. L("SCENES_LINE_COUNT", count)) or L("SCENES_LINE_COUNT", count))
    card.toggle:set(card.sceneEnabled)
    card.panel.accentEdge = false
    paintCard(card)
  end
  for i = #items + 1, #S.pool do
    S.pool[i].sceneId = nil
    S.pool[i].frame:Hide()
  end
  S.emptyLabel:setText(searchText ~= "" and L.FILTER_SCENES_NONE or L.NO_SCENES)
  layout()
end

function ScenesView.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  S.frame = frame
  S.pool = {}
  S.shownCount = 0

  local scroll = CreateFrame("ScrollFrame", nil, frame)
  S.scroll = scroll
  scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(BAR_W + BAR_GAP), 0)
  scroll:EnableMouseWheel(true)

  local body = CreateFrame("Frame", nil, scroll)
  S.body = body
  scroll:SetScrollChild(body)

  local thumb = frame:CreateTexture(nil, "OVERLAY")
  S.thumb = thumb
  thumb:Hide()

  S.title = UI.Label(body, { text = L.NAV_SCENES, font = "head", color = "ink" })
  S.subtitle = UI.Label(body, { text = L.SCENES_SUBTITLE, font = "small", color = "muted", wrap = true })
  S.newBtn = UI.Button(body, { text = L.NEW_SCENE_BUTTON, kind = "primary", onClick = newScene })

  S.catSeg = UI.Segmented(body, {
    options = {
      { value = "all", text = L.SCENES_CAT_ALL },
      { value = "social", text = L.SCENES_CAT_SOCIAL },
      { value = "combat", text = L.SCENES_CAT_COMBAT },
      { value = "travel", text = L.SCENES_CAT_TRAVEL },
      { value = "idle", text = L.SCENES_CAT_IDLE },
    },
    value = category,
    onChange = function(val)
      category = val
      ScenesView.refresh()
      scrollTo(0)
    end,
  })

  S.search = UI.Edit(body, {
    placeholder = L.FILTER_SCENES,
    width = 180,
    onChange = function(text)
      searchText = text or ""
      ScenesView.refresh()
      scrollTo(0)
    end,
  })

  S.emptyLabel = UI.Label(body, { text = L.NO_SCENES, color = "muted", wrap = true, justify = "CENTER" })
  S.emptyLabel.frame:Hide()

  script(scroll, "OnMouseWheel", function(_, delta)
    scrollTo(scroll:GetVerticalScroll() - delta * WHEEL_ROWS * Theme.metric("row"))
  end, "ScenesView.wheel")
  script(frame, "OnSizeChanged", layout, "ScenesView.size")
  UI.restyle(function()
    UI.fillColor(S.thumb, "line")
    layout()
  end)
  return frame
end

ns.Window.view("scenes", {
  build = ScenesView.build,
  show = function()
    ScenesView.refresh()
    scrollTo(0)
  end,
  refresh = ScenesView.refresh,
})

ns.ScenesView = ScenesView
