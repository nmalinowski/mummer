local _, ns = ...

-- The scene page: the "scene" view of the window. One page that scrolls up and down: the header
-- (the scene's name, renamed in place, and its icon, channel, default emote, cooldown, switch, Test
-- and a menu of the icon, the action bar button, Duplicate, Export and Delete), then the sections in the order they were added (Lines,
-- then When, On the wheel and the "just now" strip). Built on the window's first use of the view.
-- Plain frames only; a ScrollFrame clips the page. Lua 5.1 only.
local ScenePage = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local BAR_W, BAR_GAP = 6, 2      -- the thin bar on the right that shows where the page is scrolled
local WHEEL_ROWS = 3             -- rows of page one turn of the mouse wheel scrolls
local CHANNEL_W, EMOTE_W, COOLDOWN_W, CURRENTLY_W = 100, 110, 48, 190
local THUMB_MIN = 16
local NO_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"   -- a scene with no icon of its own

local CHANNELS = { "SAY", "YELL", "EMOTE", "PARTY", "RAID", "INSTANCE", "AUTO", "PET" }
local CHANNEL_TEXT = { SAY = "CHANNEL_SAY", YELL = "CHANNEL_YELL", EMOTE = "CHANNEL_EMOTE", PARTY = "CHANNEL_PARTY",
                       RAID = "CHANNEL_RAID", INSTANCE = "CHANNEL_INSTANCE", INSTANCE_CHAT = "CHANNEL_INSTANCE",
                       AUTO = "CHANNEL_AUTO", PET = "CHANNEL_PET" }

local sections = {}   -- { name, build, part } in the order added
local current         -- the id of the scene shown, or nil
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
local function inert(s) return (tostring(s or ""):gsub("|", "||")) end

-- The scene shown, or nil.
local function scene()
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
-- a new row when the next would pass width. Returns the height used.
function ScenePage.flow(parent, items, width, y0, gap)
  local x, y, rowH = 0, y0 or 0, 0
  for _, item in ipairs(items) do
    local w, h = item.width or item.frame:GetWidth(), item.height or item.frame:GetHeight()
    if x > 0 and x + w > width + 0.001 then
      x, y, rowH = 0, y + rowH + gap, 0
    end
    item.frame:ClearAllPoints()
    item.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
    x = x + w + gap
    if h > rowH then rowH = h end
  end
  return y + rowH - (y0 or 0)
end

----------------------------------------------------------------------------------------------------
-- Scrolling
----------------------------------------------------------------------------------------------------

local function range()
  local h = P.body:GetHeight() or 0
  local view = P.scroll:GetHeight() or 0
  return math.max(0, h - view)
end

local function paintBar()
  local thumb = P.thumb
  local h, view = P.body:GetHeight() or 0, P.scroll:GetHeight() or 0
  local r = range()
  if r <= 0 or view <= 0 or not P.scroll:IsShown() then thumb:Hide() return end
  local th = view * view / h
  if th < THUMB_MIN then th = THUMB_MIN end
  local offset = (P.scroll:GetVerticalScroll() / r) * (view - th)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPRIGHT", P.frame, "TOPRIGHT", 0, -offset)
  thumb:SetSize(BAR_W, th)
  thumb:Show()
end

-- Scroll the page to offset (held inside what there is to scroll).
function ScenePage.scrollTo(offset)
  if not P.scroll then return end
  local r = range()
  if offset > r then offset = r end
  if offset < 0 then offset = 0 end
  P.scroll:SetVerticalScroll(offset)
  paintBar()
end

-- Bring y .. y + h of a section's frame (y down from its top) into view.
function ScenePage.reveal(part, y, h)
  if not (P.scroll and part and part.top) then return end
  local top = part.top + (y or 0)
  local bottom = top + (h or 0)
  local at, view = P.scroll:GetVerticalScroll(), P.scroll:GetHeight()
  if top < at then ScenePage.scrollTo(top)
  elseif bottom > at + view then ScenePage.scrollTo(bottom - view) end
end

----------------------------------------------------------------------------------------------------
-- Header
----------------------------------------------------------------------------------------------------

