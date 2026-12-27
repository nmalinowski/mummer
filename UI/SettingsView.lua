local _, ns = ...

-- The Settings view: groups under headings, one tab of them in view at a time under a segmented
-- tab bar (pacing; in character and voices; places; look and the wheel; outdoors, favorite scenes,
-- share and troubleshooting; about). Built on the window's first use of the view. Every group reads
-- the saved data afresh each time it is drawn and changes it only through the Store and friends.
-- Window.open("settings", name) brings up the tab of the group of that name and scrolls to it.
-- Lua 5.1 only.
local Settings = {}
local S = Settings
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2      -- the thin bar on the right that shows where the page is scrolled
local WHEEL_ROWS = 3             -- rows of page one turn of the mouse wheel scrolls
local THUMB_MIN = 16
local OPTION_MIN_W = 120         -- a pacing option is never narrower; four in a row need four times it
local CELL_MIN_W = 280           -- a cell of the pacing table; two in a row need twice it
local DROP_W = 170
local WIDGET_W = 180             -- the theme dropdown and the sliders
local WORD_W = 160
local NAME_MIN_W = 100           -- a voice's name keeps at least this beside its buttons
local MAX_WORD = 32
local FAMILIES = { "spell", "combat", "gather", "place", "target", "social", "alarm", "routine", "milestone" }
local DIALECT_CHANNELS = { "say", "emote", "group", "guild", "whisper" }   -- the order their checks show in

S.groups, S.order = {}, {}
-- The visible tabs of Places & Keys, in the order the segmented bar shows them. Settings that
-- now have dedicated top-level rail views (Pacing, Voice & Accent, Profiles & Themes, Wheel)
-- live in LEGACY_TABS so direct routing (e.g. link-pause -> "incharacter", wheel preferences ->
-- "wheel") still works without duplicating rail items in the tab bar.
local TABS = {
  { name = "places", text = L.SETTINGS_TAB_PLACES, groups = { "places" } },
  { name = "keys", text = L.SETTINGS_TAB_KEYS, groups = { "outdoors", "favourites", "share", "troubleshooting" } },
  { name = "about", text = L.SETTINGS_ABOUT, groups = { "about" } },
}
local LEGACY_TABS = {
  pacing = { "pacing" },
  voice = { "incharacter", "voices" },
  look = { "look", "wheel" },
}
local TAB_OF, TAB_NAMES, ALL_TAB_NAMES = {}, {}, {}
for _, tab in ipairs(TABS) do
  TAB_NAMES[tab.name] = true
  ALL_TAB_NAMES[tab.name] = true
  for _, name in ipairs(tab.groups) do TAB_OF[name] = tab.name end
end
for tabName, groups in pairs(LEGACY_TABS) do
  ALL_TAB_NAMES[tabName] = true
  for _, name in ipairs(groups) do TAB_OF[name] = tabName end
end
S.TABS, S.TAB_OF = TABS, TAB_OF
S.tab = "places"      -- the tab in front; the one last used, kept while the addon runs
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

local function inert(text) return ns.ScenePage.inert(text) end

----------------------------------------------------------------------------------------------------
-- Groups and placing
----------------------------------------------------------------------------------------------------

