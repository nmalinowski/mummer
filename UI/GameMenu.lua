local _, ns = ...

-- A Mummer button in the game's Escape menu, alongside the AddOns and Options buttons: a second
-- way into Settings. The button is anchored below the menu's own buttons by a post-hook on
-- GameMenuFrame.Layout, and again from the frame's own OnShow in case another addon replaces or
-- re-registers Layout; it hides in combat. On the Classic clients (no button pool, no Layout) the
-- named buttons are used and GameMenuFrame_UpdateVisibleButtons is hooked instead. Lua 5.1 only.
local GameMenu = {}

local button
local grownHeight
local lastAnchor          -- the button we last chained below, for /mum debug menu
local lastExternal = false -- whether that anchor was another addon's button (EllesmereUI's)
local layoutHooked = false
local showHooked = false
local watch
local lastError
local styledFrom          -- the menu button whose look ours was last given
local styledMode          -- "ellesmere" or "copy"

-- Remove the template's own art (the red plate a raw menu button shows) so a skin or a copied look
-- is all that is left; done only when a replacement is about to be applied.
local function clearArt()
  for _, setter in ipairs({ "SetNormalTexture", "SetPushedTexture", "SetHighlightTexture", "SetDisabledTexture" }) do
    pcall(button[setter], button, nil)
  end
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
  local function copyArt(getter, setter)
    local ok, tex = pcall(function() return model[getter] and model[getter](model) end)
    if not ok or not tex then return end
    local okValue, value = pcall(function()
      local atlas = tex.GetAtlas and tex:GetAtlas()
      if atlas then return atlas end
      return tex.GetTexture and tex:GetTexture()
    end)
    if okValue and value then pcall(button[setter], button, value) end
  end
  copyArt("GetNormalTexture", "SetNormalTexture")
  copyArt("GetPushedTexture", "SetPushedTexture")
  copyArt("GetHighlightTexture", "SetHighlightTexture")
  copyArt("GetDisabledTexture", "SetDisabledTexture")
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

-- Put our button under whatever the menu has: another addon's extra buttons when they are showing
-- (EllesmereUI adds its own under Shop/Options, and anchoring there too would put ours on top of
-- theirs), else the game's Shop or Options button (from the button pool, or by name on Classic).
local function findAnchor()
  lastExternal = false
  for _, name in ipairs({ "EllesmereUI_GameMenuButton", "EllesmereUI_UnlockMenuButton", "EllesmereUI_ReloadMenuButton" }) do
    local extra = _G[name]
    if extra and extra.IsShown and extra:IsShown() then lastAnchor = extra; lastExternal = true end
  end
  if lastExternal then return lastAnchor end
  -- The game's own buttons are looked for afresh every time: the pool deals its buttons out again
  -- on each opening, in no fixed order, so the one that was Shop may now be another.
  lastAnchor = nil
  lastExternal = false
  if hasPool() then
    for menuButton in GameMenuFrame.buttonPool:EnumerateActive() do
      local ok, text = pcall(function() return menuButton:GetText() end)
      if ok and (text == BLIZZARD_STORE or text == GAMEMENU_OPTIONS) then lastAnchor = menuButton end
      if ok and text == BLIZZARD_STORE then break end
    end
  else
    lastAnchor = shownNamed("GameMenuButtonStore") or shownNamed("GameMenuButtonSettings")
      or shownNamed("GameMenuButtonOptions")
  end
  return lastAnchor
end

-- Each Blizzard menu button we move down: the y the game's own layout gave it, and the y we set.
-- A y that is not the one we set means the game laid the menu out again, so it is the new base;
-- the button is always put at base minus our room, however many times the layout runs.
local baseY = setmetatable({}, { __mode = "k" })
local setY = setmetatable({}, { __mode = "k" })

