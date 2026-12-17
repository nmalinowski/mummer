local _, ns = ...

-- The moment editor: a small window that opens beside a moment's row on the scene page. At its top
-- the moment's sentence, kept up to date as you edit; then a control for each of its type's
-- filters (text: a box; number: a slider, or a box for a wide range; choice: a dropdown; toggle: a
-- check; a spell name: a box that also takes a spell or an item dropped on it), the chance and
-- cooldown (shown greyed with the pacing preset's numbers unless "Use my own timing" is checked or
-- pacing is Custom), "Only in character", the scene it plays (choose another to move it), Test,
-- Delete and Done. Nothing is saved before Done, opening another moment, or scrolling the row out
-- of view; Escape gives up. Lua 5.1 only.
local MomentEditor = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L
local P = ns.ScenePage

local NAME = "MummerMomentEditor"
local WIDTH = 360
local LABEL_W = 120
local COOLDOWN_W = 64
local SLIDER_RANGE = 100      -- a number filter with a wider range than this is typed, not slid
local MAX_TEXT = 255

local E = MomentEditor
local editing                 -- { id, voice, sceneId (when opened), def, draft } while open
local controls = {}           -- "type:key" -> { kind, widget, label, filter, drop }
E.controls = {}               -- the controls of the moment being edited, by filter key
local lastResult

local function script(f, name, fn, label)
  f:SetScript(name, Guard.wrap(fn, label))
end

local function fontSize(object)
  local _, size = object:GetFont()
  return size or 12
end

local inert = P.inert

local function copy(t)
  local out = {}
  for k, v in pairs(t or {}) do out[k] = v end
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

----------------------------------------------------------------------------------------------------
-- What the cursor holds
----------------------------------------------------------------------------------------------------

-- The name of the spell or item on the cursor, or nil (Client.cursorSpellOrItem).
local function cursorName() return ns.Client.cursorSpellOrItem() end

----------------------------------------------------------------------------------------------------
-- The draft
----------------------------------------------------------------------------------------------------

-- Whether the draft differs from the moment as saved (what Done would write).
local function dirty()
  local moment = editing and findMoment(editing.id)
  if not moment then return false end
  local d, saved = editing.draft, moment.filters or {}
  for k, v in pairs(d.filters) do if saved[k] ~= v then return true end end
  for k, v in pairs(saved) do if d.filters[k] ~= v then return true end end
  return d.chance ~= moment.chance or d.cooldown ~= moment.cooldown
    or d.pinned ~= (moment.pinned and true or false) or d.priority ~= moment.priority
    or d.icOnly ~= (moment.icOnly ~= false) or d.sceneId ~= moment.sceneId
end

-- The moment as it would be saved now: a copy, never the saved table.
local function draftMoment()
  local m = findMoment(editing.id) or {}
  local d = editing.draft
  return { id = editing.id, type = m.type, enabled = m.enabled ~= false, sceneId = d.sceneId,
           chance = d.chance, cooldown = d.cooldown, pinned = d.pinned, priority = d.priority,
           icOnly = d.icOnly, filters = copy(d.filters) }
end

local function paintSentence()
  local def = editing.def
  E.sentence:setText(inert(def.sentence(editing.draft.filters)))
end

