-- The v3.4.0 menu overhaul: Overview, Scenes grid, Voice & Accent hub, Pacing,
-- Integrations, Profiles & Themes, responsive layouts, and theme hot-switching.

local function loaded(db, charDb)
  local ns = fresh()
  local d, c = ns.Store.load(db or {}, charDb or {}, "Aria-Realm")
  ns.Store.setSetting("setupDone", true)
  ns.Store.setSetting("newsSeen", ns.News.VERSION)
  ns.Bus.emit("addon.loaded")
  return ns, d, c
end

test("Overview renders empty voice cleanly and updates metrics, session stats and quick toggles", function()
  local ns, db = loaded()
  local W = ns.Window
  W.open()
  eq(W.current(), "overview", "Overview is the default landing view")
  local O = ns.OverviewView
  eq(O.metrics[1].value:GetText(), "0 / 0")
  eq(O.metrics[2].value:GetText(), "0")
  eq(O.metrics[4].value:GetText(), ns.L.OVERVIEW_LAST_NEVER)

  -- Add a scene with two lines and a log entry
  local sc = assert(ns.Store.addScene("Tavern Greetings"))
  ns.Store.addLine(sc.id, "Well met, traveler!")
  ns.Store.addLine(sc.id, "Pull up a stool.")
  ns.Log.add({ outcome = "said", sceneId = sc.id, text = "Well met, traveler!" })
  O.refresh()
  eq(O.metrics[1].value:GetText(), "1 / 1")
  eq(O.metrics[2].value:GetText(), "2")
  eq(O.sessionRows[1].val:GetText(), "1")

  -- Quick toggles sync with Store and titlebar master toggle
  click(O.toggles[1].toggle.frame)
  eq(db.settings.muted, true)
  eq(W.masterToggle:get(), false)
  click(O.toggles[1].toggle.frame)
  eq(db.settings.muted, false)
  eq(W.masterToggle:get(), true)

  click(O.toggles[3].toggle.frame)
  eq(db.settings.hideInCombat, true)
  click(O.toggles[4].toggle.frame)
  eq(db.settings.quietInstances, "all")
  eq(#printed(), 0)
end)

test("Scenes grid filters by category and search, toggles scenes inline, and navigates to ScenePage and back", function()
  local ns = loaded()
  local tavern = assert(ns.Store.addScene("Tavern Greetings"))
  ns.Store.addLine(tavern.id, "Well met!")
  ns.Store.addMoment("social.greet", tavern.id)
  local fight = assert(ns.Store.addScene("Combat Openers"))
  ns.Store.addLine(fight.id, "Steel out!")
  ns.Store.addMoment("combat.start", fight.id)

  ns.Window.open("scenes")
  local S = ns.ScenesView
  eq(S.shownCount, 2)

  -- Filter by Combat
  click(S.catSeg.segments[3].frame)
  eq(S.shownCount, 1)
  eq(S.pool[1].title:GetText(), "Combat Openers")

  -- Back to All, search by text
  click(S.catSeg.segments[1].frame)
  eq(S.shownCount, 2)
  typeInto(S.search.edit, "tavern")
  eq(S.shownCount, 1)
  eq(S.pool[1].title:GetText(), "Tavern Greetings")

  -- Inline enable toggle
  click(S.pool[1].toggle.frame)
  eq(ns.Store.scene(tavern.id).enabled, false)

  -- Edit lines -> ScenePage -> Back to Scenes
  click(S.pool[1].editBtn.frame)
  eq(ns.Window.current(), "scene")
  truthy(ns.ScenePage.header.back, "ScenePage has back button")
  click(ns.ScenePage.header.back.frame)
  eq(ns.Window.current(), "scenes")
  eq(#printed(), 0)
end)

test("Voice & Accent hub picks dialects, updates live preview, and switches Tongue and Manners tabs", function()
  local ns = loaded()
  ns.Window.open("voice")
  local V = ns.VoiceView
  truthy(V.dialectCount >= 2)
  -- Pick second dialect card (troll)
  click(V.cards[2].frame)
  eq(ns.Store.voice().dialect, "troll")
  truthy(textOf(V.previewText.frame) ~= "")

  -- Toggle typed chat
  click(V.typedToggle.frame)
  eq(ns.Store.voice().dialectLive, true)

  -- Switch to Tongue tab and open builder
  click(V.tabs.segments[2].frame)
  truthy(visible(V.tonguePane))
  click(V.tongueToggle.frame)
  eq(ns.Store.voice().tongueOn, true)
  click(V.openTongueBtn.frame)
  eq(ns.Window.current(), "tongue")

  -- Return to Voice -> Manners tab
  ns.Window.open("voice", "manners")
  truthy(visible(V.mannersPane))
  click(V.mannerKindSeg.segments[2].frame)
  eq(ns.Store.voice().manner, "stutter")
  click(V.mannerLevelSeg.segments[3].frame)
  eq(ns.Store.voice().mannerLevel, 2)
  click(V.drunkToggle.frame)
  eq(ns.Store.voice().speechDrunk, true)
  eq(#printed(), 0)
end)

test("Pacing view switches presets, toggles custom chance slider, and updates quiet instances", function()
  local ns, db = loaded()
  ns.Window.open("pacing")
  local P = ns.PacingView
  click(P.presetSeg.segments[1].frame)
  eq(ns.Pacing.current(), "quiet")
  eq(P.chanceSlider.enabled, false, "global chance slider disabled on built-in preset")

  -- Switch to Custom (4th segment)
  click(P.presetSeg.segments[4].frame)
  eq(ns.Pacing.current(), "custom")
  eq(P.chanceSlider.enabled, true)

  -- Quiet instances segmented bar
  click(P.quietSeg.segments[4].frame)
  eq(db.settings.quietInstances, "all")

  -- Mute toggle
  click(P.muteToggle.frame)
  eq(db.settings.muted, true)
  eq(#printed(), 0)
end)

test("Integrations view reports live detected vs not-loaded state and syncs shared toggles", function()
  local ns, db = loaded()
  rawset(_G, "TRP3_API", nil)
  ns.Window.open("integrations")
  local I = ns.IntegrationsView
  eq(I.cards[1].status.label:GetText(), ns.L.INTEGRATION_NOT_LOADED)

  rawset(_G, "TRP3_API", {})
  I.refresh()
  ns.Sidebar.refresh()
  eq(I.cards[1].status.label:GetText(), ns.L.INTEGRATION_DETECTED)
  truthy(tonumber(ns.Sidebar.nav.integrations.badge.label:GetText()) >= 1)
  rawset(_G, "TRP3_API", nil)

  click(I.motionToggle.frame)
  eq(db.settings.reduceMotion, true)
  eq(#printed(), 0)
end)

test("Profiles & Themes view switches themes live, adds/switches voices, and avoids restyle leaks", function()
  local ns = loaded()
  ns.Window.open("profiles")
  local P = ns.ProfilesView
  truthy(P.themeCount >= 4, "auto + 3 built-in themes")

  -- Click Modern Dark card (3rd card: auto, storybook, modern)
  click(P.themeCards[3].frame)
  eq(ns.Theme.setting(), "modern")
  eq(ns.Theme.current(), "modern")

  -- Click Blizzard card (4th card)
  click(P.themeCards[4].frame)
  eq(ns.Theme.setting(), "blizzard")

  -- Add a new voice and verify cards update
  local beforeVoices = P.voiceCount
  click(P.newVoiceBtn.frame)
  eq(P.voiceCount, beforeVoices + 1)

  -- Switching between all new views and themes does not leak restylers
  local views = { "overview", "scenes", "voice", "pacing", "integrations", "profiles" }
  for _, v in ipairs(views) do ns.Window.open(v) end
  local afterFirstPass = ns.UI.restyleCount()
  for _, v in ipairs(views) do ns.Window.open(v) end
  ns.Theme.use("storybook")
  ns.Theme.use("modern")
  eq(ns.UI.restyleCount(), afterFirstPass, "no restyle leaks on repeated view switches or theme swaps")
  eq(#printed(), 0)
end)

test("all new views reflow cleanly at narrow (720x460) and wide (1400x1000) sizes", function()
  for _, size in ipairs({ { 720, 460 }, { 1400, 1000 } }) do
    local ns = loaded({ settings = { window = { w = size[1], h = size[2], scale = 1 } } })
    local sc = assert(ns.Store.addScene("Greeting"))
    ns.Store.addLine(sc.id, "Hello there!")
    for _, v in ipairs({ "overview", "scenes", "voice", "pacing", "integrations", "profiles" }) do
      ns.Window.open(v)
      eq(ns.Window.current(), v)
    end
    eq(#printed(), 0)
  end
end)
