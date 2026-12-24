local _, ns = ...

-- The window's left side: the active voice (its name opens a menu of voices; a dot and a word
-- for in character, out of character or paused, a click on it switching in and out of character,
-- unmuting, or opening the In character settings), a filter, the scene list, "+ New scene", and
-- the way to the Wheel, Activity, Journal, Dialect, Tongue, Stage, Favours and Settings views (the
-- dialect and tongue builders sit here now, not only behind buttons in Settings). Built by the window when it
-- is first opened.
local Sidebar = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local DOT = 8
local FALLBACK_WIDTH = 190    -- the window's sidebar width, used until the frame has been sized
local FILTER_WIDTH = 174
local INSET_EXTRA = 2         -- the sidebar's inset is the theme's gap plus this
local LINE_PAD = 6            -- added to a font's size for the voice and status lines' height
local NAME_ARROW_GAP = 4      -- between the voice's name and its dropdown arrow
local DOT_TEXT_GAP = 5        -- between the status dot and its word
local NAV = { "wheel", "activity", "journal", "dialect", "tongue", "stage", "favours", "settings" }
local NAV_TEXT = { wheel = "NAV_WHEEL", activity = "NAV_ACTIVITY", dialect = "NAV_DIALECT", tongue = "NAV_TONGUE",
  journal = "NAV_JOURNAL", stage = "NAV_STAGE", favours = "NAV_FAVOURS", settings = "NAV_SETTINGS" }

local selectedId      -- the scene selected (it may be filtered out of view)
local filterText = ""
local navCurrent

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- A scene or voice name as typed, shown as is: a "|" in it starts no escape code (ScenePage.inert;
-- looked up when called, as ScenePage loads after this file).
local function inert(s) return ns.ScenePage.inert(s) end

local function fontSize(object)
  local _, size = object:GetFont()
  return size or 12
end

local function enabledLines(scene)
  local count = 0
  for _, line in ipairs(scene.lines or {}) do
    if line.enabled ~= false then count = count + 1 end
  end
  return count
end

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

----------------------------------------------------------------------------------------------------
-- Rows
----------------------------------------------------------------------------------------------------

local function rowTip(row)
  local scene = row.item
  if not scene then return nil end
  local lineCount = enabledLines(scene)
  local text = lineCount == 0 and L.SCENE_NO_LINES_TIP or L("SCENE_LINES_TIP", lineCount)
  if scene.enabled == false then text = L("SCENE_OFF_TIP", text) end
  return text
end

local function createRow(row)
  row.sel = row:CreateTexture(nil, "BACKGROUND")
  row.sel:SetAllPoints(row)
  row.sel:Hide()
  row.name = row:CreateFontString(nil, "OVERLAY")
  row.name:SetWordWrap(false)
  row.name:SetJustifyH("LEFT")
  row.count = row:CreateFontString(nil, "OVERLAY")
  row.count:SetWordWrap(false)
  row.count:SetJustifyH("RIGHT")
  row.warn = row:CreateFontString(nil, "OVERLAY")
  row.warn:SetWordWrap(false)
  UI.Tooltip.attach(row, rowTip)
end

local function renderRow(row, scene)
  local gap = Theme.metric("gap")
  UI.font(row.name, "body"); UI.font(row.count, "small"); UI.font(row.warn, "body")
  local selected = scene.id == selectedId
  if selected then
    UI.fillColor(row.sel, "sel")
    row.sel:Show()
  else
    row.sel:Hide()
  end
  local lineCount = enabledLines(scene)
  row.count:SetText(tostring(lineCount))
  row.count:SetTextColor(Theme.color(selected and "selInk" or "muted"))
  row.count:ClearAllPoints()
  row.count:SetPoint("RIGHT", row, "RIGHT", -gap, 0)
  row.warn:SetText(L.GLYPH_WARNING)
  row.warn:SetTextColor(Theme.color(selected and "selInk" or "danger"))
  row.warn:ClearAllPoints()
  row.warn:SetPoint("RIGHT", row.count, "LEFT", -gap / 2, 0)
  row.warn:SetShown(lineCount == 0)
  row.name:ClearAllPoints()
  row.name:SetPoint("LEFT", row, "LEFT", gap, 0)
  row.name:SetPoint("RIGHT", lineCount == 0 and row.warn or row.count, "LEFT", -gap, 0)
  row.name:SetText(inert(scene.name))
  row.name:SetTextColor(Theme.color(selected and "selInk" or (scene.enabled == false and "muted" or "ink")))
