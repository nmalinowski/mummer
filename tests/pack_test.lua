local function setup()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-TestRealm")
  return ns, ns.Store, ns.Pack
end

local function slash(text) SlashCmdList.MUMMER(text) end

local function same(a, b, path)
  path = path or "value"
  if type(a) ~= type(b) then error(path .. ": " .. type(a) .. " vs " .. type(b), 0) end
  if type(a) ~= "table" then
    if a ~= b then error(path .. ": " .. tostring(a) .. " vs " .. tostring(b), 0) end
    return
  end
  for k, v in pairs(a) do same(v, b[k], path .. "." .. tostring(k)) end
  for k in pairs(b) do if a[k] == nil then error(path .. "." .. tostring(k) .. " is extra", 0) end end
end

-- A voice with everything a pack carries, ids and all.
local function build(ns)
  local Store = ns.Store
  local greet = Store.addScene("Greeting")
  Store.updateScene(greet.id, { channel = "EMOTE", emote = "WAVE", cooldown = 12, tags = { "town", "friendly" } })
  Store.addLine(greet.id, 'Well met, "friend" \\ pipes | and a new line')
  Store.addLine(greet.id, "Grüße, 旅人 ☺")
  local line = Store.addLine(greet.id, "Quiet one")
  Store.updateLine(greet.id, line.id, { enabled = false, emote = "BOW" })
  local fight = Store.addScene("Battle cry")
  Store.addLine(fight.id, "For glory!")
  Store.updateScene(fight.id, { enabled = false })
  Store.addMoment("combat.enter", fight.id)
  local m = Store.addMoment("travel.zone", greet.id, { zone = "Elwynn Forest", nested = { 1, 2, { deep = true } } })
  Store.updateMoment(m.id, { chance = 12.5, cooldown = 90, enabled = false, icOnly = false, pinned = true })
  Store.addMoment("future.thing", greet.id, { k = "v" })
  Store.addMoment("orphan.type", nil)
  Store.setSlot(1, 1, { kind = "scene", id = greet.id })
  Store.setSlot(1, 3, { kind = "emote", token = "DANCE" })
  Store.addPage()
  Store.setSlot(2, 8, { kind = "scene", id = fight.id })
  Store.voice().rpProfiles = { "Secret Profile" }
  return greet, fight
end

-- A voice stripped of ids, for comparing before and after.
local function plainVoice(voice)
  local names = {}
  for _, scene in ipairs(voice.scenes) do names[scene.id] = scene.name end
  local out = { fallbackTarget = voice.fallbackTarget, neutralHonorific = voice.neutralHonorific, scenes = {}, moments = {}, pages = {} }
  for i, scene in ipairs(voice.scenes) do
    local s = { name = scene.name, channel = scene.channel, emote = scene.emote, cooldown = scene.cooldown,
      enabled = scene.enabled, tags = scene.tags, lines = {} }
    for j, line in ipairs(scene.lines) do s.lines[j] = { text = line.text, emote = line.emote, enabled = line.enabled } end
    out.scenes[i] = s
  end
  for i, m in ipairs(voice.moments) do
    out.moments[i] = { type = m.type, scene = m.sceneId and names[m.sceneId] or false, chance = m.chance,
      cooldown = m.cooldown, enabled = m.enabled, icOnly = m.icOnly, pinned = m.pinned, filters = m.filters }
  end
  for p, page in ipairs(voice.wheel.pages) do
    out.pages[p] = {}
    for s = 1, 8 do
      local slot = page[s]
      if not slot then out.pages[p][s] = false
      elseif slot.kind == "scene" then out.pages[p][s] = "scene:" .. names[slot.id]
      else out.pages[p][s] = "emote:" .. slot.token end
    end
  end
  return out
end

local function snapshot(ns)
  return ns.Pack.encode({ voices = ns.Store.voices(), settings = ns.Store.settings() })
end

-- Codec ---------------------------------------------------------------

test("decode(encode(v)) equals v for nested tables of every scalar", function()
  local ns, _, Pack = setup()
  local v = {
    text = 'quotes " and \' and backslash \\ and \\\\ and \\n literal',
    lines = "one\ntwo\r\nthree\ttab", pipes = "|cffff0000red|r || |H",
    utf8 = "Grüße 旅人 ☺ \xF0\x9F\x98\x80", empty = "", control = "a\0b\1c\127",
    ints = { 0, 1, -1, 42, 2 ^ 31, 2 ^ 52, -(2 ^ 53), 123456789012 },
    floats = { 0.1, 0.5, -2.75, 1 / 3, 1e300, 1.5e-300, 12.5 },
    flags = { yes = true, no = false }, nest = { a = { b = { c = { { 1, 2, { x = "y" } } } } } },
    [7] = "sparse", [3] = "also", mixed = { "pos", key = "k", "pos2" },
  }
  local text = Pack.encode(v)
  eq(type(text), "string")
  eq(text:sub(1, 10), "!Mummer:1!")
  local back, err = Pack.decode(text)
  eq(err, nil)
  same(v, back)
  same(back, v)
  eq(Pack.encode(back), text)
end)

test("integers round trip exactly and floats keep every digit", function()
  local _, _, Pack = setup()
  local nums = { 0, 7, -7, 2 ^ 53 - 1, 1e15, 1e21, 0.1, 0.1 + 0.2, 1 / 3, math.pi, 5e-324, 1.7976931348623157e308 }
  local back = Pack.decode(Pack.encode(nums))
  for i, n in ipairs(nums) do eq(back[i], n, "number " .. i) end
  truthy(not Pack.encode({ 12 }):find("[.,]"), "an integer has no decimal point")
  truthy(not Pack.encode({ 0.5 }):find(","), "a decimal point is never a comma")
end)

test("encode is byte-identical for equal tables whatever the insertion order", function()
  local _, _, Pack = setup()
  local a, b = {}, {}
  for _, k in ipairs({ "zeta", "alpha", "mid", "Beta", "9" }) do a[k] = #k end
  for _, k in ipairs({ "9", "Beta", "mid", "alpha", "zeta" }) do b[k] = #k end
  a.sub = { y = 1, x = 2 }; b.sub = { x = 2, y = 1 }
  eq(Pack.encode(a), Pack.encode(b))
end)

