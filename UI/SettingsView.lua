local _, ns = ...

-- The Settings view: one page that scrolls, in groups under headings. How often I speak (the
-- pacing presets and what the active one means for each kind of moment, Mute all), In character
-- (the switch, the roleplay addon's profiles and the voice each is linked to), Voices (use, rename,
-- duplicate, delete, a new one, the voice's own words, the class scenes), Speaking outdoors (lines
-- from moments wait for a key press or click: how long, the Speak key), Look (theme, window size, wheel size, minimap button),
-- Share (export, import), Troubleshooting (debug messages, the blocked-action report) and About. Built on the window's first use of the view; everything is
-- read from the saved data each time it is drawn and changed only through the Store and friends.
-- Window.open("settings", name) scrolls to the group of that name. Lua 5.1 only.
local Settings = {}
local S = Settings
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2      -- the thin bar on the right that shows where the page is scrolled
local WHEEL_ROWS = 3
local THUMB_MIN = 16
local OPTION_MIN_W = 120         -- a pacing option is never narrower; four in a row need four times it
local CELL_MIN_W = 280           -- a cell of the pacing table; two in a row need twice it
local DROP_W = 170
local WIDGET_W = 180             -- the theme dropdown and the sliders
local WORD_W = 160
local NAME_MIN_W = 100           -- a voice's name keeps at least this beside its buttons
local MAX_WORD = 32
local FAMILIES = { "spell", "combat", "gather", "place", "target", "social", "alarm", "routine", "milestone" }

S.groups, S.order = {}, {}
local wanted          -- the group to bring to the top once the page is laid out
local renaming        -- the key of the voice being renamed
local pendingScale    -- a window size dragged to, put in force when the drag ends

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function fontSize(object)
  local _, size = object:GetFont()
  return size or 12
end

local function inert(s) return ns.ScenePage.inert(s) end

----------------------------------------------------------------------------------------------------
-- Groups and placing
----------------------------------------------------------------------------------------------------

