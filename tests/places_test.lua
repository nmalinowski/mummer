-- A voice for each kind of place (Core/Places.lua), after Manners' profiles that switch by
-- themselves, and its Settings rows.
local test = guardedTest

local function loaded()
  local ns = fresh()
  ns.Store.load({}, {}, "Tester-TestRealm")
  ns.Bus.emit("addon.loaded")
  fire("PLAYER_ENTERING_WORLD", false, false)
  return ns
end

local function inside(kind)
  IsInInstance = function() if kind then return true, kind end return false, "none" end
end

test("going into a dungeon switches to its voice, and back out to the world's", function()
  local ns = loaded()
  local first = ns.Store.voice().key
  local dungeon = ns.Store.newVoice("Grim").key
  ns.Places.pick("dungeon", dungeon)
  ns.Places.pick("world", first)
  printed()
  inside("party")
  fire("ZONE_CHANGED_NEW_AREA")
  eq(ns.Store.voice().key, dungeon)
  eq(printed()[1], ns.L("PLACE_SWITCHED", "Grim", ns.L.PLACE_DUNGEON))
  inside(nil)
  fire("ZONE_CHANGED_NEW_AREA")
  eq(ns.Store.voice().key, first)
end)

test("a voice chosen by hand stays until the place changes, and a place with no pick keeps the voice", function()
  local ns = loaded()
  local raid = ns.Store.newVoice("Stern").key
  local other = ns.Store.newVoice("Other").key
  ns.Places.pick("raid", raid)
  inside("raid")
  fire("ZONE_CHANGED_NEW_AREA")
  eq(ns.Store.voice().key, raid)
  ns.Store.useVoice(other)
  fire("ZONE_CHANGED_NEW_AREA")
  eq(ns.Store.voice().key, other, "the same raid: nothing switches")
  inside("pvp")
  fire("ZONE_CHANGED_NEW_AREA")
  eq(ns.Store.voice().key, other, "no voice picked for battlegrounds")
  eq(ns.Places.pick("moon", raid), false)
end)

test("a picked voice that was deleted switches nothing", function()
  local ns = loaded()
  local gone = ns.Store.newVoice("Gone").key
  local now = ns.Store.voice().key
  ns.Places.pick("dungeon", gone)
  ns.Store.char().placeVoices.dungeon = "no-such-voice"
  inside("party")
  fire("ZONE_CHANGED_NEW_AREA")
  eq(ns.Store.voice().key, now)
  eq(ns.Places.voiceFor("dungeon"), nil)
end)

test("Settings has a row for each kind of place", function()
  local ns = loaded()
  ns.Window.open("settings")
  local group = ns.SettingsView.groups.places
  truthy(group, "the group is built")
  local rows = ns.SettingsView.places.rows
  eq(#rows, 4)
  eq(rows[3].kind, "raid")
  local key = ns.Store.newVoice("Stern").key
  ns.Places.pick("raid", key)
  group.refresh()
  eq(rows[3].pick:get(), key)
  eq(rows[1].pick:get(), false, "no pick reads as keep the voice")
end)

test("a /reload is no change of place: a voice chosen by hand stays", function()
  local account, char = {}, {}
  local ns = fresh()
  ns.Store.load(account, char, "Tester-TestRealm")
  ns.Bus.emit("addon.loaded")
  fire("PLAYER_ENTERING_WORLD", false, false)
  local raid = ns.Store.newVoice("Stern").key
  local other = ns.Store.newVoice("Other").key
  ns.Places.pick("raid", raid)
  inside("raid")
  fire("ZONE_CHANGED_NEW_AREA")
  eq(ns.Store.voice().key, raid)
  ns.Store.useVoice(other)
  -- The addon loads again with the same saved data, as after a /reload.
  local again = fresh()
  inside("raid")
  again.Store.load(account, char, "Tester-TestRealm")
  again.Bus.emit("addon.loaded")
  fire("PLAYER_ENTERING_WORLD", false, true)
  eq(again.Store.voice().key, other)
end)