test("encode refuses what it cannot carry", function()
  local _, _, Pack = setup()
  eq(Pack.encode({ 0 / 0 }), nil)
  eq(Pack.encode({ math.huge }), nil)
  eq(Pack.encode({ f = print }), nil)
  local deep = {}; local at = deep
  for _ = 1, 13 do at.n = {}; at = at.n end
  eq(Pack.encode(deep), nil)
  local loop = {}; loop.me = loop
  eq(Pack.encode(loop), nil)
end)

test("line breaks and spaces added by chat or a forum are ignored", function()
  local _, _, Pack = setup()
  local v = { name = "Aria says hello", list = { 1, 2, 3 }, k = { a = true } }
  local text = Pack.encode(v)
  local wrapped = "  \n" .. text:gsub("(" .. string.rep(".", 17) .. ")", "%1\r\n") .. "\r\n  "
  same(v, Pack.decode(wrapped))
  same(v, Pack.decode("\t " .. text .. " \n\n"))
end)

test("a pack from the future or somewhere else is told apart from a damaged one", function()
  local ns, _, Pack = setup()
  local function errOf(text) local v, err = Pack.decode(text); eq(v, nil); return err end
  eq(errOf(""), ns.L("PACK_NOT_OURS"))
  eq(errOf("hello"), ns.L("PACK_NOT_OURS"))
  eq(errOf("!Mummer:"), ns.L("PACK_NOT_OURS"))
  eq(errOf("!Mummer:2!{}"), ns.L("PACK_NEWER"))
  eq(errOf("!Mummer:2!"), ns.L("PACK_NEWER"))
  eq(errOf("!Mummer:1!os.exit()"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{}{}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!\"text\""), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{a=1}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{\"a\"=1,\"a\"=2}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{\"\\q\"=1}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{1e999}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{-1e999}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{0x10}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{nan}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{truex}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{1,}"), ns.L("PACK_DAMAGED"))
  eq(errOf("!Mummer:1!{{}=1}"), ns.L("PACK_DAMAGED"))
  eq(errOf(nil), ns.L("PACK_NOT_OURS"))
  eq(errOf(42), ns.L("PACK_NOT_OURS"))
end)

test("nesting is capped at 12 levels", function()
  local ns, _, Pack = setup()
  local function nested(n) return "!Mummer:1!" .. string.rep("{", n) .. string.rep("}", n) end
  truthy(Pack.decode(nested(12)), "12 levels decode")
  local v, err = Pack.decode(nested(13))
  eq(v, nil); eq(err, ns.L("PACK_DAMAGED"))
end)

