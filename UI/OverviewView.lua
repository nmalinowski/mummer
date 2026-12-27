local _, ns = ...

-- The Overview dashboard: character at a glance — four metric cards, two live status panels
-- (Armed & listening, Session), and four quick-reach toggles. Built on first open. Lua 5.1 only.
local Overview = {}
local O = Overview
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2
local THUMB_MIN = 16
local WHEEL_ROWS = 3
local METRIC_H = 74
local STATUS_H = 136
local TOGGLE_ROW_H = 44

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function inert(s) return ns.ScenePage and ns.ScenePage.inert(s) or tostring(s or "") end

local function scrollRange()
  local bodyH = O.body:GetHeight() or 0
  local view = O.scroll:GetHeight() or 0
  return math.max(0, bodyH - view)
end

local function paintBar()
  local thumb = O.thumb
  local bodyH, view = O.body:GetHeight() or 0, O.scroll:GetHeight() or 0
  local maxScroll = scrollRange()
  if maxScroll <= 0 or view <= 0 or not O.scroll:IsShown() then thumb:Hide() return end
  local thumbH = math.max(THUMB_MIN, view * view / bodyH)
  local offset = (O.scroll:GetVerticalScroll() / maxScroll) * (view - thumbH)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", O.frame, "TOPRIGHT", 0, -offset)
  thumb:SetSize(BAR_W, thumbH)
  thumb:Show()
end

local function scrollTo(offset)
  if not O.scroll then return end
  local maxScroll = scrollRange()
  if offset > maxScroll then offset = maxScroll end
  if offset < 0 then offset = 0 end
  O.scroll:SetVerticalScroll(offset)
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

local function dialectLabel(voice)
  local id = voice.dialect or "none"
  if id == "custom" and voice.dialectCustomName and voice.dialectCustomName ~= "" then
    return inert(voice.dialectCustomName)
  end
  if ns.Dialect and ns.Dialect.list then
    for _, item in ipairs(ns.Dialect.list(voice.dialectCustomName)) do
      if item.name == id then return item.label end
    end
  end
  return L.DIALECT_NONE
end

local function quietLabel(val)
  if val == "raid" then return L.SETTINGS_QUIET_RAID end
  if val == "raidpvp" then return L.SETTINGS_QUIET_RAIDPVP end
  if val == "all" then return L.SETTINGS_QUIET_ALL end
  return L.SETTINGS_QUIET_OFF
end

local function makeMetricCard(parent, heading)
  local panel = UI.Surface(parent, { pad = 10 })
  local body = panel.body
  panel.head = body:CreateFontString(nil, "OVERLAY")
  panel.head:SetWordWrap(false)
  panel.head:SetJustifyH("LEFT")
  panel.head:SetPoint("TOPLEFT", body, "TOPLEFT", 0, 0)
  panel.head:SetPoint("TOPRIGHT", body, "TOPRIGHT", 0, 0)
  UI.font(panel.head, "small")
  panel.head:SetText(heading)

  panel.value = body:CreateFontString(nil, "OVERLAY")
  panel.value:SetWordWrap(false)
  panel.value:SetJustifyH("LEFT")
  panel.value:SetPoint("TOPLEFT", panel.head, "BOTTOMLEFT", 0, -4)
  panel.value:SetPoint("TOPRIGHT", panel.head, "BOTTOMRIGHT", 0, -4)

  panel.sub = body:CreateFontString(nil, "OVERLAY")
  panel.sub:SetWordWrap(false)
  panel.sub:SetJustifyH("LEFT")
  panel.sub:SetPoint("TOPLEFT", panel.value, "BOTTOMLEFT", 0, -3)
  panel.sub:SetPoint("TOPRIGHT", panel.value, "BOTTOMRIGHT", 0, -3)

  UI.restyle(function()
    UI.font(panel.head, "small"); panel.head:SetTextColor(Theme.color("muted"))
    UI.font(panel.value, "head"); panel.value:SetTextColor(Theme.color("ink"))
    UI.font(panel.sub, "small"); panel.sub:SetTextColor(Theme.color("muted"))
  end)
  return panel
