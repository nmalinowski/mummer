local _, ns = ...

-- The emote picker (a popup with a filter box and a list of the client's emotes, "None" first, then
-- the favorites and the recently used ones under their own headings, each emote with its mood) and
-- the scene picker (a menu of the active voice's scenes). Shared by the line rows, the scene header
-- and the wheel editor. The popup is built on first use and used again after.
local Pickers = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local STRATA = "FULLSCREEN_DIALOG"
local CATCHER_LEVEL, POPUP_LEVEL = 2, 4   -- under the menu's (5 and up) and the question's (200)
local WIDTH, HEIGHT = 230, 300
local MARK = 6
local ROW_INSET = 4   -- between a row's edge and its marks, and between a mark and the text

local popup   -- { frame, panel, catcher, filter, list, anchor, onPick, current }

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- Close the emote picker. Nothing is called.
function Pickers.close()
  if not popup then return end
  popup.onPick, popup.anchor, popup.still = nil, nil, nil
  if popup.list then
    for _, row in ipairs(popup.list.rows) do row.hover = false end
  end
  if popup.frame:IsShown() then popup.frame:Hide() end
  if popup.catcher:IsShown() then popup.catcher:Hide() end
end

function Pickers.isOpen()
  return popup ~= nil and popup.frame:IsShown()
end

-- The emote picker's parts { frame, panel, catcher, filter, list }, or nil before it was first
-- opened. For tests and for a caller that must know where it is.
function Pickers.popup() return popup end

local function pick(token)
  local fn = popup.onPick
  Pickers.close()   -- first: the caller may open something of its own
  if token then ns.EmoteBook.used(token) end
  if fn then fn(token) end
end

local function emoteItem(emote)
  local mood = ns.EmoteBook.mood(emote.token)
  return { label = emote.label, token = emote.token, current = emote.token == popup.current,
           mood = ns.EmoteBook.moodLabel(mood), favourite = ns.EmoteBook.isFavourite(emote.token) }
end

-- The mood the filter text names in full ("sad", in the player's language or as the key), or nil.
local function moodNamed(needle)
  if needle == "" then return nil end
  for _, mood in ipairs(ns.EmoteBook.moods()) do
    if needle == mood or needle == (ns.EmoteBook.moodLabel(mood) or ""):lower() then return mood end
  end
end

-- Add the favorites and the recently used emotes to items, each under its heading when it has
-- any, and the heading over every emote when either had some.
local function addFavouritesAndRecent(items, byToken)
  local sectionsShown = 0
  for _, section in ipairs({ { L.EMOTE_FAVOURITES, ns.EmoteBook.favourites() },
                             { L.EMOTE_RECENT, ns.EmoteBook.recent() } }) do
    local first = true
    for _, token in ipairs(section[2]) do
      if byToken[token] then
        if first then items[#items + 1] = { label = section[1], header = true }; first = false end
        items[#items + 1] = emoteItem(byToken[token])
      end
    end
    if not first then sectionsShown = sectionsShown + 1 end
  end
  if sectionsShown > 0 then items[#items + 1] = { label = L.EMOTE_ALL, header = true } end
end

-- The items for the filter text: "None", then the emotes whose label or token contains it, or
-- whose mood it names. With no text, the favorites and the recently used come first under their
-- headings, then every emote under its own.
local function filtered(text)
  local needle = (text or ""):lower()
  local items = { { label = L.EMOTE_NONE, token = false, none = true,
                    current = popup.current == nil or popup.current == false or popup.current == "" } }
  local all, byToken = ns.Data.emotes(), {}
  for _, emote in ipairs(all) do byToken[emote.token] = emote end
  if needle == "" then addFavouritesAndRecent(items, byToken) end
  local mood = moodNamed(needle)
  for _, emote in ipairs(all) do
    if needle == "" or emote.label:lower():find(needle, 1, true) or emote.token:lower():find(needle, 1, true)
        or (mood and ns.EmoteBook.mood(emote.token) == mood) then
      items[#items + 1] = emoteItem(emote)
    end
  end
  return items
end

local function refilter(text)
  popup.list:setItems(filtered(text))
  popup.list:scrollTo(1)
end

-- A right click makes the emote a favorite, or takes it off, and the list is drawn again.
local function toggleFavourite(item)
  if not item.token then return end
  ns.EmoteBook.toggleFavourite(item.token)
  popup.list:setItems(filtered(popup.filter:get()))   -- the list keeps its scroll position
end

local function paintRow(row)
  local item = row.item
  if not item then return end
  local lit = row.hover and not item.header
  if lit then UI.fillColor(row.hl, "sel"); row.hl:Show() else row.hl:Hide() end
  local ink = lit and "selInk" or ((item.none or item.header) and "muted" or "ink")
  row.text:SetTextColor(Theme.color(ink))
  row.mood:SetTextColor(Theme.color(lit and "selInk" or "muted"))
  if item.current then UI.fillColor(row.mark, "accent"); row.mark:Show() else row.mark:Hide() end
  if item.favourite then UI.fillColor(row.fav, "accent"); row.fav:Show() else row.fav:Hide() end
end

local function createRow(row)
  row.hl = row:CreateTexture(nil, "BACKGROUND")
  row.hl:SetAllPoints(row)
  row.hl:Hide()
  row.mark = row:CreateTexture(nil, "ARTWORK")
  row.mark:SetSize(MARK, MARK)
  row.mark:SetPoint("LEFT", row, "LEFT", ROW_INSET, 0)
  row.mark:Hide()
  row.text = row:CreateFontString(nil, "OVERLAY")
  row.text:SetWordWrap(false)
  row.text:SetJustifyH("LEFT")
  row.text:SetJustifyV("MIDDLE")
  -- A favorite's mark at the right edge, and the emote's mood just left of it.
  row.fav = row:CreateTexture(nil, "ARTWORK")
  row.fav:SetSize(MARK, MARK)
  row.fav:SetPoint("RIGHT", row, "RIGHT", -ROW_INSET, 0)
  row.fav:Hide()
  row.mood = row:CreateFontString(nil, "OVERLAY")
  row.mood:SetWordWrap(false)
  row.mood:SetJustifyH("RIGHT")
  row.mood:SetPoint("RIGHT", row, "RIGHT", -ROW_INSET - MARK - ROW_INSET, 0)
  row.text:SetPoint("LEFT", row, "LEFT", ROW_INSET + MARK + ROW_INSET, 0)
  row.text:SetPoint("RIGHT", row.mood, "LEFT", -ROW_INSET, 0)
  script(row, "OnEnter", function(entered) entered.hover = true; paintRow(entered) end, "Pickers.enter")
  script(row, "OnLeave", function(left) left.hover = false; paintRow(left) end, "Pickers.leave")
  script(row, "OnHide", function(hidden) hidden.hover = false end, "Pickers.rowHide")
end

local function renderRow(row, item)
  UI.font(row.text, item.header and "small" or "body")
  UI.font(row.mood, "small")
  row.text:SetText(item.label)
  row.mood:SetText(item.mood or "")
  paintRow(row)
end

local function layout()
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  local filter, list = popup.filter, popup.list
  filter.frame:ClearAllPoints()
  filter.frame:SetPoint("TOPLEFT", popup.frame, "TOPLEFT", pad, -pad)
  filter.frame:SetPoint("TOPRIGHT", popup.frame, "TOPRIGHT", -pad, -pad)
  list.frame:ClearAllPoints()
  list.frame:SetPoint("TOPLEFT", filter.frame, "BOTTOMLEFT", 0, -gap)
  UI.font(popup.hint, "small")
  popup.hint:SetTextColor(Theme.color("muted"))
  popup.hint:ClearAllPoints()
  popup.hint:SetPoint("BOTTOMLEFT", popup.frame, "BOTTOMLEFT", pad, pad)
  popup.hint:SetPoint("BOTTOMRIGHT", popup.frame, "BOTTOMRIGHT", -pad, pad)
  list.frame:SetPoint("BOTTOMRIGHT", popup.frame, "BOTTOMRIGHT", -pad, pad + gap + (popup.hint:GetStringHeight() or 0))
end

local function build()
  popup = {}
  -- An invisible button over the screen under the popup: a click anywhere else closes it.
  local catcher = CreateFrame("Button", "MummerPickerCatcher", UIParent)
  popup.catcher = catcher
  catcher:SetAllPoints(UIParent)
  catcher:SetFrameStrata(STRATA)
  catcher:SetFrameLevel(CATCHER_LEVEL)
  catcher:EnableMouse(true)
  catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")   -- either button outside closes it
  catcher:Hide()
  script(catcher, "OnClick", function() Pickers.close() end, "Pickers.outside")
  UI.swallowWheel(catcher)
  -- The anchor went away (its window closed): so does the picker.
  script(catcher, "OnUpdate", function()
    if popup.anchor and not popup.anchor:IsVisible() then Pickers.close() end
  end, "Pickers.watch")

  local panel = UI.Panel(UIParent, { kind = "popup" })
  popup.panel, popup.frame = panel, panel.frame
  local frame = panel.frame
  frame:SetFrameStrata(STRATA)
  frame:SetFrameLevel(POPUP_LEVEL)
  if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
  frame:SetSize(WIDTH, HEIGHT)
  frame:Hide()
  script(frame, "OnHide", function() Pickers.close() end, "Pickers.hidden")

  popup.filter = UI.Edit(frame, {
    placeholder = L.EMOTE_FILTER,
    width = WIDTH - 2 * Theme.metric("pad"),
    onChange = function(text) refilter(text) end,
    -- Enter takes the first emote that matches what was typed.
    onEnter = function(text)
      if text == "" then return end
      for i = 2, #popup.list.items do
        local item = popup.list.items[i]
        if item.token then pick(item.token) return end
      end
    end,
    onEscape = function() Pickers.close() end,
  })
  popup.list = UI.List(frame, {
    create = createRow,
    render = renderRow,
    onClick = function(item, _, _, button)
      if item.header then return end
      if button == "RightButton" then toggleFavourite(item) return end
      pick(item.token)
    end,
    empty = L.EMOTE_NO_MATCH,
  })
  popup.hint = frame:CreateFontString(nil, "OVERLAY")
  popup.hint:SetWordWrap(true)
  popup.hint:SetJustifyH("LEFT")
  UI.font(popup.hint, "small")
  popup.hint:SetText(L.EMOTE_HINT)
  UI.onEscape(frame, function() Pickers.close() end, catcher)
  UI.escapePopup(catcher, function() Pickers.close() end)
  UI.restyle(layout)
end

-- Where the popup goes for its anchor: under it with left edges in line, above it when there is no
-- room below, kept on the screen.
local function place(anchor, scale)
  local frame = popup.frame
  local screenW, screenH = UIParent:GetWidth() / scale, UIParent:GetHeight() / scale
  local width, height = frame:GetWidth(), frame:GetHeight()
  local x, y = (screenW - width) / 2, (screenH + height) / 2
  local left, bottom, top = nil, nil, nil
  if anchor then left, bottom, top = anchor:GetLeft(), anchor:GetBottom(), anchor:GetTop() end
  if left and bottom and top then
    local ratio = anchor:GetEffectiveScale() / UIParent:GetEffectiveScale() / scale
    left, bottom, top = left * ratio, bottom * ratio, top * ratio
    x, y = left, bottom
    if y - height < 0 and top + height <= screenH then y = top + height end
  end
  if x + width > screenW then x = screenW - width end
  if x < 0 then x = 0 end
  if y > screenH then y = screenH end
  if y - height < 0 then y = height end
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
end

-- The popup is drawn at its anchor's scale, so it matches the window it belongs to.
local function anchorScale(anchor)
  local uiScale = UIParent:GetEffectiveScale()
  if anchor and uiScale > 0 then
    local scale = anchor:GetEffectiveScale() / uiScale
    if scale > 0 then return scale end
  end
  return 1
end

-- Open the emote picker at anchor (nil: the middle of the screen). current: the token chosen now
-- (nil or "" for none), marked in the list. onPick(token) is called with the token chosen, or with
-- false for "None". Typing in the filter box narrows the list to labels and tokens containing the
-- text, ignoring case; Enter takes the first match. Escape, a click elsewhere, or the anchor
-- hiding closes it without a call, and so does another voice being chosen or, when still is given,
-- a change to the saved data after which still() is false (the scene or line it is for went away).
-- The filter box has the keyboard while it is open. opts.fromKey: opened by a key binding, so the
-- filter takes the keyboard a frame later; given it in the same key press, it would type that key.
function Pickers.emote(anchor, current, onPick, still, opts)
  if not popup then build() end
  UI.Menu.close()
  if ns.IconPicker then ns.IconPicker.close() end
  Pickers.close()
  popup.anchor, popup.onPick, popup.current = anchor, onPick, current
  popup.still = type(still) == "function" and still or nil
  local scale = anchorScale(anchor)
  if popup.frame:GetScale() ~= scale then
    popup.frame:SetScale(scale)
    popup.panel.border:paint()
  end
  place(anchor, scale)
  popup.catcher:Show()
  popup.frame:Show()
  popup.filter:set("")
  refilter("")
  for i, item in ipairs(popup.list.items) do
    if item.current then popup.list:scrollTo(i) break end
  end
  if opts and opts.fromKey then
    ns.Client.after(0, function()
      if Pickers.isOpen() and popup.onPick == onPick then popup.filter:focus() end
    end)
  else
    popup.filter:focus()
  end
  return true
end

-- Open a menu of the active voice's scenes at anchor; a choice calls onPick(sceneId). A voice with
-- no scenes shows a line saying so. Returns what UI.Menu.open does.
function Pickers.scene(anchor, onPick)
  if ns.IconPicker then ns.IconPicker.close() end
  Pickers.close()
  local items = {}
  for _, scene in ipairs(ns.Store.voice().scenes) do
    local id = scene.id
    items[#items + 1] = { text = ns.ScenePage.inert(scene.name), onClick = function() if onPick then onPick(id) end end }
  end
  if #items == 0 then items[1] = { text = L.SCENE_PICKER_EMPTY, disabled = true } end
  return UI.Menu.open(anchor, items)
end

-- An emote chosen for another voice's scene, or for a scene or line that is gone, means nothing.
ns.Bus.on("store.changed", function(what)
  if not Pickers.isOpen() then return end
  if what == "active" or (popup.still and not popup.still()) then Pickers.close() end
end)

ns.Pickers = Pickers
