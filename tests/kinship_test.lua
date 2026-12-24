-- Kinship provider, against a mocked KinshipRP global shaped like Kinship's published API.
local function kinshipProfile(fields)
  local own = { rpName = "Aria Vale", prefix = "Dame", epithet = "Dame of the Vale",
                race = "Human", class = "Knight", pronouns = "She/Her", status = "ic" }
  for k, v in pairs(fields or {}) do own[k] = v end
  return own
end

-- The mock API: world.mp is what MyProfiles() hands out (switch world.mp.active to switch profiles).
local function mockApi()
  local world = { mp = { active = "Main", list = {
    Main = kinshipProfile(), Knight = kinshipProfile({ rpName = "Bors", status = "ic" }),
    Rogue = kinshipProfile({ rpName = "Vex", status = "ic" }),
  } } }
  local api = {
    MyProfiles = function() return world.mp end,
    Profile = function()
      if not world.mp.list[world.mp.active] then world.mp.active = next(world.mp.list) end
      return world.mp.list[world.mp.active]
    end,
    ProfileNames = function()
      local names = {}
      for name in pairs(world.mp.list) do names[#names + 1] = name end
      return names
    end,
  }
  return api, world
end

local function setup(opts)
  opts = opts or {}
  local api, world = mockApi()
  if opts.fields then for k, v in pairs(opts.fields) do world.mp.list.Main[k] = v end end
  MOCK.globals = { KinshipRP = not opts.absent and api or false, msp = { my = {}, char = opts.msp or {} } }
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
  if not opts.noLogin then fire("PLAYER_LOGIN") end
  return ns, { api = api, world = world, main = world.mp.list.Main }
end

local function lastOutcome(ns) return ns.Log.entries()[1] and ns.Log.entries()[1].outcome end
local function spoke(ns)
  ns.Moments.fire("t.x", {})
  return lastOutcome(ns)
end
local function target(name)
  WORLD.target = { name = name, sex = 3, class = "ROGUE", classLocal = "Rogue", race = "Elf", raceLocal = "Night Elf", level = 12, guid = "Player-1-0002" }
end

test("the player's own RP name (prefix and roleplay name) and epithet come through", function()
  local ns = setup()
  eq(ns.Persona.myName(), "Dame Aria Vale")
  eq(ns.Persona.myTitle(), "Dame of the Vale")
  eq(ns.Variables.resolve("{player.name}", {}), "Dame Aria Vale")
  eq(ns.Persona.myProfile(), "Main")
  local about = ns.Persona.about("player")
  eq(about.name, "Dame Aria Vale"); eq(about.race, "Human"); eq(about.class, "Knight")
end)

test("color codes are removed, and an empty roleplay name reads as nil", function()
  local ns, w = setup()
  w.main.rpName = "|cffff8800Aria|r Vale"
  eq(ns.Persona.myName(), "Dame Aria Vale")
  w.main.rpName = ""
  eq(ns.Persona.myName(), nil, "no roleplay name: no RP name, even with a prefix")
  w.main.rpName = "Aria Vale"
  w.main.epithet = "|cff00ff00|r"
  eq(ns.Persona.myTitle(), nil)
  w.main.prefix = ""
  eq(ns.Persona.myName(), "Aria Vale")
end)

test("a target's MSP fields give the name with its PX title put back, race, class and pronouns", function()
  local ns = setup({ msp = { ["Vex-TestRealm"] = { field = {
    NA = "Vex", PX = "Lady", RA = "Blood Elf", RC = "Duelist", PN = "She/Her" } } } })
  target("Vex")
  eq(ns.Variables.resolve("{target.name}", {}), "Lady Vex")
  eq(ns.Variables.resolve("{target.honorific}", {}), "madam")
  eq(ns.Variables.resolve("{target.race}", {}), "Blood Elf")
  eq(ns.Variables.resolve("{target.class}", {}), "Duelist")
  local about = ns.Persona.about("target")
  eq(about.name, "Lady Vex"); eq(about.pronouns, "She/Her")
end)

test("a target already carrying the title in NA is not given it twice", function()
  local ns = setup({ msp = { ["Vex-TestRealm"] = { field = { NA = "Lady Vex", PX = "Lady" } } } })
  target("Vex")
  eq(ns.Persona.about("target").name, "Lady Vex")
end)

test("a target with no fields, an NPC and a bad shape fall back to the game name and friend", function()
  local ns, w = setup()
  target("Vex")
  eq(ns.Variables.resolve("{target.name}", {}), "Vex")
  eq(ns.Variables.resolve("{target.honorific}", {}), "friend")
  eq(ns.Persona.about("target"), nil)
  WORLD.target.guid = "Creature-0-1"
  eq(ns.Persona.about("target"), nil)
  eq(ns.Persona.about(nil), nil)
  eq(ns.Persona.about(42), nil)
end)

test("status ooc silences an icOnly moment, ic and lfrp speak, the others speak", function()
  local ns, w = setup()
  w.main.status = "ooc"
  advance(1)
  eq(spoke(ns), "ooc")
  eq(#sent(), 0)
  for _, code in ipairs({ "ic", "lfrp", "resting", "" }) do
    w.main.status = code
    advance(30)
    eq(spoke(ns), "said", "status " .. code)
    eq(#sent(), 1)
  end
  w.main.status = nil
  advance(30)
  eq(spoke(ns), "said", "status nil")
  eq(ns.Persona.isIC(), true)
end)

test("/mum ic overrides ooc until the status next changes", function()
  local ns, w = setup({ fields = { status = "ooc" } })
  advance(1)
  eq(ns.Persona.isIC(), false)
  SlashCmdList.MUMMER("ic")
  eq(ns.Persona.isIC(), true)
  advance(5)
  eq(ns.Persona.isIC(), true, "no change in status, override stays")
  w.main.status = "ic"
  advance(1)
  eq(ns.Persona.manual(), nil)
  w.main.status = "ooc"
  advance(1)
  eq(ns.Persona.isIC(), false)
end)

test("switching to a linked profile switches voice within a second", function()
  local ns, w = setup()
  local knight = ns.Store.newVoice("V-Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  local first = ns.Store.voice().key
  w.world.mp.active = "Knight"
  advance(1)
  eq(ns.Store.voice().key, knight.key)
  w.world.mp.active = "Main"
  advance(1)
  eq(ns.Store.voice().key, knight.key, "an unlinked profile keeps the voice")
  eq(first ~= knight.key, true)
end)

test("an unlinked profile keeps the voice, pauses, tells you once and lets a scene speak", function()
  local ns, w = setup()
  local unlinked
  ns.Bus.on("persona.unlinked", function(name) unlinked = name end)
  printed()
  w.world.mp.active = "Rogue"
  advance(1)
  eq(unlinked, "Rogue")
  eq(ns.Moments.paused(), true)
  eq(printed()[1], ns.L("KINSHIP_UNLINKED_CLICK", "Rogue", ns.Client.addonLink("link:Rogue", ns.L.MRP_LINK_LABEL)))
  eq(spoke(ns), "paused")
  eq(#sent(), 0)
  w.world.mp.active = "Main"; advance(1)
  w.world.mp.active = "Rogue"; advance(1)
  local notices = 0
  for _, line in ipairs(printed()) do if line:find("Rogue", 1, true) then notices = notices + 1 end end
  eq(notices, 0, "the notice is not repeated for Rogue")
  SlashCmdList.MUMMER("Greeting")
  eq(#sent(), 1)
end)

test("/mum link links the current profile, unpauses and the next switch selects the voice", function()
  local ns, w = setup()
  local home = ns.Store.voice().key
  w.world.mp.active = "Rogue"
  advance(1)
  eq(ns.Moments.paused(), true)
  printed()
  SlashCmdList.MUMMER("link")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Rogue"), home)
  eq(spoke(ns), "said")
  local other = ns.Store.newVoice("Other")
  ns.Store.useVoice(other.key)
  w.world.mp.active = "Main"; advance(1)
  w.world.mp.active = "Rogue"; advance(1)
  eq(ns.Store.voice().key, home)
end)

test("/mum link dismiss unpauses without linking", function()
  local ns, w = setup()
  w.world.mp.active = "Rogue"
  advance(1)
  SlashCmdList.MUMMER("link dismiss")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Rogue"), nil)
end)

test("a profile linked to another voice at login switches to it", function()
  MOCK.globals = nil
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  local knight = ns.Store.newVoice("V-Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  local api, world = mockApi()
  world.mp.active = "Knight"
  _G.KinshipRP = api
  _G.msp = { my = {}, char = {} }
  eq(ns.Store.voice().key ~= knight.key, true)
  fire("PLAYER_LOGIN")
  eq(ns.Store.voice().key, knight.key)
  eq(ns.Persona.myProfile(), "Knight")
  _G.KinshipRP, _G.msp = nil, nil
end)

test("Kinship appearing after login is picked up within a second", function()
  MOCK.globals = nil
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  fire("PLAYER_LOGIN")
  eq(ns.Persona.myName(), nil)
  local api = mockApi()
  _G.KinshipRP = api
  _G.msp = { my = {}, char = {} }
  advance(1)
  eq(ns.Persona.myName(), "Dame Aria Vale")
  _G.KinshipRP, _G.msp = nil, nil
end)

test("without Kinship, or with its API empty, nothing errors and no provider is set", function()
  local ns = setup({ absent = true })
  advance(3)
  eq(ns.Persona.myName(), nil); eq(ns.Persona.myProfile(), nil); eq(ns.Persona.isIC(), true)
  MOCK.reset()
  local ns2 = setup({ noLogin = true })
  _G.KinshipRP = {}
  fire("PLAYER_LOGIN")
  advance(3)
  eq(ns2.Persona.myName(), nil); eq(ns2.Persona.myProfile(), nil); eq(ns2.Persona.isIC(), true)
  eq(ns2.Log.entries()[1], nil)
end)

test("half-built Kinship tables read as no data", function()
  local ns, w = setup()
  w.main.rpName = 42
  eq(ns.Persona.myName(), nil)
  w.api.Profile = function() error("boom") end
  eq(ns.Persona.myName(), nil)
  eq(ns.Persona.myProfile(), "Main", "the active name still reads from MyProfiles")
  advance(3)
  _G.KinshipRP = "gone"
  advance(3)
  eq(ns.Persona.myName(), nil)
end)

test("profiles lists the profile names sorted", function()
  local ns = setup()
  eq(table.concat(ns.Kinship.profiles(), ","), "Knight,Main,Rogue")
  _G.KinshipRP = nil
  eq(#ns.Kinship.profiles(), 0)
end)

test("at login an unlinked profile pauses once something is linked, like a switch", function()
  MOCK.globals = nil
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  local home = ns.Store.voice().key
  ns.Store.linkProfile(home, "Knight")
  local unlinked
  ns.Bus.on("persona.unlinked", function(name) unlinked = name end)
  local api, world = mockApi()
  world.mp.active = "Rogue"
  _G.KinshipRP = api
  _G.msp = { my = {}, char = {} }
  printed()
  fire("PLAYER_LOGIN")
  eq(ns.Store.voice().key, home)
  eq(ns.Moments.paused(), true)
  eq(unlinked, "Rogue")
  eq(printed()[1], ns.L("KINSHIP_UNLINKED_CLICK", "Rogue", ns.Client.addonLink("link:Rogue", ns.L.MRP_LINK_LABEL)))
  SlashCmdList.MUMMER("link dismiss")
  eq(ns.Moments.paused(), false)
  ns.Moments.setPaused(true)
  SlashCmdList.MUMMER("link")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Rogue"), home)
  _G.KinshipRP, _G.msp = nil, nil
end)

test("at login with nothing linked anywhere nothing is paused or printed", function()
  local ns = setup()
  eq(ns.Moments.paused(), false)
  eq(#printed(), 0)
end)

test("with MyRolePlay also present Kinship is followed and MyRolePlay switches nothing", function()
  local mrp = { SelectedProfile = "Default", Profiles = { Default = {}, Knight = {} } }
  local ns, w = setup()
  _G.mrpSaved = mrp
  _G.msp.my = { NA = "My Aria", FC = "1" }
  fire("ADDON_LOADED", "MyRolePlay")
  local knight = ns.Store.newVoice("V-Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  advance(3)
  eq(ns.Persona.myName(), "Dame Aria Vale", "Kinship name, not MyRolePlay's")
  eq(ns.Persona.isIC(), true, "Kinship status (ic), not MyRolePlay's FC 1")
  mrp.SelectedProfile = "Knight"
  advance(3)
  eq(ns.Store.voice().key ~= knight.key, true, "a MyRolePlay switch does not select the voice")
  w.world.mp.active = "Knight"
  advance(1)
  eq(ns.Store.voice().key, knight.key, "a Kinship switch does")
  _G.mrpSaved = nil
end)

test("Total RP 3 appearing after Kinship is followed instead within a second", function()
  local ns, w = setup()
  eq(ns.Persona.myName(), "Dame Aria Vale")
  local knight = ns.Store.newVoice("V-Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  _G.TRP3_API = { profile = {
    getPlayerCurrentProfile = function() return { profileName = "Default", player = {
      characteristics = { FN = "Tee", LN = "", MI = {} }, character = { RP = 1 } } } end,
    getProfiles = function() return {} end,
  } }
  advance(2)
  eq(ns.Persona.myName(), "Tee", "Total RP 3 took over")
  w.world.mp.active = "Knight"
  advance(3)
  eq(ns.Store.voice().key ~= knight.key, true, "a Kinship switch no longer selects the voice")
  _G.TRP3_API = nil
end)

test("the unlinked notice is a link in chat that links the profile; Classic clients name /mum link", function()
  local ns, w = setup()
  printed()
  w.world.mp.active = "Rogue"
  advance(1)
  local line = printed()[1]
  local ref = line and line:match("|H(.-)|h")
  eq(ref, "garrmission:mummer:link:Rogue", "a link the game passes to SetItemRef, naming the profile")
  truthy(line:find("/mum link dismiss", 1, true), "dismiss is still named")
  SetItemRef(ref, "[x]", "LeftButton")
  eq(ns.Store.voiceForProfile("Rogue"), ns.Store.voice().key, "linked to the active voice")
  eq(ns.Moments.paused(), false)
  eq(printed()[1], ns.L("SLASH_LINK_DONE", "Rogue", ns.Store.voice().name))
  for _, flavor in ipairs({ "era", "retail" }) do
    MOCK.flavor = flavor
    ns, w = setup()
    printed()
    w.world.mp.active = "Rogue"
    advance(1)
    if flavor == "era" then
      eq(printed()[1], ns.L("KINSHIP_UNLINKED", "Rogue"), flavor .. ": the plain notice")
    end
  end
  MOCK.flavor = "retail"
end)

test("the notice's link does not link a profile Kinship no longer has", function()
  local ns, w = setup()
  printed()
  w.world.mp.active = "Rogue"
  advance(1)
  local ref = printed()[1]:match("|H(.-)|h")
  w.world.mp.list.Rogue = nil
  printed()
  SetItemRef(ref, "[x]", "LeftButton")
  eq(ns.Store.voiceForProfile("Rogue"), nil, "a profile that is gone is not linked")
  eq(ns.Moments.paused(), true)
  eq(printed()[1], ns.L("KINSHIP_LINK_GONE", "Rogue"))
end)

test("/mum ooc and ic set the status in Kinship itself", function()
  local ns, w = setup()
  local seen
  w.api.SetStatus = function(_, status) seen = status end
  SlashCmdList.MUMMER("ooc")
  eq(seen, "ooc")
  SlashCmdList.MUMMER("ic")
  eq(seen, "ic")
end)

test("an outranked Kinship ticker cancels even when the ticker handle is userdata", function()
  local ns = fresh()
  local cancelled = false
  local realEvery = ns.Client.every
  ns.Client.every = function(delay, fn)
    local t = realEvery(delay, fn)
    if newproxy then
      local ud = newproxy(true)
      getmetatable(ud).__index = { Cancel = function() cancelled = true; t:Cancel() end }
      return ud
    end
    local orig = t.Cancel
    t.Cancel = function(self) cancelled = true; return orig(self) end
    return t
  end
  fire("ADDON_LOADED", "Mummer")
  ns.TotalRP3.present = function() return true end
  advance(1)
  eq(cancelled, true)
end)
