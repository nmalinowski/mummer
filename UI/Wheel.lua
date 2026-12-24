local _, ns = ...

-- The context wheel: hold its key, point, let go. Eight slots on a ring hold a scene or an emote,
-- in pages; the slot whose 45 degree sector holds the pointer (however far out) is chosen, and the
-- hub in the middle cancels or plays the suggestion. Suggest lights the best slot and marks a
-- second; slots never move. The key's release is a hardware event, so a scene is said at once
-- outdoors. With more than one page, a ring of page tabs sits between the hub and the slots:
-- pointing at a tab for a moment turns to that page. Where the player chose it, a quick tap of the
-- key leaves the wheel open: a click (a hardware event too) then chooses, and a right-click, Escape
-- or the key again closes it. Until then the frame takes no clicks, only the mouse wheel to turn
-- pages. Built on its first use. Lua 5.1 only.
local Wheel = {}
local W = Wheel
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local SLOTS = 8
local STEP = 360 / SLOTS
local RING_R = 118               -- slot centers from the wheel's center
local RING_R_TABS = 150          -- the same with the ring of page tabs inside the slots
local TAB_R = 86                 -- page tab centers from the wheel's center
local TAB_W, TAB_H = 38, 16
local TAB_DWELL = 0.3            -- seconds pointing at a page tab before the page turns
local TAP = 0.25                 -- a key let go of sooner than this, never off the hub, is a tap
local MAX_OPEN_STAYING = 30      -- seconds a wheel left open by a tap waits for a click
local ICON = 24                  -- a slot's icon
local HUB_R = 60                 -- inside this the pointer is "in the center"
local RIM_R = 112                -- the drawn rim and body
local SLOT_W, SLOT_H = 74, 40
local LABEL_INSET = 3
local GLOW_PAD = 14              -- the glow round the lit slot, beyond its edges
local DOT, DOT_GAP = 6, 6        -- the page dots under the ring
local HUB_TEXT_W = 2 * HUB_R - 20
local HUB_NEXT_H = 44
local REFRESH = 0.2              -- seconds between suggestion updates
local WHEEL_LEVEL = 250          -- the frame level, over the question's (200) and its panel's
local MAX_OPEN = 15              -- seconds; a wheel held longer closes by itself
local DIM = 0.4
local PAGE_KEYS = 9
local MAX_PAGES = 10
local THIN, THICK = 1, 3         -- slot edges: the second suggestion, the slot pointed at
local MEDIA = "Interface\\AddOns\\Mummer\\Media\\"
local RING_TEX, GLOW_TEX, DISC_TEX = MEDIA .. "ring", MEDIA .. "glow", MEDIA .. "disc"
local RING_SPAN = 240 / 256      -- the circle drawn in ring.tga and disc.tga spans this much of it
local DISC_SPAN = 252 / 256      -- (tools/make_textures.js)
local CTX = {}                   -- a wheel press has no event behind it: no context, as /mum <scene>
local FRAME_SLACK = 1e-6         -- frame times can add up a hair short of a threshold

local atan2 = math.atan2 or math.atan   -- Lua 5.1 has atan2; math.atan(y, x) elsewhere

W.page = 1          -- the page in front; remembered for the session
W.best, W.second = nil, nil
W.slots, W.dots = {}, {}
local open = false
local openedAt, sinceRank = 0, 0
local selected = 0  -- 0: the hub; 1 to 8: a slot
local bound = false -- the 1-9 page keys are overridden
local pressX, pressY = 0, 0   -- the pointer (GetCursorPosition) when the key went down
local leftHub = false         -- the pointer has been off the hub since the key went down
local staying = false         -- left open by a tap: clicks choose
local swallowUp = false       -- the key pressed again on a wheel left open: its release does nothing
local tabSince = 0            -- seconds pointing at the page tab now pointed at
local hovered = 0             -- what pick() last returned, kept between frames
local PICK_AGAIN = 0.5        -- re-pick at least this often, in case the wheel moved under the pointer
local hoverX, hoverY, hoverAt = 0, 0, -PICK_AGAIN   -- the pointer position and time of that pick
local ringR = RING_R          -- the slots' radius as laid out now
local bodyW, bodyH, dotsY = 0, 0, 0
local SLOT_LABEL_ROOM = SLOT_H - 2 * LABEL_INSET

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function inCombat() return InCombatLockdown ~= nil and InCombatLockdown() and true or false end

