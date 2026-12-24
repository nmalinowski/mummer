local _, ns = ...

-- A Mummer button in the game's Escape menu, alongside the AddOns and Options buttons: a second
-- way into Settings. Every current client (Retail, the Classic clients and Forever) builds the menu
-- from a button pool laid out by GameMenuFrame.Layout: the button goes under Shop (or Options, or
-- under another addon's buttons there, such as EllesmereUI's), and a post-hook on Layout moves the
-- game's buttons after it down to make room; the frame is then sized to fit its buttons. The
-- frame's own OnShow places it again in case another addon replaces Layout; it hides in combat.
-- On an older menu with no button pool the named buttons are used and
-- GameMenuFrame_UpdateVisibleButtons is hooked instead.
local GameMenu = {}

local POOLED_GAP = 12            -- above our button in the pooled menu, as EllesmereUI leaves above its own
local CLASSIC_GAP = 1            -- above it on a menu without a pool, unless the game's own gap reads
local CLASSIC_GAP_MAX = 16       -- a gap read from the game larger than this is not a gap
local FALLBACK_WIDTH, FALLBACK_HEIGHT = 200, 35   -- a menu button's size when the anchor gives none
local BUTTON_LEVEL = 10          -- frame levels above the menu
local WATCH_TRIES = 60           -- seconds to keep looking for a menu loaded on demand

local button
local grownHeight
local lastAnchor          -- the button we last chained below, for /mum debug menu
local lastExternal = false -- whether that anchor was another addon's button (EllesmereUI's)
local layoutHooked = false
local showHooked = false
local hideHooked = false
local layoutSeen = false   -- our Layout hook made room since the menu was last shown
local watch
local lastError
local styledFrom          -- the menu button whose look ours was last given
local styledMode          -- "ellesmere" or "copy"

-- A button's art, as the getter, texture setter and atlas setter of each state, in copy order.
local ART = {
  { "GetNormalTexture", "SetNormalTexture", "SetNormalAtlas" },
  { "GetPushedTexture", "SetPushedTexture", "SetPushedAtlas" },
  { "GetHighlightTexture", "SetHighlightTexture", "SetHighlightAtlas" },
  { "GetDisabledTexture", "SetDisabledTexture", "SetDisabledAtlas" },
}

-- Remove the template's own art (the red plate a raw menu button shows) so a skin or a copied look
-- is all that is left; done only when a replacement is about to be applied.
local function clearArt()
  for _, accessors in ipairs(ART) do
    local setter = accessors[2]
    pcall(button[setter], button, nil)
  end
end

-- Give our button model's texture (an atlas via Set*Atlas where it has one, else a texture file)
-- for one art slot.
local function copyArt(model, getter, setter, atlasSetter)
  local ok, tex = pcall(function() return model[getter] and model[getter](model) end)
  if not ok or not tex then return end
  local okAtlas, atlas = pcall(function() return tex.GetAtlas and tex:GetAtlas() end)
  if okAtlas and type(atlas) == "string" and atlas ~= "" and type(button[atlasSetter]) == "function" then
    pcall(button[atlasSetter], button, atlas)
    return
  end
  local okValue, value = pcall(function() return tex.GetTexture and tex:GetTexture() end)
  if okValue and value then pcall(button[setter], button, value) end
end

