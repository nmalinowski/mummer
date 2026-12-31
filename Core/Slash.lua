local _, ns = ...

-- /mummer and /mum. Lua 5.1 only.
local Slash = {}

local NO_SCENE_INTERVAL = 10
local LOG_LINES = 10

local lastNoScene, lastNotSaid

local function say(text) print(text) end
local function trim(s) return ns.Schema.trim(s) end

local commands = {}

function commands.mute()
  local muted = not ns.Store.settings().muted
  ns.Store.setMuted(muted)
  say(ns.L(muted and "SLASH_MUTED" or "SLASH_UNMUTED"))
end

-- What Mummer sees of the Escape menu and its button, and make it now if it can be made.
local function debugMenu()
  if not ns.GameMenu then say(ns.L("SLASH_DEBUG_MENU_MISSING")) return end
  ns.GameMenu.force()
  for _, line in ipairs(ns.GameMenu.report()) do say(line) end
end

-- What the Dialect page is doing: build it and report its frame, list and rules.
local function debugDialect()
  local view = ns.DialectView
  if not view then say(ns.L("SLASH_DEBUG_DIALECT_MISSING")) return end
  say(ns.L("SLASH_DEBUG_DIALECT_VIEW", tostring(ns.Window.current())))
  ns.Window.open("dialect")
  if view.rebuild then view.rebuild() end
  say(ns.L("SLASH_DEBUG_DIALECT_OPENED", tostring(ns.Window.current())))
  local frame = view.frame
  if not frame then say(ns.L("SLASH_DEBUG_DIALECT_NO_FRAME")) return end
  say(ns.L("SLASH_DEBUG_DIALECT_FRAME", tostring(frame:GetWidth()), tostring(frame:GetHeight()),
    tostring(frame:IsShown()), tostring(frame:IsVisible())))
  say(ns.L("SLASH_DEBUG_DIALECT_CHILDREN", tostring(select("#", frame:GetChildren()))))
  local list = view.list
  if list then
    say(ns.L("SLASH_DEBUG_DIALECT_LIST", tostring(list.frame:GetWidth()), tostring(list.frame:GetHeight()),
      tostring(#list.items), tostring(#list.rows)))
  else
    say(ns.L("SLASH_DEBUG_DIALECT_NO_LIST"))
  end
  local voice = ns.Store.voice()
  say(ns.L("SLASH_DEBUG_DIALECT_RULES", tostring(voice and voice.dialectWords and #voice.dialectWords or 0),
    tostring(voice and voice.dialectSounds and #voice.dialectSounds or 0)))
end

-- Debug messages on or off, the report of what the game blocked, or forgetting it; and two checks
-- for a bug report: what Mummer sees of the Escape menu, and of the Dialect page.
function commands.debug(arg)
  arg = arg:lower()
  if arg == "report" then ns.Debug.report() return end
  if arg == "menu" then debugMenu() return end
  if arg == "dialect" then debugDialect() return end
  if arg == "reset" then
    ns.Store.clearDiagnostics()
    say(ns.L("SLASH_DEBUG_RESET"))
    return
  end
  local on
  if arg == "on" then on = true
  elseif arg == "off" then on = false
  elseif arg == "" then on = not ns.Store.settings().debug
  else say(ns.L("SLASH_DEBUG_USAGE")) return end
  ns.Store.setDebug(on)
  say(ns.L(on and "SLASH_DEBUG_ON" or "SLASH_DEBUG_OFF"))
end

function commands.ooc()
  ns.Persona.setManual(true)
  say(ns.L("SLASH_NOW_OOC"))
end

function commands.ic()
  ns.Persona.setManual(false)
  say(ns.L("SLASH_NOW_IC"))
end

function commands.voice(name)
  local lower = name:lower()
  local names = {}
  for _, voice in ipairs(ns.Store.voices()) do
    if lower ~= "" and voice.name:lower() == lower then
      ns.Store.useVoice(voice.key)
      say(ns.L("SLASH_VOICE_NOW", voice.name))
      return
    end
    names[#names + 1] = voice.name
  end
  if lower == "" then say(ns.L("SLASH_VOICE_USAGE", table.concat(names, ", ")))
  else say(ns.L("SLASH_VOICE_UNKNOWN", name)) end
end

function commands.log()
  local entries = ns.Log.entries()
  if #entries == 0 then say(ns.L("SLASH_LOG_EMPTY")) return end
  for i = 1, math.min(LOG_LINES, #entries) do say(ns.Log.describe(entries[i])) end
end

local function inert(text) return ns.ScenePage and ns.ScenePage.inert(text) or text end

function Slash.testScene(scene, channelLabel, emoteLabel, ctx)
  local name = inert(scene.name)
  local channel = ns.Speaker.channelFor(scene)
  channel = channelLabel and channelLabel(channel) or channel
  local function show(text, emote)
    local suffix = ""
    if emote then
      suffix = emoteLabel and ns.L("SCENE_TEST_EMOTE", emoteLabel(emote)) or ns.L("SLASH_TEST_EMOTE", emote)
    end
    say(ns.L("SLASH_TEST_LINE", name, channel, text or "") .. suffix)
  end
  if scene.script and #scene.script > 0 then
    for _, step in ipairs(ns.Speaker.previewScript(scene, ctx)) do
      local body = step.command and ns.L("TEST_COMMAND", inert(step.command)) or step.text
      show(ns.L("TEST_STEP", step.at, body), step.emote)
    end
    return
  end
  local text, emote, _, why = ns.Speaker.preview(scene, ctx)
  if why then say(ns.L("TEST_CONDITION", why))
  elseif not text and not emote then say(ns.L("SLASH_TEST_NOLINES", name))
  else show(text, emote) end
end

function commands.test(name)
  if name == "" then say(ns.L("SLASH_TEST_USAGE")) return end
  local scene = ns.Store.scene(name)
  if not scene then say(ns.L("NO_SCENE", name)) return end
  Slash.testScene(scene)
end

-- A chat line cannot carry a pack: the window opens with the pack in a box to copy from.
function commands.export(name)
  local text, err
  if name ~= "" then
    local scene = ns.Store.scene(name)
    if not scene then say(ns.L("NO_SCENE", name)) return end
    text, err = ns.Pack.exportScene(scene.id)
  else
    text, err = ns.Pack.exportVoice(ns.Store.voice().key)
  end
  if not text then say(err or ns.L("EXPORT_FAILED")) return end
  ns.Bus.emit("ui.export", text)
end

-- Opens the window with a box to paste a pack into.
function commands.import()
  ns.Bus.emit("ui.import")
end

-- Links the selected roleplay profile to the active voice, or with "dismiss" just carries on.
function commands.link(arg)
  arg = arg:lower()
  if arg == "dismiss" then
    ns.Moments.setPaused(false)
    say(ns.L("SLASH_LINK_DISMISSED"))
  elseif arg == "" then
    local profile = ns.Persona.myProfile()
    if not profile or profile == "" then say(ns.L("SLASH_LINK_NO_PROFILE")) return end
    local voice = ns.Store.voice()
    ns.Store.linkProfile(voice.key, profile)
    ns.Moments.setPaused(false)
    say(ns.L("SLASH_LINK_DONE", profile, voice.name))
  else
    say(ns.L("SLASH_LINK_USAGE"))
  end
end

function commands.classes(arg)
  arg = arg:lower()
  if not ns.Premades or not ns.Premades.classAvailable() then say(ns.L("SLASH_CLASSES_NONE")) return end
  if arg == "on" or arg == "off" then
    local active = ns.Premades.setClassSet(arg == "on")
    if arg == "on" and not active then say(ns.L("SLASH_CLASSES_NOTHING")) return end
    say(ns.L(arg == "on" and "SLASH_CLASSES_ON" or "SLASH_CLASSES_OFF"))
  else
    say(ns.L(ns.Premades.hasClassSet() and "SLASH_CLASSES_IS_ON" or "SLASH_CLASSES_IS_OFF"))
  end
end

-- Adds the starter scenes this voice has none of by name (new ones arrive with updates).
function commands.starters()
  local added = ns.Premades and ns.Premades.addMissingStarters() or 0
  say(added > 0 and ns.L("SLASH_STARTERS_ADDED", added) or ns.L("SLASH_STARTERS_NONE"))
end

-- Which personality the voice speaks with, and the ones there are.
local function describePersonality(Personality)
  local key, from = Personality.effective()
  if key then
    say(ns.L(from == "profile" and "SLASH_PERSONALITY_IS_PROFILE" or "SLASH_PERSONALITY_IS", Personality.label(key)))
  else
    say(ns.L("SLASH_PERSONALITY_IS_NONE"))
  end
  local names = {}
  for _, choice in ipairs(Personality.list()) do names[#names + 1] = Personality.label(choice):lower() end
  say(ns.L("SLASH_PERSONALITY_LIST", table.concat(names, ", ")))
end

-- Shows or sets the voice's personality: a name, "profile" to follow the RP profile's traits, or "off".
function commands.personality(arg)
  local Personality = ns.Personality
  arg = arg:lower()
  if arg == "" then describePersonality(Personality) return end
  if arg == "off" then
    local voice = ns.Store.voice()
    ns.Store.updateVoice(voice.key, { personalityFromProfile = false, personality = "none" })
    Personality.apply()
    say(ns.L("SLASH_PERSONALITY_OFF"))
    return
  end
  if arg == "profile" then
    local key = Personality.useProfile(true)
    local _, from = Personality.effective()
    if from == "profile" then say(ns.L("SLASH_PERSONALITY_PROFILE", Personality.label(key)))
    else say(ns.L("SLASH_PERSONALITY_PROFILE_NONE")) end
    return
  end
  for _, choice in ipairs(Personality.list()) do
    if choice == arg or Personality.label(choice):lower() == arg then
      local now, from = Personality.choose(choice)
      if from == "profile" and now ~= choice then
        say(ns.L("SLASH_PERSONALITY_FALLBACK", Personality.label(choice), Personality.label(now)))
      else
        say(ns.L("SLASH_PERSONALITY_SET", Personality.label(choice)))
      end
      return
    end
  end
  say(ns.L("SLASH_PERSONALITY_UNKNOWN", arg))
end

-- Prints a tale about the zone you stand in; "say" tells it in /say instead.
function commands.lore(arg)
  local zone = ns.Client.readString(GetRealZoneText()) or ""
  local aloud = arg:lower() == "say"
  -- Checked before a tale is picked: picking one marks it heard.
  if aloud and ns.Client.chatLocked() then say(ns.L("SLASH_LORE_LOCKED")) return end
  local tale = ns.Lore.tale()
  if not tale then say(ns.L("SLASH_LORE_NONE", zone)) return end
  if aloud then
    ns.Client.chat(tale, "SAY")
  else
    say(ns.L("SLASH_LORE", zone, tale))
  end
end

-- Opens the first-run setup again: personality, dialect and the wheel key.
function commands.setup()
  ns.Setup.open()
end

-- Shows what's new in this release again.
function commands.news()
  ns.News.open()
end

-- Opens the favor ledger: who buffed, raised or cured you, and what you gave back.
function commands.favors()
  ns.Window.open("favours")
end
commands.favours = commands.favors   -- the British spelling, as 3.0.0 named it, still works

-- Whispers your target one polite line asking for a buff their class gives and you lack.
function commands.ask()
  local _, message = ns.Favours.ask("target")
  if message then say(message) end
end

-- Opens the lore journal: the zone tales heard so far.
function commands.journal()
  ns.Window.open("journal")
end

function commands.random(arg)
  if arg == "" then
    ns.Keys.randomLine()
  elseif arg:lower() == "emote" then
    if ns.Keys.randomEmote() == nil then say(ns.L("KEYS_NO_EMOTE")) end
  else
    say(ns.L("SLASH_RANDOM_USAGE"))
  end
end

function commands.last()
  local last = ns.Speaker.lastSaid()
  if not last then say(ns.L("SLASH_LAST_NONE")) return end
  ns.Window.showScene(last.sceneId, { editLine = last.lineId })
end

function commands.quirk()
  ns.Keys.quirk()
end

function commands.pace(name)
  name = name:lower()
  if name ~= "" and ns.Pacing.set(name) then
    say(ns.L("SLASH_PACE_NOW", name))
    return
  end
  say(ns.L("SLASH_PACE_CURRENT", ns.Pacing.current(), table.concat(ns.Pacing.names, ", ")))
end

-- Opens (or closes) the widget gallery.
function commands.gallery()
  ns.Bus.emit("ui.gallery")
end

-- Chooses a theme by name, or "auto"; without a name says which is chosen and what there is.
function commands.theme(name)
  local Theme = ns.Theme
  if not Theme then return end
  local names, labels = { "auto" }, { auto = ns.L("THEME_AUTO") }
  for _, theme in ipairs(Theme.list()) do
    names[#names + 1] = theme.name
    labels[theme.name] = theme.label
  end
  local lower = name:lower()
  if lower ~= "" and Theme.use(lower) then
    say(ns.L("SLASH_THEME_NOW", labels[lower] or lower))
    return
  end
  if lower == "" then
    local setting = Theme.setting()
    local label = labels[setting] or (Theme.get(setting) and ns.L[Theme.get(setting).label]) or setting
    say(ns.L("SLASH_THEME_USAGE", label, table.concat(names, ", ")))
  else say(ns.L("SLASH_THEME_UNKNOWN", name, table.concat(names, ", "))) end
end

-- Says there is no such scene, at most once every NO_SCENE_INTERVAL seconds (an action bar button
-- can be pressed over and over).
local function sayNoScene(name)
  local now = GetTime()
  if not lastNoScene or now - lastNoScene >= NO_SCENE_INTERVAL then
    lastNoScene = now
    say(ns.L("NO_SCENE", name))
  end
end

local function playScene(name)
  local scene = ns.Store.scene(name)
  if not scene then sayNoScene(name) return end
  -- Logged as the wheel and the scene keys log theirs: a waiting line when it is said or expires.
  local outcome, text = ns.Speaker.play(scene, {}, { hardware = true,
    onResult = function(result, sentText) ns.Log.add({ outcome = result, sceneId = scene.id, text = sentText }) end })
  if outcome ~= "primed" then
    ns.Log.add({ outcome = outcome, sceneId = scene.id, text = text,
                 wait = outcome == "cooldown" and ns.Speaker.cooldownLeft(scene) or nil })
  end
  if outcome == "said" or outcome == "primed" then
    ns.Store.countUse("scene", scene.id)   -- Most used (an action bar button runs this too)
    return
  end
  local now = GetTime()
  if lastNotSaid and now - lastNotSaid < NO_SCENE_INTERVAL then return end
  lastNotSaid = now
  say(ns.Log.describe({ outcome = outcome, sceneId = scene.id, wait = ns.Speaker.cooldownLeft(scene) }))
end

function Slash.handle(message)
  message = trim(message)
  if message == "" then
    ns.Bus.emit("ui.toggle")
    return
  end
  local word, rest = message:match("^(%S+)%s*(.*)$")
  local command = commands[word:lower()]
  if command then command(trim(rest)) else playScene(message) end
end

-- /mumplay: plays (Core/Stage.lua). With nothing after it, the prompter shows or hides; else one
-- word: stage (the Stage view), join (the newest offer), leave, cue (the player's line again), and
-- for the director places, start, pause, back, skip and end. A separate command, so no word of it
-- is kept from scene names.
local playCommands = {
  stage = function() ns.Window.open("stage") end,
  join = function()
    local offer = ns.Stage.offers()[1]
    if not offer then say(ns.L("SLASH_PLAY_NO_OFFER")) return end
    local ok, err = ns.Stage.join(offer.id)
    if not ok then say(err) end
  end,
  leave = function() ns.Stage.leave() end,
  cue = function() if not ns.Stage.cueAgain() then say(ns.L("SLASH_PLAY_NO_CUE")) end end,
  choose = function(arg) return ns.Stage.choose(tonumber(arg)) end,
  places = function(arg)
    if arg == "" then return ns.Stage.places() end
    local seconds = tonumber(arg)
    -- The countdown is shown with %d. A typo must not start a default countdown.
    if not (seconds and seconds >= 0 and seconds <= 2147483647) then
      say(ns.L("SLASH_PLAY_USAGE"))
      return true
    end
    return ns.Stage.places(seconds)
  end,
  start = function() return ns.Stage.start() end,
  pause = function() return ns.Stage.pause() end,
  back = function() return ns.Stage.back() end,
  skip = function() return ns.Stage.skip() end,
  ["end"] = function() return ns.Stage.finish() end,
}
local DIRECTOR_ONLY = { places = true, start = true, pause = true, back = true, skip = true, choose = true, ["end"] = true }

function Slash.handlePlay(message)
  message = trim(message)
  if message == "" then
    if ns.Prompter then ns.Prompter.toggle() end
    return
  end
  local word, rest = message:match("^(%S+)%s*(.*)$")
  word = word:lower()
  local command = playCommands[word]
  if not command or (rest ~= "" and word ~= "places" and word ~= "choose") then
    say(ns.L("SLASH_PLAY_USAGE"))
    return
  end
  local ok = command(rest)
  if DIRECTOR_ONLY[word] and not ok then
    local current = ns.Stage.current()
    if current and current.isDirector then say(ns.L("SLASH_PLAY_NOT_NOW"))
    else say(ns.L("SLASH_PLAY_DIRECTOR_ONLY")) end
  end
end

SLASH_MUMMERPLAY1 = "/mumplay"
SLASH_MUMMERPLAY2 = "/mummerplay"
SlashCmdList.MUMMERPLAY = ns.Guard.wrap(Slash.handlePlay, "SlashPlay")

SLASH_MUMMER1 = "/mummer"
SLASH_MUMMER2 = "/mum"
SlashCmdList.MUMMER = ns.Guard.wrap(Slash.handle, "Slash")

ns.Slash = Slash