local function pages() return ns.Store.voice().wheel.pages end
local function currentPage() return pages()[W.page] end

-- An emote's label as the player types it ("/wave"); the token in lower case where unknown.
local function emoteName(token)
  local label
  for _, e in ipairs(ns.Data and ns.Data.emotes and ns.Data.emotes() or {}) do
    if e.token == token then label = e.label break end
  end
  return L("WHEEL_EMOTE_NAME", label or tostring(token):lower())
end

-- What a slot holds: { kind, scene, token, name, live, icon } or nil for an empty slot.
local function describe(slot)
  if type(slot) ~= "table" then return nil end
  if slot.kind == "scene" then
    local scene = ns.Store.scene(slot.id)
    return { kind = "scene", scene = scene, name = scene and scene.name or "", live = scene ~= nil and scene.enabled,
             icon = slot.icon or (scene and scene.icon) }
  elseif slot.kind == "emote" and type(slot.token) == "string" then
    return { kind = "emote", token = slot.token, name = emoteName(slot.token), live = true, icon = slot.icon }
  end
  return nil
end

-- Whether the ring of page tabs shows: more than one page, and the player has not turned it off.
local function tabsShown()
  return #pages() > 1 and ns.Store.settings().wheelPageRing ~= false
end

----------------------------------------------------------------------------------------------------
-- Choosing by the pointer
----------------------------------------------------------------------------------------------------

-- Whether the screen point x, y lies on frame f as drawn.
local function onFrame(f, x, y)
  if not f:IsShown() then return false end
  local left, bottom, width, height = f:GetRect()
  if not left then return false end
  local scale = f:GetEffectiveScale()
  x, y = x / scale, y / scale
  return x >= left and x <= left + width and y >= bottom and y <= bottom + height
end

local function onSlot(i, x, y) return onFrame(W.slots[i].frame, x, y) end

-- The page tab at the screen point x, y, or nil.
local function onTab(x, y)
  if not tabsShown() then return nil end
  for k = 1, #pages() do
    local tab = W.tabs[k]
    if tab and onFrame(tab, x, y) then return k end
  end
  return nil
end

-- The slot the pointer is in. 0 while it is within the hub's radius of where the key went down,
-- so a tap that never moved is always the center, unless it has gone onto a drawn slot the press
-- was not on (a ring moved to stay on screen can put one near the press). A page tab under the
-- pointer is -(its page). Past that, the slot whose sector holds its angle, measured from the
-- ring's center as drawn, so the slot the pointer is over is the slot chosen. On a wheel left open
-- by a tap the hub is measured from the ring's center, where the player now points with a click.
local function pick()
  local scale = W.body:GetEffectiveScale()
  local x, y = GetCursorPosition()
  local originX, originY = pressX, pressY
  if staying then
    local centerX, centerY = W.body:GetCenter()
    if centerX then originX, originY = centerX * scale, centerY * scale end
  end
  local fromOriginX, fromOriginY = (x - originX) / scale, (y - originY) / scale
  local inHub = fromOriginX * fromOriginX + fromOriginY * fromOriginY <= HUB_R * HUB_R
  local tab = onTab(x, y)
  if tab and not (inHub and onTab(originX, originY) == tab) then return -tab end
  if inHub then
    for i = 1, SLOTS do
      if onSlot(i, x, y) and not onSlot(i, originX, originY) then return i end
    end
    return 0
  end
  local centerX, centerY = W.body:GetCenter()
  if not centerX then return 0 end
  local dx, dy = x / scale - centerX, y / scale - centerY
  local deg = math.deg(atan2(dx, dy))   -- clockwise from straight up
  if deg < 0 then deg = deg + 360 end
  return math.floor((deg + STEP / 2) / STEP) % SLOTS + 1
end

-- pick() now, and remember it for the frames until the pointer moves again.
local function pickNow()
  local x, y = GetCursorPosition()
  hoverX, hoverY, hoverAt = x, y, GetTime()
  hovered = pick()
  return hovered
end

----------------------------------------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------------------------------------

