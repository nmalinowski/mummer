local _, ns = ...

-- The import and export dialogs. Export (ui.export, with the pack's text): the window opens with a
-- small dialog over it holding the pack in a box, all of it selected with the keyboard focus so
-- Ctrl+C copies it; the box cannot be typed into. Import (ui.import): a box to paste a pack into;
-- a short pause after the text stops changing, Pack.plan checks it and the dialog says what it
-- holds (or what is wrong with it) and offers the ways to add it that apply. One dialog at a time;
-- each sits over the middle of the window, inside it, and goes when the window goes. Escape (or
-- Close) closes it. Lua 5.1 only.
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

local function script(f, name, fn, label)
  f:SetScript(name, Guard.wrap(fn, label))
end

local inert = ns.ScenePage.inert
local applying = false        -- Transfer.apply is changing the voice: no re-plan meanwhile

local function countText(n, oneKey, manyKey)
  if n == 1 then return L[oneKey] end
  return L(manyKey, n)
end

----------------------------------------------------------------------------------------------------
-- A dialog
----------------------------------------------------------------------------------------------------

local Dialog = {}
Dialog.__index = Dialog

-- The buttons shown, in their order along the bottom.
function Dialog:buttons()
  local out = {}
  for _, b in ipairs(self.order) do
    if b.frame:IsShown() then out[#out + 1] = b end
  end
  return out
end

-- Every part a player can see, for the layout checks.
function Dialog:partList()
  local out = { self.title.frame, self.area.frame, self.status.frame }
  for _, b in ipairs(self:buttons()) do out[#out + 1] = b.frame end
  return out
end

-- Size and place the dialog for the window it sits in: as wide as WIDTH where there is room, the
-- box as tall as the rest leaves room for.
function Dialog:layout()
  local f = self.frame
  local win = ns.Window.frame
  if not win then return end
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local maxW = math.max(200, (win:GetWidth() or WIDTH) - 2 * MARGIN)
  local maxH = math.max(200, (win:GetHeight() or 400) - 2 * MARGIN)
  local w = math.min(WIDTH, maxW)
  local inner = w - 2 * pad
  local p = self.panel.frame

  self.title:setWidth(inner)
  self.title.frame:ClearAllPoints()
  self.title.frame:SetPoint("TOPLEFT", p, "TOPLEFT", pad, -pad)
  local top = pad + self.title.frame:GetHeight() + gap

  self.status:setWidth(inner)
  -- The buttons, left to right, onto a new row when the next would not fit.
  local items = {}
  for _, b in ipairs(self:buttons()) do items[#items + 1] = { frame = b.frame } end
  local measure = ns.ScenePage.flow(p, items, inner, 0, gap)   -- the height they take
  local below = gap + self.status.frame:GetHeight() + gap + measure + pad

  -- The box: AREA_LINES high, fewer when the window is short.
  local area = self.area
  area.width = inner
  local lines = AREA_LINES
  area.lines = lines
  area:paint()
  while lines > MIN_AREA_LINES and top + area.frame:GetHeight() + below > maxH do
    lines = lines - 1
    area.lines = lines
    area:paint()
  end
  area.frame:ClearAllPoints()
  area.frame:SetPoint("TOPLEFT", p, "TOPLEFT", pad, -top)
  local y = top + area.frame:GetHeight() + gap
  self.status.frame:ClearAllPoints()
  self.status.frame:SetPoint("TOPLEFT", p, "TOPLEFT", pad, -y)
  y = y + self.status.frame:GetHeight() + gap
  y = y + ns.ScenePage.flow(p, items, inner, y, gap) + pad
  f:SetSize(w, y)
  f:ClearAllPoints()
  f:SetPoint("CENTER", win, "CENTER", 0, 0)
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
  local f = CreateFrame("Frame", name, ns.Window.frame)
  self.frame = f
  f:Hide()
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:EnableMouse(true)          -- a click on it does not reach the window behind
  self.panel = UI.Panel(f, { kind = "popup" })
  self.panel.frame:SetAllPoints(f)
  local p = self.panel.frame
  self.title = UI.Label(p, { text = titleText, font = "head", color = "accent", wrap = true })
  self.area = UI.TextArea(p, { lines = AREA_LINES, width = WIDTH })
  -- No limit: a voice pack can be large (Pack refuses one past its own size cap).
  self.area.edit:SetMaxBytes(0)
  if self.area.edit.SetMaxLetters then self.area.edit:SetMaxLetters(0) end
  self.status = UI.Label(p, { color = "muted", wrap = true })
  self.close = UI.Button(p, { text = L.CLOSE, kind = "plain", onClick = function() self:dismiss() end })
  self.order = { self.close }
  self.parts = function() return self:partList() end
  UI.onEscape(f, function() self:dismiss() end)
  UI.escapePopup(f)            -- in combat the game's Escape hides it
  -- Closing the window closes the dialog: it does not come back with the window.
  f:HookScript("OnHide", Guard.wrap(function() if f:IsShown() then f:Hide() end end, "Transfer.hide"))
  UI.restyle(function() if f:IsShown() then self:layout() end end)
  return self
end

----------------------------------------------------------------------------------------------------
-- Export
----------------------------------------------------------------------------------------------------

local function selectAll(d)
  local edit = d.area.edit
  edit:SetCursorPosition(0)
  edit:HighlightText()
end

local function buildExport()
  local d = newDialog("MummerExportDialog", L.EXPORT_TITLE)
  Transfer.export = d
  d.status:setText(L.EXPORT_COPY_HINT)
  -- Read-only: whatever is typed, the pack goes back in, selected.
  d.area.onChange = function()
    if d.text and d.area:get() ~= d.text then
      d.area:set(d.text)
      selectAll(d)
    end
  end
  d.area.edit:HookScript("OnEditFocusGained", Guard.wrap(function() selectAll(d) end, "Transfer.select"))
  return d
end

-- Open the window with the export dialog showing text (a pack). False when the window cannot open.
function Transfer.showExport(text)
  if type(text) ~= "string" or text == "" then return false end
  if not (ns.Window.isOpen() or ns.Window.open()) then return false end
  local d = Transfer.export or buildExport()
  d.text = text
  d.area:set(text)
  d:open()
  d.area.scroll:SetVerticalScroll(0)
  d.area:focus()
  selectAll(d)
  return true
end

----------------------------------------------------------------------------------------------------
-- Import
----------------------------------------------------------------------------------------------------

local function showButtons(d, plan)
  local clashes = 0
  for _, s in ipairs(plan and plan.scenes or {}) do if s.clash then clashes = clashes + 1 end end
  d.newVoice.frame:SetShown(plan ~= nil and plan.kind == "voice")
  d.merge.frame:SetShown(plan ~= nil)
  d.replace.frame:SetShown(plan ~= nil and clashes > 0)
  d.clashes = clashes
end

-- What the plan holds, in words.
local function summary(plan)
  local scenes = countText(#plan.scenes, "COUNT_SCENE_ONE", "COUNT_SCENES")
  local moments = countText(plan.moments or 0, "COUNT_MOMENT_ONE", "COUNT_MOMENTS")
  local text = L("IMPORT_SUMMARY", L[plan.kind == "voice" and "IMPORT_KIND_VOICE" or "IMPORT_KIND_SCENE"], scenes, moments)
  local clashes = 0
  for _, s in ipairs(plan.scenes) do if s.clash then clashes = clashes + 1 end end
  if clashes > 0 then
    text = L("IMPORT_SUMMARY_CLASHES", text, countText(clashes, "IMPORT_CLASH_ONE", "IMPORT_CLASHES"))
  end
  return text
end

-- Check the text in the box now and say what it holds.
function Transfer.check()
  local d = Transfer.import
  if not d then return end
  d.due = nil
  local text = d.area:get()
  local plan, err
  if ns.Schema.trim(text) ~= "" then plan, err = ns.Pack.plan(text) end
  d.plan = plan
  if plan then
    d.status:setText(summary(plan))
    d.status:setColor("ink")
  elseif err then
    d.status:setText(err)
    d.status:setColor("danger")
  else
    d.status:setText(L.IMPORT_PASTE)
    d.status:setColor("muted")
  end
  showButtons(d, plan)
  d:layout()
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
  local d = Transfer.import
  if not d or d.due then return false end   -- the text changed and has not been checked yet
  local plan, err = ns.Pack.plan(d.area:get())
  if not plan then
    d.status:setText(err or L.PACK_DAMAGED)
    d.status:setColor("danger")
    showButtons(d, nil)
    d:layout()
    return false
  end
  -- Only a way the fresh plan offers: a new voice from a voice pack, replacing only what clashes.
  local clashes = 0
  for _, s in ipairs(plan.scenes or {}) do if s.clash then clashes = clashes + 1 end end
  local allowed = mode == "merge" or (mode == "newVoice" and plan.kind == "voice") or (mode == "replace" and clashes > 0)
  if not allowed then
    Transfer.check()
    return false
  end
  local keys, before = {}, {}
  for _, voice in ipairs(ns.Store.voices()) do keys[voice.key] = true end
  for _, scene in ipairs(ns.Store.voice().scenes) do before[scene.id] = true end
  applying = true
  local done, ok, msg = pcall(ns.Pack.apply, plan, mode)
  applying = false
  if not done then error(ok, 0) end
  if not ok then
    d.status:setText(msg or L.PACK_DAMAGED)
    d.status:setColor("danger")
    d:layout()
    return false
  end
  d:dismiss()
  local voice = ns.Store.voice()
  if mode == "newVoice" then
    for _, v in ipairs(ns.Store.voices()) do
      if not keys[v.key] then voice = v end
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
  local d = newDialog("MummerImportDialog", L.IMPORT_TITLE)
  Transfer.import = d
  d.newVoice = UI.Button(d.panel.frame, { text = L.IMPORT_NEW_VOICE, kind = "primary", tooltip = L.IMPORT_NEW_VOICE_TIP,
    onClick = function() Transfer.apply("newVoice") end })
  d.merge = UI.Button(d.panel.frame, { text = L.IMPORT_MERGE, kind = "primary", tooltip = L.IMPORT_MERGE_TIP,
    onClick = function() Transfer.apply("merge") end })
  d.replace = UI.Button(d.panel.frame, { text = L.IMPORT_REPLACE, kind = "danger", tooltip = L.IMPORT_REPLACE_TIP,
    onClick = function()
      local n = countText(d.clashes or 0, "COUNT_SCENE_ONE", "COUNT_SCENES")
      Transfer.lastConfirm = UI.Confirm(L("IMPORT_REPLACE_Q", n), L.IMPORT_REPLACE, function() Transfer.apply("replace") end)
    end })
  d.order = { d.newVoice, d.merge, d.replace, d.close }
  -- Each change only notes the time: the text is read and checked once it has stayed the same
  -- for DEBOUNCE seconds (a long paste arrives in many pieces).
  d.area.onChange = function()
    d.due = GetTime() + DEBOUNCE
    -- What was offered was for the old text: nothing is offered until the new one is checked.
    if d.plan or d.newVoice.frame:IsShown() or d.merge.frame:IsShown() or d.replace.frame:IsShown() then
      d.plan = nil
      showButtons(d, nil)
      d:layout()
    end
  end
  script(d.frame, "OnUpdate", function()
    if d.due and GetTime() >= d.due then Transfer.check() end
  end, "Transfer.wait")
  return d
end

-- Open the window with an empty import dialog, ready to paste into. False when the window cannot open.
function Transfer.showImport()
  if not (ns.Window.isOpen() or ns.Window.open()) then return false end
  local d = Transfer.import or buildImport()
  d.area:set("")
  d.due, d.plan = nil, nil
  d.status:setText(L.IMPORT_PASTE)
  d.status:setColor("muted")
  showButtons(d, nil)
  d:open()
  d.area:focus()
  return true
end

-- The voice changed under an open import dialog (a scene renamed, another voice chosen): what the
-- pack would do is checked again, unless the text is still waiting to be checked anyway.
local function replan()
  local d = Transfer.import
  if applying or not d or not d.frame:IsShown() or d.due then return end
  if ns.Schema.trim(d.area:get()) == "" then return end
  Transfer.check()
end
ns.Bus.on("store.changed", replan)
ns.Bus.on("persona.changed", replan)

ns.Bus.on("ui.export", function(text) Transfer.showExport(text) end)
ns.Bus.on("ui.import", function() Transfer.showImport() end)

ns.Transfer = Transfer
