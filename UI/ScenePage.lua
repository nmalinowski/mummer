local _, ns = ...

-- The scene page: the "scene" view of the window. One page that scrolls up and down: the header
-- (the scene's name, renamed in place; its icon, channel, default emote, cooldown, RP Currently
-- text, switch, Test, and a menu of icon, action bar button, Duplicate, Export and Delete), then
-- a segmented bar switching between the sections in the order they were added (Lines, When, On
-- the wheel), with the "just now" strip pinned under whichever section is showing. Sections
-- still plug in with ScenePage.section, exactly as they did when they were stacked; the bar
-- only chooses which one is on the page. Built on the window's first use of the view. Plain
-- frames only; a ScrollFrame clips the page. Lua 5.1 only.
local ScenePage = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2      -- the thin bar on the right that shows where the page is scrolled
local WHEEL_ROWS = 3             -- rows of page one turn of the mouse wheel scrolls
local CHANNEL_W, EMOTE_W, COOLDOWN_SLIDER_W, CURRENTLY_W = 100, 110, 132, 190
local THUMB_MIN = 16
local UNIT_GAP = 3               -- between the cooldown box and its unit
local NO_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"   -- a scene with no icon of its own

local CHANNELS = { "SAY", "YELL", "EMOTE", "PARTY", "RAID", "INSTANCE", "AUTO", "PET" }
local CHANNEL_TEXT = { SAY = "CHANNEL_SAY", YELL = "CHANNEL_YELL", EMOTE = "CHANNEL_EMOTE", PARTY = "CHANNEL_PARTY",
                       RAID = "CHANNEL_RAID", INSTANCE = "CHANNEL_INSTANCE", INSTANCE_CHAT = "CHANNEL_INSTANCE",
                       AUTO = "CHANNEL_AUTO", PET = "CHANNEL_PET" }

local sections = {}   -- { name, build, part } in the order added
local PINNED = { justnow = true }   -- sections that stay under the bar, never a segment of it
local current         -- the id of the scene shown, or nil
local activeSegment   -- the name of the section the bar has chosen, or nil before any is added
local segmentSig      -- the segment names the bar was last built from, joined, to spot a change
local renaming = false
local P = ScenePage

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function fontSize(object)
  local _, size = object:GetFont()
  return size or 12
end

-- Text a player typed, drawn as typed: a "|" is doubled so the client never reads an escape.
local function inert(text) return (tostring(text or ""):gsub("|", "||")) end

-- The scene shown, or nil.
local function shownScene()
  if current == nil then return nil end
  return ns.Store.scene(current)
end

-- The words for a channel ("SAY", or what Speaker.channelFor gives, such as "INSTANCE_CHAT").
function ScenePage.channelLabel(channel)
  local key = CHANNEL_TEXT[channel]
  return key and L[key] or tostring(channel)
end

-- "/bow" for the emote token "BOW": the client's own command when it has one.
function ScenePage.emoteText(token)
  if not token then return L.NO_EMOTE end
  local label
  if ns.Data and ns.Data.emotes then
    for _, emote in ipairs(ns.Data.emotes()) do
      if emote.token == token then label = emote.label break end
    end
  end
  return L("EMOTE_COMMAND", inert(label or token:lower()))
end

-- How long ago GetTime() was at, in words: "Just now" under a minute, then minutes, then hours.
function ScenePage.ago(at)
  local seconds = GetTime() - (tonumber(at) or GetTime())
  if seconds < 60 then return L.AGO_NOW end
  if seconds < 3600 then return L("AGO_MINUTES", math.floor(seconds / 60)) end
  return L("AGO_HOURS", math.floor(seconds / 3600))
end

-- Text a player typed (or a name the game gave), safe to draw as it is.
ScenePage.inert = inert