end

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

local function navPaint()
  for _, name in ipairs(NAV) do
    local button = Sidebar.nav[name]
    local on = name == navCurrent
    UI.font(button.label, "body")
    button.label:SetText(L[NAV_TEXT[name]])
    button.label:SetTextColor(Theme.color(on and "selInk" or "ink"))
    if on then UI.fillColor(button.sel, "sel"); button.sel:Show() else button.sel:Hide() end
  end
end

-- Anchor a frame across the sidebar's width with its bottom at bottom.
local function stackFromBottom(frame, part, inset, bottom)
  part:ClearAllPoints()
  part:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, bottom)
  part:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, bottom)
end

-- From the bottom up: the views, a rule, "+ New scene". Returns the room they take. The views
-- are laid out navRow high: the theme's row at ease, less when the window is short (see layout).
local function layoutFoot(frame, inset, gap, row, navRow)
  local bottom = inset
  for i = #NAV, 1, -1 do
    local button = Sidebar.nav[NAV[i]]
    stackFromBottom(frame, button, inset, bottom)
    button:SetHeight(navRow)
    bottom = bottom + navRow
  end
  bottom = bottom + gap
  local foot = Sidebar.footDivider.frame
  stackFromBottom(frame, foot, inset, bottom)
  bottom = bottom + foot:GetHeight() + gap
  stackFromBottom(frame, Sidebar.newButton.frame, inset, bottom)
  return bottom + row + gap
end

