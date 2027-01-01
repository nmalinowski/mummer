local _, ns = ...

-- The Wheel view: the wheel editor. A picture of the ring laid out like the wheel itself (eight
-- slots round a hub, slot 1 at the top and on clockwise, the page dots under it). A click on a slot
-- opens a menu (a scene, an emote, an icon, or Clear); a slot dragged onto another swaps the two.
-- Under the ring the page controls: back and on, the page's name, "+ Page" and "Remove page" (a
-- question first when the page holds anything; the last page stays). Beside the ring the wheel's
-- key: the key bound now, "Set key" (the next key pressed, with its modifiers, out of combat only),
-- "Clear key", how suggestions work and how to try it. Built on the window's first use of the view.
-- Lua 5.1 only.
local View = {}
local V = View
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local COMMAND = "MUMMER_WHEEL"
local SLOTS = 8
local STEP = 360 / SLOTS
local RING_R = 106               -- slot centers from the ring's center
local SLOT_W, SLOT_H = 72, 34    -- far enough apart at RING_R that no two slots touch
local HUB_R = 50
local LABEL_INSET = 3
local ICON = 18                  -- a slot's icon, left of its name
local RING_W = 2 * (RING_R + SLOT_W / 2)
local RING_H = 2 * (RING_R + SLOT_H / 2)
local DOT, DOT_HIT, DOT_GAP = 8, 12, 4   -- a page dot, the button round it, the room between
local PANEL_MAX = 340            -- the key panel grows no wider than this
local DIM = 0.45                 -- a switched-off scene, and the slot being dragged
local MAX_PAGES = 10
local MEDIA = "Interface\\AddOns\\Mummer\\Media\\"
local RING_TEX, DISC_TEX = MEDIA .. "ring", MEDIA .. "disc"
local RING_SPAN = 240 / 256      -- the circle drawn in ring.tga and disc.tga spans this much of it
local DISC_SPAN = 252 / 256      -- (tools/make_textures.js)
-- Keys that are only a modifier: pressed alone they are not the key the player means.
local MODIFIERS = { LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
                    LMETA = true, RMETA = true, UNKNOWN = true }
-- The mouse buttons the wheel can be bound to, as the game writes them. The left and right buttons
-- are not among them: they click and turn the camera.
local MOUSE_KEYS = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

V.page = 1          -- the page shown; remembered for the session
V.slots, V.dots = {}, {}
local capturing = false
local dragFrom, dropOn, dragVoice   -- dragVoice: the voice the drag began on

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function inCombat() return InCombatLockdown ~= nil and InCombatLockdown() and true or false end

local function pages() return ns.Store.voice().wheel.pages end

-- The active voice's key. A question, menu, picker or drag remembers it, and does nothing once
-- the player has switched to another voice.
local function voiceKey()
  local voice = ns.Store.voice()
  return voice and voice.key
end

-- fn, made to do nothing unless the voice is still the one active now.
local function forVoice(fn)
  local key = voiceKey()
  return function(...)
    if voiceKey() ~= key then return end
    return fn(...)
  end
end

local function currentPage() return pages()[V.page] end

local function countText(n, oneKey, manyKey)
  if n == 1 then return L[oneKey] end
  return L(manyKey, n)
end

-- An emote's label as the player types it ("/wave"); the token in lower case where unknown.
local function emoteName(token)
  local label
  for _, e in ipairs(ns.Data and ns.Data.emotes and ns.Data.emotes() or {}) do
    if e.token == token then label = e.label break end
  end
  return L("WHEEL_EMOTE_NAME", label or tostring(token):lower())
end

-- What a saved slot holds: { kind, id, token, name, live, icon (the slot's own), shown (the icon
-- drawn: the slot's own, else its scene's) }, or nil for an empty slot (and for one whose scene is
-- no longer there).
local function describe(slot)
  if type(slot) ~= "table" then return nil end
  if slot.kind == "scene" then
    local scene = type(slot.id) == "number" and ns.Store.scene(slot.id) or nil
    if not scene then return nil end
    return { kind = "scene", id = scene.id, name = scene.name, live = scene.enabled ~= false,
             icon = slot.icon, shown = slot.icon or scene.icon }
  elseif slot.kind == "emote" and type(slot.token) == "string" and slot.token ~= "" then
    return { kind = "emote", token = slot.token, name = emoteName(slot.token), live = true,
             icon = slot.icon, shown = slot.icon }
  end
  return nil