local function paintSlot(i)
  local slot = W.slots[i]
  local info = slot.info
  local best, second, pointed = W.best == i, W.second == i, selected == i
  slot.glow:SetShown(best)
  if best then
    local r, g, b = Theme.color("accent")
    slot.glow:SetVertexColor(r, g, b, 0.8)
  end
  local edge = (pointed or best or second) and "accent" or "line"
  slot.border.thickness = pointed and THICK or THIN
  local showPlate = info ~= nil or pointed
  for _, piece in ipairs(slot.plate) do piece:SetShown(showPlate) end
  slot.empty:SetShown(not showPlate)
  if not showPlate then slot.empty:SetVertexColor(Theme.color("ink")) end
  local lit = best or (pointed and info and info.live)
  slot.border:setColors(edge, lit and "sel" or (info and "page" or "side"))
  slot.label:SetTextColor(Theme.color(lit and "selInk" or "ink"))
  slot.label:SetText(info and ns.ScenePage.inert(info.name) or (pointed and L.WHEELVIEW_EMPTY or ""))
  local icon = info and info.icon
  slot.icon:SetShown(icon ~= nil)
  if icon then slot.icon:SetTexture(icon) end
  local inset = icon and ICON + 2 * LABEL_INSET + 1 or LABEL_INSET
  slot.label:SetPoint("TOPLEFT", slot.frame, "TOPLEFT", inset, -LABEL_INSET)
  slot.frame:SetAlpha(info and info.live and 1 or DIM)
end

local function paintHub()
  local name, sub = "", staying and L.WHEEL_CLICK or L.WHEEL_CANCEL
  local page = currentPage()
  local empty = true
  for i = 1, SLOTS do if W.slots[i].info then empty = false break end end
  if selected < 0 then
    local tabPage = -selected
    name = ns.Store.pageName(tabPage) or L("WHEEL_PAGE", tabPage)
    sub = tabPage == W.page and L.WHEEL_PAGE_HERE or (staying and L.WHEEL_PAGE_CLICK or L.WHEEL_PAGE_HOLD)
  elseif empty then
    sub = L.WHEEL_EMPTY
  else
    local index = selected ~= 0 and selected or W.best
    local info = index and page and W.slots[index].info
    if info and info.kind == "emote" then
      name, sub = info.name, L.WHEEL_EMOTE
    elseif info and info.scene then
      name = info.scene.name   -- escaped once, below
      if not info.scene.enabled then
        sub = L.WHEEL_OFF
      else
        local text, emote = ns.Speaker.preview(info.scene, CTX)
        -- The line comes as chat will send it, its pipes already doubled: shown as it will read.
        if text and text ~= "" then sub = L("WHEEL_NEXT", text)
        elseif emote then sub = L("WHEEL_NEXT", emoteName(emote))
        else sub = L.WHEEL_NO_LINES end
      end
    end
  end
  local focus = selected > 0 and selected or (selected == 0 and W.best or nil)
  W.art:focus(focus)
  W.hubRim:SetVertexColor(Theme.color(focus and "accent" or "line"))
  W.hubName:SetText(ns.ScenePage.inert(name))
  W.hubName:SetShown(name ~= "")
  W.hubText:SetText(sub)
  W.hubText:ClearAllPoints()
  if name ~= "" then
    W.hubText:SetPoint("TOP", W.hub, "CENTER", 0, -2)
  else
    W.hubText:SetPoint("CENTER", W.hub, "CENTER", 0, 0)
  end
end

local function paintTabs()
  local n, shown = #pages(), tabsShown()
  for k, tab in ipairs(W.tabs) do
    local on = shown and k <= n
    tab:SetShown(on)
    if on then
      local here, pointed = k == W.page, selected == -k
      tab.border.thickness = pointed and THICK or THIN
      tab.border:setColors((here or pointed) and "accent" or "line", here and "sel" or "side")
      tab.label:SetTextColor(Theme.color(here and "selInk" or "ink"))
      tab.label:SetText(ns.ScenePage.inert(ns.Store.pageName(k) or tostring(k)))
    end
  end
end