local function shiftDown(menuButton, extra)
  local point, relativeTo, relativePoint, x, y = menuButton:GetPoint(1)
  if not point then return end
  y = y or 0
  if baseY[menuButton] == nil or setY[menuButton] ~= y then baseY[menuButton] = y end
  local target = baseY[menuButton] - extra
  setY[menuButton] = target
  if y == target then return end
  menuButton:ClearAllPoints()
  menuButton:SetPoint(point, relativeTo, relativePoint, x, target)
end

-- The menu's buttons that must move down to make room for ours, chained directly under a game
-- button: in the pool, every button laid out after the anchor; on Classic, the named buttons
-- anchored to it (the rest hang from those and follow).
local function followers(anchor)
  local list = {}
  if hasPool() then
    local shiftFrom = anchor.layoutIndex
    if not shiftFrom then
      for menuButton in GameMenuFrame.buttonPool:EnumerateActive() do
        local text = menuButton:GetText()
        if text == BLIZZARD_STORE or text == GAMEMENU_OPTIONS then shiftFrom = menuButton.layoutIndex end
        if text == BLIZZARD_STORE then break end
      end
    end
    if shiftFrom then
      for menuButton in GameMenuFrame.buttonPool:EnumerateActive() do
        local index = menuButton.layoutIndex
        if index and index > shiftFrom then list[#list + 1] = menuButton end
      end
    end
  else
    for _, name in ipairs(CLASSIC_BUTTONS) do
      local menuButton = shownNamed(name)
      if menuButton and menuButton ~= anchor and select(2, menuButton:GetPoint(1)) == anchor then
        list[#list + 1] = menuButton
      end
    end
  end
  return list
end

local function layout()
  if not button then return end
  if InCombatLockdown() then button:Hide() return end
  local anchor = findAnchor()
  if not anchor then button:Hide(); grownHeight = nil return end
  local ok, err = pcall(function()
    local width, height = anchor:GetWidth(), anchor:GetHeight()
    local below = {}
    if not lastExternal then below = followers(anchor) end
    -- The gap between the game's buttons: 12 in the pooled menu; on Classic, what the button below
    -- the anchor had before we moved it (small, as the buttons there sit almost touching).
    local gap = 12
    if not hasPool() and not lastExternal then
      gap = 1
      local first = below[1]
      if first then
        local _, _, _, _, y = first:GetPoint(1)
        local base = baseY[first]
        if base == nil or setY[first] ~= y then base = y end
        if type(base) == "number" and base <= 0 and base >= -16 then gap = -base end
      end
    end
    local extra = (height or 35) + gap
    styleLike(anchor)
    button:SetSize(width or 200, height or 35)
    button:ClearAllPoints()
    button:SetPoint("TOP", anchor, "BOTTOM", 0, -gap)
    button:Show()
    -- Another addon's buttons (EllesmereUI's) already sit in the menu's middle space and the menu's
    -- own buttons after them are in a group of their own: move nothing under them, and only grow the
    -- frame if our button would hang below it. Chain directly under a Blizzard button and the next
    -- buttons must move down to make room, as EllesmereUI does for its own.
    for _, menuButton in ipairs(below) do shiftDown(menuButton, extra) end
    -- The menu's height is worked out from its own buttons (and EllesmereUI's), so ours below them
    -- would fall outside the frame and be clipped away. Grow the frame by our button once per
    -- Layout: the other hooks reset the height each Layout, which is how the growth is detected.
    local needsGrow = true
    if lastExternal then
      local okFrame, frameBottom = pcall(function() return GameMenuFrame:GetBottom() end)
      local okButton, buttonBottom = pcall(function() return button:GetBottom() end)
      if okFrame and okButton and frameBottom and buttonBottom then needsGrow = buttonBottom < frameBottom end
    end
    local frameHeight = GameMenuFrame:GetHeight()
    if needsGrow and frameHeight and frameHeight ~= grownHeight then
      grownHeight = frameHeight + extra
      GameMenuFrame:SetHeight(grownHeight)
      -- Layout hooks run in registration order, and another addon's (EllesmereUI's) may run after
      -- ours and set the height back to its own value, clipping ours away. Re-apply once the whole
      -- Layout has finished, adding to whatever height the later hooks settled on.
      ns.Client.after(0, function()
        if not button or not button:IsShown() or InCombatLockdown() then return end
        local now = GameMenuFrame:GetHeight()
        if not now or now == grownHeight then return end
        grownHeight = now + extra
        GameMenuFrame:SetHeight(grownHeight)
      end)
    end
  end)
  if not ok then lastError = tostring(err) end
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
    pcall(function() button:SetFrameLevel(GameMenuFrame:GetFrameLevel() + 10) end)
  end
  button:SetScript("OnClick", ns.Guard.wrap(function()
    if InCombatLockdown() then return end
    if type(HideUIPanel) == "function" then HideUIPanel(GameMenuFrame) end
    if type(ToggleFrame) == "function" and type(GameMenuFrame.Hide) == "function" then GameMenuFrame:Hide() end
    ns.Client.after(0, function() ns.Window.open("settings") end)
  end, "GameMenu"))
  if not layoutHooked then
    if type(GameMenuFrame.Layout) == "function" then
      local hooked, why = pcall(hooksecurefunc, GameMenuFrame, "Layout", ns.Guard.wrap(layout, "GameMenuLayout"))
      layoutHooked = hooked and true or false
      if not hooked then lastError = "hook Layout: " .. tostring(why) end
    elseif type(rawget(_G, "GameMenuFrame_UpdateVisibleButtons")) == "function" then
      -- The Classic menu has no Layout: it places its buttons and sets its height here instead.
      local hooked, why = pcall(hooksecurefunc, "GameMenuFrame_UpdateVisibleButtons",
        ns.Guard.wrap(function() layout() end, "GameMenuLayout"))
      layoutHooked = hooked and true or false
      if not hooked then lastError = "hook UpdateVisibleButtons: " .. tostring(why) end
    end
  end
  -- The frame's own OnShow lays it out too: if Layout is replaced, or our hook is lost, opening the
  -- menu still places the button.
  if not showHooked and type(GameMenuFrame.HookScript) == "function" then
    local hooked = pcall(GameMenuFrame.HookScript, GameMenuFrame, "OnShow", ns.Guard.wrap(function()
      layout()
      ns.Client.after(0, layout)
    end, "GameMenuShow"))
    showHooked = hooked and true or false
  end
  if GameMenuFrame:IsShown() then layout() end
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
    if addButton() or tries >= 60 then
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
    local function read(fn) local ok, v = pcall(fn); return ok and v or "?" end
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
  add("  last anchor: " .. describe(lastAnchor) .. (lastExternal and " (another addon's)" or ""))
  add("  look taken from: " .. describe(styledFrom) .. (styledMode and (" (" .. styledMode .. ")") or ""))
  add("  EllesmereUI present: " .. tostring(type(rawget(_G, "EllesmereUI")) == "table")
    .. ", its menu styler: " .. tostring(type(rawget(_G, "EllesmereUI")) == "table"
      and type(rawget(rawget(_G, "EllesmereUI"), "_StyleGameMenuButton")) == "function"))
  add("  watchdog: " .. (watch and "waiting for the menu" or "not running"))
  if lastError then add("  last error: " .. lastError) end
  return out
end

-- Make the button now if it can be made, and lay it out; for /mum debug menu after opening the pause menu.
function GameMenu.force()
  start()
  if button then layout() end
  return button ~= nil
end

ns.Client.listen("PLAYER_LOGIN", start)
ns.Client.listen("PLAYER_ENTERING_WORLD", start)
ns.Client.listen("ADDON_LOADED", function() start() end)   -- the menu frame may appear after login
ns.Bus.on("addon.loaded", start)

ns.GameMenu = GameMenu