-- The preset's numbers stand while it overrides the moment; the moment's own once they are its own.
local function paintTiming()
  local d = editing.draft
  local _, preset = ns.When.timing(draftMoment(), editing.def)
  local own = preset == nil   -- pinned, Custom pacing, or a type no preset covers
  local chance, cooldown = d.chance, d.cooldown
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
  local c = controls[cacheKey]
  if c then return c end
  local parent = E.panel.frame
  local key = filter.key
  c = { filter = filter }
  local function set(value)
    if not editing then return end
    editing.draft.filters[key] = value
    changed()
  end
  if filter.kind == "toggle" then
    c.kind = "check"
    c.widget = UI.Check(parent, { label = L[filter.label], onChange = function(v) set(v) end })
  elseif filter.kind == "choice" then
    c.kind = "dropdown"
    local options = {}
    for i, choice in ipairs(filter.choices or {}) do options[i] = { value = choice, text = L["CHOICE_" .. choice] } end
    c.widget = UI.Dropdown(parent, { options = options, width = controlWidth(), onChange = function(v) set(v) end })
  elseif filter.kind == "number" and type(filter.min) == "number" and type(filter.max) == "number"
      and filter.max - filter.min <= SLIDER_RANGE then
    c.kind = "slider"
    c.widget = UI.Slider(parent, { min = filter.min, max = filter.max, step = 1, width = controlWidth(),
      onChange = function(v) set(v) end })
  elseif filter.kind == "number" then
    c.kind = "edit"
    c.widget = UI.Edit(parent, { numeric = true, maxBytes = #tostring(math.floor(filter.max or 999999)) + 1,
      width = controlWidth(), onChange = function(text) set(tonumber(text)) end })
  else
    c.kind = "edit"
    c.widget = UI.Edit(parent, { maxBytes = MAX_TEXT, width = controlWidth(), onChange = function(text) set(text) end })
    if isSpell(filter) then
      c.drop = true
      local edit = c.widget.edit
      local function drop()
        local name = cursorName()
        if not name then return end
        if type(ClearCursor) == "function" then ClearCursor() end
        c.widget:set(name)
        set(name)
      end
      script(edit, "OnReceiveDrag", drop, "MomentEditor.drop")
      edit:HookScript("OnMouseDown", Guard.wrap(function() if cursorName() then drop() end end, "MomentEditor.drop"))
      UI.Tooltip.attach(c.widget.frame, L.MOMENT_SPELL_DROP_TIP)
    end
  end
  if c.kind ~= "check" then
    c.label = UI.Label(parent, { text = L[filter.label], font = "small", color = "muted", wrap = true, width = LABEL_W })
  end
  controls[cacheKey] = c
  return c
end

-- A control put away loses its place too, so nothing works out where it would be.
local function showControl(c, shown)
  c.widget.frame:SetShown(shown)
  if c.label then c.label.frame:SetShown(shown) end
  if not shown then
    c.widget.frame:ClearAllPoints()
    if c.label then c.label.frame:ClearAllPoints() end
  end
end

-- Put a filter's value in its control.
local function fill(c, value)
  local f = c.filter
  if value == nil then value = f.default end
  if c.kind == "check" then c.widget:set(value and true or false)
  elseif c.kind == "dropdown" then c.widget:set(value)
  elseif c.kind == "slider" then c.widget:set(tonumber(value) or f.default or f.min)
  elseif f.kind == "number" then c.widget:set(tostring(math.floor(tonumber(value) or f.default or 0)))
  else c.widget:set(type(value) == "string" and value or "") end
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
  for _, f in ipairs(editing and editing.def.filters or {}) do
    local c = E.controls[f.key]
    if c then
      if c.label then out[#out + 1] = c.label.frame end
      out[#out + 1] = c.widget.frame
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
local function row(label, control, y, height)
  local pad, gap, rowH = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local f = E.panel.frame
  local h = math.max(rowH, height or rowH, label and label.frame:GetHeight() or 0)
  if label then
    label.frame:ClearAllPoints()
    label.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -(y + math.max(0, (rowH - label.frame:GetHeight()) / 2)))
  end
  control:ClearAllPoints()
  control:SetPoint("TOPLEFT", f, "TOPLEFT", pad + (label and LABEL_W + gap or 0), -y)
  return h
end

function MomentEditor.layout()
  if not editing then return end
  local pad, gap, rowH = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local inner = WIDTH - 2 * pad
  local f = E.panel.frame
  E.sentence:setWidth(inner)
  E.sentence.frame:ClearAllPoints()
  E.sentence.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -pad)
  local y = pad + E.sentence.frame:GetHeight() + gap
  E.divider.frame:ClearAllPoints()
  E.divider.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  E.divider.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
  y = y + E.divider.frame:GetHeight() + gap
  for _, filter in ipairs(editing.def.filters or {}) do
    local c = E.controls[filter.key]
    if c then
      if c.label then c.label:setWidth(LABEL_W) end
      y = y + row(c.label, c.widget.frame, y, c.widget.frame:GetHeight()) + gap
    end
  end
  y = y + row(E.chanceLabel, E.chance.frame, y) + gap
  E.cooldownUnit:ClearAllPoints()
  E.cooldownUnit:SetPoint("LEFT", E.cooldown.frame, "RIGHT", 4, 0)
  y = y + row(E.cooldownLabel, E.cooldown.frame, y) + gap
  y = y + row(nil, E.pinned.frame, y) + gap
  y = y + row(E.priorityLabel, E.priority.frame, y) + gap
  y = y + row(nil, E.icOnly.frame, y) + gap
  y = y + row(E.whereLabel, E.where.frame, y) + gap
  y = y + row(E.sceneLabel, E.scene.frame, y) + gap
  if E.result.frame:IsShown() then
    E.result:setWidth(inner)
    E.result.frame:ClearAllPoints()
    E.result.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
    y = y + E.result.frame:GetHeight() + gap
  end
  E.test.frame:ClearAllPoints()
  E.test.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  E.done.frame:ClearAllPoints()
  E.done.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
  E.delete.frame:ClearAllPoints()
  E.delete.frame:SetPoint("TOPRIGHT", E.done.frame, "TOPLEFT", -gap, 0)
  y = y + rowH + pad
  E.frame:SetSize(WIDTH, y)
  MomentEditor.place()
