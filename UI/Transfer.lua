local _, ns = ...

-- The import and export dialogs. Export (ui.export, with the pack's text): the window opens with a
-- small dialog over it holding the pack in a box, all of it selected with the keyboard focus so
-- Ctrl+C copies it; the box cannot be typed into. Import (ui.import): a box to paste a pack into;
-- a short pause after the text stops changing, Pack.plan checks it and the dialog says what it
-- holds (or what is wrong with it) and offers the ways to add it that apply. One dialog at a time;
-- each sits over the middle of the window, inside it, and goes when the window goes. Escape (or
-- Close) closes it.
local Transfer = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local WIDTH = 520             -- the dialog's width where the window has room for it
local MARGIN = 24             -- at least this much of the window shows around a dialog
local AREA_LINES = 10
local MIN_AREA_LINES = 3
local DEBOUNCE = 0.3          -- seconds the pasted text must stay the same before it is checked
local MIN_ROOM = 200          -- the least width and height a dialog is given, however small the window
local FALLBACK_WINDOW_HEIGHT = 400

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local inert = ns.ScenePage.inert
local applying = false        -- Transfer.apply is changing the voice: no re-plan meanwhile

local function countText(count, oneKey, manyKey)
  if count == 1 then return L[oneKey] end
  return L(manyKey, count)
end

-- How many of a plan's scenes share a name with one the voice has.
local function clashCount(scenes)
  local clashes = 0
  for _, scene in ipairs(scenes or {}) do if scene.clash then clashes = clashes + 1 end end
  return clashes
end

local function setStatus(dialog, text, colorKey)
  dialog.status:setText(text)
  dialog.status:setColor(colorKey)
end

----------------------------------------------------------------------------------------------------
-- A dialog
----------------------------------------------------------------------------------------------------

local Dialog = {}
Dialog.__index = Dialog

-- The buttons shown, in their order along the bottom.
function Dialog:buttons()
  local out = {}
  for _, button in ipairs(self.order) do
    if button.frame:IsShown() then out[#out + 1] = button end
  end
  return out
end

-- Every part a player can see, for the layout checks.
function Dialog:partList()
  local out = { self.title.frame, self.area.frame, self.status.frame }
  for _, button in ipairs(self:buttons()) do out[#out + 1] = button.frame end
  return out
end

-- The box: AREA_LINES high, fewer (down to MIN_AREA_LINES) when it, with what is above (top) and
-- below it, would be taller than maxHeight.
local function fitArea(area, width, top, below, maxHeight)
  area.width = width
  local lines = AREA_LINES
  area.lines = lines
  area:paint()
  while lines > MIN_AREA_LINES and top + area.frame:GetHeight() + below > maxHeight do
    lines = lines - 1
    area.lines = lines
    area:paint()
  end
end

-- Size and place the dialog for the window it sits in: as wide as WIDTH where there is room, the
-- box as tall as the rest leaves room for.
function Dialog:layout()
  local frame = self.frame
  local win = ns.Window.frame
  if not win then return end
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  local maxWidth = math.max(MIN_ROOM, (win:GetWidth() or WIDTH) - 2 * MARGIN)
  local maxHeight = math.max(MIN_ROOM, (win:GetHeight() or FALLBACK_WINDOW_HEIGHT) - 2 * MARGIN)
  local width = math.min(WIDTH, maxWidth)
  local inner = width - 2 * pad
  local panel = self.panel.frame

  self.title:setWidth(inner)
  self.title.frame:ClearAllPoints()
  self.title.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", pad, -pad)
  local top = pad + self.title.frame:GetHeight() + gap

  self.status:setWidth(inner)
  -- The buttons, left to right, onto a new row when the next would not fit.
  local items = {}
  for _, button in ipairs(self:buttons()) do items[#items + 1] = { frame = button.frame } end
  local buttonsHeight = ns.ScenePage.flow(self.buttonBar, items, inner, 0, gap)
  local below = gap + self.status.frame:GetHeight() + gap + buttonsHeight + pad

  local area = self.area
  fitArea(area, inner, top, below, maxHeight)
  area.frame:ClearAllPoints()
  area.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", pad, -top)
  local y = top + area.frame:GetHeight() + gap
  self.status.frame:ClearAllPoints()
  self.status.frame:SetPoint("TOPLEFT", panel, "TOPLEFT", pad, -y)
  y = y + self.status.frame:GetHeight() + gap
  self.buttonBar:ClearAllPoints()
  self.buttonBar:SetPoint("TOPLEFT", panel, "TOPLEFT", pad, -y)
  self.buttonBar:SetSize(inner, math.max(1, buttonsHeight))
  y = y + buttonsHeight + pad
  frame:SetSize(width, y)
  frame:ClearAllPoints()
  frame:SetPoint("CENTER", win, "CENTER", 0, 0)
end

function Dialog:isOpen() return self.frame:IsShown() end

function Dialog:dismiss()
  if self.frame:IsShown() then self.frame:Hide() end
end

function Dialog:open()
  for _, other in ipairs({ Transfer.export, Transfer.import }) do
    if other and other ~= self then other:dismiss() end
  end
  self.frame:Show()
  self.frame:Raise()
  self:layout()
end

local function newDialog(name, titleText)
  local self = setmetatable({}, Dialog)
  local frame = CreateFrame("Frame", name, ns.Window.frame)
  self.frame = frame
  frame:Hide()
  frame:SetFrameStrata("DIALOG")
  frame:SetToplevel(true)
  frame:EnableMouse(true)          -- a click on it does not reach the window behind
  self.panel = UI.Panel(frame, { kind = "popup" })
  self.panel.frame:SetAllPoints(frame)
  local panel = self.panel.frame
  self.title = UI.Label(panel, { text = titleText, font = "head", color = "accent", wrap = true })
  self.area = UI.TextArea(panel, { lines = AREA_LINES, width = WIDTH })
  -- No limit: a voice pack can be large (Pack refuses one past its own size cap).
  self.area.edit:SetMaxBytes(0)
  if self.area.edit.SetMaxLetters then self.area.edit:SetMaxLetters(0) end
  self.status = UI.Label(panel, { color = "muted", wrap = true })
  self.buttonBar = CreateFrame("Frame", nil, panel)
  self.close = UI.Button(self.buttonBar, { text = L.CLOSE, kind = "plain", onClick = function() self:dismiss() end })
  self.order = { self.close }
  self.parts = function() return self:partList() end
  UI.onEscape(frame, function() self:dismiss() end)
  UI.escapePopup(frame)            -- in combat the game's Escape hides it
  -- Closing the window closes the dialog: it does not come back with the window.
  frame:HookScript("OnHide", Guard.wrap(function() if frame:IsShown() then frame:Hide() end end, "Transfer.hide"))
  UI.restyle(function() if frame:IsShown() then self:layout() end end)
  return self
end

----------------------------------------------------------------------------------------------------
-- Export
----------------------------------------------------------------------------------------------------

local function selectAll(dialog)
  local edit = dialog.area.edit
  edit:SetCursorPosition(0)
  edit:HighlightText()
end

local function buildExport()
  local dialog = newDialog("MummerExportDialog", L.EXPORT_TITLE)
  Transfer.export = dialog
  dialog.status:setText(L.EXPORT_COPY_HINT)
  -- Read-only: whatever is typed, the pack goes back in, selected.
  dialog.area.onChange = function()
    if dialog.text and dialog.area:get() ~= dialog.text then
      dialog.area:set(dialog.text)
      selectAll(dialog)
    end
  end
  dialog.area.edit:HookScript("OnEditFocusGained", Guard.wrap(function() selectAll(dialog) end, "Transfer.select"))
  return dialog
end

-- Open the window with the export dialog showing text (a pack). False when the window cannot open.
function Transfer.showExport(text)
  if type(text) ~= "string" or text == "" then return false end
  if not (ns.Window.isOpen() or ns.Window.open()) then return false end
  local dialog = Transfer.export or buildExport()
  dialog.text = text
  dialog.area:set(text)
  dialog:open()
  dialog.area.scroll:SetVerticalScroll(0)
  dialog.area:focus()
  selectAll(dialog)
  return true
end

----------------------------------------------------------------------------------------------------
-- Import
----------------------------------------------------------------------------------------------------

local function showButtons(dialog, plan)
  if not plan then dialog.replies:set(false) end
  dialog.replies.frame:SetShown(plan ~= nil and plan.replies > 0)
  if plan then dialog.replies:setLabel(L("IMPORT_REPLIES", plan.replies)) end
  local clashes = clashCount(plan and plan.scenes)
  dialog.newVoice.frame:SetShown(plan ~= nil and plan.kind == "voice")
  dialog.merge.frame:SetShown(plan ~= nil)
  dialog.replace.frame:SetShown(plan ~= nil and clashes > 0)
  dialog.clashes = clashes
end

-- What the plan holds, in words.
local function summary(plan)
  local scenes = countText(#plan.scenes, "COUNT_SCENE_ONE", "COUNT_SCENES")
  local moments = countText(plan.moments or 0, "COUNT_MOMENT_ONE", "COUNT_MOMENTS")
  local text = L("IMPORT_SUMMARY", L[plan.kind == "voice" and "IMPORT_KIND_VOICE" or "IMPORT_KIND_SCENE"], scenes, moments)
  local clashes = clashCount(plan.scenes)
  if clashes > 0 then
    text = L("IMPORT_SUMMARY_CLASHES", text, countText(clashes, "IMPORT_CLASH_ONE", "IMPORT_CLASHES"))
  end
  return text
end

-- Check the text in the box now and say what it holds.
function Transfer.check()
  local dialog = Transfer.import
  if not dialog then return end
  dialog.due = nil
  dialog.frame:SetScript("OnUpdate", nil)
  local text = dialog.area:get()
  local plan, err
  if ns.Schema.trim(text) ~= "" then plan, err = ns.Pack.plan(text) end
  dialog.plan = plan
  if plan then
    setStatus(dialog, summary(plan), "ink")
  elseif err then
    setStatus(dialog, err, "danger")
  else
    setStatus(dialog, L.IMPORT_PASTE, "muted")
  end
  showButtons(dialog, plan)
  dialog:layout()
end

-- The new scene that came first in the pack: scene ids are handed out in order, so the lowest one
-- that was not there before.
local function firstNew(voice, before)
  local first
  for _, scene in ipairs(voice and voice.scenes or {}) do
    if not before[scene.id] and (first == nil or scene.id < first) then first = scene.id end
  end
  return first
end

-- Add the pack in the box: mode "newVoice", "merge" or "replace". Checked again first, against the
-- voice as it is now. On success the dialog closes, the first scene it brought is shown and one
-- line is printed.
function Transfer.apply(mode)
  local dialog = Transfer.import
  if not dialog or dialog.due then return false end   -- the text changed and has not been checked yet
  local plan, err = ns.Pack.plan(dialog.area:get())
  if not plan then
    setStatus(dialog, err or L.PACK_DAMAGED, "danger")
    showButtons(dialog, nil)
    dialog:layout()
    return false
  end
  -- Only a way the fresh plan offers: a new voice from a voice pack, replacing only what clashes.
  local clashes = clashCount(plan.scenes)
  local allowed = mode == "merge" or (mode == "newVoice" and plan.kind == "voice") or (mode == "replace" and clashes > 0)
  if not allowed then
    Transfer.check()
    return false
  end
  local keys, before = {}, {}
  for _, voice in ipairs(ns.Store.voices()) do keys[voice.key] = true end
  for _, scene in ipairs(ns.Store.voice().scenes) do before[scene.id] = true end
  applying = true
  local done, ok, msg = pcall(ns.Pack.apply, plan, mode, dialog.replies:get())
  applying = false
  if not done then error(ok, 0) end
  if not ok then
    setStatus(dialog, msg or L.PACK_DAMAGED, "danger")
    dialog:layout()
    return false
  end
  dialog:dismiss()
  local voice = ns.Store.voice()
  if mode == "newVoice" then
    for _, added in ipairs(ns.Store.voices()) do
      if not keys[added.key] then voice = added end
    end
    before = {}
    ns.Store.useVoice(voice.key)
  end
  local count = 0
  for _, scene in ipairs(voice.scenes) do if not before[scene.id] then count = count + 1 end end
  local scenes = countText(count, "COUNT_SCENE_ONE", "COUNT_SCENES")
  if mode == "newVoice" then
    print(L("IMPORT_DONE_VOICE", inert(voice.name), scenes))
  else
    print(L("IMPORT_DONE", scenes, inert(voice.name)))
  end
  local first = firstNew(voice, before)
  if first then ns.Window.showScene(first) else ns.Window.open("scene") end
  return true
end

local function buildImport()
  local dialog = newDialog("MummerImportDialog", L.IMPORT_TITLE)
  Transfer.import = dialog
  dialog.newVoice = UI.Button(dialog.buttonBar, { text = L.IMPORT_NEW_VOICE, kind = "primary", tooltip = L.IMPORT_NEW_VOICE_TIP,
    onClick = function() Transfer.apply("newVoice") end })
  dialog.merge = UI.Button(dialog.buttonBar, { text = L.IMPORT_MERGE, kind = "primary", tooltip = L.IMPORT_MERGE_TIP,
    onClick = function() Transfer.apply("merge") end })
  dialog.replace = UI.Button(dialog.buttonBar, { text = L.IMPORT_REPLACE, kind = "danger", tooltip = L.IMPORT_REPLACE_TIP,
    onClick = function()
      local scenes = countText(dialog.clashes or 0, "COUNT_SCENE_ONE", "COUNT_SCENES")
      Transfer.lastConfirm = UI.Confirm(L("IMPORT_REPLACE_Q", scenes), L.IMPORT_REPLACE, function() Transfer.apply("replace") end)
    end })
  dialog.replies = UI.Check(dialog.buttonBar, { label = L("IMPORT_REPLIES", 0), tooltip = L.IMPORT_REPLIES_TIP })
  dialog.order = { dialog.replies, dialog.newVoice, dialog.merge, dialog.replace, dialog.close }
  -- Each change only notes the time: the text is read and checked once it has stayed the same
  -- for DEBOUNCE seconds (a long paste arrives in many pieces).
  local waitCheck = Guard.wrap(function()
    if dialog.due and GetTime() >= dialog.due then Transfer.check() end
  end, "Transfer.wait")
  dialog.area.onChange = function()
    dialog.due = GetTime() + DEBOUNCE
    dialog.frame:SetScript("OnUpdate", waitCheck)
    -- What was offered was for the old text: nothing is offered until the new one is checked.
    if dialog.plan or dialog.newVoice.frame:IsShown() or dialog.merge.frame:IsShown() or dialog.replace.frame:IsShown() then
      dialog.plan = nil
      showButtons(dialog, nil)
      dialog:layout()
    end
  end
  dialog.frame:HookScript("OnHide", Guard.wrap(function()
    dialog.due = nil
    dialog.frame:SetScript("OnUpdate", nil)
  end, "Transfer.hideWait"))
  return dialog
end

-- Open the window with an empty import dialog, ready to paste into. False when the window cannot open.
function Transfer.showImport()
  if not (ns.Window.isOpen() or ns.Window.open()) then return false end
  local dialog = Transfer.import or buildImport()
  dialog.area:set("")
  dialog.due, dialog.plan = nil, nil
  setStatus(dialog, L.IMPORT_PASTE, "muted")
  showButtons(dialog, nil)
  dialog:open()
  dialog.area:focus()
  return true
end

-- The voice changed under an open import dialog (a scene renamed, another voice chosen): what the
-- pack would do is checked again, unless the text is still waiting to be checked anyway.
local function replan()
  local dialog = Transfer.import
  if applying or not dialog or not dialog.frame:IsShown() or dialog.due then return end
  if ns.Schema.trim(dialog.area:get()) == "" then return end
  Transfer.check()
end
ns.Bus.on("store.changed", replan)
ns.Bus.on("persona.changed", replan)

ns.Bus.on("ui.export", function(text) Transfer.showExport(text) end)
ns.Bus.on("ui.import", function() Transfer.showImport() end)

ns.Transfer = Transfer