local function layoutHeader(width)
  local H = P.header
  local gap, row = Theme.metric("gap"), Theme.metric("row")
  UI.font(H.nameText, "head")
  H.nameText:SetTextColor(Theme.color("ink"))
  local nameH = math.max(row, fontSize(H.nameText) + 6)
  H.name:ClearAllPoints()
  H.name:SetPoint("TOPLEFT", H.frame, "TOPLEFT", 0, 0)
  H.name:SetSize(width, nameH)
  H.nameEdit.width = width
  H.nameEdit.frame:ClearAllPoints()
  H.nameEdit.frame:SetPoint("TOPLEFT", H.frame, "TOPLEFT", 0, -(nameH - row) / 2)
  H.nameEdit.frame:SetPoint("TOPRIGHT", H.frame, "TOPRIGHT", 0, -(nameH - row) / 2)
  local y = nameH + gap
  if H.error.frame:IsShown() then
    H.error:setWidth(width)
    H.error.frame:ClearAllPoints()
    H.error.frame:SetPoint("TOPLEFT", H.frame, "TOPLEFT", 0, -y)
    y = y + H.error.frame:GetHeight() + gap
  end
  UI.font(H.cooldownUnit, "body")
  H.cooldownUnit:SetTextColor(Theme.color("muted"))
  local unitW = H.cooldownUnit:GetStringWidth() or 0
  H.cooldownUnit:ClearAllPoints()
  H.cooldownUnit:SetPoint("LEFT", H.cooldown.frame, "RIGHT", 3, 0)
  H.cooldown.frame:ClearAllPoints()
  H.cooldown.frame:SetPoint("LEFT", H.cooldownGroup, "LEFT", 0, 0)
  H.cooldownGroup:SetSize(COOLDOWN_W + 3 + unitW, row)
  y = y + ScenePage.flow(H.frame, {
    { frame = H.icon.frame }, { frame = H.channel.frame }, { frame = H.emote.frame }, { frame = H.cooldownGroup },
    { frame = H.currently.frame }, { frame = H.enabled.frame }, { frame = H.test.frame }, { frame = H.more.frame },
  }, width, y, gap)
  y = y + gap
  H.divider.frame:ClearAllPoints()
  H.divider.frame:SetPoint("TOPLEFT", H.frame, "TOPLEFT", 0, -y)
  H.divider.frame:SetPoint("TOPRIGHT", H.frame, "TOPRIGHT", 0, -y)
  return y + H.divider.frame:GetHeight()
end

local function renderHeader(s)
  local H = P.header
  H.nameText:SetText(inert(s.name))
  H.name:SetShown(not renaming)
  H.nameEdit.frame:SetShown(renaming)
  if not renaming then H.error.frame:Hide() end
  H.channel:set(s.channel)
  H.emote:setText(ScenePage.emoteText(s.emote))
  if not H.cooldown.focused then H.cooldown:set(tostring(s.cooldown or 0)) end
  if not H.currently.focused then H.currently:set(s.currently or "") end
  H.enabled:set(s.enabled ~= false)
  H.icon:setTexture(s.icon or NO_ICON)
end

-- Stop renaming without saving.
local function stopRename()
  renaming = false
  local H = P.header
  if H.nameEdit.edit:HasFocus() then H.nameEdit.edit:ClearFocus() end
  H.error.frame:Hide()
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
    local H = P.header
    H.error:setText(err or L.SCENE_NAME_EMPTY)
    H.error.frame:Show()
    ScenePage.layout()
    if not blur then H.nameEdit:focus() end
  end
end

-- The name box let the keyboard go other than by Enter or Escape: keep a new name typed in it, and
-- with nothing new typed, stop renaming as Escape would.
local function renameBlur()
  local H = P.header
  if not renaming or H.nameEdit.leaving then return end
  local s = scene()
  local text = H.nameEdit:get()
  if s and text:match("%S") and text ~= s.name then tryRename(text, true) else stopRename() end
end

-- Start renaming the scene shown: its name becomes a box with the keyboard.
function ScenePage.rename()
  local s = scene()
  if not (s and P.header) then return end
  renaming = true
  local H = P.header
  H.nameEdit:set(s.name)
  H.error.frame:Hide()
  ScenePage.render()
  H.nameEdit:focus()
  H.nameEdit.edit:HighlightText()
end

