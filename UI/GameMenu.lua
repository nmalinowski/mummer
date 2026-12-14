local _, ns = ...

-- A Mummer button in the game's Escape menu, alongside the AddOns and Options buttons: a second
-- way into Settings. Follows the same safe pattern the game and other addons use: the button is
-- anchored below the menu's own buttons in a post-hook on GameMenuFrame.Layout, and hides in combat.
-- Lua 5.1 only.
local GameMenu = {}

local button

local function addButton()
  if button or type(GameMenuFrame) ~= "table" then return false end
  if type(hooksecurefunc) ~= "function" then return false end
  button = CreateFrame("Button", "MummerGameMenuButton", GameMenuFrame, "MainMenuFrameButtonTemplate")
  button:SetText(ns.L.GAMEMENU_MUMMER)
  -- Menu buttons are created as the menu lays out; ours is made first, so keep it above them.
  if type(button.SetFrameLevel) == "function" and type(GameMenuFrame.GetFrameLevel) == "function" then
    button:SetFrameLevel(GameMenuFrame:GetFrameLevel() + 10)
  end
  button:SetScript("OnClick", ns.Guard.wrap(function()
    if InCombatLockdown() then return end
    if type(HideUIPanel) == "function" then HideUIPanel(GameMenuFrame) end
    if type(ToggleFrame) == "function" and type(GameMenuFrame.Hide) == "function" then GameMenuFrame:Hide() end
    ns.Client.after(0, function() ns.Window.open("settings") end)
  end, "GameMenu"))
  local grownHeight
  hooksecurefunc(GameMenuFrame, "Layout", ns.Guard.wrap(function()
    if not button then return end
    if InCombatLockdown() then button:Hide() return end
    -- Chain below another addon's menu buttons when they are showing (EllesmereUI adds its own
    -- under Shop/Options, and anchoring there too would put ours on top of theirs).
    local anchor
    for _, name in ipairs({ "EllesmereUI_GameMenuButton", "EllesmereUI_UnlockMenuButton", "EllesmereUI_ReloadMenuButton" }) do
      local extra = _G[name]
      if type(extra) == "table" and extra.IsShown and extra:IsShown() then anchor = extra end
    end
    if not anchor and type(GameMenuFrame.buttonPool) == "table" and type(GameMenuFrame.buttonPool.EnumerateActive) == "function" then
      for menuButton in GameMenuFrame.buttonPool:EnumerateActive() do
        local text = menuButton:GetText()
        if text == BLIZZARD_STORE or text == GAMEMENU_OPTIONS then anchor = menuButton end
        if text == BLIZZARD_STORE then break end
      end
    end
    if not anchor then button:Hide(); grownHeight = nil return end
    local width, height = anchor:GetWidth(), anchor:GetHeight()
    local extra = (height or 35) + 12
    button:SetSize(width or 200, height or 35)
    button:ClearAllPoints()
    button:SetPoint("TOP", anchor, "BOTTOM", 0, -12)
    button:Show()
    -- Make room for our button the way EllesmereUI makes room for its own: every menu button laid
    -- out after the anchor moves down by our height plus the gap. Without this ours would sit on
    -- top of the next button, which is created later and so draws over it.
    local shiftFrom = anchor.layoutIndex
    if type(GameMenuFrame.buttonPool) == "table" and type(GameMenuFrame.buttonPool.EnumerateActive) == "function" then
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
          if index and index > shiftFrom then
            local point, relativeTo, relativePoint, x, y = menuButton:GetPoint(1)
            if point then
              menuButton:ClearAllPoints()
              menuButton:SetPoint(point, relativeTo, relativePoint, x, (y or 0) - extra)
            end
          end
        end
      end
    end
    -- The menu's height is worked out from its own buttons (and EllesmereUI's), so ours below them
    -- would fall outside the frame and be clipped away. Grow the frame by our button once per
    -- Layout: the other hooks reset the height each Layout, which is how the growth is detected.
    local frameHeight = GameMenuFrame:GetHeight()
    if frameHeight and frameHeight ~= grownHeight then
      grownHeight = frameHeight + extra
      GameMenuFrame:SetHeight(grownHeight)
      -- Layout hooks run in registration order, and another addon's (EllesmereUI's) may run after
      -- ours and set the height back to its own value, clipping ours away. Re-apply once the whole
      -- Layout has finished, adding to whatever height the later hooks settled on.
      ns.Client.after(0, function()
        if not button or not button:IsShown() then return end
        local now = GameMenuFrame:GetHeight()
        if not now or now == grownHeight then return end
        GameMenuFrame:SetHeight(now + extra)
      end)
    end
  end, "GameMenuLayout"))
  return true
end

ns.Client.listen("PLAYER_LOGIN", addButton)
ns.Client.listen("PLAYER_ENTERING_WORLD", addButton)
ns.Client.listen("ADDON_LOADED", function() addButton() end)   -- the menu frame may appear after login
ns.Bus.on("addon.loaded", addButton)

ns.GameMenu = GameMenu