end

-- A slot as Store.setSlot takes it (false: empty).
local function asSlot(info)
  if not info then return false end
  if info.kind == "scene" then return { kind = "scene", id = info.id, icon = info.icon } end
  return { kind = "emote", token = info.token, icon = info.icon }
end

local function filled()
  local n = 0
  for i = 1, SLOTS do if V.slots[i].info then n = n + 1 end end
  return n
end

----------------------------------------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------------------------------------

local function paintSlot(i)
  local slot = V.slots[i]
  local info = slot.info
  local target = dropOn == i and dragFrom ~= i
  local lit = target or slot.hover
  slot.border.thickness = lit and 2 or 1
  slot.border:setColors(lit and "accent" or "line", lit and "sel" or (info and "chip" or "page"))
  local icon = info and info.shown
  slot.icon:SetShown(icon ~= nil)
  if icon then slot.icon:SetTexture(icon) end
  slot.label:SetPoint("TOPLEFT", slot.frame, "TOPLEFT", LABEL_INSET + (icon and ICON + 2 or 0), -LABEL_INSET)
  if info then
    slot.label:SetText(ns.ScenePage.inert(info.name))
    slot.label:SetTextColor(Theme.color(lit and "selInk" or "chipInk"))
  else
    slot.label:SetText(L.WHEELVIEW_EMPTY)
    slot.label:SetTextColor(Theme.color(lit and "selInk" or "muted"))
  end
  local alpha = 1
  if dragFrom == i or (info and not info.live) then alpha = DIM end
  slot.frame:SetAlpha(alpha)
end

local function paintSlots()
  local page = currentPage() or {}
  V.art:populate(page)
  for i = 1, SLOTS do
    local slot = V.slots[i]
    slot.info = describe(page[i])
    paintSlot(i)
    if slot.hover and GameTooltip and GameTooltip:IsOwned(slot.frame) then UI.Tooltip.show(slot.frame) end
  end
end

local shownVoice, shownPage

local function paintPages()
  local n = #pages()
  local key = ns.Store.voice().key
  if key ~= shownVoice or V.page ~= shownPage then
    if V.pageName.edit:HasFocus() then V.pageName.edit:ClearFocus() end
    shownVoice, shownPage = key, V.page
  end
  V.pageLabel:setText(L("WHEELVIEW_PAGE", V.page, n))
  V.hubTitle:SetText(ns.ScenePage.inert(ns.Store.pageName(V.page) or L("WHEEL_PAGE", V.page)))
  V.hubText:SetText(countText(filled(), "WHEELVIEW_SLOT_ONE", "WHEELVIEW_SLOTS"))
  V.prev:setEnabled(V.page > 1)
  V.next:setEnabled(V.page < n)
  V.addPage:setEnabled(n < MAX_PAGES)
  V.removePage:setEnabled(n > 1)
  if not V.pageName.focused then V.pageName:set(ns.Store.pageName(V.page) or "") end
  for k, dot in ipairs(V.dots) do
    dot:SetShown(n > 1 and k <= n)
    local r, g, b, a = Theme.color(k == V.page and "accent" or "line")
    dot.disc:SetVertexColor(r, g, b, a)
    local size = k == V.page and DOT + 2 or DOT - 2
    dot.disc:SetSize(size, size)
  end
end

local function setStatus(text)
  V.statusText = text
  V.status:setText(text or "")
  V.status.frame:SetShown(text ~= nil)
end

