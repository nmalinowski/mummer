-- MyRolePlay provider, against mocked mrpSaved and msp globals shaped like MyRolePlay's.
local function setup(opts)
  opts = opts or {}
  local mrp = { SelectedProfile = "Default", Profiles = { Default = {}, Knight = {}, Rogue = {} } }
  local my = { NA = "|cffff8800Aria Vale|r", NT = "|cff00ff00Dame|r of the Vale", FC = "2" }
  local chars = {}
  if not opts.absent then
    MOCK.globals = { mrpSaved = mrp, msp = { my = (not opts.noMy) and my or nil, char = chars } }
  end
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
  return ns, { mrp = mrp, my = my, chars = chars, scene = scene, moment = moment }
end

local function lastOutcome(ns) return ns.Log.entries()[1] and ns.Log.entries()[1].outcome end
local function spoke(ns)
  ns.Moments.fire("t.x", {})
  return lastOutcome(ns)
end
local function target(name)
  WORLD.target = { name = name, sex = 3, class = "ROGUE", classLocal = "Rogue", race = "Elf", raceLocal = "Night Elf", level = 12, guid = "Player-1-0002" }
end

test("the player's own RP name and title come through with colour codes removed", function()
  local ns = setup()
  eq(ns.Persona.myName(), "Aria Vale")
  eq(ns.Persona.myTitle(), "Dame of the Vale")
  eq(ns.Variables.resolve("{player.name}", {}), "Aria Vale")
  eq(ns.Variables.resolve("{player.title}", {}), "Dame of the Vale")
  eq(ns.Persona.myProfile(), "Default")
end)

test("other escape sequences are removed from names, and empty fields read as nil", function()
  local ns, w = setup()
  w.my.NA = "|cnWHITE_FONT_COLOR:Ser|r |Hplayer:x|hBob|h |TInterface\\Icons\\X:0|t||"
  eq(ns.Persona.myName(), "Ser Bob")
  w.my.NA = "|cffff0000|r"
  eq(ns.Persona.myName(), nil)
  w.my.NT = ""
  eq(ns.Persona.myTitle(), nil)
end)

test("a target's RP fields give the name and honorific", function()
  local ns, w = setup()
  target("Vex")
  w.chars["Vex-TestRealm"] = { field = { NA = "|cffffffffLady Vex|r", RA = "Blood Elf", RC = "Duelist", PN = "She/Her" } }
  eq(ns.Variables.resolve("{target.name}", {}), "Lady Vex")
  eq(ns.Variables.resolve("{target.honorific}", {}), "madam")
  eq(ns.Variables.resolve("{target.race}", {}), "Blood Elf")
  eq(ns.Variables.resolve("{target.class}", {}), "Duelist")
  local about = ns.Persona.about("target")
  eq(about.name, "Lady Vex"); eq(about.pronouns, "She/Her")
end)

test("a target with no fields, an NPC and a bad shape fall back to the game name and friend", function()
  local ns, w = setup()
  target("Vex")
  eq(ns.Variables.resolve("{target.name}", {}), "Vex")
  eq(ns.Variables.resolve("{target.honorific}", {}), "friend")
  eq(ns.Persona.about("target"), nil)
  w.chars["Vex-TestRealm"] = { field = "oops" }
  eq(ns.Persona.about("target"), nil)
  w.chars["Vex-TestRealm"] = "oops"
  eq(ns.Persona.about("target"), nil)
  w.chars["Vex-TestRealm"] = { field = { NA = "Lady Vex" } }
  WORLD.target.guid = "Creature-0-1"
  eq(ns.Persona.about("target"), nil)
  eq(ns.Persona.about(nil), nil)
  eq(ns.Persona.about(42), nil)
end)

test("reading a target does not add an entry to msp.char", function()
  local ns, w = setup()
  target("Vex")
  ns.Persona.about("target")
  eq(next(w.chars), nil)
end)