local function layout()
  local frame = Sidebar.frame
  local gap, row = Theme.metric("gap"), Theme.metric("row")
  local inset = gap + INSET_EXTRA
  local width = frame:GetWidth()
  if width <= 0 then width = FALLBACK_WIDTH end
  local inner = width - 2 * inset

  UI.font(Sidebar.voiceName, "head")
  UI.font(Sidebar.voiceArrow, "body")
  Sidebar.voiceName:SetTextColor(Theme.color("ink"))
  Sidebar.voiceArrow:SetTextColor(Theme.color("muted"))
  Sidebar.voiceArrow:SetText(L.GLYPH_DROPDOWN)
  UI.font(Sidebar.statusText, "small")
  Sidebar.statusText:SetTextColor(Theme.color("muted"))
  UI.fillColor(Sidebar.rule, "line")
  Sidebar.rule:SetWidth(UI.px(1, frame))

  -- From the top down: the voice, its status, the linked profile note, a rule and the filter.
  local y = inset
  local function stack(part, height)
    part:ClearAllPoints()
    part:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -y)
    part:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -inset, -y)
    if height then part:SetHeight(height) end
    y = y + (height or part:GetHeight())
  end
  stack(Sidebar.voiceButton, fontSize(Sidebar.voiceName) + LINE_PAD)
  stack(Sidebar.status, math.max(DOT, fontSize(Sidebar.statusText)) + LINE_PAD)
  if Sidebar.mrp.frame:IsShown() then stack(Sidebar.mrp.frame) end
  y = y + gap
  stack(Sidebar.headDivider.frame)
  y = y + gap
  stack(Sidebar.filter.frame, row)
  y = y + gap

  -- The scene list keeps at least five rows: at a short window the view buttons give up the
  -- room first, down to a floor, rather than the list losing its rows to the extra views.
  local navRow = row
  local frameH = frame:GetHeight()
  if frameH and frameH > 0 then
    local fixed = inset + gap + Sidebar.footDivider.frame:GetHeight() + gap + row + gap
    local spare = frameH - y - fixed - 5 * row
    if spare < #NAV * row then navRow = math.max(14, math.min(row, math.floor(spare / #NAV))) end
  end
  local bottom = layoutFoot(frame, inset, gap, row, navRow)
  local list = Sidebar.list.frame
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -y)
  list:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, bottom)
  Sidebar.filter.width = inner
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
  items[#items + 1] = { text = L.MANAGE_VOICES, onClick = function() ns.Window.open("settings") end }
  UI.Menu.open(Sidebar.voiceButton, items)
end

local function newScene()
  local name, number = L.NEW_SCENE_NAME, 1
  while ns.Store.scene(name) do
    number = number + 1
    name = L("NEW_SCENE_NAME_N", number)
  end
  local scene, err = ns.Store.addScene(name)
  if not scene then
    print(err)
    return
  end
  if filterText ~= "" then
    filterText = ""
    Sidebar.filter:set("")
    Sidebar.refresh()
  end
  ns.Window.showScene(scene.id, { rename = true })
end

local function scenesShown(voice)
  local items = {}
  local needle = filterText:lower()
  for _, scene in ipairs(voice.scenes) do
    if needle == "" or scene.name:lower():find(needle, 1, true) then items[#items + 1] = scene end
  end
  return items
end

-- Fill the list with the scenes the filter lets through; a filter that matches none says so.
local function showScenes(voice)
  local empty = filterText ~= "" and L.FILTER_SCENES_NONE or ""
  if Sidebar.list.emptyText ~= empty then
    Sidebar.list.emptyText = empty
    Sidebar.list.emptyLabel:setText(empty)
  end
  Sidebar.list:setItems(scenesShown(voice))
end

----------------------------------------------------------------------------------------------------
-- Public
----------------------------------------------------------------------------------------------------

-- The selected scene's id, or nil when the voice has none.
function Sidebar.selected() return selectedId end

-- Select a scene of the active voice (drawn in the selection color and scrolled into view).
-- Returns true when it is one.
function Sidebar.select(id)
  if not Sidebar.frame then return false end
  if not sceneIn(ns.Store.voice(), id) then return false end
  selectedId = id
  local list = Sidebar.list
  list:refresh()
  for i, item in ipairs(list.items) do
    if item.id == id then list:scrollTo(i) break end
  end
  return true
end

-- Mark the view in front among the views at the foot of the sidebar.
function Sidebar.setNav(name)
  navCurrent = name
  if Sidebar.frame then navPaint() end
end

-- Draw it all again from the saved data. A selected scene the active voice no longer has gives way
-- to its first scene (or none). Returns true when the selection changed.
function Sidebar.refresh()
  if not Sidebar.frame then return false end
  local voice = ns.Store.voice()
  local before = selectedId
  if not sceneIn(voice, selectedId) then
    selectedId = voice.scenes[1] and voice.scenes[1].id or nil
  end
  Sidebar.voiceName:SetText(inert(voice.name))
  local what, why = state()
  Sidebar.statusText:SetText(what == "in" and L.STATUS_IC or what == "ooc" and L.STATUS_OOC
    or why == "muted" and L.STATUS_MUTED or L.STATUS_PAUSED)
  UI.fillColor(Sidebar.dot, what == "in" and "ok" or what == "ooc" and "muted" or "danger")
  Sidebar.statusWhy = why
  local linked = #(voice.rpProfiles or {}) > 0
  if linked ~= Sidebar.mrp.frame:IsShown() then
    Sidebar.mrp.frame:SetShown(linked)
    layout()
  end
  showScenes(voice)
  return selectedId ~= before
end

-- A button that brings view name to the front.
local function buildNavButton(frame, name)
  local button = CreateFrame("Button", nil, frame)
  button.sel = button:CreateTexture(nil, "BACKGROUND")
  button.sel:SetAllPoints(button)
  button.sel:Hide()
  button.label = button:CreateFontString(nil, "OVERLAY")
  button.label:SetWordWrap(false)
  button.label:SetJustifyH("LEFT")
  button.label:SetPoint("LEFT", button, "LEFT", Theme.metric("gap"), 0)
  button.label:SetPoint("RIGHT", button, "RIGHT", -Theme.metric("gap"), 0)
  script(button, "OnClick", function() ns.Window.open(name) end, "Sidebar.nav")
  return button
end

-- Build the sidebar on parent; the window sizes and places the frame it returns.
function Sidebar.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  Sidebar.frame = frame
  Sidebar.border = UI.border(frame, nil, "side", "side")
  Sidebar.rule = frame:CreateTexture(nil, "BORDER")   -- the line between the sidebar and the page
  Sidebar.rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  Sidebar.rule:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  Sidebar.rule:SetWidth(1)

  -- The voice: its name opens the voice menu.
  local voiceButton = CreateFrame("Button", nil, frame)
  Sidebar.voiceButton = voiceButton
  Sidebar.voiceArrow = voiceButton:CreateFontString(nil, "OVERLAY")
  Sidebar.voiceArrow:SetPoint("RIGHT", voiceButton, "RIGHT", 0, 0)
  Sidebar.voiceName = voiceButton:CreateFontString(nil, "OVERLAY")
  Sidebar.voiceName:SetWordWrap(false)
  Sidebar.voiceName:SetJustifyH("LEFT")
  Sidebar.voiceName:SetPoint("LEFT", voiceButton, "LEFT", 0, 0)
  Sidebar.voiceName:SetPoint("RIGHT", Sidebar.voiceArrow, "LEFT", -NAME_ARROW_GAP, 0)
  UI.Tooltip.attach(voiceButton, L.VOICE_MENU_TIP)
  script(voiceButton, "OnClick", voiceMenu, "Sidebar.voices")

  -- In character, out of character or paused: a click switches in and out of character, unmutes,
  -- or opens the In character settings, as the tooltip says.
  local status = CreateFrame("Button", nil, frame)
  Sidebar.status = status
  Sidebar.dot = status:CreateTexture(nil, "ARTWORK")
  Sidebar.dot:SetSize(DOT, DOT)
  Sidebar.dot:SetPoint("LEFT", status, "LEFT", 0, 0)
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
  -- The click does what the line says: unmute, open the In character settings, or switch.
  script(status, "OnClick", function()
    local _, why = state()
    if why == "muted" then
      ns.Store.setMuted(false)
    elseif why == "link" then
      ns.Window.open("settings", "incharacter")
    else
      ns.Persona.setManual(ns.Persona.isIC())   -- in character: go out; out: come back
    end
  end, "Sidebar.status")
  Sidebar.mrp = UI.Label(frame, { text = L.FOLLOWS_MRP, font = "small", color = "muted" })
  Sidebar.mrp.frame:Hide()
  Sidebar.headDivider = UI.Divider(frame)

  Sidebar.filter = UI.Edit(frame, { placeholder = L.FILTER_SCENES, width = FILTER_WIDTH, onChange = function(text)
    filterText = text or ""
    showScenes(ns.Store.voice())
  end })

  Sidebar.list = UI.List(frame, {
    create = createRow,
    render = renderRow,
    onClick = function(scene, _, _, button)
      if button ~= "LeftButton" then return end
      ns.Window.showScene(scene.id)
    end,
  })

  Sidebar.newButton = UI.Button(frame, { text = L.NEW_SCENE_BUTTON, kind = "plain", onClick = newScene })
  Sidebar.footDivider = UI.Divider(frame)

  Sidebar.nav = {}
  for _, name in ipairs(NAV) do Sidebar.nav[name] = buildNavButton(frame, name) end

  UI.restyle(layout)
  script(frame, "OnSizeChanged", layout, "Sidebar.size")
  return frame
end

ns.Sidebar = Sidebar
