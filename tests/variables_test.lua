local function setup()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  WORLD.target = { name = "Bob", sex = 3, class = "MAGE", classLocal = "Mage", race = "Elf", raceLocal = "Night Elf", level = 12, guid = "Player-1-0002" }
  WORLD.mouseover = { name = "Mousey", guid = "Player-1-0003" }
  return ns, ns.Variables, ns.Persona
end

local function resolve(V, text, ctx) return V.resolve(text, ctx) end

test("each key resolves from the world", function()
  local ns, V = setup()
  WORLD.subzone = "Goldshire"
  WORLD.hour = 9
  ns.Store.char().steps = 1234.9
  local ctx = { spellName = "Fireball" }
  eq(resolve(V, "{player.name}", ctx), "Tester")
  eq(resolve(V, "{player.title}", ctx), "")
  eq(resolve(V, "{player.gameName}", ctx), "Tester")
  eq(resolve(V, "{player.class}", ctx), "Warrior")
  eq(resolve(V, "{player.race}", ctx), "Human")
  eq(resolve(V, "{player.level}", ctx), "60")
  eq(resolve(V, "{player.level}", { level = 61 }), "61", "the level a level-up carries wins over a lagging UnitLevel")
  eq(resolve(V, "{player.guild}", ctx), "The Order")
  eq(resolve(V, "{player.health}", ctx), "27%")
  eq(resolve(V, "{target.name}", ctx), "Bob")
  eq(resolve(V, "{target.gameName}", ctx), "Bob")
  eq(resolve(V, "{target.class}", ctx), "Mage")
  eq(resolve(V, "{target.race}", ctx), "Night Elf")
  eq(resolve(V, "{target.they} {target.them} {target.their}", ctx), "they them their")
  eq(resolve(V, "{target.honorific}", ctx), "friend")
  eq(resolve(V, "{mouseover.name}", ctx), "Mousey")
  eq(resolve(V, "{zone}", ctx), "Elwynn Forest")
  eq(resolve(V, "{subzone}", ctx), "Goldshire")
  eq(resolve(V, "{time}", ctx), "morning")
  eq(resolve(V, "{spell}", ctx), "Fireball")
  eq(resolve(V, "{steps}", ctx), "1234")
end)

test("fallbacks: no guild, no subzone, no spell, no steps, no mouseover", function()
  local _, V = setup()
  WORLD.player.guild = nil
  WORLD.mouseover = nil
  eq(resolve(V, "[{player.guild}]"), "[]")
  eq(resolve(V, "{subzone}"), "Elwynn Forest")
  eq(resolve(V, "[{spell}]"), "[]")
  eq(resolve(V, "{steps}"), "0")
  eq(resolve(V, "[{mouseover.name}]"), "[]")
end)

test("time of day buckets", function()
  local _, V = setup()
  local cases = { [5] = "morning", [11] = "morning", [12] = "afternoon", [16] = "afternoon",
                  [17] = "evening", [20] = "evening", [21] = "night", [0] = "night", [4] = "night" }
  for hour, want in pairs(cases) do
    WORLD.hour = hour
    eq(resolve(V, "{time}"), want, "hour " .. hour)
  end
end)

test("health is blank when the client hides it and shown otherwise", function()
  local _, V = setup()
  WORLD.combat = true
  eq(resolve(V, "[{player.health}]"), "[]")
  WORLD.combat = false
  eq(resolve(V, "[{player.health}]"), "[27%]")
  MOCK.flavor = "era"
  local _, V2 = setup()
  WORLD.combat = true
  eq(resolve(V2, "[{player.health}]"), "[27%]")
end)

test("the provider's name wins for the player and the target", function()
  local _, V, Persona = setup()
  Persona.setProvider({
    myName = function() return "Aria the Bold" end,
    myTitle = function() return "Captain" end,
    about = function() return { name = "Sir Bob", race = "Elf", class = "Ranger", pronouns = "he/him" } end,
  })
  eq(resolve(V, "{player.name} {player.title}"), "Aria the Bold Captain")
  eq(resolve(V, "{target.name} {target.race} {target.class}"), "Sir Bob Elf Ranger")
  eq(resolve(V, "{target.they} {target.them} {target.their} {target.honorific}"), "he him his sir")
  eq(resolve(V, "{target.gameName}"), "Bob")
end)