end

local function makeKVRow(parent, labelText)
  local row = CreateFrame("Frame", nil, parent)
  row:SetHeight(20)
  row.key = row:CreateFontString(nil, "OVERLAY")
  row.key:SetWordWrap(false)
  row.key:SetJustifyH("LEFT")
  row.key:SetPoint("LEFT", row, "LEFT", 0, 0)
  UI.font(row.key, "small")
  row.key:SetText(labelText)
  row.val = row:CreateFontString(nil, "OVERLAY")
  row.val:SetWordWrap(false)
  row.val:SetJustifyH("RIGHT")
  row.val:SetPoint("RIGHT", row, "RIGHT", 0, 0)
  row.val:SetPoint("LEFT", row.key, "RIGHT", 8, 0)
  UI.restyle(function()
    UI.font(row.key, "small"); row.key:SetTextColor(Theme.color("muted"))
    UI.font(row.val, "body"); row.val:SetTextColor(Theme.color("ink"))
  end)
  return row
end

local function makeToggleRow(parent, title, desc, onChange)
  local row = CreateFrame("Frame", nil, parent)
  row:SetHeight(TOGGLE_ROW_H)
  row.title = row:CreateFontString(nil, "OVERLAY")
  row.title:SetWordWrap(false)
  row.title:SetJustifyH("LEFT")
  UI.font(row.title, "body")
  row.title:SetText(title)
  row.desc = row:CreateFontString(nil, "OVERLAY")
  row.desc:SetWordWrap(false)
  row.desc:SetJustifyH("LEFT")
  UI.font(row.desc, "small")
  row.desc:SetText(desc)
  row.toggle = UI.Toggle(row, { label = "", width = Theme.metric("toggleW"), onChange = onChange })
  row.toggle.frame:ClearAllPoints()
  row.toggle.frame:SetPoint("RIGHT", row, "RIGHT", 0, 0)
  row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -4)
  row.title:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(Theme.metric("toggleW") + 10), -4)
  row.desc:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -2)
  row.desc:SetPoint("TOPRIGHT", row.title, "BOTTOMRIGHT", 0, -2)
  row.rule = row:CreateTexture(nil, "BACKGROUND")
  row.rule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
  row.rule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
  row.rule:SetHeight(1)
  UI.restyle(function()
    UI.font(row.title, "body"); row.title:SetTextColor(Theme.color("ink"))
    UI.font(row.desc, "small"); row.desc:SetTextColor(Theme.color("muted"))
    UI.fillColor(row.rule, "line")
    row.toggle.width = Theme.metric("toggleW")
    row.toggle:paint()
    row.title:ClearAllPoints()
    row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -4)
    row.title:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(row.toggle.width + 10), -4)
  end)
  return row
end

