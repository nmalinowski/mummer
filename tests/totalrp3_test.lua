-- Total RP 3 provider, against a mocked TRP3_API global shaped like Total RP 3's public API.
local function characteristics(fields)
  local own = { FN = "Aria", LN = "Vale", TI = "Dame", FT = "Dame of the Vale", RA = "Human", CL = "Knight", MI = {} }
  for k, v in pairs(fields or {}) do own[k] = v end
  return own
end

local function profile(name, chars, rp)
  return { profileName = name, player = {
    characteristics = chars, character = { RP = rp or 1 }, misc = { PE = {} }, about = {},
  } }
end

-- The mock API: world.current is the profile Total RP 3 would hand out now (switch it to switch
-- profiles), world.known maps a unit token to its register profile, world.units to its unit ID.
local function mockApi(current)
  local world = { current = current, known = {}, units = {} }
  local profiles = { ["id-default"] = current }
  local api = {
    profile = {
      getPlayerCurrentProfile = function() return world.current end,
      getPlayerCurrentProfileID = function() return "id-default" end,
      getProfiles = function() return profiles end,
    },
    register = {
      -- Like the real one (built on the unmodified name): nil when the client hides the name.
      getUnitID = function(unit)
        local name = UnitName(unit)
        if issecretvalue and issecretvalue(name) then return nil end
        return world.units[unit]
      end,
      isUnitIDKnown = function(id) return world.known[id] ~= nil end,
      hasProfile = function(id) return world.known[id] ~= nil end,
      getUnitIDCurrentProfile = function(id)
        local found = world.known[id]
        assert(found, "No profile for character: " .. tostring(id))   -- like the real register
        return found
      end,
    },
    MiscInfoType = { Pronouns = 7 },
    GetMiscInfoTypeFromData = function(entry) return entry.ID or (entry.NA == "Pronouns" and 7 or 1) end,
  }
  return api, world, profiles
end

local function setup(opts)
  opts = opts or {}
  local own = characteristics(opts.own)
  local current = profile("Default", own, opts.rp)
  local api, world, profiles = mockApi(current)
  local globals = {}
  globals.TRP3_API = not opts.absent and api or false   -- false, not absent: clears a leaked mock API
  if opts.msp then globals.msp = { my = {}, char = opts.msp } end
  if opts.withEnum then
    globals.AddOn_TotalRP3 = { Enums = { ROLEPLAY_STATUS = { IN_CHARACTER = 1, OUT_OF_CHARACTER = 2 } } }
  end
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
  profiles["id-knight"] = profile("Knight", characteristics({ FN = "Bors" }), 1)
  profiles["id-rogue"] = profile("Rogue", characteristics({ FN = "Vex" }), 1)
  if not opts.noLogin then fire("PLAYER_LOGIN") end
  return ns, { api = api, world = world, profiles = profiles, own = own, scene = scene, moment = moment, current = current }
end

local function lastOutcome(ns) return ns.Log.entries()[1] and ns.Log.entries()[1].outcome end
local function spoke(ns)
  ns.Moments.fire("t.x", {})
  return lastOutcome(ns)
end
local function target(name)
  WORLD.target = { name = name, sex = 3, class = "ROGUE", classLocal = "Rogue", race = "Elf", raceLocal = "Night Elf", level = 12, guid = "Player-1-0002" }
end

test("the player's own RP name (title, first and last) and full title come through", function()
  local ns = setup()
  eq(ns.Persona.myName(), "Dame Aria Vale")
  eq(ns.Persona.myTitle(), "Dame of the Vale")
  eq(ns.Variables.resolve("{player.name}", {}), "Dame Aria Vale")
  eq(ns.Variables.resolve("{player.title}", {}), "Dame of the Vale")
  eq(ns.Persona.myProfile(), "Default")
end)

test("colour codes are removed from own fields, and empty fields read as nil", function()
  local ns, w = setup()
  w.own.FN = "|cffff8800Aria|r"
  eq(ns.Persona.myName(), "Dame Aria Vale")
  w.own.FN = ""
  eq(ns.Persona.myName(), nil, "no first name: no RP name, even with a title")
  w.own.FN = "Aria"
  w.own.FT = "|cff00ff00|r"
  eq(ns.Persona.myTitle(), nil)
  w.own.TI = ""
  eq(ns.Persona.myName(), "Aria Vale")
end)

