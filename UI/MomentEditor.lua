local _, ns = ...

-- The moment editor: a small window that opens beside a moment's row on the scene page. At its top
-- the moment's sentence, kept up to date as you edit; then a control for each of its type's
-- filters (text: a box; number: a slider, or a box for a wide range; choice: a dropdown; toggle: a
-- check; a spell name: a box that also takes a spell or an item dropped on it), the chance and
-- cooldown (shown grayed with the pacing preset's numbers unless "Use my own timing" is checked or
-- pacing is Custom), "Only in character", the scene it plays (choose another to move it), Test,
-- Delete and Done. Nothing is saved before Done, opening another moment, or scrolling the row out
-- of view; Escape gives up. Lua 5.1 only.
local MomentEditor = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L
local Page = ns.ScenePage

local NAME = "MummerMomentEditor"
local WIDTH = 360
local LABEL_W = 120
local COOLDOWN_W = 64
local SLIDER_RANGE = 100      -- a number filter with a wider range than this is typed, not slid
local MAX_TEXT = 255
local HANG_X, HANG_GAP = 16, 2  -- the editor hangs this far in from its row's left, this far off its edge

local E = MomentEditor
local editing                 -- { id, voice, sceneId (when opened), def, draft } while open
local controls = {}           -- "type:key" -> { kind, widget, label, filter, drop }
E.controls = {}               -- the controls of the moment being edited, by filter key
local lastResult

local function script(f, name, fn, label)
  f:SetScript(name, Guard.wrap(fn, label))
end

local inert = Page.inert

local function copy(source)
  local out = {}
  for k, v in pairs(source or {}) do out[k] = v end
  return out
end

local function findMoment(id)
  local voice = ns.Store.voice()
  for _, moment in ipairs(voice and voice.moments or {}) do
    if moment.id == id then return moment end
  end
  return nil
end

function MomentEditor.isOpen() return editing ~= nil end
function MomentEditor.momentId() return editing and editing.id or nil end
-- The result of the latest Test (what Moments.evaluate returned), or nil.
function MomentEditor.lastTest() return lastResult end

-- The name of the spell or item on the cursor, or nil.
local function cursorName() return ns.Client.cursorSpellOrItem() end

----------------------------------------------------------------------------------------------------
-- The draft
----------------------------------------------------------------------------------------------------

-- Whether the draft differs from the moment as saved (what Done would write).
local function dirty()
  local moment = editing and findMoment(editing.id)
  if not moment then return false end
  local draft, saved = editing.draft, moment.filters or {}
  for k, v in pairs(draft.filters) do if saved[k] ~= v then return true end end
  for k, v in pairs(saved) do if draft.filters[k] ~= v then return true end end
  return draft.chance ~= moment.chance or draft.cooldown ~= moment.cooldown
    or draft.pinned ~= (moment.pinned and true or false) or draft.priority ~= moment.priority
    or draft.icOnly ~= (moment.icOnly ~= false) or draft.sceneId ~= moment.sceneId
end

-- The moment as it would be saved now: a copy, never the saved table.
local function draftMoment()
  local saved = findMoment(editing.id) or {}
  local draft = editing.draft
  return { id = editing.id, type = saved.type, enabled = saved.enabled ~= false, sceneId = draft.sceneId,
           chance = draft.chance, cooldown = draft.cooldown, pinned = draft.pinned, priority = draft.priority,
           icOnly = draft.icOnly, filters = copy(draft.filters) }
end

local function paintSentence()
  local def = editing.def
  E.sentence:setText(inert(def.sentence(editing.draft.filters)))
end

-- The preset's numbers stand while it overrides the moment; the moment's own once they are its own.
local function paintTiming()
  local draft = editing.draft
  local _, preset = ns.When.timing(draftMoment(), editing.def)
  local own = preset == nil   -- pinned, Custom pacing, or a type no preset covers
  local chance, cooldown = draft.chance, draft.cooldown
  if not own then chance, cooldown = ns.Pacing.timing(draftMoment(), editing.def) end
  E.chance:set(tonumber(chance) or 0)
  E.cooldown:set(tostring(math.floor(tonumber(cooldown) or 0)))
  E.chance:setEnabled(own and true or false)
  E.cooldown:setEnabled(own and true or false)
  E.cooldownUnit:SetAlpha(own and 1 or 0.4)
end