local function paintKey()
  local key = ns.Client.bindingText(COMMAND)
  local keyLabel = V.keyText
  if key then
    keyLabel.font, keyLabel.color, keyLabel.text = "body", "ink", L("WHEELVIEW_KEY", key)
    V.try:setText(L("WHEELVIEW_TRY", key))
  else
    keyLabel.font, keyLabel.color, keyLabel.text = "head", "accent", L.WHEELVIEW_UNBOUND
    V.try:setText(L.WHEELVIEW_TRY_UNBOUND)
  end
  keyLabel:paint()
  V.setKey:setText(capturing and L.WHEELVIEW_PRESS or L.WHEELVIEW_SET_KEY)
  V.clearKey:setEnabled(key ~= nil and not capturing)
end

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

-- The page controls under the ring, left to right.
local function pageControls()
  return { V.prev.frame, V.pageHolder, V.next.frame, V.pageName.frame, V.addPage.frame, V.removePage.frame }
end

-- Every page control the player sees, and every part of the key panel (for the layout checks).
function View.pageParts()
  local out = pageControls()
  for _, dot in ipairs(V.dots) do out[#out + 1] = dot end
  return out
end

function View.keyParts()
  return { V.keyHeading.frame, V.keyText.frame, V.setKey.frame, V.clearKey.frame, V.status.frame,
           V.explain.frame, V.try.frame, V.preferences.frame, V.hint.frame }
end

-- Left: the heading, the ring, its page dots, the page controls. Right: the key panel.
function View.layout()
  local f = V.frame
  if not f then return end
  local width = f:GetWidth()
  if not width or width <= 0 then return end
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")

  -- The heading keeps to the room left of the key panel (a long one is cut short).
  local room = RING_W
  V.heading:setWidth(nil)
  if V.heading.frame:GetWidth() > room then V.heading:setWidth(room) end
  V.heading.frame:ClearAllPoints()
  V.heading.frame:SetPoint("TOP", f, "TOPLEFT", pad + RING_W / 2, -pad)
  local y = pad + V.heading.frame:GetHeight() + gap
  V.ring:ClearAllPoints()
  V.ring:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  y = y + RING_H + gap

  local n = #pages()
  if n > 1 then
    local span = n * DOT_HIT + (n - 1) * DOT_GAP
    local x = pad + (RING_W - span) / 2
    for k = 1, n do
      local dot = V.dots[k]
      dot:ClearAllPoints()
      dot:SetPoint("TOPLEFT", f, "TOPLEFT", x + (k - 1) * (DOT_HIT + DOT_GAP), -y)
    end
    y = y + DOT_HIT + gap
  end

  -- The page label sits in a holder one row high, so it lines up with the buttons beside it.
  V.pageHolder:SetSize(math.max(1, V.pageLabel.frame:GetWidth()), row)
  V.controls:ClearAllPoints()
  V.controls:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  V.controls:SetWidth(RING_W)
  local items = {}
  for _, part in ipairs(pageControls()) do items[#items + 1] = { frame = part } end
  V.controls:SetHeight(math.max(1, ns.ScenePage.flow(V.controls, items, RING_W, 0, gap)))

  -- The key panel.
  local x = pad + RING_W + 2 * pad
  local colW = math.max(1, math.min(PANEL_MAX, width - x - pad))
  V.panel:ClearAllPoints()
  V.panel:SetPoint("TOPLEFT", f, "TOPLEFT", x - gap, -pad)
  V.panel:SetWidth(colW + 2 * gap)
  y = pad + gap
  local function place(frame)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    y = y + frame:GetHeight() + gap
  end
  for _, label in ipairs({ V.keyHeading, V.keyText }) do
    label:setWidth(colW)
    place(label.frame)
  end
  V.keyButtons:ClearAllPoints()
  V.keyButtons:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
  V.keyButtons:SetWidth(colW)
  local h = ns.ScenePage.flow(V.keyButtons, { { frame = V.setKey.frame }, { frame = V.clearKey.frame } }, colW, 0, gap)
  V.keyButtons:SetHeight(math.max(1, h))
  y = y + h + gap
  V.status:setWidth(colW)
  if V.status.frame:IsShown() then place(V.status.frame) end
  V.panel:SetHeight(y - pad)
  y = y + 2 * gap
  for _, label in ipairs({ V.hint, V.explain, V.try }) do
    label:setWidth(colW)
    place(label.frame)
  end
  V.preferences.width = colW
  V.preferences:paint()
  place(V.preferences.frame)
end

local function paintAll()
  if not V.frame then return end
  local n = #pages()
  if V.page > n then V.page = n end
  if V.page < 1 then V.page = 1 end
  paintSlots()
  paintPages()
  paintKey()
  View.layout()
end

----------------------------------------------------------------------------------------------------
-- Slots: the menu, dragging
----------------------------------------------------------------------------------------------------

local function openMenu(i)
  local anchor = V.slots[i].frame
  local info = V.slots[i].info
  local page = V.page
  UI.Menu.open(anchor, {
    { text = L.WHEELVIEW_PUT_SCENE, onClick = forVoice(function()
      ns.Pickers.scene(anchor, forVoice(function(id) ns.Store.setSlot(page, i, { kind = "scene", id = id }) end))
    end) },
    { text = L.WHEELVIEW_PUT_EMOTE, onClick = forVoice(function()
      ns.Pickers.emote(anchor, info and info.kind == "emote" and info.token or nil, forVoice(function(token)
        if token then ns.Store.setSlot(page, i, { kind = "emote", token = token })
        else ns.Store.setSlot(page, i, false) end
      end))
    end) },
    { text = L.WHEELVIEW_ICON, disabled = info == nil, onClick = forVoice(function()
      ns.IconPicker.open(anchor, info and info.shown, forVoice(function(icon) ns.Store.setSlotIcon(page, i, icon) end))
    end) },
    { text = L.WHEELVIEW_CLEAR, disabled = info == nil, onClick = forVoice(function() ns.Store.setSlot(page, i, false) end) },
  })
end

-- The slot under the mouse, or nil.
local function slotUnderMouse()
  for i = 1, SLOTS do
    local f = V.slots[i].frame
    if f:IsVisible() and f:IsMouseOver() then return i end
  end
  return nil
end

local function endDrag()
  dragFrom, dropOn, dragVoice = nil, nil, nil
  if V.frame then V.frame:SetScript("OnUpdate", nil) end
end

-- Swap two slots of the page shown (an empty one included: the other moves there).
local function swap(slotA, slotB)
  local page = currentPage()
  if not page then return end
  local first, second = describe(page[slotA]), describe(page[slotB])
  if not first and not second then return end
  ns.Store.setSlot(V.page, slotA, asSlot(second))
  ns.Store.setSlot(V.page, slotB, asSlot(first))
end

local following = Guard.wrap(function()
  local over = slotUnderMouse()
  if over ~= dropOn then
    dropOn = over
    for i = 1, SLOTS do paintSlot(i) end
  end
end, "WheelView.drag")

local function buildSlot(i)
  local slot = {}
  local f = CreateFrame("Button", nil, V.art.frame)
  slot.frame = f
  f:SetSize(SLOT_W, SLOT_H)
  local angle = math.rad((i - 1) * STEP)
  f:SetPoint("CENTER", V.ring, "CENTER", math.sin(angle) * RING_R, math.cos(angle) * RING_R)
  slot.border = UI.border(f, "line", "page", nil, 1)
  slot.icon = f:CreateTexture(nil, "ARTWORK")
  slot.icon:SetSize(ICON, ICON)
  slot.icon:SetPoint("LEFT", f, "LEFT", LABEL_INSET, 0)
  slot.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  slot.icon:Hide()
  slot.label = f:CreateFontString(nil, "OVERLAY")
  slot.label:SetPoint("TOPLEFT", f, "TOPLEFT", LABEL_INSET, -LABEL_INSET)
  slot.label:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -LABEL_INSET, LABEL_INSET)
  slot.label:SetWordWrap(true)
  slot.label:SetJustifyH("CENTER")
  slot.label:SetJustifyV("MIDDLE")
  if slot.label.SetMaxLines then slot.label:SetMaxLines(2) end
  UI.font(slot.label, "body")
  f:RegisterForDrag("LeftButton")
  script(f, "OnClick", function() openMenu(i) end, "WheelView.slot")
  script(f, "OnDragStart", function()
    if not slot.info then return end   -- an empty slot has nothing to move
    UI.Menu.close()
    UI.Tooltip.hide(f)
    dragFrom, dropOn, dragVoice = i, nil, voiceKey()
    paintSlot(i)
    V.frame:SetScript("OnUpdate", following)
  end, "WheelView.dragStart")
  script(f, "OnDragStop", function()
    if dragFrom ~= i then return end
    local to = slotUnderMouse()
    local sameVoice = dragVoice == voiceKey()
    endDrag()
    if sameVoice and to and to ~= i then swap(i, to) end
    paintSlots()
  end, "WheelView.dragStop")
  UI.Tooltip.attach(f, function()
    if slot.info then return ns.ScenePage.inert(slot.info.name) .. "\n\n" .. L.WHEELVIEW_SLOT_TIP end
    return L.WHEELVIEW_SLOT_TIP
  end)
  f:HookScript("OnEnter", Guard.wrap(function()
    slot.hover = true
    V.art:focus(i)
    paintSlot(i)
  end, "WheelView.enter"))
  f:HookScript("OnLeave", Guard.wrap(function()
    slot.hover = false
    if V.art.active == i then V.art:focus(nil) end
    paintSlot(i)
  end, "WheelView.leave"))
  f:HookScript("OnHide", Guard.wrap(function() slot.hover = false end, "WheelView.hideSlot"))
  V.slots[i] = slot
end

local function circle(parent, path, layer, sublevel, radius, span)
  local texture = parent:CreateTexture(nil, layer, nil, sublevel)
  texture:SetTexture(path)
  local size = 2 * radius / span
  texture:SetSize(size, size)
  texture:SetPoint("CENTER", parent, "CENTER", 0, 0)
  return texture
end

----------------------------------------------------------------------------------------------------
-- Pages
----------------------------------------------------------------------------------------------------

local function go(page)
  if not pages()[page] then return end
  V.page = page
  paintAll()
  V.art:focus(V.art.active, true)
end

local function removePage(page)
  if ns.Store.removePage(page) then paintAll() end
end

local function askRemove()
  local page = V.page
  local n = filled()
  if n == 0 then removePage(page) return end
  V.lastConfirm = UI.Confirm(L("WHEELVIEW_REMOVE_Q", page, countText(n, "WHEELVIEW_SLOT_ONE", "WHEELVIEW_SLOTS")),
    L.WHEELVIEW_REMOVE_PAGE, forVoice(function() removePage(page) end))
end

----------------------------------------------------------------------------------------------------
-- The key
----------------------------------------------------------------------------------------------------

local function keysNow()
  local out = {}
  if type(GetBindingKey) ~= "function" then return out end
  for _, key in ipairs({ GetBindingKey(COMMAND) }) do
    if type(key) == "string" and key ~= "" then out[#out + 1] = key end
  end
  return out
end

-- Not where the game forbade binding keys on this build: the player binds the wheel in Key Bindings.
local function canBind()
  return type(SetBinding) == "function" and type(SaveBindings) == "function"
    and not ns.Debug.isBlocked("SetBinding") and not ns.Debug.isBlocked("SaveBindings")
end

local function setBinding(key, command)
  return ns.Debug.run("SetBinding", SetBinding, key, command)
end

-- Release the old wheel keys before saving. SaveBindings reports a block through an event.
local function saveBindings(keys, keep)
  for _, key in ipairs(keys) do
    if key ~= keep and not setBinding(key) then setStatus(L.WHEELVIEW_BIND_FAILED) return false end
  end
  local set = type(GetCurrentBindingSet) == "function" and GetCurrentBindingSet() or nil
  local blocks = ns.Debug.blocks()
  ns.Debug.run("SaveBindings", SaveBindings, set or 2)   -- 2: the character's own bindings, where the client cannot say
  if ns.Debug.blocks() ~= blocks then setStatus(L.WHEELVIEW_SAVE_FAILED) return false end
  return true
end

-- The action a key does now, in words; nil when nothing or the wheel.
local function actionOf(key)
  if type(GetBindingAction) ~= "function" then return nil end
  local action = GetBindingAction(key)
  if type(action) ~= "string" or action == "" or action == COMMAND then return nil end
  local name = _G["BINDING_NAME_" .. action]
  return type(name) == "string" and name ~= "" and name or action
end

local function stopCapture()
  capturing = false
  local catcher = V.catcher
  if catcher then
    catcher:EnableKeyboard(false)
    catcher:EnableMouse(false)
    catcher:Hide()
  end
end

-- The new key is bound first; only once the game took it are the wheel's other keys let go and the
-- bindings saved, so a refusal (nil or false: clients differ) loses nothing.
local function bind(key)
  local before = actionOf(key)
  local ok = setBinding(key, COMMAND)
  if not ok then
    setStatus(L.WHEELVIEW_BIND_FAILED)
    return
  end
  if not saveBindings(keysNow(), key) then return end
  setStatus(before and L("WHEELVIEW_REPLACED", ns.Client.bindingText(COMMAND) or key, before) or nil)
end

local function startCapture()
  if capturing then return end
  if inCombat() then setStatus(L.WHEELVIEW_COMBAT); paintAll() return end
  local catcher = V.catcher
  if not (canBind() and catcher.EnableKeyboard and catcher.SetPropagateKeyboardInput)
      or ns.Debug.isBlocked("SetPropagateKeyboardInput") then
    setStatus(L.WHEELVIEW_BIND_FAILED); paintAll() return
  end
  UI.Menu.close()
  local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
  if focus and focus.ClearFocus then focus:ClearFocus() end
  -- Out of combat only: every key stops here, none goes on.
  local blocks = ns.Debug.blocks()
  ns.Debug.run("SetPropagateKeyboardInput", catcher.SetPropagateKeyboardInput, catcher, false)
  if ns.Debug.blocks() ~= blocks then setStatus(L.WHEELVIEW_BIND_FAILED); paintAll() return end
  capturing = true
  catcher:Show()
  catcher:EnableKeyboard(true)
  catcher:EnableMouse(true)
  setStatus(L.WHEELVIEW_CAPTURE)
  paintAll()
end

local function cancelCapture()
  stopCapture()
  setStatus(nil)
  paintAll()
end

-- Bind the key (or mouse button) with the modifiers held, written as the game writes a key:
-- ALT-CTRL-SHIFT-META-K.
local function bindHeld(key)
  local combo = key
  if IsMetaKeyDown and IsMetaKeyDown() then combo = "META-" .. combo end
  if IsShiftKeyDown and IsShiftKeyDown() then combo = "SHIFT-" .. combo end
  if IsControlKeyDown and IsControlKeyDown() then combo = "CTRL-" .. combo end
  if IsAltKeyDown and IsAltKeyDown() then combo = "ALT-" .. combo end
  stopCapture()
  if inCombat() then setStatus(L.WHEELVIEW_COMBAT) else bind(combo) end
  paintAll()
end

-- The key press while capturing: Escape cancels, a modifier alone waits for the key it goes with.
local function captured(key)
  if not capturing or type(key) ~= "string" then return end
  if key == "ESCAPE" then cancelCapture() return end
  if MODIFIERS[key] then return end
  bindHeld(key)
end

-- A mouse button pressed while capturing: the middle and side buttons are bound; a left or right
-- click lands on the catcher that covers the screen, so it ends the wait, as a click outside a
-- menu closes it.
local function capturedMouse(button)
  if not capturing then return end
  local key = MOUSE_KEYS[button]
  if key then bindHeld(key) else cancelCapture() end
end

local function clearKey()
  if inCombat() then setStatus(L.WHEELVIEW_COMBAT); paintAll() return end
  if not canBind() then setStatus(L.WHEELVIEW_BIND_FAILED); paintAll() return end
  local keys = keysNow()
  if #keys == 0 then return end
  if saveBindings(keys) then setStatus(nil) end
  paintAll()
end

----------------------------------------------------------------------------------------------------
-- Building
----------------------------------------------------------------------------------------------------

local function restyle()
  if not V.ring then return end
  V.hubFill:SetVertexColor(Theme.color("sel"))
  V.hubRim:SetVertexColor(Theme.color("accent"))
  UI.font(V.hubTitle, "body"); V.hubTitle:SetTextColor(Theme.color("selInk"))
  UI.font(V.hubText, "small"); V.hubText:SetTextColor(Theme.color("selInk"))
  for i = 1, SLOTS do UI.font(V.slots[i].label, "body") end
  paintAll()
end

function View.build(parent)
  local f = CreateFrame("Frame", nil, parent)
  V.frame = f
  V.heading = UI.Label(f, { text = L.WHEELVIEW_HEADING, font = "head", color = "accent" })

  local ring = CreateFrame("Frame", nil, f)
  V.ring = ring
  ring:SetSize(RING_W, RING_H)
  V.art = UI.Compass(ring, RING_R)
  local hub = CreateFrame("Frame", nil, V.art.frame)
  V.hub = hub
  hub:SetSize(2 * HUB_R, 2 * HUB_R)
  hub:SetPoint("CENTER", ring, "CENTER", 0, 0)
  V.hubFill = circle(hub, DISC_TEX, "BACKGROUND", 0, HUB_R, DISC_SPAN)
  V.hubRim = circle(hub, RING_TEX, "BORDER", 0, HUB_R, RING_SPAN)
  V.hubTitle = hub:CreateFontString(nil, "OVERLAY")
  V.hubTitle:SetPoint("BOTTOM", hub, "CENTER", 0, 2)
  V.hubTitle:SetJustifyH("CENTER")
  V.hubTitle:SetWordWrap(false)
  V.hubTitle:SetWidth(2 * HUB_R - 14)
  V.hubText = hub:CreateFontString(nil, "OVERLAY")
  V.hubText:SetJustifyH("CENTER")
  V.hubText:SetPoint("TOP", hub, "CENTER", 0, -3)
  V.hubText:SetWidth(2 * HUB_R - 18)
  for i = 1, SLOTS do buildSlot(i) end

  for k = 1, MAX_PAGES do
    local dot = CreateFrame("Button", nil, f)
    dot:SetSize(DOT_HIT, DOT_HIT)
    dot.disc = dot:CreateTexture(nil, "ARTWORK")
    dot.disc:SetTexture(DISC_TEX)
    dot.disc:SetSize(DOT, DOT)
    dot.disc:SetPoint("CENTER", dot, "CENTER", 0, 0)
    dot:Hide()
    UI.Tooltip.attach(dot, function() return L("WHEELVIEW_PAGE_TIP", k) end)
    script(dot, "OnClick", function() go(k) end, "WheelView.dot")
    V.dots[k] = dot
  end

  V.controls = CreateFrame("Frame", nil, f)
  V.prev = UI.IconButton(V.controls, { glyph = L.GLYPH_PREV, tooltip = L.WHEELVIEW_PREV_TIP,
    onClick = function() go(V.page - 1) end })
  V.pageHolder = CreateFrame("Frame", nil, V.controls)
  V.pageLabel = UI.Label(V.pageHolder, { color = "muted" })
  V.pageLabel.frame:SetPoint("LEFT", V.pageHolder, "LEFT", 0, 0)
  V.next = UI.IconButton(V.controls, { glyph = L.GLYPH_NEXT, tooltip = L.WHEELVIEW_NEXT_TIP,
    onClick = function() go(V.page + 1) end })
  V.pageName = UI.Edit(V.controls, { placeholder = L.WHEELVIEW_PAGE_NAME, width = 120,
    maxBytes = ns.Schema.MAX_PAGE_NAME,
    onChange = function(text) ns.Store.setPageName(V.page, text) end })
  UI.Tooltip.attach(V.pageName.frame, L.WHEELVIEW_PAGE_NAME_TIP)
  V.addPage = UI.Button(V.controls, { text = L.WHEELVIEW_ADD_PAGE, kind = "plain", tooltip = L.WHEELVIEW_ADD_PAGE_TIP,
    onClick = function()
      local n = ns.Store.addPage()
      if n then go(n) end
    end })
  V.removePage = UI.Button(V.controls, { text = L.WHEELVIEW_REMOVE_PAGE, kind = "danger", tooltip = L.WHEELVIEW_REMOVE_PAGE_TIP,
    onClick = askRemove })

  V.panel = f:CreateTexture(nil, "BACKGROUND")
  UI.restyle(function() UI.fillColor(V.panel, "chip") end)
  V.keyHeading = UI.Label(f, { text = L.WHEELVIEW_KEY_HEADING, font = "head", color = "accent", wrap = true })
  V.keyText = UI.Label(f, { wrap = true })
  V.keyButtons = CreateFrame("Frame", nil, f)
  V.setKey = UI.Button(V.keyButtons, { text = L.WHEELVIEW_SET_KEY, kind = "primary", tooltip = L.WHEELVIEW_SET_KEY_TIP,
    onClick = startCapture })
  V.clearKey = UI.Button(V.keyButtons, { text = L.WHEELVIEW_CLEAR_KEY, kind = "plain", tooltip = L.WHEELVIEW_CLEAR_KEY_TIP,
    onClick = clearKey })
  V.status = UI.Label(f, { color = "muted", wrap = true })
  V.status.frame:Hide()
  V.explain = UI.Label(f, { text = L.WHEELVIEW_SUGGEST, color = "muted", wrap = true })
  V.try = UI.Label(f, { wrap = true })
  V.hint = UI.Label(f, { text = L.WHEELVIEW_HUB, wrap = true })
  V.preferences = UI.Button(f, { text = L.WHEELVIEW_PREFERENCES, kind = "plain",
    onClick = function() ns.Window.open("settings", "wheel") end })

  -- While "Set key" waits, this frame has the keyboard and covers the screen: the next key or mouse
  -- button comes here and goes no further.
  local catcher = CreateFrame("Frame", nil, f)
  V.catcher = catcher
  catcher:SetFrameStrata("FULLSCREEN_DIALOG")
  catcher:SetAllPoints(UIParent)
  catcher:Hide()
  if catcher.EnableKeyboard then catcher:EnableKeyboard(false) end
  catcher:EnableMouse(false)
  script(catcher, "OnKeyDown", function(_, key) captured(key) end, "WheelView.key")
  script(catcher, "OnMouseDown", function(_, button) capturedMouse(button) end, "WheelView.mouse")

  -- A key bound in the game's own Key Bindings shows at once; combat ends a wait for a key.
  f:RegisterEvent("UPDATE_BINDINGS")
  f:RegisterEvent("PLAYER_REGEN_DISABLED")
  script(f, "OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" and capturing then
      stopCapture()
      setStatus(L.WHEELVIEW_COMBAT)
    end
    if f:IsVisible() then paintAll() end
  end, "WheelView.event")
  script(f, "OnSizeChanged", function() View.layout() end, "WheelView.size")
  script(f, "OnHide", function()
    endDrag()
    if capturing then stopCapture() setStatus(nil) end
  end, "WheelView.hide")
  UI.restyle(restyle)
  return f
end

-- Whether "Set key" is waiting for a key.
function View.capturing() return capturing end

function View.show()
  if not V.frame then return end
  setStatus(nil)
  paintAll()
  V.art:focus(nil, true)
end

function View.refresh()
  if not V.frame then return end
  if dragFrom then endDrag() end   -- the slots changed under a drag
  paintAll()
end

ns.Window.view("wheel", { build = View.build, show = View.show, refresh = View.refresh })

-- Open the Wheel view and wait for the key to hold the wheel open (first-run setup uses this).
function View.chooseKey()
  if not ns.Window.open("wheel") then return end
  startCapture()
end

ns.WheelView = View
