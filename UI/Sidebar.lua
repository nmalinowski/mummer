local _, ns = ...

-- The window's left side: the active voice (its name opens a menu of voices; a dot and a word
-- for in character, out of character or paused, a click on it switching in and out of character,
-- unmuting, or opening the In character settings), a filter,
-- the scene list, "+ New scene", and the way to the Wheel, Activity and Settings views. Built by
-- the window when it is first opened. Lua 5.1 only.
local Sidebar = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local DOT = 8
local NAV = { "wheel", "activity", "journal", "dialect", "settings" }
local NAV_TEXT = { wheel = "NAV_WHEEL", activity = "NAV_ACTIVITY", dialect = "NAV_DIALECT", journal = "NAV_JOURNAL", settings = "NAV_SETTINGS" }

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
  local n = 0
  for _, line in ipairs(scene.lines or {}) do
    if line.enabled ~= false then n = n + 1 end
  end
  return n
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
  local n = enabledLines(scene)
  local text = n == 0 and L.SCENE_NO_LINES_TIP or L("SCENE_LINES_TIP", n)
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
  local n = enabledLines(scene)
  row.count:SetText(tostring(n))
  row.count:SetTextColor(Theme.color(selected and "selInk" or "muted"))
  row.count:ClearAllPoints()
  row.count:SetPoint("RIGHT", row, "RIGHT", -gap, 0)
  row.warn:SetText(L.GLYPH_WARNING)
  row.warn:SetTextColor(Theme.color(selected and "selInk" or "danger"))
  row.warn:ClearAllPoints()
  row.warn:SetPoint("RIGHT", row.count, "LEFT", -gap / 2, 0)
  row.warn:SetShown(n == 0)
  row.name:ClearAllPoints()
  row.name:SetPoint("LEFT", row, "LEFT", gap, 0)
  row.name:SetPoint("RIGHT", n == 0 and row.warn or row.count, "LEFT", -gap, 0)
  row.name:SetText(inert(scene.name))
  row.name:SetTextColor(Theme.color(selected and "selInk" or (scene.enabled == false and "muted" or "ink")))
end

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

local function navPaint()
  for _, name in ipairs(NAV) do
    local b = Sidebar.nav[name]
    local on = name == navCurrent
    UI.font(b.label, "body")
    b.label:SetText(L[NAV_TEXT[name]])
    b.label:SetTextColor(Theme.color(on and "selInk" or "ink"))
    if on then UI.fillColor(b.sel, "sel"); b.sel:Show() else b.sel:Hide() end
  end
end

local function layout()
  local S = Sidebar
  local frame = S.frame
  local gap, row = Theme.metric("gap"), Theme.metric("row")
  local inset = gap + 2
  local width = frame:GetWidth()
  if width <= 0 then width = 190 end
  local inner = width - 2 * inset

  UI.font(S.voiceName, "head")
  UI.font(S.voiceArrow, "body")
  S.voiceName:SetTextColor(Theme.color("ink"))
  S.voiceArrow:SetTextColor(Theme.color("muted"))
  S.voiceArrow:SetText(L.GLYPH_DROPDOWN)
  UI.font(S.statusText, "small")
  S.statusText:SetTextColor(Theme.color("muted"))
  UI.fillColor(S.rule, "line")
  S.rule:SetWidth(UI.px(1, frame))

  local y = inset
  local function stack(f, h)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -y)
    f:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -inset, -y)
    if h then f:SetHeight(h) end
    y = y + (h or f:GetHeight())
  end
  stack(S.voiceButton, fontSize(S.voiceName) + 6)
  stack(S.status, math.max(DOT, fontSize(S.statusText)) + 6)
  if S.mrp.frame:IsShown() then stack(S.mrp.frame) end
  y = y + gap
  stack(S.headDivider.frame)
  y = y + gap
  stack(S.filter.frame, row)
  y = y + gap

  -- From the bottom: the views, a rule, "+ New scene".
  local bottom = inset
  for i = #NAV, 1, -1 do
    local b = Sidebar.nav[NAV[i]]
    b:ClearAllPoints()
    b:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, bottom)
    b:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, bottom)
    b:SetHeight(row)
    bottom = bottom + row
  end
  bottom = bottom + gap
  local foot = S.footDivider.frame
  foot:ClearAllPoints()
  foot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, bottom)
  foot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, bottom)
  bottom = bottom + foot:GetHeight() + gap
  local new = S.newButton.frame
  new:ClearAllPoints()
  new:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", inset, bottom)
  new:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, bottom)
  bottom = bottom + row + gap

  local list = S.list.frame
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -y)
  list:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, bottom)
  S.filter.width = inner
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
  local name, n = L.NEW_SCENE_NAME, 1
  while ns.Store.scene(name) do
    n = n + 1
    name = L("NEW_SCENE_NAME_N", n)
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

-- Select a scene of the active voice (drawn in the selection colour and scrolled into view).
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

-- Mark the view in front among Wheel, Activity and Settings.
function Sidebar.setNav(name)
  navCurrent = name
  if Sidebar.frame then navPaint() end
