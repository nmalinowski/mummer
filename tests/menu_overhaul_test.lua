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

  eq(db.settings.hideInCombat, true)
  click(O.toggles[3].toggle.frame)
  eq(db.settings.hideInCombat, false)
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
  rawset(_G, "msp", { my = {}, char = {} })   -- LibMSP bundled by TRP3/Kinship/XRP must not flag MyRolePlay
  I.refresh()
  ns.Sidebar.refresh()
  eq(I.cards[1].status.label:GetText(), ns.L.INTEGRATION_DETECTED)
  eq(I.cards[2].status.label:GetText(), ns.L.INTEGRATION_NOT_LOADED, "bare msp global does not falsely detect MyRolePlay")
  eq(ns.Sidebar.nav.integrations.badge.label:GetText(), "1", "sidebar badge counts only TRP3, not MRP")
  rawset(_G, "TRP3_API", nil)
  rawset(_G, "msp", nil)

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

test("sidebar active highlight draws on button layers behind label with hover state, and title bar is 48px", function()
  local ns = loaded()
  local W, S = ns.Window, ns.Sidebar
  W.open("overview")
  eq(select(4, rect(W.title)), 48, "spacious 48px title bar")
  truthy(W.logoBadge and W.logoBadgeBg and W.logoBadgeBg.fillParts, "rounded brand icon badge")

  local activeBtn = S.nav.overview
  eq(activeBtn.selFrame, nil, "no child frame covering the nav label")
  truthy(activeBtn.bg and activeBtn.bg:IsShown(), "rounded highlight is drawn on button layers")
  eq(activeBtn.bg.fillParts[1]:GetDrawLayer(), "BACKGROUND")
  eq(activeBtn.bg.edgeParts[1]:GetDrawLayer(), "BORDER")
  eq(activeBtn.label:GetDrawLayer(), "OVERLAY")
  truthy(visible(activeBtn.label), "active nav label stays clearly visible")

  local idleBtn = S.nav.scenes
  eq(idleBtn.bg:IsShown(), false, "inactive nav starts unhighlighted")
  idleBtn:GetScript("OnEnter")(idleBtn)
  eq(idleBtn.bg:IsShown(), true, "hover shows rounded wash")
  idleBtn:GetScript("OnLeave")(idleBtn)
  eq(idleBtn.bg:IsShown(), false, "leave clears hover wash")
  eq(#printed(), 0)
end)

test("Places & Keys shows only Places, Keys & Share, and About tabs while keeping legacy group routing", function()
  local ns = loaded()
  ns.Window.open("settings")
  local S = ns.SettingsView
  eq(#S.TABS, 3)
  eq(S.TABS[1].name, "places")
  eq(S.TABS[2].name, "keys")
  eq(S.TABS[3].name, "about")
  eq(#S.tabs.segments, 3)
  eq(S.tab, "places")

  -- Legacy direct group routing still works for link-pause flow
  ns.Window.open("settings", "incharacter")
  eq(S.tab, "voice")
  truthy(visible(S.groups.incharacter.heading.frame))

  -- Reopening Places & Keys without a legacy arg returns to a real visible tab
  ns.Window.open("settings")
  eq(S.tab, "places")
  eq(S.tabs:get(), "places")
  eq(#printed(), 0)
end)

test("v3.4.1 patch fixes: Prime Expiry saves, Manners labels localize, Overview live-updates, and Lines.edit switches tab", function()
  local ns, db = loaded()
  local W = ns.Window

  -- Overview updates live on log.added without manual refresh
  W.open("overview")
  local sc = assert(ns.Store.addScene("Tavern"))
  local ln = assert(ns.Store.addLine(sc.id, "Well met!"))
  ns.Log.add({ outcome = "said", sceneId = sc.id, text = "Well met!" })
  eq(ns.OverviewView.sessionRows[1].val:GetText(), "1")

  -- Prime Expiry slider persists via Store.setPrimeExpiry
  W.open("pacing")
  ns.PacingView.primeSlider.onChange(45)
  eq(db.settings.primeExpiry, 45)

  -- Manners segmented options use localized strings, not raw MANNER_* keys
  W.open("voice")
  eq(ns.VoiceView.mannerKindSeg.segments[1].text, ns.L.SETTINGS_MANNER_NONE)
  eq(ns.VoiceView.mannerKindSeg.segments[2].text, ns.L.SETTINGS_MANNER_STUTTER)

  -- Opening a line for editing from another ScenePage segment switches back to lines
  W.showScene(sc.id)
  ns.ScenePage.showSegment("when")
  eq(ns.ScenePage.segment(), "when")
  ns.Lines.edit(ln.id)
  eq(ns.ScenePage.segment(), "lines")

  -- Pre-load safety for Services, Favours, and StageCalendar
  local ns2 = fresh()
  eq(ns2.Services.enabled(), false)
  eq(ns2.Favours.enabled(), false)
  eq(#ns2.StageCalendar.upcoming(), 0)
  ns2.StageCalendar.prune()
  eq(#printed(), 0)
end)

test("Custom pacing supports per-family fine-tuning, seeding from presets, and clearing overrides", function()
  local ns = loaded()
  ns.Window.open("pacing")
  local P = ns.PacingView
  click(P.presetSeg.segments[4].frame)   -- Custom
  eq(ns.Pacing.current(), "custom")
  truthy(P.customBar:IsShown(), "custom seed/reset toolbar visible")
  truthy(P.cells[1].editBox:IsShown(), "per-family editor visible under Custom")

  -- Seed from Quiet, then tune gather independently
  click(P.seedBtns[1].frame)   -- Copy Quiet
  local gather = ns.Pacing.customFamily("gather")
  truthy(gather and gather.chance == 25 and gather.cooldown == 180)
  ns.Pacing.setCustomFamily("gather", 60, 45)
  local ch, cd = ns.Pacing.timing({ chance = 10, cooldown = 10, pinned = false }, { family = "gather" })
  eq(ch, 60); eq(cd, 45)

  -- Clearing gather falls back to the moment's own settings
  ns.Pacing.clearCustomFamily("gather")
  eq(ns.Pacing.customFamily("gather"), nil)
  ch, cd = ns.Pacing.timing({ chance = 10, cooldown = 10, pinned = false }, { family = "gather" })
  eq(ch, 10); eq(cd, 10)
  eq(#printed(), 0)
end)

test("Favors view toggles a draggable Buff Back preview placeholder and resets its position", function()
  local ns, db = loaded()
  ns.Window.open("favours")
  local F = ns.FavoursView
  eq(ns.BuffBack.previewing(), false)
  click(F.positionBtn.frame)
  eq(ns.BuffBack.previewing(), true)
  truthy(ns.BuffBack.isShown(), "preview placeholder is visible on screen")
  local card = ns.BuffBack.parts()
  eq(card.frame:GetAttribute("macrotext"), nil, "preview never arms a spell cast")

  -- Saving a position enables Reset position; clicking it clears buffBackAt
  ns.Store.setBuffBackAt(400, 300)
  F.refresh()
  eq(F.resetPosBtn.enabled, true)
  click(F.resetPosBtn.frame)
  eq(db.settings.buffBackAt, nil)

  -- Clicking Position card again hides the preview
  click(F.positionBtn.frame)
  eq(ns.BuffBack.previewing(), false)
  eq(ns.BuffBack.isShown(), false)
  eq(#printed(), 0)
end)

test("Smart pacing limits deep voices on Quiet via burst cap, 30s breather, and voice-depth scaling", function()
  local ns = loaded()
  speakAtOnce(ns)
  ns.Pacing.set("quiet")
  local sc = assert(ns.Store.addScene("Deep"))
  ns.Store.addLine(sc.id, "Line one.")
  for i = 1, 100 do
    ns.Store.addMoment("combat.enter", sc.id)
  end
  eq(ns.Pacing.bucketCap(), 2, "Deep voice on Quiet caps burst at 2 tokens")
  eq(ns.Pacing.minGap("normal"), 45, "Deep voice on Quiet enforces 45s breather between non-urgent lines")
  eq(ns.Pacing.minGap("urgent"), 2, "Urgent moments keep 2s floor")
  truthy(ns.Pacing.voiceScale() < 0.5, "100-moment voice dilutes non-urgent chance")
  truthy(ns.Pacing.earnRate() <= 0.0025, "100-moment voice earns tokens much slower on Quiet")
  eq(#printed(), 0)
end)

test("PacingView Escape cancels custom input edit without committing, and Integrations ok badge uses badgeBg", function()
  local ns = loaded()
  ns.Pacing.set("custom")
  ns.Pacing.setCustomFamily("spell", 40, 15)
  ns.Window.open("pacing")
  local cell = ns.PacingView.cells[1]
  typeInto(cell.chanceIn.edit, "99")
  press("ESCAPE", cell.chanceIn.edit)
  local ov = ns.Pacing.customFamily("spell")
  eq(ov.chance, 40, "Escape must not commit unsubmitted value")
  eq(cell.chanceIn:get(), "40", "Escape restores saved value in input")

  -- UI.Badge ok tone uses badgeBg (not sel) for contrast in Storybook
  ns.Theme.use("storybook")
  ns.Window.open("integrations")
  local badge = ns.IntegrationsView.cards[1].status
  badge:setTone("ok")
  eq(badge.border.fillKey, "badgeBg")
  eq(#printed(), 0)
end)