test("a huge input is refused quickly and a large valid pack still decodes", function()
  local ns, _, Pack = setup()
  local started = os.clock()
  local v, err = Pack.decode(string.rep("{", 300000))
  eq(v, nil); eq(err, ns.L("PACK_TOO_BIG"))
  v, err = Pack.decode("!Mummer:1!" .. string.rep("{", 300000))
  eq(v, nil); eq(err, ns.L("PACK_TOO_BIG"))
  v, err = Pack.decode("!Mummer:1!" .. string.rep("{", 190000))
  eq(v, nil); eq(err, ns.L("PACK_DAMAGED"))
  truthy(os.clock() - started < 10, "rejection is quick")

  local items = {}
  for i = 1, 3200 do items[i] = { id = i, text = "line number " .. i, on = i % 2 == 0, x = i / 8 } end
  local text = Pack.encode({ items = items })
  truthy(#text > 150000 and #text <= 200000, "pack size " .. #text)
  local pad = string.rep(" ", 199000 - #text)
  started = os.clock()
  local back = Pack.decode(text .. pad)
  truthy(back, "199,000 bytes decode")
  eq(#back.items, 3200); eq(back.items[3200].text, "line number 3200")
  truthy(os.clock() - started < 15, "decoding is linear")
  eq(select(2, Pack.decode(text .. string.rep(" ", 200001 - #text))), ns.L("PACK_TOO_BIG"))
end)

test("Pack.lua never turns text into code", function()
  local src = READ_FILE("Core/Pack.lua")
  truthy(src, "Core/Pack.lua exists")
  for _, word in ipairs({ "loadstring", "setfenv", "getfenv", "dofile", "loadfile", "require", "_G", "_ENV", "RunScript" }) do
    truthy(not src:find(word, 1, true), word .. " must not appear")
  end
  truthy(not src:find("%f[%w_]load%f[^%w_]"), "load must not appear")
end)

-- Export and import -----------------------------------------------------

test("an export carries no ids, profiles, settings or character data", function()
  local ns, Store, Pack = setup()
  local greet = build(ns)
  Store.settings().nextId = 9137
  local text = Pack.exportVoice(Store.voice().key)
  for _, word in ipairs({ "rpProfiles", "Secret Profile", "settings", "nextId", "sceneId", "premade", "steps", "metRP", "classPremades", "muted" }) do
    truthy(not text:find(word, 1, true), word .. " leaked")
  end
  local data = Pack.decode(text)
  eq(data.kind, "voice")
  local function noIds(t, path)
    for k, v in pairs(t) do
      eq(k == "id", false, path .. " has an id")
      if type(v) == "table" then noIds(v, path .. "." .. tostring(k)) end
    end
  end
  noIds(data, "pack")
  local sceneText = Pack.exportScene(greet.id)
  eq(Pack.decode(sceneText).kind, "scene")
  eq(#Pack.decode(sceneText).scenes, 1)
  local missing, err = Pack.exportScene(99999)
  eq(missing, nil); eq(err, ns.L("SCENE_MISSING"))
  missing, err = Pack.exportVoice("v99")
  eq(missing, nil); eq(err, ns.L("VOICE_MISSING"))
end)

test("a voice export imported as a new voice equals the original apart from ids", function()
  local ns, Store, Pack = setup()
  build(ns)
  local original = Store.voice()
  local before = plainVoice(original)
  local text = Pack.exportVoice(original.key)
  eq(text, Pack.exportVoice(original.key), "export is deterministic")
  local plan = Pack.plan(text)
  eq(plan.kind, "voice"); eq(#plan.scenes, 2); eq(plan.moments, 4)
  truthy(Pack.apply(plan, "newVoice"))
  eq(#Store.voices(), 2)
  local made
  for _, voice in ipairs(Store.voices()) do if voice.key ~= original.key then made = voice end end
  eq(made.name, "Aria 2")
  eq(Store.voice().key, original.key, "the active voice does not change")
  same(before, plainVoice(made))
  same(plainVoice(made), before)
  eq(#made.rpProfiles, 0)
  -- fresh ids, none shared with the original
  local used = {}
  for _, scene in ipairs(original.scenes) do
    used[scene.id] = true
    for _, line in ipairs(scene.lines) do used[line.id] = true end
  end
  for _, m in ipairs(original.moments) do used[m.id] = true end
  local function fresh_(id) truthy(type(id) == "number" and not used[id], "id " .. tostring(id) .. " reused"); used[id] = true end
  for _, scene in ipairs(made.scenes) do
    fresh_(scene.id)
    for _, line in ipairs(scene.lines) do fresh_(line.id) end
  end
  for _, m in ipairs(made.moments) do fresh_(m.id) end
  truthy(Store.settings().nextId > 0)
  for id in pairs(used) do truthy(id < Store.settings().nextId) end
  -- the new voice survives a repair pass untouched
  local repaired = ns.Schema.repair({ version = 1, voices = { [made.key] = made }, chars = {}, settings = { nextId = Store.settings().nextId } }, {})
  eq(#repaired.voices[made.key].scenes, 2)
end)

test("a scene export keeps the scene, its lines and its own moments only", function()
  local ns, Store, Pack = setup()
  local greet = build(ns)
  local text = Pack.exportScene(greet.id)
  local plan = Pack.plan(text)
  eq(plan.kind, "scene"); eq(#plan.scenes, 1); eq(plan.scenes[1].name, "Greeting"); eq(plan.scenes[1].clash, true)
  eq(plan.moments, 2)
  truthy(Pack.apply(plan, "newVoice"))
  local made
  for _, voice in ipairs(Store.voices()) do if voice.key ~= Store.voice().key then made = voice end end
  eq(#made.scenes, 1); eq(#made.scenes[1].lines, 3); eq(#made.moments, 2)
  eq(made.moments[1].sceneId, made.scenes[1].id)
  eq(made.moments[2].sceneId, made.scenes[1].id, "the combat and orphan moments are not part of a scene pack")
end)

test("merging a clashing scene creates 'Greeting 2' and leaves the original untouched", function()
  local ns, Store, Pack = setup()
  local greet = build(ns)
  local text = Pack.exportScene(greet.id)
  local before = plainVoice(Store.voice())
  local plan = Pack.plan(text)
  eq(plan.scenes[1].clash, true)
  truthy(Pack.apply(plan, "merge"))
  local voice = Store.voice()
  eq(#voice.scenes, 3)
  local copy = Store.scene("Greeting 2")
  truthy(copy); truthy(copy.id ~= greet.id)
  eq(#copy.lines, 3)
  eq(Store.scene("Greeting").id, greet.id)
  -- the original scenes, moments and wheel are exactly as they were
  local after = plainVoice(voice)
  for i = 1, 2 do same(before.scenes[i], after.scenes[i]) end
  for i = 1, #before.moments do same(before.moments[i], after.moments[i]) end
  same(before.pages, after.pages)
  -- imported moments point at the copy, not the original
  local pointing = Store.momentsFor(copy.id)
  eq(#pointing, 2)
  eq(#Store.momentsFor(greet.id), 2)
  -- a second merge finds "Greeting 2" taken
  truthy(Pack.apply(Pack.plan(text), "merge"))
  truthy(Store.scene("Greeting 3"))
end)

test("merging scenes with no clash keeps their names", function()
  local ns, Store, Pack = setup()
  local greet = build(ns)
  local text = Pack.exportScene(greet.id)
  Store.deleteScene(greet.id)
  local plan = Pack.plan(text)
  eq(plan.scenes[1].clash, false)
  truthy(Pack.apply(plan, "merge"))
  truthy(Store.scene("Greeting"))
  eq(Store.scene("Greeting 2"), nil)
end)

test("replacing overwrites a clashing scene and keeps the wheel pointing at it", function()
  local ns, Store, Pack = setup()
  local greet = build(ns)
  local text = Pack.exportScene(greet.id)
  Store.updateScene(greet.id, { cooldown = 500, channel = "YELL" })
  Store.addLine(greet.id, "A line added after the export")
  Store.addMoment("combat.leave", greet.id)
  truthy(Pack.apply(Pack.plan(text), "replace"))
  local voice = Store.voice()
  eq(#voice.scenes, 2)
  local scene = Store.scene("Greeting")
  eq(scene.cooldown, 12); eq(scene.channel, "EMOTE"); eq(#scene.lines, 3)
  eq(Store.scene(greet.id), nil, "the old scene id is gone")
  eq(voice.wheel.pages[1][1].id, scene.id, "the wheel slot follows the replacement")
  eq(#Store.momentsFor(scene.id), 2, "the pack's moments replace the old ones")
  for _, m in ipairs(voice.moments) do truthy(m.type ~= "combat.leave", "the old moment was replaced") end
end)

test("applying announces the change, resets rotation and rejects unknown modes", function()
  local ns, Store, Pack = setup()
  local greet = build(ns)
  local text = Pack.exportScene(greet.id)
  local seen = {}
  ns.Bus.on("store.changed", function(what, voiceKey) seen[#seen + 1] = what .. ":" .. tostring(voiceKey) end)
  ns.Rotation.next(greet)
  truthy(Pack.apply(Pack.plan(text), "merge"))
  truthy(#seen >= 1, "store.changed was emitted")
  eq(seen[#seen], "voice:" .. Store.voice().key)
  local ok = Pack.apply(Pack.plan(text), "sideways")
  eq(ok, false)
  eq(Pack.apply(nil, "merge"), false)
  eq(Pack.apply({}, "merge"), false)
end)

test("plan changes nothing and describes what would happen", function()
  local ns, Store, Pack = setup()
  local greet = build(ns)
  local text = Pack.exportVoice(Store.voice().key)
  local before = snapshot(ns)
  local changed = 0
  ns.Bus.on("store.changed", function() changed = changed + 1 end)
  local plan = Pack.plan(text)
  eq(changed, 0); eq(snapshot(ns), before)
  eq(plan.kind, "voice"); eq(plan.moments, 4)
  eq(plan.scenes[1].name, "Greeting"); eq(plan.scenes[1].clash, true)
  eq(plan.scenes[2].name, "Battle cry"); eq(plan.scenes[2].clash, true)
  Store.deleteScene(Store.scene("Battle cry").id)
  eq(Pack.plan(text).scenes[2].clash, false)
  Store.addScene("Battle cry")
  eq(Pack.plan(text).scenes[2].clash, true)
end)

test("anything that is not a good pack returns an error and leaves the Store alone", function()
  local ns, Store, Pack = setup()
  build(ns)
  local full = Pack.exportVoice(Store.voice().key)
  local before = snapshot(ns)
  local changed = 0
  ns.Bus.on("store.changed", function() changed = changed + 1 end)
  local cases = {
    "", "hello", full:sub(1, math.floor(#full / 2)), "!Mummer:2!{}", "!Mummer:1!os.exit()",
    string.rep("{", 300000), "!Mummer:1!" .. string.rep("{", 13) .. string.rep("}", 13),
    "!Mummer:1!{}", "!Mummer:1![1,2]", '!Mummer:1!{"kind"="spaceship"}',
    '!Mummer:1!{"kind"="scene"}', '!Mummer:1!{"kind"="scene","scenes"={}}',
    '!Mummer:1!{"kind"="scene","scenes"={1,2,"x"}}', "!Mummer:1!{\"kind\"=\"voice\",\"scenes\"=7}",
  }
  for i, text in ipairs(cases) do
    local ok, plan, err = pcall(Pack.plan, text)
    truthy(ok, "case " .. i .. " threw: " .. tostring(plan))
    eq(plan, nil, "case " .. i); eq(type(err), "string", "case " .. i)
    ok, plan = pcall(Pack.apply, Pack.plan(text), "merge")
    truthy(ok, "apply case " .. i .. " threw"); eq(plan, false)
  end
  eq(changed, 0); eq(snapshot(ns), before)
end)

test("a moment with an unknown type is imported and keeps its type", function()
  local ns, Store, Pack = setup()
  local scene = Store.addScene("Odd")
  Store.addMoment("from.the.future", scene.id, { when = "dusk" })
  local text = Pack.exportScene(scene.id)
  truthy(Pack.apply(Pack.plan(text), "newVoice"))
  local made
  for _, voice in ipairs(Store.voices()) do if voice.key ~= Store.voice().key then made = voice end end
  eq(made.moments[1].type, "from.the.future")
  eq(made.moments[1].filters.when, "dusk")
  eq(made.moments[1].sceneId, made.scenes[1].id)
end)

test("imported data passes the same validation as saved data", function()
  local ns, Store, Pack = setup()
  local hostile = Pack.encode({
    kind = "voice", name = "Hostile", fallbackTarget = 5, wheel = { pages = { { { kind = "scene", scene = "Nowhere" }, { kind = "emote", token = "" }, 7, "x" } } },
    scenes = {
      { name = "Loud", channel = "TELEPATHY", cooldown = 99999, enabled = "yes", emote = 4, tags = { "ok", 5, { 1 } },
        lines = { { text = string.rep("x", 400), enabled = 3 }, { text = "" }, { text = "multi\nline\tfine" }, "junk", { emote = "WAVE" } },
        id = 5, premade = "starter", extra = "ignored" },
      { name = "Mute", lines = { { text = "hello" } } },
      { name = "Test Drive", lines = {} },
      { name = "export", lines = {} },
      { name = "loud", lines = {} },
      "not a scene",
      { name = 12 },
    },
    moments = {
      { type = "combat.enter", scene = "Loud", chance = 5000, cooldown = -4, enabled = "no", icOnly = 1, pinned = "x", filters = "nope", sceneId = 77, id = 3 },
      { type = "combat.leave", scene = "Mute" }, { type = 12 }, "junk", { type = "x", scene = "No such scene" },
    },
  })
  local plan = Pack.plan(hostile)
  truthy(plan, "a hostile pack still plans")
  eq(plan.moments, 3)
  local names = {}
  for _, s in ipairs(plan.scenes) do names[#names + 1] = s.name end
  eq(table.concat(names, "|"), "Loud|Scene Mute|Scene Test Drive|Scene export|loud 2|Scene")
  truthy(Pack.apply(plan, "newVoice"))
  local made
  for _, voice in ipairs(Store.voices()) do if voice.key ~= Store.voice().key then made = voice end end
  eq(made.name, "Hostile"); eq(made.fallbackTarget, "friend")
  local loud = made.scenes[1]
  eq(loud.channel, "SAY"); eq(loud.cooldown, 3600); eq(loud.enabled, true); eq(loud.emote, nil)
  eq(#loud.tags, 1); eq(loud.tags[1], "ok")
  eq(loud.premade, nil); eq(loud.extra, nil)
  eq(#loud.lines, 3)
  eq(#loud.lines[1].text, 255); eq(loud.lines[1].enabled, true)
  eq(loud.lines[2].text, "multi line fine")
  eq(loud.lines[3].emote, "WAVE")
  local m = made.moments[1]
  eq(m.chance, 100); eq(m.cooldown, 0); eq(m.enabled, true); eq(m.icOnly, true); eq(m.pinned, false)
  eq(type(m.filters), "table"); eq(m.sceneId, loud.id); eq(#made.moments, 3)
  eq(made.moments[2].sceneId, made.scenes[2].id, "a moment follows its renamed scene")
  eq(made.moments[3].sceneId, nil)
  for s = 1, 8 do eq(made.wheel.pages[1][s], false) end
  for i = 1, 8 do truthy(made.wheel.pages[1][i] == false) end
  eq(#made.wheel.pages, 1)
end)

test("a pack with duplicate scene names is made unique", function()
  local ns, Store, Pack = setup()
  local text = Pack.encode({ kind = "scene", scenes = { { name = "Hi", lines = {} }, { name = "hi", lines = {} }, { name = "HI", lines = {} } }, moments = {} })
  truthy(Pack.apply(Pack.plan(text), "merge"))
  truthy(Store.scene("Hi")); truthy(Store.scene("hi 2")); truthy(Store.scene("HI 3"))
  eq(#Store.voice().scenes, 3)
end)

test("a voice pack with too many wheel pages keeps ten", function()
  local ns, Store, Pack = setup()
  local pages = {}
  for i = 1, 14 do pages[i] = { false, false, false, false, false, false, false, false } end
  pages[1][2] = { kind = "emote", token = "CHEER" }
  local text = Pack.encode({ kind = "voice", name = "Wide", scenes = {}, moments = {}, wheel = { pages = pages } })
  truthy(Pack.apply(Pack.plan(text), "newVoice"))
  local made
  for _, voice in ipairs(Store.voices()) do if voice.name == "Wide" then made = voice end end
  eq(#made.wheel.pages, 10)
  eq(made.wheel.pages[1][2].token, "CHEER")
end)

-- Slash ----------------------------------------------------------------

test("/mum export emits ui.export with a pack", function()
  local ns, Store, Pack = setup()
  build(ns)
  local got
  ns.Bus.on("ui.export", function(text) got = text end)
  slash("export")
  eq(Pack.decode(got).kind, "voice")
  eq(#printed(), 0)
  slash("export greeting")
  eq(Pack.decode(got).kind, "scene")
  eq(Pack.decode(got).scenes[1].name, "Greeting")
  slash("export Nope")
  eq(printed()[1], ns.L("NO_SCENE", "Nope"))
end)

test("/mum import emits ui.import", function()
  local ns = setup()
  local count = 0
  ns.Bus.on("ui.import", function() count = count + 1 end)
  slash("import")
  eq(count, 1); eq(#printed(), 0)
end)

-- Review fixes -----------------------------------------------------------

test("long runs of spaces cost linear time", function()
  local ns, _, Pack = setup()
  local started = os.clock()
  local pad = '!Mummer:1!{"a"=' .. string.rep(" ", 40000) .. "1}"
  eq(Pack.decode(pad).a, 1)
  local big = '!Mummer:1!{"a"=' .. string.rep(" ", 150000) .. '1,"b"="' .. string.rep("x", 30000) .. '"}'
  eq(Pack.decode(big).a, 1)
  eq(Pack.decode("  " .. string.rep(" ", 150000) .. '!Mummer:1!{"a"=1}' .. string.rep(" ", 30000)).a, 1)
  eq(Pack.decode(string.rep(" ", 190000)), nil)
  truthy(os.clock() - started < 5, "decoding took " .. (os.clock() - started) .. " s")
end)

test("a line of 100,000 spaces then text imports trimmed and cut to 255", function()
  local ns, Store, Pack = setup()
  local started = os.clock()
  local text = Pack.encode({ kind = "scene", scenes = { { name = string.rep(" ", 20000) .. "Padded",
    lines = { { text = string.rep(" ", 100000) .. string.rep("y", 300) .. string.rep(" ", 30000) } } } }, moments = {} })
  truthy(text, "encodes")
  local plan = Pack.plan(text)
  truthy(plan)
  truthy(Pack.apply(plan, "merge"))
  local scene = Store.scene("Padded")
  truthy(scene, "name trimmed")
  eq(scene.lines[1].text, string.rep("y", 255))
  Store.addLine(scene.id, string.rep(" ", 100000) .. "typed" .. string.rep(" ", 100000))
  eq(scene.lines[2].text, "typed")
  eq(ns.Schema.trim("  \t a b \n "), "a b"); eq(ns.Schema.trim("   "), ""); eq(ns.Schema.trim(nil), "")
  truthy(os.clock() - started < 5, "took " .. (os.clock() - started) .. " s")
end)

test("a wheel slot follows its scene when the scene is renamed on import", function()
  local ns, Store, Pack = setup()
  local long = string.rep("n", 80)
  local text = Pack.encode({ kind = "voice", name = "Renamed", moments = {},
    scenes = { { name = "Mute", lines = {} }, { name = "Dup", lines = {} }, { name = "dup", lines = {} },
      { name = long, lines = {} }, { name = "Tab\there", lines = {} } },
    wheel = { pages = { { false, false, { kind = "scene", scene = "Mute" }, { kind = "scene", scene = "dup" },
      { kind = "scene", scene = long }, { kind = "scene", scene = "Tab\there" }, { kind = "scene", scene = "Missing" }, false } } } })
  truthy(Pack.apply(Pack.plan(text), "newVoice"))
  local made
  for _, voice in ipairs(Store.voices()) do if voice.name == "Renamed" then made = voice end end
  local page = made.wheel.pages[1]
  eq(made.scenes[1].name, "Scene Mute")
  eq(page[3].id, made.scenes[1].id)
  eq(page[4].id, made.scenes[2].id, "the first of the duplicates")
  eq(page[5].id, made.scenes[4].id, "a cut name")
  eq(page[6].id, made.scenes[5].id, "a control-stripped name")
  eq(page[7], false)
end)

test("export that produces nothing prints a fallback, not nil", function()
  local ns = setup()
  ns.Pack.exportVoice = function() return nil end
  slash("export")
  eq(printed()[1], ns.L("EXPORT_FAILED"))
end)

test("thousands of same-named scenes import in linear time", function()
  local ns, Store, Pack = setup()
  local scenes = {}
  for i = 1, 500 do scenes[i] = { name = "A", lines = {} } end   -- the most a pack may hold
  local text = Pack.encode({ kind = "scene", scenes = scenes, moments = {} })
  local started = os.clock()
  local plan = Pack.plan(text)
  eq(#plan.scenes, 500); eq(plan.scenes[500].name, "A 500")
  truthy(Pack.apply(plan, "merge"))
  eq(#Store.voice().scenes, 500)
  for _ = 1, 7 do truthy(Pack.apply(Pack.plan(text), "merge")) end
  eq(#Store.voice().scenes, 4000)
  eq(Store.voice().scenes[4000].name, "A 500 8")
  truthy(os.clock() - started < 15, "took " .. (os.clock() - started) .. " s")
end)

test("a pack over 500 scenes, 200 lines a scene or 2,000 moments is refused; a long moment type is damaged", function()
  local ns, Store, Pack = setup()
  local function scenesOf(n, lines)
    local list = {}
    for i = 1, n do
      list[i] = { name = "S" .. i, lines = {} }
      for j = 1, lines or 1 do list[i].lines[j] = { text = "x" } end
    end
    return list
  end
  local function plan(t) return Pack.plan(Pack.encode(t)) end
  truthy(plan({ kind = "voice", scenes = scenesOf(500), moments = {} }))
  local _, err = plan({ kind = "voice", scenes = scenesOf(501), moments = {} })
  eq(err, ns.L("PACK_TOO_MANY"))
  truthy(plan({ kind = "scene", scenes = scenesOf(1, 200), moments = {} }))
  _, err = plan({ kind = "scene", scenes = scenesOf(1, 201), moments = {} })
  eq(err, ns.L("PACK_TOO_MANY"))
  local moments = {}
  for i = 1, 2001 do moments[i] = { type = "combat.enter", scene = "S1" } end
  _, err = plan({ kind = "scene", scenes = scenesOf(1), moments = moments })
  eq(err, ns.L("PACK_TOO_MANY"))
  moments[2001] = nil
  truthy(plan({ kind = "scene", scenes = scenesOf(1), moments = moments }))
  _, err = plan({ kind = "scene", scenes = scenesOf(1), moments = { { type = string.rep("t", 65), scene = "S1" } } })
  eq(err, ns.L("PACK_DAMAGED"))
  truthy(plan({ kind = "scene", scenes = scenesOf(1), moments = { { type = string.rep("t", 64), scene = "S1" } } }))
  eq(#Store.voice().scenes, 0, "nothing applied")
end)

test("the fallback target and neutral honorific are cleaned as lines are", function()
  local ns, Store, Pack = setup()
  local plan = assert(Pack.plan(Pack.encode({ kind = "voice", name = "V", scenes = {}, moments = {},
    fallbackTarget = "  my\nfriend\t ", neutralHonorific = string.rep("x", 400) })))
  eq(plan.data.fallbackTarget, "my friend")
  eq(#plan.data.neutralHonorific, 32, "at most a word's 32 bytes, as the window keeps it")
  plan = assert(Pack.plan(Pack.encode({ kind = "voice", name = "V", scenes = {}, moments = {}, fallbackTarget = " \n " })))
  eq(plan.data.fallbackTarget, nil, "an empty one keeps the voice's own")
  truthy(Pack.apply(plan, "newVoice"))
end)

test("filter strings are capped at 255 bytes on import and on repair", function()
  local ns = setup()
  local text = ns.Pack.encode({ kind = "scene", scenes = { { name = "Long", lines = { { text = "hi" } } } },
    moments = { { type = "spell.cast", scene = "Long", filters = { spell = string.rep("(", 8000) } } } })
  local plan = assert(ns.Pack.plan(text))
  eq(#plan.data.moments[1].filters.spell, 255)
  local db = { voices = { v1 = { name = "V", scenes = {}, moments = { { id = 1, type = "spell.cast", filters = { spell = string.rep("x", 1000) } } } } } }
  local repaired = ns.Schema.repair(db)
  eq(#repaired.voices.v1.moments[1].filters.spell, 255)
end)

test("an imported pack's dialect channels, rules, names and tags are cleaned as the window's edits are", function()
  local ns, Store, Pack = setup()
  local many = {}
  for i = 1, 1100 do many[i] = { from = "w" .. i, to = "x" } end
  local plan = assert(Pack.plan(Pack.encode({ kind = "voice", name = "|cffff0000Red|r voice",
    dialectChannels = { say = false, emote = "yes", junk = true, nested = { a = 1 } },
    dialectWords = { { from = "|Hitem:1|hhi|h", to = "a|b" } }, dialectSounds = many,
    dialectCustomName = string.rep("c", 50),
    scenes = { { name = "|cff00ff00Green|r scene", tags = { "|Tx:0|ttag", "  ", 5 }, lines = { { text = "hi" } } } },
    moments = {} })))
  local d = plan.data
  eq(d.name, "Red voice")
  eq(d.dialectChannels.say, false); eq(d.dialectChannels.emote, nil); eq(d.dialectChannels.junk, nil)
  eq(d.dialectChannels.nested, nil)
  eq(d.dialectWords[1].from, "hi"); eq(d.dialectWords[1].to, "ab")
  eq(#d.dialectSounds, 1000)
  eq(#d.dialectCustomName, 32)
  eq(d.scenes[1].name, "Green scene")
  eq(#d.scenes[1].tags, 1); eq(d.scenes[1].tags[1], "tag")
  truthy(Pack.apply(plan, "newVoice"))
end)

test("an imported scene name stays within 64 bytes when it is numbered or kept off a command word", function()
  local ns, Store, Pack = setup()
  local long = string.rep("a", 70)
  local reserved = "mute " .. string.rep("b", 59)
  local plan = assert(Pack.plan(Pack.encode({ kind = "scene", moments = {},
    scenes = { { name = long, lines = {} }, { name = long .. "x", lines = {} }, { name = reserved, lines = {} } } })))
  local s = plan.data.scenes
  eq(s[1].name, string.rep("a", 64))
  eq(s[2].name, string.rep("a", 62) .. " 2", "the number fits within the limit")
  truthy(#s[3].name <= 64, "the added word fits within the limit")
  eq(s[3].name:sub(1, 11), "Scene mute ")
  truthy(Pack.apply(plan, "merge"))
  eq(#Store.voice().scenes, 3)
  eq(Store.scene(string.rep("a", 62) .. " 2").name, string.rep("a", 62) .. " 2")
end)

test("an old pack's one-box dialect keeps one rule per row, as the window keeps it", function()
  local ns, Store, Pack = setup()
  local plan = assert(Pack.plan(Pack.encode({ kind = "voice", name = "Old", scenes = {}, moments = {},
    dialectCustom = "friend = pal\nhello = ahoy\r\nyes = aye" })))
  local rules = ns.Dialect.parseRules(plan.data.dialectCustom)
  eq(#rules, 3)
  eq(rules[1].to, "pal"); eq(rules[2].from, "hello"); eq(rules[3].to, "aye")
  truthy(Pack.apply(plan, "newVoice"))
end)

-- Scene icons, RP Currently, slot icons, page names and favorite keys in a pack -----------------

test("an exported voice carries scene icons, RP Currently, slot icons and page names", function()
  local ns, Store, Pack = setup()
  local greet = build(ns)
  Store.updateScene(greet.id, { icon = "Interface\\Icons\\INV_Drink_05", currently = "Pouring drinks" })
  Store.setSlotIcon(1, 3, 132089)
  Store.setPageName(2, "Battle")
  local text = Pack.exportVoice(Store.voice().key)
  local plan = assert(Pack.plan(text))
  truthy(Pack.apply(plan, "newVoice"))
  local voice = Store.voice()
  local scene
  for _, s in ipairs(voice.scenes) do if s.name == "Greeting" then scene = s end end
  eq(scene.icon, "Interface\\Icons\\INV_Drink_05")
  eq(scene.currently, "Pouring drinks")
  eq(voice.wheel.pages[1][3].icon, 132089)
  eq(voice.wheel.names[1], false); eq(voice.wheel.names[2], "Battle")
  eq(Store.pageName(2), "Battle")
end)

test("a pack's icon and Currently text are checked as a stranger's are", function()
  local ns, Store, Pack = setup()
  local text = Pack.encode({ kind = "scene", scenes = { {
    name = "Toast", lines = { { text = "Cheers" } }, icon = "Bad|cffff0000icon", currently = "|cffff0000Red|r\nnews",
  } }, moments = {} })
  local plan = assert(Pack.plan(text))
  truthy(Pack.apply(plan, "merge"))
  local scene = Store.scene("Toast")
  eq(scene.icon, nil, "an icon with escape codes is dropped")
  eq(scene.currently, "Red news", "escape codes and line breaks go")
end)

test("replacing a scene keeps its favorite key, its Most used count, and its icon when the pack has none", function()
  local ns, Store, Pack = setup()
  local greet = build(ns)
  local text = Pack.exportScene(greet.id)   -- exported before the icon was chosen
  Store.updateScene(greet.id, { icon = "Interface\\Icons\\INV_Drink_05", currently = "Pouring drinks" })
  truthy(Store.setSceneKey(1, greet.id))
  Store.countUse("scene", greet.id); Store.countUse("scene", greet.id)
  truthy(Pack.apply(Pack.plan(text), "replace"))
  local scene = Store.scene("Greeting")
  truthy(scene.id ~= greet.id)
  eq(Store.sceneKeys()[1], scene.id, "the favorite key follows the replacement")
  eq(Store.usage().scenes[scene.id], 2, "so does the Most used count")
  eq(Store.usage().scenes[greet.id], nil)
  eq(scene.icon, "Interface\\Icons\\INV_Drink_05", "a pack with no icon keeps the scene's own")
  eq(scene.currently, "Pouring drinks")
end)

test("an export a pack could not carry is refused, naming the limit, and every other export imports", function()
  local ns, Store, Pack = setup()
  local scene = Store.addScene("Many")
  local rows = {}
  for i = 1, 201 do rows[i] = "Line number " .. i end
  Store.addLines(scene.id, table.concat(rows, "\n"))
  eq(#Store.scene("Many").lines, 201)
  local text, err = Pack.exportScene(scene.id)
  truthy(text == nil, "a scene of 201 lines is not exported")
  eq(err, ns.L("PACK_EXPORT_LINES", "Many", 201))
  text, err = Pack.exportVoice(Store.voice().key)
  truthy(text == nil, "not exported"); eq(err, ns.L("PACK_EXPORT_LINES", "Many", 201))
  printed()
  slash("export Many")
  local out = printed()
  eq(out[#out], ns.L("PACK_EXPORT_LINES", "Many", 201), "the player is told why")
  Store.deleteLine(scene.id, Store.scene("Many").lines[201].id)
  text = assert(Pack.exportScene(scene.id), "200 lines go")
  truthy(Pack.plan(text), "and import")
  -- Long lines: each scene fits, the voice is over the size a pack may be.
  local long = string.rep("x", 250)
  for i = 1, 9 do
    local big = Store.addScene("Big " .. i)
    local r = {}
    for j = 1, 100 do r[j] = long end
    Store.addLines(big.id, table.concat(r, "\n"))
  end
  text, err = Pack.exportVoice(Store.voice().key)
  truthy(text == nil, "not exported"); eq(err, ns.L("PACK_EXPORT_BYTES"))
  text = assert(Pack.exportScene(Store.scene("Big 1").id))
  truthy(Pack.plan(text), "one of its scenes still goes alone")
end)

test("an export with more scenes or moments than a pack carries is refused", function()
  local ns, Store, Pack = setup()
  local voice = Store.voice()
  for i = 1, 501 do voice.scenes[i] = { id = 10000 + i, name = "S" .. i, lines = {}, channel = "SAY", enabled = true, tags = {} } end
  local text, err = Pack.exportVoice(voice.key)
  truthy(text == nil, "not exported"); eq(err, ns.L("PACK_EXPORT_SCENES", 501))
  for i = 2, 501 do voice.scenes[i] = nil end
  for i = 1, 2001 do voice.moments[i] = { id = 20000 + i, type = "combat.enter", sceneId = 10001, chance = 30, cooldown = 60, enabled = true, filters = {} } end
  text, err = Pack.exportVoice(voice.key)
  truthy(text == nil, "not exported"); eq(err, ns.L("PACK_EXPORT_MOMENTS", 2001))
  voice.moments[2001] = nil
  text = assert(Pack.exportVoice(voice.key))
  truthy(Pack.plan(text), "2,000 moments go and import")
end)

test("a pack's script text that reads as a slash command never becomes one", function()
  local ns, Store, Pack = setup()
  local pack = Pack.encode({ kind = "scene", scenes = { { name = "Dice", lines = { { text = "hi" } },
    script = { { wait = 0, command = "/evil wipe" }, { wait = 1, text = "/evil wipe all" }, { wait = 0, text = "  /evil  " },
               { wait = 0, text = "5 /evil now" }, { wait = 0, text = "fine\n/evil wipe" }, { wait = 2, text = "Well met" },
               { wait = 0, emote = "WAVE" } } } } })
  local plan = assert(Pack.plan(pack))
  truthy(Pack.apply(plan, "merge"))
  local scene = Store.scene("Dice")
  local reparsed = ns.Speaker.parseScript(ns.Speaker.scriptText(scene.script))
  for _, step in ipairs(reparsed) do eq(step.command, nil, "no command once the script box is saved") end
  local texts = {}
  for _, step in ipairs(reparsed) do if step.text then texts[#texts + 1] = step.text end end
  eq(table.concat(texts, "|"), "fine /evil wipe|Well met", "plain text stays, on one row")
  eq(reparsed[#reparsed].emote, "WAVE", "an emote step stays")
end)

test("a pack's emote tokens are checked, and its fallback words kept to a word's length", function()
  local ns, Store, Pack = setup()
  local pack = Pack.encode({ kind = "voice", name = "X", fallbackTarget = string.rep("a", 200), neutralHonorific = "mate",
    scenes = { { name = "S", emote = "WAVE|cff", lines = { { text = "hi", emote = "<script>" }, { text = "ho", emote = "BOW" } } } },
    wheel = { pages = { { { kind = "emote", token = "not a token |cff" }, { kind = "emote", token = "DANCE" } } } } })
  local plan = assert(Pack.plan(pack))
  truthy(Pack.apply(plan, "newVoice"))
  local voice
  for _, v in ipairs(Store.voices()) do if v.name == "X" then voice = v end end
  eq(#voice.fallbackTarget, 32); eq(voice.neutralHonorific, "mate")
  eq(voice.scenes[1].emote, nil, "a scene emote that is no token goes")
  eq(voice.scenes[1].lines[1].emote, nil, "so does a line's")
  eq(voice.scenes[1].lines[2].emote, "BOW")
  eq(voice.wheel.pages[1][1], false, "a wheel slot whose token is no token is empty")
  eq(voice.wheel.pages[1][2].token, "DANCE")
  -- Saved data is repaired the same way.
  local db = { voices = { v = { fallbackTarget = string.rep("b", 100), neutralHonorific = "x y",
    scenes = { { id = 1, name = "S", emote = "a b", lines = { { id = 2, text = "hi", emote = "%%" } } } },
    wheel = { pages = { { { kind = "emote", token = "bad token" }, { kind = "emote", token = "WAVE" } } } } } }, chars = {}, settings = {} }
  ns.Schema.repair(db, {})
  local v = db.voices.v
  eq(#v.fallbackTarget, 32); eq(v.neutralHonorific, "x y")
  eq(v.scenes[1].emote, nil); eq(v.scenes[1].lines[1].emote, nil)
  eq(v.wheel.pages[1][1], false); eq(v.wheel.pages[1][2].token, "WAVE")
end)

test("a voice pack's tongue name loses its brackets", function()
  local ns, Store, Pack = setup()
  local raw = { kind = "voice", name = "V", scenes = {}, tongueOn = true, tongueName = "[Bad]Name", tongueWords = { "alpha" } }
  local plan = Pack.plan(Pack.encode(raw))
  truthy(plan ~= nil)
  eq(plan.data.tongueName, "BadName")
  truthy(Pack.apply(plan, "newVoice"))
  local made
  for _, voice in ipairs(Store.voices()) do if voice.key ~= Store.voice().key then made = voice end end
  eq(made.tongueName, "BadName")
  eq(made.tongueOn, true)
end)

test("pack export and import preserve echoGesture, remap replies on replace, and keep default dialectChannels on older packs", function()
  local ns, Store, Pack = setup()
  local listener = Store.addScene("Listener")
  local answer = Store.addScene("Answer")
  Store.updateScene(answer.id, { echoGesture = false })
  Store.addLine(answer.id, "Hello!")
  assert(Store.addReply(listener.id, "hi", answer.id))
  local exported = assert(Pack.exportScene(answer.id))
  local plan = assert(Pack.plan(exported))
  truthy(Pack.apply(plan, "replace"))
  local replaced = Store.scene("Answer")
  eq(replaced.echoGesture, false, "echoGesture = false survives export/import")
  eq(Store.scene("Listener").replies[1].sceneId, replaced.id, "reply points at the replacement scene")

  -- An older pack without echoGesture or dialectChannels keeps the defaults.
  local older = Pack.encode({
    kind = "voice", name = "OldVoice", dialect = "troll",
    scenes = { { name = "Greet", lines = { { text = "Hi" } } } },
  })
  truthy(Pack.apply(assert(Pack.plan(older)), "newVoice"))
  local made
  for _, v in ipairs(Store.voices()) do if v.name == "OldVoice" then made = v end end
  eq(made.scenes[1].echoGesture, true)
  eq(made.dialectChannels.say, true)
  eq(made.dialectChannels.group, true)
end)
