-- Small polish: the data bar launcher, the window closing in combat, and /mum last.

local function loaded(globals)
  MOCK.globals = globals
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  printed()
  return ns
end

-- A stand-in LibDataBroker that keeps the objects made with it.
local function fakeBroker()
  local made = {}
  local ldb = { objects = made }
  function ldb:NewDataObject(name, object) made[name] = object; return object end
  local libs = { ["LibDataBroker-1.1"] = ldb }
  local stub = setmetatable({}, { __call = function(_, name, silent)
    if libs[name] then return libs[name] end
    if not silent then error("no " .. name) end
  end })
  return stub, ldb
end

test("a data bar launcher is made where LibDataBroker is loaded, and does what the minimap button does", function()
  local stub, ldb = fakeBroker()
  local ns = loaded({ LibStub = stub })
  local object = ldb.objects.Mummer
  truthy(object); eq(object.type, "launcher"); eq(object.label, ns.L.WINDOW_TITLE)
  object.OnClick(nil, "LeftButton")
  eq(ns.Window.isOpen(), true)
  object.OnClick(nil, "LeftButton")
  eq(ns.Window.isOpen(), false)
  MOCK.WORLD.shift = true
  object.OnClick(nil, "RightButton")
  MOCK.WORLD.shift = false
  eq(ns.Store.settings().muted, true)
  local lines = {}
  object.OnTooltipShow({ AddLine = function(_, text) lines[#lines + 1] = text end })
  eq(table.concat(lines, "\n"), ns.L("LAUNCHER_BROKER_TOOLTIP", ns.L.LAUNCHER_UNMUTE, ns.L.LAUNCHER_NO_WHEEL))
  eq(ns.Launcher.registerBroker(), true, "made once")
end)

test("with no LibDataBroker there is no launcher and nothing is said", function()
  local ns = loaded()
  eq(ns.Launcher.registerBroker(), false)
  eq(#printed(), 0)
end)

test("the window closes when combat starts and comes back when it ends", function()
  local ns = loaded()
  eq(ns.Store.settings().hideInCombat, true)
  ns.Window.open()
  fire("PLAYER_REGEN_DISABLED")
  eq(ns.Window.isOpen(), false)
  fire("PLAYER_REGEN_ENABLED")
  eq(ns.Window.isOpen(), true)
  -- Opened and closed again by hand in combat: it stays shut after.
  fire("PLAYER_REGEN_DISABLED")
  ns.Window.open(); ns.Window.close()
  fire("PLAYER_REGEN_ENABLED")
  eq(ns.Window.isOpen(), false)
  -- Closed before combat: not opened after.
  fire("PLAYER_REGEN_DISABLED"); fire("PLAYER_REGEN_ENABLED")
  eq(ns.Window.isOpen(), false)
  -- The setting off: the window stays open in combat.
  ns.Store.setHideInCombat(false)
  ns.Window.open()
  fire("PLAYER_REGEN_DISABLED")
  eq(ns.Window.isOpen(), true)
  fire("PLAYER_REGEN_ENABLED")
end)

test("/mum last opens the line said last in the editor", function()
  local ns = loaded()
  speakAtOnce(ns)
  SlashCmdList.MUMMER("last")
  truthy(table.concat(printed(), "\n"):find(ns.L.SLASH_LAST_NONE, 1, true))
  local scene = ns.Store.addScene("Mutter")
  local line = ns.Store.addLine(scene.id, "Hmm.")
  ns.Speaker.play(scene, {}, { hardware = true })
  eq(ns.Speaker.lastSaid().lineId, line.id)
  SlashCmdList.MUMMER("last")
  eq(ns.Window.isOpen(), true)
  eq(ns.ScenePage.sceneId(), scene.id)
  truthy(visible(ns.Lines.editor.frame), "the line editor is open")
  eq(ns.Lines.editor.area:get(), "Hmm.")
  ns.Store.deleteScene(scene.id)
  eq(ns.Speaker.lastSaid(), nil, "a line that is gone is not offered")
end)

test("News and Setup register as escape popups and Window shows live addon version", function()
  MOCK.globals = { C_AddOns = { GetAddOnMetadata = function() return "3.4.2" end } }
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  ns.Store.setSetting("setupDone", true)
  ns.Store.setSetting("newsSeen", ns.News.VERSION)
  ns.Bus.emit("addon.loaded")
  ns.Window.open()
  eq(ns.Window.versionBadge.label:GetText(), "v3.4.2")
  eq(ns.UI.popupOpen(), false)
  ns.News.open()
  eq(ns.UI.popupOpen(), true)
  ns.News.parts().frame:Hide()
  eq(ns.UI.popupOpen(), false)
  ns.Store.setSetting("setupDone", false)
  ns.Setup.open()
  eq(ns.UI.popupOpen(), true)
  ns.Setup.parts().frame:Hide()
  eq(ns.UI.popupOpen(), false)
  eq(ns.Store.settings().setupDone, true)
end)
