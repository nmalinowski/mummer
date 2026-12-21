-- Travel and target moments. Each test drives the mocked client events and polls, and checks what
-- the detector handed to Moments.fire.

local function setup(only, pacing)
  local ns = fresh()
  speakAtOnce(ns)
  ns.Store.load({}, {}, "Aria-TestRealm")
  ns.random = function() return 1 end
  ns.Pacing.set(pacing or "custom")
  local scene = ns.Store.addScene("Greeting")
  ns.Store.addLine(scene.id, "Hello there")
  local calls, real = {}, ns.Moments.fire
  ns.Moments.fire = function(momentType, ctx, match)
    -- self.login is timed from the same initial entry the travel tests drive; it is not a travel call.
    if (not only and momentType ~= "self.login") or only == momentType then calls[#calls + 1] = { type = momentType, ctx = ctx, match = match } end
    return real(momentType, ctx, match)
  end
  return ns, scene, calls
end

local function add(ns, scene, kind, filters, fields)
  local m = ns.Store.addMoment(kind, scene.id, filters)
  local update = { chance = 100, cooldown = 0 }
  for k, v in pairs(fields or {}) do update[k] = v end
  ns.Store.updateMoment(m.id, update)
  return m
end

local function present(ns, momentType)
  for _, def in ipairs(ns.Moments.types()) do if def.type == momentType then return true end end
  return false
end

local function enter(initial, reloading)
  fire("PLAYER_ENTERING_WORLD", initial == true, reloading == true)
  advance(6)
end

local ALL = { "travel.zone", "travel.rest", "travel.mount", "travel.dismount", "travel.flight", "travel.swim",
  "travel.instance", "travel.hearth", "travel.steps", "target.npc", "target.rpFirst" }

test("every def has the pacing family the table gives, a label and a group", function()
  local ns = setup()
  local families = { ["travel.zone"] = "place", ["travel.rest"] = "place", ["travel.mount"] = "routine",
    ["travel.dismount"] = "routine", ["travel.flight"] = "routine", ["travel.swim"] = "routine",
    ["travel.instance"] = "milestone", ["travel.hearth"] = "milestone", ["travel.steps"] = "milestone",
    ["target.npc"] = "target", ["target.rpFirst"] = "target" }
  for momentType, family in pairs(families) do
    local def = ns.Moments.def(momentType)
    truthy(def, momentType .. " is defined")
    eq(def.family, family, momentType)
    truthy(def.group and def.label, momentType .. " group and label")
    truthy(ns.L(def.label) ~= def.label, momentType .. " label is in the locale")
    for _, f in ipairs(def.filters or {}) do truthy(ns.L(f.label) ~= f.label, momentType .. " filter " .. f.key .. " label") end
  end
  eq(ns.Moments.def("travel.rest").tags[1], "rest")
  eq(ns.Moments.def("target.rpFirst").tags[1], "friendlyTarget")
end)

test("every def is available on retail and the five other flavours", function()
  for _, flavor in ipairs({ "retail", "era", "tbc", "wrath", "mop", "forever" }) do
    MOCK.flavor = flavor
    local ns = setup()
    for _, momentType in ipairs(ALL) do eq(present(ns, momentType), true, flavor .. " " .. momentType) end
    eq(#printed(), 0, flavor)
  end
end)

test("a def whose event or API the client lacks is unavailable and nothing errors", function()
  MOCK.rejected = { PLAYER_UPDATE_RESTING = true, HEARTHSTONE_BOUND = true, PLAYER_TARGET_CHANGED = true }
  local ns = setup()
  eq(present(ns, "travel.rest"), false)
  eq(present(ns, "travel.hearth"), false)
  eq(present(ns, "target.npc"), false)
  eq(present(ns, "target.rpFirst"), true, "a roleplayer is met by an emote or words, not a target change")
  MOCK.rejected = { CHAT_MSG_TEXT_EMOTE = true }
  eq(present(setup(), "target.rpFirst"), false)
  MOCK.rejected = { PLAYER_UPDATE_RESTING = true, HEARTHSTONE_BOUND = true, PLAYER_TARGET_CHANGED = true }
  eq(present(ns, "travel.zone"), true)
  MOCK.rejected = { ZONE_CHANGED_NEW_AREA = true }
  eq(present(setup(), "travel.zone"), false)
  MOCK.rejected = nil
  MOCK.missingApis = { IsMounted = true, UnitOnTaxi = true, IsSwimming = true, GetUnitSpeed = true }
  local ns3 = setup()
  for _, momentType in ipairs({ "travel.mount", "travel.dismount", "travel.flight", "travel.swim", "travel.steps" }) do
    eq(present(ns3, momentType), false, momentType)
  end
  eq(present(ns3, "travel.zone"), true)
  eq(#printed(), 0)
  advance(5)
  eq(#printed(), 0)
end)

-- travel.zone

local function place(zone, subzone, event)
  WORLD.zone, WORLD.subzone = zone, subzone or ""
  fire(event or "ZONE_CHANGED_NEW_AREA")
end

local function zoneSetup(pacing)
  local ns, scene, calls = setup("travel.zone", pacing)
  WORLD.zone, WORLD.subzone = "Elwynn Forest", "Goldshire"
  enter()
  return ns, scene, calls
end

test("travel.zone fires once on arriving in a new zone and the line is said", function()
  local ns, scene, calls = zoneSetup()
  add(ns, scene, "travel.zone")
  place("Westfall", "")
  eq(#calls, 1); eq(calls[1].type, "travel.zone")
  eq(calls[1].ctx.zone, "Westfall")
  eq(#sent(), 1)
  fire("ZONE_CHANGED_NEW_AREA"); fire("ZONE_CHANGED"); fire("ZONE_CHANGED_INDOORS")
  eq(#calls, 1, "the same place again is not an arrival")
end)

test("travel.zone sets nothing for the place the world was entered in", function()
  local ns, scene, calls = zoneSetup()
  add(ns, scene, "travel.zone")
  fire("ZONE_CHANGED_NEW_AREA")
  eq(#calls, 0)
  WORLD.zone = "Westfall"
  fire("PLAYER_ENTERING_WORLD", false, true)   -- a reload takes the place as it is
  fire("ZONE_CHANGED_NEW_AREA")
  advance(10)
  eq(#calls, 0)
end)

test("a portal from Elwynn to Stormwind fires once, six seconds after the world entry", function()
  local ns, scene, calls = zoneSetup()
  add(ns, scene, "travel.zone", { zone = "Stormwind" })
  WORLD.zone, WORLD.subzone = "Stormwind City", "Trade District"
  fire("ZONE_CHANGED_NEW_AREA")   -- the zone events of the loading screen itself
  eq(#calls, 1, "a plain zone change still arrives")
  local ns2, scene2, calls2 = zoneSetup()
  add(ns2, scene2, "travel.zone", { zone = "Stormwind" })
  WORLD.zone, WORLD.subzone = "Stormwind City", "Trade District"
  fire("PLAYER_ENTERING_WORLD", false, false)
  fire("ZONE_CHANGED_NEW_AREA"); fire("ZONE_CHANGED")
  advance(5.9)
  eq(#calls2, 0, "nothing during the loading screen or the settling")
  advance(0.1)
  eq(#calls2, 1); eq(calls2[1].ctx.zone, "Stormwind City")
  eq(#sent(), 1, "the line is said, not swallowed by the settling rule")
  advance(10); fire("ZONE_CHANGED_NEW_AREA")
  eq(#calls2, 1, "once")
end)

test("a reload or a login in Stormwind does not fire arrival", function()
  for _, flags in ipairs({ { true, false }, { false, true } }) do
    local ns, scene, calls = setup("travel.zone")
    add(ns, scene, "travel.zone", { zone = "Stormwind" })
    WORLD.zone, WORLD.subzone = "Stormwind City", "Trade District"
    fire("PLAYER_ENTERING_WORLD", flags[1], flags[2])
    fire("ZONE_CHANGED_NEW_AREA")
    advance(10)
    eq(#calls, 0)
    -- a reload after having been elsewhere is still silent
    WORLD.zone = "Elwynn Forest"; fire("ZONE_CHANGED_NEW_AREA")
    WORLD.zone = "Stormwind City"
    fire("PLAYER_ENTERING_WORLD", false, true)
    advance(10)
    eq(#calls, 0)
  end
end)

test("a hearth into an inn fires travel.rest once settled; a reload in an inn does not", function()
  local ns, scene, calls = setup("travel.rest")
  add(ns, scene, "travel.rest")
  WORLD.resting = false
  enter(true)
  WORLD.resting = true
  fire("PLAYER_ENTERING_WORLD", false, false)
  fire("PLAYER_UPDATE_RESTING")
  advance(5)
  eq(#calls, 0)
  advance(1)
  eq(#calls, 1)
  fire("PLAYER_ENTERING_WORLD", false, true)
  advance(10)
  eq(#calls, 1)
end)

test("a district change inside a zone is not an arrival under custom pacing", function()
  local ns, scene, calls = zoneSetup("custom")
  add(ns, scene, "travel.zone")
  place("Elwynn Forest", "Northshire Abbey", "ZONE_CHANGED")
  eq(#calls, 0)
end)

test("travel.zone fires on every district under chatty pacing and only on arrival under moderate", function()
  local ns, scene, calls = zoneSetup("chatty")
  add(ns, scene, "travel.zone")
  place("Elwynn Forest", "Northshire Abbey", "ZONE_CHANGED")
  eq(#calls, 1)
  place("Elwynn Forest", "Fargodeep Mine", "ZONE_CHANGED_INDOORS")
  eq(#calls, 2)
  place("Elwynn Forest", "", "ZONE_CHANGED")
  eq(#calls, 2, "leaving a district for the open zone is not an entry")
  place("Westfall", "Sentinel Hill")
  eq(#calls, 3)

  local ns2, scene2, calls2 = zoneSetup("moderate")
  add(ns2, scene2, "travel.zone")
  place("Elwynn Forest", "Northshire Abbey", "ZONE_CHANGED")
  eq(#calls2, 0)
  place("Westfall", "Sentinel Hill")
  eq(#calls2, 1)
end)

test("a pinned moment keeps arrival only under chatty pacing", function()
  local ns, scene, calls = zoneSetup("chatty")
  local pinned = add(ns, scene, "travel.zone", { zone = "Elwynn" }, { pinned = true })
  place("Elwynn Forest", "Northshire Abbey", "ZONE_CHANGED")
  eq(#calls, 0)
  local free = add(ns, scene, "travel.zone", { zone = "Elwynn" })
  place("Elwynn Forest", "Fargodeep Mine", "ZONE_CHANGED")
  eq(#calls, 1)
  eq(calls[1].match(free.filters), true)
  eq(calls[1].match(pinned.filters), false)
end)

test("a zone-only filter does not refire between its districts but fires on arrival, ignoring case", function()
  local ns, scene, calls = zoneSetup("custom")
  local m = add(ns, scene, "travel.zone", { zone = "west" })
  place("Westfall", "Sentinel Hill")
  eq(#calls, 1)
  eq(calls[1].match(m.filters), true)
  place("Westfall", "Moonbrook", "ZONE_CHANGED")
  eq(#calls, 1)
  place("Elwynn Forest", "Goldshire")
  eq(#calls, 1, "a zone that does not match")
  place("Westfall", "Sentinel Hill")
  eq(#calls, 2)
end)

test("a district filter fires on entering the matching district, not while moving inside it", function()
  local ns, scene, calls = zoneSetup("custom")
  add(ns, scene, "travel.zone", { district = "LION" })
  place("Elwynn Forest", "Fargodeep Mine", "ZONE_CHANGED")
  eq(#calls, 0)
  place("Elwynn Forest", "Lion's Pride Inn", "ZONE_CHANGED_INDOORS")
  eq(#calls, 1)
  place("Elwynn Forest", "Lion's Pride Inn", "ZONE_CHANGED")
  eq(#calls, 1)
  place("Elwynn Forest", "Goldshire", "ZONE_CHANGED")
  place("Elwynn Forest", "Lion's Pride Inn", "ZONE_CHANGED_INDOORS")
  eq(#calls, 2)
end)

test("a district filter under chatty pacing still fires only on entering that district", function()
  local ns, scene, calls = zoneSetup("chatty")
  add(ns, scene, "travel.zone", { district = "Fargodeep" })
  place("Elwynn Forest", "Northshire Abbey", "ZONE_CHANGED")
  eq(#calls, 0)
  place("Elwynn Forest", "Fargodeep Mine", "ZONE_CHANGED")
  eq(#calls, 1)
end)

test("the delay waits, then fires if the place still matches", function()
  local ns, scene, calls = zoneSetup("custom")
  add(ns, scene, "travel.zone", { zone = "Westfall", delay = 20 })
  place("Westfall", "Sentinel Hill")
  eq(#calls, 0)
  advance(19)
  eq(#calls, 0)
  advance(2)
  eq(#calls, 1); eq(calls[1].ctx.zone, "Westfall")
  eq(#sent(), 1)
end)

test("the delay is cancelled when the place stops matching before it elapses", function()
  local ns, scene, calls = zoneSetup("custom")
  add(ns, scene, "travel.zone", { zone = "Westfall", delay = 20 })
  place("Westfall", "Sentinel Hill")
  advance(10)
  place("Elwynn Forest", "Goldshire")
  advance(30)
  eq(#calls, 0)
  place("Westfall", "Sentinel Hill")
  advance(10)
  place("Westfall", "Moonbrook", "ZONE_CHANGED")   -- still matching: keeps waiting
  advance(11)
  eq(#calls, 1)
end)

test("a moment with a delay does not fire at once and one without does", function()
  local ns, scene, calls = zoneSetup("custom")
  local slow = add(ns, scene, "travel.zone", { delay = 10 })
  local quick = add(ns, scene, "travel.zone", { zone = "Westfall" })
  place("Westfall", "")
  eq(#calls, 1)
  eq(calls[1].match(quick.filters), true); eq(calls[1].match(slow.filters), false)
  advance(11)
  eq(#calls, 2)
  eq(calls[2].match(slow.filters), true); eq(calls[2].match(quick.filters), false)
end)

test("a delayed arrival is dropped by a loading screen", function()
  local ns, scene, calls = zoneSetup("custom")
  add(ns, scene, "travel.zone", { delay = 10 })
  place("Westfall", "")
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(30)
  eq(#calls, 0)
end)

-- rest, mount, flight, swim

test("travel.rest fires when resting becomes true, not at world entry and not on leaving", function()
  local ns, scene, calls = setup("travel.rest")
  add(ns, scene, "travel.rest")
  WORLD.resting = true
  enter()
  fire("PLAYER_UPDATE_RESTING")
  eq(#calls, 0, "already resting when the world was entered")
  WORLD.resting = false
  fire("PLAYER_UPDATE_RESTING")
  eq(#calls, 0)
  WORLD.resting = true
  fire("PLAYER_UPDATE_RESTING")
  eq(#calls, 1); eq(calls[1].type, "travel.rest")
  eq(#sent(), 1)
end)

test("travel.mount and travel.dismount fire on the change seen by the poll", function()
  local ns, scene, calls = setup()
  add(ns, scene, "travel.mount"); add(ns, scene, "travel.dismount")
  enter()
  WORLD.mounted = true
  advance(0.5)
  eq(#calls, 1); eq(calls[1].type, "travel.mount")
  advance(5)
  eq(#calls, 1)
  WORLD.mounted = false
  advance(0.5)
  eq(#calls, 2); eq(calls[2].type, "travel.dismount")
end)

test("travel.mount does not fire for being mounted when the addon loaded or the world was entered", function()
  local ns, scene, calls = setup()
  add(ns, scene, "travel.mount"); add(ns, scene, "travel.dismount")
  WORLD.mounted = true
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(10)
  eq(#calls, 0)
  WORLD.mounted = false
  fire("PLAYER_ENTERING_WORLD", false, false)   -- dismounted by the loading screen
  advance(10)
  eq(#calls, 0)
end)

test("travel.flight fires when the taxi starts", function()
  local ns, scene, calls = setup()
  add(ns, scene, "travel.flight")
  enter()
  advance(2)
  eq(#calls, 0)
  WORLD.taxi = true
  advance(0.5)
  eq(#calls, 1); eq(calls[1].type, "travel.flight")
  advance(10)
  eq(#calls, 1)
end)

test("a flight path is a flight, not a mount, though the client calls the player mounted on it", function()
  local ns, scene, calls = setup()
  add(ns, scene, "travel.flight"); add(ns, scene, "travel.mount"); add(ns, scene, "travel.dismount")
  enter()
  WORLD.taxi, WORLD.mounted = true, true
  advance(0.5)
  eq(#calls, 1); eq(calls[1].type, "travel.flight")
  WORLD.taxi, WORLD.mounted = false, false
  advance(0.5)
  eq(#calls, 1, "landing is not a dismount")
end)

test("taking a flight from my own mount is the flight speaking, not a dismount", function()
  local ns, scene, calls = setup()
  add(ns, scene, "travel.dismount"); add(ns, scene, "travel.flight")
  enter()
  WORLD.mounted = true
  advance(3)
  local before = #calls
  WORLD.taxi = true             -- the flight master puts me on the gryphon from my own mount
  advance(0.5)
  eq(#calls, before + 1); eq(calls[#calls].type, "travel.flight")
  eq(#sent(), 1, "the flight's line is said")
  WORLD.taxi, WORLD.mounted = false, false
  advance(0.5)
  eq(#calls, before + 1, "landing is not a dismount either")
end)

test("travel.swim fires when swimming starts, at most once per 30 seconds", function()
  local ns, scene, calls = setup()
  add(ns, scene, "travel.swim")
  enter()
  WORLD.swimming = true
  advance(0.5)
  eq(#calls, 1)
  WORLD.swimming = false; advance(0.5); WORLD.swimming = true; advance(0.5)
  eq(#calls, 1, "back in the water within 30 seconds")
  WORLD.swimming = false; advance(31); WORLD.swimming = true; advance(0.5)
  eq(#calls, 2)
end)

-- instance and hearth

test("travel.instance fires six seconds after entering an instance", function()
  local ns, scene, calls = setup("travel.instance")
  add(ns, scene, "travel.instance")
  enter(true)
  WORLD.instance = true
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(5)
  eq(#calls, 0)
  advance(1.5)
  eq(#calls, 1); eq(calls[1].type, "travel.instance")
  eq(calls[1].ctx.instanceType, "party")
  eq(#sent(), 1, "not held back by the settling rule")
  WORLD.instance = true
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(10)
  eq(#calls, 1, "already inside")
end)

test("travel.instance stays quiet on a run back into the same instance, as after a wipe", function()
  local ns, scene, calls = setup("travel.instance")
  add(ns, scene, "travel.instance")
  enter(true)
  local function zone(inside, id)
    WORLD.instance, WORLD.instanceID = inside, id
    fire("PLAYER_ENTERING_WORLD", false, false)
    advance(7)
  end
  zone(true, 36)
  eq(#calls, 1, "the first entry speaks")
  zone(false); advance(120)   -- died, released, ran back
  zone(true, 36)
  eq(#calls, 1, "the run back after a wipe does not")
  zone(false); advance(60)
  zone(true, 43)
  eq(#calls, 2, "a different instance does")
  zone(false); advance(1900)
  zone(true, 43)
  eq(#calls, 3, "the same instance after half an hour away does")
end)

test("travel.instance ignores an instance the world was first entered in and one left before six seconds", function()
  local ns, scene, calls = setup("travel.instance")
  add(ns, scene, "travel.instance")
  WORLD.instance = true
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(10)
  eq(#calls, 0)
  WORLD.instance = false
  fire("PLAYER_ENTERING_WORLD", false, false)
  WORLD.instance = true
  fire("PLAYER_ENTERING_WORLD", false, false)
  WORLD.instance = false
  advance(10)
  eq(#calls, 0)
end)

test("the kind filter picks party, raid, pvp and scenario instances", function()
  local ns, scene, calls = setup("travel.instance")
  add(ns, scene, "travel.instance")
  enter(true)
  local kinds = { "party", "raid", "pvp", "arena", "scenario" }
  for i, kind in ipairs(kinds) do
    WORLD.instance, WORLD.instanceType = false, nil
    fire("PLAYER_ENTERING_WORLD", false, false)
    WORLD.instance, WORLD.instanceType, WORLD.instanceID = true, kind, 100 + i   -- a different instance each time
    fire("PLAYER_ENTERING_WORLD", false, false)
    advance(7)
    eq(#calls, i, kind)
    local want = kind == "arena" and "pvp" or kind
    for _, other in ipairs({ "party", "raid", "pvp", "scenario" }) do
      eq(calls[i].match({ kind = other }), other == want, kind .. " vs " .. other)
    end
    eq(calls[i].match({ kind = "any" }), true); eq(calls[i].match({}), true)
  end
end)

test("travel.instance takes a housing neighborhood or house for home, not an instance", function()
  local ns, scene, calls = setup("travel.instance")
  add(ns, scene, "travel.instance")
  enter(true)
  for _, kind in ipairs({ "neighborhood", "interior" }) do
    WORLD.instance, WORLD.instanceType = true, kind
    fire("PLAYER_ENTERING_WORLD", false, false)
    advance(7)
    eq(#calls, 0, kind)
    WORLD.instance, WORLD.instanceType = false, nil
    fire("PLAYER_ENTERING_WORLD", false, false)
    advance(7)
  end
end)

test("travel.instance speaks for a dungeon entered straight from home", function()
  local ns, scene, calls = setup("travel.instance")
  add(ns, scene, "travel.instance", { kind = "party" })
  WORLD.instance, WORLD.instanceType = true, "neighborhood"
  enter(true)   -- logged in at home
  WORLD.instance, WORLD.instanceType, WORLD.instanceID = true, "party", 36
  fire("PLAYER_ENTERING_WORLD", false, false)   -- the dungeon finder ports me in
  advance(7)
  eq(#calls, 1)
  eq(calls[1].ctx.instanceType, "party")
end)

test("travel.hearth fires on the bind confirmation and the place filter matches the new bind", function()
  local ns, scene, calls = setup("travel.hearth")
  add(ns, scene, "travel.hearth")
  enter()
  WORLD.bind = "Goldshire"
  fire("HEARTHSTONE_BOUND")
  eq(#calls, 1); eq(calls[1].ctx.place, "Goldshire")
  eq(calls[1].match({ place = "gold" }), true)
  eq(calls[1].match({ place = "Stormwind" }), false)
  eq(calls[1].match({}), true)
  eq(#sent(), 1)
end)

-- travel.steps

local function walker(speed)
  WORLD.speed = speed or 30   -- 10 steps every half second
end

local function steps(ns) return ns.Store.char().steps end

test("travel.steps adds steps on foot and fires each time the count is passed", function()
  local ns, scene, calls = setup("travel.steps")
  add(ns, scene, "travel.steps", { count = 100 })
  enter()
  walker()
  advance(4.5)
  eq(steps(ns), 90); eq(#calls, 0)
  advance(0.5)
  eq(steps(ns), 100); eq(#calls, 1); eq(calls[1].type, "travel.steps")
  eq(calls[1].ctx.steps, 100)
  advance(5)
  eq(#calls, 2, "the next hundred (repeat is on by default)")
  eq(#sent(), 2, "five seconds clears the 2 s floor, and milestones spend no chatter budget")
end)

test("travel.steps counts nothing while the speed or the mount state is hidden, and raises no error", function()
  local ns, scene, calls = setup("travel.steps")
  add(ns, scene, "travel.steps", { count = 100 })
  enter()
  walker()
  advance(2)
  eq(steps(ns), 40)
  WORLD.speed = MOCK.secret()          -- casting on Retail 12 hides the speed
  advance(2)
  eq(steps(ns), 40, "a hidden speed adds no steps")
  local mounted = IsMounted
  IsMounted = function() return MOCK.secret() end
  walker()
  advance(2)
  IsMounted = mounted
  eq(#printed(), 0, "no error from a hidden value"); eq(#calls, 0)
end)

test("the steps poll keeps its baselines between store changes and rebuilds them on one", function()
  local ns, scene, calls = setup("travel.steps")
  local m = add(ns, scene, "travel.steps", { count = 1000 })
  enter()
  walker()
  advance(45)                          -- 900 steps
  eq(steps(ns), 900); eq(#calls, 0)
  -- An edit the store did not announce: the poll does not rebuild the baseline (it would have set
  -- the new count's level to 9 and stayed silent), so the next tick sees the 100 mark as passed.
  m.filters.count = 100
  advance(0.5)
  eq(#calls, 1, "no baseline rebuilt on the poll")
  -- The same edit through the store rebuilds it: milestones already passed stay passed.
  ns.Store.updateMoment(m.id, { filters = { count = 200 } })
  advance(0.5)
  eq(#calls, 1)
  advance(5)
  eq(#calls, 2, "the next 200 mark (1000) fires")
end)

test("travel.steps fires once with repeat off", function()
  local ns, scene, calls = setup("travel.steps")
  add(ns, scene, "travel.steps", { count = 100, ["repeat"] = false })
  enter()
  walker()
  advance(30)
  eq(#calls, 1)
end)

test("travel.steps does not count steps mounted, flying, swimming, on a taxi or in a vehicle", function()
  local ns = setup("travel.steps")
  enter()
  walker()
  for _, key in ipairs({ "mounted", "flying", "swimming", "taxi", "vehicle" }) do
    WORLD[key] = true
    advance(2)
    WORLD[key] = false
  end
  eq(steps(ns), 0)
  advance(0.5)
  eq(steps(ns), 10)
end)

test("travel.steps resets on an initial login only and writes no store.changed", function()
  local ns, scene, calls = setup("travel.steps")
  local changed = 0
  ns.Bus.on("store.changed", function() changed = changed + 1 end)
  ns.Store.char().steps = 4000
  fire("PLAYER_ENTERING_WORLD", false, false)
  eq(steps(ns), 4000)
  fire("PLAYER_ENTERING_WORLD", false, true)
  eq(steps(ns), 4000)
  fire("PLAYER_ENTERING_WORLD", true, false)
  eq(steps(ns), 0)
  local before = changed
  walker(); advance(5)
  eq(changed, before)
end)

test("milestones already passed when a moment is created or edited do not fire", function()
  local ns, scene, calls = setup("travel.steps")
  enter()
  ns.Store.char().steps = 560
  local m = add(ns, scene, "travel.steps", { count = 100 })
  walker()
  advance(1.5)   -- 590
  eq(#calls, 0)
  advance(0.5)   -- 600
  eq(#calls, 1)
  ns.Store.updateMoment(m.id, { filters = { count = 200 } })   -- 600 is already a multiple of 200
  advance(0.5)   -- 610
  eq(#calls, 1)
  advance(9)     -- 790
  eq(#calls, 1)
  advance(0.5)   -- 800
  eq(#calls, 2)
end)

test("a non-repeating milestone already passed at creation never fires", function()
  local ns, scene, calls = setup("travel.steps")
  enter()
  ns.Store.char().steps = 2000
  add(ns, scene, "travel.steps", { count = 1000, ["repeat"] = false })
  walker()
  advance(20)
  eq(#calls, 0)
end)

test("the count is limited to 100 to 100000", function()
  local ns, scene, calls = setup("travel.steps")
  enter()
  add(ns, scene, "travel.steps", { count = 5 })
  walker()
  advance(4.5)
  eq(#calls, 0, "5 reads as 100, which 90 steps have not reached")
  advance(0.5)
  eq(#calls, 1)
end)

-- target.npc

local function target(fields)
  local t = { name = "Defias Thug", guid = "Creature-0-1", classification = "normal", hostile = true }
  for k, v in pairs(fields or {}) do t[k] = v end
  WORLD.target = t
  return t
end

test("target.npc fires once when an NPC is targeted and the line is said", function()
  local ns, scene, calls = setup("target.npc")
  add(ns, scene, "target.npc")
  enter()
  target()
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 1); eq(calls[1].type, "target.npc")
  eq(calls[1].ctx.targetName, "Defias Thug"); eq(calls[1].ctx.targetUnit, "target")
  eq(calls[1].ctx.tags[1], "hostileTarget")
  eq(#sent(), 1)
  advance(5)
  eq(#calls, 1, "once per approach")
  WORLD.target = nil
  fire("PLAYER_TARGET_CHANGED")
  target()
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 2, "a new approach")
end)

test("target.npc tags a friendly NPC friendlyTarget", function()
  local ns, scene, calls = setup("target.npc")
  add(ns, scene, "target.npc")
  enter()
  target({ name = "Innkeeper Farley", hostile = false })
  fire("PLAYER_TARGET_CHANGED")
  eq(calls[1].ctx.tags[1], "friendlyTarget")
end)

test("target.npc does not fire for players or for the player's own pet, or for a target held at world entry", function()
  local ns, scene, calls = setup("target.npc")
  add(ns, scene, "target.npc")
  target({ guid = "Creature-0-9" })
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(10)
  eq(#calls, 0, "already targeted when the world was entered")
  target({ name = "Brother", guid = "Player-1-0002", hostile = false })
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 0)
  WORLD.pet = { name = "Rex", guid = "Creature-0-77" }
  WORLD.target = WORLD.pet
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 0)
  WORLD.target = nil
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 0)
end)

test("the name filter matches part of the name, ignoring case", function()
  local ns, scene, calls = setup("target.npc")
  local thug = add(ns, scene, "target.npc", { name = "THUG" })
  local wolf = add(ns, scene, "target.npc", { name = "wolf" })
  enter()
  target()
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 1)
  eq(calls[1].match(thug.filters), true); eq(calls[1].match(wolf.filters), false)
end)

test("the rank filter counts a boss as elite", function()
  local ns, scene, calls = setup("target.npc")
  local any = add(ns, scene, "target.npc")
  local elite = add(ns, scene, "target.npc", { rank = "elite" })
  local rare = add(ns, scene, "target.npc", { rank = "rare" })
  local normal = add(ns, scene, "target.npc", { rank = "normal" })
  enter()
  local function rankOf(classification)
    target({ classification = classification })
    fire("PLAYER_TARGET_CHANGED")
    local call = calls[#calls]
    local got = {}
    for name, m in pairs({ any = any, elite = elite, rare = rare, normal = normal }) do
      if call.match(m.filters) then got[#got + 1] = name end
    end
    table.sort(got)
    return table.concat(got, ",")
  end
  eq(rankOf("normal"), "any,normal")
  eq(rankOf("elite"), "any,elite")
  eq(rankOf("worldboss"), "any,elite")
  eq(rankOf("rare"), "any,rare")
  eq(rankOf("rareelite"), "any,elite,rare")
end)

test("the kind filter tells friendly, hostile, critter and corpse apart", function()
  local ns, scene, calls = setup("target.npc")
  local moments = {}
  for _, kind in ipairs({ "any", "friendly", "hostile", "critter", "dead" }) do
    moments[kind] = add(ns, scene, "target.npc", kind ~= "any" and { kind = kind } or nil)
  end
  enter()
  local n = 0
  local function kindOf(fields)
    n = n + 1
    fields.guid = "Creature-0-" .. (100 + n)
    target(fields)
    fire("PLAYER_TARGET_CHANGED")
    local call = calls[#calls]
    local got = {}
    for name, m in pairs(moments) do
      if call.match(m.filters) then got[#got + 1] = name end
    end
    table.sort(got)
    return table.concat(got, ",")
  end
  eq(kindOf({ name = "Innkeeper Farley", hostile = false }), "any,friendly")
  eq(kindOf({ name = "Defias Thug" }), "any,hostile")
  eq(kindOf({ name = "Squirrel", creatureType = "Critter" }), "any,critter")
  eq(kindOf({ name = "Defias Thug", dead = true }), "any,dead")
  eq(kindOf({ name = "Squirrel", creatureType = "Critter", dead = true }), "any,dead", "a dead critter is a corpse")
end)

test("a target that dies while held fires the corpse moment once", function()
  local ns, scene, calls = setup("target.npc")
  local corpse = add(ns, scene, "target.npc", { kind = "dead" })
  enter()
  local t = target()
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 0, "alive: the corpse moment waits")
  t.dead = true
  advance(1)
  eq(#calls, 1)
  eq(calls[1].match(corpse.filters), true)
  eq(calls[1].ctx.tags[1], "friendlyTarget", "a corpse is no longer a foe")
  advance(5)
  eq(#calls, 1, "once per corpse")
end)

test("the kind filter reads in the moment's sentence", function()
  local ns = setup()
  local def = ns.Moments.def("target.npc")
  eq(def.sentence({ kind = "critter" }), "I target a character that is a critter")
  eq(def.sentence({ kind = "dead", rank = "elite" }), "I target an elite character that lies dead")
  eq(def.sentence({ kind = "any" }), "I target a character")
end)

test("the distance band waits for the target to come into range and fires once", function()
  local ns, scene, calls = setup("target.npc")
  local near = add(ns, scene, "target.npc", { maxYards = 10 })
  local far = add(ns, scene, "target.npc", { minYards = 20 })
  enter()
  local t = target({ distance = 30 })
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 1)
  eq(calls[1].match(far.filters), true); eq(calls[1].match(near.filters), false)
  t.distance = 15
  advance(1)
  eq(#calls, 1)
  t.distance = 8
  advance(0.5)
  eq(#calls, 2)
  eq(calls[2].match(near.filters), true); eq(calls[2].match(far.filters), false)
  t.distance = 30; advance(1); t.distance = 5; advance(1)
  eq(#calls, 2, "once per approach")
end)

test("an unknown distance never satisfies a band but plain moments still fire", function()
  local ns, scene, calls = setup("target.npc")
  add(ns, scene, "target.npc", { maxYards = 10 })
  enter()
  target()
  fire("PLAYER_TARGET_CHANGED")
  advance(2)
  eq(#calls, 0)
  local plain = add(ns, scene, "target.npc")
  advance(1)
  eq(#calls, 1, "the plain moment fires for the approach already under way")
  eq(calls[1].match(plain.filters), true)
end)

test("the range API is never called in combat", function()
  local ns, scene, calls = setup("target.npc")
  add(ns, scene, "target.npc", { maxYards = 10 })
  enter()
  local asked = 0
  UnitDistanceSquared = function() asked = asked + 1; return 0, false end
  CheckInteractDistance = function() asked = asked + 1; return true end
  target({ distance = 5 })
  WORLD.combat = true
  fire("PLAYER_TARGET_CHANGED")
  advance(3)
  eq(asked, 0); eq(#calls, 0)
  WORLD.combat = false
  advance(0.5)
  eq(asked > 0, true); eq(#calls, 1)
end)

test("without a range API the band filters are hidden, treated as no limit, and bandsAvailable is false", function()
  local ns = setup()
  eq(ns.Moments.def("target.npc").bandsAvailable, true)
  local keys = {}
  for _, f in ipairs(ns.Moments.def("target.npc").filters) do keys[f.key] = true end
  eq(keys.minYards, true); eq(keys.maxYards, true); eq(keys.name, true); eq(keys.rank, true)

  MOCK.missingApis = { UnitDistanceSquared = true, CheckInteractDistance = true }
  local ns2, scene, calls = setup("target.npc")
  local def = ns2.Moments.def("target.npc")
  eq(def.bandsAvailable, false)
  keys = {}
  for _, f in ipairs(def.filters) do keys[f.key] = true end
  eq(keys.minYards, nil); eq(keys.maxYards, nil); eq(keys.name, true)
  add(ns2, scene, "target.npc", { maxYards = 5, minYards = 50 })
  enter()
  target({ distance = 30 })
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 1, "the stored band is ignored")
end)

test("an NPC's band is read from CheckInteractDistance when UnitDistanceSquared does not answer", function()
  local ns, scene, calls = setup("target.npc")
  local near = add(ns, scene, "target.npc", { maxYards = 10 })
  local mid = add(ns, scene, "target.npc", { minYards = 10, maxYards = 30 })
  local far = add(ns, scene, "target.npc", { minYards = 20 })
  enter()
  local t = target({ interactYards = 8 })   -- no distance field: UnitDistanceSquared cannot say
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 1)
  eq(calls[1].match(near.filters), true, "0-10 lies inside 0-10")
  eq(calls[1].match(mid.filters), false); eq(calls[1].match(far.filters), false)
  t.interactYards = 20
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 2)
  eq(calls[2].match(mid.filters), true, "11-28 lies inside 10-30")
  eq(calls[2].match(near.filters), false)
  eq(calls[2].match(far.filters), false, "11-28 is not all beyond 20")
  t.interactYards = 50
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 3)
  eq(calls[3].match(far.filters), true, "beyond 28 lies beyond 20")
end)

test("a secret answer from either range API reads as unknown distance and never errors", function()
  local ns, scene, calls = setup("target.npc")
  add(ns, scene, "target.npc", { maxYards = 10 })
  enter()
  UnitDistanceSquared = function() return MOCK.secret(), MOCK.secret() end
  CheckInteractDistance = function() return MOCK.secret() end
  MOCK.secretChecks = 0
  target({ distance = 5, interactYards = 5 })
  fire("PLAYER_TARGET_CHANGED"); advance(1)
  truthy(MOCK.secretChecks >= 2, "both answers were checked")
  eq(#calls, 0); eq(#printed(), 0)
end)

test("with only CheckInteractDistance the bands are still offered", function()
  MOCK.missingApis = { UnitDistanceSquared = true }
  local ns, scene, calls = setup("target.npc")
  eq(ns.Moments.def("target.npc").bandsAvailable, true)
  local near = add(ns, scene, "target.npc", { maxYards = 10 })
  enter()
  target({ interactYards = 5 })
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 1); eq(calls[1].match(near.filters), true)
end)

test("a target whose name or GUID is a secret value never fires and nothing errors", function()
  local ns, scene, calls = setup("target.npc")
  add(ns, scene, "target.npc", { name = "wolf" })
  add(ns, scene, "target.npc")
  enter()
  local t = target()
  t.name = MOCK.secret()
  MOCK.secretChecks = 0
  fire("PLAYER_TARGET_CHANGED"); advance(1)
  truthy(MOCK.secretChecks >= 1, "the secret name was checked")
  t.name = "Wolf"; t.guid = MOCK.secret()
  MOCK.secretChecks = 0
  fire("PLAYER_TARGET_CHANGED"); advance(1)
  truthy(MOCK.secretChecks >= 1, "the secret GUID was checked")
  local out = printed()
  eq(#calls, 0); eq(#out, 0, out[1])
  eq(ns.Moments.def("target.npc").holds({}), false)
end)

-- target.rpFirst

local function profiles(known)
  return { about = function(unit)
    local name = UnitName(unit)
    if name and known[name] then return { name = name } end
  end }
end

-- A roleplayer is met by an emote or words between us, as a meeting is, never by a target alone.
local function waveAtMe(name) fire("CHAT_MSG_TEXT_EMOTE", name .. " waves at you.", name) end

test("target.rpFirst: targeting a roleplayer says nothing; their emote or mine at them does, once a session", function()
  local ns, scene, calls = setup("target.rpFirst")
  add(ns, scene, "target.rpFirst")
  ns.Persona.setProvider(profiles({ Brother = true }))
  enter()
  target({ name = "Brother", guid = "Player-1-0002", hostile = false })
  fire("PLAYER_TARGET_CHANGED"); advance(2)
  eq(#calls, 0, "a target change alone is no meeting")
  waveAtMe("Brother")
  eq(#calls, 1); eq(calls[1].type, "target.rpFirst")
  eq(calls[1].ctx.targetName, "Brother"); eq(calls[1].ctx.targetUnit, "target")
  eq(calls[1].ctx.tags[1], "friendlyTarget")
  eq(ns.Store.char().metRP["Brother-TestRealm"], true)
  eq(#sent(), 1)
  advance(400)
  fire("CHAT_MSG_TEXT_EMOTE", "You wave at Brother.", "Tester")
  eq(#calls, 1, "met already this session")
end)

test("target.rpFirst: my own emote at a targeted roleplayer meets them; no profile, NPCs and myself never", function()
  local ns, scene, calls = setup("target.rpFirst")
  add(ns, scene, "target.rpFirst")
  local known = {}
  ns.Persona.setProvider(profiles(known))
  enter()
  target({ name = "Stranger", guid = "Player-1-0003", hostile = false })
  fire("CHAT_MSG_TEXT_EMOTE", "You wave at Stranger.", "Tester")
  eq(#calls, 0, "no profile")
  target({ name = "Wolf", guid = "Creature-0-4" }); known.Wolf = true
  fire("CHAT_MSG_TEXT_EMOTE", "You wave at Wolf.", "Tester")
  eq(#calls, 0, "an NPC")
  WORLD.target = WORLD.player; known.Tester = true
  fire("CHAT_MSG_TEXT_EMOTE", "You wave at yourself.", "Tester")
  eq(#calls, 0, "yourself")
  target({ name = "Stranger", guid = "Player-1-0003", hostile = false })
  known.Stranger = true     -- their profile has arrived since
  advance(400)
  fire("CHAT_MSG_TEXT_EMOTE", "You wave at Stranger.", "Tester")
  eq(#calls, 1)
  eq(calls[1].ctx.targetName, "Stranger")
end)

test("target.rpFirst: words that name me meet a roleplayer too, and the met list clears on an initial login only", function()
  local ns, scene, calls = setup("target.rpFirst")
  add(ns, scene, "target.rpFirst")
  ns.Persona.setProvider(profiles({ Brother = true }))
  enter()
  target({ name = "Brother", guid = "Player-1-0002", hostile = false })
  fire("CHAT_MSG_SAY", "Well met, Tester.", "Brother")
  eq(#calls, 1)
  fire("PLAYER_ENTERING_WORLD", false, false)
  eq(ns.Store.char().metRP["Brother-TestRealm"], true)
  fire("PLAYER_ENTERING_WORLD", false, true)
  eq(ns.Store.char().metRP["Brother-TestRealm"], true)
  fire("PLAYER_ENTERING_WORLD", true, false)
  eq(next(ns.Store.char().metRP), nil)
  advance(400)
  waveAtMe("Brother")
  eq(#calls, 2)
end)

test("target.rpFirst meets nobody inside an instance or in my group, and marks nobody met there", function()
  local ns, scene, calls = setup("target.rpFirst")
  add(ns, scene, "target.rpFirst")
  ns.Persona.setProvider(profiles({ Brother = true, Sister = true }))
  enter()
  WORLD.instance, WORLD.instanceType = true, "party"
  target({ name = "Brother", guid = "Player-1-0002", hostile = false })
  waveAtMe("Brother")
  eq(#calls, 0, "in a dungeon")
  eq(ns.Store.char().metRP["Brother-TestRealm"], nil)
  WORLD.instance, WORLD.instanceType = false, nil
  WORLD.group, WORLD.party2 = true, { name = "Sister", guid = "Player-1-0004" }
  target({ name = "Sister", guid = "Player-1-0004", hostile = false })
  waveAtMe("Sister")
  eq(#calls, 0, "a party member")
  eq(ns.Store.char().metRP["Sister-TestRealm"], nil)
  target({ name = "Brother", guid = "Player-1-0002", hostile = false })
  waveAtMe("Brother")
  eq(#calls, 1, "out in the world, not in my group"); eq(calls[1].ctx.targetName, "Brother")
  WORLD.group, WORLD.party2 = false, nil
end)

test("target.npc fires for no target whose kind the client hides, and raises no error", function()
  local ns, scene, calls = setup("target.npc")
  add(ns, scene, "target.npc")
  enter()
  local isPlayer, canAttack = UnitIsPlayer, UnitCanAttack
  UnitIsPlayer = function() return MOCK.secret() end
  target()
  fire("PLAYER_TARGET_CHANGED")
  eq(#calls, 0, "a target that may be a player is not taken for an NPC")
  UnitIsPlayer = isPlayer
  UnitCanAttack = function() return MOCK.secret() end
  WORLD.target = nil
  fire("PLAYER_TARGET_CHANGED")
  target()
  fire("PLAYER_TARGET_CHANGED")
  UnitCanAttack = canAttack
  eq(#calls, 1); eq(calls[1].ctx.tags[1], "friendlyTarget", "a hidden hostility is not hostile")
  eq(#printed(), 0)
end)

-- travel.campfire -------------------------------------------------------------------------------------

test("the campfire moment is offered only on the Forever client", function()
  for _, flavor in ipairs({ "retail", "era", "tbc", "wrath", "mop" }) do
    MOCK.flavor = flavor
    local ns = setup()
    eq(present(ns, "travel.campfire"), false, flavor)
  end
  MOCK.flavor = "forever"
  local ns = setup()
  eq(present(ns, "travel.campfire"), true, "forever")
  eq(#printed(), 0)
end)

test("sitting by a campfire fires on sitting down and every few minutes, never from the sleeping bag", function()
  MOCK.flavor = "forever"
  local ns, scene, calls = setup("travel.campfire")
  WORLD.auras = {}
  add(ns, scene, "travel.campfire", { every = 5 })
  enter(true)
  eq(#calls, 0)
  WORLD.auras = { { spellId = 1229739, name = "Welcoming Campfire" } }
  advance(1)
  eq(#calls, 1, "sitting down by the fire")
  eq(calls[1].type, "travel.campfire"); eq(calls[1].ctx.campfire, true)
  advance(120)
  eq(#calls, 1, "not yet time for the next story")
  advance(240)
  eq(#calls, 2, "five minutes by the fire, the next story")
  WORLD.auras = { { spellId = 1229739, name = "Welcoming Campfire" }, { spellId = 429959, name = "Ausgeruht" } }
  advance(1)
  advance(360)
  eq(#calls, 2, "in the sleeping bag no stories are told, whatever the game language")
  WORLD.auras = { { spellId = 1229739, name = "Welcoming Campfire" } }
  advance(1)
  eq(#calls, 3, "sitting up by the fire again starts a story")
  WORLD.auras = {}
  advance(1)
  advance(360)
  eq(#calls, 3, "walking away from the fire stops the stories")
  eq(#printed(), 0)
end)

test("no campfire moment switched on: the campfire watch looks at no auras", function()
  MOCK.flavor = "forever"
  local ns = setup("travel.campfire")
  WORLD.auras = { { spellId = 1229739, name = "Welcoming Campfire" } }
  enter(true)
  local looks, real = 0, C_UnitAuras.GetAuraDataByIndex
  C_UnitAuras.GetAuraDataByIndex = function(...) looks = looks + 1 return real(...) end
  advance(5)
  C_UnitAuras.GetAuraDataByIndex = real
  eq(looks, 0, "twice a second for nothing")
  eq(#printed(), 0)
end)

test("the sleeping bag's Well-Rested is known by the client's own name for it when the id differs", function()
  MOCK.flavor = "forever"
  local ns, scene, calls = setup("travel.campfire")
  WORLD.spells[429959] = { name = "Bien reposé" }
  WORLD.auras = {}
  add(ns, scene, "travel.campfire", { every = 5 })
  enter(true)
  WORLD.auras = { { spellId = 1229739, name = "Welcoming Campfire" }, { spellId = 999999, name = "Bien reposé" } }
  advance(1)
  advance(360)
  eq(#calls, 0, "lying in the sleeping bag")
  WORLD.auras = { { spellId = 1229739, name = "Welcoming Campfire" } }
  advance(1)
  eq(#calls, 1)
  eq(#printed(), 0)
end)

test("a zone moment with a delay stays quiet for a dungeon arrival the instance moment already spoke for", function()
  local ns = setup()
  local a = ns.Store.addScene("Inst"); ns.Store.addLine(a.id, "A dungeon!")
  local b = ns.Store.addScene("Zone"); ns.Store.addLine(b.id, "A new place!")
  add(ns, a, "travel.instance")
  add(ns, b, "travel.zone", { delay = 10 })
  fire("PLAYER_ENTERING_WORLD", true, false)
  advance(20)
  WORLD.instance = true; WORLD.instanceID = 36; WORLD.zone = "The Deadmines"
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(30)
  local texts = {}
  for _, s in ipairs(sent()) do texts[#texts + 1] = s.text end
  eq(table.concat(texts, " / "), "A dungeon!")
  -- Out again and on to a new zone: that arrival is the zone moment's own.
  WORLD.instance = false; WORLD.instanceID = nil; WORLD.zone = "Westfall"
  fire("PLAYER_ENTERING_WORLD", false, false)
  advance(30)
  texts = {}
  for _, s in ipairs(sent()) do texts[#texts + 1] = s.text end
  eq(table.concat(texts, " / "), "A new place!")
end)

-- Idle detectors: the target polls do nothing for a moment nobody has switched on --------------------

test("the target polls read nothing while no target moment is switched on", function()
  local ns, scene = setup()
  local asked = 0
  ns.Persona.setProvider({ about = function() asked = asked + 1 end })
  enter()
  local classified, real = 0, UnitClassification
  UnitClassification = function(...) classified = classified + 1 return real(...) end
  target({ name = "Brother", guid = "Player-1-0002", hostile = false })
  advance(3)
  eq(asked, 0, "no profile lookup twice a second")
  target()
  advance(3)
  eq(classified, 0, "no NPC read twice a second")
  add(ns, scene, "target.npc")
  advance(1)
  truthy(classified > 0, "the NPC is read once an NPC moment is on")
  add(ns, scene, "target.rpFirst")
  target({ name = "Brother", guid = "Player-1-0002", hostile = false })
  advance(1)
  eq(asked, 0, "a roleplayer is no longer looked for by polling the target")
  fire("CHAT_MSG_TEXT_EMOTE", "Brother waves at you.", "Brother")
  truthy(asked > 0, "the profile is asked about when they emote at me")
  UnitClassification = real
end)

test("the campfire is found behind more than 64 other buffs", function()
  MOCK.flavor = "forever"
  local ns, scene, calls = setup("travel.campfire")
  WORLD.auras = {}
  add(ns, scene, "travel.campfire", { every = 5 })
  enter(true)
  local auras = {}
  for i = 1, 80 do auras[i] = { spellId = 100000 + i, name = "Buff " .. i } end
  auras[81] = { spellId = 1229739, name = "Welcoming Campfire" }
  WORLD.auras = auras
  advance(1)
  eq(#calls, 1, "sitting down by the fire")
  eq(#printed(), 0)
end)

test("a hidden aura ends the campfire look without an error", function()
  MOCK.flavor = "forever"
  local ns, scene, calls = setup("travel.campfire")
  WORLD.auras = {}
  add(ns, scene, "travel.campfire", { every = 5 })
  enter(true)
  WORLD.auras = { MOCK.secret(), { spellId = 1229739, name = "Welcoming Campfire" } }
  advance(1)
  eq(#calls, 0, "nothing past a hidden aura is read")
  eq(#printed(), 0)
end)
