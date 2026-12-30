local function deepeq(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for k, v in pairs(a) do if not deepeq(v, b[k]) then return false end end
  for k in pairs(b) do if a[k] == nil then return false end end
  return true
end

local function emptyPage() return { false, false, false, false, false, false, false, false } end

local function validDb()
  return {
    version = 5,
    voices = { v1 = {
      key = "v1", name = "Aria", fallbackTarget = "friend", neutralHonorific = "friend",
      dialect = "none", dialectCustom = "", dialectCustomName = "", dialectAccept = false, dialectLive = false, dialectStrength = 100,
      dialectWords = {}, dialectSounds = {}, speechDrunk = false, speechHurt = false,
      manner = "none", mannerLevel = 0, keepWords = {}, tongueOn = false, tongueName = "", tongueWords = {}, tongueRules = {},
      personality = "none", personalityFromProfile = false,
      dialectChannels = { say = true, emote = true, group = true, guild = true }, rpProfiles = { "Aria" },
      scenes = { { id = 1, name = "Combat", channel = "SAY", emote = "ROAR", cooldown = 10, enabled = true,
                   tags = {}, echoGesture = true,
                   lines = { { id = 2, text = "Hello", emote = "WAVE", enabled = true } } } },
      moments = { { id = 3, type = "combat.enter", sceneId = 1, chance = 30, cooldown = 60, enabled = true,
                    icOnly = true, pinned = false, filters = {} } },
      wheel = { pages = { { { kind = "scene", id = 1 }, { kind = "emote", token = "WAVE" }, false, false, false, false, false, false } }, names = { false } },
      sceneKeys = { false, false, false, false, false, false, false, false, false, false },
      usage = { scenes = {}, emotes = {} },
    } },
    chars = { ["Aria-Realm"] = "v1" },
    settings = { muted = false, quietInstances = "off", pacing = "moderate", globalChance = 40, primeExpiry = 20, speakKey = false, nextId = 4, nextVoice = 2,
                 theme = "auto", window = { w = 820, h = 520, scale = 1 }, minimapAngle = 225, minimapHidden = false,
                 seenWelcome = false, wheelScale = 1, debug = false, hideInCombat = true, emoteFavourites = { "WAVE" }, emoteRecent = {},
                 wheelTap = "play", wheelPageRing = true, reduceMotion = false, primeCard = true, newsSeen = "", setupDone = true, loreHeard = {},
                 stageAccent = false, stageTongue = false, nextPlay = 1, nextShowing = 1, buffBack = true, services = true, nextFavour = 1, blessings = {} },
    diagnostics = { { event = "ADDON_ACTION_FORBIDDEN", func = "SetBinding()", during = "SetBinding", at = 1700000000,
                      date = "2026-12-07 10:00:00", build = "12.0.7.65000", flavor = "retail", lasting = true } },
    blocked = { ["12.0.7.65000"] = { SetBinding = true } },
    plays = {},
    showings = {},
    favours = {},
  }
end

local function voiceWith(db, patch)
  db = db or validDb()
  patch(db.voices.v1)
  return db
end

test("repair of nil gives a valid empty db with no notes", function()
  local ns = fresh()
  local db, charDb, notes = ns.Schema.repair(nil, nil)
  eq(db.version, 5); eq(next(db.voices), nil); eq(next(db.chars), nil)
  eq(db.settings.muted, false); eq(db.settings.pacing, "moderate"); eq(db.settings.globalChance, 100); eq(db.settings.primeExpiry, 20)
  eq(db.settings.speakKey, false); eq(db.settings.outdoorWait, nil); eq(db.settings.nextId, 1); eq(db.settings.manualOOC, nil)
  eq(charDb.steps, 0); eq(charDb.kills, 0); eq(charDb.sessionKills, 0)
  eq(charDb.classPremades, nil, "no longer filled in"); eq(type(charDb.metRP), "table")
  eq(#notes, 0)
end)

test("the blocked-action records are kept to the newest 20 and junk in them is dropped", function()
  local ns = fresh()
  local db = validDb()
  for i = 1, 25 do db.diagnostics[#db.diagnostics + 1] = { event = "ADDON_ACTION_BLOCKED", func = "F" .. i, during = 5, extra = {} } end
  db.diagnostics[#db.diagnostics + 1] = "junk"
  db.blocked["12.0.8.1"] = { SetBinding = "yes", ["RegisterEvent X"] = true }
  db.blocked[3] = { SetBinding = true }
  db.blocked["12.0.9.1"] = "junk"
  local fixed, _, notes = ns.Schema.repair(db, nil)
  eq(#fixed.diagnostics, 20)
  eq(fixed.diagnostics[1].during, "SetBinding")
  eq(fixed.diagnostics[2].func, "F1"); eq(fixed.diagnostics[2].during, nil, "a field of the wrong type is left out")
  eq(fixed.diagnostics[2].extra, nil)
  eq(fixed.blocked["12.0.8.1"].SetBinding, nil); eq(fixed.blocked["12.0.8.1"]["RegisterEvent X"], true)
  eq(fixed.blocked[3], nil); eq(fixed.blocked["12.0.9.1"], nil)
  eq(fixed.blocked["12.0.7.65000"].SetBinding, true)
  truthy(#notes >= 1)
  local fresh2 = ns.Schema.repair({ diagnostics = "x", blocked = 4 }, nil)
  eq(#fresh2.diagnostics, 0); eq(next(fresh2.blocked), nil); eq(fresh2.settings.debug, false)
end)

test("repair of junk gives the same valid shape and reports it", function()
  local ns = fresh()
  local db, charDb, notes = ns.Schema.repair("junk", 5)
  local db2, charDb2 = ns.Schema.repair(nil, nil)
  truthy(deepeq(db, db2)); truthy(deepeq(charDb, charDb2))
  eq(#notes, 1); eq(type(notes[1]), "string")
end)

test("v4 global replies survive upgrade and new timed rules survive reload", function()
  local ns = fresh()
  local db = validDb()
  db.version = 4
  local scene = db.voices.v1.scenes[1]
  scene.replies = { { match = "help", sceneId = 1 } }
  local saved, char = ns.Store.load(db, { memory = { Ren = { count = 7 } } }, "Aria-Realm")
  eq(saved.version, 5)
  eq(scene.replies[1].afterScene, nil)
  ns.Store.addReply(1, "please", 1, true)
  local fixed, kept, notes = ns.Schema.repair(saved, char)
  eq(#notes, 0)
  eq(fixed.voices.v1.scenes[1].replies[2].afterScene, true)
  eq(kept.memory.Ren.count, 7)
end)

test("repairing a valid db returns zero notes and an equal table", function()
  local ns = fresh()
  local db, charDb, notes = ns.Schema.repair(validDb(), { steps = 5, classPremades = true, metRP = { a = true } })
  eq(#notes, 0)
  truthy(deepeq(db, validDb()))
  truthy(deepeq(charDb, { steps = 5, kills = 0, sessionKills = 0, memory = {}, classPremades = true, metRP = { a = true }, grouped = {}, deeds = {}, goals = {}, people = {}, placeVoices = {}, tongueFluency = {}, tongueLearn = true }))
end)

test("scenes that is not a table becomes empty with one note", function()
  local ns = fresh()
  local db, _, notes = ns.Schema.repair(voiceWith(nil, function(v)
    v.scenes = "x"; v.wheel.pages[1] = emptyPage()
  end))
  eq(#db.voices.v1.scenes, 0); eq(#notes, 1)
end)

test("scene names are made unique within a voice", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v)
    v.scenes = { { id = 1, name = "Combat", lines = {} }, { id = 5, name = "Combat", lines = {} }, { id = 6, name = "Combat", lines = {} } }
    v.moments = {}; v.wheel = nil
  end)
  local out = ns.Schema.repair(db)
  local s = out.voices.v1.scenes
  eq(s[1].name, "Combat"); eq(s[2].name, "Combat 2"); eq(s[3].name, "Combat 3")
end)

test("the same scene name in two voices is left alone", function()
  local ns = fresh()
  local db = validDb()
  db.voices.v2 = { key = "v2", name = "B", scenes = { { id = 9, name = "Combat", lines = {} } } }
  local out, _, notes = ns.Schema.repair(db)
  eq(out.voices.v2.scenes[1].name, "Combat"); eq(#notes, 0)
end)

test("Schema.cut never splits a multi-byte character", function()
  local ns = fresh()
  local cut = ns.Schema.cut
  eq(cut("hello", 10), "hello"); eq(cut("hello", 3), "hel"); eq(cut("hello", 0), "")
  local text = "a" .. string.rep("\226\130\172", 3)   -- a + three 3-byte euro signs, 10 bytes
  eq(cut(text, 10), text)
  eq(cut(text, 9), "a\226\130\172\226\130\172")      -- would split the third euro: back up
  eq(cut(text, 5), "a\226\130\172")
  eq(cut(text, 4), "a\226\130\172")
  eq(cut(text, 3), "a")
  eq(cut(text, 1), "a")
  eq(cut("\240\159\152\128x", 3), "")                -- 4-byte emoji does not fit
  eq(cut("\240\159\152\128x", 4), "\240\159\152\128")
end)

test("a line of 300 bytes is cut to 255, on a character boundary", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v) v.scenes[1].lines[1].text = string.rep("x", 300) end)
  local out, _, notes = ns.Schema.repair(db)
  eq(#out.voices.v1.scenes[1].lines[1].text, 255); eq(#notes, 1)
  db = voiceWith(nil, function(v) v.scenes[1].lines[1].text = "x" .. string.rep("\226\130\172", 100) end)
  out = ns.Schema.repair(db)
  local text = out.voices.v1.scenes[1].lines[1].text
  truthy(#text <= 255); eq(#text, 1 + 3 * 84)
end)

test("a char mapped to a missing voice is unmapped", function()
  local ns = fresh()
  local db = validDb(); db.chars["Bob-Realm"] = "v9"; db.chars["Bad-Realm"] = 7
  local out, _, notes = ns.Schema.repair(db)
  eq(out.chars["Bob-Realm"], nil); eq(out.chars["Bad-Realm"], nil); eq(out.chars["Aria-Realm"], "v1")
  eq(#notes, 1)
end)

test("an 11-page wheel becomes 10 pages and short pages are padded", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v)
    local pages = {}
    for i = 1, 11 do pages[i] = emptyPage() end
    pages[2] = { false, false }
    v.wheel = { pages = pages }
  end)
  local out = ns.Schema.repair(db)
  local pages = out.voices.v1.wheel.pages
  eq(#pages, 10)
  for i = 1, 10 do eq(#pages[i], 8, "page " .. i) end
  eq(pages[2][8], false)
end)

test("wheel page names follow their slots across holes in saved pages", function()
  local ns = fresh()
  local db = validDb()
  local wheel = db.voices.v1.wheel
  wheel.pages[3] = { { kind = "emote", token = "BOW" } }
  wheel.names = { "First", "Missing", "  Last  " }
  local saved, char = ns.Store.load(db, {}, "Aria-Realm")
  eq(ns.Store.pageName(1), "First")
  eq(ns.Store.pageName(2), "Last")
  eq(wheel.pages[2][1].token, "BOW")
  local _, _, notes = ns.Schema.repair(saved, char)
  eq(#notes, 0)
  eq(wheel.names[2], "Last")
end)

test("an empty or missing wheel gets one page", function()
  local ns = fresh()
  local out = ns.Schema.repair(voiceWith(nil, function(v) v.wheel = { pages = {} } end))
  eq(#out.voices.v1.wheel.pages, 1)
  out = ns.Schema.repair(voiceWith(nil, function(v) v.wheel = nil end))
  eq(#out.voices.v1.wheel.pages, 1); eq(#out.voices.v1.wheel.pages[1], 8)
end)

test("a wheel slot pointing at a missing scene becomes false", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v) v.wheel.pages[1][3] = { kind = "scene", id = 99 } end)
  local out, _, notes = ns.Schema.repair(db)
  eq(out.voices.v1.wheel.pages[1][3], false)
  truthy(out.voices.v1.wheel.pages[1][1] ~= false)
  eq(#notes, 1)
end)

test("a moment of an unknown type survives untouched", function()
  local ns = fresh()
  local future = { id = 3, type = "future.thing", sceneId = 1, chance = 30, cooldown = 60, enabled = true,
                   icOnly = true, pinned = false, filters = { zone = "x" }, extra = "kept" }
  local db = voiceWith(nil, function(v) v.moments = { future } end)
  local out, _, notes = ns.Schema.repair(db)
  truthy(deepeq(out.voices.v1.moments[1], { id = 3, type = "future.thing", sceneId = 1, chance = 30, cooldown = 60,
    enabled = true, icOnly = true, pinned = false, filters = { zone = "x" }, extra = "kept" }))
  eq(#notes, 0)
end)

test("a moment whose scene is missing is kept for the evaluator", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v) v.moments[1].sceneId = 77 end)
  local out, _, notes = ns.Schema.repair(db)
  eq(out.voices.v1.moments[1].sceneId, 77); eq(#notes, 0)
end)

test("moment defaults fill in and chance and cooldown are clamped", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v) v.moments = { { id = 3, type = "a.b", chance = 250, cooldown = -5 } } end)
  local out = ns.Schema.repair(db)
  local m = out.voices.v1.moments[1]
  eq(m.chance, 100); eq(m.cooldown, 0); eq(m.enabled, true); eq(m.icOnly, true); eq(m.pinned, false)
  eq(type(m.filters), "table")
  db = voiceWith(nil, function(v) v.moments = { { id = 3, type = "a.b", chance = "x", cooldown = 99999 } } end)
  m = ns.Schema.repair(db).voices.v1.moments[1]
  eq(m.chance, 30); eq(m.cooldown, 3600)
end)

test("moment pinned must be a boolean", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v) v.moments[1].pinned = "yes" end)
  local out, _, notes = ns.Schema.repair(db)
  eq(out.voices.v1.moments[1].pinned, false); eq(#notes, 1)
  out = ns.Schema.repair(voiceWith(nil, function(v) v.moments[1].pinned = true end))
  eq(out.voices.v1.moments[1].pinned, true)
end)

test("settings.pacing keeps known values and repairs the rest to moderate", function()
  local ns = fresh()
  for _, p in ipairs({ "quiet", "moderate", "chatty", "custom" }) do
    local db = validDb(); db.settings.pacing = p
    local out, _, notes = ns.Schema.repair(db)
    eq(out.settings.pacing, p); eq(#notes, 0)
  end
  for _, bad in ipairs({ "loud", 5, true }) do
    local db = validDb(); db.settings.pacing = bad
    local out, _, notes = ns.Schema.repair(db)
    eq(out.settings.pacing, "moderate"); eq(#notes, 1)
  end
end)

test("settings.globalChance keeps 0 to 100, clamps the rest and defaults a wrong type to 100", function()
  local ns = fresh()
  for _, v in ipairs({ 0, 40, 100 }) do
    local db = validDb(); db.settings.globalChance = v
    local out, _, notes = ns.Schema.repair(db)
    eq(out.settings.globalChance, v); eq(#notes, 0)
  end
  for v, want in pairs({ [-5] = 0, [250] = 100 }) do
    local db = validDb(); db.settings.globalChance = v
    local out, _, notes = ns.Schema.repair(db)
    eq(out.settings.globalChance, want); eq(#notes, 1)
  end
  local db = validDb(); db.settings.globalChance = "often"
  local out, _, notes = ns.Schema.repair(db)
  eq(out.settings.globalChance, 100); eq(#notes, 1)
  db = validDb(); db.settings.globalChance = nil
  out, _, notes = ns.Schema.repair(db)
  eq(out.settings.globalChance, 100); eq(#notes, 0, "a missing one takes the default silently")
end)

test("an unknown channel becomes SAY and every known channel is kept", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v) v.scenes[1].channel = "WHISPER" end)
  local out, _, notes = ns.Schema.repair(db)
  eq(out.voices.v1.scenes[1].channel, "SAY"); eq(#notes, 1)
  for _, c in ipairs({ "SAY", "YELL", "EMOTE", "PARTY", "RAID", "INSTANCE", "AUTO", "PET" }) do
    out = ns.Schema.repair(voiceWith(nil, function(v) v.scenes[1].channel = c end))
    eq(out.voices.v1.scenes[1].channel, c)
  end
end)

test("scene cooldown is clamped 0 to 3600", function()
  local ns = fresh()
  local out = ns.Schema.repair(voiceWith(nil, function(v) v.scenes[1].cooldown = 5000 end))
  eq(out.voices.v1.scenes[1].cooldown, 3600)
  out = ns.Schema.repair(voiceWith(nil, function(v) v.scenes[1].cooldown = -1 end))
  eq(out.voices.v1.scenes[1].cooldown, 0)
end)

test("duplicate ids are re-issued and nextId rises above the highest", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v)
    v.scenes[1].id = 10
    v.scenes[1].lines[1].id = 10
    v.moments[1].id = 10
    v.moments[1].sceneId = 10
    v.wheel.pages[1][1] = { kind = "scene", id = 10 }
  end)
  db.settings.nextId = 2
  local out, _, notes = ns.Schema.repair(db)
  local v = out.voices.v1
  local ids = { v.scenes[1].id, v.scenes[1].lines[1].id, v.moments[1].id }
  eq(ids[1], 10)
  truthy(ids[2] ~= ids[1] and ids[3] ~= ids[1] and ids[2] ~= ids[3], "ids are unique")
  truthy(out.settings.nextId > math.max(ids[1], ids[2], ids[3]))
  eq(#notes, 1)
end)

test("ids are unique across voices and invalid ids are issued", function()
  local ns = fresh()
  local db = validDb()
  db.voices.v2 = { key = "v2", name = "B", scenes = { { id = 1, name = "X", lines = { { id = "no", text = "hi" } } } } }
  local out = ns.Schema.repair(db)
  local seen, count = {}, 0
  local function add(id) truthy(not seen[id], "duplicate id " .. tostring(id)); seen[id] = true; count = count + 1 end
  for _, v in pairs(out.voices) do
    for _, s in ipairs(v.scenes) do add(s.id); for _, l in ipairs(s.lines) do add(l.id) end end
    for _, m in ipairs(v.moments) do add(m.id) end
  end
  eq(count, 5)
  for id in pairs(seen) do truthy(id < out.settings.nextId) end
end)

test("unusable entries are removed and wrong-typed fields take defaults", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v)
    v.name = 5; v.rpProfiles = { "ok", 7 }
    v.scenes[2] = "junk"; v.scenes[1].enabled = "yes"; v.scenes[1].lines[2] = 4
    v.moments[2] = { id = 50, type = 3 }
  end)
  local out, _, notes = ns.Schema.repair(db)
  local v = out.voices.v1
  eq(v.name, "v1"); eq(#v.rpProfiles, 1); eq(#v.scenes, 1); eq(v.scenes[1].enabled, true)
  eq(#v.scenes[1].lines, 1); eq(#v.moments, 1)
  truthy(#notes >= 2)
end)

test("settings fields are repaired", function()
  local ns = fresh()
  local db = validDb()
  db.settings = { muted = "x", manualOOC = "maybe", primeExpiry = "x", speakKey = 1, nextId = "z" }
  local out = ns.Schema.repair(db)
  local s = out.settings
  eq(s.muted, false); eq(s.manualOOC, nil); eq(s.primeExpiry, 20); eq(s.speakKey, false)
  truthy(s.nextId >= 4)
  db = validDb(); db.settings.manualOOC = true
  eq(ns.Schema.repair(db).settings.manualOOC, nil, "a saved override from an older build is dropped")
end)

test("repair never throws on odd input", function()
  local ns = fresh()
  local odd = { nil, true, false, 0, -1, 1 / 0, "", "x", {}, function() end,
    { voices = 5 }, { voices = { 1, 2, v1 = 5 } }, { voices = { v1 = { scenes = { 5, { lines = 5 }, { lines = { {}, 5 } } },
      moments = { {}, 5, { type = "x", sceneId = {} } }, wheel = 5 } } },
    { voices = { v1 = { wheel = { pages = { 5, { 1, 2, 3, x = 1 }, {} } } } }, chars = 5, settings = 5 },
    { settings = { nextId = 1 / 0 } }, { settings = { nextId = 0 / 0, pacing = {} } },
    { voices = { v1 = { scenes = { { id = 2 ^ 60, name = {}, channel = {}, lines = {} } } } } } }
  for i = 1, 17 do
    for j = 1, 17 do
      local ok, err = pcall(ns.Schema.repair, odd[i], odd[j])
      truthy(ok, "repair threw for " .. i .. "," .. j .. ": " .. tostring(err))
    end
  end
  local ok, err = pcall(ns.Schema.repair, nil, nil); truthy(ok, tostring(err))
end)

test("repair is idempotent", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v)
    v.scenes[1].channel = "X"; v.scenes[1].lines[1].text = string.rep("y", 400)
    v.wheel.pages[3] = { 1 }; v.chars = nil
  end)
  local once, c1 = ns.Schema.repair(db)
  local again, _, notes = ns.Schema.repair(once, c1)
  eq(#notes, 0); truthy(deepeq(once, again))
end)

test("nextVoice is repaired to a positive integer", function()
  local ns = fresh()
  for _, bad in ipairs({ "x", 0, -3, 2.5, 1 / 0, 0 / 0, {}, true }) do
    local out = ns.Schema.repair({ settings = { nextVoice = bad } }, {})
    eq(out.settings.nextVoice, 1, tostring(bad))
  end
  eq(ns.Schema.repair({ settings = { nextVoice = 7 } }, {}).settings.nextVoice, 7)
  eq(ns.Schema.repair({}, {}).settings.nextVoice, 1)
end)

test("an old saved outdoorWait is dropped, on or off: outdoors a line always waits", function()
  local ns = fresh()
  eq(ns.Schema.repair({ settings = { outdoorWait = true } }).settings.outdoorWait, nil)
  eq(ns.Schema.repair({ settings = { outdoorWait = false } }).settings.outdoorWait, nil)
  eq(ns.Schema.repair(nil).settings.outdoorWait, nil)
end)

test("primeExpiry is kept between 1 and 120 seconds, 20 by default", function()
  local ns = fresh()
  for _, case in ipairs({ { 0, 1 }, { -5, 1 }, { 1, 1 }, { 12, 12 }, { 30, 30 }, { 120, 120 }, { 600, 120 }, { "x", 20 } }) do
    local db = { version = 3, settings = { primeExpiry = case[1] } }
    eq(ns.Schema.repair(db).settings.primeExpiry, case[2], tostring(case[1]))
  end
  eq(ns.Schema.repair(nil).settings.primeExpiry, 20)
end)

test("a wait saved at the old 8-second default moves to 20 seconds, once; a chosen wait stays", function()
  local ns = fresh()
  local function saved(version, seconds) return { version = version, settings = { primeExpiry = seconds } } end
  local out = ns.Schema.repair(saved(2, 8))
  eq(out.settings.primeExpiry, 20, "the old default, untouched since 2.4.0")
  eq(out.version, 5)
  eq(ns.Schema.repair(saved(1, 8)).settings.primeExpiry, 20, "and from before that")
  for _, seconds in ipairs({ 1, 5, 12, 30 }) do
    eq(ns.Schema.repair(saved(2, seconds)).settings.primeExpiry, seconds, "chosen: " .. seconds)
  end
  -- Once only: set back to 8 after the move, it stays 8 on the next load.
  out.settings.primeExpiry = 8
  eq(ns.Schema.repair(out).settings.primeExpiry, 8)
end)

test("settings.seenWelcome is a boolean, false when missing or of the wrong type", function()
  local ns = fresh()
  local db = ns.Schema.repair({ settings = { seenWelcome = true } }, {})
  eq(db.settings.seenWelcome, true)
  local db2, _, notes = ns.Schema.repair({ settings = { seenWelcome = "yes" } }, {})
  eq(db2.settings.seenWelcome, false); eq(#notes, 1)
end)

-- As the lookups and /mum see them: case is ignored, a name is at most 64 bytes, and no name
-- begins with a command word.
test("scene names are made unique ignoring case, cut to 64 bytes and kept off command words", function()
  local ns = fresh()
  local long = string.rep("n", 70)
  local db = voiceWith(nil, function(v)
    v.scenes = { { id = 1, name = "Greet", lines = {} }, { id = 5, name = "greet", lines = {} },
                 { id = 6, name = "Debug things", lines = {} }, { id = 7, name = long, lines = {} },
                 { id = 8, name = string.rep("n", 64), lines = {} }, { id = 9, name = "   ", lines = {} } }
    v.moments = {}; v.wheel = nil
  end)
  local out, _, notes = ns.Schema.repair(db)
  local s = out.voices.v1.scenes
  eq(s[1].name, "Greet"); eq(s[2].name, "greet 2")
  eq(s[3].name, "Scene Debug things")
  eq(s[4].name, string.rep("n", 64))
  eq(s[5].name, string.rep("n", 62) .. " 2", "a number added still fits the limit")
  eq(s[6].name, "Scene")
  truthy(#notes > 0)
  -- Repaired once, the names are stable: a second load notes nothing.
  local _, _, again = ns.Schema.repair(out)
  eq(#again, 0)
end)

test("a saved scene named Ask, Favors or Favours is renamed so the slash command stays the command", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v)
    v.scenes = { { id = 1, name = "Ask", lines = {} }, { id = 2, name = "Favors the brave", lines = {} },
                 { id = 3, name = "Favours", lines = {} } }
    v.moments = {}; v.wheel = nil
  end)
  local out = ns.Schema.repair(db)
  local s = out.voices.v1.scenes
  eq(s[1].name, "Scene Ask")
  eq(s[2].name, "Scene Favors the brave")
  eq(s[3].name, "Scene Favours")
end)

test("dialect rules lose escape codes and are capped at 1,000 on load", function()
  local ns = fresh()
  local many = {}
  for i = 1, 1005 do many[i] = { from = "w" .. i, to = "x" } end
  local db = voiceWith(nil, function(v)
    v.dialectWords = { { from = "|cffff0000hi|r", to = "he|llo|" } }
    v.dialectSounds = many
  end)
  local out = ns.Schema.repair(db)
  local v = out.voices.v1
  eq(v.dialectWords[1].from, "hi"); eq(v.dialectWords[1].to, "hello")
  eq(#v.dialectSounds, 1000)
end)

test("old one-box dialect words become the voice's own dialect, so they keep being spoken", function()
  local ns = fresh()
  local db = voiceWith(nil, function(v) v.dialect = "none"; v.dialectCustom = "friend = pal" end)
  local fixed = ns.Schema.repair(db, nil)
  local v = fixed.voices.v1
  eq(#v.dialectWords, 1)
  eq(v.dialectCustom, "")
  eq(v.dialect, "custom", "the migrated words are the voice's own dialect")
  eq(v.dialectCustomName, ns.L.SETTINGS_DIALECT_DEFAULT_NAME)
  eq(ns.Dialect.apply("hello friend", v.dialect, v.dialectCustom, 100, v.dialectWords, v.dialectSounds), "hello pal")
  local kept = voiceWith(nil, function(x) x.dialect = "dwarf"; x.dialectCustom = "friend = pal" end)
  local k = ns.Schema.repair(kept, nil).voices.v1
  eq(k.dialect, "dwarf", "a chosen built-in dialect is left as it was")
end)

test("a built-in dialect with old one-box words keeps speaking those words", function()
  local ns = fresh()
  -- 2.0.0 spoke one-box words under every dialect; builder rows now apply only as the voice's own.
  local db = voiceWith(nil, function(v) v.dialect = "dwarf"; v.dialectCustom = "friend = pal" end)
  local v = ns.Schema.repair(db, nil).voices.v1
  eq(v.dialect, "dwarf")
  eq(v.dialectCustom, "friend = pal", "the words stay where a built-in dialect still reads them")
  eq(#v.dialectWords, 0)
  local out = ns.Dialect.apply("hello friend", v.dialect, v.dialectCustom, 100, v.dialectWords, v.dialectSounds)
  eq(out:find("pal", 1, true) ~= nil, true, "the player's word is still spoken: " .. tostring(out))
end)

test("a 2.0.0 voice that spoke its builder words with no dialect chosen keeps speaking them, once", function()
  local ns = fresh()
  -- In 2.0.0 builder words applied whatever the dialect, so a voice whose one-box words were
  -- moved to the builder then (dialect left "none") spoke them. They now apply only as its own dialect.
  local db = voiceWith(nil, function(v)
    v.dialect = "none"; v.dialectWords = { { from = "friend", to = "pal" } }
  end)
  db.version = 1
  local out = ns.Schema.repair(db)
  local v = out.voices.v1
  eq(v.dialect, "custom")
  eq(v.dialectCustomName, ns.L.SETTINGS_DIALECT_DEFAULT_NAME)
  eq(ns.Dialect.apply("hello friend", v.dialect, v.dialectCustom, 100, v.dialectWords, v.dialectSounds), "hello pal")
  eq(out.version, 5)
  -- A name the player gave is kept, and a voice with only half-typed rows or a built-in dialect is left alone.
  local named = voiceWith(nil, function(x)
    x.dialect = "none"; x.dialectCustomName = "Pirate"; x.dialectSounds = { { from = "th", to = "d" } }
  end)
  named.version = 1
  local n = ns.Schema.repair(named).voices.v1
  eq(n.dialect, "custom"); eq(n.dialectCustomName, "Pirate")
  local function old(db) db.version = 1 return db end
  local half = ns.Schema.repair(old(voiceWith(nil, function(x) x.dialectWords = { { from = "friend", to = "" } } end))).voices.v1
  eq(half.dialect, "none")
  local troll = ns.Schema.repair(old(voiceWith(nil, function(x)
    x.dialect = "troll"; x.dialectWords = { { from = "friend", to = "pal" } }
  end))).voices.v1
  eq(troll.dialect, "troll")
  -- Once only: switched off in 2.0.1, the voice stays off on the next load.
  v.dialect = "none"
  eq(ns.Schema.repair(out).voices.v1.dialect, "none")
end)

test("repair says so when it shortens a script's command or removes script steps", function()
  local ns = fresh()
  local db = voiceWith(nil, function(voice)
    voice.scenes[1].script = { { wait = 0, command = "/" .. string.rep("a", 300) } }
  end)
  local repaired, _, notes = ns.Schema.repair(db, nil)
  eq(#repaired.voices.v1.scenes[1].script[1].command, 255, "the command is cut to a chat line")
  eq(#notes, 1); eq(notes[1], ns.L("SCHEMA_CUT", 1))

  db = voiceWith(nil, function(voice)
    local script = { "not a step" }
    for i = 1, 12 do script[#script + 1] = { wait = 0, text = "Step " .. i } end
    voice.scenes[1].script = script
  end)
  repaired, _, notes = ns.Schema.repair(db, nil)
  eq(#repaired.voices.v1.scenes[1].script, 10, "a script keeps its first ten steps")
  eq(repaired.voices.v1.scenes[1].script[1].text, "Step 1")
  eq(#notes, 1); eq(notes[1], ns.L("SCHEMA_DROPPED", 3), "the step that is not one and the two past ten")
end)

test("repair drops reply rules pointing to reassigned duplicate ids, strips rule control chars, and rejects infinite icons", function()
  local ns = fresh()
  local db = {
    voices = {
      v1 = { name = "One", scenes = { { id = 10, name = "First", lines = {} } } },
      v2 = { name = "Two", scenes = {
        { id = 10, name = "Dup", lines = {} },
        { id = 11, name = "Caller", lines = {}, replies = { { match = "hi", sceneId = 10 } } },
      } },
    },
    chars = {}, settings = {},
  }
  local repaired = ns.Schema.repair(db, {})
  -- v2's scene 10 got a new id during repairIds, so Caller's stale reference to 10 must be dropped.
  eq(repaired.voices.v2.scenes[2].replies, nil)
  local rules = ns.Schema.cleanRules({ { from = "hi\tthere", to = "a\nb" } }, 40, 60)
  eq(rules[1].from, "hi there"); eq(rules[1].to, "a b")
  eq(ns.Schema.isIcon(math.huge), false)
  eq(#ns.Schema.cleanWordList({ "[   ]", "[ok]" }, 10, 32), 1)
  eq(ns.ShareCode.tongueCode("Old", {}, { {} }), nil)
end)