test("status FC 1 silences an icOnly moment as ooc, 2 speaks, the others speak", function()
  local ns, w = setup()
  w.my.FC = "1"
  advance(1)
  eq(spoke(ns), "ooc")
  eq(#sent(), 0)
  for _, code in ipairs({ "2", "3", "4", "" }) do
    w.my.FC = code
    advance(30)
    eq(spoke(ns), "said", "FC " .. code)
    eq(#sent(), 1)
  end
  w.my.FC = nil
  advance(30)
  eq(spoke(ns), "said", "FC nil")
  eq(ns.Persona.isIC(), true)
end)

test("the status maps to ooc and ic for the provider", function()
  local ns, w = setup()
  w.my.FC = "1"; eq(ns.Persona.isIC(), false)
  w.my.FC = "2"; eq(ns.Persona.isIC(), true)
end)

test("/mum ic overrides FC 1 until FC next changes", function()
  local ns, w = setup()
  w.my.FC = "1"
  advance(1)
  SlashCmdList.MUMMER("ic")
  eq(ns.Persona.isIC(), true)
  advance(5)
  eq(ns.Persona.isIC(), true, "no change in FC, override stays")
  w.my.FC = "2"
  advance(1)
  eq(ns.Persona.manual(), nil)
  w.my.FC = "1"
  advance(1)
  eq(ns.Persona.isIC(), false)
end)

test("switching to a linked profile switches voice within a second", function()
  local ns, w = setup()
  local knight = ns.Store.newVoice("Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  local first = ns.Store.voice().key
  w.mrp.SelectedProfile = "Knight"
  advance(1)
  eq(ns.Store.voice().key, knight.key)
  w.mrp.SelectedProfile = "Default"
  advance(1)
  eq(ns.Store.voice().key, knight.key, "an unlinked profile keeps the voice")
  eq(first ~= knight.key, true)
end)

test("an unlinked profile keeps the voice, pauses, tells you once and lets a scene speak", function()
  local ns, w = setup()
  local unlinked
  ns.Bus.on("persona.unlinked", function(name) unlinked = name end)
  printed()
  w.mrp.SelectedProfile = "Rogue"
  advance(1)
  eq(unlinked, "Rogue")
  eq(ns.Moments.paused(), true)
  eq(printed()[1], ns.L("MRP_UNLINKED_CLICK", "Rogue", ns.Client.addonLink("link:Rogue", ns.L.MRP_LINK_LABEL)))
  eq(spoke(ns), "paused")
  eq(#sent(), 0)
  w.mrp.SelectedProfile = "Knight"; advance(1)
  w.mrp.SelectedProfile = "Rogue"; advance(1)
  local notices = 0
  for _, line in ipairs(printed()) do if line:find("Rogue", 1, true) then notices = notices + 1 end end
  eq(notices, 0, "the notice is not repeated for Rogue")
  SlashCmdList.MUMMER("Greeting")
  eq(#sent(), 1)
end)

test("/mum link links the current profile, unpauses and the next switch selects the voice", function()
  local ns, w = setup()
  local home = ns.Store.voice().key
  w.mrp.SelectedProfile = "Rogue"
  advance(1)
  eq(ns.Moments.paused(), true)
  printed()
  SlashCmdList.MUMMER("link")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Rogue"), home)
  eq(spoke(ns), "said")
  local other = ns.Store.newVoice("Other")
  ns.Store.useVoice(other.key)
  w.mrp.SelectedProfile = "Default"; advance(1)
  w.mrp.SelectedProfile = "Rogue"; advance(1)
  eq(ns.Store.voice().key, home)
end)

test("/mum link dismiss unpauses without linking", function()
  local ns, w = setup()
  w.mrp.SelectedProfile = "Rogue"
  advance(1)
  SlashCmdList.MUMMER("link dismiss")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Rogue"), nil)
end)

test("a profile linked to another voice at login switches to it", function()
  MOCK.globals = nil
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  local knight = ns.Store.newVoice("Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  _G.mrpSaved = { SelectedProfile = "Knight", Profiles = { Knight = {} } }
  _G.msp = { my = { FC = "2" }, char = {} }
  eq(ns.Store.voice().key ~= knight.key, true)
  fire("PLAYER_LOGIN")
  eq(ns.Store.voice().key, knight.key)
  _G.mrpSaved, _G.msp = nil, nil
end)

test("MyRolePlay loading after login sets the provider then", function()
  MOCK.globals = nil
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  fire("PLAYER_LOGIN")
  eq(ns.Persona.myName(), nil)
  _G.mrpSaved = { SelectedProfile = "Default", Profiles = { Default = {} } }
  _G.msp = { my = { NA = "Late", FC = "2" }, char = {} }
  fire("ADDON_LOADED", "MyRolePlay")
  eq(ns.Persona.myName(), "Late")
  _G.mrpSaved, _G.msp = nil, nil
end)

test("without MyRolePlay, or with msp.my missing, nothing errors and no provider is set", function()
  local ns = setup({ absent = true })
  advance(3)
  eq(ns.Persona.myName(), nil); eq(ns.Persona.myProfile(), nil); eq(ns.Persona.isIC(), true)
  MOCK.reset()
  local ns2 = setup({ noMy = true })
  advance(3)
  eq(ns2.Persona.myName(), nil); eq(ns2.Persona.myProfile(), nil)
  eq(ns2.Log.entries()[1], nil)
end)

test("half-built MyRolePlay tables read as no data", function()
  local ns, w = setup()
  w.mrp.Profiles = "oops"
  w.my.NA = 42
  eq(ns.Persona.myName(), nil)
  w.mrp.SelectedProfile = 7
  eq(ns.Persona.myProfile(), nil)
  advance(3)
  _G.msp.char = nil
  target("Vex")
  eq(ns.Persona.about("target"), nil)
  _G.msp = "gone"
  advance(3)
  eq(ns.Persona.myName(), nil)
end)

test("profiles lists the profile names sorted", function()
  local ns, w = setup()
  eq(ns.MyRolePlay.profiles()[1], "Default")
  eq(table.concat(ns.MyRolePlay.profiles(), ","), "Default,Knight,Rogue")
  w.mrp.Profiles = nil
  eq(#ns.MyRolePlay.profiles(), 0)
end)

test("at login an unlinked profile pauses once something is linked, like a switch", function()
  MOCK.globals = nil
  local ns = fresh()
  fire("ADDON_LOADED", "Mummer")
  local home = ns.Store.voice().key
  ns.Store.linkProfile(home, "Knight")
  local unlinked
  ns.Bus.on("persona.unlinked", function(name) unlinked = name end)
  _G.mrpSaved = { SelectedProfile = "Rogue", Profiles = { Rogue = {}, Knight = {} } }
  _G.msp = { my = { FC = "2" }, char = {} }
  printed()
  fire("PLAYER_LOGIN")
  eq(ns.Store.voice().key, home)
  eq(ns.Moments.paused(), true)
  eq(unlinked, "Rogue")
  eq(printed()[1], ns.L("MRP_UNLINKED_CLICK", "Rogue", ns.Client.addonLink("link:Rogue", ns.L.MRP_LINK_LABEL)))
  SlashCmdList.MUMMER("link dismiss")
  eq(ns.Moments.paused(), false)
  ns.Moments.setPaused(true)
  SlashCmdList.MUMMER("link")
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voiceForProfile("Rogue"), home)
  _G.mrpSaved, _G.msp = nil, nil
end)

test("at login with nothing linked anywhere nothing is paused or printed", function()
  local ns = setup()
  eq(ns.Moments.paused(), false)
  eq(#printed(), 0)
end)

test("switching from an unlinked paused profile to a linked one unpauses and selects its voice", function()
  local ns, w = setup()
  local knight = ns.Store.newVoice("Knight")
  ns.Store.linkProfile(knight.key, "Knight")
  w.mrp.SelectedProfile = "Rogue"; advance(1)
  eq(ns.Moments.paused(), true)
  w.mrp.SelectedProfile = "Knight"; advance(1)
  eq(ns.Moments.paused(), false)
  eq(ns.Store.voice().key, knight.key)
end)

test("a target on another realm with spaces in its name is found under the MSP key", function()
  local ns, w = setup()
  target("Vex")
  local realUnitName = UnitName
  _G.UnitName = function(u) if u == "target" then return "Vex", "Burning Blade-Two" end return realUnitName(u) end
  w.chars["Vex-BurningBladeTwo"] = { field = { NA = "Lady Vex" } }
  eq(ns.Persona.about("target").name, "Lady Vex")
  _G.UnitName = realUnitName
end)

test("|n becomes a space and |K...|k is removed from names", function()
  local ns, w = setup()
  w.my.NA = "Ser|nBob"
  eq(ns.Persona.myName(), "Ser Bob")
  w.my.NA = "|Kq1|kHidden Ser"
  eq(ns.Persona.myName(), "Hidden Ser")
end)

test("a hostile profile field is cut and cleaned in linear time, and asked about once per resolve", function()
  local ns, w = setup()
  target("Vex")
  w.chars["Vex-TestRealm"] = { field = { NA = string.rep("|K", 8000), RA = string.rep("|T", 8000) .. "x", PN = "she/her" } }
  local started = os.clock()
  local about = ns.Persona.about("target")
  truthy(os.clock() - started < 5, "finishes quickly")
  truthy(#about.name <= 300, "cut before cleaning")
  local asked, real = 0, ns.Persona.about
  ns.Persona.about = function(unit) asked = asked + 1 return real(unit) end
  ns.Variables.resolve("{target.name} {target.race} {target.class} {target.they} {target.honorific}", {})
  eq(asked, 1, "one provider read per unit per resolve")
  ns.Variables.resolve("{target.they}", {})
  eq(asked, 2, "a new resolve reads again")
end)

test("the unlinked notice is a link in chat that links the profile; Classic clients name /mum link", function()
  local ns, w = setup()
  printed()
  w.mrp.SelectedProfile = "Rogue"
  advance(1)
  local line = printed()[1]
  local ref = line and line:match("|H(.-)|h")
  eq(ref, "garrmission:mummer:link:Rogue", "a link the game passes to SetItemRef, naming the profile")
  truthy(line:find("/mum link dismiss", 1, true), "dismiss is still named")
  SetItemRef("garrmission:12", "[Mission]", "LeftButton")
  eq(#printed(), 0, "another link passes by")
  eq(ns.Moments.paused(), true)
  SetItemRef(ref, "[x]", "RightButton")
  eq(ns.Store.voiceForProfile("Rogue"), nil, "a right click does nothing")
  eq(#printed(), 0)
  SetItemRef(ref, "[x]", "LeftButton")
  eq(ns.Store.voiceForProfile("Rogue"), ns.Store.voice().key, "linked to the active voice")
  eq(ns.Moments.paused(), false)
  eq(printed()[1], ns.L("SLASH_LINK_DONE", "Rogue", ns.Store.voice().name))
  for _, flavor in ipairs({ "era", "tbc", "wrath", "mop" }) do
    MOCK.flavor = flavor
    ns, w = setup()
    printed()
    w.mrp.SelectedProfile = "Rogue"
    advance(1)
    eq(printed()[1], ns.L("MRP_UNLINKED", "Rogue"), flavor .. ": the plain notice")
  end
  MOCK.flavor = "retail"
  MOCK.missingApis = { hooksecurefunc = true }
  ns, w = setup()
  printed()
  w.mrp.SelectedProfile = "Rogue"
  advance(1)
  eq(printed()[1], ns.L("MRP_UNLINKED", "Rogue"), "no hooksecurefunc: the plain notice")
end)

test("the notice's link links the profile it named, even after another was chosen, and not once it is gone", function()
  local ns, w = setup()
  w.mrp.Profiles["Ser: |cffRed|r"] = {}
  printed()
  w.mrp.SelectedProfile = "Ser: |cffRed|r"
  advance(1)
  local ref = printed()[1]:match("|H(.-)|h")
  truthy(ref and not ref:find("|", 1, true) and select(2, ref:gsub(":", "")) == 3, "the name is carried safely")
  w.mrp.SelectedProfile = "Rogue"
  advance(1)
  local rogue = printed()[1]:match("|H(.-)|h")
  w.mrp.SelectedProfile = "Knight"
  advance(1)
  printed()
  SetItemRef(ref, "[x]", "LeftButton")
  eq(ns.Store.voiceForProfile("Ser: |cffRed|r"), ns.Store.voice().key, "the named profile is linked")
  eq(ns.Store.voiceForProfile("Knight"), nil, "not the one chosen now")
  eq(ns.Moments.paused(), true, "Knight is still unlinked, so moments stay paused")
  eq(printed()[1], ns.L("SLASH_LINK_DONE", "Ser: |cffRed|r", ns.Store.voice().name))
  w.mrp.Profiles.Rogue = nil
  SetItemRef(rogue, "[x]", "LeftButton")
  eq(ns.Store.voiceForProfile("Rogue"), nil, "a profile that is gone is not linked")
  eq(printed()[1], ns.L("MRP_LINK_GONE", "Rogue"))
end)

test("a target whose name or kind the client hides has no RP fields, and nothing errors", function()
  local ns, w = setup()
  target("Vex")
  w.chars["Vex-TestRealm"] = { field = { NA = "Lady Vex" } }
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

test("/mum ooc and ic set the FC field in MyRolePlay itself", function()
  local ns, w = setup()
  SlashCmdList.MUMMER("ooc")
  eq(w.my.FC, "1", "live MSP field out of character")
  eq(w.mrp.Profiles.Default.FC, "1", "selected profile saved out of character")
  SlashCmdList.MUMMER("ic")
  eq(w.my.FC, "2")
  eq(w.mrp.Profiles.Default.FC, "2")
end)

test("a scene's Currently text is written to the MSP CU field and republished", function()
  local ns, w = setup()
  local updated = 0
  _G.msp.Update = function() updated = updated + 1 end
  local scene = ns.Store.addScene("On watch")
  ns.Store.addLine(scene.id, "All quiet.")
  ns.Store.updateScene(scene.id, { currently = "Keeping watch by the gate" })
  ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true })
  eq(w.my.CU, "Keeping watch by the gate")
  eq(w.mrp.Profiles.Default.CU, "Keeping watch by the gate")
  eq(updated, 1)
  ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true })
  eq(updated, 1, "a Currently the profile already says is not published again")
  w.my.CU = "Fishing"   -- the player wrote their own in MyRolePlay
  ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true })
  eq(w.my.CU, "Keeping watch by the gate")
  eq(updated, 2)
end)