test("a target's register profile gives the name, race, class and pronouns", function()
  local ns, w = setup()
  target("Vex")
  w.world.units.target = "Vex-TestRealm"
  w.world.known["Vex-TestRealm"] = { characteristics = characteristics({
    FN = "Vex", LN = "", TI = "Lady", FT = "Lady of the Vale", RA = "Blood Elf", CL = "Duelist",
    MI = { { ID = 7, NA = "Pronouns", VA = "She/Her" } },
  }) }
  eq(ns.Variables.resolve("{target.name}", {}), "Lady Vex")
  eq(ns.Variables.resolve("{target.honorific}", {}), "madam")
  eq(ns.Variables.resolve("{target.race}", {}), "Blood Elf")
  eq(ns.Variables.resolve("{target.class}", {}), "Duelist")
  local about = ns.Persona.about("target")
  eq(about.name, "Lady Vex"); eq(about.pronouns, "She/Her")
end)

test("pronouns are found by name when the entry has no ID, and by ID when the API helpers are gone", function()
  local ns, w = setup()
  target("Vex")
  w.world.units.target = "Vex-TestRealm"
  w.world.known["Vex-TestRealm"] = { characteristics = characteristics({
    FN = "Vex", LN = "", TI = "", MI = { { NA = "Pronouns", VA = "He/Him" } },
  }) }
  eq(ns.Persona.about("target").pronouns, "He/Him")
  w.api.GetMiscInfoTypeFromData = nil
  w.api.MiscInfoType = nil
  w.world.known["Vex-TestRealm"].characteristics.MI = { { ID = 7, VA = "They/Them" } }
  eq(ns.Persona.about("target").pronouns, "They/Them")
end)

test("a target the register does not know falls back to their MSP fields", function()
  local ns, w = setup({ msp = { ["Vex-TestRealm"] = { field = { NA = "Lady Vex", RA = "Blood Elf", RC = "Duelist", PN = "She/Her" } } } })
  target("Vex")
  eq(ns.Persona.about("target").name, "Lady Vex")
  eq(ns.Variables.resolve("{target.honorific}", {}), "madam")
  eq(w.world.known["Vex-TestRealm"], nil, "the register was not touched")
end)

test("a target with no profile, an NPC and a bad shape fall back to the game name and friend", function()
  local ns, w = setup()
  target("Vex")
  eq(ns.Variables.resolve("{target.name}", {}), "Vex")
  eq(ns.Variables.resolve("{target.honorific}", {}), "friend")
  eq(ns.Persona.about("target"), nil)
  w.world.units.target = "Vex-TestRealm"
  w.world.known["Vex-TestRealm"] = { characteristics = "oops" }
  eq(ns.Persona.about("target"), nil)
  w.world.known["Vex-TestRealm"] = "oops"
  eq(ns.Persona.about("target"), nil)
  w.world.known["Vex-TestRealm"] = { characteristics = characteristics({ FN = "Lady Vex", LN = "", TI = "" }) }
  WORLD.target.guid = "Creature-0-1"
  eq(ns.Persona.about("target"), nil)
  eq(ns.Persona.about(nil), nil)
  eq(ns.Persona.about(42), nil)
end)