local function paintDots()
  local n = #pages()
  local dots = W.dots
  for k = #dots, 1, -1 do dots[k] = nil end
  for k, dot in ipairs(W.dotPool) do
    local shown = n > 1 and k <= n and not tabsShown()
    dot:SetShown(shown)
    if shown then
      dots[k] = dot
      local r, g, b, a = Theme.color(k == W.page and "accent" or "line")
      dot:SetVertexColor(r, g, b, a)
      dot:ClearAllPoints()
      dot:SetPoint("CENTER", W.body, "CENTER", (k - (n + 1) / 2) * (DOT + DOT_GAP), -dotsY)
    end
  end
end

local function paintAll()
  for i = 1, SLOTS do paintSlot(i) end
  paintHub()
  paintDots()
  paintTabs()
end

-- The slots' radius, the body's size and the page tabs' places: wider with the ring of tabs.
local function layout()
  ringR = tabsShown() and RING_R_TABS or RING_R
  dotsY = ringR + SLOT_H / 2 + 10
  bodyW, bodyH = 2 * (ringR + SLOT_W / 2), 2 * (dotsY + DOT)
  W.body:SetSize(bodyW, bodyH)
  W.art:layout(ringR - 6)
  for i = 1, SLOTS do
    local angle = math.rad((i - 1) * STEP)
    local slotFrame = W.slots[i].frame
    slotFrame:ClearAllPoints()
    slotFrame:SetPoint("CENTER", W.body, "CENTER", math.sin(angle) * ringR, math.cos(angle) * ringR)
  end
  local n = #pages()
  for k, tab in ipairs(W.tabs) do
    tab:ClearAllPoints()
    if k <= n then
      local angle = math.rad((k - 1) * 360 / n)
      tab:SetPoint("CENTER", W.body, "CENTER", math.sin(angle) * TAB_R, math.cos(angle) * TAB_R)
    end
  end
end

-- The page's slots read again from the saved data.
local function loadSlots()
  local page = currentPage() or {}
  W.art:populate(page)
  for i = 1, SLOTS do W.slots[i].info = describe(page[i]) end
end

local function rank()
  W.best, W.second = ns.Suggest.rank(currentPage())
end

-- Fonts and theme colors: on build and on every theme change.
local function restyle()
  if not W.body then return end
  W.hubFill:SetVertexColor(Theme.color("bg"))
  W.hubRim:SetVertexColor(Theme.color("line"))
  UI.font(W.hubName, "head"); W.hubName:SetTextColor(Theme.color("accent"))
  UI.font(W.hubText, "small"); W.hubText:SetTextColor(Theme.color("ink"))
  -- Two lines of a name must fit a slot: the small font where the body font is too tall for that.
  local _, size = Theme.font("body")
  local font = (tonumber(size) or 0) * 2 <= SLOT_LABEL_ROOM and "body" or "small"
  for i = 1, SLOTS do UI.font(W.slots[i].label, font) end
  for _, tab in ipairs(W.tabs) do UI.font(tab.label, "small") end
  if open then paintAll() end
end

----------------------------------------------------------------------------------------------------
-- Building
----------------------------------------------------------------------------------------------------

local function circle(parent, path, layer, sublevel, radius, span)
  local texture = parent:CreateTexture(nil, layer, nil, sublevel)
  texture:SetTexture(path)
  local size = 2 * radius / span
  texture:SetSize(size, size)
  texture:SetPoint("CENTER", parent, "CENTER", 0, 0)
  return texture
end