end

-- Hang the editor under its moment's row (above it when there is no room below), kept on the
-- screen.
function MomentEditor.place()
  if not (editing and E.frame) then return end
  local f = E.frame
  local row = ns.When and ns.When.rowFor(editing.id)
  f:ClearAllPoints()
  local w, h = f:GetWidth(), f:GetHeight()
  local ratio = UIParent:GetEffectiveScale() / f:GetEffectiveScale()
  local sw, sh = UIParent:GetWidth() * ratio, UIParent:GetHeight() * ratio
  local rl, rb, rt = row and row:GetLeft(), row and row:GetBottom(), row and row:GetTop()
  if not (rl and rb and rt) then
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    return
  end
  -- The row's corners in the editor's own units (the row may sit under another scale).
  local k = row:GetEffectiveScale() / f:GetEffectiveScale()
  rl, rb, rt = rl * k, rb * k, rt * k
  local x, top = rl + 16, rb - 2
  if top - h < 0 then top = rt + h + 2 end   -- no room below: above the row
  if top > sh then top = sh end
  if top - h < 0 then top = h end
  if x + w > sw then x = sw - w end
  if x < 0 then x = 0 end
  f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, top)
end

-- The page scrolled: once the moment's row is wholly out of the page's view the editor closes,
-- keeping what was edited (as Done); else it follows the row.
function MomentEditor.scrolled()
  if not editing then return end
  local row = ns.When and ns.When.rowFor(editing.id)
  local view = P.scroll
  if row and view then
    local top, bottom = row:GetTop(), row:GetBottom()
    local vtop, vbottom = view:GetTop(), view:GetBottom()
    if top and bottom and vtop and vbottom and (bottom >= vtop or top <= vbottom) then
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
  for i, v in ipairs({ "auto", "urgent", "normal", "ambient" }) do out[i] = { value = v, text = L["PRIORITY_" .. v] } end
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
  local p = panel.frame
  E.sentence = UI.Label(p, { wrap = true })
  E.divider = UI.Divider(p)
  E.chanceLabel = UI.Label(p, { text = L.MOMENT_CHANCE, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.chance = UI.Slider(p, { min = 0, max = 100, step = 1, format = L.MOMENT_CHANCE_FORMAT, width = controlWidth(),
    onChange = function(v) if editing then editing.draft.chance = v end end })
  E.cooldownLabel = UI.Label(p, { text = L.MOMENT_COOLDOWN, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.cooldown = UI.Edit(p, { numeric = true, maxBytes = 4, width = COOLDOWN_W, onChange = function(text)
    if editing then editing.draft.cooldown = tonumber(text) or 0 end
  end })
  UI.Tooltip.attach(E.cooldown.frame, L.MOMENT_COOLDOWN_TIP)
  E.cooldownUnit = p:CreateFontString(nil, "OVERLAY")
  E.cooldownUnit:SetWordWrap(false)
  UI.font(E.cooldownUnit, "body")
  E.cooldownUnit:SetText(L.COOLDOWN_UNIT)
  E.pinned = UI.Check(p, { label = L.MOMENT_PINNED, tooltip = pinnedTip, onChange = function(v)
    if not editing then return end
    editing.draft.pinned = v
    paintTiming()
  end })
  E.icOnly = UI.Check(p, { label = L.MOMENT_IC_ONLY, tooltip = L.MOMENT_IC_ONLY_TIP, onChange = function(v)
    if editing then editing.draft.icOnly = v end
  end })
  E.whereLabel = UI.Label(p, { text = L.MOMENT_WHERE, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.where = UI.Dropdown(p, { width = controlWidth(), tooltip = L.MOMENT_WHERE_TIP, options = function()
    local out = {}
    for i, value in ipairs(ns.Moments.WHERE) do out[i] = { value = value, text = L["MOMENT_WHERE_" .. value:upper()] } end
    return out
  end, onChange = function(v)
    if not editing then return end
    editing.draft.filters.where = v ~= "any" and v or nil
    paintSentence()
  end })
  E.priorityLabel = UI.Label(p, { text = L.MOMENT_PRIORITY, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.priority = UI.Dropdown(p, { width = controlWidth(), tooltip = L.MOMENT_PRIORITY_TIP, options = priorityOptions,
    onChange = function(v)
    if editing then editing.draft.priority = v == "auto" and nil or v end
  end })
  E.sceneLabel = UI.Label(p, { text = L.MOMENT_SCENE, font = "small", color = "muted", wrap = true, width = LABEL_W })
  E.scene = UI.Dropdown(p, { width = controlWidth(), tooltip = L.MOMENT_SCENE_TIP, options = function()
    local out = {}
    for i, s in ipairs(ns.Store.voice().scenes) do out[i] = { value = s.id, text = inert(s.name) } end
    return out
  end, onChange = function(v) if editing then editing.draft.sceneId = v end end })
  E.result = UI.Label(p, { color = "muted", wrap = true })
  E.result.frame:Hide()
  E.test = UI.Button(p, { text = L.MOMENT_TEST, kind = "plain", tooltip = L.MOMENT_TEST_TIP,
    onClick = function() MomentEditor.runTest() end })
  E.delete = UI.Button(p, { text = L.DELETE, kind = "danger", tooltip = L.MOMENT_DELETE_TIP,
    onClick = function() MomentEditor.remove() end })
  E.done = UI.Button(p, { text = L.MOMENT_DONE, kind = "primary", onClick = function() MomentEditor.save() end })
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
  if row and ns.When.part then P.reveal(ns.When.part, row.top or 0, row:GetHeight()) end
  editing = {
    id = moment.id, voice = ns.Store.voice().key, sceneId = moment.sceneId, def = def,
    draft = { filters = copy(moment.filters), chance = moment.chance, cooldown = moment.cooldown,
              pinned = moment.pinned and true or false, priority = moment.priority,
              icOnly = moment.icOnly ~= false, sceneId = moment.sceneId },
  }
  lastResult = nil
  for _, c in pairs(controls) do showControl(c, false) end
  E.controls = {}
  for _, filter in ipairs(def.filters or {}) do
    local c = controlFor(def, filter)
    E.controls[filter.key] = c
    fill(c, editing.draft.filters[filter.key])
    showControl(c, true)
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
  local d, def, id = editing.draft, editing.def, editing.id
  local filters = copy(d.filters)
  for _, f in ipairs(def.filters or {}) do
    if f.kind == "number" then
      local n = tonumber(filters[f.key]) or f.default
      if type(n) == "number" then
        if type(f.min) == "number" and n < f.min then n = f.min end
        if type(f.max) == "number" and n > f.max then n = f.max end
        n = math.floor(n)
      end
      filters[f.key] = n
    end
  end
  local fields = { filters = filters, chance = d.chance, cooldown = d.cooldown, pinned = d.pinned,
                   priority = d.priority or false, icOnly = d.icOnly }
  if d.sceneId and ns.Store.scene(d.sceneId) then fields.sceneId = d.sceneId end
  MomentEditor.close()   -- first: the Store's change draws the page again
  ns.Store.updateMoment(id, fields)
end

-- Ask, then delete the moment.
function MomentEditor.remove()
  if not editing then return end
  local id, sentence = editing.id, editing.def.sentence(editing.draft.filters)
  P.lastConfirm = UI.Confirm(L("MOMENT_DELETE_Q", inert(sentence)), L.DELETE, function()
    if editing and editing.id == id then MomentEditor.close() end
    ns.Store.deleteMoment(id)
  end)
end

-- What the moment would say right now, as edited: nothing is said and nothing is logged.
-- Shows it in the editor and returns the text.
function MomentEditor.runTest()
  if not editing then return nil end
  local result = ns.Moments.evaluate(draftMoment(), {}, { dryRun = true })
  lastResult = result
  local text
  if result.outcome == "said" then
    local said = result.text and result.text ~= "" and inert(result.text) or nil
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