test("status RP 2 silences an icOnly moment as ooc, 1 speaks, the others speak", function()
  local ns, w = setup()
  w.current.player.character.RP = 2
  advance(1)
  eq(spoke(ns), "ooc")
  eq(#sent(), 0)
  for _, code in ipairs({ 1, 3, 0 }) do
    w.current.player.character.RP = code
    advance(30)
    eq(spoke(ns), "said", "RP " .. code)
    eq(#sent(), 1)
  end
  w.current.player.character.RP = nil
  advance(30)
  eq(spoke(ns), "said", "RP nil")
  eq(ns.Persona.isIC(), true)
end)

test("the status reads the published enum when Total RP 3 provides it", function()
  local ns, w = setup({ withEnum = true, rp = 2 })
  advance(1)
  eq(ns.Persona.isIC(), false)
  w.current.player.character.RP = 1
  advance(1)
  eq(ns.Persona.isIC(), true)
end)

test("/mum ic overrides RP 2 until RP next changes", function()
  local ns, w = setup({ rp = 2 })
  advance(1)
  eq(ns.Persona.isIC(), false)
  SlashCmdList.MUMMER("ic")
  eq(ns.Persona.isIC(), true)
  advance(5)
  eq(ns.Persona.isIC(), true, "no change in RP, override stays")
  w.current.player.character.RP = 1
  advance(1)
  eq(ns.Persona.manual(), nil)
  w.current.player.character.RP = 2
  advance(1)
  eq(ns.Persona.isIC(), false)
end)

test("switching to a linked profile switches voice within a second", function()
  local ns, w = setup()
  local knight = ns.Store.newVoice("V-Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  local first = ns.Store.voice().key
  w.world.current = w.profiles["id-knight"]
  advance(1)
  eq(ns.Store.voice().key, knight.key)
  w.world.current = w.current
  advance(1)
  eq(ns.Store.voice().key, knight.key, "an unlinked profile keeps the voice")
  eq(first ~= knight.key, true)
end)

test("an unlinked profile keeps the voice, pauses, tells you once and lets a scene speak", function()
  local ns, w = setup()
  local unlinked
  ns.Bus.on("persona.unlinked", function(name) unlinked = name end)
  printed()
  w.world.current = w.profiles["id-knight"]
  advance(1)
  eq(unlinked, "Knight")
  eq(ns.Moments.paused(), true)
  eq(printed()[1], ns.L("TRP3_UNLINKED_CLICK", "Knight", ns.Client.addonLink("link:Knight", ns.L.MRP_LINK_LABEL)))
  eq(spoke(ns), "paused")
  eq(#sent(), 0)
  w.world.current = w.current; advance(1)
  w.world.current = w.profiles["id-knight"]; advance(1)
  local notices = 0
  for _, line in ipairs(printed()) do if line:find("Knight", 1, true) then notices = notices + 1 end end
  eq(notices, 0, "the notice is not repeated for Knight")
  SlashCmdList.MUMMER("Greeting")
  eq(#sent(), 1)
end)

test("/mum link links the current profile, unpauses and the next switch selects the voice", function()
  local ns, w = setup()
  local home = ns.Store.voice().key
  w.world.current = w.profiles["id-knight"]
  advance(1)
  eq(ns.Moments.paused(), true)
  printed()
  SlashCmdList.MUMMER("link")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Knight"), home)
  eq(spoke(ns), "said")
  local other = ns.Store.newVoice("Other")
  ns.Store.useVoice(other.key)
  w.world.current = w.current; advance(1)
  w.world.current = w.profiles["id-knight"]; advance(1)
  eq(ns.Store.voice().key, home)
end)

test("/mum link dismiss unpauses without linking", function()
  local ns, w = setup()
  w.world.current = w.profiles["id-knight"]
  advance(1)
  SlashCmdList.MUMMER("link dismiss")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Knight"), nil)
end)

test("a profile linked to another voice at login switches to it", function()
  MOCK.globals = nil
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  local knight = ns.Store.newVoice("V-Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  local api, world = mockApi(profile("Knight", characteristics({}), 1))
  _G.TRP3_API = api
  _G.AddOn_TotalRP3 = nil
  eq(ns.Store.voice().key ~= knight.key, true)
  fire("PLAYER_LOGIN")
  eq(ns.Store.voice().key, knight.key)
  eq(ns.Persona.myProfile(), "Knight")
  _G.TRP3_API = nil
end)

test("Total RP 3 appearing after login is picked up within a second", function()
  MOCK.globals = nil
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  fire("PLAYER_LOGIN")
  eq(ns.Persona.myName(), nil)
  local api = mockApi(profile("Default", characteristics({ FN = "Late" }), 1))
  _G.TRP3_API = api
  advance(1)
  eq(ns.Persona.myName(), "Dame Late Vale")
  _G.TRP3_API = nil
end)

test("without Total RP 3, or with its API empty, nothing errors and no provider is set", function()
  local ns = setup({ absent = true })
  advance(3)
  eq(ns.Persona.myName(), nil); eq(ns.Persona.myProfile(), nil); eq(ns.Persona.isIC(), true)
  MOCK.reset()
  local ns2 = setup({ noLogin = true })
  _G.TRP3_API = {}
  fire("PLAYER_LOGIN")
  advance(3)
  eq(ns2.Persona.myName(), nil); eq(ns2.Persona.myProfile(), nil); eq(ns2.Persona.isIC(), true)
  eq(ns2.Log.entries()[1], nil)
end)

test("half-built Total RP 3 tables read as no data", function()
  local ns, w = setup()
  w.own.FN = 42
  eq(ns.Persona.myName(), nil)
  w.api.profile.getPlayerCurrentProfile = function() error("boom") end
  eq(ns.Persona.myProfile(), nil)
  advance(3)
  _G.TRP3_API = "gone"
  advance(3)
  eq(ns.Persona.myName(), nil)
end)

test("profiles lists the profile names sorted, the default included", function()
  local ns, w = setup()
  eq(table.concat(ns.TotalRP3.profiles(), ","), "Default,Knight,Rogue")
  w.profiles["id-default"] = nil
  eq(table.concat(ns.TotalRP3.profiles(), ","), "Knight,Rogue")
  _G.TRP3_API = nil
  eq(#ns.TotalRP3.profiles(), 0)
end)

test("at login an unlinked profile pauses once something is linked, like a switch", function()
  MOCK.globals = nil
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  local home = ns.Store.voice().key
  ns.Store.linkProfile(home, "Knight")
  local unlinked
  ns.Bus.on("persona.unlinked", function(name) unlinked = name end)
  local api, world, profiles = mockApi(profile("Rogue", characteristics({}), 1))
  profiles["id-knight"] = profile("Knight", characteristics({}), 1)
  _G.TRP3_API = api
  printed()
  fire("PLAYER_LOGIN")
  eq(ns.Store.voice().key, home)
  eq(ns.Moments.paused(), true)
  eq(unlinked, "Rogue")
  eq(printed()[1], ns.L("TRP3_UNLINKED_CLICK", "Rogue", ns.Client.addonLink("link:Rogue", ns.L.MRP_LINK_LABEL)))
  SlashCmdList.MUMMER("link dismiss")
  eq(ns.Moments.paused(), false)
  ns.Moments.setPaused(true)
  SlashCmdList.MUMMER("link")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Rogue"), home)
  _G.TRP3_API = nil
end)

test("at login with nothing linked anywhere nothing is paused or printed", function()
  local ns = setup()
  eq(ns.Moments.paused(), false)
  eq(#printed(), 0)
end)

test("switching from an unlinked paused profile to a linked one unpauses and selects its voice", function()
  local ns, w = setup()
  local knight = ns.Store.newVoice("V-Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  w.world.current = w.profiles["id-rogue"]
  advance(1)
  eq(ns.Moments.paused(), true)
  w.world.current = w.profiles["id-knight"]
  advance(1)
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voice().key, knight.key)
end)

test("with both addons present Total RP 3 is followed and MyRolePlay switches nothing", function()
  local mrp = { SelectedProfile = "Default", Profiles = { Default = {}, Knight = {}, Rogue = {} } }
  local ns, w = setup({ msp = {} })
  _G.mrpSaved = mrp
  _G.msp.my = { NA = "My Aria", FC = "1" }
  fire("ADDON_LOADED", "MyRolePlay")   -- MyRolePlay arriving now must not take the provider
  local knight = ns.Store.newVoice("V-Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  advance(3)
  eq(ns.Persona.myName(), "Dame Aria Vale", "Total RP 3 name, not MyRolePlay's")
  eq(ns.Persona.isIC(), true, "Total RP 3 status (in character), not MyRolePlay's FC 1")
  mrp.SelectedProfile = "Knight"
  advance(3)
  eq(ns.Store.voice().key ~= knight.key, true, "a MyRolePlay switch does not select the voice")
  w.world.current = w.profiles["id-knight"]
  advance(1)
  eq(ns.Store.voice().key, knight.key, "a Total RP 3 switch does")
  _G.mrpSaved = nil
end)

test("the unlinked notice is a link in chat that links the profile; Classic clients name /mum link", function()
  local ns, w = setup()
  printed()
  w.world.current = w.profiles["id-knight"]
  advance(1)
  local line = printed()[1]
  local ref = line and line:match("|H(.-)|h")
  eq(ref, "garrmission:mummer:link:Knight", "a link the game passes to SetItemRef, naming the profile")
  truthy(line:find("/mum link dismiss", 1, true), "dismiss is still named")
  SetItemRef("garrmission:12", "[Mission]", "LeftButton")
  eq(#printed(), 0, "another link passes by")
  eq(ns.Moments.paused(), true)
  SetItemRef(ref, "[x]", "RightButton")
  eq(ns.Store.voiceForProfile("Knight"), nil, "a right click does nothing")
  eq(#printed(), 0)
  SetItemRef(ref, "[x]", "LeftButton")
  eq(ns.Store.voiceForProfile("Knight"), ns.Store.voice().key, "linked to the active voice")
  eq(ns.Moments.paused(), false)
  eq(printed()[1], ns.L("SLASH_LINK_DONE", "Knight", ns.Store.voice().name))
  for _, flavor in ipairs({ "era", "tbc", "wrath", "mop" }) do
    MOCK.flavor = flavor
    ns, w = setup()
    printed()
    w.world.current = w.profiles["id-knight"]
    advance(1)
    eq(printed()[1], ns.L("TRP3_UNLINKED", "Knight"), flavor .. ": the plain notice")
  end
  MOCK.flavor = "retail"
  MOCK.missingApis = { hooksecurefunc = true }
  ns, w = setup()
  printed()
  w.world.current = w.profiles["id-knight"]
  advance(1)
  eq(printed()[1], ns.L("TRP3_UNLINKED", "Knight"), "no hooksecurefunc: the plain notice")
end)

test("the notice's link does not link a profile Total RP 3 no longer has", function()
  local ns, w = setup()
  printed()
  w.world.current = w.profiles["id-knight"]
  advance(1)
  local ref = printed()[1]:match("|H(.-)|h")
  w.profiles["id-knight"] = nil
  printed()
  SetItemRef(ref, "[x]", "LeftButton")
  eq(ns.Store.voiceForProfile("Knight"), nil, "a profile that is gone is not linked")
  eq(ns.Moments.paused(), true)
  eq(printed()[1], ns.L("TRP3_LINK_GONE", "Knight"))
end)

test("a hostile profile field is cut and cleaned in linear time, and asked about once per resolve", function()
  local ns, w = setup()
  target("Vex")
  w.world.units.target = "Vex-TestRealm"
  w.world.known["Vex-TestRealm"] = { characteristics = characteristics({
    FN = string.rep("|K", 8000), LN = "", TI = "", RA = string.rep("|T", 8000) .. "x",
    MI = { { ID = 7, VA = "she/her" } },
  }) }
  local started = os.clock()
  local about = ns.Persona.about("target")
  truthy(os.clock() - started < 5, "finishes quickly")
  truthy(#(about.race or "") <= 300, "cut before cleaning")
  local asked, real = 0, ns.Persona.about
  ns.Persona.about = function(unit) asked = asked + 1 return real(unit) end
  ns.Variables.resolve("{target.name} {target.race} {target.class} {target.they} {target.honorific}", {})
  eq(asked, 1, "one provider read per unit per resolve")
  ns.Variables.resolve("{target.they}", {})
  eq(asked, 2, "a new resolve reads again")
end)

test("a target whose name or kind the client hides has no RP fields, and nothing errors", function()
  local ns, w = setup()
  target("Vex")
  w.world.units.target = "Vex-TestRealm"
  w.world.known["Vex-TestRealm"] = { characteristics = characteristics({ FN = "Lady Vex", LN = "", TI = "" }) }
  eq(ns.Persona.about("target").name, "Lady Vex")
  WORLD.target.name = MOCK.secret()
  MOCK.secretChecks = 0
  eq(ns.Persona.about("target"), nil, "a hidden name finds no profile")
  truthy(MOCK.secretChecks >= 1)
  WORLD.target.name = "Vex"
  local isPlayer = UnitIsPlayer
  UnitIsPlayer = function() return MOCK.secret() end
  eq(ns.Persona.about("target"), nil, "a hidden kind is no player")
  UnitIsPlayer = isPlayer
  eq(#printed(), 0)
end)

test("/mum ooc and ic set the status in Total RP 3 itself", function()
  local ns, w = setup()
  local seen
  _G.AddOn_TotalRP3 = {
    Player = { GetCurrentUser = function()
      return { SetRoleplayStatus = function(_, v) seen = v end }
    end },
    Enums = { ROLEPLAY_STATUS = { IN_CHARACTER = 1, OUT_OF_CHARACTER = 2 } },
  }
  SlashCmdList.MUMMER("ooc")
  eq(seen, 2, "out of character written to Total RP 3")
  SlashCmdList.MUMMER("ic")
  eq(seen, 1, "and back in character")
  _G.AddOn_TotalRP3 = nil
end)

-- AddOn_TotalRP3.Player shaped as Total RP 3 really builds it: a middleclass class, whose static
-- functions sit in a hidden method table reached only through the class's metatable (a rawget on
-- the class finds nothing). The current user's setters write the profile, as UpdateProfileField does.
local function classPlayer(current)
  local dict = {}
  local Player = setmetatable({}, {
    __index = function(_, k) return rawget(dict, k) end,
    __newindex = function(_, k, v) rawset(dict, k, v) end,
  })
  local methods = {
    SetRoleplayStatus = function(_, v) current.player.character.RP = v end,
    SetCurrentlyText = function(_, text) current.player.character.CU = text end,
  }
  local user = setmetatable({}, { __index = methods })
  Player.GetCurrentUser = function() return user end
  return Player
end

test("/mum ooc turns off the accent and the moments and sets Total RP 3 out of character", function()
  local ns, w = setup({ withEnum = true })
  _G.AddOn_TotalRP3.Player = classPlayer(w.current)
  ns.Store.updateVoice(ns.Store.voice().key, { dialect = "troll" })
  ns.DialectChat.enable(true)
  local box = { chatType = "SAY" }
  function box:GetText() return self.text end
  function box:SetText(t) self.text = t end
  function box:GetCursorPosition() return #self.text end
  function box:HasFocus() return false end
  local function typed(text)
    box.text = text
    ns.DialectChat.translateBox(box)
    return box.text
  end
  advance(1)
  eq(typed("Hello, my friend!"), "Howzit, me bruddah!", "in character the accent is on")
  eq(spoke(ns), "said")
  eq(#sent(), 1)

  advance(30)
  SlashCmdList.MUMMER("ooc")
  eq(w.current.player.character.RP, 2, "Total RP 3 is set out of character")
  eq(typed("Hello, my friend!"), "Hello, my friend!", "out of character the accent is off")
  eq(spoke(ns), "ooc")
  advance(5)
  eq(ns.Persona.manual(), nil, "Total RP 3's own change is followed now")
  eq(ns.Persona.isIC(), false, "and it says out of character")
  advance(30)
  eq(spoke(ns), "ooc", "moments stay quiet")
  eq(#sent(), 0)

  SlashCmdList.MUMMER("ic")
  eq(w.current.player.character.RP, 1, "back in character in Total RP 3")
  advance(5)
  eq(ns.Persona.isIC(), true)
  eq(typed("Hello, my friend!"), "Howzit, me bruddah!", "the accent is back")
  advance(30)
  eq(spoke(ns), "said")
  _G.AddOn_TotalRP3 = nil
end)

test("a scene's Currently text reaches Total RP 3 when its Player is a class", function()
  local ns, w = setup()
  _G.AddOn_TotalRP3 = { Player = classPlayer(w.current) }
  local scene = ns.Store.addScene("Tending the bar")
  ns.Store.addLine(scene.id, "What'll it be?")
  ns.Store.updateScene(scene.id, { currently = "Pouring drinks behind the counter" })
  ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true })
  eq(w.current.player.character.CU, "Pouring drinks behind the counter")
  _G.AddOn_TotalRP3 = nil
end)

test("a scene's Currently text goes to Total RP 3 once one of its lines is said", function()
  local ns, w = setup()
  local seen
  _G.AddOn_TotalRP3 = {
    Player = { GetCurrentUser = function()
      return { SetCurrentlyText = function(_, text) seen = text end }
    end },
  }
  local scene = ns.Store.addScene("Tending the bar")
  ns.Store.addLine(scene.id, "What'll it be?")
  ns.Store.updateScene(scene.id, { currently = "Pouring drinks behind the counter" })
  ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true })
  eq(seen, "Pouring drinks behind the counter")
  -- a scene without one leaves it alone
  seen = nil
  local plain = ns.Store.addScene("Plain")
  ns.Store.addLine(plain.id, "Hm.")
  ns.Speaker.play(ns.Store.scene(plain.id), {}, { hardware = true })
  eq(seen, nil)
  _G.AddOn_TotalRP3 = nil
end)
