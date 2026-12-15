local function setup()
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-TestRealm")
  return ns
end

local TABLE = {
  spell     = { quiet = { 15, 180 },  moderate = { 25, 90 },   chatty = { 40, 45 } },
  combat    = { quiet = { 20, 120 },  moderate = { 30, 60 },   chatty = { 50, 30 } },
  gather    = { quiet = { 25, 180 },  moderate = { 35, 120 },  chatty = { 50, 60 } },
  place     = { quiet = { 100, 600 }, moderate = { 100, 300 }, chatty = { 100, 120 } },
  target    = { quiet = { 25, 180 },  moderate = { 40, 90 },   chatty = { 60, 45 } },
  social    = { quiet = { 40, 120 },  moderate = { 60, 60 },   chatty = { 80, 30 } },
  alarm     = { quiet = { 50, 120 },  moderate = { 75, 60 },   chatty = { 100, 30 } },
  routine   = { quiet = { 10, 300 },  moderate = { 20, 120 },  chatty = { 35, 60 } },
  milestone = { quiet = { 100, 0 },   moderate = { 100, 0 },   chatty = { 100, 0 } },
}

test("every row of the preset table holds exactly", function()
  local ns = setup()
  local count = 0
  for family, row in pairs(TABLE) do
    for preset, want in pairs(row) do
      local got = ns.Pacing.presets[preset][family]
      eq(got.chance, want[1], family .. " " .. preset .. " chance")
      eq(got.cooldown, want[2], family .. " " .. preset .. " cooldown")
      eq(got.everyDistrict, family == "place" and preset == "chatty", family .. " " .. preset .. " district")
      count = count + 1
    end
  end
  eq(count, 27)
end)

test("a preset gives a spell moment its numbers whatever its own are", function()
  local ns = setup()
  local moment = { chance = 77, cooldown = 5, pinned = false }
  local def = { family = "spell" }
  for preset, want in pairs({ moderate = { 25, 90 }, quiet = { 15, 180 }, chatty = { 40, 45 } }) do
    ns.Pacing.set(preset)
    local chance, cooldown, district = ns.Pacing.timing(moment, def)
    eq(chance, want[1], preset); eq(cooldown, want[2], preset); eq(district, false, preset)
  end
end)

test("custom, a pinned moment and a def without a family keep the moment's own numbers", function()
  local ns = setup()
  local moment = { chance = 77, cooldown = 5, pinned = false }
  ns.Pacing.set("custom")
  local chance, cooldown, district = ns.Pacing.timing(moment, { family = "spell" })
  eq(chance, 77); eq(cooldown, 5); eq(district, false)
  for _, preset in ipairs({ "quiet", "moderate", "chatty" }) do
    ns.Pacing.set(preset)
    chance, cooldown = ns.Pacing.timing({ chance = 12, cooldown = 3, pinned = true }, { family = "spell" })
    eq(chance, 12, preset); eq(cooldown, 3, preset)
    chance, cooldown = ns.Pacing.timing(moment, {})
    eq(chance, 77, preset); eq(cooldown, 5, preset)
    chance, cooldown, district = ns.Pacing.timing(moment, { family = "nonsense" })
    eq(chance, 77, preset); eq(cooldown, 5, preset); eq(district, false, preset)
  end
end)

test("milestone is 100 / 0 in every preset and place goes to every district only on chatty", function()
  local ns = setup()
  local moment = { chance = 30, cooldown = 60, pinned = false }
  for _, preset in ipairs({ "quiet", "moderate", "chatty" }) do
    ns.Pacing.set(preset)
    local chance, cooldown = ns.Pacing.timing(moment, { family = "milestone" })
    eq(chance, 100, preset); eq(cooldown, 0, preset)
    local _, _, district = ns.Pacing.timing(moment, { family = "place" })
    eq(district, preset == "chatty", preset)
  end
end)

