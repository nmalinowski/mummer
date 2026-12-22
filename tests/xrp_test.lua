-- XRP provider, against mocked AddOn_XRP, xrpSaved and msp globals shaped like XRP's.
local function setup(opts)
  opts = opts or {}
  local saved = { selected = "Default", profiles = { Default = {}, Knight = {} } }
  local my = { NA = "|cffff8800Aria Vale|r", NT = "Dame of the Vale", FC = "2", CU = "Reading" }
  local chars, calls = {}, {}
  local xrp = {
    GetProfileList = function() return { "Default", "Knight" } end,
    SetStatus = function(status) calls[#calls + 1] = { "SetStatus", status } end,
    SetField = function(code, text) calls[#calls + 1] = { "SetField", code, text }; my[code] = text end,
  }
  local globals = { AddOn_XRP = xrp, xrpSaved = saved, msp = { my = my, char = chars } }
  if opts.mrp then globals.mrpSaved = { SelectedProfile = "Other", Profiles = { Other = {} } } end
  MOCK.globals = globals
  local ns = fresh()
  speakAtOnce(ns)
  fire("ADDON_LOADED", "Mummer")
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello there")
  ns.Moments.define({ type = "t.x", group = "test", family = "spell", label = "T_X",
    available = function() return true end, start = function() end })
  local moment = ns.Store.addMoment("t.x", scene.id)
  ns.Store.updateMoment(moment.id, { chance = 100, cooldown = 0, icOnly = true })
  fire("PLAYER_LOGIN")
  return ns, { saved = saved, my = my, chars = chars, calls = calls, scene = scene }
end

local function spoke(ns)
  ns.Moments.fire("t.x", {})
  return ns.Log.entries()[1] and ns.Log.entries()[1].outcome
end

test("XRP gives the player's RP name, title, profile and in-character status", function()
  local ns = setup()
  truthy(ns.XRP.present())
  eq(ns.Persona.myName(), "Aria Vale")
  eq(ns.Persona.myTitle(), "Dame of the Vale")
  eq(ns.Persona.myProfile(), "Default")
  eq(ns.Persona.isIC(), true)
  eq(table.concat(ns.XRP.profiles(), ","), "Default,Knight")
end)

test("looking for contact and storyteller are in character; 1 is out of character and keeps moments quiet", function()
  local ns, w = setup()
  w.my.FC = "3"
  advance(2)
  eq(ns.Persona.isIC(), true)
  w.my.FC = "1"
  advance(2)
  eq(ns.Persona.isIC(), false)
  eq(spoke(ns), "ooc")
end)

test("a target's XRP fields give the name, race and pronouns", function()
  local ns, w = setup()
  WORLD.target = { name = "Vex", sex = 3, class = "ROGUE", classLocal = "Rogue", race = "Elf", raceLocal = "Night Elf",
    level = 12, guid = "Player-1-0002" }
  w.chars["Vex-TestRealm"] = { field = { NA = "Lady Vex", RA = "Blood Elf", PN = "She/Her" } }
  eq(ns.Variables.resolve("{target.name}", {}), "Lady Vex")
  eq(ns.Variables.resolve("{target.race}", {}), "Blood Elf")
end)

test("in and out of character, and Currently, are set in XRP itself", function()
  local ns, w = setup()
  ns.Persona.setManual(true)
  local found
  for _, c in ipairs(w.calls) do if c[1] == "SetStatus" then found = c[2] end end
  eq(found, "ooc")
  truthy(ns.Persona.setCurrently("At the inn"))
  eq(w.my.CU, "At the inn")
end)

test("a profile linked to a voice switches to it, and XRP outranks MyRolePlay", function()
  local ns, w = setup({ mrp = true })
  eq(ns.Persona.myProfile(), "Default", "XRP is followed, not MyRolePlay")
  local knight = ns.Store.newVoice("Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  w.saved.selected = "Knight"
  advance(2)
  eq(ns.Store.voice().key, knight.key)
end)