-- Lay frames out left to right from (x0, -y0) of parent, each { frame, width, height }, starting
-- a new row when the next would pass width. With center, each row is centered in width instead of
-- hugging the left. Returns the height used.
function ScenePage.flow(parent, items, width, y0, gap, center)
  local y0 = y0 or 0
  -- First pass: the rows and each row's width and height, so a centered row can be offset whole.
  local rows, row, x = {}, {}, 0
  for _, item in ipairs(items) do
    local w, h = item.width or item.frame:GetWidth(), item.height or item.frame:GetHeight()
    if x > 0 and x + w > width + 0.001 then
      rows[#rows + 1] = row
      row, x = {}, 0
    end
    row[#row + 1] = { item = item, w = w, h = h }
    x = x + w + gap
  end
  rows[#rows + 1] = row
  -- Second pass: place the rows.
  local y, height = y0, 0
  for _, r in ipairs(rows) do
    local rowW, rowH = -gap, 0
    for _, entry in ipairs(r) do
      rowW = rowW + entry.w + gap
      if entry.h > rowH then rowH = entry.h end
    end
    local x = center and math.max(0, (width - rowW) / 2) or 0
    for _, entry in ipairs(r) do
      entry.item.frame:ClearAllPoints()
      entry.item.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
      x = x + entry.w + gap
    end
    y = y + rowH + gap
    height = y - gap - y0
  end
  return height
end

----------------------------------------------------------------------------------------------------
-- Segments: the bar over the sections
----------------------------------------------------------------------------------------------------

-- The sections the bar switches between, in the order they were added (the pinned ones are not
-- segments: they stay under whichever section is showing).
local function segmentEntries()
  local out = {}
  for _, entry in ipairs(sections) do
    if not PINNED[entry.name] then out[#out + 1] = entry end
  end
  return out
end

-- The words on a segment: the section's own heading where it has one.
local function segmentLabel(name)
  if name == "lines" then return (L("LINES_HEADING", 0):gsub("%s*·%s*0$", "")) end
  if name == "when" then return L.WHEN_HEADING end
  if name == "wheel" then return L.WHEEL_HEADING end
  return (name:gsub("^%l", string.upper))
end

-- Rebuild the bar's choices when the sections have changed since it was last built, and keep
-- its pill on the chosen segment. Called from layout; a steady state costs a string compare.
local function refreshSegments()
  if not P.segmented then return end
  local entries = segmentEntries()
  local names = {}
  for i, entry in ipairs(entries) do names[i] = entry.name end
  local sig = table.concat(names, "\n")
  if sig ~= segmentSig then
    segmentSig = sig
    local options = {}
    for i, entry in ipairs(entries) do options[i] = { value = entry.name, text = segmentLabel(entry.name) } end
    P.segmented:setOptions(options)
  end
  if P.segmented:get() ~= activeSegment then P.segmented:set(activeSegment) end
end

-- Fade a section in as it takes the page: a short rise of alpha, instant under reduced motion
-- (UI.animate settles at once there). The section is fully laid out and usable either way;
-- the fade only paints the change.
local fading
local function fadeIn(frame)
  frame:SetAlpha(0.3)
  fading = frame
  UI.animate(frame, 0.18, function(eased)
    frame:SetAlpha(0.3 + 0.7 * eased)
  end, function()
    frame:SetAlpha(1)
    if fading == frame then fading = nil end
  end)
end

-- The name of the section the bar has chosen.
function ScenePage.segment() return activeSegment end

-- Choose the section the bar shows (a name given to ScenePage.section, other than a pinned
-- one). The pill glides to it, the section fades in, and the page is laid out again.
function ScenePage.showSegment(name)
  if PINNED[name] then return end
  local found = false
  for _, entry in ipairs(sections) do if entry.name == name then found = true break end end
  if not found then return end
  local changed = name ~= activeSegment
  activeSegment = name
  if P.segmented and P.segmented:get() ~= name then P.segmented:set(name) end
  ScenePage.layout()
  if changed then
    local part = ScenePage.part(name)
    if part and part.frame and part.frame:IsShown() then fadeIn(part.frame) end
  end
end

----------------------------------------------------------------------------------------------------
-- Scrolling
----------------------------------------------------------------------------------------------------

-- How far the page can scroll: its height past the part in view.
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
  local thumbH = view * view / bodyH
  if thumbH < THUMB_MIN then thumbH = THUMB_MIN end
  local offset = (P.scroll:GetVerticalScroll() / maxScroll) * (view - thumbH)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", P.frame, "TOPRIGHT", 0, -offset)
  thumb:SetSize(BAR_W, thumbH)
  thumb:Show()
end

-- Scroll the page to offset (held inside what there is to scroll).
function ScenePage.scrollTo(offset)
  if not P.scroll then return end
  local maxScroll = scrollRange()
  if offset > maxScroll then offset = maxScroll end
  if offset < 0 then offset = 0 end
  P.scroll:SetVerticalScroll(offset)
  paintBar()
end

-- Bring y .. y + height of a section's frame (y down from its top) into view. A section the
-- bar is not showing is chosen first: what is being brought into view is what the player
-- should be looking at.
function ScenePage.reveal(part, y, height)
  if not (P.scroll and part and part.top) then return end
  if part.name and part.name ~= activeSegment and not PINNED[part.name] then
    ScenePage.showSegment(part.name)
  end
  local top = part.top + (y or 0)
  local bottom = top + (height or 0)
  local at, view = P.scroll:GetVerticalScroll(), P.scroll:GetHeight()
  if top < at then ScenePage.scrollTo(top)
  elseif bottom > at + view then ScenePage.scrollTo(bottom - view) end
end

----------------------------------------------------------------------------------------------------
-- Header
----------------------------------------------------------------------------------------------------

local function layoutHeader(width)
  local header = P.header
  local gap, row = Theme.metric("gap"), Theme.metric("row")
  UI.font(header.nameText, "head")
  header.nameText:SetTextColor(Theme.color("ink"))
  local nameH = math.max(row, fontSize(header.nameText) + 6)
  header.back.frame:ClearAllPoints()
  header.back.frame:SetPoint("TOPLEFT", header.frame, "TOPLEFT", 0, -(nameH - row) / 2)
  local backW = header.back.frame:GetWidth() + gap
  header.name:ClearAllPoints()
  header.name:SetPoint("TOPLEFT", header.frame, "TOPLEFT", backW, 0)
  header.name:SetSize(math.max(80, width - backW), nameH)
  header.nameEdit.width = math.max(80, width - backW)
  header.nameEdit.frame:ClearAllPoints()
  header.nameEdit.frame:SetPoint("TOPLEFT", header.frame, "TOPLEFT", backW, -(nameH - row) / 2)
  header.nameEdit.frame:SetPoint("TOPRIGHT", header.frame, "TOPRIGHT", 0, -(nameH - row) / 2)
  local y = nameH + gap
  if header.error.frame:IsShown() then
    header.error:setWidth(width)
    header.error.frame:ClearAllPoints()
    header.error.frame:SetPoint("TOPLEFT", header.frame, "TOPLEFT", 0, -y)
    y = y + header.error.frame:GetHeight() + gap
  end
  UI.font(header.cooldownUnit, "body")
  header.cooldownUnit:SetTextColor(Theme.color("muted"))
  local unitW = header.cooldownUnit:GetStringWidth() or 0
  header.cooldownUnit:ClearAllPoints()
  header.cooldownUnit:SetPoint("LEFT", header.cooldown.frame, "RIGHT", UNIT_GAP, 0)
  header.cooldown.frame:ClearAllPoints()
  header.cooldown.frame:SetPoint("LEFT", header.cooldownGroup, "LEFT", 0, 0)
  header.cooldownGroup:SetSize(COOLDOWN_SLIDER_W + UNIT_GAP + unitW, row)
  y = y + ScenePage.flow(header.frame, {
    { frame = header.icon.frame }, { frame = header.channel.frame }, { frame = header.emote.frame }, { frame = header.cooldownGroup },
    { frame = header.currently.frame }, { frame = header.enabled.frame }, { frame = header.test.frame }, { frame = header.more.frame },
  }, width, y, gap)
  y = y + gap
  header.divider.frame:ClearAllPoints()
  header.divider.frame:SetPoint("TOPLEFT", header.frame, "TOPLEFT", 0, -y)
  header.divider.frame:SetPoint("TOPRIGHT", header.frame, "TOPRIGHT", 0, -y)
  return y + header.divider.frame:GetHeight()
end

local function renderHeader(scene)
  local header = P.header
  header.nameText:SetText(inert(scene.name))
  header.name:SetShown(not renaming)
  header.nameEdit.frame:SetShown(renaming)
  if not renaming then header.error.frame:Hide() end
  header.channel:set(scene.channel)
  header.emote:setText(ScenePage.emoteText(scene.emote))
  if not header.cooldown.boxFocused then header.cooldown:set(scene.cooldown or 0) end
  if not header.currently.focused then header.currently:set(scene.currently or "") end
  header.enabled:set(scene.enabled ~= false)
  header.icon:setTexture(scene.icon or NO_ICON)
end

-- Stop renaming without saving.
local function stopRename()
  renaming = false
  local header = P.header
  if header.nameEdit.edit:HasFocus() then header.nameEdit.edit:ClearFocus() end
  header.error.frame:Hide()
  ScenePage.render()
end

-- blur: the box lost the keyboard to a click away or a scene switch, so it is not taken back.
local function tryRename(text, blur)
  local id = current
  if not id then return end
  local ok, err = ns.Store.updateScene(id, { name = text })
  if ok then
    stopRename()
  else
    local header = P.header
    header.error:setText(err or L.SCENE_NAME_EMPTY)
    header.error.frame:Show()
    ScenePage.layout()
    if not blur then header.nameEdit:focus() end
  end
end

-- The name box let the keyboard go other than by Enter or Escape: keep a new name typed in it, and
-- with nothing new typed, stop renaming as Escape would.
local function renameBlur()
  local header = P.header
  if not renaming or header.nameEdit.leaving then return end
  local scene = shownScene()
  local text = header.nameEdit:get()
  if scene and text:match("%S") and text ~= scene.name then tryRename(text, true) else stopRename() end
end

-- Start renaming the scene shown: its name becomes a box with the keyboard.
function ScenePage.rename()
  local scene = shownScene()
  if not (scene and P.header) then return end
  renaming = true
  local header = P.header
  header.nameEdit:set(scene.name)
  header.error.frame:Hide()
  ScenePage.render()
  header.nameEdit:focus()
  header.nameEdit.edit:HighlightText()
end

-- The scene's RP Currently text, saved as typed (an empty box clears it).
local function commitCurrently()
  local scene = shownScene()
  if not scene then return end
  local text = P.header.currently:get() or ""
  if text ~= (scene.currently or "") then ns.Store.updateScene(scene.id, { currently = text }) end
end

-- The cooldown slider has spoken (a typed value, the wheel, or a drag let go): save it on the
-- scene shown. The slider itself holds the value inside 0 to 3600, and the Store holds it
-- there again, so what is saved is what the slider shows.
local function commitCooldown(value)
  local scene = shownScene()
  if not scene then return end
  local n = tonumber(value) or 0
  if n ~= (scene.cooldown or 0) then ns.Store.updateScene(scene.id, { cooldown = n }) end
end

local function test()
  local scene = shownScene()
  if not scene then return end
  local text, emote, channel = ns.Speaker.preview(scene, {})
  local name = inert(scene.name)
  if not text and not emote then print(L("SLASH_TEST_NOLINES", name)) return end
  print(L("SLASH_TEST_LINE", name, ScenePage.channelLabel(channel), text or "")
    .. (emote and L("SCENE_TEST_EMOTE", ScenePage.emoteText(emote)) or ""))
end

local function duplicate()
  local scene = shownScene()
  if not scene then return end
  local copy, err = ns.Store.duplicateScene(scene.id)
  if not copy then print(err) return end
  ns.Window.showScene(copy.id)
end

local function export()
  local scene = shownScene()
  if not scene then return end
  local text, err = ns.Pack.exportScene(scene.id)
  if not text then print(err or L.EXPORT_FAILED) return end
  ns.Bus.emit("ui.export", text)
end

local function delete()
  local scene = shownScene()
  if not scene then return end
  local id = scene.id
  local moments = #ns.Store.momentsFor(id)
  local question = moments > 0 and L("SCENE_DELETE_MOMENTS_Q", inert(scene.name), #scene.lines, moments)
    or L("SCENE_DELETE_Q", inert(scene.name), #scene.lines)
  P.lastConfirm = UI.Confirm(question, L.DELETE, function()
    ns.Store.deleteScene(id)
  end)
end

-- Put the scene's action bar button on the cursor (made or brought up to date first).
local function actionButton()
  local scene = shownScene()
  if not scene then return end
  local ok, err = ns.Macro.pickUp(scene.id)
  if not ok then print(err) end
end

local function chooseIcon()
  local scene = shownScene()
  if not scene then return end
  local id = scene.id
  ns.IconPicker.open(P.header.icon.frame, scene.icon, function(icon)
    if ns.Store.scene(id) then ns.Store.updateScene(id, { icon = icon or false }) end
  end)
end

local function moreMenu()
  UI.Menu.open(P.header.more.frame, {
    { text = L.SCENE_ICON, onClick = chooseIcon },
    { text = L.SCENE_ACTION_BUTTON, onClick = actionButton },
    { divider = true },
    { text = L.SCENE_DUPLICATE, onClick = duplicate },
    { text = L.SCENE_EXPORT, onClick = export },
    { divider = true },
    { text = L.SCENE_DELETE, onClick = delete },
  })
end

local function channelOptions()
  local out = {}
  for i, value in ipairs(CHANNELS) do out[i] = { value = value, text = L[CHANNEL_TEXT[value]] } end
  return out
end

local function buildHeader(parent)
  local header = {}
  P.header = header
  header.frame = CreateFrame("Frame", nil, parent)

  -- The name: a click turns it into a box to rename the scene in.
  header.name = CreateFrame("Button", nil, header.frame)
  header.nameText = header.name:CreateFontString(nil, "OVERLAY")
  header.nameText:SetWordWrap(false)
  header.nameText:SetJustifyH("LEFT")
  UI.font(header.nameText, "head")
  header.nameText:SetPoint("LEFT", header.name, "LEFT", 0, 0)
  header.nameText:SetPoint("RIGHT", header.name, "RIGHT", 0, 0)
  script(header.name, "OnClick", function() ScenePage.rename() end, "ScenePage.rename")
  UI.Tooltip.attach(header.name, L.SCENE_RENAME_TIP)
  header.nameEdit = UI.Edit(header.frame, {
    maxBytes = ns.Schema.MAX_NAME,
    onEnter = function(text) tryRename(text) end,
    onEscape = function() stopRename() end,
  })
  header.nameEdit.edit:HookScript("OnEditFocusLost", Guard.wrap(function() renameBlur() end, "ScenePage.renameBlur"))
  header.nameEdit.frame:Hide()
  header.error = UI.Label(header.frame, { color = "danger", wrap = true })
  header.error.frame:Hide()

  -- The scene's icon: a click chooses it, a drag puts the scene's button on an action bar.
  header.icon = UI.IconButton(header.frame, { texture = NO_ICON, tooltip = L.SCENE_ICON_TIP, onClick = chooseIcon })
  header.icon.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  header.icon.frame:RegisterForDrag("LeftButton")
  script(header.icon.frame, "OnDragStart", function() actionButton() end, "ScenePage.iconDrag")
  header.channel = UI.Dropdown(header.frame, { width = CHANNEL_W, options = channelOptions(), onChange = function(value)
    if current then ns.Store.updateScene(current, { channel = value }) end
  end })
  UI.Tooltip.attach(header.channel.frame, L.CHANNEL_TIP)
  header.emote = UI.Button(header.frame, { kind = "plain", width = EMOTE_W, tooltip = L.SCENE_EMOTE_TIP, onClick = function(button)
    local scene = shownScene()
    if not scene then return end
    local id = scene.id
    ns.Pickers.emote(button.frame, scene.emote, function(token)
      ns.Store.updateScene(id, { emote = token or false })
    end, function() return ns.Store.scene(id) ~= nil end)
  end })
  header.cooldownGroup = CreateFrame("Frame", nil, header.frame)
  -- A slider with a value box: a drag saves when it is let go (onDragEnd), a number typed in
  -- the box or a turn of the wheel saves at once (onChange, which a drag also fires, so a
  -- drag in flight is left to its end).
  header.cooldown = UI.Slider(header.cooldownGroup, { min = 0, max = 3600, step = 1, format = "%d",
    width = COOLDOWN_SLIDER_W, onChange = function(value, widget)
      if not widget.dragging then commitCooldown(value) end
    end })
  header.cooldown.onDragEnd = function(value) commitCooldown(value) end
  UI.Tooltip.attach(header.cooldown.frame, L.COOLDOWN_TIP)
  header.cooldownUnit = header.cooldownGroup:CreateFontString(nil, "OVERLAY")
  header.cooldownUnit:SetWordWrap(false)
  UI.font(header.cooldownUnit, "body")
  header.cooldownUnit:SetText(L.COOLDOWN_UNIT)
  header.currently = UI.Edit(header.frame, { maxBytes = 255, width = CURRENTLY_W, placeholder = L.SCENE_CURRENTLY,
    onEnter = function() commitCurrently() end })
  header.currently.edit:HookScript("OnEditFocusLost", Guard.wrap(function() commitCurrently() end, "ScenePage.currently"))
  UI.Tooltip.attach(header.currently.frame, L.SCENE_CURRENTLY_TIP)
  header.enabled = UI.Toggle(header.frame, { label = L.SCENE_ENABLED, tooltip = L.SCENE_ENABLED_TIP, onChange = function(value)
    if current then ns.Store.updateScene(current, { enabled = value }) end
  end })
  header.back = UI.Button(header.frame, {
    text = L.SCENES_BACK,
    kind = "plain",
    onClick = function() ns.Window.open("scenes") end,
  })
  header.test = UI.Button(header.frame, { text = L.SCENE_TEST, kind = "primary", tooltip = L.SCENE_TEST_TIP, onClick = test })
  header.more = UI.IconButton(header.frame, { glyph = L.GLYPH_MORE, tooltip = L.MORE_TIP, onClick = moreMenu })
  header.divider = UI.Divider(header.frame, { strong = true })
  return header
end

----------------------------------------------------------------------------------------------------
-- The first-run welcome: three lines over the header each time the window opens on an account
-- (Window.welcome) until its close button is clicked or the player has made something.
----------------------------------------------------------------------------------------------------

local WELCOME = { "WELCOME_LINES", "WELCOME_MOMENT", "WELCOME_WHEEL" }

local function buildWelcome(parent)
  local welcome = {}
  P.welcome = welcome
  welcome.frame = CreateFrame("Frame", nil, parent)
  welcome.frame:Hide()
  welcome.border = UI.border(welcome.frame, "accent", "stripe", nil, 1)
  welcome.title = UI.Label(welcome.frame, { text = L.WELCOME_TITLE, font = "head", color = "accent", wrap = true })
  welcome.lines = {}
  for i, key in ipairs(WELCOME) do welcome.lines[i] = UI.Label(welcome.frame, { text = L[key], wrap = true }) end
  -- The wheel line opens the Wheel view, where the wheel is filled and its key chosen.
  local link = CreateFrame("Button", nil, welcome.frame)
  welcome.wheelLink = link
  link:SetAllPoints(welcome.lines[3].frame)
  link:RegisterForClicks("LeftButtonUp")
  link:SetScript("OnClick", Guard.wrap(function() ns.Window.open("wheel") end, "ScenePage.welcomeWheel"))
  -- Under the mouse it reads as a link: the accent color, underlined, and a tooltip.
  local under = welcome.frame:CreateTexture(nil, "ARTWORK")
  welcome.wheelUnderline = under
  under:SetHeight(1)
  under:SetPoint("TOPLEFT", welcome.lines[3].frame, "BOTTOMLEFT", 0, -1)
  under:SetPoint("TOPRIGHT", welcome.lines[3].frame, "BOTTOMRIGHT", 0, -1)
  under:Hide()
  local function lit(on)
    welcome.lines[3]:setColor(on and "accent" or "ink")
    if on then UI.fillColor(under, "accent") end
    under:SetShown(on)
  end
  link:SetScript("OnEnter", Guard.wrap(function() lit(true) end, "ScenePage.welcomeWheelEnter"))
  link:SetScript("OnLeave", Guard.wrap(function() lit(false) end, "ScenePage.welcomeWheelLeave"))
  link:SetScript("OnHide", Guard.wrap(function() lit(false) end, "ScenePage.welcomeWheelHide"))
  UI.Tooltip.attach(link, L.WELCOME_WHEEL_TIP)
  welcome.dismiss = UI.IconButton(welcome.frame, { glyph = L.GLYPH_CLOSE, tooltip = L.WELCOME_DISMISS_TIP,
    onClick = function() ScenePage.dismissWelcome() end })
  return welcome
end

-- Lay the welcome out in width; returns its height.
local function layoutWelcome(width)
  local welcome = P.welcome
  local inset, gap = Theme.metric("gap") + 2, Theme.metric("gap")
  local dismissW, dismissH = welcome.dismiss.frame:GetWidth(), welcome.dismiss.frame:GetHeight()
  local textW = math.max(1, width - 2 * inset - dismissW - gap)
  welcome.dismiss.frame:ClearAllPoints()
  welcome.dismiss.frame:SetPoint("TOPRIGHT", welcome.frame, "TOPRIGHT", -inset, -inset)
  local y = inset
  for i, label in ipairs({ welcome.title, welcome.lines[1], welcome.lines[2], welcome.lines[3] }) do
    label:setWidth(textW)
    label.frame:ClearAllPoints()
    label.frame:SetPoint("TOPLEFT", welcome.frame, "TOPLEFT", inset, -y)
    y = y + label.frame:GetHeight() + (i == 1 and gap or gap / 2)
  end
  return math.max(y - gap / 2 + inset, dismissH + 2 * inset)
end

-- Put the welcome away for good: saved as seen for the account.
function ScenePage.dismissWelcome()
  ns.Window.welcome = false
  ns.Store.setSeenWelcome(true)
  if P.welcome then P.welcome.frame:Hide() end
  ScenePage.layout()
end

----------------------------------------------------------------------------------------------------
-- The page
----------------------------------------------------------------------------------------------------

-- The bar the sections are chosen with: a plain holder for the segmented pill, built with the
-- page and filled in by refreshSegments as sections are added.
local function buildSegments(parent)
  local holder = CreateFrame("Frame", nil, parent)
  P.segments = { frame = holder }
  P.segmented = UI.Segmented(holder, { options = {}, onChange = function(value)
    ScenePage.showSegment(value)
  end })
  return P.segments
end

local function instantiate(entry)
  local part = Guard.wrap(entry.build, "ScenePage." .. tostring(entry.name))(P.body, ScenePage)
  if type(part) ~= "table" or not part.frame then return end
  part.name = entry.name
  entry.part = part
  -- A section the bar is not showing starts hidden; layout places it when it is chosen.
  if not PINNED[entry.name] and entry.name ~= activeSegment then part.frame:Hide() end
end

-- Place a section in the page at y and size it; returns the y under it.
local function placePart(entry, inner, pad, y)
  local part = entry.part
  local partFrame = part.frame
  partFrame:ClearAllPoints()
  partFrame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  partFrame:SetWidth(inner)
  local height
  if part.layout then
    height = tonumber(Guard.wrap(part.layout, "ScenePage." .. tostring(entry.name))(inner)) or 0
  else
    height = partFrame:GetHeight() or 0
  end
  if height < 1 then height = 1 end
  partFrame:SetHeight(height)
  part.top = y
  return y + height + pad
end

-- Place the header, the segment bar, the section the bar has chosen and the pinned sections
-- under it, and size the page to them. A section whose height changed (a row became an
-- editor) calls this.
function ScenePage.layout()
  if not P.frame then return end
  local width = P.scroll:GetWidth()
  if not width or width <= 0 then return end
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  local inner = width - 2 * pad
  P.body:SetWidth(width)
  local y = pad
  local welcome = P.welcome
  if welcome then
    local on = ns.Window.welcome == true and shownScene() ~= nil
    welcome.frame:SetShown(on)
    if on then
      welcome.frame:ClearAllPoints()
      welcome.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
      welcome.frame:SetWidth(inner)
      local welcomeH = layoutWelcome(inner)
      welcome.frame:SetHeight(welcomeH)
      y = y + welcomeH + pad
    end
  end
  local header = P.header
  header.frame:ClearAllPoints()
  header.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  header.frame:SetWidth(inner)
  local headerH = layoutHeader(inner)
  header.frame:SetHeight(headerH)
  y = y + headerH + pad
  -- The bar, and the sections it does not choose put away first: hiding one can settle what
  -- it was editing (the moment editor keeps its draft), before the chosen one is laid out.
  refreshSegments()
  local barH = Theme.metric("segH")
  P.segments.frame:ClearAllPoints()
  P.segments.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  P.segments.frame:SetSize(inner, barH)
  P.segmented.frame:ClearAllPoints()
  P.segmented.frame:SetPoint("TOPLEFT", P.segments.frame, "TOPLEFT", 0, 0)
  y = y + barH + pad
  local areaTop = y
  for _, entry in ipairs(sections) do
    local part = entry.part
    if part and not PINNED[entry.name] and entry.name ~= activeSegment then
      part.frame:Hide()
      part.top = areaTop
    end
  end
  for _, entry in ipairs(sections) do
    local part = entry.part
    if part and entry.name == activeSegment then
      if fading ~= part.frame then part.frame:SetAlpha(1) end
      part.frame:Show()
      y = placePart(entry, inner, pad, y)
    end
  end
  for _, entry in ipairs(sections) do
    local part = entry.part
    if part and PINNED[entry.name] then
      part.frame:Show()
      y = placePart(entry, inner, pad, y)
    end
  end
  P.body:SetHeight(math.max(1, y))
  ScenePage.scrollTo(P.scroll:GetVerticalScroll())
end

-- Draw the scene shown again from the Store.
function ScenePage.render(changed)
  if not P.frame then return end
  local scene = shownScene()
  if not scene then
    P.scroll:Hide(); P.thumb:Hide()
    return
  end
  P.scroll:Show()
  renderHeader(scene)
  for _, entry in ipairs(sections) do
    local part = entry.part
    if part and part.refresh then
      Guard.wrap(part.refresh, "ScenePage." .. tostring(part.name))(scene, changed and true or false)
    end
  end
  ScenePage.layout()
end

-- Add a section under the ones before it. build(parent, ScenePage) makes it and returns
-- { frame, refresh = fn(scene, sceneChanged), layout = fn(width) -> height }: refresh when the
-- scene or the saved data changes, layout to place its parts in width and say how tall it is.
-- Sections are added as their files load (Lines, then When, the wheel summary, "just now").
function ScenePage.section(name, build)
  if type(name) ~= "string" or type(build) ~= "function" then return end
  local entry = { name = name, build = build }
  sections[#sections + 1] = entry
  if activeSegment == nil and not PINNED[name] then activeSegment = name end
  if P.body then
    instantiate(entry)
    ScenePage.render(true)
  end
end

-- The section added under name: { frame, ... }, or nil.
function ScenePage.part(name)
  for _, entry in ipairs(sections) do
    if entry.name == name then return entry.part end
  end
  return nil
end

-- The id of the scene shown, or nil.
function ScenePage.sceneId() return current end

function ScenePage.build(parent)
  local frame = CreateFrame("Frame", nil, parent)
  P.frame = frame
  local scroll = CreateFrame("ScrollFrame", nil, frame)
  P.scroll = scroll
  scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -(BAR_W + BAR_GAP), 0)
  local body = CreateFrame("Frame", nil, scroll)
  P.body = body
  body:SetSize(1, 1)
  scroll:SetScrollChild(body)
  P.thumb = frame:CreateTexture(nil, "ARTWORK")
  P.thumb:Hide()
  scroll:EnableMouseWheel(true)
  script(scroll, "OnMouseWheel", function(_, delta)
    ScenePage.scrollTo(scroll:GetVerticalScroll() - delta * WHEEL_ROWS * Theme.metric("row"))
  end, "ScenePage.wheel")
  -- A size change (the window being dragged bigger) lays the page out once, on the next frame of
  -- the game, however many steps the size went through before it.
  local function settle(f)
    f:SetScript("OnUpdate", nil)
    ScenePage.layout()
  end
  script(scroll, "OnSizeChanged", function()
    if not frame:GetScript("OnUpdate") then script(frame, "OnUpdate", settle, "ScenePage.settle") end
  end, "ScenePage.size")
  buildWelcome(body)
  buildHeader(body)
  buildSegments(body)
  script(frame, "OnHide", function() if renaming then stopRename() end end, "ScenePage.hide")
  for _, entry in ipairs(sections) do instantiate(entry) end
  UI.restyle(function() UI.fillColor(P.thumb, "line") end)
  return frame
end

-- Show a scene (nil: none). opts.rename starts renaming it; opts.editLine opens that line's editor.
function ScenePage.show(sceneId, opts)
  local changed = sceneId ~= current
  -- A cooldown or RP Currently being typed belongs to the scene it was typed for: let it go (and so save it there)
  -- before another scene comes in.
  if changed and P.header and P.header.cooldown.valueBox and P.header.cooldown.valueBox:HasFocus() then P.header.cooldown.valueBox:ClearFocus() end
  if changed and P.header and P.header.currently.edit:HasFocus() then P.header.currently.edit:ClearFocus() end
  -- So does a new name half typed: letting the box go saves it on the scene it was typed for.
  if changed and P.header and renaming and P.header.nameEdit.edit:HasFocus() then P.header.nameEdit.edit:ClearFocus() end
  current = sceneId
  if changed then
    renaming = false
    -- A moment draft open on the old scene is given up, as a line draft is. First: going back to
    -- the top would otherwise count as scrolling its row away, which keeps the draft.
    if ns.MomentEditor then ns.MomentEditor.close() end
    if P.scroll then P.scroll:SetVerticalScroll(0) end
  end
  ScenePage.render(changed)
  if opts and opts.rename then ScenePage.rename() end
  if opts and opts.editLine and ns.Lines then ns.Lines.edit(opts.editLine) end
end

function ScenePage.refresh()
  ScenePage.render(false)
end

ns.Window.view("scene", { build = ScenePage.build, show = ScenePage.show, refresh = ScenePage.refresh })

ns.ScenePage = ScenePage