-- The game's own menu buttons are the model for the label font: they are what the player compares
-- ours with (EllesmereUI gives Blizzard's pooled buttons a slightly smaller label than its own).
local function fontSource(fallback)
  if GameMenuFrame and GameMenuFrame.buttonPool and GameMenuFrame.buttonPool.EnumerateActive then
    for pooled in GameMenuFrame.buttonPool:EnumerateActive() do
      if pooled ~= button and pooled:IsShown() and pooled:GetFontString() then return pooled end
    end
  end
  return fallback
end

local function applyFont(model)
  if not model then return end
  pcall(function()
    local modelFont = model:GetFontString()
    local font = button:GetFontString()
    if not modelFont or not font then return end
    local path, size, flags = modelFont:GetFont()
    if path then font:SetFont(path, size, flags) end
    local r, g, b, a = modelFont:GetTextColor()
    font:SetTextColor(r, g, b, a or 1)
  end)
end

-- The menu's own buttons are skinned by whatever draw the player uses: EllesmereUI when it skins the
-- pause menu, Blizzard's own look otherwise. A button made later gets none of that. Hand ours to
-- EllesmereUI's styler whenever it exists (and again if it appears after a first pass), else copy
-- the art from the button we are chained below, and always take the label font from a game menu
-- button so the size matches the rest.
local function styleLike(model)
  if not button or not model then return end
  local eui = rawget(_G, "EllesmereUI")
  local styler = type(eui) == "table" and rawget(eui, "_StyleGameMenuButton")
  if styledMode == "ellesmere" and model == styledFrom and type(styler) == "function" then return end
  if type(styler) == "function" then
    local ok = pcall(styler, button)
    if ok then
      styledFrom, styledMode = model, "ellesmere"
      applyFont(fontSource(model))
      button:SetText(ns.L.GAMEMENU_MUMMER)
      return
    end
  end
  if styledMode == "copy" and model == styledFrom then return end
  clearArt()
  for _, accessors in ipairs(ART) do copyArt(model, accessors[1], accessors[2], accessors[3]) end
  applyFont(fontSource(model))
  button:SetText(ns.L.GAMEMENU_MUMMER)
  styledFrom, styledMode = model, "copy"
end

local function describe(region)
  if not region then return "none" end
  local ok, name = pcall(function() return region:GetName() end)
  if ok and type(name) == "string" and name ~= "" then return name end
  return "unnamed"
end

-- The Escape menu's own buttons on clients whose menu has no button pool (the Classic clients): each
-- is a named button chained below the one before it. In menu order; each is checked before use.
local CLASSIC_BUTTONS = {
  "GameMenuButtonHelp", "GameMenuButtonStore", "GameMenuButtonWhatsNew", "GameMenuButtonSettings",
  "GameMenuButtonOptions", "GameMenuButtonUIOptions", "GameMenuButtonEditMode", "GameMenuButtonKeybindings",
  "GameMenuButtonMacros", "GameMenuButtonAddons", "GameMenuButtonRatings", "GameMenuButtonLogout",
  "GameMenuButtonQuit", "GameMenuButtonContinue",
}

local function hasPool()
  return GameMenuFrame.buttonPool ~= nil and type(GameMenuFrame.buttonPool.EnumerateActive) == "function"
end

local function shownNamed(name)
  local frame = rawget(_G, name)
  if frame == nil or frame == button then return nil end
  local ok, shown = pcall(function() return frame:IsShown() end)
  if ok and shown then return frame end
end

-- The extra buttons other addons chain under the game's Shop or Options button, in their chain
-- order (EllesmereUI's: its own, Unlock Mode, Reload UI). Ours goes under the last one showing.
local EXTERNAL_BUTTONS = { "EllesmereUI_GameMenuButton", "EllesmereUI_UnlockMenuButton", "EllesmereUI_ReloadMenuButton" }

-- The game's own button the menu's extra buttons hang under: Shop, else Options (from the button
-- pool, or by name on a menu without one). Looked for afresh every time: the pool deals its buttons
-- out again on each opening, in no fixed order, so the one that was Shop may now be another.
local function findGameAnchor()
  if hasPool() then
    local found
    for menuButton in GameMenuFrame.buttonPool:EnumerateActive() do
      local ok, text = pcall(function() return menuButton:GetText() end)
      if ok and (text == BLIZZARD_STORE or text == GAMEMENU_OPTIONS) then found = menuButton end
      if ok and text == BLIZZARD_STORE then break end
    end
    return found
  end
  return shownNamed("GameMenuButtonStore") or shownNamed("GameMenuButtonSettings")
    or shownNamed("GameMenuButtonOptions")
end

-- The button ours is chained below: the last of another addon's extra buttons when any is showing
-- (EllesmereUI puts its own under Shop, and anchoring under Shop too would put ours on top of
-- theirs), else the game's Shop or Options button itself.
local function findAnchor(gameAnchor)
  lastAnchor, lastExternal = gameAnchor, false
  for _, name in ipairs(EXTERNAL_BUTTONS) do
    local extra = rawget(_G, name)
    if extra and extra ~= button and extra.IsShown and extra:IsShown() then lastAnchor = extra; lastExternal = true end
  end
  return lastAnchor
end

-- Each game menu button we move down: the y it had before we moved it, and the y we set.
local baseY = setmetatable({}, { __mode = "k" })
local setY = setmetatable({}, { __mode = "k" })

-- Move a game menu button down by our room. Right after the game's Layout (fresh) the y it has is
-- the base, whatever another addon's Layout hook (EllesmereUI's) already took off it for its own
-- buttons; a hook that runs after ours takes its room off what we set, so both rooms are made.
-- Otherwise a y that is not the one we set means the game laid the menu out again without our
-- hook seeing it, so it is the new base; either way the button ends one room lower, never more.
local function shiftDown(menuButton, extra, fresh)
  local point, relativeTo, relativePoint, x, y = menuButton:GetPoint(1)
  if not point then return end
  y = y or 0
  if fresh or baseY[menuButton] == nil or setY[menuButton] ~= y then baseY[menuButton] = y end
  local target = baseY[menuButton] - extra
  setY[menuButton] = target
  if y == target then return end
  menuButton:ClearAllPoints()
  menuButton:SetPoint(point, relativeTo, relativePoint, x, target)
end

-- The game's buttons that must move down to make room for ours, whether ours hangs from the game's
-- Shop or Options button or from another addon's buttons under it: in the pool, every button laid
-- out after that game button; on a menu without a pool, the named buttons anchored to it (the
-- rest hang from those and follow).
local function followers(gameAnchor)
  local list = {}
  if hasPool() then
    local shiftFrom = gameAnchor.layoutIndex
    if shiftFrom then
      for menuButton in GameMenuFrame.buttonPool:EnumerateActive() do
        local index = menuButton.layoutIndex
        if menuButton ~= button and index and index > shiftFrom then list[#list + 1] = menuButton end
      end
    end
  else
    for _, name in ipairs(CLASSIC_BUTTONS) do
      local menuButton = shownNamed(name)
      if menuButton and menuButton ~= gameAnchor and select(2, menuButton:GetPoint(1)) == gameAnchor then
        list[#list + 1] = menuButton
      end
    end
  end
  return list
end

-- The height the pooled menu needs for where its buttons sit now: the bottom of its lowest button,
-- read from that button's anchor below the frame's top, plus the frame's own bottom margin. This is
-- set outright rather than added to whatever height the frame has, so passes that run more than
-- once (OnShow, the next frame), a height read back a hair off what was set, or another addon's
-- stale height can never leave an empty strip below the last button. nil when it cannot be read
-- (a button anchored some other way, or no margin key), and the height is then grown by our room.
local function fittedHeight()
  if not hasPool() then return nil end
  local margin = GameMenuFrame.bottomPadding
  if type(margin) ~= "number" then return nil end
  local deepest
  for menuButton in GameMenuFrame.buttonPool:EnumerateActive() do
    if menuButton ~= button and menuButton:IsShown() then
      local point, relativeTo, relativePoint, _, y = menuButton:GetPoint(1)
      if type(point) ~= "string" or relativeTo ~= GameMenuFrame or type(relativePoint) ~= "string"
        or not point:find("^TOP") or not relativePoint:find("^TOP") or type(y) ~= "number" then
        return nil
      end
      local height = menuButton:GetHeight()
      if type(height) ~= "number" then return nil end
      local bottom = height - y
      if not deepest or bottom > deepest then deepest = bottom end
    end
  end
  if not deepest then return nil end
  return deepest + margin
end

-- Whether two heights differ by more than the rounding the game applies to a frame's size.
local function differs(a, b)
  return a == nil or b == nil or math.abs(a - b) > 0.5
end

-- The gap above our button. In the pooled menu (or under another addon's buttons) a fixed one; on a
-- menu without a pool, what the button below the anchor had before we moved it (small, as the
-- buttons there sit almost touching).
local function gapAbove(below)
  if hasPool() or lastExternal then return POOLED_GAP end
  local gap = CLASSIC_GAP
  local first = below[1]
  if first then
    local _, _, _, _, y = first:GetPoint(1)
    local base = baseY[first]
    if base == nil or setY[first] ~= y then base = y end
    if type(base) == "number" and base <= 0 and base >= -CLASSIC_GAP_MAX then gap = -base end
  end
  return gap
end

-- In the pooled menu, size it to fit where its buttons now sit, the same height however many
-- passes run. Returns false when that height cannot be read.
local function fitMenuHeight()
  local want = fittedHeight()
  if not want then return false end
  if differs(GameMenuFrame:GetHeight(), want) then GameMenuFrame:SetHeight(want) end
  grownHeight = GameMenuFrame:GetHeight()
  return true
end

-- Grow the frame by our button once per Layout: a Layout sets the height again, which is how a
-- new one is detected.
local function growMenuBy(extra)
  local frameHeight = GameMenuFrame:GetHeight()
  if not (frameHeight and differs(frameHeight, grownHeight)) then return end
  grownHeight = frameHeight + extra
  GameMenuFrame:SetHeight(grownHeight)
  -- On a menu laid out without our hook seeing it, another addon's hook may still set the
  -- height back after us. Re-apply next frame, adding to whatever height it settled on.
  ns.Client.after(0, function()
    if not button or not button:IsShown() or InCombatLockdown() then return end
    local now = GameMenuFrame:GetHeight()
    if not now or not differs(now, grownHeight) then return end
    grownHeight = now + extra
    GameMenuFrame:SetHeight(grownHeight)
  end)
end

-- Lay the menu out around our button. mode is how the game's buttons below ours are treated:
--   "fresh"  straight after the game's own Layout (our hook on it): move each one room down from
--            where it is now; the frame is grown later, once every Layout hook has run, so an addon
--            that remembers the menu's height on its first Layout (EllesmereUI) never takes ours in.
--   "settle" after a Layout our hook saw (the frame's OnShow, the next frame): move nothing, only
--            place our button and grow the frame.
--   "track"  when no hook of ours saw the game lay the menu out (a menu without a pool, or Layout
--            replaced by another addon): move each one room down from the game's own spot.
local settle
local function layout(mode)
  if not button then return end
  if InCombatLockdown() then button:Hide() return end
  local gameAnchor = findGameAnchor()
  if not gameAnchor then lastAnchor = nil; lastExternal = false; button:Hide(); grownHeight = nil return end
  local anchor = findAnchor(gameAnchor)
  local ok, err = pcall(function()
    local width, height = gameAnchor:GetWidth(), gameAnchor:GetHeight()
    local below = followers(gameAnchor)
    local gap = gapAbove(below)
    local extra = (height or FALLBACK_HEIGHT) + gap
    styleLike(anchor)
    button:SetSize(width or FALLBACK_WIDTH, height or FALLBACK_HEIGHT)
    button:ClearAllPoints()
    button:SetPoint("TOP", anchor, "BOTTOM", 0, -gap)
    button:Show()
    -- Our button takes the room under the anchor that the game's next button had, so that button
    -- and every one after it move down by our button and its gap, as EllesmereUI moves them for
    -- its own. Under EllesmereUI's buttons too: they already moved the game's buttons down by
    -- their room, not ours, and with nothing moved ours sat on the AddOns button.
    if mode ~= "settle" then
      for _, menuButton in ipairs(below) do shiftDown(menuButton, extra, mode == "fresh") end
    end
    if mode == "fresh" then
      layoutSeen = true
      -- The game set the menu's height from its own buttons just now: grow it once the other
      -- Layout hooks are done.
      grownHeight = nil
      ns.Client.after(0, settle)
      return
    end
    -- The menu's height is worked out from its own buttons (and EllesmereUI's), so ours would push
    -- the last ones out of the frame.
    if fitMenuHeight() then
      -- When no hook of ours saw the layout, another addon's hook may still set the height back.
      if mode == "track" then
        ns.Client.after(0, function()
          if not button or not button:IsShown() or InCombatLockdown() then return end
          pcall(fitMenuHeight)
        end)
      end
      return
    end
    growMenuBy(extra)
  end)
  if not ok then lastError = tostring(err) end
end

-- A pass that only settles the menu if our Layout hook has seen the game lay it out since it was
-- shown, else one that also makes room (the hook was lost, or the menu has no Layout).
settle = function()
  if hasPool() and layoutSeen then layout("settle") else layout("track") end
end

local function addButton()
  -- Frames are userdata on retail (tables only in the test mock), so never test their type.
  if button then return true end
  if GameMenuFrame == nil then return false end
  if type(hooksecurefunc) ~= "function" then return false end
  -- The pooled menu's buttons use MainMenuFrameButtonTemplate; the Classic menu's named ones use
  -- GameMenuButtonTemplate.
  local template = hasPool() and "MainMenuFrameButtonTemplate" or "GameMenuButtonTemplate"
  local ok, made = pcall(CreateFrame, "Button", "MummerGameMenuButton", GameMenuFrame, template)
  if not ok or not made then
    lastError = "CreateFrame: " .. tostring(made)
    return false
  end
  button = made
  button:SetText(ns.L.GAMEMENU_MUMMER)
  -- Menu buttons are created as the menu lays out; ours is made first, so keep it above them.
  if type(button.SetFrameLevel) == "function" and type(GameMenuFrame.GetFrameLevel) == "function" then
    pcall(function() button:SetFrameLevel(GameMenuFrame:GetFrameLevel() + BUTTON_LEVEL) end)
  end
  button:SetScript("OnClick", ns.Guard.wrap(function()
    if InCombatLockdown() then return end
    if type(HideUIPanel) == "function" then HideUIPanel(GameMenuFrame) end
    if type(ToggleFrame) == "function" and type(GameMenuFrame.Hide) == "function" then GameMenuFrame:Hide() end
    ns.Client.after(0, function() ns.Window.open("settings") end)
  end, "GameMenu"))
  if not layoutHooked then
    if type(GameMenuFrame.Layout) == "function" then
      local hooked, why = pcall(hooksecurefunc, GameMenuFrame, "Layout", ns.Guard.wrap(function()
        layout(hasPool() and "fresh" or "track")
      end, "GameMenuLayout"))
      layoutHooked = hooked and true or false
      if not hooked then lastError = "hook Layout: " .. tostring(why) end
    elseif type(rawget(_G, "GameMenuFrame_UpdateVisibleButtons")) == "function" then
      -- The Classic menu has no Layout: it places its buttons and sets its height here instead.
      local hooked, why = pcall(hooksecurefunc, "GameMenuFrame_UpdateVisibleButtons",
        ns.Guard.wrap(function() layout("track") end, "GameMenuLayout"))
      layoutHooked = hooked and true or false
      if not hooked then lastError = "hook UpdateVisibleButtons: " .. tostring(why) end
    end
  end
  -- The frame's own OnShow lays it out too: if Layout is replaced, or our hook is lost, opening the
  -- menu still places the button.
  if not showHooked and type(GameMenuFrame.HookScript) == "function" then
    local hooked = pcall(GameMenuFrame.HookScript, GameMenuFrame, "OnShow", ns.Guard.wrap(function()
      settle()
      ns.Client.after(0, settle)
    end, "GameMenuShow"))
    showHooked = hooked and true or false
  end
  -- The next opening is laid out afresh by the game: until our hook sees that, make room ourselves.
  if not hideHooked and type(GameMenuFrame.HookScript) == "function" then
    local hooked = pcall(GameMenuFrame.HookScript, GameMenuFrame, "OnHide", ns.Guard.wrap(function()
      layoutSeen = false
    end, "GameMenuHide"))
    hideHooked = hooked and true or false
  end
  if GameMenuFrame:IsShown() then settle() end
  return true
end

-- The pause menu can be created after every event we listen to (it is loaded on demand), so if it is
-- not there yet, look again once a second for a minute rather than never making the button.
local function watchForMenu()
  if button then
    if watch then watch:Cancel(); watch = nil end
    return
  end
  if watch or type(C_Timer) ~= "table" or type(ns.Client.every) ~= "function" then return end
  local tries = 0
  watch = ns.Client.every(1, function()
    tries = tries + 1
    if addButton() or tries >= WATCH_TRIES then
      if watch then watch:Cancel() end
      watch = nil
    end
  end)
end

local function start()
  if addButton() then
    if watch then watch:Cancel(); watch = nil end
    return
  end
  watchForMenu()
end

----------------------------------------------------------------------------------------------------
-- Diagnostics: /mum debug menu
----------------------------------------------------------------------------------------------------

-- What the addon can see of the pause menu and its button right now, a line at a time.
function GameMenu.report()
  local out = {}
  local function add(text) out[#out + 1] = text end
  add("Mummer escape-menu button")
  add("  GameMenuFrame: " .. tostring(GameMenuFrame) .. " (" .. type(GameMenuFrame) .. ")")
  if GameMenuFrame then
    local ok, shown = pcall(function() return GameMenuFrame:IsShown() end)
    local okW, width = pcall(function() return GameMenuFrame:GetWidth() end)
    local okH, height = pcall(function() return GameMenuFrame:GetHeight() end)
    add("  menu shown: " .. tostring(ok and shown) .. ", size: " .. tostring(okW and width) .. " x " .. tostring(okH and height))
    add("  menu Layout is a function: " .. tostring(type(GameMenuFrame.Layout) == "function"))
    add("  menu button pool: " .. tostring(GameMenuFrame.buttonPool ~= nil))
  end
  add("  button: " .. tostring(button))
  if button then
    local function read(fn) local ok, value = pcall(fn); return ok and value or "?" end
    local point, relativeTo = button:GetPoint(1)
    add("  button shown: " .. tostring(read(function() return button:IsShown() end))
      .. ", size: " .. tostring(read(function() return button:GetWidth() end)) .. " x "
      .. tostring(read(function() return button:GetHeight() end)))
    add("  button parent is the menu: " .. tostring(read(function() return button:GetParent() == GameMenuFrame end)))
    add("  button point: " .. tostring(point) .. " to " .. describe(relativeTo))
    add("  button frame level: " .. tostring(read(function() return button:GetFrameLevel() end)))
  end
  add("  Layout hook: " .. (layoutHooked and "installed" or "not installed"))
  add("  OnShow hook: " .. (showHooked and "installed" or "not installed"))
  add("  room made by the Layout hook this opening: " .. tostring(layoutSeen))
  add("  height its buttons need: " .. tostring(select(2, pcall(fittedHeight))))
  add("  last anchor: " .. describe(lastAnchor) .. (lastExternal and " (another addon's)" or ""))
  add("  look taken from: " .. describe(styledFrom) .. (styledMode and (" (" .. styledMode .. ")") or ""))
  local eui = rawget(_G, "EllesmereUI")
  add("  EllesmereUI present: " .. tostring(type(eui) == "table")
    .. ", its menu styler: " .. tostring(type(eui) == "table"
      and type(rawget(eui, "_StyleGameMenuButton")) == "function"))
  add("  watchdog: " .. (watch and "waiting for the menu" or "not running"))
  if lastError then add("  last error: " .. lastError) end
  return out
end

-- Make the button now if it can be made, and lay it out; for /mum debug menu after opening the pause menu.
function GameMenu.force()
  start()
  if button then settle() end
  return button ~= nil
end

ns.Client.listen("PLAYER_LOGIN", start)
ns.Client.listen("PLAYER_ENTERING_WORLD", start)
ns.Client.listen("ADDON_LOADED", function() start() end)   -- the menu frame may appear after login
ns.Bus.on("addon.loaded", start)

ns.GameMenu = GameMenu