local function buildSlot(i)
  local slot = {}
  local f = CreateFrame("Frame", nil, W.art.frame)
  slot.frame = f
  f:SetSize(SLOT_W, SLOT_H)
  local angle = math.rad((i - 1) * STEP)
  f:SetPoint("CENTER", W.body, "CENTER", math.sin(angle) * RING_R, math.cos(angle) * RING_R)
  slot.icon = f:CreateTexture(nil, "ARTWORK")
  slot.icon:SetSize(ICON, ICON)
  slot.icon:SetPoint("LEFT", f, "LEFT", LABEL_INSET + 1, 0)
  slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)   -- the icon's own border trimmed, as action buttons do
  slot.icon:Hide()
  slot.glow = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  slot.glow:SetTexture(GLOW_TEX)
  slot.glow:SetPoint("TOPLEFT", f, "TOPLEFT", -GLOW_PAD, GLOW_PAD)
  slot.glow:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", GLOW_PAD, -GLOW_PAD)
  slot.glow:Hide()
  slot.border = UI.border(f, "line", "side", nil, THIN)
  local b = slot.border
  slot.plate = { b.bg, b.top, b.bottom, b.left, b.right }
  slot.empty = circle(f, RING_TEX, "ARTWORK", 0, 7, RING_SPAN)
  slot.label = f:CreateFontString(nil, "OVERLAY")
  slot.label:SetPoint("TOPLEFT", f, "TOPLEFT", LABEL_INSET, -LABEL_INSET)
  slot.label:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -LABEL_INSET, LABEL_INSET)
  slot.label:SetWordWrap(true)
  slot.label:SetJustifyH("CENTER")
  slot.label:SetJustifyV("MIDDLE")
  if slot.label.SetMaxLines then slot.label:SetMaxLines(2) end
  UI.font(slot.label, "body")
  W.slots[i] = slot
end

local function buildTab(k)
  local tab = CreateFrame("Frame", nil, W.art.frame)
  tab:SetSize(TAB_W, TAB_H)
  tab.border = UI.border(tab, "line", "side", nil, THIN)
  tab.label = tab:CreateFontString(nil, "OVERLAY")
  tab.label:SetPoint("TOPLEFT", tab, "TOPLEFT", 2, -1)
  tab.label:SetPoint("BOTTOMRIGHT", tab, "BOTTOMRIGHT", -2, 1)
  tab.label:SetWordWrap(false)
  tab.label:SetJustifyH("CENTER")
  UI.font(tab.label, "small")
  tab:Hide()
  W.tabs[k] = tab
end

local function build()
  -- A full-screen layer that takes the mouse wheel (pages turn wherever the pointer is) and no clicks.
  local f = CreateFrame("Frame", "MummerWheel", UIParent)
  W.frame = f
  f:Hide()
  f:SetFrameStrata("FULLSCREEN_DIALOG")
  f:SetFrameLevel(WHEEL_LEVEL)   -- above the menus, the emote picker and the question (200)
  f:SetAllPoints(UIParent)
  f:EnableMouse(false)
  f:EnableMouseWheel(true)
  script(f, "OnMouseWheel", function(_, delta) W.flip(delta < 0 and 1 or -1) end, "Wheel.flip")
  -- Clicks reach the wheel only once a tap has left it open (EnableMouse then).
  script(f, "OnMouseDown", function(_, button) W.click(button) end, "Wheel.click")
  -- Escape cancels the wheel without closing the window underneath (UISpecialFrames stays as combat fallback).
  script(f, "OnHide", function() if open then W.close() end end, "Wheel.hide")
  UI.onEscape(f, function() if open then W.close() end end)
  if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "MummerWheel") end

  local body = CreateFrame("Frame", nil, f)
  W.body = body
  body:SetSize(2 * (RING_R + SLOT_W / 2), 2 * (RING_R + SLOT_H / 2 + 10 + DOT))
  body:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  W.art = UI.Compass(body, RIM_R)
  for i = 1, SLOTS do buildSlot(i) end
  W.tabs = {}
  for k = 1, MAX_PAGES do buildTab(k) end

  local hub = CreateFrame("Frame", nil, W.art.frame)
  W.hub = hub
  hub:SetSize(2 * HUB_R, 2 * HUB_R)
  hub:SetPoint("CENTER", body, "CENTER", 0, 0)
  W.hubFill = circle(hub, DISC_TEX, "BACKGROUND", 0, HUB_R, DISC_SPAN)
  W.hubRim = circle(hub, RING_TEX, "BORDER", 0, HUB_R, RING_SPAN)
  local name = hub:CreateFontString(nil, "OVERLAY")
  W.hubName = name
  name:SetWordWrap(false)
  name:SetJustifyH("CENTER")
  name:SetWidth(HUB_TEXT_W)
  name:SetPoint("BOTTOM", hub, "CENTER", 0, 2)
  local sub = hub:CreateFontString(nil, "OVERLAY")
  W.hubText = sub
  sub:SetWordWrap(true)
  sub:SetJustifyH("CENTER")
  sub:SetJustifyV("TOP")
  sub:SetSize(HUB_TEXT_W, HUB_NEXT_H)

  W.dotPool = {}
  for k = 1, MAX_PAGES do
    local dot = body:CreateTexture(nil, "ARTWORK")
    dot:SetTexture(DISC_TEX)
    dot:SetSize(DOT, DOT)
    dot:Hide()
    W.dotPool[k] = dot
  end

  -- The buttons keys 1 to 9 click while the wheel is open (override bindings, out of combat).
  for n = 1, PAGE_KEYS do
    local button = CreateFrame("Button", "MummerWheelPage" .. n, f)
    button:EnableMouse(false)
    button:RegisterForClicks("AnyDown")   -- a key's up never clicks: one press, one page
    script(button, "OnClick", function() W.jump(n) end, "Wheel.key")
  end

  script(f, "OnUpdate", function(_, elapsed)
    if not open then f:Hide() return end
    if GetTime() - openedAt >= (staying and MAX_OPEN_STAYING or MAX_OPEN) then W.close() return end
    sinceRank = sinceRank + (elapsed or 0)
    local changed = false
    if sinceRank >= REFRESH - FRAME_SLACK then
      sinceRank = 0
      local best, second = W.best, W.second
      rank()
      changed = best ~= W.best or second ~= W.second
    end
    -- What the pointer is on only changes when it moves (or the wheel does): re-picking every
    -- frame would re-measure every tab and slot at frame rate for nothing.
    local x, y = GetCursorPosition()
    if x ~= hoverX or y ~= hoverY or GetTime() - hoverAt >= PICK_AGAIN then pickNow() end
    local pointed = hovered
    if pointed ~= 0 then leftHub = true end
    if pointed ~= selected then selected = pointed; tabSince = 0; changed = true end
    -- Pointing at a page tab for a moment turns to its page (a click does it at once).
    if selected < 0 and -selected ~= W.page then
      tabSince = tabSince + (elapsed or 0)
      if tabSince >= TAB_DWELL - FRAME_SLACK then W.jump(-selected) changed = false end
    end
    if changed then
      for i = 1, SLOTS do paintSlot(i) end
      paintHub()
      paintTabs()
    end
  end, "Wheel.update")

  UI.restyle(restyle)