-- The scene's RP Currently text, saved as typed (an empty box clears it).
local function commitCurrently()
  local s = scene()
  if not s then return end
  local text = P.header.currently:get() or ""
  if text ~= (s.currently or "") then ns.Store.updateScene(s.id, { currently = text }) end
end

local function commitCooldown()
  local s = scene()
  if not s then return end
  local n = tonumber(P.header.cooldown:get()) or 0
  if n ~= (s.cooldown or 0) then
    ns.Store.updateScene(s.id, { cooldown = n })
  else
    P.header.cooldown:set(tostring(s.cooldown or 0))
  end
end

local function test()
  local s = scene()
  if not s then return end
  local text, emote, channel = ns.Speaker.preview(s, {})
  local name = inert(s.name)
  if not text and not emote then print(L("SLASH_TEST_NOLINES", name)) return end
  print(L("SLASH_TEST_LINE", name, ScenePage.channelLabel(channel), text or "")
    .. (emote and L("SCENE_TEST_EMOTE", ScenePage.emoteText(emote)) or ""))
end

local function duplicate()
  local s = scene()
  if not s then return end
  local copy, err = ns.Store.duplicateScene(s.id)
  if not copy then print(err) return end
  ns.Window.showScene(copy.id)
end

local function export()
  local s = scene()
  if not s then return end
  local text, err = ns.Pack.exportScene(s.id)
  if not text then print(err or L.EXPORT_FAILED) return end
  ns.Bus.emit("ui.export", text)
end

