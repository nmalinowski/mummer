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
  button:SetScript("OnClick", ns.Guard.wrap(function()
    if InCombatLockdown() then return end
    if type(HideUIPanel) == "function" then HideUIPanel(GameMenuFrame) end
    if type(ToggleFrame) == "function" and type(GameMenuFrame.Hide) == "function" then GameMenuFrame:Hide() end
    ns.Client.after(0, function() ns.Window.open("settings") end)
  end, "GameMenu"))
  hooksecurefunc(GameMenuFrame, "Layout", function()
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
    if not anchor then button:Hide() return end
    local width, height = anchor:GetWidth(), anchor:GetHeight()
    button:SetSize(width or 200, height or 35)
    button:ClearAllPoints()
    button:SetPoint("TOP", anchor, "BOTTOM", 0, -12)
    button:Show()
  end)
  return true
end

ns.Client.listen("PLAYER_LOGIN", addButton)
ns.Bus.on("addon.loaded", addButton)

ns.GameMenu = GameMenu
