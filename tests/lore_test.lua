-- Zone lore: the tales, the {lore} variable, the Local lore starter scene and /mum lore.
local function load()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  return ns
end

test("every zone has three short one-line tales", function()
  local ns = load()
  local zones = 0
  for zone, tales in pairs(ns.Data.Lore.enUS) do
    zones = zones + 1
    eq(#tales, 3, zone)
    for _, tale in ipairs(tales) do
      truthy(#tale <= 255, zone)
      truthy(not tale:find("[\r\n|{}]"), zone)
    end
  end
  truthy(zones >= 70)
end)

test("a zone's tales take turns, never the same one twice running", function()
  local ns = load()
  ns.random = function() return 1 end
  local first = ns.Lore.tale("Westfall")
  local second = ns.Lore.tale("Westfall")
  truthy(first and second)
  truthy(first ~= second)
  eq(ns.Lore.tale("Nowhere At All"), nil)
  eq(ns.Lore.has("Westfall"), true)
end)

test("{lore} tells a tale of the zone you stand in, and is empty where there are none", function()
  local ns = load()
  MOCK.WORLD.zone = "Elwynn Forest"
  local text = ns.Variables.resolve("{lore}", {})
  local found = false
  for _, tale in ipairs(ns.Data.Lore.enUS["Elwynn Forest"]) do if tale == text then found = true end end
  truthy(found, text)
  MOCK.WORLD.zone = "Nowhere At All"
  eq(ns.Variables.resolve("{lore}", {}), "")
end)

test("/mum lore prints a tale and /mum lore say tells it in /say", function()
  local ns = load()
  MOCK.WORLD.zone = "Westfall"
  printed()
  ns.Slash.handle("lore")
  truthy(table.concat(printed(), "\n"):find("^Westfall: "))
  eq(#sent(), 0)
  ns.Slash.handle("lore say")
  local out = sent()
  eq(#out, 1)
  eq(out[1].channel, "SAY")
  MOCK.WORLD.zone = "Nowhere At All"
  ns.Slash.handle("lore")
  truthy(table.concat(printed(), "\n"):find("no tales of Nowhere At All", 1, true))
end)

test("/mum lore say while the game has chat locked tells nothing and marks no tale heard", function()
  local ns = load()
  MOCK.WORLD.zone = "Westfall"
  ns.Client.chatLocked = function() return true end
  printed()
  ns.Slash.handle("lore say")
  eq(#sent(), 0)
  truthy(table.concat(printed(), "\n"):find(ns.L("SLASH_LORE_LOCKED"), 1, true))
  local heard = ns.Store.settings().loreHeard
  eq(next(heard or {}), nil, "no tale was marked heard")
end)

test("a preview of a {lore} line marks no tale as heard; saying it does", function()
  local ns = load()
  MOCK.WORLD.zone = "Elwynn Forest"
  local scene = ns.Store.addScene("Tale")
  ns.Store.addLine(scene.id, "{lore}")
  local text = ns.Speaker.preview(scene, {})
  truthy(text and text ~= "", "the preview tells a tale")
  eq(ns.Store.loreHeard()["Elwynn Forest"], nil, "a preview is not hearing it")
  ns.Variables.resolve("{lore}", {})
  eq(#ns.Store.loreHeard()["Elwynn Forest"], 1, "said, it is heard")
end)

test("a script whose first step is a {lore} tale says the tale it logs, and hears one", function()
  local ns = load()
  speakAtOnce(ns)
  MOCK.WORLD.zone = "Elwynn Forest"
  local n = 0
  ns.random = function(m) n = n + 1 return ((n - 1) % m) + 1 end   -- a different pick each time
  local scene = ns.Store.addScene("Story")
  ns.Store.updateScene(scene.id, { script = { { text = "{lore}" } } })
  local outcome, text = ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true })
  advance(1)
  local said = sent()
  eq(#said, 1)
  eq(said[1].text, text, "the tale said is the tale reported")
  eq(#ns.Store.loreHeard()["Elwynn Forest"], 1, "one tale told, one heard")
end)

test("a {lore} line held for a key press marks its tale heard only once it is said", function()
  local ns = load()
  MOCK.WORLD.zone = "Elwynn Forest"
  local scene = ns.Store.addScene("Tale")
  ns.Store.addLine(scene.id, "{lore}")
  eq(ns.Speaker.play(ns.Store.scene(scene.id), {}, {}), "primed")
  eq(ns.Store.loreHeard()["Elwynn Forest"], nil, "waiting is not hearing it")
  ns.Prime.clear()
  eq(ns.Store.loreHeard()["Elwynn Forest"], nil, "dropped unsaid, it is still unheard")
  eq(ns.Speaker.play(ns.Store.scene(scene.id), {}, {}), "primed")
  ns.Prime.flush()
  eq(#sent(), 1)
  eq(#ns.Store.loreHeard()["Elwynn Forest"], 1, "said, it is heard")
  -- A script's later step, too.
  MOCK.WORLD.zone = "Westfall"
  ns.Store.updateScene(scene.id, { script = { { text = "Listen." }, { wait = 1, text = "{lore}" } } })
  ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true })
  advance(1)
  truthy(ns.Prime.pending())
  ns.Prime.clear()
  eq(ns.Store.loreHeard()["Westfall"], nil, "the step dropped unsaid is unheard")
  ns.Speaker.play(ns.Store.scene(scene.id), {}, { hardware = true })
  advance(1)
  ns.Prime.flush()
  eq(#ns.Store.loreHeard()["Westfall"], 1)
end)