test("target name prefers ctx.targetName over the unit and then the voice fallback", function()
  local _, V = setup()
  eq(resolve(V, "{target.name}", { targetName = "Cast Target" }), "Cast Target")
  WORLD.target = nil
  eq(resolve(V, "{target.name}"), "friend")
  eq(resolve(V, "[{target.class}] [{target.race}] [{target.gameName}]"), "[] [] []")
end)

test("a target with no provider data and a female model stays neutral", function()
  local _, V = setup()
  WORLD.target.sex = 3
  eq(resolve(V, "{target.honorific} {target.they} {target.them} {target.their}"), "friend they them their")
end)

test("the voice's own fallbacks are used", function()
  local ns, V = setup()
  ns.Store.voice().fallbackTarget = "stranger"
  ns.Store.voice().neutralHonorific = "traveller"
  WORLD.target = nil
  eq(resolve(V, "{target.name}/{target.honorific}"), "stranger/traveller")
end)

test("a throwing provider does not break the line", function()
  local _, V, Persona = setup()
  Persona.setProvider({ about = function() error("boom") end, myName = function() error("boom") end })
  eq(resolve(V, "Hi {target.name}, I am {player.name} in {zone}"), "Hi Bob, I am Tester in Elwynn Forest")
  eq(#printed(), 0)
end)

test("a failing variable blanks only itself", function()
  local _, V = setup()
  GetRealZoneText = function() error("boom") end
  eq(resolve(V, "a {zone} b {player.name}"), "a b Tester")
end)

test("unknown variables are left as typed and marked unknown", function()
  local _, V = setup()
  eq(resolve(V, "hi {nope}!"), "hi {nope}!")
  local t = V.tokens("hi {nope} {zone}.")
  eq(#t, 5)
  eq(t[1].text, "hi ")
  eq(t[2].var, "nope"); eq(t[2].known, false)
  eq(t[3].text, " ")
  eq(t[4].var, "zone"); eq(t[4].known, true)
  eq(t[5].text, ".")
  eq(#V.tokens(""), 0)
end)

test("every listed variable has a label, a group and is known", function()
  local _, V = setup()
  local list = V.list()
  eq(#list, 45)   -- 40 before the RP expansion pack; +item.name, item.quality, presence.count, presence.state, gesture
  for _, v in ipairs(list) do
    truthy(not v.label:find("^VAR_"), "label for " .. v.key)
    truthy(not v.group:find("^VARGROUP_"), "group for " .. v.key)
    eq(V.tokens("{" .. v.key .. "}")[1].known, true)
  end
  eq(list[1].key, "player.name")
end)

test("a long line is cut to 255 bytes on a character boundary", function()
  local _, V = setup()
  local long = string.rep("a", 254) .. "\195\169\195\169\195\169" .. string.rep("b", 100)
  eq(#resolve(V, long), 254)
  eq(#resolve(V, string.rep("x", 400)), 255)
  local cut = resolve(V, string.rep("\195\169", 200))
  truthy(#cut <= 255); eq(#cut % 2, 0)
end)

test("newlines and runs of spaces are tidied, escapes removed and a lone pipe sent as a literal one", function()
  local _, V = setup()
  eq(resolve(V, "a\nb"), "a b")
  eq(resolve(V, "  a \r\n  b   c  "), "a b c")
  eq(resolve(V, "x||y |cffff0000z"), "x||y z", "an escaped pipe stays, a color code goes")
  eq(resolve(V, "this | that"), "this || that")
  eq(resolve(V, "|cffff0000red|r and |cnPURE_RED_COLOR:red|r"), "red and red")
  eq(resolve(V, "a |Hitem:19019::::|h[Thunderfury]|h b"), "a [Thunderfury] b")
  eq(resolve(V, "|TInterface\\Icons\\x:0|tdone"), "done")
  eq(resolve(V, "|Kq123|k and |A:atlas:0:0|a"), "and")
  eq(resolve(V, "one|ntwo"), "one two")
  eq(resolve(V, "|T no closer |"), "||T no closer ||", "an unclosed opener is a lone pipe")
  eq(resolve(V, "|"), "||")
  local cut = resolve(V, string.rep("a", 254) .. "|")
  eq(cut, string.rep("a", 254), "a pair split by the cut is dropped, never left as a lone pipe")
end)

test("escape stripping does not backtrack on hostile text", function()
  local ns, V = setup()
  local started = os.clock()
  for _, piece in ipairs({ "|K", "|T", "|H", "|A", "|c", "|cn", "|" }) do
    ns.Schema.stripEscapes(string.rep(piece, 8000), "double")
    ns.Schema.stripEscapes(string.rep(piece, 8000), "drop")
  end
  resolve(V, string.rep("|T", 8000))
  truthy(os.clock() - started < 5, "finishes quickly")
  eq(ns.Schema.stripEscapes(string.rep("|K", 8000), "drop"), string.rep("K", 8000))
end)

test("a realm-qualified sender is spoken without the realm", function()
  local _, V = setup()
  WORLD.target = nil
  eq(resolve(V, "{target.name}", { targetName = "Carol-Azjol-Nerub" }), "Carol")
  eq(resolve(V, "{target.name}", { targetName = "Carol-Silvermoon" }), "Carol")
end)

test("a cast target by name reads class, race and pronouns only from a matching target", function()
  local _, V, Persona = setup()
  Persona.setProvider({ about = function() return { race = "Elf", class = "Ranger", pronouns = "she/her" } end })
  local ctx = { targetName = "Bob-TestRealm" }
  eq(resolve(V, "{target.class} {target.race} {target.they} {target.honorific}", ctx), "Ranger Elf she madam")
  ctx = { targetName = "Carol" }
  eq(resolve(V, "[{target.class}] [{target.race}] {target.they} {target.honorific} {target.name}", ctx),
    "[] [] they friend Carol")
  WORLD.target = nil
  eq(resolve(V, "[{target.class}] {target.honorific}", { targetName = "Bob" }), "[] friend")
end)

test("a unit token that has moved on from the named person is not read: their name is", function()
  local _, V, Persona = setup()
  -- The provider answers for the player's own character only, as an RP addon's own profile would.
  Persona.setProvider({ about = function(unit)
    if UnitIsUnit(unit, "player") then return { name = "Vuzaji Soulowed", class = "Shadow Hunter" } end
  end })
  WORLD.mouseover = WORLD.player   -- the mouse was on Bob when Bob emoted; now it is on me
  local ctx = { targetName = "Bob", targetUnit = "mouseover" }
  eq(resolve(V, "{target.name}", ctx), "Bob")
  eq(resolve(V, "[{target.class}] [{target.gameName}]", ctx), "[Mage] [Bob]", "Bob is still the target: read from there")
  WORLD.target = WORLD.player
  eq(resolve(V, "{target.name} [{target.class}] [{target.gameName}]", ctx), "Bob [] []", "nobody in view is Bob")
  ctx = { targetName = "Bob", targetUnit = "target" }
  eq(resolve(V, "{target.name}", ctx), "Bob", "a target that changed to me since")
  WORLD.target = { name = "Bob", classLocal = "Mage", guid = "Player-1-0002" }
  eq(resolve(V, "{target.name} {target.class}", ctx), "Bob Mage", "a token still on the person is read as before")
end)

test("a moment about someone the client cannot name reads nobody's details, not the current target's", function()
  local _, V, Persona = setup()
  Persona.setProvider({ about = function(unit)
    if UnitIsUnit(unit, "player") then return { name = "Vuzaji Soulowed", pronouns = "he/him" } end
  end })
  local ctx = { buffName = "Power Word: Fortitude", targetUnknown = true }
  WORLD.target = WORLD.player
  eq(resolve(V, "{target.name}, {target.honorific}. [{target.gameName}] [{target.class}]", ctx), "friend, friend. [] []")
  WORLD.target = { name = "Carol", classLocal = "Priest", guid = "Player-1-0003" }
  eq(resolve(V, "{target.name} [{target.class}]", ctx), "friend []", "nor whoever else is targeted")
  eq(resolve(V, "{target.name}", {}), "Carol", "a line with no moment still reads the current target")
end)

-- Capitals, the player's own pronouns, and the meeting before -------------------------------------

test("a capital first letter gives a capital first letter: {Target.they} starts a sentence", function()
  local ns, V, P = setup()
  P.setProvider({ about = function(unit) if unit == "target" then return { pronouns = "she/her" } end end })
  eq(resolve(V, "{Target.they} smiles. {target.they} waves.", { targetUnit = "target" }), "She smiles. she waves.")
  eq(resolve(V, "{Zone} at last.", {}), "Elwynn Forest at last.")
  eq(resolve(V, "{Nope}", {}), "{Nope}", "an unknown key is left as typed")
end)

test("{player.they}, {player.them} and {player.their} read my own profile's pronouns", function()
  local ns, V, P = setup()
  eq(resolve(V, "{player.they} {player.them} {player.their}", {}), "they them their", "none set")
  P.setProvider({ about = function(unit) if unit == "player" then return { pronouns = "he/him" } end end })
  eq(resolve(V, "{player.they} {player.them} {player.their}", {}), "he him his")
end)

test("{memory.lastSeen} and {memory.ago} in a meeting line speak of the meeting before it", function()
  local ns, V = setup()
  local memory = ns.Store.char().memory
  local day = 86400
  local key = "Bob-" .. GetNormalizedRealmName()
  memory[key] = { name = "Bob", count = 3, last = time() }   -- just counted for this meeting
  local before = time() - 3 * day
  local ctx = { targetName = "Bob", metBefore = true, lastSeen = before }
  eq(resolve(V, "{memory.lastSeen}", ctx), date("%d %b %Y", before))
  eq(resolve(V, "{memory.ago}", ctx), "3 days ago")
  eq(resolve(V, "{memory.ago}", { targetName = "Bob", metBefore = false }), "", "a first meeting has no last time")
  eq(resolve(V, "{memory.ago}", { targetName = "Bob" }), "today", "outside a meeting: the latest meeting")
  memory[key].last = time() - day - 60
  eq(resolve(V, "{memory.ago}", { targetName = "Bob" }), "yesterday")
end)

test("a meeting again carries when we met before it", function()
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Aria-TestRealm")
  local scene = ns.Store.addScene("Again")
  ns.Store.addLine(scene.id, "Last time was {memory.ago}.")
  local m = ns.Store.addMoment("social.meetAgain", scene.id)
  ns.Store.updateMoment(m.id, { chance = 100, cooldown = 0 })
  ns.random = function() return 1 end
  ns.Pacing.set("custom")
  fire("PLAYER_ENTERING_WORLD", false, false); advance(6)
  ns.Store.char().memory["Vex-TestRealm"] = { name = "Vex", count = 1, last = time() - 2 * 86400 }
  WORLD.target = { name = "Vex", guid = "Player-1-0009" }
  fire("CHAT_MSG_TEXT_EMOTE", "Vex waves at you.", "Vex")
  local said = sent()
  eq(#said, 1); eq(said[1].text, "Last time was 2 days ago.")
  WORLD.target = nil
end)

test("Variables.tokens and Chips.display recognize capitalized variables", function()
  local ns = fresh()
  local tokens = ns.Variables.tokens("{Target.they} entered {Zone}.")
  eq(tokens[1].known, true); eq(tokens[1].key, "target.they")
  eq(tokens[3].known, true); eq(tokens[3].key, "zone")
  local shown = ns.Chips.display("{Target.they}")
  truthy(shown:find(ns.L["VAR_target.they"], 1, true), shown)
end)