local function changed()
  paintSentence()
  if E.frame:IsShown() then MomentEditor.layout() end
end

----------------------------------------------------------------------------------------------------
-- Filter controls
----------------------------------------------------------------------------------------------------

local function controlWidth()
  return WIDTH - 2 * Theme.metric("pad") - LABEL_W - Theme.metric("gap")
end

local function isSpell(filter)
  return filter.kind == "spell" or (filter.kind == "text" and filter.key == "spell")
end

-- The control for one filter of a moment type, made once and used again.
local function controlFor(def, filter)
  local cacheKey = def.type .. ":" .. filter.key
  local control = controls[cacheKey]
  if control then return control end
  local parent = E.panel.frame
  local key = filter.key
  control = { filter = filter }
  local function setFilter(value)
    if not editing then return end
    editing.draft.filters[key] = value
    changed()
  end
  if filter.kind == "toggle" then
    control.kind = "check"
    control.widget = UI.Check(parent, { label = L[filter.label], onChange = function(value) setFilter(value) end })
  elseif filter.kind == "choice" then
    control.kind = "dropdown"
    local options = {}
    for i, choice in ipairs(filter.choices or {}) do options[i] = { value = choice, text = L["CHOICE_" .. choice] } end
    control.widget = UI.Dropdown(parent, { options = options, width = controlWidth(), onChange = function(value) setFilter(value) end })
  elseif filter.kind == "number" and type(filter.min) == "number" and type(filter.max) == "number"
      and filter.max - filter.min <= SLIDER_RANGE then
    control.kind = "slider"
    control.widget = UI.Slider(parent, { min = filter.min, max = filter.max, step = 1, width = controlWidth(),
      onChange = function(value) setFilter(value) end })
  elseif filter.kind == "number" then
    control.kind = "edit"
    control.widget = UI.Edit(parent, { numeric = true, maxBytes = #tostring(math.floor(filter.max or 999999)) + 1,
      width = controlWidth(), onChange = function(text) setFilter(tonumber(text)) end })
  else
    control.kind = "edit"
    control.widget = UI.Edit(parent, { maxBytes = MAX_TEXT, width = controlWidth(), onChange = function(text) setFilter(text) end })
    if isSpell(filter) then
      control.drop = true
      local edit = control.widget.edit
      local function drop()
        local name = cursorName()
        if not name then return end
        if type(ClearCursor) == "function" then ClearCursor() end
        control.widget:set(name)
        setFilter(name)
      end
      script(edit, "OnReceiveDrag", drop, "MomentEditor.drop")
      edit:HookScript("OnMouseDown", Guard.wrap(function() if cursorName() then drop() end end, "MomentEditor.drop"))
      UI.Tooltip.attach(control.widget.frame, L.MOMENT_SPELL_DROP_TIP)
    end
  end
  if control.kind ~= "check" then
    control.label = UI.Label(parent, { text = L[filter.label], font = "small", color = "muted", wrap = true, width = LABEL_W })
  end
  controls[cacheKey] = control
  return control
end

-- A control put away loses its place too, so nothing works out where it would be.
local function showControl(control, shown)
  control.widget.frame:SetShown(shown)
  if control.label then control.label.frame:SetShown(shown) end
  if not shown then
    control.widget.frame:ClearAllPoints()
    if control.label then control.label.frame:ClearAllPoints() end
  end
end

-- Put a filter's value in its control.
local function fill(control, value)
  local filter = control.filter
  if value == nil then value = filter.default end
  if control.kind == "check" then control.widget:set(value and true or false)
  elseif control.kind == "dropdown" then control.widget:set(value)
  elseif control.kind == "slider" then control.widget:set(tonumber(value) or filter.default or filter.min)
  elseif filter.kind == "number" then control.widget:set(tostring(math.floor(tonumber(value) or filter.default or 0)))
  else control.widget:set(type(value) == "string" and value or "") end
end

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

-- The widgets are fields of MomentEditor too: frame, panel, sentence, controls (by filter key:
-- { kind = "edit"|"slider"|"dropdown"|"check", widget, label, drop }), chance, cooldown, pinned, icOnly,
-- scene, result, test, delete, done (Test, Delete and Done are runTest, remove and save).