end

----------------------------------------------------------------------------------------------------
-- Keys 1-9
----------------------------------------------------------------------------------------------------

-- Never while InCombatLockdown(): override bindings are refused then. Combat beginning with the
-- wheel open clears them as PLAYER_REGEN_DISABLED arrives, before the lockdown starts. Where the
-- game forbade them on this build the keys are left alone and pages turn with the mouse wheel.
-- The keys the wheel itself is bound to: a number key among them is left alone, or its release
-- would go to the page button and the wheel would never hear it let go.
local function wheelKeys()
  local keys = {}
  if type(GetBindingKey) ~= "function" then return keys end
  local found = { pcall(GetBindingKey, "MUMMER_WHEEL") }
  if not found[1] then return keys end
  for i = 2, #found do
    local key = ns.Client.readString(found[i])
    if key then keys[key] = true end
  end
  return keys
end

local function bindKeys()
  if bound or inCombat() or type(SetOverrideBindingClick) ~= "function" then return end
  if ns.Debug.isBlocked("SetOverrideBindingClick") then return end
  local own, any = wheelKeys(), false
  for n = 1, PAGE_KEYS do
    local key = tostring(n)
    if not own[key] then
      local blocks = ns.Debug.blocks()
      ns.Debug.run("SetOverrideBindingClick", SetOverrideBindingClick, W.frame, true, key, "MummerWheelPage" .. n)
      if ns.Debug.blocks() ~= blocks then break end
      any = true
    end
  end
  if any then bound = true end
end

local function unbindKeys()
  if not bound or inCombat() or type(ClearOverrideBindings) ~= "function" then return end
  ClearOverrideBindings(W.frame)
  bound = false
end

local function numberKeyHeld()
  if type(IsKeyDown) ~= "function" then return false end
  for n = 1, PAGE_KEYS do
    if IsKeyDown(tostring(n)) then return true end
  end
  return false
end