local function layout()
  if not O.frame then return end
  local pad = Theme.metric("pad")
  local gap = Theme.metric("gap")
  local fullW = O.frame:GetWidth()
  if not fullW or fullW <= 0 then return end
  local viewW = math.max(200, fullW - BAR_W - BAR_GAP)
  local innerW = math.max(180, viewW - 2 * pad)
  O.body:SetWidth(viewW)

  -- Header
  local y = pad
  O.newBtn.frame:ClearAllPoints()
  O.newBtn.frame:SetPoint("TOPRIGHT", O.body, "TOPRIGHT", -pad, -y)
  local headW = math.max(100, innerW - O.newBtn.frame:GetWidth() - gap)
  O.title:setWidth(headW)
  O.title.frame:ClearAllPoints()
  O.title.frame:SetPoint("TOPLEFT", O.body, "TOPLEFT", pad, -y)
  O.subtitle:setWidth(headW)
  O.subtitle.frame:ClearAllPoints()
  O.subtitle.frame:SetPoint("TOPLEFT", O.title.frame, "BOTTOMLEFT", 0, -3)
  y = y + math.max(O.newBtn.frame:GetHeight(), O.title.frame:GetHeight() + O.subtitle.frame:GetHeight() + 4) + pad

  -- 4 Metric cards (4 cols when >= 540, else 2x2)
  local mCols = innerW >= 540 and 4 or 2
  local mW = (innerW - (mCols - 1) * gap) / mCols
  for i, card in ipairs(O.metrics) do
    local col = (i - 1) % mCols
    local row = math.floor((i - 1) / mCols)
    card.frame:ClearAllPoints()
    card.frame:SetPoint("TOPLEFT", O.body, "TOPLEFT", pad + col * (mW + gap), -(y + row * (METRIC_H + gap)))
    card.frame:SetSize(mW, METRIC_H)
  end
  local mRows = math.ceil(#O.metrics / mCols)
  y = y + mRows * METRIC_H + (mRows - 1) * gap + pad

  -- 2 Status panels (side by side when >= 480, else stacked)
  local statusPad = O.armedPanel.pad or pad
  local statusHead = math.max(O.armedPanel.headerHeight or 44, O.sessionPanel.headerHeight or 44)
  local statusH = math.max(STATUS_H, statusHead + #O.armedRows * 22 + statusPad)
  if innerW >= 480 then
    local halfW = (innerW - gap) / 2
    O.armedPanel.frame:ClearAllPoints()
    O.armedPanel.frame:SetPoint("TOPLEFT", O.body, "TOPLEFT", pad, -y)
    O.armedPanel.frame:SetSize(halfW, statusH)
    O.sessionPanel.frame:ClearAllPoints()
    O.sessionPanel.frame:SetPoint("TOPLEFT", O.body, "TOPLEFT", pad + halfW + gap, -y)
    O.sessionPanel.frame:SetSize(halfW, statusH)
    y = y + statusH + pad
  else
    O.armedPanel.frame:ClearAllPoints()
    O.armedPanel.frame:SetPoint("TOPLEFT", O.body, "TOPLEFT", pad, -y)
    O.armedPanel.frame:SetSize(innerW, statusH)
    y = y + statusH + gap
    O.sessionPanel.frame:ClearAllPoints()
    O.sessionPanel.frame:SetPoint("TOPLEFT", O.body, "TOPLEFT", pad, -y)
    O.sessionPanel.frame:SetSize(innerW, statusH)
    y = y + statusH + pad
  end

  local function stackKV(panel, rows)
    local ry = 0
    for _, r in ipairs(rows) do
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", panel.body, "TOPLEFT", 0, -ry)
      r:SetPoint("TOPRIGHT", panel.body, "TOPRIGHT", 0, -ry)
      ry = ry + 22
    end
  end
  stackKV(O.armedPanel, O.armedRows)
  stackKV(O.sessionPanel, O.sessionRows)

  -- Quick toggles panel
  local tH = #O.toggles * TOGGLE_ROW_H + 2 * pad
  O.togglesPanel.frame:ClearAllPoints()
  O.togglesPanel.frame:SetPoint("TOPLEFT", O.body, "TOPLEFT", pad, -y)
  O.togglesPanel.frame:SetSize(innerW, tH)
  for i, tr in ipairs(O.toggles) do
    tr:ClearAllPoints()
    tr:SetPoint("TOPLEFT", O.togglesPanel.body, "TOPLEFT", 0, -((i - 1) * TOGGLE_ROW_H))
    tr:SetPoint("TOPRIGHT", O.togglesPanel.body, "TOPRIGHT", 0, -((i - 1) * TOGGLE_ROW_H))
    tr.rule:SetShown(i < #O.toggles)
  end
  y = y + tH + pad

  O.body:SetHeight(y)
  scrollTo(O.scroll:GetVerticalScroll())
end

function Overview.refresh()
  if not O.frame then return end
  local voice = ns.Store.voice()
  local settings = ns.Store.settings()
  local scenes = voice.scenes or {}
  local enabledScenes, totalLines = 0, 0
  for _, sc in ipairs(scenes) do
    if sc.enabled ~= false then enabledScenes = enabledScenes + 1 end
    for _, ln in ipairs(sc.lines or {}) do
      if ln.enabled ~= false then totalLines = totalLines + 1 end
    end
  end
  local pausedScenes = #scenes - enabledScenes

  O.metrics[1].value:SetText(tostring(enabledScenes) .. " / " .. tostring(#scenes))
  O.metrics[1].sub:SetText(pausedScenes > 0 and L("OVERVIEW_SCENES_PAUSED", pausedScenes) or L.OVERVIEW_SCENES_ALL)

  O.metrics[2].value:SetText(tostring(totalLines))
  O.metrics[2].sub:SetText(L.OVERVIEW_LINES_SUB)

  local dLabel = dialectLabel(voice)
  O.metrics[3].value:SetText(dLabel)
  if (voice.dialect or "none") == "none" then
    O.metrics[3].sub:SetText(L.OVERVIEW_ACCENT_NONE)
  else
    O.metrics[3].sub:SetText(L("OVERVIEW_ACCENT_STRENGTH", voice.dialectStrength or 100))
  end

  local spoken, primed, suppressed, lastEntry = 0, 0, 0, nil
  for _, entry in ipairs(ns.Log.entries()) do
    local c = entry.count or 1
    if entry.outcome == "said" then
      spoken = spoken + c
      if not lastEntry then lastEntry = entry end
    elseif entry.outcome == "primed" then
      primed = primed + c
    else
      suppressed = suppressed + c
    end
  end
  if lastEntry then
    O.metrics[4].value:SetText(ns.ScenePage.ago(lastEntry.at))
    local sc = lastEntry.sceneId and ns.Store.scene(lastEntry.sceneId)
    O.metrics[4].sub:SetText(sc and inert(sc.name) or L.OVERVIEW_LAST_NONE)
  else
    O.metrics[4].value:SetText(L.OVERVIEW_LAST_NEVER)
    O.metrics[4].sub:SetText(L.OVERVIEW_LAST_NONE)
  end

  local isMuted = settings.muted and true or false
  local isIC = ns.Persona.isIC()
  local statusTitle = isMuted and L.STATUS_MUTED or (isIC and L.OVERVIEW_ARMED_TITLE or L.STATUS_OOC)
  O.armedPanel:setTitle(statusTitle)
  O.armedPanel:setSubtitle(isMuted and L.OVERVIEW_MUTED_SUB or L.OVERVIEW_ARMED_SUB)
  local preset = ns.Pacing.current()
  O.armedRows[1].val:SetText(inert(voice.name))
  O.armedRows[2].val:SetText(L["PACING_NAME_" .. preset] or preset)
  O.armedRows[3].val:SetText(L("MOMENT_CHANCE_FORMAT", settings.globalChance or 35))
  O.armedRows[4].val:SetText(quietLabel(settings.quietInstances))

  O.sessionRows[1].val:SetText(tostring(spoken))
  O.sessionRows[2].val:SetText(tostring(primed))
  O.sessionRows[3].val:SetText(tostring(suppressed))
  O.sessionRows[4].val:SetText(tostring(#scenes))

  O.toggles[1].toggle:set(not isMuted)
  O.toggles[2].toggle:set(isIC)
  O.toggles[3].toggle:set(settings.hideInCombat and true or false)
  O.toggles[4].toggle:set((settings.quietInstances or "off") ~= "off")

  layout()
end

function Overview.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  O.frame = frame

  local scroll = CreateFrame("ScrollFrame", nil, frame)
  O.scroll = scroll
  scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(BAR_W + BAR_GAP), 0)
  scroll:EnableMouseWheel(true)

  local body = CreateFrame("Frame", nil, scroll)
  O.body = body
  scroll:SetScrollChild(body)

  local thumb = frame:CreateTexture(nil, "OVERLAY")
  O.thumb = thumb
  thumb:Hide()

  O.title = UI.Label(body, { text = L.OVERVIEW_TITLE, font = "head", color = "ink" })
  O.subtitle = UI.Label(body, { text = L.OVERVIEW_SUBTITLE, font = "small", color = "muted", wrap = true })
  O.newBtn = UI.Button(body, { text = L.NEW_SCENE_BUTTON, kind = "primary", onClick = newScene })

  O.metrics = {
    makeMetricCard(body, L.OVERVIEW_METRIC_SCENES),
    makeMetricCard(body, L.OVERVIEW_METRIC_LINES),
    makeMetricCard(body, L.OVERVIEW_METRIC_ACCENT),
    makeMetricCard(body, L.OVERVIEW_METRIC_LAST),
  }

  O.armedPanel = UI.Surface(body, { title = L.OVERVIEW_ARMED_TITLE, subtitle = L.OVERVIEW_ARMED_SUB, pad = 12 })
  O.armedRows = {
    makeKVRow(O.armedPanel.body, L.OVERVIEW_KV_VOICE),
    makeKVRow(O.armedPanel.body, L.OVERVIEW_KV_PACING),
    makeKVRow(O.armedPanel.body, L.OVERVIEW_KV_CHANCE),
    makeKVRow(O.armedPanel.body, L.OVERVIEW_KV_QUIET),
  }

  O.sessionPanel = UI.Surface(body, { title = L.OVERVIEW_SESSION_TITLE, subtitle = L.OVERVIEW_SESSION_SUB, pad = 12 })
  O.sessionRows = {
    makeKVRow(O.sessionPanel.body, L.OVERVIEW_KV_SPOKEN),
    makeKVRow(O.sessionPanel.body, L.OVERVIEW_KV_PRIMED),
    makeKVRow(O.sessionPanel.body, L.OVERVIEW_KV_SUPPRESSED),
    makeKVRow(O.sessionPanel.body, L.OVERVIEW_KV_SCENES),
  }

  O.togglesPanel = UI.Surface(body, { pad = 12 })
  O.toggles = {
    makeToggleRow(O.togglesPanel.body, L.OVERVIEW_TOGGLE_AUTO, L.OVERVIEW_TOGGLE_AUTO_DESC,
      function(on) ns.Store.setMuted(not on) end),
    makeToggleRow(O.togglesPanel.body, L.OVERVIEW_TOGGLE_IC, L.OVERVIEW_TOGGLE_IC_DESC,
      function(on) ns.Persona.setManual(not on) end),
    makeToggleRow(O.togglesPanel.body, L.OVERVIEW_TOGGLE_COMBAT, L.OVERVIEW_TOGGLE_COMBAT_DESC,
      function(on) ns.Store.setHideInCombat(on) end),
    makeToggleRow(O.togglesPanel.body, L.OVERVIEW_TOGGLE_INSTANCES, L.OVERVIEW_TOGGLE_INSTANCES_DESC,
      function(on) ns.Store.setQuietInstances(on and "all" or "off") end),
  }

  script(scroll, "OnMouseWheel", function(_, delta)
    scrollTo(scroll:GetVerticalScroll() - delta * WHEEL_ROWS * Theme.metric("row"))
  end, "Overview.wheel")
  script(frame, "OnSizeChanged", layout, "Overview.size")
  UI.restyle(function()
    UI.fillColor(O.thumb, "line")
    layout()
  end)
  return frame
end

ns.Bus.on("log.added", function()
  if O.frame and O.frame:IsShown() then Overview.refresh() end
end)

ns.Window.view("overview", {
  build = Overview.build,
  show = function()
    Overview.refresh()
    scrollTo(0)
  end,
  refresh = Overview.refresh,
})

ns.OverviewView = Overview