-- Every part of the editor a player can see, for the layout checks.
function MomentEditor.parts()
  local out = { E.sentence.frame }
  for _, filter in ipairs(editing and editing.def.filters or {}) do
    local control = E.controls[filter.key]
    if control then
      if control.label then out[#out + 1] = control.label.frame end
      out[#out + 1] = control.widget.frame
    end
  end
  for _, part in ipairs({ E.chanceLabel.frame, E.chance.frame, E.cooldownLabel.frame, E.cooldown.frame,
                          E.pinned.frame, E.priorityLabel.frame, E.priority.frame,
                          E.icOnly.frame, E.whereLabel.frame, E.where.frame, E.sceneLabel.frame, E.scene.frame, E.result.frame,
                          E.test.frame, E.delete.frame, E.done.frame }) do
    out[#out + 1] = part
  end
  return out
end

-- One row: a label on the left and a control beside it. Returns the row's height.
local function placeRow(label, control, y, controlH)
  local pad, gap, rowH = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local panelFrame = E.panel.frame
  local height = math.max(rowH, controlH or rowH, label and label.frame:GetHeight() or 0)
  if label then
    label.frame:ClearAllPoints()
    label.frame:SetPoint("TOPLEFT", panelFrame, "TOPLEFT", pad, -(y + math.max(0, (rowH - label.frame:GetHeight()) / 2)))
  end
  control:ClearAllPoints()
  control:SetPoint("TOPLEFT", panelFrame, "TOPLEFT", pad + (label and LABEL_W + gap or 0), -y)
  return height
end

function MomentEditor.layout()
  if not editing then return end
  local pad, gap, rowH = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local inner = WIDTH - 2 * pad
  local panelFrame = E.panel.frame
  E.sentence:setWidth(inner)
  E.sentence.frame:ClearAllPoints()
  E.sentence.frame:SetPoint("TOPLEFT", panelFrame, "TOPLEFT", pad, -pad)
  local y = pad + E.sentence.frame:GetHeight() + gap
  E.divider.frame:ClearAllPoints()
  E.divider.frame:SetPoint("TOPLEFT", panelFrame, "TOPLEFT", pad, -y)
  E.divider.frame:SetPoint("TOPRIGHT", panelFrame, "TOPRIGHT", -pad, -y)
  y = y + E.divider.frame:GetHeight() + gap
  for _, filter in ipairs(editing.def.filters or {}) do
    local control = E.controls[filter.key]
    if control then
      if control.label then control.label:setWidth(LABEL_W) end
      y = y + placeRow(control.label, control.widget.frame, y, control.widget.frame:GetHeight()) + gap
    end
  end
  y = y + placeRow(E.chanceLabel, E.chance.frame, y) + gap
  E.cooldownUnit:ClearAllPoints()
  E.cooldownUnit:SetPoint("LEFT", E.cooldown.frame, "RIGHT", 4, 0)
  y = y + placeRow(E.cooldownLabel, E.cooldown.frame, y) + gap
  y = y + placeRow(nil, E.pinned.frame, y) + gap
  y = y + placeRow(E.priorityLabel, E.priority.frame, y) + gap
  y = y + placeRow(nil, E.icOnly.frame, y) + gap
  y = y + placeRow(E.whereLabel, E.where.frame, y) + gap
  y = y + placeRow(E.sceneLabel, E.scene.frame, y) + gap
  if E.result.frame:IsShown() then
    E.result:setWidth(inner)
    E.result.frame:ClearAllPoints()
    E.result.frame:SetPoint("TOPLEFT", panelFrame, "TOPLEFT", pad, -y)
    y = y + E.result.frame:GetHeight() + gap
  end
  E.test.frame:ClearAllPoints()
  E.test.frame:SetPoint("TOPLEFT", panelFrame, "TOPLEFT", pad, -y)
  E.done.frame:ClearAllPoints()
  E.done.frame:SetPoint("TOPRIGHT", panelFrame, "TOPRIGHT", -pad, -y)
  E.delete.frame:ClearAllPoints()
  E.delete.frame:SetPoint("TOPRIGHT", E.done.frame, "TOPLEFT", -gap, 0)
  y = y + rowH + pad
  E.frame:SetSize(WIDTH, y)
  MomentEditor.place()
end

-- Hang the editor under its moment's row (above it when there is no room below), kept on the screen.
function MomentEditor.place()
  if not (editing and E.frame) then return end
  local f = E.frame
  local row = ns.When and ns.When.rowFor(editing.id)
  f:ClearAllPoints()
  local w, h = f:GetWidth(), f:GetHeight()
  local ratio = UIParent:GetEffectiveScale() / f:GetEffectiveScale()
  local screenW, screenH = UIParent:GetWidth() * ratio, UIParent:GetHeight() * ratio
  local rowLeft, rowBottom, rowTop = row and row:GetLeft(), row and row:GetBottom(), row and row:GetTop()
  if not (rowLeft and rowBottom and rowTop) then
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    return
  end
  -- The row's corners in the editor's own units (the row may sit under another scale).
  local toEditorScale = row:GetEffectiveScale() / f:GetEffectiveScale()
  rowLeft, rowBottom, rowTop = rowLeft * toEditorScale, rowBottom * toEditorScale, rowTop * toEditorScale
  local x, top = rowLeft + HANG_X, rowBottom - HANG_GAP
  if top - h < 0 then top = rowTop + h + HANG_GAP end   -- no room below: above the row
  if top > screenH then top = screenH end
  if top - h < 0 then top = h end
  if x + w > screenW then x = screenW - w end
  if x < 0 then x = 0 end
  f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, top)
end

-- The page scrolled: once the moment's row is wholly out of the page's view the editor closes,
-- keeping what was edited (as Done); else it follows the row.
function MomentEditor.scrolled()
  if not editing then return end
  local row = ns.When and ns.When.rowFor(editing.id)
  local view = Page.scroll
  if row and view then
    local top, bottom = row:GetTop(), row:GetBottom()
    local viewTop, viewBottom = view:GetTop(), view:GetBottom()
    if top and bottom and viewTop and viewBottom and (bottom >= viewTop or top <= viewBottom) then
      MomentEditor.commit()
      return
    end
  end
  MomentEditor.place()
end

----------------------------------------------------------------------------------------------------
-- Open, close, save
----------------------------------------------------------------------------------------------------

-- The pinned check's tooltip names the pacing row the moment follows when it is off.
local function pinnedTip()
  local family = editing and editing.def and editing.def.family
  local name = family and rawget(L, "FAMILY_" .. family)
  if not name then return L.MOMENT_PINNED_TIP end
  return L("MOMENT_PINNED_TIP_FAMILY", name)
end

-- The priority choices; Automatic says what it comes to for the moment being edited.
local function priorityOptions()
  local out = {}
  for i, priority in ipairs({ "auto", "urgent", "normal", "ambient" }) do out[i] = { value = priority, text = L["PRIORITY_" .. priority] } end
  if editing then
    out[1].text = L("PRIORITY_AUTO_IS", L["PRIORITY_" .. ns.Pacing.priorityOf({}, editing.def)])
  end
  return out
end

local function build()
  local f = CreateFrame("Frame", NAME, ns.Window.frame)
  E.frame = f
  f:SetFrameStrata("DIALOG")
  f:SetToplevel(true)
  f:Hide()
  local panel = UI.Panel(f, { kind = "popup" })
  E.panel = panel
  panel.frame:SetAllPoints(f)
  local body = panel.frame
  E.sentence = UI.Label(body, { wrap = true })
  E.divider = UI.Divider(body)
  E.chanceLabel = UI.Label(body, { text = L.MOMENT_CHANCE, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.chance = UI.Slider(body, { min = 0, max = 100, step = 1, format = L.MOMENT_CHANCE_FORMAT, width = controlWidth(),
    onChange = function(value) if editing then editing.draft.chance = value end end })
  E.cooldownLabel = UI.Label(body, { text = L.MOMENT_COOLDOWN, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.cooldown = UI.Edit(body, { numeric = true, maxBytes = 4, width = COOLDOWN_W, onChange = function(text)
    if editing then editing.draft.cooldown = tonumber(text) or 0 end
  end })
  UI.Tooltip.attach(E.cooldown.frame, L.MOMENT_COOLDOWN_TIP)
  E.cooldownUnit = body:CreateFontString(nil, "OVERLAY")
  E.cooldownUnit:SetWordWrap(false)
  UI.font(E.cooldownUnit, "body")
  E.cooldownUnit:SetText(L.COOLDOWN_UNIT)
  E.pinned = UI.Check(body, { label = L.MOMENT_PINNED, tooltip = pinnedTip, onChange = function(value)
    if not editing then return end
    editing.draft.pinned = value
    paintTiming()
  end })
  E.icOnly = UI.Check(body, { label = L.MOMENT_IC_ONLY, tooltip = L.MOMENT_IC_ONLY_TIP, onChange = function(value)
    if editing then editing.draft.icOnly = value end
  end })
  E.whereLabel = UI.Label(body, { text = L.MOMENT_WHERE, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.where = UI.Dropdown(body, { width = controlWidth(), tooltip = L.MOMENT_WHERE_TIP, options = function()
    local out = {}
    for i, value in ipairs(ns.Moments.WHERE) do out[i] = { value = value, text = L["MOMENT_WHERE_" .. value:upper()] } end
    return out
  end, onChange = function(value)
    if not editing then return end
    editing.draft.filters.where = value ~= "any" and value or nil
    changed()
  end })
  E.priorityLabel = UI.Label(body, { text = L.MOMENT_PRIORITY, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.priority = UI.Dropdown(body, { width = controlWidth(), tooltip = L.MOMENT_PRIORITY_TIP, options = priorityOptions,
    onChange = function(value)
      if editing then editing.draft.priority = value ~= "auto" and value or nil end
    end })
  E.sceneLabel = UI.Label(body, { text = L.MOMENT_SCENE, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.scene = UI.Dropdown(body, { width = controlWidth(), tooltip = L.MOMENT_SCENE_TIP, options = function()
    local out = {}
    for i, scene in ipairs(ns.Store.voice().scenes) do out[i] = { value = scene.id, text = inert(scene.name) } end
    return out
  end, onChange = function(value) if editing then editing.draft.sceneId = value end end })
  E.result = UI.Label(body, { color = "muted", wrap = true })
  E.result.frame:Hide()
  E.test = UI.Button(body, { text = L.MOMENT_TEST, kind = "plain", tooltip = L.MOMENT_TEST_TIP,
    onClick = function() MomentEditor.runTest() end })
  E.delete = UI.Button(body, { text = L.DELETE, kind = "danger", tooltip = L.MOMENT_DELETE_TIP,
    onClick = function() MomentEditor.remove() end })
  E.done = UI.Button(body, { text = L.MOMENT_DONE, kind = "primary", onClick = function() MomentEditor.save() end })
  UI.onEscape(f, function() MomentEditor.close() end)
  UI.escapePopup(f, function() MomentEditor.close() end)   -- in combat the game's Escape hides it
  UI.restyle(function()
    UI.font(E.cooldownUnit, "body")
    E.cooldownUnit:SetTextColor(Theme.color("muted"))
    if editing then MomentEditor.layout() end
  end)
end

-- Open the editor for a moment of the active voice (one open for another moment is saved first,
-- if it was changed). Returns false for a moment that is not there or whose type this client does
-- not have.
function MomentEditor.open(momentId)
  local moment = findMoment(momentId)
  local def = moment and ns.When and ns.When.available(moment.type)
  if not def or not ns.Window.frame then return false end
  if editing then
    MomentEditor.commit()
    -- Saving can draw the page again; look the moment up afresh.
    moment = findMoment(momentId)
    def = moment and ns.When.available(moment.type)
    if not def then return false end
  end
  if not E.frame then build() end
  -- Its row in view first: the editor hangs from it, and a row scrolled out of view closes it.
  local row = ns.When and ns.When.rowFor(momentId)
  if row and ns.When.part then Page.reveal(ns.When.part, row.top or 0, row:GetHeight()) end
  editing = {
    id = moment.id, voice = ns.Store.voice().key, sceneId = moment.sceneId, def = def,
    draft = { filters = copy(moment.filters), chance = moment.chance, cooldown = moment.cooldown,
              pinned = moment.pinned and true or false, priority = moment.priority,
              icOnly = moment.icOnly ~= false, sceneId = moment.sceneId },
  }
  lastResult = nil
  for _, control in pairs(controls) do showControl(control, false) end
  E.controls = {}
  for _, filter in ipairs(def.filters or {}) do
    local control = controlFor(def, filter)
    E.controls[filter.key] = control
    fill(control, editing.draft.filters[filter.key])
    showControl(control, true)
  end
  E.pinned:set(editing.draft.pinned)
  E.priority:set(editing.draft.priority or "auto")
  E.icOnly:set(editing.draft.icOnly)
  E.where:set(editing.draft.filters.where or "any")
  E.scene:set(editing.draft.sceneId)
  E.result.frame:Hide()
  paintSentence()
  paintTiming()
  E.frame:Show()
  E.frame:Raise()
  MomentEditor.layout()
  return true
end

-- Close, saving what was edited if anything was (opening another moment, scrolling away).
function MomentEditor.commit()
  if not editing then return end
  if dirty() then MomentEditor.save() else MomentEditor.close() end
end

-- Close without saving.
function MomentEditor.close()
  if not editing then return end
  editing = nil
  if E.frame and E.frame:IsShown() then E.frame:Hide() end
end

-- Close if the moment, or the scene it was opened on, went away (a delete, an import that
-- replaced the scene, another voice). Nothing is written.
function MomentEditor.check()
  if not editing then return end
  local voice = ns.Store.voice()
  local moment = findMoment(editing.id)
  if not voice or voice.key ~= editing.voice or not moment or not ns.Store.scene(editing.sceneId)
      or moment.sceneId ~= editing.sceneId then
    MomentEditor.close()
  end
end

-- Save what was edited and close.
function MomentEditor.save()
  if not editing then return end
  MomentEditor.check()
  if not editing then return end
  local draft, def, id = editing.draft, editing.def, editing.id
  local filters = copy(draft.filters)
  for _, filter in ipairs(def.filters or {}) do
    if filter.kind == "number" then
      local value = tonumber(filters[filter.key]) or filter.default
      if type(value) == "number" then
        if type(filter.min) == "number" and value < filter.min then value = filter.min end
        if type(filter.max) == "number" and value > filter.max then value = filter.max end
        value = math.floor(value)
      end
      filters[filter.key] = value
    end
  end
  local fields = { filters = filters, chance = draft.chance, cooldown = draft.cooldown, pinned = draft.pinned,
                   priority = draft.priority or false, icOnly = draft.icOnly }
  if draft.sceneId and ns.Store.scene(draft.sceneId) then fields.sceneId = draft.sceneId end
  MomentEditor.close()   -- first: the Store's change draws the page again
  ns.Store.updateMoment(id, fields)
end

-- Ask, then delete the moment.
function MomentEditor.remove()
  if not editing then return end
  local id, sentence = editing.id, editing.def.sentence(editing.draft.filters)
  Page.lastConfirm = UI.Confirm(L("MOMENT_DELETE_Q", inert(sentence)), L.DELETE, function()
    if editing and editing.id == id then MomentEditor.close() end
    ns.Store.deleteMoment(id)
  end)
end

-- What the moment would say right now, as edited: nothing is said and nothing is logged.
-- Shows it in the editor and returns the text.
function MomentEditor.runTest()
  if not editing then return nil end
  local draft, ctx = draftMoment(), {}
  if draft.type == "social.gesture" then ctx.gesture = ns.Moments.filterChoice(draft.filters, "kind") end
  local result = ns.Moments.evaluate(draft, ctx, { dryRun = true })
  lastResult = result
  local text
  local scene = ns.Store.scene(editing.draft.sceneId)
  if result.outcome == "said" and scene.script and #scene.script > 0 then
    ns.Slash.testScene(scene, Page.channelLabel, Page.emoteText, ctx)
    text = L.TEST_SCRIPT_SHOWN
  elseif result.reason then text = L("TEST_CONDITION", result.reason)
  elseif result.outcome == "said" then
    -- The line comes as chat will send it, its pipes already doubled: shown as it will read.
    local said = result.text and result.text ~= "" and result.text or nil
    local emote = result.emote and ns.ScenePage.emoteText(tostring(result.emote)) or nil
    if said and emote then text = L("PREVIEW_SAYS_EMOTE", said, emote)
    elseif said then text = L("PREVIEW_SAYS", said)
    elseif emote then text = L("PREVIEW_EMOTE_ONLY", emote)
    else text = L.PREVIEW_NOTHING end
  elseif result.outcome == "disabled" then text = L.MOMENT_TEST_DISABLED
  elseif result.outcome == "noscene" then text = L.MOMENT_TEST_NOSCENE
  else text = L.MOMENT_TEST_NOLINES end
  E.result:setText(text)
  E.result.frame:Show()
  MomentEditor.layout()
  return text
end

ns.Bus.on("store.changed", function() MomentEditor.check() end)
ns.Bus.on("pacing.changed", function() if editing then paintTiming() end end)

ns.MomentEditor = MomentEditor
