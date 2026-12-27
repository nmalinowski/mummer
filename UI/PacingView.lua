local _, ns = ...

-- The Pacing view: preset segmented bar (Quiet, Moderate, Chatty, Custom), rich full-width slider
-- cards with value badges and min/max captions, a preset rhythm breakdown panel, and mute / quiet
-- in instances controls. Lua 5.1 only.
local PacingView = {}
local P = PacingView
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2
local THUMB_MIN = 16
local WHEEL_ROWS = 3
local FAMILIES = { "spell", "combat", "gather", "place", "target", "social", "alarm", "routine", "milestone" }

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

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

local function cellText(cell)
  if cell.cooldown == 0 then return L("PACING_CELL_ALWAYS", cell.chance) end
  local text = L("PACING_CELL", cell.chance, cell.cooldown)
  if cell.everyDistrict then text = L("PACING_CELL_DISTRICT", text) end
  return text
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

  local y = pad
  local segW = P.presetSeg.frame:GetWidth()
  if innerW - segW - gap >= 160 then
    P.presetSeg.frame:ClearAllPoints()
    P.presetSeg.frame:SetPoint("TOPRIGHT", P.body, "TOPRIGHT", -pad, -y)
    local headW = math.max(100, innerW - segW - gap)
    P.title:setWidth(headW)
    P.title.frame:ClearAllPoints()
    P.title.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
    P.subtitle:setWidth(headW)
    P.subtitle.frame:ClearAllPoints()
    P.subtitle.frame:SetPoint("TOPLEFT", P.title.frame, "BOTTOMLEFT", 0, -3)
    y = y + math.max(P.presetSeg.frame:GetHeight(), P.title.frame:GetHeight() + P.subtitle.frame:GetHeight() + 4) + pad
  else
    P.title:setWidth(innerW)
    P.title.frame:ClearAllPoints()
    P.title.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
    P.subtitle:setWidth(innerW)
    P.subtitle.frame:ClearAllPoints()
    P.subtitle.frame:SetPoint("TOPLEFT", P.title.frame, "BOTTOMLEFT", 0, -3)
    y = y + P.title.frame:GetHeight() + P.subtitle.frame:GetHeight() + 8
    P.presetSeg.frame:ClearAllPoints()
    P.presetSeg.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
    y = y + P.presetSeg.frame:GetHeight() + pad
  end

  local sliderW = math.max(140, innerW - 24)

  -- Global chance slider card
  P.chanceSlider.width = sliderW
  P.chanceSlider:paint()
  local chancePad = P.chancePanel.pad or 12
  local chanceH = math.max(92, (P.chancePanel.headerHeight or 44) + (P.chanceSlider.frame:GetHeight() or 36) + chancePad)
  P.chancePanel.frame:ClearAllPoints()
  P.chancePanel.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  P.chancePanel.frame:SetSize(innerW, chanceH)
  P.chanceSlider.frame:ClearAllPoints()
  P.chanceSlider.frame:SetPoint("TOPLEFT", P.chancePanel.body, "TOPLEFT", 0, 0)
  y = y + chanceH + gap

  -- Prime expiry slider card
  P.primeSlider.width = sliderW
  P.primeSlider:paint()
  local primePad = P.primePanel.pad or 12
  local primeH = math.max(92, (P.primePanel.headerHeight or 44) + (P.primeSlider.frame:GetHeight() or 36) + primePad)
  P.primePanel.frame:ClearAllPoints()
  P.primePanel.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  P.primePanel.frame:SetSize(innerW, primeH)
  P.primeSlider.frame:ClearAllPoints()
  P.primeSlider.frame:SetPoint("TOPLEFT", P.primePanel.body, "TOPLEFT", 0, 0)
  y = y + primeH + gap

  -- Quiet & Mute panel
  local quietPad = P.quietPanel.pad or 12
  local quietContentH = (P.muteToggle.frame:GetHeight() or Theme.metric("row")) + 8
    + (P.quietLabel.frame:GetHeight() or 14) + 4
    + (P.quietSeg.frame:GetHeight() or 28)
  local quietH = math.max(98, (P.quietPanel.headerHeight or quietPad) + quietContentH + quietPad)
  P.quietPanel.frame:ClearAllPoints()
  P.quietPanel.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  P.quietPanel.frame:SetSize(innerW, quietH)
  P.muteToggle.frame:ClearAllPoints()
  P.muteToggle.frame:SetPoint("TOPLEFT", P.quietPanel.body, "TOPLEFT", 0, 0)
  P.quietLabel.frame:ClearAllPoints()
  P.quietLabel.frame:SetPoint("TOPLEFT", P.muteToggle.frame, "BOTTOMLEFT", 0, -8)
  P.quietSeg.frame:ClearAllPoints()
  P.quietSeg.frame:SetPoint("TOPLEFT", P.quietLabel.frame, "BOTTOMLEFT", 0, -4)
  y = y + quietH + gap

  -- Preset breakdown / Custom per-family tuning table panel
  local custom = ns.Pacing.current() == "custom"
  local bodyW = math.max(140, innerW - 24)
  local ty = 0
  if custom then
    P.customBar:Show()
    P.customBar:ClearAllPoints()
    P.customBar:SetPoint("TOPLEFT", P.tablePanel.body, "TOPLEFT", 0, 0)
    P.customBar:SetPoint("TOPRIGHT", P.tablePanel.body, "TOPRIGHT", 0, 0)
    local bx = 0
    local by = 0
    local btnRowH = Theme.metric("row")
    for _, btn in ipairs(P.seedBtns) do
      local bw = btn.frame:GetWidth()
      if bx > 0 and bx + bw > bodyW then bx = 0; by = by + btnRowH + 4 end
      btn.frame:ClearAllPoints()
      btn.frame:SetPoint("TOPLEFT", P.customBar, "TOPLEFT", bx, -by)
      bx = bx + bw + 6
    end
    local barH = by + btnRowH + 6
    P.customBar:SetHeight(barH)
    ty = barH
    local editRowH = math.max(26, Theme.metric("row") + 2)
    for i, row in ipairs(P.cells) do
      local isFamily = i <= #FAMILIES
      row.frame:ClearAllPoints()
      row.frame:SetPoint("TOPLEFT", P.tablePanel.body, "TOPLEFT", 0, -ty)
      row.frame:SetSize(bodyW, isFamily and editRowH or 22)
      if i % 2 == 0 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() else row.stripe:Hide() end
      if isFamily then
        row.val:Hide()
        row.editBox:Show()
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", row.frame, "LEFT", 4, 0)
        row.name:SetPoint("RIGHT", row.editBox, "LEFT", -6, 0)
      else
        row.val:Show()
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", row.frame, "LEFT", 4, 0)
      end
      ty = ty + (isFamily and editRowH or 22) + 2
    end
  else
    P.customBar:Hide()
    local cols = innerW >= 480 and 2 or 1
    local rows = math.ceil((#FAMILIES + 1) / cols)
    local colW = (bodyW - (cols - 1) * gap) / cols
    for i, row in ipairs(P.cells) do
      local col = (i - 1) % cols
      local r = math.floor((i - 1) / cols)
      row.frame:ClearAllPoints()
      row.frame:SetPoint("TOPLEFT", P.tablePanel.body, "TOPLEFT", col * (colW + gap), -(r * 22))
      row.frame:SetSize(colW, 20)
      if r % 2 == 1 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() else row.stripe:Hide() end
      row.val:Show()
      if row.editBox then row.editBox:Hide() end
      row.name:ClearAllPoints()
      row.name:SetPoint("LEFT", row.frame, "LEFT", 4, 0)
    end
    ty = rows * 22
  end
  local tablePad = P.tablePanel.pad or pad
  local tableH = (P.tablePanel.headerHeight or 44) + ty + tablePad
  P.tablePanel.frame:ClearAllPoints()
  P.tablePanel.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  P.tablePanel.frame:SetSize(innerW, tableH)
  y = y + tableH + pad

  P.body:SetHeight(y)
  scrollTo(P.scroll:GetVerticalScroll())
end

function PacingView.refresh()
  if not P.frame then return end
  local current = ns.Pacing.current()
  local settings = ns.Store.settings()
  P.presetSeg:set(current)

  local custom = current == "custom"
  P.chanceSlider:setEnabled(custom)
  if not P.chanceSlider.dragging then
    P.chanceSlider:set(settings.globalChance or 35)
  end
  if not P.primeSlider.dragging then
    P.primeSlider:set(settings.primeExpiry or 20)
  end
  P.muteToggle:set(settings.muted and true or false)
  P.quietSeg:set(settings.quietInstances or "off")

  local preset = ns.Pacing.presets[current]
  P.tablePanel:setSubtitle(preset and L("PACING_TABLE", L["PACING_NAME_" .. current]) or L.PACING_CUSTOM_EDIT_SUB)
  for i, family in ipairs(FAMILIES) do
    local cell = P.cells[i]
    cell.name:SetText(L["FAMILY_" .. family])
    if preset and preset[family] then
      cell.val:SetText(cellText(preset[family]))
    else
      local ov = ns.Pacing.customFamily(family)
      cell.val:SetText(ov and cellText(ov) or L.PACING_CUSTOM_CELL)
      if cell.chanceIn and not cell.chanceIn.edit:HasFocus() then
        cell.chanceIn:set(ov and tostring(ov.chance) or "")
      end
      if cell.cdIn and not cell.cdIn.edit:HasFocus() then
        cell.cdIn:set(ov and tostring(ov.cooldown) or "")
      end
      if cell.clearBtn then cell.clearBtn.frame:SetShown(ov ~= nil) end
    end
  end
  local globalCell = P.cells[#FAMILIES + 1]
  globalCell.name:SetText(L.FAMILY_global)
  globalCell.val:SetText(L("PACING_RATE", ns.Pacing.earnRate() * 60 / ns.Pacing.cost("normal")))

  layout()
end

function PacingView.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  P.frame = frame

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

  P.title = UI.Label(body, { text = L.NAV_PACING, font = "head", color = "ink" })
  P.subtitle = UI.Label(body, { text = L.PACING_VIEW_SUBTITLE, font = "small", color = "muted", wrap = true })

  local presetOpts = {}
  for _, name in ipairs(ns.Pacing.names) do
    presetOpts[#presetOpts + 1] = { value = name, text = L["PACING_NAME_" .. name] }
  end
  P.presetSeg = UI.Segmented(body, {
    options = presetOpts,
    value = ns.Pacing.current(),
    onChange = function(val) ns.Pacing.set(val) end,
  })

  P.chancePanel = UI.Surface(body, {
    title = L.SETTINGS_GLOBAL_CHANCE,
    subtitle = L.PACING_GLOBAL_WHY,
    pad = 12,
  })
  P.chanceSlider = UI.Slider(P.chancePanel.body, {
    min = 0, max = 100, step = 1, format = L.MOMENT_CHANCE_FORMAT, badge = true,
    minLabel = L.PACING_SLIDER_MIN, maxLabel = L.PACING_SLIDER_MAX,
    width = 300,
    onChange = function(val) ns.Pacing.setGlobalChance(val) end,
  })

  P.primePanel = UI.Surface(body, {
    title = L.PACING_PRIME_TITLE,
    subtitle = L.PACING_PRIME_SUB,
    pad = 12,
  })
  P.primeSlider = UI.Slider(P.primePanel.body, {
    min = 5, max = 120, step = 5, format = "%d s", badge = true,
    minLabel = L.PACING_PRIME_MIN, maxLabel = L.PACING_PRIME_MAX,
    width = 300,
    onChange = function(val) ns.Store.setPrimeExpiry(val) end,
  })

  P.quietPanel = UI.Surface(body, { pad = 12 })
  P.muteToggle = UI.Toggle(P.quietPanel.body, {
    label = L.SETTINGS_MUTE,
    tooltip = L.SETTINGS_MUTE_TIP,
    onChange = function(on) ns.Store.setMuted(on) end,
  })
  P.quietLabel = UI.Label(P.quietPanel.body, { text = L.SETTINGS_QUIET, font = "small", color = "muted" })
  P.quietSeg = UI.Segmented(P.quietPanel.body, {
    options = {
      { value = "off", text = L.SETTINGS_QUIET_OFF },
      { value = "raid", text = L.SETTINGS_QUIET_RAID },
      { value = "raidpvp", text = L.SETTINGS_QUIET_RAIDPVP },
      { value = "all", text = L.SETTINGS_QUIET_ALL },
    },
    tooltip = L.SETTINGS_QUIET_TIP,
    onChange = function(val) ns.Store.setQuietInstances(val) end,
  })

  P.tablePanel = UI.Surface(body, { title = L.PACING_BREAKDOWN_TITLE, subtitle = "", pad = 12 })
  P.customBar = CreateFrame("Frame", nil, P.tablePanel.body)
  P.seedBtns = {
    UI.Button(P.customBar, { text = L.PACING_CUSTOM_COPY_QUIET, kind = "plain", onClick = function() ns.Pacing.seedCustomFrom("quiet") end }),
    UI.Button(P.customBar, { text = L.PACING_CUSTOM_COPY_MODERATE, kind = "plain", onClick = function() ns.Pacing.seedCustomFrom("moderate") end }),
    UI.Button(P.customBar, { text = L.PACING_CUSTOM_COPY_CHATTY, kind = "plain", onClick = function() ns.Pacing.seedCustomFrom("chatty") end }),
    UI.Button(P.customBar, { text = L.PACING_CUSTOM_RESET, kind = "plain", onClick = function() ns.Pacing.resetCustomFamilies() end }),
  }
  P.cells = {}
  local function commitFamily(family, cell)
    local cText = (cell.chanceIn:get() or ""):match("^%s*(.-)%s*$")
    local dText = (cell.cdIn:get() or ""):match("^%s*(.-)%s*$")
    if cText == "" and dText == "" then
      ns.Pacing.clearCustomFamily(family)
      return
    end
    local existing = ns.Pacing.customFamily(family) or ns.Pacing.presets.moderate[family]
    local cVal = tonumber(cText) or (existing and existing.chance) or 50
    local dVal = tonumber(dText) or (existing and existing.cooldown) or 60
    ns.Pacing.setCustomFamily(family, cVal, dVal)
  end
  for i = 1, #FAMILIES + 1 do
    local rowFrame = CreateFrame("Frame", nil, P.tablePanel.body)
    local stripe = rowFrame:CreateTexture(nil, "BACKGROUND")
    stripe:SetAllPoints(rowFrame)
    local nameFs = rowFrame:CreateFontString(nil, "OVERLAY")
    nameFs:SetWordWrap(false); nameFs:SetJustifyH("LEFT")
    nameFs:SetPoint("LEFT", rowFrame, "LEFT", 4, 0)
    local valFs = rowFrame:CreateFontString(nil, "OVERLAY")
    valFs:SetWordWrap(false); valFs:SetJustifyH("RIGHT")
    valFs:SetPoint("RIGHT", rowFrame, "RIGHT", -4, 0)
    valFs:SetPoint("LEFT", nameFs, "RIGHT", 6, 0)
    local cell = { frame = rowFrame, stripe = stripe, name = nameFs, val = valFs }
    local family = FAMILIES[i]
    if family then
      local editBox = CreateFrame("Frame", nil, rowFrame)
      editBox:SetSize(164, 24)
      editBox:SetPoint("RIGHT", rowFrame, "RIGHT", -2, 0)
      local clearBtn = UI.IconButton(editBox, {
        glyph = L.GLYPH_CLOSE,
        tooltip = L.PACING_CUSTOM_CLEAR_TIP,
        onClick = function() ns.Pacing.clearCustomFamily(family) end,
      })
      clearBtn.frame:SetPoint("RIGHT", editBox, "RIGHT", 0, 0)
      local secLbl = editBox:CreateFontString(nil, "OVERLAY")
      UI.font(secLbl, "small")
      secLbl:SetText("s")
      secLbl:SetPoint("RIGHT", clearBtn.frame, "LEFT", -4, 0)
      local cdIn = UI.Edit(editBox, {
        width = 46, placeholder = "s", tooltip = L.PACING_CUSTOM_COOLDOWN_TIP,
        onEnter = function() commitFamily(family, cell) end,
        onEscape = function() PacingView.refresh() end,
      })
      cdIn.frame:SetPoint("RIGHT", secLbl, "LEFT", -2, 0)
      cdIn.edit:HookScript("OnEditFocusLost", Guard.wrap(function()
        if not cdIn.leaving then commitFamily(family, cell) end
      end, "PacingView.cd"))
      local pctLbl = editBox:CreateFontString(nil, "OVERLAY")
      UI.font(pctLbl, "small")
      pctLbl:SetText("%")
      pctLbl:SetPoint("RIGHT", cdIn.frame, "LEFT", -6, 0)
      local chanceIn = UI.Edit(editBox, {
        width = 40, placeholder = "%", tooltip = L.PACING_CUSTOM_CHANCE_TIP,
        onEnter = function() commitFamily(family, cell) end,
        onEscape = function() PacingView.refresh() end,
      })
      chanceIn.frame:SetPoint("RIGHT", pctLbl, "LEFT", -2, 0)
      chanceIn.edit:HookScript("OnEditFocusLost", Guard.wrap(function()
        if not chanceIn.leaving then commitFamily(family, cell) end
      end, "PacingView.chance"))
      cell.editBox, cell.chanceIn, cell.cdIn, cell.clearBtn = editBox, chanceIn, cdIn, clearBtn
      cell.pctLbl, cell.secLbl = pctLbl, secLbl
      editBox:Hide()
    end
    P.cells[i] = cell
  end

  script(scroll, "OnMouseWheel", function(_, delta)
    scrollTo(scroll:GetVerticalScroll() - delta * WHEEL_ROWS * Theme.metric("row"))
  end, "PacingView.wheel")
  script(frame, "OnSizeChanged", layout, "PacingView.size")
  UI.restyle(function()
    UI.fillColor(P.thumb, "line")
    for _, cell in ipairs(P.cells) do
      UI.font(cell.name, "small"); cell.name:SetTextColor(Theme.color("muted"))
      UI.font(cell.val, "small"); cell.val:SetTextColor(Theme.color("ink"))
      if cell.pctLbl then UI.font(cell.pctLbl, "small"); cell.pctLbl:SetTextColor(Theme.color("muted")) end
      if cell.secLbl then UI.font(cell.secLbl, "small"); cell.secLbl:SetTextColor(Theme.color("muted")) end
    end
    layout()
  end)
  return frame
end

ns.Window.view("pacing", {
  build = PacingView.build,
  show = function()
    PacingView.refresh()
    scrollTo(0)
  end,
  refresh = PacingView.refresh,
})

ns.PacingView = PacingView