test("set validates the name, stores it and announces it", function()
  local ns = setup()
  local heard = {}
  ns.Bus.on("pacing.changed", function(name) heard[#heard + 1] = name end)
  eq(ns.Pacing.set("chatty"), true)
  eq(ns.Store.settings().pacing, "chatty"); eq(ns.Pacing.current(), "chatty")
  eq(ns.Pacing.set("loud"), false)
  eq(ns.Pacing.set(nil), false)
  eq(ns.Store.settings().pacing, "chatty")
  eq(#heard, 1); eq(heard[1], "chatty")
end)

test("the schema defaults an unknown pacing to moderate and a non-boolean pinned to false", function()
  local ns = fresh()
  local db = ns.Store.load({ settings = { pacing = "frantic" } }, {}, "Aria-TestRealm")
  eq(ns.Store.settings().pacing, "moderate")
  printed()
  local scene = ns.Store.addScene("A")
  local moment = ns.Store.addMoment("t.x", scene.id)
  moment.pinned = "yes"
  local repaired = ns.Schema.repair(db)
  eq(repaired.voices[ns.Store.voice().key].moments[1].pinned, false)
end)

test("the chatter refill rate is the preset's under a preset and the player's percent under custom", function()
  local ns = setup()
  local function near(actual, want, what) truthy(math.abs(actual - want) < 1e-9, what .. ": " .. tostring(actual) .. " ~= " .. want) end
  near(ns.Pacing.earnRate(), 0.025, "moderate, the default")
  for preset, want in pairs({ quiet = 0.010, moderate = 0.025, chatty = 0.050 }) do
    ns.Pacing.set(preset)
    near(ns.Pacing.earnRate(), want, preset)
  end
  ns.Pacing.set("custom")
  near(ns.Pacing.earnRate(), 0.06, "custom starts at the fastest refill (100%)")
  local heard = {}
  ns.Bus.on("pacing.changed", function(name) heard[#heard + 1] = name end)
  eq(ns.Pacing.setChatterRate(40), true)
  eq(ns.Store.settings().globalChance, 40); near(ns.Pacing.earnRate(), 0.024, "40% of the fastest")
  eq(#heard, 1, "setting it announces the pacing")
  eq(ns.Pacing.setChatterRate(250), true); near(ns.Pacing.earnRate(), 0.06, "held to 100")
  eq(ns.Pacing.setChatterRate(-5), true); near(ns.Pacing.earnRate(), 0, "held to 0")
  for _, bad in ipairs({ "40", true, 0 / 0, 1 / 0 }) do
    eq(ns.Pacing.setChatterRate(bad), false)
    near(ns.Pacing.earnRate(), 0, "a refused value changes nothing")
  end
  eq(ns.Pacing.setChatterRate(nil), false)
  eq(ns.Pacing.setChatterRate(40), true)
  ns.Pacing.set("quiet"); near(ns.Pacing.earnRate(), 0.010, "the preset's, not the player's")
  ns.Pacing.set("custom"); near(ns.Pacing.earnRate(), 0.024, "the player's own kept for custom")
end)

test("priority follows the family unless the moment chooses its own, and costs follow priority", function()
  local ns = setup()
  eq(ns.Pacing.priorityOf({}, { family = "alarm" }), "urgent")
  eq(ns.Pacing.priorityOf({}, { family = "milestone" }), "urgent")
  eq(ns.Pacing.priorityOf({}, { family = "routine" }), "ambient")
  eq(ns.Pacing.priorityOf({}, { family = "social" }), "normal")
  eq(ns.Pacing.priorityOf({}, { family = "spell" }), "normal")
  eq(ns.Pacing.priorityOf({}, nil), "normal")
  eq(ns.Pacing.priorityOf({ priority = "ambient" }, { family = "alarm" }), "ambient", "the moment's own wins")
  eq(ns.Pacing.priorityOf({ priority = "urgent" }, { family = "routine" }), "urgent")
  eq(ns.Pacing.priorityOf({ priority = "sometimes" }, { family = "routine" }), "ambient", "an unknown choice follows the family")
  eq(ns.Pacing.cost("urgent"), 0); eq(ns.Pacing.cost("normal"), 0.5); eq(ns.Pacing.cost("ambient"), 1)
  eq(ns.Pacing.cost("sometimes"), 0.5, "an unknown priority costs like Normal")
  eq(ns.Pacing.cost("normal", { autoAttack = true }), 2, "an auto attack costs four ordinary lines")
  eq(ns.Pacing.cost("ambient", { autoAttack = true }), 2)
  eq(ns.Pacing.cost("urgent", { autoAttack = true }), 0, "an urgent moment stays free")
  eq(ns.Pacing.cost("normal", {}), 0.5)
  eq(ns.Pacing.BUCKET_CAP, 3)
end)

test("pace sets the preset and prints it; no or a bad argument prints the current one and the choices", function()
  local ns = setup()
  SlashCmdList.MUMMER("pace chatty")
  eq(ns.Store.settings().pacing, "chatty")
  eq(printed()[1], ns.L("SLASH_PACE_NOW", "chatty"))
  SlashCmdList.MUMMER("pace QUIET")
  eq(ns.Store.settings().pacing, "quiet")
  printed()
  SlashCmdList.MUMMER("pace")
  eq(printed()[1], ns.L("SLASH_PACE_CURRENT", "quiet", "quiet, moderate, chatty, custom"))
  SlashCmdList.MUMMER("pace loudest")
  eq(ns.Store.settings().pacing, "quiet")
  eq(printed()[1], ns.L("SLASH_PACE_CURRENT", "quiet", "quiet, moderate, chatty, custom"))
  eq(#sent(), 0)
end)