local function delete()
  local s = scene()
  if not s then return end
  local id = s.id
  P.lastConfirm = UI.Confirm(L("SCENE_DELETE_Q", inert(s.name), #s.lines), L.DELETE, function()
    ns.Store.deleteScene(id)
  end)
end

-- Put the scene's action bar button on the cursor (made or brought up to date first).
local function actionButton()
  local s = scene()
  if not s then return end
  local ok, err = ns.Macro.pickUp(s.id)
  if not ok then print(err) end
end

local function chooseIcon()
  local s = scene()
  if not s then return end
  local id = s.id
  ns.IconPicker.open(P.header.icon.frame, s.icon, function(icon)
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
  local H = {}
  P.header = H
  H.frame = CreateFrame("Frame", nil, parent)

  -- The name: a click turns it into a box to rename the scene in.
  H.name = CreateFrame("Button", nil, H.frame)
  H.nameText = H.name:CreateFontString(nil, "OVERLAY")
  H.nameText:SetWordWrap(false)
  H.nameText:SetJustifyH("LEFT")
  UI.font(H.nameText, "head")
  H.nameText:SetPoint("LEFT", H.name, "LEFT", 0, 0)
  H.nameText:SetPoint("RIGHT", H.name, "RIGHT", 0, 0)
  script(H.name, "OnClick", function() ScenePage.rename() end, "ScenePage.rename")
  UI.Tooltip.attach(H.name, L.SCENE_RENAME_TIP)
  H.nameEdit = UI.Edit(H.frame, {
    onEnter = function(text) tryRename(text) end,
    onEscape = function() stopRename() end,
  })
  H.nameEdit.edit:HookScript("OnEditFocusLost", Guard.wrap(function() renameBlur() end, "ScenePage.renameBlur"))
  H.nameEdit.frame:Hide()
  H.error = UI.Label(H.frame, { color = "danger", wrap = true })
  H.error.frame:Hide()

  -- The scene's icon: a click chooses it, a drag puts the scene's button on an action bar.
  H.icon = UI.IconButton(H.frame, { texture = NO_ICON, tooltip = L.SCENE_ICON_TIP, onClick = chooseIcon })
  H.icon.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  H.icon.frame:RegisterForDrag("LeftButton")
  script(H.icon.frame, "OnDragStart", function() actionButton() end, "ScenePage.iconDrag")
  H.channel = UI.Dropdown(H.frame, { width = CHANNEL_W, options = channelOptions(), onChange = function(value)
    if current then ns.Store.updateScene(current, { channel = value }) end
  end })
  UI.Tooltip.attach(H.channel.frame, L.CHANNEL_TIP)
  H.emote = UI.Button(H.frame, { kind = "plain", width = EMOTE_W, tooltip = L.SCENE_EMOTE_TIP, onClick = function(b)
    local s = scene()
    if not s then return end
    local id = s.id
    ns.Pickers.emote(b.frame, s.emote, function(token)
      ns.Store.updateScene(id, { emote = token or false })
    end, function() return ns.Store.scene(id) ~= nil end)
  end })
  H.cooldownGroup = CreateFrame("Frame", nil, H.frame)
  H.cooldown = UI.Edit(H.cooldownGroup, { numeric = true, maxBytes = 4, width = COOLDOWN_W,
    onEnter = function() commitCooldown() end })
  H.cooldown.edit:HookScript("OnEditFocusLost", Guard.wrap(function() commitCooldown() end, "ScenePage.cooldown"))
  UI.Tooltip.attach(H.cooldown.frame, L.COOLDOWN_TIP)
  H.cooldownUnit = H.cooldownGroup:CreateFontString(nil, "OVERLAY")
  H.cooldownUnit:SetWordWrap(false)
  UI.font(H.cooldownUnit, "body")
  H.cooldownUnit:SetText(L.COOLDOWN_UNIT)
  H.currently = UI.Edit(H.frame, { maxBytes = 255, width = CURRENTLY_W, placeholder = L.SCENE_CURRENTLY,
    onEnter = function() commitCurrently() end })
  H.currently.edit:HookScript("OnEditFocusLost", Guard.wrap(function() commitCurrently() end, "ScenePage.currently"))
  UI.Tooltip.attach(H.currently.frame, L.SCENE_CURRENTLY_TIP)
  H.enabled = UI.Check(H.frame, { label = L.SCENE_ENABLED, tooltip = L.SCENE_ENABLED_TIP, onChange = function(value)
    if current then ns.Store.updateScene(current, { enabled = value }) end
  end })
  H.test = UI.Button(H.frame, { text = L.SCENE_TEST, kind = "primary", tooltip = L.SCENE_TEST_TIP, onClick = test })
  H.more = UI.IconButton(H.frame, { glyph = L.GLYPH_MORE, tooltip = L.MORE_TIP, onClick = moreMenu })
  H.divider = UI.Divider(H.frame, { strong = true })
  return H
end

----------------------------------------------------------------------------------------------------
-- The first-run welcome: three lines over the header each time the window opens on an account
-- (Window.welcome) until its close button is clicked or the player has made something.
----------------------------------------------------------------------------------------------------

local WELCOME = { "WELCOME_LINES", "WELCOME_MOMENT", "WELCOME_WHEEL" }

local function buildWelcome(parent)
  local w = {}
  P.welcome = w
  w.frame = CreateFrame("Frame", nil, parent)
  w.frame:Hide()
  w.border = UI.border(w.frame, "accent", "stripe", nil, 1)
  w.title = UI.Label(w.frame, { text = L.WELCOME_TITLE, font = "head", color = "accent", wrap = true })
  w.lines = {}
  for i, key in ipairs(WELCOME) do w.lines[i] = UI.Label(w.frame, { text = L[key], wrap = true }) end
  -- The wheel line opens the Wheel view, where the wheel is filled and its key chosen.
  local link = CreateFrame("Button", nil, w.frame)
  w.wheelLink = link
  link:SetAllPoints(w.lines[3].frame)
  link:RegisterForClicks("LeftButtonUp")
  link:SetScript("OnClick", Guard.wrap(function() ns.Window.open("wheel") end, "ScenePage.welcomeWheel"))
  -- Under the mouse it reads as a link: the accent colour, underlined, and a tooltip.
  local under = w.frame:CreateTexture(nil, "ARTWORK")
  w.wheelUnderline = under
  under:SetHeight(1)
  under:SetPoint("TOPLEFT", w.lines[3].frame, "BOTTOMLEFT", 0, -1)
  under:SetPoint("TOPRIGHT", w.lines[3].frame, "BOTTOMRIGHT", 0, -1)
  under:Hide()
  local function lit(on)
    w.lines[3]:setColor(on and "accent" or "ink")
    if on then under:SetColorTexture(Theme.color("accent")) end
    under:SetShown(on)
  end
  link:SetScript("OnEnter", Guard.wrap(function() lit(true) end, "ScenePage.welcomeWheelEnter"))
  link:SetScript("OnLeave", Guard.wrap(function() lit(false) end, "ScenePage.welcomeWheelLeave"))
  link:SetScript("OnHide", Guard.wrap(function() lit(false) end, "ScenePage.welcomeWheelHide"))
  UI.Tooltip.attach(link, L.WELCOME_WHEEL_TIP)
  w.dismiss = UI.IconButton(w.frame, { glyph = L.GLYPH_CLOSE, tooltip = L.WELCOME_DISMISS_TIP,
    onClick = function() ScenePage.dismissWelcome() end })
  return w
end

-- Lay the welcome out in width; returns its height.
local function layoutWelcome(width)
  local w = P.welcome
  local inset, gap = Theme.metric("gap") + 2, Theme.metric("gap")
  local dw, dh = w.dismiss.frame:GetWidth(), w.dismiss.frame:GetHeight()
  local textW = math.max(1, width - 2 * inset - dw - gap)
  w.dismiss.frame:ClearAllPoints()
  w.dismiss.frame:SetPoint("TOPRIGHT", w.frame, "TOPRIGHT", -inset, -inset)
  local y = inset
  for i, label in ipairs({ w.title, w.lines[1], w.lines[2], w.lines[3] }) do
    label:setWidth(textW)
    label.frame:ClearAllPoints()
    label.frame:SetPoint("TOPLEFT", w.frame, "TOPLEFT", inset, -y)
    y = y + label.frame:GetHeight() + (i == 1 and gap or gap / 2)
  end
  return math.max(y - gap / 2 + inset, dh + 2 * inset)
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

local function instantiate(entry)
  local part = Guard.wrap(entry.build, "ScenePage." .. tostring(entry.name))(P.body, ScenePage)
  if type(part) ~= "table" or not part.frame then return end
  part.name = entry.name
  entry.part = part
end

-- Place the header and the sections one under another and size the page to them. A section whose
-- height changed (a row became an editor) calls this.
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
    local on = ns.Window.welcome == true and scene() ~= nil
    welcome.frame:SetShown(on)
    if on then
      welcome.frame:ClearAllPoints()
      welcome.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
      welcome.frame:SetWidth(inner)
      local h = layoutWelcome(inner)
      welcome.frame:SetHeight(h)
      y = y + h + pad
    end
  end
  local H = P.header
  H.frame:ClearAllPoints()
  H.frame:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
  H.frame:SetWidth(inner)
  local hh = layoutHeader(inner)
  H.frame:SetHeight(hh)
  y = y + hh + pad
  for _, entry in ipairs(sections) do
    local part = entry.part
    if part then
      local f = part.frame
      f:ClearAllPoints()
      f:SetPoint("TOPLEFT", P.body, "TOPLEFT", pad, -y)
      f:SetWidth(inner)
      local h = 0
      if part.layout then
        h = tonumber(Guard.wrap(part.layout, "ScenePage." .. tostring(part.name))(inner)) or 0
      else
        h = f:GetHeight() or 0
      end
      if h < 1 then h = 1 end
      f:SetHeight(h)
      part.top = y
      y = y + h + pad
    end
  end
  P.body:SetHeight(math.max(1, y))
  ScenePage.scrollTo(P.scroll:GetVerticalScroll())
end

-- Draw the scene shown again from the Store.
function ScenePage.render(changed)
  if not P.frame then return end
  local s = scene()
  if not s then
    P.scroll:Hide(); P.thumb:Hide()
    return
  end
  P.scroll:Show()
  renderHeader(s)
  for _, entry in ipairs(sections) do
    local part = entry.part
    if part and part.refresh then
      Guard.wrap(part.refresh, "ScenePage." .. tostring(part.name))(s, changed and true or false)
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
  for _, entry in ipairs(sections) do instantiate(entry) end
  UI.restyle(function() UI.fillColor(P.thumb, "line") end)
  return frame
end

-- Show a scene (nil: none). opts.rename starts renaming it; opts.editLine opens that line's editor.
function ScenePage.show(sceneId, opts)
  local changed = sceneId ~= current
  -- A cooldown being typed belongs to the scene it was typed for: let it go (and so save it there)
  -- before another scene comes in.
  if changed and P.header and P.header.cooldown.edit:HasFocus() then P.header.cooldown.edit:ClearFocus() end
  -- So is a new name half typed: letting the box go saves it on the scene it was typed for.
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