local function addGroup(name, text)
  local g = { name = name, items = {} }
  g.frame = CreateFrame("Frame", nil, S.body)
  g.heading = UI.Label(g.frame, { text = text, font = "head", color = "accent" })
  S.groups[name] = g
  S.order[#S.order + 1] = name
  return g
end

-- Put a frame, texture or font string of g at x, y (down from its top), and count it as a part.
local function put(g, region, x, y)
  region:ClearAllPoints()
  region:SetPoint("TOPLEFT", g.frame, "TOPLEFT", x, -y)
  g.items[#g.items + 1] = region
end

-- Start laying out g: the heading at the top. Returns the y under it.
local function start(g)
  g.items = {}
  put(g, g.heading.frame, 0, 0)
  return g.heading.frame:GetHeight() + Theme.metric("gap")
end

-- A wrapping label across width at y. Returns the y under it.
local function para(g, label, width, y)
  label:setWidth(width)
  label.frame:Show()
  put(g, label.frame, 0, y)
  return y + label.frame:GetHeight() + Theme.metric("gap")
end

-- A caption on the left and a widget of its own width on the right of one row. Returns the y under.
local function pair(g, caption, widgetFrame, width, y)
  local gap = Theme.metric("gap")
  local ww = widgetFrame:GetWidth()
  local cw = width - ww - gap
  if cw < NAME_MIN_W then   -- no room beside it: the caption above, the widget under
    y = para(g, caption, width, y)
    put(g, widgetFrame, 0, y)
    return y + widgetFrame:GetHeight() + gap
  end
  caption:setWidth(cw)
  local h = math.max(caption.frame:GetHeight(), widgetFrame:GetHeight())
  put(g, caption.frame, 0, y + (h - caption.frame:GetHeight()) / 2)
  put(g, widgetFrame, width - ww, y + (h - widgetFrame:GetHeight()) / 2)
  return y + h + gap
end

local function line(g, frame, y)
  frame:Show()
  put(g, frame, 0, y)
  return y + frame:GetHeight() + Theme.metric("gap")
end

----------------------------------------------------------------------------------------------------
-- How often I speak
----------------------------------------------------------------------------------------------------

local function paintOption(b)
  b.border:setColors(b.selected and "accent" or (b.hover and "accent" or "line"), b.selected and "sel" or "page")
  b.title:SetTextColor(Theme.color(b.selected and "selInk" or "ink"))
  b.desc:SetTextColor(Theme.color(b.selected and "selInk" or "muted"))
end

local function newOption(parent, name)
  local b = CreateFrame("Button", nil, parent)
  b.name, b.selected, b.hover = name, false, false
  b.border = UI.border(b, "line", "page", nil, 1)
  b.title = b:CreateFontString(nil, "OVERLAY")
  b.title:SetWordWrap(false)
  b.title:SetJustifyH("LEFT")
  b.desc = b:CreateFontString(nil, "OVERLAY")
  b.desc:SetWordWrap(true)
  b.desc:SetJustifyH("LEFT")
  b.desc:SetJustifyV("TOP")
  UI.font(b.title, "body"); UI.font(b.desc, "small")
  script(b, "OnClick", function() ns.Pacing.set(name) end, "Settings.pacing")
  script(b, "OnEnter", function() b.hover = true; paintOption(b) end, "Settings.optionEnter")
  script(b, "OnLeave", function() b.hover = false; paintOption(b) end, "Settings.optionLeave")
  return b
end

-- Size an option to colW: its name, and its line of description wrapped. Returns its height.
local function sizeOption(b, colW)
  local gap = Theme.metric("gap")
  UI.font(b.title, "body"); UI.font(b.desc, "small")
  b.title:SetText(L["PACING_NAME_" .. b.name])
  b.desc:SetText(L["PACING_DESC_" .. b.name])
  local inner = math.max(1, colW - 2 * gap)
  b.title:ClearAllPoints()
  b.title:SetPoint("TOPLEFT", b, "TOPLEFT", gap, -gap)
  b.title:SetWidth(inner)
  local th = fontSize(b.title)
  b.desc:ClearAllPoints()
  b.desc:SetPoint("TOPLEFT", b, "TOPLEFT", gap, -(gap + th + 3))
  b.desc:SetWidth(inner)
  local dh = b.desc:GetStringHeight() or fontSize(b.desc)
  b.desc:SetHeight(dh)
  paintOption(b)
  return gap + th + 3 + dh + gap
end

local function cellText(cell)
  if cell.cooldown == 0 then return L("PACING_CELL_ALWAYS", cell.chance) end
  local text = L("PACING_CELL", cell.chance, cell.cooldown)
  if cell.everyDistrict then text = L("PACING_CELL_DISTRICT", text) end
  return text
end

local function buildPacing()
  local g = addGroup("pacing", L.SETTINGS_PACING)
  local P = { options = {}, cells = {} }
  S.pacing = P
  for _, name in ipairs(ns.Pacing.names) do P.options[name] = newOption(g.frame, name) end
  P.note = UI.Label(g.frame, { color = "muted", wrap = true })
  -- The player's own chatter rate, under Custom only: the presets carry theirs (the budget cell).
  P.globalCaption = UI.Label(g.frame, { text = L.SETTINGS_GLOBAL_CHANCE, wrap = true })
  P.globalSlider = UI.Slider(g.frame, { min = 0, max = 100, step = 1, format = "%d%%", width = WIDGET_W,
    value = ns.Store.settings().globalChance, onChange = function(value) ns.Pacing.setGlobalChance(value) end })
  P.globalWhy = UI.Label(g.frame, { text = L.PACING_GLOBAL_WHY, color = "muted", wrap = true })
  local function cell()
    local c = {}
    c.name = g.frame:CreateFontString(nil, "OVERLAY")
    c.name:SetWordWrap(false)
    c.name:SetJustifyH("LEFT")
    UI.font(c.name, "body")
    c.value = g.frame:CreateFontString(nil, "OVERLAY")
    c.value:SetWordWrap(false)
    c.value:SetJustifyH("RIGHT")
    UI.font(c.value, "body")
    return c
  end
  for _, family in ipairs(FAMILIES) do P.cells[family] = cell() end
  P.cells.global = cell()   -- the overall chance, after the families
  P.mute = UI.Check(g.frame, { label = L.SETTINGS_MUTE, tooltip = L.SETTINGS_MUTE_TIP,
    onChange = function(value) ns.Store.setMuted(value) end })

  function g.refresh()
    local current = ns.Pacing.current()
    for name, b in pairs(P.options) do b.selected = name == current; paintOption(b) end
    local row = ns.Pacing.presets[current]
    for _, family in ipairs(FAMILIES) do
      local c = P.cells[family]
      c.name:SetText(L["FAMILY_" .. family])
      c.value:SetText(row and row[family] and cellText(row[family]) or "")
      c.name:SetShown(row ~= nil); c.value:SetShown(row ~= nil)
    end
    P.cells.global.name:SetText(L.FAMILY_global)
    P.cells.global.value:SetText(string.format("%.1f/min", ns.Pacing.earnRate() * 60))
    P.cells.global.name:SetShown(row ~= nil); P.cells.global.value:SetShown(row ~= nil)
    P.note:setText(row and L("PACING_TABLE", L["PACING_NAME_" .. current]) or L.PACING_TABLE_CUSTOM)
    local custom = current == "custom"
    if not P.globalSlider.dragging then P.globalSlider:set(ns.Store.settings().globalChance) end
    P.globalCaption.frame:SetShown(custom); P.globalSlider.frame:SetShown(custom); P.globalWhy.frame:SetShown(custom)
    P.mute:set(ns.Store.settings().muted)
  end

  function g.layout(width)
    local gap = Theme.metric("gap")
    local y = start(g)
    local cols = width >= 4 * OPTION_MIN_W + 3 * gap and 4 or 2
    local colW = (width - (cols - 1) * gap) / cols
    local heights = {}
    for i, name in ipairs(ns.Pacing.names) do heights[i] = sizeOption(P.options[name], colW) end
    local n = #ns.Pacing.names
    for first = 1, n, cols do
      local rowH = 0
      for i = first, math.min(n, first + cols - 1) do rowH = math.max(rowH, heights[i]) end
      for i = first, math.min(n, first + cols - 1) do
        local b = P.options[ns.Pacing.names[i]]
        b:SetSize(colW, rowH)
        put(g, b, (i - first) * (colW + gap), y)
      end
      y = y + rowH + gap
    end
    y = para(g, P.note, width, y)
    if ns.Pacing.presets[ns.Pacing.current()] then
      local ccols = width >= 2 * CELL_MIN_W + gap and 2 or 1
      local cellW = (width - (ccols - 1) * gap) / ccols
      local nameW = math.floor(cellW * 0.4)
      local lineH = 0
      local total = #FAMILIES + 1   -- the families and the overall chance
      for i = 1, total do
        local family = i <= #FAMILIES and FAMILIES[i] or "global"
        local c = P.cells[family]
        UI.font(c.name, "body"); UI.font(c.value, "body")
        c.name:SetTextColor(Theme.color("ink")); c.value:SetTextColor(Theme.color("muted"))
        lineH = math.max(lineH, fontSize(c.name) + 4)
        local col, rowI = (i - 1) % ccols, math.floor((i - 1) / ccols)
        local x, cy = col * (cellW + gap), y + rowI * lineH
        c.name:SetWidth(nameW)
        c.value:SetWidth(cellW - nameW - gap)
        put(g, c.name, x, cy)
        put(g, c.value, x + nameW + gap, cy)
      end
      y = y + math.ceil(total / ccols) * lineH + gap
    else
      P.globalSlider.width = math.min(WIDGET_W, width); P.globalSlider:paint()
      y = pair(g, P.globalCaption, P.globalSlider.frame, width, y)
      y = para(g, P.globalWhy, width, y)
    end
    y = line(g, P.mute.frame, y)
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- In character
----------------------------------------------------------------------------------------------------

local function voiceOptions()
  local out = { { value = false, text = L.SETTINGS_NOT_LINKED } }
  for _, voice in ipairs(ns.Store.voices()) do out[#out + 1] = { value = voice.key, text = inert(voice.name) } end
  return out
end

-- The roleplay integration in use, and which it is ("trp3", "kinship" or "mrp"), in the order they
-- are followed: Total RP 3 when present, else Kinship, else MyRolePlay, else nil.
local function rpIntegration()
  if ns.TotalRP3 and ns.TotalRP3.present() then return ns.TotalRP3, "trp3" end
  if ns.Kinship and ns.Kinship.present() then return ns.Kinship, "kinship" end
  if ns.MyRolePlay and ns.MyRolePlay.present() then return ns.MyRolePlay, "mrp" end
  return nil, nil
end

-- Link (or with false unlink) a profile. The profile in use in the roleplay addon linked to a voice
-- brings that voice in, as choosing the profile there would, and lets paused moments speak again.
local function linkProfile(profile, key)
  if key then
    ns.Store.linkProfile(key, profile)
    if profile == ns.Persona.myProfile() then
      if ns.Store.voice().key ~= key then ns.Store.useVoice(key) end
      if ns.Moments.paused() then ns.Moments.setPaused(false); S.refresh(); ns.Sidebar.refresh() end
    end
  else
    ns.Store.unlinkProfile(profile)
  end
end

local function profileRow(g, i)
  local I = S.ic
  local row = I.pool[i]
  if row then return row end
  row = { frame = CreateFrame("Frame", nil, g.frame) }
  row.nameText = row.frame:CreateFontString(nil, "OVERLAY")
  row.nameText:SetWordWrap(false)
  row.nameText:SetJustifyH("LEFT")
  UI.font(row.nameText, "body")
  row.dropdown = UI.Dropdown(row.frame, { width = DROP_W, options = voiceOptions, onChange = function(value)
    if row.profile then linkProfile(row.profile, value) end
  end })
  I.pool[i] = row
  return row
end

local function buildInCharacter()
  local g = addGroup("incharacter", L.SETTINGS_INCHARACTER)
  local I = { pool = {}, profiles = {} }
  S.ic = I
  I.check = UI.Check(g.frame, { label = L.SETTINGS_IC, tooltip = L.SETTINGS_IC_TIP,
    onChange = function(value) ns.Persona.setManual(not value) end })
  I.paused = UI.Label(g.frame, { color = "danger", wrap = true })
  I.carryOn = UI.Button(g.frame, { text = L.SETTINGS_CARRY_ON, kind = "plain", tooltip = L.SETTINGS_CARRY_ON_TIP,
    onClick = function()
      ns.Moments.setPaused(false)
      S.refresh()
      ns.Sidebar.refresh()
    end })
  I.intro = UI.Label(g.frame, { text = L.SETTINGS_MRP_PROFILES, color = "muted", wrap = true })
  I.optional = UI.Label(g.frame, { text = L.SETTINGS_MRP_OPTIONAL, color = "muted", wrap = true })

  function g.refresh()
    I.check:set(ns.Persona.isIC())
    local paused = ns.Moments.paused()
    I.paused.frame:SetShown(paused); I.carryOn.frame:SetShown(paused)
    if paused then I.paused:setText(L("SETTINGS_PAUSED", inert(ns.Persona.myProfile() or ""))) end
    local rp, kind = rpIntegration()
    local present = rp ~= nil
    I.intro.frame:SetShown(present); I.optional.frame:SetShown(not present)
    if present then
      I.intro:setText(kind == "trp3" and L.SETTINGS_TRP3_PROFILES
        or kind == "kinship" and L.SETTINGS_KINSHIP_PROFILES or L.SETTINGS_MRP_PROFILES)
    end
    I.profiles = {}
    local names = present and rp.profiles() or {}
    local selected = present and ns.Persona.myProfile() or nil
    for i, name in ipairs(names) do
      local row = profileRow(g, i)
      row.profile = name
      row.nameText:SetText(name == selected and L("SETTINGS_MRP_SELECTED", inert(name)) or inert(name))
      row.dropdown:set(ns.Store.voiceForProfile(name) or false)
      row.frame:Show()
      I.profiles[i] = row
    end
    for i = #names + 1, #I.pool do I.pool[i].frame:Hide(); I.pool[i].profile = nil end
  end

  function g.layout(width)
    local gap, rowH = Theme.metric("gap"), Theme.metric("row")
    local y = start(g)
    y = line(g, I.check.frame, y)
    if I.paused.frame:IsShown() then
      y = para(g, I.paused, width, y)
      y = line(g, I.carryOn.frame, y)
    end
    if I.intro.frame:IsShown() then
      y = para(g, I.intro, width, y)
      for _, row in ipairs(I.profiles) do
        UI.font(row.nameText, "body")
        row.nameText:SetTextColor(Theme.color("ink"))
        local dw = math.min(DROP_W, width)
        row.dropdown.width = dw
        row.dropdown:paint()
        local nameW = math.max(1, width - dw - gap)
        row.frame:SetSize(width, rowH)
        row.nameText:ClearAllPoints()
        row.nameText:SetPoint("LEFT", row.frame, "LEFT", 0, 0)
        row.nameText:SetWidth(nameW)
        row.dropdown.frame:ClearAllPoints()
        row.dropdown.frame:SetPoint("RIGHT", row.frame, "RIGHT", 0, 0)
        y = line(g, row.frame, y)
      end
    else
      y = para(g, I.optional, width, y)
    end
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- Voices
----------------------------------------------------------------------------------------------------

local function showError(text)
  local V = S.voices
  V.error:setText(text or "")
  V.error.frame:SetShown(text ~= nil and text ~= "")
  S.layout()
end

local function focusRename()
  for _, row in ipairs(S.voices.rows) do
    if row.frame:IsShown() and row.voiceKey == renaming then
      S.reveal(row.frame)
      row.edit:focus()
      row.edit.edit:HighlightText()
      return
    end
  end
end

local function startRename(key)
  renaming = key
  showError(nil)
  S.refresh()
  focusRename()
end

local function voiceRow(g, i)
  local V = S.voices
  local row = V.rows[i]
  if row then return row end
  row = { frame = CreateFrame("Frame", nil, g.frame) }
  row.nameText = row.frame:CreateFontString(nil, "OVERLAY")
  row.nameText:SetWordWrap(false)
  row.nameText:SetJustifyH("LEFT")
  UI.font(row.nameText, "body")
  row.edit = UI.Edit(row.frame, { maxBytes = 48,
    onEnter = function(text)
      local key = row.voiceKey
      local ok, err = ns.Store.renameVoice(key, text)
      if ok then
        renaming = nil
        showError(nil)
        S.refresh()
      else
        showError(err)
        row.edit:focus()
      end
    end,
    onEscape = function()
      renaming = nil
      showError(nil)
      S.refresh()
    end })
  row.edit.frame:Hide()
  row.use = UI.Button(row.frame, { text = L.VOICE_USE, kind = "plain", tooltip = L.VOICE_USE_TIP, onClick = function()
    showError(nil)
    ns.Store.useVoice(row.voiceKey)
  end })
  row.rename = UI.Button(row.frame, { text = L.VOICE_RENAME, kind = "plain", onClick = function()
    startRename(row.voiceKey)
  end })
  row.duplicate = UI.Button(row.frame, { text = L.VOICE_DUPLICATE, kind = "plain", tooltip = L.VOICE_DUPLICATE_TIP,
    onClick = function()
      showError(nil)
      local _, err = ns.Store.duplicateVoice(row.voiceKey)
      if err then showError(err) end
    end })
  row.delete = UI.Button(row.frame, { text = L.VOICE_DELETE, kind = "danger", onClick = function()
    local key, name = row.voiceKey, row.voiceName
    if key == ns.Store.voice().key then
      -- The Store refuses the voice in use: ask it rather than a question it would refuse.
      local ok, err = ns.Store.deleteVoice(key)
      if not ok then showError(err) end
      return
    end
    showError(nil)
    S.lastConfirm = UI.Confirm(L("VOICE_DELETE_Q", inert(name)), L.DELETE, function()
      local ok, err = ns.Store.deleteVoice(key)
      if not ok then showError(err) end
    end)
  end })
  row.buttons = { row.use, row.rename, row.duplicate, row.delete }
  V.rows[i] = row
  return row
end

-- Save one of the active voice's words from its box; a refused word puts back the one kept. A word
-- typed for a voice no longer in use (the roleplay addon switched it meanwhile) is dropped: it is saved to
-- neither voice, and the box shows the word of the voice in use, which further typing is for.
local function saveWord(edit, field)
  local voice = ns.Store.voice()
  if edit.voiceKey and edit.voiceKey ~= voice.key then
    edit.voiceKey = edit.edit:HasFocus() and voice.key or nil
    edit:set(voice[field])
    return
  end
  local text = edit:get()
  if text == voice[field] then return end
  local ok = ns.Store.updateVoice(voice.key, { [field] = text })
  if not ok then edit:set(voice[field]) end
end

local function wordEdit(g, field, tip)
  local edit
  edit = UI.Edit(g.frame, { width = WORD_W, maxBytes = MAX_WORD, onEnter = function() saveWord(edit, field) end })
  -- The voice the word is typed for: the one in use when the box took the keyboard.
  edit.edit:HookScript("OnEditFocusGained", Guard.wrap(function() edit.voiceKey = ns.Store.voice().key end, "Settings.word"))
  edit.edit:HookScript("OnEditFocusLost", Guard.wrap(function()
    saveWord(edit, field)
    edit.voiceKey = nil
  end, "Settings.word"))
  UI.Tooltip.attach(edit.frame, tip)
  return edit
end

local function classesShown()
  return ns.Premades ~= nil and ns.Premades.classAvailable() and true or false
end

local function buildVoices()
  local g = addGroup("voices", L.SETTINGS_VOICES)
  local V = { rows = {} }
  S.voices = V
  V.error = UI.Label(g.frame, { color = "danger", wrap = true })
  V.error.frame:Hide()
  V.add = UI.Button(g.frame, { text = L.VOICE_ADD, kind = "plain", onClick = function()
    local voice = ns.Store.newVoice(L.VOICE_NEW_NAME)
    startRename(voice.key)
  end })
  V.words = UI.Label(g.frame, { color = "muted", wrap = true })
  V.fallbackCaption = UI.Label(g.frame, { text = L.SETTINGS_FALLBACK, wrap = true })
  V.fallback = wordEdit(g, "fallbackTarget", L.SETTINGS_FALLBACK_TIP)
  V.honorificCaption = UI.Label(g.frame, { text = L.SETTINGS_HONORIFIC, wrap = true })
  V.honorific = wordEdit(g, "neutralHonorific", L.SETTINGS_HONORIFIC_TIP)
  V.dialectCaption = UI.Label(g.frame, { text = L.SETTINGS_DIALECT, wrap = true })
  V.dialect = UI.Dropdown(g.frame, { width = WIDGET_W, options = function()
    local out = {}
    local voice = ns.Store.voice()
    for _, d in ipairs(ns.Dialect.list(voice and voice.dialectCustomName)) do out[#out + 1] = { value = d.name, text = d.label } end
    return out
  end, onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { dialect = value }) end })
  UI.Tooltip.attach(V.dialect.frame, L.SETTINGS_DIALECT_TIP)
  V.dialectCustomNameCaption = UI.Label(g.frame, { text = L.SETTINGS_DIALECT_CUSTOM_NAME, wrap = true })
  V.dialectCustomName = UI.Edit(g.frame, { width = WORD_W, maxBytes = 32,
    onEnter = function() ns.Store.updateVoice(ns.Store.voice().key, { dialectCustomName = V.dialectCustomName:get() }) end })
  UI.Tooltip.attach(V.dialectCustomName.frame, L.SETTINGS_DIALECT_CUSTOM_NAME_TIP)
  -- The builder: the player's own dialect as rows of rules, each saved as it is typed, with a live
  -- preview. Word rules replace whole words or phrases; sound rules replace letter patterns in the
  -- words that are left. Both are applied on top of whichever dialect is chosen.
  V.ruleRows = { words = {}, sounds = {} }
  local commit, updatePreview, ruleList, syncRows   -- used by the rows below, defined under them
  V.wordsCaption = UI.Label(g.frame, { text = L.SETTINGS_DIALECT_WORDS, wrap = true })
  V.wordsTip = UI.Label(g.frame, { text = L.SETTINGS_DIALECT_WORDS_TIP, color = "muted", wrap = true })
  V.soundsCaption = UI.Label(g.frame, { text = L.SETTINGS_DIALECT_SOUNDS, wrap = true })
  V.soundsTip = UI.Label(g.frame, { text = L.SETTINGS_DIALECT_SOUNDS_TIP, color = "muted", wrap = true })

  ruleList = function(kind)
    local out = {}
    for _, row in ipairs(V.ruleRows[kind]) do
      if row.frame:IsShown() then
        -- A blank row is kept: it is a row waiting to be typed into, and dropping it would make
        -- "+ Add" do nothing.
        out[#out + 1] = { from = row.from:get(), to = row.to:get() }
      end
    end
    return out
  end

  local function makeRow(kind)
    local row = {}
    row.frame = CreateFrame("Frame", nil, g.frame)
    row.from = UI.Edit(row.frame, { width = 120, maxBytes = 40, placeholder = L.SETTINGS_DIALECT_FROM,
      onChange = function() commit(kind) end })
    row.to = UI.Edit(row.frame, { width = 120, maxBytes = 80, placeholder = L.SETTINGS_DIALECT_TO,
      onChange = function() commit(kind) end })
    row.del = UI.IconButton(row.frame, { glyph = "x", color = "muted", tooltip = L.SETTINGS_DIALECT_REMOVE,
      onClick = function()
        local rows = V.ruleRows[kind]
        for i, other in ipairs(rows) do
          if other == row then table.remove(rows, i) break end
        end
        row.frame:Hide()
        commit(kind)
        S.refresh()
      end })
    return row
  end

  syncRows = function(kind, rules)
    local rows = V.ruleRows[kind]
    for i, rule in ipairs(rules) do
      local row = rows[i]
      if not row then row = makeRow(kind); rows[i] = row end
      row.frame:Show()
      if not row.from.edit:HasFocus() then row.from:set(rule.from or "") end
      if not row.to.edit:HasFocus() then row.to:set(rule.to or "") end
    end
    for i = #rules + 1, #rows do rows[i].frame:Hide() end
  end

  V.previewCaption = UI.Label(g.frame, { text = L.SETTINGS_DIALECT_PREVIEW, wrap = true })
  V.previewIn = UI.Edit(g.frame, { width = WORD_W, maxBytes = 255,
    placeholder = L.SETTINGS_DIALECT_PREVIEW_SAMPLE, onChange = function() updatePreview() end })
  UI.Tooltip.attach(V.previewIn.frame, L.SETTINGS_DIALECT_PREVIEW_TIP)
  V.previewOut = UI.Label(g.frame, { color = "muted", wrap = true })

  updatePreview = function()
    if not V.previewOut then return end
    local sample = V.previewIn:get()
    if sample == "" then sample = L.SETTINGS_DIALECT_PREVIEW_SAMPLE end
    V.previewOut:setText(ns.Dialect.apply(sample, "custom", "", 100, ruleList("words"), ruleList("sounds")))
  end

  commit = function(kind)
    local voice = ns.Store.voice()
    if not voice then return end
    local list = ruleList(kind)
    local fields = kind == "words" and { dialectWords = list } or { dialectSounds = list }
    local function hasContent()
      for _, rule in ipairs(list) do
        if rule.from ~= "" or rule.to ~= "" then return true end
      end
      return false
    end
    -- Building a dialect makes it usable and makes it appear in the Speech dialect list: the first
    -- real row names it, and chooses it if nothing else is chosen.
    if hasContent() and voice.dialectCustomName == "" then
      fields.dialectCustomName = L.SETTINGS_DIALECT_DEFAULT_NAME
    end
    ns.Store.updateVoice(voice.key, fields)
    local now = ns.Store.voice()
    if now and hasContent() and now.dialect == "none" then
      ns.Store.updateVoice(now.key, { dialect = "custom" })
    end
    updatePreview()
  end

  local function addRow(kind)
    commit(kind)   -- save the row being typed before adding another
    local voice = ns.Store.voice()
    local rules = ruleList(kind)
    rules[#rules + 1] = { from = "", to = "" }
    ns.Store.updateVoice(voice.key, kind == "words" and { dialectWords = rules } or { dialectSounds = rules })
    S.refresh()
    local row = V.ruleRows[kind][#rules]
    if row then row.from:focus() end
  end
  V.addWord = UI.Button(g.frame, { text = L.SETTINGS_DIALECT_ADD_WORD, kind = "plain",
    onClick = function() addRow("words") end })
  V.addSound = UI.Button(g.frame, { text = L.SETTINGS_DIALECT_ADD_SOUND, kind = "plain",
    onClick = function() addRow("sounds") end })
  V.dialectAccept = UI.Check(g.frame, { label = L.SETTINGS_DIALECT_ACCEPT, tooltip = L.SETTINGS_DIALECT_ACCEPT_TIP,
    onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { dialectAccept = value }) end })
  V.dialectLive = UI.Check(g.frame, { label = L.SETTINGS_DIALECT_LIVE, tooltip = L.SETTINGS_DIALECT_LIVE_TIP,
    onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { dialectLive = value }) end })
  V.dialectStrengthCaption = UI.Label(g.frame, { text = L.SETTINGS_DIALECT_STRENGTH, wrap = true })
  local startVoice = ns.Store.voice()
  V.dialectStrength = UI.Slider(g.frame, { min = 0, max = 100, step = 5, format = "%d%%", width = WIDGET_W,
    value = (startVoice and startVoice.dialectStrength) or 100, tooltip = L.SETTINGS_DIALECT_STRENGTH_TIP,
    onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { dialectStrength = value }) end })
  V.dialectChecks = {}
  for _, entry in ipairs({
    { "say", L.SETTINGS_DIALECT_CH_SAY }, { "emote", L.SETTINGS_DIALECT_CH_EMOTE },
    { "group", L.SETTINGS_DIALECT_CH_GROUP }, { "guild", L.SETTINGS_DIALECT_CH_GUILD },
    { "whisper", L.SETTINGS_DIALECT_CH_WHISPER },
  }) do
    local key = entry[1]
    V.dialectChecks[key] = UI.Check(g.frame, { label = entry[2], onChange = function(value)
      local voice = ns.Store.voice()
      local channels = {}
      for k, v in pairs(voice.dialectChannels or {}) do channels[k] = v end
      channels[key] = value
      ns.Store.updateVoice(voice.key, { dialectChannels = channels })
    end })
  end
  V.classes = UI.Check(g.frame, { label = L.SETTINGS_CLASS_SCENES, tooltip = L.SETTINGS_CLASS_SCENES_TIP,
    onChange = function(value)
      ns.Premades.setClassSet(value)
      V.classes:set(ns.Premades.hasClassSet())
    end })

  function g.refresh()
    local active = ns.Store.voice()
    local voices = ns.Store.voices()
    local exists = false
    for i, voice in ipairs(voices) do
      local row = voiceRow(g, i)
      row.voiceKey, row.voiceName = voice.key, voice.name
      local inUse = voice.key == active.key
      row.nameText:SetText(inUse and L("VOICE_IN_USE_TAG", inert(voice.name)) or inert(voice.name))
      row.use:setEnabled(not inUse)
      local editing = voice.key == renaming
      if editing then exists = true end
      if editing and not row.edit.edit:HasFocus() then row.edit:set(voice.name) end
      row.edit.frame:SetShown(editing)
      row.nameText:SetShown(not editing)
      row.frame:Show()
    end
    for i = #voices + 1, #V.rows do V.rows[i].frame:Hide(); V.rows[i].voiceKey = nil end
    if not exists then renaming = nil end
    V.words:setText(L("SETTINGS_WORDS_FOR", inert(active.name)))
    if not V.fallback.edit:HasFocus() then V.fallback:set(active.fallbackTarget) end
    if not V.honorific.edit:HasFocus() then V.honorific:set(active.neutralHonorific) end
    V.dialect:set(ns.Dialect.known(active.dialect) and active.dialect or "none")
    if not V.dialectCustomName.edit:HasFocus() then V.dialectCustomName:set(active.dialectCustomName or "") end
    syncRows("words", active.dialectWords or {})
    syncRows("sounds", active.dialectSounds or {})
    updatePreview()
    V.dialectAccept:set(active.dialectAccept == true)
    V.dialectLive:set(active.dialectLive == true)
    if not V.dialectStrength.dragging then V.dialectStrength:set(active.dialectStrength or 100) end
    for key, check in pairs(V.dialectChecks) do
      local channels = active.dialectChannels or {}
      check:set(key == "whisper" and channels.whisper == true or channels[key] ~= false)
    end
    local classes = classesShown()
    V.classes.frame:SetShown(classes)
    if classes then V.classes:set(ns.Premades.hasClassSet()) end
  end

  function g.layout(width)
    local gap, rowH = Theme.metric("gap"), Theme.metric("row")
    local y = start(g)
    for _, row in ipairs(V.rows) do
      if row.frame:IsShown() then
        UI.font(row.nameText, "body")
        row.nameText:SetTextColor(Theme.color("ink"))
        local bw = 0
        for _, b in ipairs(row.buttons) do bw = bw + b.frame:GetWidth() + gap end
        local nameW = width - bw
        local h = rowH
        local by, bx = 0, nameW + gap
        local under = nameW < NAME_MIN_W   -- the buttons go under the name, on as many lines as need be
        if under then
          nameW, by, bx, h = width, rowH + gap / 2, 0, 2 * rowH + gap / 2
        end
        row.nameText:ClearAllPoints()
        row.nameText:SetPoint("TOPLEFT", row.frame, "TOPLEFT", 0, -(rowH - fontSize(row.nameText)) / 2)
        row.nameText:SetWidth(math.max(1, nameW - gap))
        row.edit.width = math.max(1, nameW - gap)
        row.edit:paint()
        row.edit.frame:ClearAllPoints()
        row.edit.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", 0, 0)
        for _, b in ipairs(row.buttons) do
          local w = b.frame:GetWidth()
          if under and bx > 0 and bx + w > width then
            bx, by, h = 0, by + rowH + gap / 2, h + rowH + gap / 2
          end
          b.frame:ClearAllPoints()
          b.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", bx, -by)
          bx = bx + w + gap
        end
        row.frame:SetSize(width, h)
        y = line(g, row.frame, y)
      end
    end
    if V.error.frame:IsShown() then y = para(g, V.error, width, y) end
    y = line(g, V.add.frame, y)
    y = para(g, V.words, width, y)
    V.fallback.width = math.min(WORD_W, width); V.fallback:paint()
    V.honorific.width = math.min(WORD_W, width); V.honorific:paint()
    y = pair(g, V.fallbackCaption, V.fallback.frame, width, y)
    y = pair(g, V.honorificCaption, V.honorific.frame, width, y)
    V.dialect.width = math.min(WIDGET_W, width); V.dialect:paint()
    y = pair(g, V.dialectCaption, V.dialect.frame, width, y)
    V.dialectCustomName.width = math.min(WORD_W, width); V.dialectCustomName:paint()
    y = pair(g, V.dialectCustomNameCaption, V.dialectCustomName.frame, width, y)
    y = para(g, V.wordsCaption, width, y)
    y = para(g, V.wordsTip, width, y)
    local rowH, rowGap, delW = Theme.metric("row"), Theme.metric("gap"), Theme.metric("row")
    local fieldW = math.max(60, math.floor((width - delW - 2 * rowGap) / 2))
    for _, row in ipairs(V.ruleRows.words) do
      if row.frame:IsShown() then
        row.from.width, row.to.width = fieldW, fieldW
        row.from:paint(); row.to:paint()
        row.from.frame:ClearAllPoints(); row.from.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", 0, 0)
        row.to.frame:ClearAllPoints(); row.to.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", fieldW + rowGap, 0)
        row.del.frame:ClearAllPoints(); row.del.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", 2 * fieldW + 2 * rowGap, 0)
        row.frame:SetSize(width, rowH)
        y = line(g, row.frame, y)
      end
    end
    y = line(g, V.addWord.frame, y)
    y = para(g, V.soundsCaption, width, y)
    y = para(g, V.soundsTip, width, y)
    for _, row in ipairs(V.ruleRows.sounds) do
      if row.frame:IsShown() then
        row.from.width, row.to.width = fieldW, fieldW
        row.from:paint(); row.to:paint()
        row.from.frame:ClearAllPoints(); row.from.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", 0, 0)
        row.to.frame:ClearAllPoints(); row.to.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", fieldW + rowGap, 0)
        row.del.frame:ClearAllPoints(); row.del.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", 2 * fieldW + 2 * rowGap, 0)
        row.frame:SetSize(width, rowH)
        y = line(g, row.frame, y)
      end
    end
    y = line(g, V.addSound.frame, y)
    y = para(g, V.previewCaption, width, y)
    V.previewIn.width = math.min(WORD_W, width); V.previewIn:paint()
    y = line(g, V.previewIn.frame, y)
    y = para(g, V.previewOut, width, y)
    y = line(g, V.dialectAccept.frame, y)
    y = line(g, V.dialectLive.frame, y)
    V.dialectStrength.width = math.min(WIDGET_W, width); V.dialectStrength:paint()
    y = pair(g, V.dialectStrengthCaption, V.dialectStrength.frame, width, y)
    for _, key in ipairs({ "say", "emote", "group", "guild", "whisper" }) do
      y = line(g, V.dialectChecks[key].frame, y)
    end
    if V.classes.frame:IsShown() then y = line(g, V.classes.frame, y) end
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- Speaking outdoors
----------------------------------------------------------------------------------------------------

local function buildOutdoors()
  local g = addGroup("outdoors", L.SETTINGS_OUTDOORS)
  local O = {}
  S.outdoors = O
  O.why = UI.Label(g.frame, { text = L.SETTINGS_OUTDOORS_WHY, color = "muted", wrap = true })
  O.waitCaption = UI.Label(g.frame, { text = L.SETTINGS_WAIT, wrap = true })
  O.wait = UI.Slider(g.frame, { min = 1, max = 30, step = 1, format = L.SETTINGS_WAIT_FORMAT, width = WIDGET_W,
    value = ns.Store.settings().primeExpiry, onChange = function(value) ns.Store.setPrimeExpiry(value) end })
  O.speakKey = UI.Check(g.frame, { label = L.SETTINGS_SPEAK_KEY, tooltip = L.SETTINGS_SPEAK_KEY_TIP,
    onChange = function(value) ns.Store.setSpeakKey(value) end })
  O.binding = UI.Label(g.frame, { color = "muted", wrap = true })

  function g.refresh()
    local s = ns.Store.settings()
    if not O.wait.dragging then O.wait:set(s.primeExpiry) end
    O.speakKey:set(s.speakKey)
    local key = ns.Client.bindingText("MUMMER_SPEAK")
    O.binding:setText(key and L("SETTINGS_SPEAK_BOUND", key) or L.SETTINGS_SPEAK_UNBOUND)
  end

  function g.layout(width)
    local y = start(g)
    y = para(g, O.why, width, y)
    O.wait.width = math.min(WIDGET_W, width); O.wait:paint()
    y = pair(g, O.waitCaption, O.wait.frame, width, y)
    y = line(g, O.speakKey.frame, y)
    y = para(g, O.binding, width, y)
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- Look
----------------------------------------------------------------------------------------------------

local function themeOptions()
  local out = { { value = "auto", text = L.THEME_AUTO } }
  for _, t in ipairs(ns.Theme.list()) do out[#out + 1] = { value = t.name, text = t.label } end
  return out
end

local function buildLook()
  local g = addGroup("look", L.SETTINGS_LOOK)
  local K = {}
  S.look = K
  K.themeCaption = UI.Label(g.frame, { text = L.SETTINGS_THEME, wrap = true })
  K.theme = UI.Dropdown(g.frame, { width = WIDGET_W, options = themeOptions,
    onChange = function(value) ns.Theme.use(value) end })
  K.scaleCaption = UI.Label(g.frame, { text = L.SETTINGS_SCALE, wrap = true })
  K.scale = UI.Slider(g.frame, { min = 0.6, max = 1.5, step = 0.05, format = L.SETTINGS_SCALE_FORMAT, width = WIDGET_W,
    value = ns.Store.settings().window.scale, onChange = function(value)
      -- The window grows or shrinks under the mouse: while the thumb is held the size waits.
      if K.scale.dragging then pendingScale = value else ns.Window.setScale(value) end
    end })
  -- However the drag ends (let go, the release found a frame late, the page hidden), the size
  -- dragged to is put in force; hiding forgets anything still waiting.
  K.scale.onDragEnd = function()
    local value = pendingScale
    pendingScale = nil
    if value then ns.Window.setScale(value) end
  end
  K.scale.frame:HookScript("OnHide", Guard.wrap(function() pendingScale = nil end, "Settings.scaleHide"))
  K.wheelScaleCaption = UI.Label(g.frame, { text = L.SETTINGS_WHEEL_SCALE, wrap = true })
  K.wheelScale = UI.Slider(g.frame, { min = 0.6, max = 1.5, step = 0.05, format = L.SETTINGS_SCALE_FORMAT,
    width = WIDGET_W, value = ns.Store.settings().wheelScale, onChange = function(value)
      ns.Store.setWheelScale(value)
    end })
  K.minimap = UI.Check(g.frame, { label = L.SETTINGS_MINIMAP, onChange = function(value)
    if ns.Launcher then ns.Launcher.setHidden(not value) else ns.Store.setMinimap({ hidden = not value }) end
  end })

  function g.refresh()
    local s = ns.Store.settings()
    local choice = ns.Theme.setting()
    if choice ~= "auto" and not ns.Theme.available(choice) then choice = "auto" end
    K.theme:set(choice)
    if not K.scale.dragging and not pendingScale then K.scale:set(s.window.scale) end
    if not K.wheelScale.dragging then K.wheelScale:set(s.wheelScale) end
    K.minimap:set(not s.minimapHidden)
  end

  function g.layout(width)
    local y = start(g)
    K.theme.width = math.min(WIDGET_W, width); K.theme:paint()
    y = pair(g, K.themeCaption, K.theme.frame, width, y)
    K.scale.width = math.min(WIDGET_W, width); K.scale:paint()
    y = pair(g, K.scaleCaption, K.scale.frame, width, y)
    K.wheelScale.width = math.min(WIDGET_W, width); K.wheelScale:paint()
    y = pair(g, K.wheelScaleCaption, K.wheelScale.frame, width, y)
    y = line(g, K.minimap.frame, y)
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- Share and About
----------------------------------------------------------------------------------------------------

local function buildShare()
  local g = addGroup("share", L.SETTINGS_SHARE)
  local H = {}
  S.share = H
  H.why = UI.Label(g.frame, { text = L.SETTINGS_SHARE_WHY, color = "muted", wrap = true })
  H.export = UI.Button(g.frame, { text = L.SETTINGS_EXPORT, kind = "primary", onClick = function()
    local text, err = ns.Pack.exportVoice(ns.Store.voice().key)
    if not text then print(err or L.EXPORT_FAILED) return end
    ns.Bus.emit("ui.export", text)
  end })
  H.import = UI.Button(g.frame, { text = L.SETTINGS_IMPORT, kind = "plain", onClick = function()
    ns.Bus.emit("ui.import")
  end })
  function g.refresh() end
  function g.layout(width)
    local gap = Theme.metric("gap")
    local y = start(g)
    y = para(g, H.why, width, y)
    local ew = H.export.frame:GetWidth()
    put(g, H.export.frame, 0, y)
    if ew + gap + H.import.frame:GetWidth() <= width then
      put(g, H.import.frame, ew + gap, y)
    else
      y = y + H.export.frame:GetHeight() + gap
      put(g, H.import.frame, 0, y)
    end
    return y + H.import.frame:GetHeight() + gap
  end
end

local function buildTroubleshooting()
  local g = addGroup("troubleshooting", L.SETTINGS_TROUBLESHOOTING)
  local T = {}
  S.troubleshooting = T
  T.why = UI.Label(g.frame, { text = L.SETTINGS_TROUBLESHOOTING_WHY, color = "muted", wrap = true })
  T.debug = UI.Check(g.frame, { label = L.SETTINGS_DEBUG, tooltip = L.SETTINGS_DEBUG_TIP,
    onChange = function(value) ns.Store.setDebug(value) end })
  T.report = UI.Button(g.frame, { text = L.SETTINGS_REPORT, kind = "plain", tooltip = L.SETTINGS_REPORT_TIP,
    onClick = function() ns.Debug.report() end })
  function g.refresh()
    T.debug:set(ns.Store.settings().debug)
  end
  function g.layout(width)
    local y = start(g)
    y = para(g, T.why, width, y)
    y = line(g, T.debug.frame, y)
    y = line(g, T.report.frame, y)
    return y
  end
end

local function buildAbout()
  local g = addGroup("about", L.SETTINGS_ABOUT)
  local B = {}
  S.about = B
  B.version = UI.Label(g.frame, { wrap = true })
  B.credit = UI.Label(g.frame, { text = L.ABOUT_CREDIT, color = "muted", wrap = true })
  B.roadmap = UI.Label(g.frame, { text = L.ABOUT_ROADMAP, color = "muted", wrap = true })
  function g.refresh()
    B.version:setText(L("ABOUT_VERSION", inert(ns.Client.addonVersion())))
  end
  function g.layout(width)
    local y = start(g)
    y = para(g, B.version, width, y)
    y = para(g, B.credit, width, y)
    y = para(g, B.roadmap, width, y)
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- The page
----------------------------------------------------------------------------------------------------

local function range()
  return math.max(0, (S.body:GetHeight() or 0) - (S.scroll:GetHeight() or 0))
end

local function paintBar()
  local thumb = S.thumb
  local h, view = S.body:GetHeight() or 0, S.scroll:GetHeight() or 0
  local r = range()
  if r <= 0 or view <= 0 then thumb:Hide() return end
  local th = math.max(THUMB_MIN, view * view / h)
  local offset = (S.scroll:GetVerticalScroll() / r) * (view - th)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", S.frame, "TOPRIGHT", 0, -offset)
  thumb:SetSize(BAR_W, th)
  thumb:Show()
end

-- Scroll the page to offset (held inside what there is to scroll).
function Settings.scrollTo(offset)
  if not S.scroll then return end
  local r = range()
  if offset > r then offset = r end
  if offset < 0 then offset = 0 end
  S.scroll:SetVerticalScroll(offset)
  paintBar()
end

-- Scroll so that a part of the page (a frame or region on it) is in view, its top first.
function Settings.reveal(region)
  if not (S.scroll and region and region.GetTop) then return end
  local top, bodyTop = region:GetTop(), S.body:GetTop()
  if not (top and bodyTop) then return end
  local y = bodyTop - top
  local h = region:GetHeight() or 0
  local at, view = S.scroll:GetVerticalScroll(), S.scroll:GetHeight()
  if y < at then S.scrollTo(y)
  elseif y + h > at + view then S.scrollTo(math.min(y, y + h - view)) end
end

-- Place the groups one under another and size the page to them.
function Settings.layout()
  if not S.frame then return end
  local width = S.scroll:GetWidth()
  if not width or width <= 0 then return end
  local pad = Theme.metric("pad")
  local inner = width - 2 * pad
  S.body:SetWidth(width)
  local y = pad
  for _, name in ipairs(S.order) do
    local g = S.groups[name]
    g.frame:ClearAllPoints()
    g.frame:SetPoint("TOPLEFT", S.body, "TOPLEFT", pad, -y)
    g.frame:SetWidth(inner)
    local h = math.max(1, tonumber(g.safeLayout(inner)) or 1)
    g.frame:SetHeight(h)
    g.top = y
    y = y + h + pad
  end
  S.body:SetHeight(math.max(1, y))
  if wanted and S.groups[wanted] then
    local top = S.groups[wanted].top - pad
    wanted = nil
    S.scrollTo(top)
  else
    S.scrollTo(S.scroll:GetVerticalScroll())
  end
end

-- Read everything again from the saved data and lay the page out.
function Settings.refresh()
  if not S.frame then return end
  for _, name in ipairs(S.order) do
    S.groups[name].safeRefresh()
  end
  S.layout()
end

function Settings.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  S.frame = frame
  local scroll = CreateFrame("ScrollFrame", nil, frame)
  S.scroll = scroll
  scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(BAR_W + BAR_GAP), 0)
  local body = CreateFrame("Frame", nil, scroll)
  S.body = body
  body:SetSize(1, 1)
  scroll:SetScrollChild(body)
  S.thumb = frame:CreateTexture(nil, "ARTWORK")
  S.thumb:Hide()
  scroll:EnableMouseWheel(true)
  script(scroll, "OnMouseWheel", function(_, delta)
    S.scrollTo(scroll:GetVerticalScroll() - delta * WHEEL_ROWS * Theme.metric("row"))
  end, "Settings.wheel")
  -- A size change lays the page out once, on the next frame of the game.
  local function settle(f)
    f:SetScript("OnUpdate", nil)
    S.layout()
  end
  script(scroll, "OnSizeChanged", function()
    if not frame:GetScript("OnUpdate") then script(frame, "OnUpdate", settle, "Settings.settle") end
  end, "Settings.size")
  buildPacing()
  buildInCharacter()
  buildVoices()
  buildOutdoors()
  buildLook()
  buildShare()
  buildTroubleshooting()
  buildAbout()
  for _, name in ipairs(S.order) do   -- wrapped once here, not on every draw
    local g = S.groups[name]
    g.safeLayout = Guard.wrap(g.layout, "Settings." .. name)
    g.safeRefresh = Guard.wrap(g.refresh, "Settings." .. name)
  end
  -- A key bound or unbound in the game's Key Bindings while the page is up shows at once.
  frame:RegisterEvent("UPDATE_BINDINGS")
  script(frame, "OnEvent", function()
    if frame:IsVisible() then
      S.groups.outdoors.safeRefresh()
      S.layout()
    end
  end, "Settings.bindings")
  UI.restyle(function() UI.fillColor(S.thumb, "line") end)
  return frame
end

-- Bring the page up; arg, a group's name ("incharacter"), scrolls to that group, else to the top.
function Settings.show(arg)
  if arg ~= nil and S.groups[arg] then
    wanted = arg
  else
    wanted = nil
    if S.scroll then S.scroll:SetVerticalScroll(0) end
  end
  S.refresh()
end

local function live()
  if S.frame and S.frame:IsVisible() then S.refresh() end
end
ns.Bus.on("pacing.changed", live)
ns.Bus.on("persona.unlinked", live)

ns.Window.view("settings", { build = Settings.build, show = Settings.show, refresh = Settings.refresh })

ns.SettingsView = Settings
