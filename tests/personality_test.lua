-- Personality presets: the sets, matching RP profile traits to a personality, and installing,
-- swapping and removing a voice's personality scenes.
local function load(globals)
  MOCK.globals = globals or {}
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  return ns, ns.Store, ns.Personality
end

local function named(Store, prefix)
  local out = {}
  for _, s in ipairs(Store.voice().scenes) do
    if s.name:sub(1, #prefix) == prefix then out[#out + 1] = s end
  end
  return out
end

test("every personality has a label, a blurb, weights and five lines for each of its six scenes", function()
  local ns, _, P = load()
  local data = ns.Data.Personalities.enUS
  eq(#P.list(), 12)
  eq(#data.scenes, 6)
  local vars = {}
  for _, v in ipairs(ns.Variables.list()) do vars[v.key] = true end
  for _, key in ipairs(P.list()) do
    local set = data.sets[key]
    truthy(set.label and set.blurb and set.weights, key)
    for _, def in ipairs(data.scenes) do
      eq(#set[def.kind], 5, key .. " " .. def.kind)
      for _, text in ipairs(set[def.kind]) do
        truthy(#text <= 255, key)
        truthy(not text:find("|", 1, true), key)
        -- only variables that exist
        for var in text:gmatch("{([%w%.]+)}") do truthy(vars[var], key .. " {" .. var .. "}") end
      end
    end
  end
end)

test("choosing a personality gives the voice six scenes with their moments", function()
  local _, Store, P = load()
  local before, moments = #Store.voice().scenes, #Store.voice().moments
  P.choose("noble")
  local scenes = named(Store, "Noble: ")
  eq(#scenes, 6)
  eq(#Store.voice().scenes, before + 6)
  eq(#Store.voice().moments, moments + 6)
  for _, s in ipairs(scenes) do eq(s.premade, "personality"); eq(#s.lines, 5) end
  local greet
  for _, s in ipairs(scenes) do if s.name == "Noble: Greeting" then greet = s end end
  local m = Store.momentsFor(greet.id)[1]
  eq(m.type, "target.npc"); eq(m.filters.kind, "friendly")
  eq(Store.voice().personality, "noble")
end)

test("another personality swaps the untouched scenes and keeps an edited one", function()
  local _, Store, P = load()
  P.choose("noble")
  local cry = named(Store, "Noble: Battle cry")[1]
  local m = Store.momentsFor(cry.id)[1]
  Store.updateMoment(m.id, { chance = 80 })
  P.choose("brute")
  eq(#named(Store, "Brute: "), 6)
  local left = named(Store, "Noble: ")
  eq(#left, 1)
  eq(left[1].name, "Noble: Battle cry")
  eq(left[1].premade, nil)
  P.choose(nil)
  eq(#named(Store, "Brute: "), 0)
  eq(#named(Store, "Noble: "), 1)
  eq(Store.voice().personality, "none")
end)

test("choosing the same personality again changes nothing", function()
  local _, Store, P = load()
  P.choose("mystic")
  local ids = {}
  for _, s in ipairs(named(Store, "Mystic: ")) do ids[#ids + 1] = s.id end
  P.choose("mystic")
  local again = named(Store, "Mystic: ")
  eq(#again, 6)
  for i, s in ipairs(again) do eq(s.id, ids[i]) end
end)

test("a personality's scenes the player deleted, renamed or edited are never put back", function()
  local _, Store, P = load()
  P.choose("noble")
  local moments = #Store.voice().moments
  Store.deleteScene(named(Store, "Noble: Idle")[1].id)
  Store.updateScene(named(Store, "Noble: Greeting")[1].id, { name = "My hello" })
  for _, s in ipairs(named(Store, "Noble: ")) do Store.updateScene(s.id, { cooldown = 5 }) end
  P.apply()
  Store.updateVoice(Store.voice().key, { dialect = "troll" })   -- any voice change applies again
  eq(#named(Store, "Noble: "), 4, "neither the deleted nor the renamed scene comes back")
  eq(#named(Store, "My hello"), 1)
  local greetings = 0
  for _, m in ipairs(Store.voice().moments) do if m.type == "target.npc" then greetings = greetings + 1 end end
  eq(greetings, 1, "the greeting moment is not added twice")
  truthy(#Store.voice().moments <= moments, "no moment is added")
  eq(Store.voice().personalityInstalled, "noble", "the voice remembers what it installed")
  P.choose("brute")
  eq(#named(Store, "Brute: "), 6, "another personality still installs")
  eq(Store.voice().personalityInstalled, "brute")
  P.choose(nil)
  eq(Store.voice().personalityInstalled, nil, "none installed once removed")
end)

test("the installed personality is repaired, and read from the scenes for older saved data", function()
  local ns, Store, P = load()
  P.choose("noble")
  local voice = Store.voice()
  local db = { voices = { v = { personality = "noble", personalityInstalled = "nonsense", scenes = voice.scenes } }, chars = {}, settings = {} }
  ns.Schema.repair(db, {})
  eq(db.voices.v.personalityInstalled, "noble", "an unknown key is read again from the untouched scenes")
  local older = { voices = { v = { personality = "noble", scenes = voice.scenes } }, chars = {}, settings = {} }
  ns.Schema.repair(older, {})
  eq(older.voices.v.personalityInstalled, "noble", "a voice saved before the field is migrated")
  local plain = { voices = { v = { personality = "noble", personalityInstalled = 5, scenes = {} } }, chars = {}, settings = {} }
  ns.Schema.repair(plain, {})
  eq(plain.voices.v.personalityInstalled, nil, "nothing installed: no key")
  local copy = Store.duplicateVoice(voice.key, "Copy")
  eq(copy.personalityInstalled, "noble", "a copied voice keeps it with its copied scenes")
end)

test("traits are matched to the personality they lean to most, by id or by name either way round", function()
  local _, _, P = load()
  -- Gentle, Forgiving, Altruistic: the healer
  eq(P.match({ { id = 6, value = 1 }, { id = 3, value = 0.9 }, { id = 4, value = 1 } }), "healer")
  -- the same pairs written as custom names, one of them reversed
  eq(P.match({ { left = "Gentle", right = "Brutal", value = 1 }, { left = "Vindictive", right = "Forgiving", value = 0.1 },
    { left = "altruistic", right = "selfish", value = 0.95 } }), "healer")
  -- Brutal, Impulsive, Vindictive: the brute
  eq(P.match({ { id = 6, value = 0 }, { id = 9, value = 0 }, { id = 3, value = 0.1 } }), "brute")
  -- all at the middle: no personality
  eq(P.match({ { id = 1, value = 0.5 }, { id = 6, value = 0.5 } }), nil)
  -- traits that are none of the pairs
  eq(P.match({ { left = "Loud", right = "Quiet", value = 1 } }), nil)
  eq(P.match(nil), nil)
end)

test("the MSP PS field is read by id and by custom names", function()
  local _, _, P = load()
  local traits = P.parseMSP('[trait value="0.85" id="6"]\n[trait value="0.20" left-name="Selfish" left-icon="x" right-name="Altruistic" right-icon="y"]')
  eq(#traits, 2)
  eq(traits[1].id, 6); eq(traits[1].value, 0.85)
  eq(traits[2].left, "Selfish"); eq(traits[2].right, "Altruistic"); eq(traits[2].value, 0.2)
  eq(#P.parseMSP(nil), 0)
end)

test("with the RP profile on, its traits choose the personality and the pick is the fallback", function()
  local ns, Store, P = load()
  local traits = nil
  ns.Persona.setProvider({ myTraits = function() return traits end })
  P.choose("scholar")
  P.useProfile(true)
  eq(#named(Store, "Scholar: "), 6)       -- no traits yet: the pick
  traits = { { id = 6, value = 0 }, { id = 9, value = 0 }, { id = 3, value = 0 } }
  ns.Bus.emit("persona.profileChanged", "Default")
  eq(#named(Store, "Scholar: "), 0)
  eq(#named(Store, "Brute: "), 6)
  local key, from = P.effective()
  eq(key, "brute"); eq(from, "profile")
  P.useProfile(false)
  eq(#named(Store, "Scholar: "), 6)
  eq(#named(Store, "Brute: "), 0)
end)

test("Total RP 3's traits are read from the current profile", function()
  local chars = { PS = { { ID = 6, V2 = 20 }, { LT = "Loud", RT = "Quiet", V2 = 5 }, { ID = 9 } } }
  local profile = { profileName = "Default", player = { characteristics = chars, character = { RP = 1 }, misc = { PE = {} }, about = {} } }
  local api = {
    profile = {
      getPlayerCurrentProfile = function() return profile end,
      getPlayerCurrentProfileID = function() return "id" end,
      getProfiles = function() return { id = profile } end,
    },
    register = { getUnitID = function() return nil end, isUnitIDKnown = function() return false end,
      hasProfile = function() return false end },
  }
  local ns = load({ TRP3_API = api })
  fire("ADDON_LOADED", "Mummer"); fire("PLAYER_LOGIN")
  local traits = ns.Persona.myTraits()
  eq(#traits, 3)
  eq(traits[1].id, 6); eq(traits[1].value, 1)
  eq(traits[2].left, "Loud"); eq(traits[2].value, 0.25)
  eq(traits[3].value, 0.5)
end)

test("Kinship's traits are read from its profile", function()
  local main = { rpName = "Aria", status = "ic", traits = { { left = "Gentle", right = "Brutal", value = 18 } } }
  local api = {
    MyProfiles = function() return { active = "Main", list = { Main = main } } end,
    Profile = function() return main end,
    ProfileNames = function() return { "Main" } end,
  }
  local ns = load({ KinshipRP = api, msp = { my = {}, char = {} } })
  fire("ADDON_LOADED", "Mummer"); fire("PLAYER_LOGIN")
  local traits = ns.Persona.myTraits()
  eq(#traits, 1)
  eq(traits[1].left, "Gentle"); eq(traits[1].value, 0.9)
end)

test("MyRolePlay's traits are read from its PS field", function()
  local mrp = { SelectedProfile = "Default", Profiles = { Default = {} } }
  local my = { NA = "Aria", FC = "2", PS = '[trait value="0.10" id="11"]' }
  local ns = load({ mrpSaved = mrp, msp = { my = my, char = {} } })
  fire("ADDON_LOADED", "Mummer"); fire("PLAYER_LOGIN")
  local traits = ns.Persona.myTraits()
  eq(#traits, 1)
  eq(traits[1].id, 11); eq(traits[1].value, 0.1)
end)

test("the personality is kept with the voice: copied, exported and repaired", function()
  local ns, Store, P = load()
  P.choose("stoic")
  P.useProfile(true)
  local copy = Store.duplicateVoice(Store.voice().key, "Copy")
  eq(copy.personality, "stoic"); eq(copy.personalityFromProfile, true)
  local raw = { personality = "nonsense", personalityFromProfile = "yes" }
  local db = { voices = { v = raw }, chars = {}, settings = {} }
  ns.Schema.repair(db, {})
  eq(raw.personality, "none"); eq(raw.personalityFromProfile, false)
  local text = ns.Pack.exportVoice(Store.voice().key)
  local decoded = ns.Pack.decode(text)
  eq(decoded.personality, "stoic")
end)

test("/mum personality lists, sets and turns off", function()
  local ns, Store = load()
  ns.Slash.handle("personality")
  truthy(table.concat(printed(), "\n"):find("Personalities: noble", 1, true))
  ns.Slash.handle("personality Reveler")
  eq(Store.voice().personality, "reveler")
  eq(#named(Store, "Reveler: "), 6)
  ns.Slash.handle("personality nobody")
  truthy(table.concat(printed(), "\n"):find('no personality called "nobody"', 1, true))
  ns.Slash.handle("personality off")
  eq(#named(Store, "Reveler: "), 0)
  eq(Store.voice().personality, "none")
end)