-- The keys are let go of from the next frame on, once no number key is held: a key still down
-- as they were cleared would send its key-up to the action button bound to it.
local function unbindSoon()
  if not bound then return end
  if not W.keyWatch then
    local f = CreateFrame("Frame")   -- no parent: runs with the interface hidden too
    W.keyWatch = f
    f:Hide()
    script(f, "OnUpdate", function()
      if open or not bound then f:Hide() return end
      if numberKeyHeld() then return end
      unbindKeys()
      if not bound then f:Hide() end
    end, "Wheel.keys")
  end
  W.keyWatch:Show()
end

----------------------------------------------------------------------------------------------------
-- Opening, choosing, closing
----------------------------------------------------------------------------------------------------

-- Center the wheel on the pointer, the whole of it kept on the screen.
local function placeAtPointer()
  local body = W.body
  body:SetScale(ns.Store.settings().wheelScale or 1)
  hoverAt = -PICK_AGAIN   -- the wheel moved: what the pointer is on is picked again on the next frame
  local scale = body:GetEffectiveScale()
  local x, y = GetCursorPosition()
  x, y = x / scale, y / scale
  local ratio = UIParent:GetEffectiveScale() / scale
  local screenW, screenH = UIParent:GetWidth() * ratio, UIParent:GetHeight() * ratio
  local halfW = bodyW / 2 + GLOW_PAD   -- the lit slot's glow included
  local halfH = math.max(bodyH / 2, ringR + SLOT_H / 2 + GLOW_PAD)
  if x > screenW - halfW then x = screenW - halfW end
  if x < halfW then x = halfW end
  if y > screenH - halfH then y = screenH - halfH end
  if y < halfH then y = halfH end
  body:ClearAllPoints()
  body:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x, y)
end

function Wheel.isOpen() return open end

-- Whether a tap left the wheel open for a click.
function Wheel.staying() return staying end

-- Clicks on (EnableMouse) only while a tap holds the wheel open.
local function setStaying(on)
  staying = on
  hoverAt = -PICK_AGAIN   -- the hub is measured from elsewhere now: pick again on the next frame
  if W.frame then W.frame:EnableMouse(on) end
end

-- The slot the pointer is in now (0: the hub), as last drawn.
function Wheel.selected() return selected end

-- Open the wheel at the pointer. Nothing before the saved data is ready, nothing if already open.
function Wheel.open()
  if open then return false end
  if not (ns.Store.ready and ns.Store.ready()) then return false end
  if not W.frame then build() end
  -- A menu, emote picker or question left up would sit under the wheel waiting: put away, unanswered.
  UI.Menu.close()
  if ns.Pickers then ns.Pickers.close() end
  if ns.IconPicker then ns.IconPicker.close() end
  UI.closeConfirm()
  pressX, pressY = GetCursorPosition()
  local n = #pages()
  if W.page > n or W.page < 1 then W.page = 1 end
  setStaying(false)
  leftHub, swallowUp, tabSince = false, false, 0
  layout()
  placeAtPointer()
  open, openedAt, sinceRank = true, GetTime(), 0
  W.frame:Show()
  loadSlots()
  rank()
  selected = pickNow()
  paintAll()
  W.art:focus(W.art.active, true)
  bindKeys()
  return true
end

function Wheel.close()
  if not W.frame then return end
  open = false
  setStaying(false)
  W.frame:Hide()
  unbindSoon()
end

local function play(slot)
  if type(slot) ~= "table" then return end
  if slot.kind == "emote" then
    if type(slot.token) == "string" and slot.token ~= "" then
      ns.Client.emote(slot.token)
      ns.Store.countUse("emote", slot.token)
    end
    return
  end
  local scene = slot.kind == "scene" and ns.Store.scene(slot.id)
  if not scene then return end
  ns.Store.countUse("scene", scene.id)
  -- A scripted scene answers "primed" while its steps play (its first is said on this key press):
  -- Activity hears how it ended, not that a key press is awaited.
  local outcome, text = ns.Speaker.play(scene, CTX, { hardware = true, onResult = function(result, sentText)
    ns.Log.add({ outcome = result, sceneId = scene.id, text = sentText })
  end })
  if outcome == "primed" then return end
  local wait = outcome == "cooldown" and ns.Speaker.cooldownLeft(scene) or nil
  ns.Log.add({ outcome = outcome, sceneId = scene.id, text = text, wait = wait })