end

-- Draw it all again from the saved data. A selected scene the active voice no longer has gives way
-- to its first scene (or none). Returns true when the selection changed.
function Sidebar.refresh()
  local S = Sidebar
  if not S.frame then return false end
  local voice = ns.Store.voice()
  local before = selectedId
  if not sceneIn(voice, selectedId) then
    selectedId = voice.scenes[1] and voice.scenes[1].id or nil
  end
  S.voiceName:SetText(inert(voice.name))
  local what, why = state()
  S.statusText:SetText(what == "in" and L.STATUS_IC or what == "ooc" and L.STATUS_OOC
    or why == "muted" and L.STATUS_MUTED or L.STATUS_PAUSED)
  UI.fillColor(S.dot, what == "in" and "ok" or what == "ooc" and "muted" or "danger")
  S.statusWhy = why
  local linked = #(voice.rpProfiles or {}) > 0
  if linked ~= S.mrp.frame:IsShown() then
    S.mrp.frame:SetShown(linked)
    layout()
  end
  showScenes(voice)
  return selectedId ~= before
end

-- Build the sidebar on parent; the window sizes and places the frame it returns.
function Sidebar.build(parent)
  local S = Sidebar
  local frame = CreateFrame("Frame", nil, parent)
  S.frame = frame
  S.border = UI.border(frame, nil, "side", "side")
  S.rule = frame:CreateTexture(nil, "BORDER")   -- the line between the sidebar and the page
  S.rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  S.rule:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  S.rule:SetWidth(1)

  -- The voice: its name opens the voice menu.
  local voiceButton = CreateFrame("Button", nil, frame)
  S.voiceButton = voiceButton
  S.voiceArrow = voiceButton:CreateFontString(nil, "OVERLAY")
  S.voiceArrow:SetPoint("RIGHT", voiceButton, "RIGHT", 0, 0)
  S.voiceName = voiceButton:CreateFontString(nil, "OVERLAY")
  S.voiceName:SetWordWrap(false)
  S.voiceName:SetJustifyH("LEFT")
  S.voiceName:SetPoint("LEFT", voiceButton, "LEFT", 0, 0)
  S.voiceName:SetPoint("RIGHT", S.voiceArrow, "LEFT", -4, 0)
  UI.Tooltip.attach(voiceButton, L.VOICE_MENU_TIP)
  script(voiceButton, "OnClick", voiceMenu, "Sidebar.voices")

  -- In character, out of character or paused: a click switches in and out of character, unmutes,
  -- or opens the In character settings, as the tooltip says.
  local status = CreateFrame("Button", nil, frame)
  S.status = status
  S.dot = status:CreateTexture(nil, "ARTWORK")
  S.dot:SetSize(DOT, DOT)
  S.dot:SetPoint("LEFT", status, "LEFT", 0, 0)
  S.statusText = status:CreateFontString(nil, "OVERLAY")
  S.statusText:SetWordWrap(false)
  S.statusText:SetJustifyH("LEFT")
  S.statusText:SetPoint("LEFT", S.dot, "RIGHT", 5, 0)
  S.statusText:SetPoint("RIGHT", status, "RIGHT", 0, 0)
  UI.Tooltip.attach(status, function()
    if S.statusWhy == "muted" then return L.STATUS_TIP_MUTED end
    if S.statusWhy == "link" then return L.STATUS_TIP_PAUSED end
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
  S.mrp = UI.Label(frame, { text = L.FOLLOWS_MRP, font = "small", color = "muted" })
  S.mrp.frame:Hide()
  S.headDivider = UI.Divider(frame)

  S.filter = UI.Edit(frame, { placeholder = L.FILTER_SCENES, width = 174, onChange = function(text)
    filterText = text or ""
    showScenes(ns.Store.voice())
  end })

  S.list = UI.List(frame, {
    create = createRow,
    render = renderRow,
    onClick = function(scene, _, _, button)
      if button ~= "LeftButton" then return end
      ns.Window.showScene(scene.id)
    end,
  })

  S.newButton = UI.Button(frame, { text = L.NEW_SCENE_BUTTON, kind = "plain", onClick = newScene })
  S.footDivider = UI.Divider(frame)

  S.nav = {}
  for _, name in ipairs(NAV) do
    local b = CreateFrame("Button", nil, frame)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints(b)
    b.sel:Hide()
    b.label = b:CreateFontString(nil, "OVERLAY")
    b.label:SetWordWrap(false)
    b.label:SetJustifyH("LEFT")
    b.label:SetPoint("LEFT", b, "LEFT", Theme.metric("gap"), 0)
    b.label:SetPoint("RIGHT", b, "RIGHT", -Theme.metric("gap"), 0)
    script(b, "OnClick", function() ns.Window.open(name) end, "Sidebar.nav")
    S.nav[name] = b
  end

  UI.restyle(layout)
  script(frame, "OnSizeChanged", layout, "Sidebar.size")
  return frame
end

ns.Sidebar = Sidebar