local function addGroup(name, text)
  local group = { name = name, items = {} }
  group.frame = CreateFrame("Frame", nil, S.body)
  group.heading = UI.Label(group.frame, { text = text, font = "head", color = "accent" })
  group.rule = group.frame:CreateTexture(nil, "BACKGROUND")
  group.rule:SetPoint("LEFT", group.heading.frame, "RIGHT", 10, 0)
  group.seal = group.frame:CreateTexture(nil, "ARTWORK")
  group.seal:SetTexture("Interface\\AddOns\\Mummer\\Media\\ring")
  group.seal:SetSize(14, 14)
  group.seal:SetPoint("RIGHT", group.heading.frame, "LEFT", -6, 0)
  UI.restyle(function()
    group.rule:SetHeight(UI.px(1, group.frame))
    UI.fillColor(group.rule, "line")
    group.seal:SetVertexColor(Theme.color("accent"))
  end)
  S.groups[name] = group
  S.order[#S.order + 1] = name
  return group
end

-- Put a frame, texture or font string of g at x, y (down from its top), and count it as a part.
local function put(group, region, x, y)
  region:ClearAllPoints()
  region:SetPoint("TOPLEFT", group.frame, "TOPLEFT", x, -y)
  group.items[#group.items + 1] = region
end

-- Start laying out g: the heading at the top. Returns the y under it.
local function start(group)
  group.items = {}
  group.heading:setWidth(nil)
  local room = math.max(1, group.frame:GetWidth() - 40)
  if group.heading.frame:GetWidth() > room then group.heading:setWidth(room) end
  group.rule:SetWidth(math.max(1, group.frame:GetWidth() - group.heading.frame:GetWidth() - 30))
  put(group, group.heading.frame, 20, 0)
  return group.heading.frame:GetHeight() + Theme.metric("pad")
end

-- A wrapping label across width at y. Returns the y under it.
local function para(group, label, width, y)
  label:setWidth(width)
  label.frame:Show()
  put(group, label.frame, 0, y)
  return y + label.frame:GetHeight() + Theme.metric("gap")
end

-- A caption on the left and a widget of its own width on the right of one row. Returns the y under.
local function pair(group, caption, widgetFrame, width, y)
  local gap = Theme.metric("gap")
  local widgetW = widgetFrame:GetWidth()
  local captionW = width - widgetW - gap
  if captionW < NAME_MIN_W then   -- no room beside it: the caption above, the widget under
    y = para(group, caption, width, y)
    put(group, widgetFrame, 0, y)
    return y + widgetFrame:GetHeight() + gap
  end
  caption:setWidth(captionW)
  local rowH = math.max(caption.frame:GetHeight(), widgetFrame:GetHeight())
  put(group, caption.frame, 0, y + (rowH - caption.frame:GetHeight()) / 2)
  put(group, widgetFrame, width - widgetW, y + (rowH - widgetFrame:GetHeight()) / 2)
  return y + rowH + gap
end

-- A frame on a row of its own. Returns the y under it.
local function line(group, frame, y)
  frame:Show()
  put(group, frame, 0, y)
  return y + frame:GetHeight() + Theme.metric("gap")
end

----------------------------------------------------------------------------------------------------
-- How often I speak
----------------------------------------------------------------------------------------------------

-- A pacing preset as a selector card: its name and its line of description, and a stage that
-- previews what it means (the spell family's cell, or the player's own chance under Custom).
local function newOption(parent, name)
  local card = UI.Card(parent, { title = L["PACING_NAME_" .. name], caption = L["PACING_DESC_" .. name],
    onClick = function() ns.Pacing.set(name) end })
  card.stageText = card.stage:CreateFontString(nil, "OVERLAY")
  card.stageText:SetPoint("CENTER", card.stage, "CENTER", 0, 0)
  card.stageText:SetJustifyH("CENTER")
  UI.font(card.stageText, "body")
  UI.restyle(function() card.stageText:SetTextColor(Theme.color("ink")) end)
  return card
end

local function cellText(cell)
  if cell.cooldown == 0 then return L("PACING_CELL_ALWAYS", cell.chance) end
  local text = L("PACING_CELL", cell.chance, cell.cooldown)
  if cell.everyDistrict then text = L("PACING_CELL_DISTRICT", text) end
  return text
end

local function quietOptions()
  return {
    { value = "off", text = L.SETTINGS_QUIET_OFF },
    { value = "raid", text = L.SETTINGS_QUIET_RAID },
    { value = "raidpvp", text = L.SETTINGS_QUIET_RAIDPVP },
    { value = "all", text = L.SETTINGS_QUIET_ALL },
  }
end

local function buildPacing()
  local group = addGroup("pacing", L.SETTINGS_PACING)
  local widgets = { options = {}, cells = {} }
  S.pacing = widgets
  for _, name in ipairs(ns.Pacing.names) do widgets.options[name] = newOption(group.frame, name) end
  widgets.note = UI.Label(group.frame, { color = "muted", wrap = true })
  -- The player's own chatter rate, under Custom only: the presets carry theirs (the budget cell).
  widgets.globalCaption = UI.Label(group.frame, { text = L.SETTINGS_GLOBAL_CHANCE, wrap = true })
  widgets.globalSlider = UI.Slider(group.frame, { min = 0, max = 100, step = 1, format = L.MOMENT_CHANCE_FORMAT, width = WIDGET_W,
    value = ns.Store.settings().globalChance, onChange = function(value) ns.Pacing.setGlobalChance(value) end })
  widgets.globalWhy = UI.Label(group.frame, { text = L.PACING_GLOBAL_WHY, color = "muted", wrap = true })
  widgets.globalCustom = UI.Label(group.frame, { text = L.PACING_GLOBAL_CUSTOM, color = "muted", wrap = true })
  local function newCell()
    local cell = {}
    cell.stripe = group.frame:CreateTexture(nil, "BACKGROUND")
    cell.name = group.frame:CreateFontString(nil, "OVERLAY")
    cell.name:SetWordWrap(false)
    cell.name:SetJustifyH("LEFT")
    UI.font(cell.name, "body")
    cell.value = group.frame:CreateFontString(nil, "OVERLAY")
    cell.value:SetWordWrap(false)
    cell.value:SetJustifyH("RIGHT")
    UI.font(cell.value, "body")
    return cell
  end
  for _, family in ipairs(FAMILIES) do widgets.cells[family] = newCell() end
  widgets.cells.global = newCell()   -- the overall chance, after the families
  widgets.mute = UI.Toggle(group.frame, { label = L.SETTINGS_MUTE, tooltip = L.SETTINGS_MUTE_TIP,
    onChange = function(value) ns.Store.setMuted(value) end })
  widgets.quietCaption = UI.Label(group.frame, { text = L.SETTINGS_QUIET, wrap = true })
  widgets.quiet = UI.Segmented(group.frame, { options = quietOptions(), tooltip = L.SETTINGS_QUIET_TIP,
    onChange = function(value) ns.Store.setQuietInstances(value) end })

  function group.refresh()
    local current = ns.Pacing.current()
    for name, card in pairs(widgets.options) do
      card:setSelected(name == current)
      local preset = ns.Pacing.presets[name]
      card.stageText:SetText(preset and preset.spell and cellText(preset.spell)
        or L("MOMENT_CHANCE_FORMAT", ns.Store.settings().globalChance))
    end
    local row = ns.Pacing.presets[current]
    for _, family in ipairs(FAMILIES) do
      local cell = widgets.cells[family]
      cell.name:SetText(L["FAMILY_" .. family])
      cell.value:SetText(row and row[family] and cellText(row[family]) or "")
      if not row then cell.stripe:Hide() end
      cell.name:SetShown(row ~= nil); cell.value:SetShown(row ~= nil)
    end
    widgets.cells.global.name:SetText(L.FAMILY_global)
    -- In ordinary lines a minute, so the figure means something without the budget's own units.
    widgets.cells.global.value:SetText(L("PACING_RATE", ns.Pacing.earnRate() * 60 / ns.Pacing.cost("normal")))
    widgets.cells.global.stripe:SetShown(row ~= nil)
    widgets.cells.global.name:SetShown(row ~= nil); widgets.cells.global.value:SetShown(row ~= nil)
    widgets.note:setText(row and L("PACING_TABLE", L["PACING_NAME_" .. current]) or L.PACING_TABLE_CUSTOM)
    local custom = current == "custom"
    if not widgets.globalSlider.dragging then widgets.globalSlider:set(ns.Store.settings().globalChance) end
    widgets.globalCaption.frame:SetShown(custom); widgets.globalSlider.frame:SetShown(custom); widgets.globalCustom.frame:SetShown(custom)
    widgets.mute:set(ns.Store.settings().muted)
    widgets.quiet:set(ns.Store.settings().quietInstances)
  end

  -- The preset cards in rows of four (two where four do not fit), every card the theme's card size
  -- wide as its column.
  local function layoutOptions(width, y)
    local gap = Theme.metric("gap")
    local cols = width >= 4 * OPTION_MIN_W + 3 * gap and 4 or 2
    local colW = (width - (cols - 1) * gap) / cols
    local rowH = Theme.metric("cardH")
    local count = #ns.Pacing.names
    for first = 1, count, cols do
      local last = math.min(count, first + cols - 1)
      for i = first, last do
        local card = widgets.options[ns.Pacing.names[i]]
        card.width = colW
        card:paint()
        put(group, card.frame, (i - first) * (colW + gap), y)
      end
      y = y + rowH + gap
    end
    return y
  end

  -- The active preset's table: a cell for each family and the overall chance, two to a row if they fit.
  local function layoutCells(width, y)
    local gap = Theme.metric("gap")
    local cols = width >= 2 * CELL_MIN_W + gap and 2 or 1
    local cellW = (width - (cols - 1) * gap) / cols
    local nameW = math.floor(cellW * 0.4)
    local lineH = 0
    local total = #FAMILIES + 1   -- the families and the overall chance
    for i = 1, total do
      local family = i <= #FAMILIES and FAMILIES[i] or "global"
      local cell = widgets.cells[family]
      UI.font(cell.name, "body"); UI.font(cell.value, "body")
      cell.name:SetTextColor(Theme.color("ink")); cell.value:SetTextColor(Theme.color("muted"))
      lineH = math.max(lineH, fontSize(cell.name) + 8)
      local col, cellRow = (i - 1) % cols, math.floor((i - 1) / cols)
      local x, cellY = col * (cellW + gap), y + cellRow * lineH
      local totalRow = family == "global"
      cell.stripe:SetShown(totalRow or cellRow % 2 == 0)
      UI.fillColor(cell.stripe, totalRow and "chip" or "stripe")
      cell.stripe:SetPoint("TOPLEFT", group.frame, "TOPLEFT", x, -cellY)
      cell.stripe:SetSize(cellW, lineH)
      if totalRow then cell.value:SetTextColor(Theme.color("chipInk")) end
      cell.name:SetWidth(nameW - gap)
      cell.value:SetWidth(cellW - nameW - 2 * gap)
      put(group, cell.name, x + gap, cellY + 4)
      put(group, cell.value, x + nameW + gap, cellY + 4)
    end
    return y + math.ceil(total / cols) * lineH + gap
  end

  function group.layout(width)
    local y = layoutOptions(width, start(group))
    y = para(group, widgets.note, width, y)
    if ns.Pacing.presets[ns.Pacing.current()] then
      y = layoutCells(width, y)
      y = para(group, widgets.globalWhy, width, y)
    else
      widgets.globalSlider.width = math.min(WIDGET_W, width); widgets.globalSlider:paint()
      y = pair(group, widgets.globalCaption, widgets.globalSlider.frame, width, y)
      y = para(group, widgets.globalWhy, width, y)
      y = para(group, widgets.globalCustom, width, y)
    end
    y = line(group, widgets.mute.frame, y)
    y = pair(group, widgets.quietCaption, widgets.quiet.frame, width, y)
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
-- are followed: Total RP 3 when present, else Kinship, else XRP, else MyRolePlay, else nil.
local function rpIntegration()
  if ns.TotalRP3 and ns.TotalRP3.present() then return ns.TotalRP3, "trp3" end
  if ns.Kinship and ns.Kinship.present() then return ns.Kinship, "kinship" end
  if ns.XRP and ns.XRP.present() then return ns.XRP, "xrp" end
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

local function profileRow(group, i)
  local widgets = S.ic
  local row = widgets.pool[i]
  if row then return row end
  row = { frame = CreateFrame("Frame", nil, group.frame) }
  row.nameText = row.frame:CreateFontString(nil, "OVERLAY")
  row.nameText:SetWordWrap(false)
  row.nameText:SetJustifyH("LEFT")
  UI.font(row.nameText, "body")
  row.dropdown = UI.Dropdown(row.frame, { width = DROP_W, options = voiceOptions, onChange = function(value)
    if row.profile then linkProfile(row.profile, value) end
  end })
  widgets.pool[i] = row
  return row
end

local function buildInCharacter()
  local group = addGroup("incharacter", L.SETTINGS_INCHARACTER)
  local widgets = { pool = {}, profiles = {} }
  S.ic = widgets
  widgets.check = UI.Toggle(group.frame, { label = L.SETTINGS_IC, tooltip = L.SETTINGS_IC_TIP,
    onChange = function(value) ns.Persona.setManual(not value) end })
  widgets.paused = UI.Label(group.frame, { color = "danger", wrap = true })
  widgets.carryOn = UI.Button(group.frame, { text = L.SETTINGS_CARRY_ON, kind = "plain", tooltip = L.SETTINGS_CARRY_ON_TIP,
    onClick = function()
      ns.Moments.setPaused(false)
      S.refresh()
      ns.Sidebar.refresh()
    end })
  widgets.intro = UI.Label(group.frame, { text = L.SETTINGS_MRP_PROFILES, color = "muted", wrap = true })
  widgets.optional = UI.Label(group.frame, { text = L.SETTINGS_MRP_OPTIONAL, color = "muted", wrap = true })

  function group.refresh()
    widgets.check:set(ns.Persona.isIC())
    local paused = ns.Moments.paused()
    widgets.paused.frame:SetShown(paused); widgets.carryOn.frame:SetShown(paused)
    if paused then widgets.paused:setText(L("SETTINGS_PAUSED", inert(ns.Persona.myProfile() or ""))) end
    local rp, kind = rpIntegration()
    local present = rp ~= nil
    widgets.intro.frame:SetShown(present); widgets.optional.frame:SetShown(not present)
    if present then
      widgets.intro:setText(kind == "trp3" and L.SETTINGS_TRP3_PROFILES
        or kind == "kinship" and L.SETTINGS_KINSHIP_PROFILES
        or kind == "xrp" and L.SETTINGS_XRP_PROFILES or L.SETTINGS_MRP_PROFILES)
    end
    widgets.profiles = {}
    local names = present and rp.profiles() or {}
    local selected = present and ns.Persona.myProfile() or nil
    for i, name in ipairs(names) do
      local row = profileRow(group, i)
      row.profile = name
      row.nameText:SetText(name == selected and L("SETTINGS_MRP_SELECTED", inert(name)) or inert(name))
      row.dropdown:set(ns.Store.voiceForProfile(name) or false)
      row.frame:Show()
      widgets.profiles[i] = row
    end
    for i = #names + 1, #widgets.pool do widgets.pool[i].frame:Hide(); widgets.pool[i].profile = nil end
  end

  function group.layout(width)
    local gap, rowH = Theme.metric("gap"), Theme.metric("row")
    local y = start(group)
    y = line(group, widgets.check.frame, y)
    if widgets.paused.frame:IsShown() then
      y = para(group, widgets.paused, width, y)
      y = line(group, widgets.carryOn.frame, y)
    end
    if widgets.intro.frame:IsShown() then
      y = para(group, widgets.intro, width, y)
      for _, row in ipairs(widgets.profiles) do
        UI.font(row.nameText, "body")
        row.nameText:SetTextColor(Theme.color("ink"))
        local dropW = math.min(DROP_W, width)
        row.dropdown.width = dropW
        row.dropdown:paint()
        local nameW = math.max(1, width - dropW - gap)
        row.frame:SetSize(width, rowH)
        row.nameText:ClearAllPoints()
        row.nameText:SetPoint("LEFT", row.frame, "LEFT", 0, 0)
        row.nameText:SetWidth(nameW)
        row.dropdown.frame:ClearAllPoints()
        row.dropdown.frame:SetPoint("RIGHT", row.frame, "RIGHT", 0, 0)
        y = line(group, row.frame, y)
      end
    else
      y = para(group, widgets.optional, width, y)
    end
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- Voices
----------------------------------------------------------------------------------------------------

local function showError(text)
  local widgets = S.voices
  widgets.error:setText(text or "")
  widgets.error.frame:SetShown(text ~= nil and text ~= "")
  S.layout()
  if widgets.error.frame:IsShown() then S.reveal(widgets.error.frame) end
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

local function voiceRow(group, i)
  local widgets = S.voices
  local row = widgets.rows[i]
  if row then return row end
  row = { frame = CreateFrame("Frame", nil, group.frame) }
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
  -- The voice in use cannot be deleted (the Store refuses it): its Delete is off and says why.
  row.delete = UI.Button(row.frame, { text = L.VOICE_DELETE, kind = "danger", tooltip = function()
    if row.voiceKey and row.voiceKey == ns.Store.voice().key then return L.VOICE_IN_USE end
    return nil
  end, onClick = function()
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
  widgets.rows[i] = row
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

local function wordEdit(group, field, tip)
  local edit
  edit = UI.Edit(group.frame, { width = WORD_W, maxBytes = MAX_WORD, onEnter = function() saveWord(edit, field) end })
  -- The voice the word is typed for: the one in use when the box took the keyboard.
  edit.edit:HookScript("OnEditFocusGained", Guard.wrap(function() edit.voiceKey = ns.Store.voice().key end, "Settings.word"))
  edit.edit:HookScript("OnEditFocusLost", Guard.wrap(function()
    saveWord(edit, field)
    edit.voiceKey = nil
  end, "Settings.word"))
  UI.Tooltip.attach(edit.frame, tip)
  return edit
end

local function joined(list)
  if type(list) ~= "table" then return "" end
  return table.concat(list, ", ")
end

-- A comma list on the voice. Saved when the box loses the keyboard, same as a single word.
local function listEdit(group, field, tip, maxBytes)
  local edit
  local function save()
    local voice = ns.Store.voice()
    if edit.voiceKey and edit.voiceKey ~= voice.key then
      edit.voiceKey = edit.edit:HasFocus() and voice.key or nil
      edit:set(joined(voice[field]))
      return
    end
    if edit:get() ~= joined(voice[field]) then ns.Store.updateVoice(voice.key, { [field] = edit:get() }) end
    if not edit.edit:HasFocus() then edit:set(joined(ns.Store.voice()[field])) end
  end
  edit = UI.Edit(group.frame, { width = WIDGET_W, maxBytes = maxBytes, onEnter = save })
  edit.edit:HookScript("OnEditFocusGained", Guard.wrap(function() edit.voiceKey = ns.Store.voice().key end, "Settings.list"))
  edit.edit:HookScript("OnEditFocusLost", Guard.wrap(function()
    save()
    edit.voiceKey = nil
  end, "Settings.list"))
  UI.Tooltip.attach(edit.frame, tip)
  return edit
end

-- A voice as a selector card: its name, a caption of its dialect, personality and manner, and a
-- stage naming its dialect. Picking the card speaks with that voice, as the row's Use does.
local function voiceSummary(voice)
  local parts = {}
  local dialect = ns.Dialect.known(voice.dialect) and voice.dialect or "none"
  for _, entry in ipairs(ns.Dialect.list()) do
    if entry.name == dialect then parts[#parts + 1] = entry.label break end
  end
  if voice.personality and voice.personality ~= "none" and ns.Personality.known(voice.personality) then
    parts[#parts + 1] = ns.Personality.label(voice.personality)
  end
  local manner = voice.manner or "none"
  if manner ~= "none" then
    local labels = { stutter = L.SETTINGS_MANNER_STUTTER, lisp = L.SETTINGS_MANNER_LISP,
      hiss = L.SETTINGS_MANNER_HISS, growl = L.SETTINGS_MANNER_GROWL }
    if labels[manner] then parts[#parts + 1] = labels[manner] end
  end
  return table.concat(parts, ", ")
end

local function voiceCard(group, i)
  local widgets = S.voices
  local card = widgets.cards[i]
  if card then return card end
  card = UI.Card(group.frame, { onClick = function()
    if card.voiceKey then
      showError(nil)
      ns.Store.useVoice(card.voiceKey)
    end
  end })
  card.stageText = card.stage:CreateFontString(nil, "OVERLAY")
  card.stageText:SetPoint("CENTER", card.stage, "CENTER", 0, 0)
  card.stageText:SetJustifyH("CENTER")
  UI.font(card.stageText, "body")
  UI.restyle(function() card.stageText:SetTextColor(Theme.color("ink")) end)
  widgets.cards[i] = card
  return card
end

local function classesShown()
  return ns.Premades ~= nil and ns.Premades.classAvailable() and true or false
end

local function buildVoices()
  local group = addGroup("voices", L.SETTINGS_VOICES)
  local widgets = { rows = {}, cards = {} }
  S.voices = widgets
  widgets.error = UI.Label(group.frame, { color = "danger", wrap = true })
  widgets.error.frame:Hide()
  widgets.add = UI.Button(group.frame, { text = L.VOICE_ADD, kind = "plain", onClick = function()
    local voice = ns.Store.newVoice(L.VOICE_NEW_NAME)
    startRename(voice.key)
  end })
  widgets.words = UI.Label(group.frame, { color = "muted", wrap = true })
  widgets.fallbackCaption = UI.Label(group.frame, { text = L.SETTINGS_FALLBACK, wrap = true })
  widgets.fallback = wordEdit(group, "fallbackTarget", L.SETTINGS_FALLBACK_TIP)
  widgets.honorificCaption = UI.Label(group.frame, { text = L.SETTINGS_HONORIFIC, wrap = true })
  widgets.honorific = wordEdit(group, "neutralHonorific", L.SETTINGS_HONORIFIC_TIP)
  -- The voice's personality preset, and whether the RP profile's personality traits choose it first.
  widgets.personalityCaption = UI.Label(group.frame, { text = L.SETTINGS_PERSONALITY, wrap = true })
  widgets.personality = UI.Dropdown(group.frame, { width = WIDGET_W, options = function()
    local out = { { value = "none", text = L.SETTINGS_PERSONALITY_NONE } }
    for _, key in ipairs(ns.Personality.list()) do
      out[#out + 1] = { value = key, text = ns.Personality.label(key) }
    end
    return out
  end, onChange = function(value) ns.Personality.choose(value ~= "none" and value or nil) end })
  UI.Tooltip.attach(widgets.personality.frame, L.SETTINGS_PERSONALITY_TIP)
  widgets.personalityProfile = UI.Toggle(group.frame, { label = L.SETTINGS_PERSONALITY_PROFILE, tooltip = L.SETTINGS_PERSONALITY_PROFILE_TIP,
    onChange = function(value) ns.Personality.useProfile(value) end })
  widgets.personalityNow = UI.Label(group.frame, { text = "", wrap = true, color = "muted" })
  widgets.dialectCaption = UI.Label(group.frame, { text = L.SETTINGS_DIALECT, wrap = true })
  widgets.dialect = UI.Dropdown(group.frame, { width = WIDGET_W, options = function()
    local out = {}
    local voice = ns.Store.voice()
    -- The player's own dialect is listed once named, and always while the voice speaks it.
    local own = voice and voice.dialectCustomName
    if voice and voice.dialect == "custom" and (own == nil or own == "") then own = L.DIALECT_custom end
    for _, dialect in ipairs(ns.Dialect.list(own)) do out[#out + 1] = { value = dialect.name, text = dialect.label } end
    return out
  end, onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { dialect = value }) end })
  UI.Tooltip.attach(widgets.dialect.frame, L.SETTINGS_DIALECT_TIP)
  -- The dialect's own page: every word, phrase and letter sound, with search, paste, copy and preview.
  widgets.openDialect = UI.Button(group.frame, { text = L.DIALECT_OPEN, kind = "plain", tooltip = L.DIALECT_OPEN_TIP,
    onClick = function() ns.Window.open("dialect") end })
  widgets.dialectAccept = UI.Toggle(group.frame, { label = L.SETTINGS_DIALECT_ACCEPT, tooltip = L.SETTINGS_DIALECT_ACCEPT_TIP,
    onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { dialectAccept = value }) end })
  widgets.dialectLive = UI.Toggle(group.frame, { label = L.SETTINGS_DIALECT_LIVE, tooltip = L.SETTINGS_DIALECT_LIVE_TIP,
    onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { dialectLive = value }) end })
  widgets.speechDrunk = UI.Toggle(group.frame, { label = L.SETTINGS_SPEECH_DRUNK, tooltip = L.SETTINGS_SPEECH_DRUNK_TIP,
    onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { speechDrunk = value }) end })
  widgets.speechHurt = UI.Toggle(group.frame, { label = L.SETTINGS_SPEECH_HURT, tooltip = L.SETTINGS_SPEECH_HURT_TIP,
    onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { speechHurt = value }) end })
  widgets.effectsHeading = UI.Label(group.frame, { text = L.SETTINGS_VOICE_EFFECTS, color = "accent" })
  widgets.tongueHeading = UI.Label(group.frame, { text = L.SETTINGS_VOICE_TONGUE, color = "accent" })
  widgets.channelsHeading = UI.Label(group.frame, { text = L.SETTINGS_VOICE_CHANNELS, color = "accent" })
  widgets.keepCaption = UI.Label(group.frame, { text = L.SETTINGS_KEEP_WORDS, wrap = true })
  widgets.keep = listEdit(group, "keepWords", L.SETTINGS_KEEP_WORDS_TIP, 1400)
  widgets.mannerCaption = UI.Label(group.frame, { text = L.SETTINGS_MANNER, wrap = true })
  widgets.manner = UI.Dropdown(group.frame, { width = WIDGET_W, tooltip = L.SETTINGS_MANNER_TIP, options = {
    { value = "none", text = L.SETTINGS_MANNER_NONE }, { value = "stutter", text = L.SETTINGS_MANNER_STUTTER },
    { value = "lisp", text = L.SETTINGS_MANNER_LISP }, { value = "hiss", text = L.SETTINGS_MANNER_HISS },
    { value = "growl", text = L.SETTINGS_MANNER_GROWL },
  }, onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { manner = value }) end })
  widgets.mannerLevelCaption = UI.Label(group.frame, { text = L.SETTINGS_MANNER_LEVEL, wrap = true })
  widgets.mannerLevel = UI.Segmented(group.frame, { tooltip = L.SETTINGS_MANNER_LEVEL_TIP, options = {
    { value = 0, text = L.SETTINGS_MANNER_OFF }, { value = 1, text = L.SETTINGS_MANNER_LIGHT },
    { value = 2, text = L.SETTINGS_MANNER_MODERATE }, { value = 3, text = L.SETTINGS_MANNER_FULL },
  }, onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { mannerLevel = value or 0 }) end })
  widgets.tongue = UI.Toggle(group.frame, { label = L.SETTINGS_TONGUE, tooltip = L.SETTINGS_TONGUE_TIP,
    onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { tongueOn = value }) end })
  widgets.tongueNameCaption = UI.Label(group.frame, { text = L.SETTINGS_TONGUE_NAME, wrap = true })
  widgets.tongueName = wordEdit(group, "tongueName", L.SETTINGS_TONGUE_NAME_TIP)
  widgets.tongueWordsCaption = UI.Label(group.frame, { text = L.SETTINGS_TONGUE_WORDS, wrap = true })
  widgets.tongueWords = listEdit(group, "tongueWords", L.SETTINGS_TONGUE_WORDS_TIP,
    ns.Schema.MAX_TONGUE_WORDS * (ns.Schema.MAX_TONGUE_WORD + 2))
  widgets.tongueCodeCaption = UI.Label(group.frame, { text = L.SETTINGS_TONGUE_CODE, wrap = true })
  widgets.tongueCode = UI.Edit(group.frame, { width = WIDGET_W, maxBytes = 11000, onEnter = function()
    local text = widgets.tongueCode:get()
    local read = ns.ShareCode.readTongue(text)
    widgets.tongueError = nil
    if not read then widgets.tongueError = L.DIALECT_SHARE_BAD; S.refresh(); return end
    ns.Store.updateVoice(ns.Store.voice().key, { tongueName = read.name, tongueWords = read.words, tongueRules = read.rules })
  end })
  UI.Tooltip.attach(widgets.tongueCode.frame, L.SETTINGS_TONGUE_CODE_TIP)
  widgets.tongueShare = UI.Button(group.frame, { text = L.SETTINGS_TONGUE_SHARE, kind = "plain", tooltip = L.SETTINGS_TONGUE_SHARE_TIP,
    onClick = function()
      local voice = ns.Store.voice()
      local code, err = ns.ShareCode.tongueCode(voice.tongueName, voice.tongueWords, voice.tongueRules)
      widgets.tongueError = err
      widgets.tongueCode:set(code or "")
      S.refresh()
    end })
  -- The tongue's own page: every word rule, with a search, paste, share code and a live preview.
  widgets.openTongue = UI.Button(group.frame, { text = L.TONGUE_OPEN, kind = "plain", tooltip = L.TONGUE_OPEN_TIP,
    onClick = function() ns.Window.open("tongue") end })
  widgets.tongueNotice = UI.Label(group.frame, { color = "danger", wrap = true })
  widgets.tongueNotice.frame:Hide()
  widgets.tongueLearn = UI.Toggle(group.frame, { label = L.SETTINGS_TONGUE_LEARN, tooltip = L.SETTINGS_TONGUE_LEARN_TIP,
    onChange = function(value) ns.Store.setTongueLearn(value) end })
  widgets.dialectStrengthCaption = UI.Label(group.frame, { text = L.SETTINGS_DIALECT_STRENGTH, wrap = true })
  local startVoice = ns.Store.voice()
  widgets.dialectStrength = UI.Slider(group.frame, { min = 0, max = 100, step = 5, format = L.MOMENT_CHANCE_FORMAT, width = WIDGET_W,
    value = (startVoice and startVoice.dialectStrength) or 100, tooltip = L.SETTINGS_DIALECT_STRENGTH_TIP,
    onChange = function(value) ns.Store.updateVoice(ns.Store.voice().key, { dialectStrength = value }) end })
  widgets.dialectChecks = {}
  for _, entry in ipairs({
    { "say", L.SETTINGS_DIALECT_CH_SAY }, { "emote", L.SETTINGS_DIALECT_CH_EMOTE },
    { "group", L.SETTINGS_DIALECT_CH_GROUP }, { "guild", L.SETTINGS_DIALECT_CH_GUILD },
    { "whisper", L.SETTINGS_DIALECT_CH_WHISPER },
  }) do
    local key = entry[1]
    widgets.dialectChecks[key] = UI.Toggle(group.frame, { label = entry[2], onChange = function(value)
      local voice = ns.Store.voice()
      local channels = {}
      for k, v in pairs(voice.dialectChannels or {}) do channels[k] = v end
      channels[key] = value
      ns.Store.updateVoice(voice.key, { dialectChannels = channels })
    end })
  end
  widgets.classes = UI.Toggle(group.frame, { label = L.SETTINGS_CLASS_SCENES, tooltip = L.SETTINGS_CLASS_SCENES_TIP,
    onChange = function(value)
      ns.Premades.setClassSet(value)
      widgets.classes:set(ns.Premades.hasClassSet())
    end })

  function group.refresh()
    local active = ns.Store.voice()
    if widgets.shownVoice ~= active.key then
      widgets.shownVoice, widgets.tongueError = active.key, nil
      widgets.tongueCode.edit:ClearFocus()
      widgets.tongueCode:set("")
    end
    local voices = ns.Store.voices()
    for i, voice in ipairs(voices) do
      local card = voiceCard(group, i)
      card.voiceKey = voice.key
      card:setTitle(inert(voice.name))
      card:setCaption(voiceSummary(voice))
      local dialect = ns.Dialect.known(voice.dialect) and voice.dialect or "none"
      for _, entry in ipairs(ns.Dialect.list()) do
        if entry.name == dialect then card.stageText:SetText(entry.label) break end
      end
      card:setSelected(voice.key == active.key)
      card.frame:Show()
    end
    for i = #voices + 1, #widgets.cards do widgets.cards[i].frame:Hide(); widgets.cards[i].voiceKey = nil end
    local exists = false
    for i, voice in ipairs(voices) do
      local row = voiceRow(group, i)
      row.voiceKey, row.voiceName = voice.key, voice.name
      local inUse = voice.key == active.key
      row.nameText:SetText(inUse and L("VOICE_IN_USE_TAG", inert(voice.name)) or inert(voice.name))
      row.use:setEnabled(not inUse)
      row.delete:setEnabled(not inUse)
      local editing = voice.key == renaming
      if editing then exists = true end
      if editing and not row.edit.edit:HasFocus() then row.edit:set(voice.name) end
      row.edit.frame:SetShown(editing)
      row.nameText:SetShown(not editing)
      row.frame:Show()
    end
    for i = #voices + 1, #widgets.rows do widgets.rows[i].frame:Hide(); widgets.rows[i].voiceKey = nil end
    if not exists then renaming = nil end
    widgets.words:setText(L("SETTINGS_WORDS_FOR", inert(active.name)))
    if not widgets.fallback.edit:HasFocus() then widgets.fallback:set(active.fallbackTarget) end
    if not widgets.honorific.edit:HasFocus() then widgets.honorific:set(active.neutralHonorific) end
    widgets.personality:set(ns.Personality.known(active.personality) and active.personality or "none")
    widgets.personalityProfile:set(active.personalityFromProfile == true)
    local now, from = ns.Personality.effective(active)
    widgets.personalityNowShown = from == "profile"
    if from == "profile" then widgets.personalityNow:setText(L("SETTINGS_PERSONALITY_NOW", ns.Personality.label(now)))
    else widgets.personalityNow.frame:Hide() end
    widgets.dialect:set(ns.Dialect.known(active.dialect) and active.dialect or "none")
    widgets.dialectAccept:set(active.dialectAccept == true)
    widgets.dialectLive:set(active.dialectLive == true)
    widgets.speechDrunk:set(active.speechDrunk == true)
    widgets.speechHurt:set(active.speechHurt == true)
    if not widgets.keep.edit:HasFocus() then widgets.keep:set(joined(active.keepWords)) end
    widgets.manner:set(active.manner or "none")
    widgets.mannerLevel:set(active.mannerLevel or 0)
    widgets.tongue:set(active.tongueOn == true)
    if not widgets.tongueName.edit:HasFocus() then widgets.tongueName:set(active.tongueName or "") end
    if not widgets.tongueWords.edit:HasFocus() then widgets.tongueWords:set(joined(active.tongueWords)) end
    widgets.tongueNotice.frame:SetShown(widgets.tongueError ~= nil)
    if widgets.tongueError then widgets.tongueNotice:setText(widgets.tongueError) end
    local char = ns.Store.char()
    widgets.tongueLearn:set(not char or char.tongueLearn ~= false)
    if not widgets.dialectStrength.dragging then widgets.dialectStrength:set(active.dialectStrength or 100) end
    local channels = active.dialectChannels or {}
    for key, check in pairs(widgets.dialectChecks) do
      local value = channels[key]
      if value == nil then value = key ~= "whisper" end
      check:set(value)
    end
    local classes = classesShown()
    widgets.classes.frame:SetShown(classes)
    if classes then widgets.classes:set(ns.Premades.hasClassSet()) end
  end

  -- The voice cards across the top of the group, as many to a row as fit at the card width.
  local function layoutCards(group, width, y)
    local gap = Theme.metric("gap")
    local cardW, cardH = Theme.metric("cardW"), Theme.metric("cardH")
    local cols = math.max(1, math.floor((width + gap) / (cardW + gap)))
    local colW = (width - (cols - 1) * gap) / cols
    local shown = 0
    for _, card in ipairs(widgets.cards) do if card.frame:IsShown() then shown = shown + 1 end end
    for i, card in ipairs(widgets.cards) do
      if card.frame:IsShown() then
        card.width = colW
        card:paint()
        put(group, card.frame, ((i - 1) % cols) * (colW + gap), y + math.floor((i - 1) / cols) * (cardH + gap))
      end
    end
    if shown > 0 then y = y + math.ceil(shown / cols) * (cardH + gap) end
    return y
  end

  function group.layout(width)
    local gap, rowH = Theme.metric("gap"), Theme.metric("row")
    local y = start(group)
    y = layoutCards(group, width, y)
    for _, row in ipairs(widgets.rows) do
      if row.frame:IsShown() then
        UI.font(row.nameText, "body")
        row.nameText:SetTextColor(Theme.color("ink"))
        local buttonsW = 0
        for _, button in ipairs(row.buttons) do buttonsW = buttonsW + button.frame:GetWidth() + gap end
        local nameW = width - buttonsW
        local height = rowH
        local buttonY, buttonX = 0, nameW + gap
        local under = nameW < NAME_MIN_W   -- the buttons go under the name, on as many lines as need be
        if under then
          nameW, buttonY, buttonX, height = width, rowH + gap / 2, 0, 2 * rowH + gap / 2
        end
        row.nameText:ClearAllPoints()
        row.nameText:SetPoint("TOPLEFT", row.frame, "TOPLEFT", 0, -(rowH - fontSize(row.nameText)) / 2)
        row.nameText:SetWidth(math.max(1, nameW - gap))
        row.edit.width = math.max(1, nameW - gap)
        row.edit:paint()
        row.edit.frame:ClearAllPoints()
        row.edit.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", 0, 0)
        for _, button in ipairs(row.buttons) do
          local buttonW = button.frame:GetWidth()
          if under and buttonX > 0 and buttonX + buttonW > width then
            buttonX, buttonY, height = 0, buttonY + rowH + gap / 2, height + rowH + gap / 2
          end
          button.frame:ClearAllPoints()
          button.frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", buttonX, -buttonY)
          buttonX = buttonX + buttonW + gap
        end
        row.frame:SetSize(width, height)
        y = line(group, row.frame, y)
      end
    end
    if widgets.error.frame:IsShown() then y = para(group, widgets.error, width, y) end
    y = line(group, widgets.add.frame, y)
    y = para(group, widgets.words, width, y)
    widgets.fallback.width = math.min(WORD_W, width); widgets.fallback:paint()
    widgets.honorific.width = math.min(WORD_W, width); widgets.honorific:paint()
    y = pair(group, widgets.fallbackCaption, widgets.fallback.frame, width, y)
    y = pair(group, widgets.honorificCaption, widgets.honorific.frame, width, y)
    widgets.personality.width = math.min(WIDGET_W, width); widgets.personality:paint()
    y = pair(group, widgets.personalityCaption, widgets.personality.frame, width, y)
    y = line(group, widgets.personalityProfile.frame, y)
    if widgets.personalityNowShown then y = para(group, widgets.personalityNow, width, y) end
    y = line(group, widgets.effectsHeading.frame, y + gap)
    widgets.dialect.width = math.min(WIDGET_W, width); widgets.dialect:paint()
    y = pair(group, widgets.dialectCaption, widgets.dialect.frame, width, y)
    widgets.dialectStrength.width = math.min(WIDGET_W, width); widgets.dialectStrength:paint()
    y = pair(group, widgets.dialectStrengthCaption, widgets.dialectStrength.frame, width, y)
    y = line(group, widgets.openDialect.frame, y)
    y = line(group, widgets.dialectAccept.frame, y)
    y = line(group, widgets.dialectLive.frame, y)
    y = line(group, widgets.speechDrunk.frame, y)
    y = line(group, widgets.speechHurt.frame, y)
    widgets.keep.width = math.min(WIDGET_W, width); widgets.keep:paint()
    y = pair(group, widgets.keepCaption, widgets.keep.frame, width, y)
    widgets.manner.width = math.min(WIDGET_W, width); widgets.manner:paint()
    y = pair(group, widgets.mannerCaption, widgets.manner.frame, width, y)
    widgets.mannerLevel.width = math.min(WIDGET_W, width); widgets.mannerLevel:paint()
    y = pair(group, widgets.mannerLevelCaption, widgets.mannerLevel.frame, width, y)
    y = line(group, widgets.tongueHeading.frame, y + gap)
    y = line(group, widgets.tongue.frame, y)
    widgets.tongueName.width = math.min(WORD_W, width); widgets.tongueName:paint()
    y = pair(group, widgets.tongueNameCaption, widgets.tongueName.frame, width, y)
    widgets.tongueWords.width = math.min(WIDGET_W, width); widgets.tongueWords:paint()
    y = pair(group, widgets.tongueWordsCaption, widgets.tongueWords.frame, width, y)
    widgets.tongueCode.width = math.min(WIDGET_W, width); widgets.tongueCode:paint()
    y = pair(group, widgets.tongueCodeCaption, widgets.tongueCode.frame, width, y)
    y = line(group, widgets.tongueShare.frame, y)
    y = line(group, widgets.openTongue.frame, y)
    if widgets.tongueNotice.frame:IsShown() then y = para(group, widgets.tongueNotice, width, y) end
    y = line(group, widgets.tongueLearn.frame, y)
    y = line(group, widgets.channelsHeading.frame, y + gap)
    for _, key in ipairs(DIALECT_CHANNELS) do
      y = line(group, widgets.dialectChecks[key].frame, y)
    end
    if widgets.classes.frame:IsShown() then y = line(group, widgets.classes.frame, y) end
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- Speaking outdoors
----------------------------------------------------------------------------------------------------

local function buildOutdoors()
  local group = addGroup("outdoors", L.SETTINGS_OUTDOORS)
  local widgets = {}
  S.outdoors = widgets
  widgets.why = UI.Label(group.frame, { text = L.SETTINGS_OUTDOORS_WHY, color = "muted", wrap = true })
  widgets.waitCaption = UI.Label(group.frame, { text = L.SETTINGS_WAIT, wrap = true })
  widgets.wait = UI.Slider(group.frame, { min = 1, max = ns.Schema.PRIME_EXPIRY_MAX, step = 1, format = L.SETTINGS_WAIT_FORMAT, width = WIDGET_W,
    value = ns.Store.settings().primeExpiry, onChange = function(value) ns.Store.setPrimeExpiry(value) end })
  widgets.speakKey = UI.Toggle(group.frame, { label = L.SETTINGS_SPEAK_KEY, tooltip = L.SETTINGS_SPEAK_KEY_TIP,
    onChange = function(value) ns.Store.setSpeakKey(value) end })
  widgets.binding = UI.Label(group.frame, { color = "muted", wrap = true })

  function group.refresh()
    local settings = ns.Store.settings()
    if not widgets.wait.dragging then widgets.wait:set(settings.primeExpiry) end
    widgets.speakKey:set(settings.speakKey)
    local key = ns.Client.bindingText("MUMMER_SPEAK")
    widgets.binding:setText(key and L("SETTINGS_SPEAK_BOUND", key) or L.SETTINGS_SPEAK_UNBOUND)
  end

  function group.layout(width)
    local y = start(group)
    y = para(group, widgets.why, width, y)
    widgets.wait.width = math.min(WIDGET_W, width); widgets.wait:paint()
    y = pair(group, widgets.waitCaption, widgets.wait.frame, width, y)
    y = line(group, widgets.speakKey.frame, y)
    y = para(group, widgets.binding, width, y)
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- Look
----------------------------------------------------------------------------------------------------

local function themeOptions()
  local out = { { value = "auto", text = L.THEME_AUTO } }
  for _, theme in ipairs(ns.Theme.list()) do out[#out + 1] = { value = theme.name, text = theme.label } end
  return out
end

-- Paint a theme card's stage with the colors of the theme it picks: a page band, an accent
-- stripe and an ink line, drawn from that theme's own definition (for "auto", the theme the
-- client is drawing now). Called again on refresh, as "auto" follows the current theme.
local function paintThemeStage(entry)
  local def = entry.value == "auto" and ns.Theme.get(ns.Theme.current()) or ns.Theme.get(entry.value)
  local colors = def and def.colors
  if not colors then return end
  UI.fill(entry.band, colors.page[1], colors.page[2], colors.page[3], colors.page[4] or 1)
  UI.fill(entry.stripe, colors.accent[1], colors.accent[2], colors.accent[3], colors.accent[4] or 1)
  UI.fill(entry.lineSwatch, colors.ink[1], colors.ink[2], colors.ink[3], colors.ink[4] or 1)
end

-- The Look half of the Look & Wheel tab's builder (buildWheel below is the Wheel half).
local function buildLook()
  local group = addGroup("look", L.SETTINGS_LOOK)
  local widgets = {}
  S.look = widgets
  widgets.themeCaption = UI.Label(group.frame, { text = L.SETTINGS_THEME, wrap = true })
  -- The themes are selector cards, one per choice themeOptions() offers ("auto" first, then
  -- every registered theme, EllesmereUI's included when its skin is there): a stage painted
  -- in that theme's own colors, its name, and a line about it. Picking one uses it at once.
  widgets.themeCards = {}
  for _, option in ipairs(themeOptions()) do
    local entry = { value = option.value }
    entry.card = UI.Card(group.frame, { title = option.text, caption = L["THEME_CAPTION_" .. option.value:upper()] or "",
      onClick = function() ns.Theme.use(option.value) end,
      stage = function(stage)
        entry.band = stage:CreateTexture(nil, "BACKGROUND")
        entry.band:SetAllPoints(stage)
        entry.stripe = stage:CreateTexture(nil, "ARTWORK")
        entry.stripe:SetPoint("BOTTOMLEFT", stage, "BOTTOMLEFT", 0, 0)
        entry.stripe:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", 0, 0)
        entry.stripe:SetHeight(6)
        entry.lineSwatch = stage:CreateTexture(nil, "ARTWORK")
        entry.lineSwatch:SetPoint("TOPLEFT", stage, "TOPLEFT", 8, -8)
        entry.lineSwatch:SetSize(44, 4)
      end })
    widgets.themeCards[#widgets.themeCards + 1] = entry
  end
  widgets.scaleCaption = UI.Label(group.frame, { text = L.SETTINGS_SCALE, wrap = true })
  widgets.scale = UI.Slider(group.frame, { min = 0.6, max = 1.5, step = 0.05, format = L.SETTINGS_SCALE_FORMAT, width = WIDGET_W,
    value = ns.Store.settings().window.scale, onChange = function(value)
      -- The window grows or shrinks under the mouse: while the thumb is held the size waits.
      if widgets.scale.dragging then pendingScale = value else ns.Window.setScale(value) end
    end })
  -- However the drag ends (let go, the release found a frame late, the page hidden), the size
  -- dragged to is put in force; hiding forgets anything still waiting.
  widgets.scale.onDragEnd = function()
    local value = pendingScale
    pendingScale = nil
    if value then ns.Window.setScale(value) end
  end
  widgets.scale.frame:HookScript("OnHide", Guard.wrap(function() pendingScale = nil end, "Settings.scaleHide"))
  widgets.primeCard = UI.Toggle(group.frame, { label = L.SETTINGS_PRIME_CARD, tooltip = L.SETTINGS_PRIME_CARD_TIP,
    onChange = function(value) ns.Store.setSetting("primeCard", value) end })
  widgets.minimap = UI.Toggle(group.frame, { label = L.SETTINGS_MINIMAP, onChange = function(value)
    if ns.Launcher then ns.Launcher.setHidden(not value) else ns.Store.setMinimap({ hidden = not value }) end
  end })
  widgets.hideInCombat = UI.Toggle(group.frame, { label = L.SETTINGS_HIDE_IN_COMBAT, onChange = function(value)
    ns.Store.setHideInCombat(value)
  end })

  function group.refresh()
    local settings = ns.Store.settings()
    local choice = ns.Theme.setting()
    if choice ~= "auto" and not ns.Theme.available(choice) then choice = "auto" end
    for _, entry in ipairs(widgets.themeCards) do
      entry.card:setSelected(entry.value == choice)
      paintThemeStage(entry)
    end
    if not widgets.scale.dragging and not pendingScale then widgets.scale:set(settings.window.scale) end
    widgets.primeCard:set(settings.primeCard ~= false)
    widgets.minimap:set(not settings.minimapHidden)
    widgets.hideInCombat:set(settings.hideInCombat == true)
  end

  function group.layout(width)
    local gap = Theme.metric("gap")
    local y = start(group)
    y = para(group, widgets.themeCaption, width, y)
    -- The cards flow across the width, as many to a row as fit, each the theme's card size.
    local cardW = math.min(Theme.metric("cardW"), width)
    local perRow = math.max(1, math.floor((width + gap) / (cardW + gap)))
    for i, entry in ipairs(widgets.themeCards) do
      entry.card.width = cardW
      entry.card:paint()
      local col = (i - 1) % perRow
      if col == 0 and i > 1 then y = y + Theme.metric("cardH") + gap end
      put(group, entry.card.frame, col * (cardW + gap), y)
    end
    if #widgets.themeCards > 0 then y = y + Theme.metric("cardH") + gap end
    widgets.scale.width = math.min(WIDGET_W, width); widgets.scale:paint()
    y = pair(group, widgets.scaleCaption, widgets.scale.frame, width, y)
    y = line(group, widgets.primeCard.frame, y)
    y = line(group, widgets.minimap.frame, y)
    y = line(group, widgets.hideInCombat.frame, y)
    return y
  end
end

local function buildWheel()
  local group = addGroup("wheel", L.NAV_WHEEL)
  local widgets = {}
  S.wheel = widgets
  local card = CreateFrame("Frame", nil, group.frame)
  UI.border(card, "line", "chip", nil, 1)
  local diagram = CreateFrame("Frame", nil, card)
  diagram:SetSize(104, 104)
  diagram:SetPoint("TOP", card, "TOP", 0, -Theme.metric("pad"))
  widgets.preview = UI.Compass(diagram, 34, true)
  local title = UI.Label(card, { font = "head", color = "chipInk", wrap = true, justify = "CENTER" })
  local binding = UI.Label(card, { color = "ink", wrap = true, justify = "CENTER" })
  widgets.edit = UI.Button(card, { text = L.SETTINGS_WHEEL_EDIT, onClick = function() ns.Window.open("wheel") end })
  widgets.bind = UI.Button(card, { text = L.WHEELVIEW_SET_KEY, kind = "plain", onClick = function() ns.WheelView.chooseKey() end })
  local actions = CreateFrame("Frame", nil, card)
  local buttons = { widgets.edit, widgets.bind }
  widgets.title, widgets.binding = title, binding
  widgets.wheelScaleCaption = UI.Label(group.frame, { text = L.SETTINGS_WHEEL_SCALE, wrap = true })
  widgets.wheelScale = UI.Slider(group.frame, { min = 0.6, max = 1.5, step = 0.05, format = L.SETTINGS_SCALE_FORMAT,
    width = WIDGET_W, value = ns.Store.settings().wheelScale, onChange = function(value)
      ns.Store.setWheelScale(value)
    end })
  widgets.wheelTapCaption = UI.Label(group.frame, { text = L.SETTINGS_WHEEL_TAP, wrap = true })
  widgets.wheelTap = UI.Segmented(group.frame, { width = WIDGET_W, tooltip = L.SETTINGS_WHEEL_TAP_TIP, options = {
    { value = "play", text = L.SETTINGS_WHEEL_TAP_PLAY }, { value = "stay", text = L.SETTINGS_WHEEL_TAP_STAY },
  }, onChange = function(value) ns.Store.setSetting("wheelTap", value) end })
  widgets.pageRing = UI.Toggle(group.frame, { label = L.SETTINGS_PAGE_RING, tooltip = L.SETTINGS_PAGE_RING_TIP,
    onChange = function(value) ns.Store.setSetting("wheelPageRing", value) end })
  widgets.reduceMotion = UI.Toggle(group.frame, { label = L.SETTINGS_WHEEL_MOTION, tooltip = L.SETTINGS_WHEEL_MOTION_TIP,
    onChange = function(value) ns.Store.setSetting("reduceMotion", value) end })
  function group.refresh()
    local settings = ns.Store.settings()
    if not widgets.wheelScale.dragging then widgets.wheelScale:set(settings.wheelScale) end
    widgets.wheelTap:set(settings.wheelTap)
    widgets.pageRing:set(settings.wheelPageRing ~= false)
    widgets.reduceMotion:set(settings.reduceMotion)
    local pages = ns.Store.voice().wheel.pages
    local index = math.min(ns.WheelView.page, #pages)
    local page = pages[index]
    local count = 0
    for i = 1, 8 do if page[i] then count = count + 1 end end
    local name = ns.Store.pageName(index) or L("WHEEL_PAGE", index)
    title:setText(L("SETTINGS_WHEEL_POSITION", inert(name), count))
    local key = ns.Client.bindingText("MUMMER_WHEEL")
    binding:setText(key and L("WHEELVIEW_KEY", key) or L.WHEELVIEW_UNBOUND)
    widgets.preview:populate(page)
    -- The preview follows the wheel scale setting, but never past what the diagram box holds:
    -- the outermost nodes orbit at the radius and are 9 across.
    local fit = math.min(diagram:GetWidth(), diagram:GetHeight()) / 2 - 5
    widgets.preview:layout(math.min(30 * settings.wheelScale, fit))
    widgets.preview.inner:SetShown(#pages > 1 and settings.wheelPageRing)
    if settings.reduceMotion then
      widgets.preview:focus(nil)
      S.body:SetScript("OnUpdate", nil)
      S.body:SetAlpha(1)
    end
  end
  function group.layout(width)
    local gap, pad = Theme.metric("gap"), Theme.metric("pad")
    local y = start(group)
    local room = math.max(1, width - 2 * pad)
    -- The wheel above its name and key, and the buttons under them, all centered in the card.
    diagram:ClearAllPoints()
    diagram:SetPoint("TOP", card, "TOP", 0, -pad)
    title:setWidth(room)
    title.frame:ClearAllPoints()
    title.frame:SetPoint("TOP", diagram, "BOTTOM", 0, -gap)
    binding:setWidth(room)
    binding.frame:ClearAllPoints()
    binding.frame:SetPoint("TOP", title.frame, "BOTTOM", 0, -gap)
    actions:ClearAllPoints()
    actions:SetPoint("TOP", binding.frame, "BOTTOM", 0, -gap)
    actions:SetWidth(room)
    local h = ns.ScenePage.flow(actions, buttons, room, 0, gap, true)
    actions:SetHeight(h)
    card:SetSize(width, 2 * pad + diagram:GetHeight() + 3 * gap + title.frame:GetHeight()
      + binding.frame:GetHeight() + h)
    y = line(group, card, y) + gap
    widgets.wheelScale.width = math.min(WIDGET_W, width); widgets.wheelScale:paint()
    y = pair(group, widgets.wheelScaleCaption, widgets.wheelScale.frame, width, y)
    widgets.wheelTap.width = math.min(WIDGET_W, width); widgets.wheelTap:paint()
    y = pair(group, widgets.wheelTapCaption, widgets.wheelTap.frame, width, y)
    y = line(group, widgets.pageRing.frame, y)
    return line(group, widgets.reduceMotion.frame, y)
  end
end

----------------------------------------------------------------------------------------------------
-- Favorite scenes: one place per scene key, each shown in the minimap's quick menu
----------------------------------------------------------------------------------------------------

local function sceneOptions()
  local out = { { value = 0, text = L.SETTINGS_FAVOURITE_NONE } }
  for _, scene in ipairs(ns.Store.voice().scenes) do out[#out + 1] = { value = scene.id, text = inert(scene.name) } end
  return out
end

local function buildFavourites()
  local group = addGroup("favourites", L.SETTINGS_FAVOURITES)
  local widgets = { rows = {} }
  S.favourites = widgets
  widgets.why = UI.Label(group.frame, { text = L.SETTINGS_FAVOURITES_WHY, color = "muted", wrap = true })
  for n = 1, ns.Schema.SCENE_KEYS do
    local row = {}
    row.caption = UI.Label(group.frame, { wrap = true })
    row.pick = UI.Dropdown(group.frame, { width = WIDGET_W, options = sceneOptions, onChange = function(value)
      ns.Store.setSceneKey(n, value ~= 0 and value or false)
    end })
    widgets.rows[n] = row
  end

  function group.refresh()
    local keys = ns.Store.sceneKeys()
    for n, row in ipairs(widgets.rows) do
      local key = ns.Client.bindingText("MUMMER_SCENE_" .. n)
      row.caption:setText(key and L("SETTINGS_FAVOURITE_KEY", n, key) or L("SETTINGS_FAVOURITE_UNBOUND", n))
      local id = keys[n]
      row.pick:set(id and ns.Store.scene(id) and id or 0)
    end
  end

  function group.layout(width)
    local gap = Theme.metric("gap")
    local y = start(group)
    y = para(group, widgets.why, width, y)
    if width < 2 * CELL_MIN_W then   -- no room for two: one column, caption beside its pick
      for _, row in ipairs(widgets.rows) do
        row.pick.width = math.min(WIDGET_W, width); row.pick:paint()
        y = pair(group, row.caption, row.pick.frame, width, y)
      end
      return y
    end
    -- Two columns of slots: in each cell the key's caption over its scene pick.
    local cellW = math.floor((width - gap) / 2)
    local pairH = 0
    for i, row in ipairs(widgets.rows) do
      local col = (i - 1) % 2
      if col == 0 and i > 1 then
        y = y + pairH + gap
        pairH = 0
      end
      local x = col * (cellW + gap)
      row.caption:setWidth(cellW)
      put(group, row.caption.frame, x, y)
      row.pick.width = math.min(WIDGET_W, cellW); row.pick:paint()
      put(group, row.pick.frame, x, y + row.caption.frame:GetHeight() + gap)
      local cellH = row.caption.frame:GetHeight() + gap + row.pick.frame:GetHeight()
      if cellH > pairH then pairH = cellH end
    end
    if pairH > 0 then y = y + pairH + gap end
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- A voice for each kind of place (Core/Places.lua)
----------------------------------------------------------------------------------------------------

local PLACE_LABELS = { world = "SETTINGS_PLACE_WORLD", dungeon = "SETTINGS_PLACE_DUNGEON", raid = "SETTINGS_PLACE_RAID",
  pvp = "SETTINGS_PLACE_PVP" }

local function placeVoiceOptions()
  local out = { { value = false, text = L.SETTINGS_PLACE_KEEP } }
  for _, voice in ipairs(ns.Store.voices()) do out[#out + 1] = { value = voice.key, text = inert(voice.name) } end
  return out
end

local function buildPlaces()
  local group = addGroup("places", L.SETTINGS_PLACES)
  local widgets = { rows = {} }
  S.places = widgets
  widgets.why = UI.Label(group.frame, { text = L.SETTINGS_PLACES_WHY, color = "muted", wrap = true })
  for _, kind in ipairs(ns.Places.KINDS) do
    local row = { kind = kind }
    row.caption = UI.Label(group.frame, { text = L[PLACE_LABELS[kind]], wrap = true })
    row.pick = UI.Dropdown(group.frame, { width = WIDGET_W, options = placeVoiceOptions, onChange = function(value)
      ns.Places.pick(kind, value or nil)
    end })
    widgets.rows[#widgets.rows + 1] = row
  end

  function group.refresh()
    for _, row in ipairs(widgets.rows) do row.pick:set(ns.Places.voiceFor(row.kind) or false) end
  end

  function group.layout(width)
    local y = start(group)
    y = para(group, widgets.why, width, y)
    for _, row in ipairs(widgets.rows) do
      row.pick.width = math.min(WIDGET_W, width); row.pick:paint()
      y = pair(group, row.caption, row.pick.frame, width, y)
    end
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- Share and About
----------------------------------------------------------------------------------------------------

local function buildShare()
  local group = addGroup("share", L.SETTINGS_SHARE)
  local widgets = {}
  S.share = widgets
  widgets.why = UI.Label(group.frame, { text = L.SETTINGS_SHARE_WHY, color = "muted", wrap = true })
  widgets.export = UI.Button(group.frame, { text = L.SETTINGS_EXPORT, kind = "primary", onClick = function()
    local text, err = ns.Pack.exportVoice(ns.Store.voice().key)
    if not text then print(err or L.EXPORT_FAILED) return end
    ns.Bus.emit("ui.export", text)
  end })
  widgets.import = UI.Button(group.frame, { text = L.SETTINGS_IMPORT, kind = "plain", onClick = function()
    ns.Bus.emit("ui.import")
  end })
  function group.refresh() end
  function group.layout(width)
    local gap = Theme.metric("gap")
    local y = start(group)
    y = para(group, widgets.why, width, y)
    local exportW = widgets.export.frame:GetWidth()
    put(group, widgets.export.frame, 0, y)
    if exportW + gap + widgets.import.frame:GetWidth() <= width then
      put(group, widgets.import.frame, exportW + gap, y)
    else
      y = y + widgets.export.frame:GetHeight() + gap
      put(group, widgets.import.frame, 0, y)
    end
    return y + widgets.import.frame:GetHeight() + gap
  end
end

local function buildTroubleshooting()
  local group = addGroup("troubleshooting", L.SETTINGS_TROUBLESHOOTING)
  local widgets = {}
  S.troubleshooting = widgets
  widgets.why = UI.Label(group.frame, { text = L.SETTINGS_TROUBLESHOOTING_WHY, color = "muted", wrap = true })
  widgets.debug = UI.Toggle(group.frame, { label = L.SETTINGS_DEBUG, tooltip = L.SETTINGS_DEBUG_TIP,
    onChange = function(value) ns.Store.setDebug(value) end })
  widgets.report = UI.Button(group.frame, { text = L.SETTINGS_REPORT, kind = "plain", tooltip = L.SETTINGS_REPORT_TIP,
    onClick = function() ns.Debug.report() end })
  function group.refresh()
    widgets.debug:set(ns.Store.settings().debug)
  end
  function group.layout(width)
    local y = start(group)
    y = para(group, widgets.why, width, y)
    y = line(group, widgets.debug.frame, y)
    y = line(group, widgets.report.frame, y)
    return y
  end
end

local function buildAbout()
  local group = addGroup("about", L.SETTINGS_ABOUT)
  local widgets = {}
  S.about = widgets
  widgets.version = UI.Label(group.frame, { wrap = true })
  widgets.roadmap = UI.Label(group.frame, { text = L.ABOUT_ROADMAP, color = "muted", wrap = true })
  function group.refresh()
    widgets.version:setText(L("ABOUT_VERSION", inert(ns.Client.addonVersion())))
  end
  function group.layout(width)
    local y = start(group)
    y = para(group, widgets.version, width, y)
    y = para(group, widgets.roadmap, width, y)
    return y
  end
end

----------------------------------------------------------------------------------------------------
-- The page
----------------------------------------------------------------------------------------------------

-- How far the page can scroll: its height past the part in view.
local function scrollRange()
  return math.max(0, (S.body:GetHeight() or 0) - (S.scroll:GetHeight() or 0))
end

local function paintBar()
  local thumb = S.thumb
  local bodyH, view = S.body:GetHeight() or 0, S.scroll:GetHeight() or 0
  local maxScroll = scrollRange()
  if maxScroll <= 0 or view <= 0 then thumb:Hide() return end
  local thumbH = math.max(THUMB_MIN, view * view / bodyH)
  local offset = (S.scroll:GetVerticalScroll() / maxScroll) * (view - thumbH)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPLEFT", S.scroll, "TOPRIGHT", BAR_GAP, -offset)
  thumb:SetSize(BAR_W, thumbH)
  thumb:Show()
end

-- Scroll the page to offset (held inside what there is to scroll).
function Settings.scrollTo(offset)
  if not S.scroll then return end
  local maxScroll = scrollRange()
  if offset > maxScroll then offset = maxScroll end
  if offset < 0 then offset = 0 end
  S.scroll:SetVerticalScroll(offset)
  paintBar()
end

-- The group a region belongs to, by walking up its parents, or nil when it is on no group.
local function groupOf(region)
  local frame = region
  while frame do
    for _, name in ipairs(S.order) do
      if S.groups[name].frame == frame then return name end
    end
    if type(frame.GetParent) ~= "function" then return nil end
    frame = frame:GetParent()
  end
  return nil
end

-- Scroll so that a part of the page (a frame or region on it) is in view, its top first. A part on
-- another tab brings that tab to the front first, as a player going to it would.
function Settings.reveal(region)
  if not (S.scroll and region and region.GetTop) then return end
  local name = groupOf(region)
  if name and TAB_OF[name] and TAB_OF[name] ~= S.tab then Settings.selectTab(TAB_OF[name]) end
  local top, bodyTop = region:GetTop(), S.body:GetTop()
  if not (top and bodyTop) then return end
  local y = bodyTop - top
  local height = region:GetHeight() or 0
  local at, view = S.scroll:GetVerticalScroll(), S.scroll:GetHeight()
  if y < at then S.scrollTo(y)
  elseif y + height > at + view then S.scrollTo(math.min(y, y + height - view)) end
end

-- Bring a tab to the front: the page shows its groups from the top. The tab is remembered while
-- the addon runs, so leaving Settings and coming back finds it where it was left.
function Settings.selectTab(name)
  if not ALL_TAB_NAMES[name] then return end
  S.tab = name
  if S.scroll then S.scroll:SetVerticalScroll(0) end
  S.refresh()
end

-- Place the groups of the tab in front one under another and size the page to them. Every group
-- is laid out at the page's width, so a tab brought to the front is ready and a resize re-flows
-- them all; the groups of the other tabs wait hidden above the page.
function Settings.layout()
  if not S.frame then return end
  local width = S.scroll:GetWidth()
  if not width or width <= 0 then return end
  local pad = Theme.metric("pad")
  local inner = width - 2 * pad
  S.body:SetWidth(width)
  if S.tabs then
    local title = S.frameTitle
    local room = math.min(320, width - (title and title.frame:GetWidth() or 0) - 3 * pad)
    if room > 0 and S.tabs.width ~= room then S.tabs.width = room; S.tabs:paint() end
    S.tabs:set(S.tab)
  end
  local y = pad
  for _, name in ipairs(S.order) do
    local group = S.groups[name]
    local active = TAB_OF[name] == S.tab
    if active or group.laidWidth ~= inner then
      -- Anchor before laying out, as the one-page page did: a group with no point gives its
      -- widgets no geometry to paint against (a slider would place its thumb blind).
      group.frame:ClearAllPoints()
      group.frame:SetPoint("TOPLEFT", S.body, "TOPLEFT", pad, active and -y or -pad)
      group.frame:SetWidth(inner)
      local height = math.max(1, tonumber(group.safeLayout(inner)) or 1)
      group.frame:SetHeight(height)
      group.laidWidth = inner
    end
    if active then
      group.frame:Show()
      group.top = y
      y = y + (group.frame:GetHeight() or 1) + pad
    else
      group.frame:Hide()
      group.top = nil
    end
  end
  S.body:SetHeight(math.max(1, y))
  if wanted and S.groups[wanted] then
    local section = wanted
    wanted = nil
    if S.groups[section].top then S.scrollTo(S.groups[section].top - pad) end
    if section == "wheel" then S.wheel.preview:focus(nil, true) end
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
  local bar = CreateFrame("Frame", nil, frame)
  bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  UI.border(bar, nil, "side")
  local title = UI.Label(bar, { text = L.NAV_PLACES_KEYS, font = "head" })
  S.frameTitle = title
  title.frame:SetPoint("LEFT", bar, "LEFT", Theme.metric("pad"), 0)
  scroll:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(BAR_W + BAR_GAP), 0)
  local body = CreateFrame("Frame", nil, scroll)
  S.body = body
  body:SetSize(1, 1)
  scroll:SetScrollChild(body)
  script(body, "OnHide", function()
    body:SetScript("OnUpdate", nil)
    body:SetAlpha(1)
    if renaming then renaming = nil; showError(nil) end
  end, "Settings.hide")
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
  buildPlaces()
  buildOutdoors()
  buildLook()
  buildWheel()
  buildFavourites()
  buildShare()
  buildTroubleshooting()
  buildAbout()
  local options = {}
  for _, tab in ipairs(TABS) do
    options[#options + 1] = { value = tab.name, text = tab.text }
  end
  S.tabs = UI.Segmented(bar, { options = options, tooltip = L.SETTINGS_SECTION,
    onChange = function(name) Settings.selectTab(name) end })
  S.tabs.frame:SetPoint("RIGHT", bar, "RIGHT", -Theme.metric("pad"), 0)
  for _, name in ipairs(S.order) do   -- wrapped once here, not on every draw
    local group = S.groups[name]
    group.safeLayout = Guard.wrap(group.layout, "Settings." .. name)
    group.safeRefresh = Guard.wrap(group.refresh, "Settings." .. name)
  end
  -- A key bound or unbound in the game's Key Bindings while the page is up shows at once.
  frame:RegisterEvent("UPDATE_BINDINGS")
  script(frame, "OnEvent", function()
    if frame:IsVisible() then
      S.groups.outdoors.safeRefresh()
      S.groups.favourites.safeRefresh()
      S.groups.wheel.safeRefresh()
      S.layout()
    end
  end, "Settings.bindings")
  UI.restyle(function()
    bar:SetHeight(Theme.metric("segH") + 2 * Theme.metric("gap"))
    UI.fillColor(S.thumb, "accent")
    for _, name in ipairs(S.order) do S.groups[name].laidWidth = nil end
  end)
  return frame
end

local fadeIn = Guard.wrap(function(body, elapsed)
  local alpha = math.min(1, body:GetAlpha() + elapsed * 2.5)
  body:SetAlpha(alpha)
  if alpha == 1 then body:SetScript("OnUpdate", nil) end
end, "Settings.transition")

-- Bring the page up; arg, a group's name ("incharacter"), brings that group's tab to the front
-- and scrolls to the group. With no arg the last visible tab stands, at its top.
function Settings.show(arg)
  if arg ~= nil and S.groups[arg] then
    S.tab = TAB_OF[arg] or S.tab
    wanted = arg
  else
    if not TAB_NAMES[S.tab] then S.tab = "places" end
    wanted = nil
    if S.scroll then S.scroll:SetVerticalScroll(0) end
  end
  S.refresh()
  if not ns.Store.settings().reduceMotion then
    S.body:SetAlpha(0.65)
    S.body:SetScript("OnUpdate", fadeIn)
  end
end

-- No listener for pacing.changed or persona.unlinked here: the window already refreshes the view in
-- front (Window.lua), and a second listener refreshed twice for each step of a slider's drag.

ns.Window.view("settings", { build = Settings.build, show = Settings.show, refresh = Settings.refresh })

ns.SettingsView = Settings