end

-- Play a slot ({ kind = "scene", id } or { kind = "emote", token }) as the wheel does, from a key
-- press or a click: the minimap's quick menu, the favorite scene keys and the emote search key.
function Wheel.playSlot(slot) play(slot) end

-- What pointed (from pick) chooses on the page in front: the suggestion for the hub (as last ranked,
-- not a fresh ranking that may have moved since the last draw), nothing for a page tab.
local function chosen(pointed)
  local page = currentPage()
  if not page or pointed < 0 then return nil end
  if pointed == 0 then return W.best and page[W.best] or nil end
  return page[pointed]
end

-- The key let go: choose what the pointer is on and close. In the hub: the suggestion, or nothing.
-- Past the time limit (a wheel left open with no frame drawn to close it): nothing.
function Wheel.release()
  if not open then return end
  if swallowUp then swallowUp = false return end
  if staying then return end
  local held = GetTime() - openedAt
  local pointed = pickNow()
  -- A quick tap that never left the hub leaves the wheel open for a click, where chosen.
  if ns.Store.settings().wheelTap == "stay" and held < TAP and pointed == 0 and not leftHub then
    setStaying(true)
    openedAt = GetTime()
    selected = pickNow()
    paintAll()
    return
  end
  local slot
  if held < MAX_OPEN then slot = chosen(pointed) end
  W.close()   -- first: what is played cannot leave the wheel up
  play(slot)
end

-- A click on a wheel left open by a tap: a slot or the hub chooses, a page tab turns to its page,
-- the right button closes. A click is a hardware event, so the scene is said at once outdoors.
function Wheel.click(button)
  if not open or not staying then return end
  if button == "RightButton" then W.close() return end
  local pointed = pickNow()
  if pointed < 0 then W.jump(-pointed) return end
  local slot = chosen(pointed)
  W.close()
  play(slot)
end

-- The key pressed again on a wheel a tap left open: what the pointer is on, as a click would.
function Wheel.press()
  if not open then return Wheel.open() end
  if not staying then return false end
  swallowUp = true
  local slot = chosen(pickNow())
  W.close()
  play(slot)
  return true
end

-- Turn the page by step (1 next, -1 back), wrapping.
function Wheel.flip(step)
  if not open then return end
  local n = #pages()
  W.jump((W.page - 1 + step) % n + 1)
end

-- Go to page n where there is one.
function Wheel.jump(n)
  if not open or not pages()[n] then return end
  W.page = n
  tabSince = 0
  loadSlots(); rank(); paintAll()
  W.art:focus(W.art.active, true)
end

-- The key binding (Bindings.xml, runOnUp): "down" opens, "up" chooses and closes.
Mummer_Wheel = Guard.wrap(function(keystate)
  if keystate == "up" then Wheel.release() else Wheel.press() end
end, "Mummer_Wheel")

ns.Client.listen("PLAYER_ENTERING_WORLD", function() if open then Wheel.close() end end)
ns.Client.listen("PLAYER_LEAVING_WORLD", function() if open then Wheel.close() end end)
ns.Client.listen("PLAYER_REGEN_DISABLED", function()
  if bound and type(ClearOverrideBindings) == "function" then ClearOverrideBindings(W.frame); bound = false end
end)
ns.Client.listen("PLAYER_REGEN_ENABLED", function() if not open then unbindSoon() end end)

ns.Bus.on("settings.changed", function(what)
  -- The scale changed under the drawn wheel: its borders are snapped to whole pixels of the old
  -- scale, so the wheel is painted again (as the wheelPageRing change below already does).
  if what == "wheelScale" and open then placeAtPointer(); paintAll() end
  if what == "reduceMotion" and open then W.art:focus(W.art.active) end
end)
ns.Bus.on("settings.changed", function(what)
  if what == "wheelPageRing" and open then layout(); placeAtPointer(); paintAll() end
end)
ns.Bus.on("store.changed", function()
  if not open then return end
  local n = #pages()
  if W.page > n then W.page = n end
  layout(); loadSlots(); rank(); paintAll()
end)

ns.Wheel = Wheel
