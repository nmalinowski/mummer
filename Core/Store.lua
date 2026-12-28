local _, ns = ...

-- Voices, scenes, lines, moments and the wheel. The only module that mutates saved data.
-- Every mutation emits one "store.changed" with (what, voiceKey, id). Lua 5.1 only.
local Store = {}

local MAX_TEXT = 255
local MAX_COOLDOWN = 3600
local WHEEL_SLOTS = 8
local WHEEL_PAGES = 10
local WHEEL_SCALE_MIN, WHEEL_SCALE_MAX = 0.6, 1.5
local LORE_TALES_MAX = 9   -- tales a zone may have, numbered from 1
local CHANNELS = { SAY = true, YELL = true, EMOTE = true, PARTY = true, RAID = true, INSTANCE = true, AUTO = true, PET = true }

local db, charDb, charKey

local function L(key) return ns.L(key) end
local function trim(s) return ns.Schema.trim(s) end
-- Any edit to a premade scene or its lines makes it the player's own.
local function touched(scene) scene.premade = nil end
local function emit(what, voiceKey, id) ns.Bus.emit("store.changed", what, voiceKey, id) end
local function clampNumber(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
-- A finite number: not NaN and not infinite.
local function isNumber(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

local function newId()
  local id = db.settings.nextId
  db.settings.nextId = id + 1
  return id
end

local function emptyPage()
  local page = {}
  for i = 1, WHEEL_SLOTS do page[i] = false end
  return page
end

local function copyTable(source)
  local out = {}
  for k, v in pairs(source) do out[k] = type(v) == "table" and copyTable(v) or v end
  return out
end

-- Call visit(page, slotIndex, slot) for every slot on the pages that holds a scene.
local function forEachSceneSlot(pages, visit)
  for _, page in ipairs(pages) do
    for s = 1, WHEEL_SLOTS do
      local slot = page[s]
      if slot and slot.kind == "scene" then visit(page, s, slot) end
    end
  end
end

-- Voices ---------------------------------------------------------------

local function newVoiceKey()
  local highest = 0
  for key in pairs(db.voices) do
    local n = tonumber(key:match("^v(%d+)$"))
    if n and n > highest then highest = n end
  end
  local n = math.max(highest + 1, db.settings.nextVoice or 1)
  db.settings.nextVoice = n + 1   -- remembered so a deleted voice's key is never reused
  return "v" .. n
end

local function voiceNameTaken(name, exceptKey)
  local lower = name:lower()
  for key, voice in pairs(db.voices) do
    if key ~= exceptKey and voice.name:lower() == lower then return true end
  end
  return false
end

local function uniqueVoiceName(name)
  if not voiceNameTaken(name) then return name end
  local n = 2
  while voiceNameTaken(name .. " " .. n) do n = n + 1 end
  return name .. " " .. n
end

local function createVoice(name)
  local key = newVoiceKey()
  local voice = {
    key = key, name = name, fallbackTarget = "friend", neutralHonorific = "friend",
    dialect = "none", dialectCustom = "", dialectCustomName = "", dialectAccept = false, dialectLive = false, dialectStrength = 100,
    dialectWords = {}, dialectSounds = {}, speechDrunk = false, speechHurt = false,
    manner = "none", mannerLevel = 0, keepWords = {},
    tongueOn = false, tongueName = "", tongueWords = {}, tongueRules = {},
    personality = "none", personalityFromProfile = false,
    dialectChannels = { say = true, emote = true, group = true, guild = true },
    rpProfiles = {}, scenes = {}, moments = {}, wheel = { pages = { emptyPage() }, names = { false } },
    sceneKeys = { false, false, false, false, false, false, false, false, false, false },
    usage = { scenes = {}, emotes = {} },
  }
  db.voices[key] = voice
  return voice
end

-- A new character's first voice is named for the character, with the realm added (and then a
-- number) only when another voice already has that name.
local function firstVoiceName(key)
  local name, realm = tostring(key):match("^(.-)%-(.*)$")
  if not name or name == "" then name = tostring(key) end
  if voiceNameTaken(name) then
    name = realm and realm ~= "" and (name .. " - " .. realm) or name
    name = uniqueVoiceName(name)
  end
  return name
end

function Store.load(rawDb, rawCharDb, key)
  local notes
  db, charDb, notes = ns.Schema.repair(rawDb, rawCharDb)
  charKey = key
  for _, text in ipairs(notes) do print(text) end
  if not db.chars[charKey] then
    local voice = createVoice(firstVoiceName(charKey))
    db.chars[charKey] = voice.key
    -- Guarded: an error in the starter set must not stop the saved data from being kept.
    if ns.Premades and ns.Premades.installStarter then
      ns.Guard.wrap(ns.Premades.installStarter, "Premades.installStarter")(voice)
    end
  end
  -- What waited for the saved data (the moments' detectors, a record of a blocked action) goes on now.
  ns.Bus.emit("store.loaded")
  return db, charDb
end

-- Whether Store.load has run: before it there is no saved data to show or change.
function Store.ready() return db ~= nil end

function Store.settings() return db.settings end

-- Window and minimap places are the UI's own state: kept in settings, held to the Schema's limits,
-- and announced to no one (nothing else depends on them).
local WINDOW_LIMITS = { w = { 720, 1400 }, h = { 460, 1000 }, scale = { 0.6, 1.5 } }

-- fields: any of x, y (the window's top left, in its own units), w, h, scale. x and y go together.
function Store.setWindow(fields)
  local window = db.settings.window
  for key, range in pairs(WINDOW_LIMITS) do
    if isNumber(fields[key]) then window[key] = clampNumber(fields[key], range[1], range[2]) end
  end
  if isNumber(fields.x) and isNumber(fields.y) then window.x, window.y = fields.x, fields.y end
end

-- fields: angle (degrees round the minimap), hidden (boolean).
function Store.setMinimap(fields)
  local settings = db.settings
  if isNumber(fields.angle) then settings.minimapAngle = fields.angle % 360 end
  if type(fields.hidden) == "boolean" then settings.minimapHidden = fields.hidden end
end

-- The context wheel's scale (0.6 to 1.5), saved. Announces settings.changed ("wheelScale").
function Store.setWheelScale(scale)
  if not isNumber(scale) then return false end
  db.settings.wheelScale = clampNumber(scale, WHEEL_SCALE_MIN, WHEEL_SCALE_MAX)
  ns.Bus.emit("settings.changed", "wheelScale")
  return true
end

-- The first-run welcome has been shown (saved for the account).
function Store.setSeenWelcome(seen)
  db.settings.seenWelcome = seen and true or false
end

-- Mute or unmute (saved). Muting drops a line a moment held for the speak key, so it is not sent
-- later; a line or script step the player played from the wheel or /mum is kept, as mute only
-- silences moments. Says nothing in chat; announces settings.changed ("muted").
function Store.setMuted(muted)
  db.settings.muted = muted and true or false
  if db.settings.muted and ns.Prime then ns.Prime.clear(true) end
  ns.Bus.emit("settings.changed", "muted")
end

-- Where automatic lines are held back: "off", "raid", "raidpvp" or "all" (Schema repairs the word).
-- Like mute, this silences moments only; a line played from the wheel or /mum is kept.
-- Says nothing in chat; announces settings.changed ("quietInstances").
function Store.setQuietInstances(value)
  db.settings.quietInstances = value
  ns.Bus.emit("settings.changed", "quietInstances")
end

-- How long a line waits outdoors for a key press or a click, in whole seconds (1 to 120), saved.
-- Announces settings.changed ("primeExpiry").
function Store.setPrimeExpiry(seconds)
  if not isNumber(seconds) then return false end
  db.settings.primeExpiry = clampNumber(math.floor(seconds + 0.5), 1, ns.Schema.PRIME_EXPIRY_MAX)
  ns.Bus.emit("settings.changed", "primeExpiry")
  return true
end

-- Whether only the Speak key binding sends a waiting line (else any key press or click does), saved.
-- Announces settings.changed ("speakKey").
function Store.setSpeakKey(on)
  db.settings.speakKey = on and true or false
  ns.Bus.emit("settings.changed", "speakKey")
end

-- A choice saved in settings and announced as settings.changed (what). Only the keys listed here.
local SETTING_CHECKS = {
  wheelTap = function(v) return v == "play" or v == "stay" end,
  wheelPageRing = function(v) return type(v) == "boolean" end,
  reduceMotion = function(v) return type(v) == "boolean" end,
  primeCard = function(v) return type(v) == "boolean" end,
  setupDone = function(v) return type(v) == "boolean" end,
  newsSeen = function(v) return type(v) == "string" end,
  stageAccent = function(v) return type(v) == "boolean" end,
  stageTongue = function(v) return type(v) == "boolean" end,
  buffBack = function(v) return type(v) == "boolean" end,
  services = function(v) return type(v) == "boolean" end,
}
function Store.setSetting(what, value)
  local check = SETTING_CHECKS[what]
  if not check or not check(value) then return false end
  db.settings[what] = value
  ns.Bus.emit("settings.changed", what)
  return true
end

-- Where the waiting line's card was dragged to (its center, in UIParent units); nil puts it back.
function Store.setPrimeCardAt(x, y)
  if isNumber(x) and isNumber(y) then db.settings.primeCardAt = { x = x, y = y }
  else db.settings.primeCardAt = nil end
end

-- Where the play prompter was dragged to (its center, in UIParent units); nil puts it back.
function Store.setStagePrompterAt(x, y)
  if isNumber(x) and isNumber(y) then db.settings.stagePrompterAt = { x = x, y = y }
  else db.settings.stagePrompterAt = nil end
end

-- Plays ----------------------------------------------------------------
-- The account's plays (Core/Play.lua), shared by every character. Each change announces
-- store.changed ("plays", nil, id).

local MAX_PLAYS = 100

function Store.plays() return db.plays end

function Store.play(id)
  for _, play in ipairs(db.plays) do
    if play.id == id then return play end
  end
  return nil
end

local function playNameTaken(name, exceptId)
  local lower = name:lower()
  for _, play in ipairs(db.plays) do
    if play.id ~= exceptId and play.name:lower() == lower then return true end
  end
  return false
end

-- A play's name with " 2", " 3"... added when another play already has it.
function Store.uniquePlayName(name, exceptId)
  name = ns.Play.cleanName(name)
  if name == "" then name = L("STAGE_UNTITLED") end
  if not playNameTaken(name, exceptId) then return name end
  local n = 2
  local function numberedName() return ns.Play.cleanName(ns.Schema.cut(name, ns.Play.MAX_NAME - 4)) .. " " .. n end
  while playNameTaken(numberedName(), exceptId) do n = n + 1 end
  return numberedName()
end

-- Save a play (from Play.parse or another player): a new one when id is nil. Returns its id, or
-- nil and a message.
function Store.savePlay(id, name, play)
  local clean = ns.Play.clean(play)
  if not clean then return nil, L("STAGE_PLAY_EMPTY") end
  local existing = id and Store.play(id)
  if id and not existing then return nil, L("STAGE_PLAY_GONE") end
  if not existing and #db.plays >= MAX_PLAYS then return nil, L("STAGE_PLAY_FULL") end
  clean.name = Store.uniquePlayName(name, id)
  if existing then
    clean.id = existing.id
    for i, other in ipairs(db.plays) do if other == existing then db.plays[i] = clean end end
  else
    clean.id = db.settings.nextPlay
    db.settings.nextPlay = clean.id + 1
    db.plays[#db.plays + 1] = clean
  end
  emit("plays", nil, clean.id)
  return clean.id
end

function Store.deletePlay(id)
  for i, play in ipairs(db.plays) do
    if play.id == id then
      table.remove(db.plays, i)
      emit("plays", nil, id)
      return true
    end
  end
  return false
end

-- The saved play with this fingerprint (Play.fingerprint), or nil.
function Store.playByFingerprint(fingerprint)
  for _, play in ipairs(db.plays) do
    if ns.Play.fingerprint(play) == fingerprint then return play end
  end
  return nil
end

-- Showings ---------------------------------------------------------------
-- Plays put on the calendar (Core/StageCalendar.lua). Each change announces store.changed
-- ("showings", nil, id).

local MAX_SHOWINGS = 50

function Store.showings() return db.showings end

function Store.showing(id)
  for _, showing in ipairs(db.showings) do
    if showing.id == id then return showing end
  end
  return nil
end

-- Keep a showing; the oldest goes when there are MAX_SHOWINGS already. Returns its id.
function Store.addShowing(showing)
  if #db.showings >= MAX_SHOWINGS then table.remove(db.showings, 1) end
  showing.id = db.settings.nextShowing
  db.settings.nextShowing = showing.id + 1
  db.showings[#db.showings + 1] = showing
  emit("showings", nil, showing.id)
  return showing.id
end

-- Change a showing's fields: changes = { seen = true }, { mods = {} } and the like.
function Store.updateShowing(id, changes)
  local showing = Store.showing(id)
  if not showing then return false end
  for key, value in pairs(changes) do showing[key] = value end
  emit("showings", nil, id)
  return true
end

function Store.forgetShowing(id)
  for i, showing in ipairs(db.showings) do
    if showing.id == id then
      table.remove(db.showings, i)
      emit("showings", nil, id)
      return true
    end
  end
  return false
end

-- Favors ----------------------------------------------------------------
-- Who buffed, raised or cured the player (Core/Favours.lua), oldest first. Each change announces
-- store.changed ("favours", nil, id).

local MAX_FAVOURS = 300   -- for each character: one busy character never pushes out another's

function Store.favours() return db.favours end

function Store.favour(id)
  for _, favour in ipairs(db.favours) do
    if favour.id == id then return favour end
  end
  return nil
end

-- Keep a favor; the owner's oldest goes when they have MAX_FAVOURS already. Returns its id.
function Store.addFavour(favour)
  local count, oldest = 0, nil
  for i, kept in ipairs(db.favours) do
    if kept.owner == favour.owner then
      count = count + 1
      oldest = oldest or i
    end
  end
  if count >= MAX_FAVOURS then table.remove(db.favours, oldest) end
  favour.id = db.settings.nextFavour
  db.settings.nextFavour = favour.id + 1
  db.favours[#db.favours + 1] = favour
  emit("favours", nil, favour.id)
  return favour.id
end

function Store.updateFavour(id, changes)
  local favour = Store.favour(id)
  if not favour then return false end
  for key, value in pairs(changes) do favour[key] = value end
  emit("favours", nil, id)
  return true
end

-- Forget every favor of one owner, with one change for everything that shows them.
function Store.forgetFavoursOf(owner)
  local kept, gone = {}, 0
  for _, favour in ipairs(db.favours) do
    if favour.owner == owner then gone = gone + 1 else kept[#kept + 1] = favour end
  end
  if gone == 0 then return 0 end
  db.favours = kept
  emit("favours")
  return gone
end

function Store.forgetFavour(id)
  for i, favour in ipairs(db.favours) do
    if favour.id == id then
      table.remove(db.favours, i)
      emit("favours", nil, id)
      return true
    end
  end
  return false
end

-- The blessing a paladin gives a class first (Core/Favours.lua); nil goes back to the default.
function Store.setBlessing(class, spellId)
  if type(class) ~= "string" then return end
  db.settings.blessings[class] = type(spellId) == "number" and spellId or nil
  ns.Bus.emit("settings.changed", "blessings")
end

function Store.setBuffBackAt(x, y)
  if isNumber(x) and isNumber(y) then db.settings.buffBackAt = { x = x, y = y }
  else db.settings.buffBackAt = nil end
end

-- A zone tale was heard (the lore journal). zone: the English zone name; n: the tale's number.
function Store.markLoreHeard(zone, n)
  if type(zone) ~= "string" or not isNumber(n) or n < 1 or n > LORE_TALES_MAX or n ~= math.floor(n) then
    return false
  end
  local heard = db.settings.loreHeard
  local list = heard[zone] or {}
  for _, number in ipairs(list) do if number == n then return false end end
  list[#list + 1] = n
  table.sort(list)
  heard[zone] = list
  ns.Bus.emit("settings.changed", "loreHeard")
  return true
end

function Store.loreHeard() return db.settings.loreHeard end

-- Whether the window closes when combat starts (and opens again after), saved. Announces
-- settings.changed ("hideInCombat").
function Store.setHideInCombat(on)
  db.settings.hideInCombat = on and true or false
  ns.Bus.emit("settings.changed", "hideInCombat")
end

-- Debug messages in chat, saved. Announces settings.changed ("debug").
function Store.setDebug(on)
  db.settings.debug = on and true or false
  ns.Bus.emit("settings.changed", "debug")
end

-- What the game blocked (Core/Debug.lua): the records, newest first, and per client build the
-- features it forbade. Announce settings.changed ("diagnostics").
local MAX_DIAGNOSTICS = 20
local DIAGNOSTIC_TEXT = { "event", "func", "during", "date", "build", "flavor" }

function Store.diagnostics() return db.diagnostics end

function Store.addDiagnostic(record)
  if type(record) ~= "table" or type(record.event) ~= "string" then return false end
  local clean = { at = isNumber(record.at) and record.at or nil, combat = record.combat == true or nil,
    lasting = record.lasting == true or nil }
  for _, field in ipairs(DIAGNOSTIC_TEXT) do
    if type(record[field]) == "string" then clean[field] = ns.Schema.cut(record[field], MAX_TEXT) end
  end
  table.insert(db.diagnostics, 1, clean)
  for i = #db.diagnostics, MAX_DIAGNOSTICS + 1, -1 do db.diagnostics[i] = nil end
  ns.Bus.emit("settings.changed", "diagnostics")
  return true
end

-- The features forbidden on a build ({ [name] = true }), or nil.
function Store.blockedFor(build) return db.blocked[build] end

function Store.setBlocked(build, name)
  if type(build) ~= "string" or type(name) ~= "string" then return false end
  db.blocked[build] = db.blocked[build] or {}
  db.blocked[build][name] = true
  ns.Bus.emit("settings.changed", "diagnostics")
  return true
end

-- Forget every record and every forbidden feature: each is tried again from the next load.
function Store.clearDiagnostics()
  db.diagnostics = {}
  db.blocked = {}
  ns.Bus.emit("settings.changed", "diagnostics")
end

function Store.char() return charDb end

-- Whether hearing a tongue can raise fluency on this character. Quiet: nothing is printed.
function Store.setTongueLearn(on)
  if type(charDb) ~= "table" then return false end
  charDb.tongueLearn = on and true or false
  return true
end
function Store.voice() return db.voices[db.chars[charKey]] end

function Store.voices()
  local list = {}
  for _, voice in pairs(db.voices) do list[#list + 1] = voice end
  table.sort(list, function(a, b)
    local nameA, nameB = a.name:lower(), b.name:lower()
    if nameA ~= nameB then return nameA < nameB end
    return a.key < b.key
  end)
  return list
end

function Store.voiceByKey(key) return db.voices[key] end

function Store.useVoice(key)
  if not db.voices[key] then return false, L("VOICE_MISSING") end
  db.chars[charKey] = key
  emit("active", key)
  return true
end

function Store.newVoice(name)
  name = trim(name)
  if name == "" then name = L("VOICE_NEW_NAME") end
  local voice = createVoice(uniqueVoiceName(name))
  emit("voice", voice.key)
  return voice
end

local function copyVoiceSettings(voice, source)
  voice.fallbackTarget, voice.neutralHonorific = source.fallbackTarget, source.neutralHonorific
  voice.dialect, voice.dialectCustom, voice.dialectCustomName = source.dialect, source.dialectCustom, source.dialectCustomName
  voice.dialectAccept, voice.dialectLive = source.dialectAccept, source.dialectLive
  voice.dialectWords, voice.dialectSounds = copyTable(source.dialectWords or {}), copyTable(source.dialectSounds or {})
  voice.dialectStrength, voice.dialectChannels = source.dialectStrength, copyTable(source.dialectChannels or {})
  voice.speechDrunk, voice.speechHurt = source.speechDrunk == true, source.speechHurt == true
  voice.manner, voice.mannerLevel = source.manner or "none", source.mannerLevel or 0
  voice.keepWords = copyTable(source.keepWords or {})
  voice.tongueOn, voice.tongueName = source.tongueOn == true, source.tongueName or ""
  voice.tongueWords = copyTable(source.tongueWords or {})
  voice.tongueRules = copyTable(source.tongueRules or {})
  voice.personality, voice.personalityFromProfile = source.personality, source.personalityFromProfile == true
  -- The copied scenes are the installed personality's, so the copy has it installed too.
  voice.personalityInstalled = source.personalityInstalled
end

-- Copies the source's scenes (with their lines) and then its moments under new ids. Returns the map
-- of source scene id -> copied scene id.
local function copyScenesAndMoments(voice, source)
  local sceneMap = {}
  for _, scene in ipairs(source.scenes) do
    local copy = copyTable(scene)
    copy.id = newId()
    sceneMap[scene.id] = copy.id
    for _, line in ipairs(copy.lines) do line.id = newId() end
    voice.scenes[#voice.scenes + 1] = copy
  end
  -- A reply may point forward to a scene copied later.
  for _, scene in ipairs(voice.scenes) do
    if scene.replies then
      for _, rule in ipairs(scene.replies) do rule.sceneId = sceneMap[rule.sceneId] end
    end
  end
  for _, moment in ipairs(source.moments) do
    local copy = copyTable(moment)
    copy.id = newId()
    if copy.sceneId and sceneMap[copy.sceneId] then copy.sceneId = sceneMap[copy.sceneId] end
    voice.moments[#voice.moments + 1] = copy
  end
  return sceneMap
end

-- The source's wheel with every scene slot pointed at the copied scene.
local function copyWheel(source, sceneMap)
  local pages = {}
  for i, page in ipairs(source.wheel.pages) do pages[i] = copyTable(page) end
  forEachSceneSlot(pages, function(page, s, slot)
    if sceneMap[slot.id] then slot.id = sceneMap[slot.id] else page[s] = false end   -- no copy: an empty slot
  end)
  return { pages = pages, names = copyTable(source.wheel.names or {}) }
end

function Store.duplicateVoice(key, name)
  local source = db.voices[key]
  if not source then return nil, L("VOICE_MISSING") end
  name = trim(name)
  if name == "" then name = source.name end
  local voice = createVoice(uniqueVoiceName(name))
  copyVoiceSettings(voice, source)
  local sceneMap = copyScenesAndMoments(voice, source)
  voice.wheel = copyWheel(source, sceneMap)
  voice.sceneKeys = {}
  for n = 1, ns.Schema.SCENE_KEYS do
    local id = source.sceneKeys and source.sceneKeys[n]
    voice.sceneKeys[n] = id and sceneMap[id] or false
  end
  voice.usage = { scenes = {}, emotes = {} }
  -- rpProfiles stay empty: one RP profile should not map to two voices.
  emit("voice", voice.key)
  return voice
end

function Store.renameVoice(key, name)
  local voice = db.voices[key]
  if not voice then return false, L("VOICE_MISSING") end
  name = trim(name)
  if name == "" then return false, L("VOICE_NAME_EMPTY") end
  if voiceNameTaken(name, key) then return false, L("VOICE_NAME_TAKEN") end
  voice.name = name
  emit("voice", key)
  return true
end

function Store.deleteVoice(key)
  if not db.voices[key] then return false, L("VOICE_MISSING") end
  if db.chars[charKey] == key then return false, L("VOICE_IN_USE") end
  db.voices[key] = nil
  for name, voiceKey in pairs(db.chars) do
    if voiceKey == key then db.chars[name] = nil end   -- other characters get a fresh voice at next login
  end
  emit("voice", key)
  return true
end

-- A voice's own words: fields = { fallbackTarget, neutralHonorific }, either or both. Each is one
-- short word or phrase, trimmed, with no escape codes; an empty one is refused and nothing changes.
local VOICE_WORDS = { "fallbackTarget", "neutralHonorific" }
local MAX_WORD = ns.Schema.MAX_WORD
local MAX_CUSTOM = 255
local MAX_CUSTOM_NAME = 32   -- bytes in the custom dialect's name
-- Bytes in each side of a dialect builder rule: the word or sound, and what it becomes.
local RULE_FROM_BYTES, RULE_TO_BYTES = 40, 80

-- A word list from the window: a table, or one string split on pattern (commas, or commas and spaces).
local function wordList(value, maxWords, maxBytes, pattern)
  if type(value) == "string" then
    local list = {}
    for word in value:gmatch(pattern) do list[#list + 1] = word end
    value = list
  end
  return ns.Schema.cleanWordList(value, maxWords, maxBytes)
end

function Store.updateVoice(key, fields)
  local voice = db.voices[key]
  if not voice then return false, L("VOICE_MISSING") end
  if type(fields) ~= "table" then return false end
  local clean = {}
  for _, field in ipairs(VOICE_WORDS) do
    local value = fields[field]
    if value ~= nil then
      local word = trim(ns.Schema.cut(trim(ns.Schema.stripEscapes(tostring(value), "drop")), MAX_WORD))
      if word == "" then return false, L("VOICE_WORD_EMPTY") end
      clean[field] = word
    end
  end
  for field, word in pairs(clean) do voice[field] = word end
  -- Dialect: a known name, a custom dictionary (lowercase "word = replacement" pairs), and whether
  -- to accept the translations of a dialect addon too. All three are optional and freely editable.
  if fields.dialect ~= nil then
    local name = trim(tostring(fields.dialect))
    if name == "" or ns.Dialect.known(name) then voice.dialect = name == "" and "none" or name end
  end
  if fields.dialectCustom ~= nil then
    local custom = ns.Schema.cut(trim(ns.Schema.stripEscapes(tostring(fields.dialectCustom), "drop")), MAX_CUSTOM)
    voice.dialectCustom = trim(custom)
  end
  if fields.dialectCustomName ~= nil then
    local name = ns.Schema.cut(trim(ns.Schema.stripEscapes(tostring(fields.dialectCustomName), "drop")), MAX_CUSTOM_NAME)
    voice.dialectCustomName = trim(name)
  end
  -- The builder's rule lists. Rows may be half-typed as they are being edited, so a rule with one
  -- side still empty is kept; the engine only applies rules with both sides.
  if fields.dialectWords ~= nil then
    voice.dialectWords = (ns.Schema.cleanRules(fields.dialectWords, RULE_FROM_BYTES, RULE_TO_BYTES))
  end
  if fields.dialectSounds ~= nil then
    voice.dialectSounds = (ns.Schema.cleanRules(fields.dialectSounds, RULE_FROM_BYTES, RULE_TO_BYTES))
  end
  if type(fields.dialectAccept) == "boolean" then voice.dialectAccept = fields.dialectAccept end
  if type(fields.dialectLive) == "boolean" then voice.dialectLive = fields.dialectLive end
  -- Whether drink slurs the voice's lines and a bad wound breaks them up (Condition.affect).
  if type(fields.speechDrunk) == "boolean" then voice.speechDrunk = fields.speechDrunk end
  if type(fields.speechHurt) == "boolean" then voice.speechHurt = fields.speechHurt end
  local manners = { none = true, stutter = true, lisp = true, hiss = true, growl = true }
  if type(fields.manner) == "string" and manners[fields.manner] then voice.manner = fields.manner end
  if isNumber(fields.mannerLevel) then voice.mannerLevel = clampNumber(math.floor(fields.mannerLevel), 0, 3) end
  if fields.keepWords ~= nil then voice.keepWords = wordList(fields.keepWords, ns.Schema.MAX_KEEP_WORDS, MAX_WORD, "[^,]+") end
  if type(fields.tongueOn) == "boolean" then voice.tongueOn = fields.tongueOn end
  if fields.tongueName ~= nil then
    local name = ns.Schema.stripEscapes(tostring(fields.tongueName), "drop"):gsub("[%[%]]", "")
    voice.tongueName = trim(ns.Schema.cut(trim(name), MAX_CUSTOM_NAME))
  end
  if fields.tongueWords ~= nil then
    voice.tongueWords = wordList(fields.tongueWords, ns.Schema.MAX_TONGUE_WORDS, ns.Schema.MAX_TONGUE_WORD, "[^,%s]+")
  end
  if fields.tongueRules ~= nil then
    voice.tongueRules = (ns.Schema.cleanRules(fields.tongueRules, RULE_FROM_BYTES, RULE_TO_BYTES))
  end
  if voice.tongueOn and voice.tongueName ~= "" and ns.Tongue and ns.Tongue.claim then ns.Tongue.claim(voice.tongueName) end
  -- The voice's personality preset (Personality.lua): a known key or "none", and whether the RP
  -- profile's personality traits choose it first.
  if type(fields.personality) == "string" and (fields.personality == "none" or (ns.Personality and ns.Personality.known(fields.personality))) then
    voice.personality = fields.personality
  end
  if type(fields.personalityFromProfile) == "boolean" then voice.personalityFromProfile = fields.personalityFromProfile end
  if isNumber(fields.dialectStrength) then
    voice.dialectStrength = clampNumber(math.floor(fields.dialectStrength), 0, 100)
  end
  if type(fields.dialectChannels) == "table" then
    voice.dialectChannels = ns.Schema.cleanDialectChannels(fields.dialectChannels)
  end
  emit("voice", key)
  return true
end

-- RP profile links -----------------------------------------------------

-- The key of the voice a roleplay profile name is linked to, or nil.
function Store.voiceForProfile(name)
  if type(name) ~= "string" then return nil end
  for key, voice in pairs(db.voices) do
    for _, linked in ipairs(voice.rpProfiles) do
      if linked == name then return key end
    end
  end
  return nil
end

local function removeProfile(voice, name)
  local removed = false
  for i = #voice.rpProfiles, 1, -1 do
    if voice.rpProfiles[i] == name then table.remove(voice.rpProfiles, i); removed = true end
  end
  return removed
end

-- Links a profile name to one voice only: it moves off any other voice. A voice may have several names.
function Store.linkProfile(voiceKey, name)
  local voice = db.voices[voiceKey]
  if not voice then return false, L("VOICE_MISSING") end
  if type(name) ~= "string" or name == "" then return false end
  for _, other in pairs(db.voices) do
    if other ~= voice then removeProfile(other, name) end
  end
  if not Store.voiceForProfile(name) then voice.rpProfiles[#voice.rpProfiles + 1] = name end
  emit("link", voiceKey)
  return true
end

-- Removes a profile name from whichever voice holds it. True when it was linked.
function Store.unlinkProfile(name)
  local key = Store.voiceForProfile(name)
  if not key then return false end
  removeProfile(db.voices[key], name)
  emit("link", key)
  return true
end

-- Scenes ---------------------------------------------------------------

local function sceneNameTaken(voice, name, exceptId)
  local lower = name:lower()
  for _, scene in ipairs(voice.scenes) do
    if scene.id ~= exceptId and scene.name:lower() == lower then return true end
  end
  return false
end

local function findScene(voice, id)
  for i, scene in ipairs(voice.scenes) do
    if scene.id == id then return scene, i end
  end
end

-- The slash command reads the first word as a command, so no scene name may begin with one.
local function startsWithReserved(name) return ns.Schema.isReservedName(name) end

-- A typed scene name: trimmed and cut to the saved limit, as the saved data is repaired to.
local function sceneName(name) return trim(ns.Schema.cut(trim(name), ns.Schema.MAX_NAME)) end

function Store.scene(idOrName)
  local voice = Store.voice()
  if type(idOrName) == "number" then return (findScene(voice, idOrName)) end
  if type(idOrName) ~= "string" then return nil end
  local lower = trim(idOrName):lower()
  for _, scene in ipairs(voice.scenes) do
    if scene.name:lower() == lower then return scene end
  end
end

function Store.addScene(name)
  local voice = Store.voice()
  name = sceneName(name)
  if name == "" then return nil, L("SCENE_NAME_EMPTY") end
  if startsWithReserved(name) then return nil, L("SCENE_NAME_RESERVED") end
  if sceneNameTaken(voice, name) then return nil, L("SCENE_NAME_TAKEN") end
  local scene = { id = newId(), name = name, channel = "SAY", cooldown = 0, enabled = true, tags = {}, lines = {}, echoGesture = true }
  voice.scenes[#voice.scenes + 1] = scene
  emit("scene", voice.key, scene.id)
  return scene
end

local cleanFragments, cleanConditions, cleanScript   -- defined with the lines below

function Store.updateScene(id, fields)
  local voice = Store.voice()
  local scene = findScene(voice, id)
  if not scene then return false, L("SCENE_MISSING") end
  fields = fields or {}
  local name
  if fields.name ~= nil then
    name = sceneName(fields.name)
    if name == "" then return false, L("SCENE_NAME_EMPTY") end
    if startsWithReserved(name) then return false, L("SCENE_NAME_RESERVED") end
    if sceneNameTaken(voice, name, id) then return false, L("SCENE_NAME_TAKEN") end
  end
  if name then scene.name = name end
  if fields.channel ~= nil and CHANNELS[fields.channel] then scene.channel = fields.channel end
  if fields.emote ~= nil then
    scene.emote = (type(fields.emote) == "string" and fields.emote ~= "") and fields.emote or nil
  end
  if isNumber(fields.cooldown) then scene.cooldown = clampNumber(fields.cooldown, 0, MAX_COOLDOWN) end
  if type(fields.enabled) == "boolean" then scene.enabled = fields.enabled end
  if fields.script == false then scene.script = nil
  elseif fields.script ~= nil then scene.script = cleanScript(fields.script) end
  if type(fields.tags) == "table" then scene.tags = copyTable(fields.tags) end
  if fields.icon == false then scene.icon = nil
  elseif fields.icon ~= nil and ns.Schema.isIcon(fields.icon) then scene.icon = fields.icon end
  if fields.currently ~= nil then
    local text = type(fields.currently) == "string" and ns.Schema.cut(trim(fields.currently), MAX_TEXT) or ""
    scene.currently = text ~= "" and text or nil
  end
  if type(fields.echoGesture) == "boolean" then scene.echoGesture = fields.echoGesture end
  touched(scene)
  emit("scene", voice.key, id)
  return true
end

-- Conversational replies ----------------------------------------------------------------

-- Add a reply rule to a scene: when `match` is heard in chat, the scene `replySceneId` is spoken.
-- Returns the updated replies list, or nil and an error.
function Store.addReply(sceneId, match, replySceneId, afterScene)
  local voice = Store.voice()
  local scene = findScene(voice, sceneId)
  if not scene then return nil, L("SCENE_MISSING") end
  local replyScene = findScene(voice, replySceneId)
  if not replyScene then return nil, L("SCENE_MISSING") end
  match = trim(type(match) == "string" and match or "")
  if match == "" then return nil, L("REPLY_MATCH_EMPTY") end
  match = ns.Schema.cut(match, ns.Schema.MAX_REPLY_MATCH)
  local replies = scene.replies or {}
  if #replies >= ns.Schema.MAX_REPLIES then return nil, L("REPLY_TOO_MANY") end
  replies[#replies + 1] = { match = match, sceneId = replySceneId, afterScene = afterScene == true or nil }
  scene.replies = replies
  touched(scene)
  emit("scene", voice.key, sceneId)
  return replies
end

-- Remove a reply rule from a scene by its index (1-based). Returns the updated replies list.
function Store.removeReply(sceneId, index)
  local voice = Store.voice()
  local scene = findScene(voice, sceneId)
  if not scene or not scene.replies then return nil end
  if type(index) ~= "number" or index < 1 or index > #scene.replies then return scene.replies end
  table.remove(scene.replies, index)
  if #scene.replies == 0 then scene.replies = nil end
  touched(scene)
  emit("scene", voice.key, sceneId)
  return scene.replies
end

-- A copy of a scene (its lines with new ids, its channel, emote, cooldown, switch and tags), named
-- "Name (copy)", "Name (copy 2)" and so on, placed straight after it. Its moments stay with the
-- original. Returns the copy, or nil and an error.
function Store.duplicateScene(id)
  local voice = Store.voice()
  local source, index = findScene(voice, id)
  if not source then return nil, L("SCENE_MISSING") end
  -- The name is cut, not the "(copy n)", when the whole would pass the saved limit.
  local function copyName(n)
    local function named(base)
      return n == 1 and ns.L("SCENE_COPY_NAME", base) or ns.L("SCENE_COPY_NAME_N", base, n)
    end
    local name = named(source.name)
    local over = #name - ns.Schema.MAX_NAME
    if over > 0 then name = named(trim(ns.Schema.cut(source.name, #source.name - over))) end
    return name
  end
  local n = 1
  local name = copyName(n)
  while sceneNameTaken(voice, name) do
    n = n + 1
    name = copyName(n)
  end
  local copy = copyTable(source)
  copy.id, copy.name, copy.premade = newId(), name, nil
  for _, line in ipairs(copy.lines) do line.id = newId() end
  table.insert(voice.scenes, index + 1, copy)
  emit("scene", voice.key, copy.id)
  return copy
end

function Store.deleteScene(id)
  local voice = Store.voice()
  local scene, index = findScene(voice, id)
  if not scene then return false end
  table.remove(voice.scenes, index)
  forEachSceneSlot(voice.wheel.pages, function(page, s, slot)
    if slot.id == id then page[s] = false end
  end)
  for n, keyed in ipairs(voice.sceneKeys or {}) do
    if keyed == id then voice.sceneKeys[n] = false end
  end
  if voice.usage then voice.usage.scenes[id] = nil end
  -- Reply rules on other scenes that point at this scene are dropped.
  for _, other in ipairs(voice.scenes) do
    if other.replies then
      local kept = {}
      for _, rule in ipairs(other.replies) do
        if rule.sceneId ~= id then kept[#kept + 1] = rule end
      end
      other.replies = #kept > 0 and kept or nil
    end
  end
  -- Its moments go too: they are only seen, edited and deleted under their scene, so left behind
  -- they would keep firing into nothing with no way to reach them.
  local kept, gone = {}, {}
  for _, moment in ipairs(voice.moments) do
    if moment.sceneId == id then gone[#gone + 1] = moment.id else kept[#kept + 1] = moment end
  end
  voice.moments = kept
  for _, momentId in ipairs(gone) do emit("moment", voice.key, momentId) end
  emit("scene", voice.key, id)
  return true
end

-- Lines ----------------------------------------------------------------

local function cutText(text) return ns.Schema.cut(text, MAX_TEXT) end

local FRAGMENT_GROUPS = { "lead", "speech", "close" }
local MAX_FRAGMENTS = 20   -- per group
local MAX_STEPS = 10       -- in a script
local MAX_STEP_WAIT = 30   -- seconds before a script step
-- The numeric line conditions, each with its { lowest, highest } value.
local CONDITION_RANGES = { minLevel = { 1, 1000 }, moodMin = { -100, 100 }, moodMax = { -100, 100 } }

-- Fragments and conditions arriving from outside (the line editor, a pack): plain copies, cut to
-- a chat line each, or nil when nothing usable is there.
cleanFragments = function(frags)
  if type(frags) ~= "table" then return nil end
  local kept = {}
  for _, group in ipairs(FRAGMENT_GROUPS) do
    local pool = frags[group]
    if type(pool) == "table" then
      local clean = {}
      for _, frag in ipairs(pool) do
        if type(frag) == "string" and #clean < MAX_FRAGMENTS then
          local trimmed = trim(frag)
          if trimmed ~= "" then clean[#clean + 1] = cutText(trimmed) end
        end
      end
      if #clean > 0 then kept[group] = clean end
    end
  end
  return next(kept) and kept or nil
end

cleanConditions = function(conditions)
  if type(conditions) ~= "table" then return nil end
  local kept = {}
  for key, range in pairs(CONDITION_RANGES) do
    local value = conditions[key]
    if isNumber(value) then kept[key] = clampNumber(math.floor(value), range[1], range[2]) end
  end
  if conditions.combat == "in" or conditions.combat == "out" then kept.combat = conditions.combat end
  if conditions.target == "friend" or conditions.target == "enemy" then kept.target = conditions.target end
  if type(conditions.metBefore) == "boolean" then kept.metBefore = conditions.metBefore end
  return next(kept) and kept or nil
end

cleanScript = function(script)
  if type(script) ~= "table" then return nil end
  local kept = {}
  for _, step in ipairs(script) do
    if type(step) == "table" and #kept < MAX_STEPS then
      local clean = { wait = isNumber(step.wait) and clampNumber(math.floor(step.wait), 0, MAX_STEP_WAIT) or 0 }
      local text = type(step.text) == "string" and trim(step.text) or ""
      if text ~= "" then clean.text = cutText(text) end
      if type(step.emote) == "string" and step.emote:match("^[%w_]+$") then clean.emote = step.emote end
      if ns.Schema.isCommand(step.command) then clean.command = cutText(trim(step.command)) end
      if clean.text or clean.emote or clean.command then kept[#kept + 1] = clean end
    end
  end
  return #kept > 0 and kept or nil
end

function Store.addLine(sceneId, text, fragments, conditions)
  local voice = Store.voice()
  local scene = findScene(voice, sceneId)
  if not scene then return nil, L("SCENE_MISSING") end
  local line = { id = newId(), text = cutText(trim(text)),
                 fragments = cleanFragments(fragments), conditions = cleanConditions(conditions), enabled = true }
  scene.lines[#scene.lines + 1] = line
  touched(scene)
  emit("lines", voice.key, sceneId)
  return line
end

function Store.addLines(sceneId, pastedText)
  local voice = Store.voice()
  local scene = findScene(voice, sceneId)
  if not scene then return 0, L("SCENE_MISSING") end
  local count = 0
  for row in (tostring(pastedText or "") .. "\n"):gmatch("(.-)\r?\n") do
    row = trim(row)
    if row ~= "" then
      scene.lines[#scene.lines + 1] = { id = newId(), text = cutText(row), enabled = true }
      count = count + 1
    end
  end
  if count > 0 then touched(scene); emit("lines", voice.key, sceneId) end
  return count
end

local function findLine(scene, lineId)
  for i, line in ipairs(scene.lines) do
    if line.id == lineId then return line, i end
  end
end

function Store.updateLine(sceneId, lineId, fields)
  local voice = Store.voice()
  local scene = findScene(voice, sceneId)
  local line = scene and findLine(scene, lineId)
  if not line then return false end
  fields = fields or {}
  if type(fields.text) == "string" then line.text = cutText(trim(fields.text)) end
  if fields.fragments ~= nil then line.fragments = cleanFragments(fields.fragments) end
  if fields.conditions ~= nil then line.conditions = cleanConditions(fields.conditions) end
  if fields.emote ~= nil then
    line.emote = (type(fields.emote) == "string" and fields.emote ~= "") and fields.emote or nil
  end
  if type(fields.enabled) == "boolean" then line.enabled = fields.enabled end
  touched(scene)
  emit("lines", voice.key, sceneId)
  return true
end

function Store.deleteLine(sceneId, lineId)
  local voice = Store.voice()
  local scene = findScene(voice, sceneId)
  if not scene then return false end
  local line, index = findLine(scene, lineId)
  if not line then return false end
  table.remove(scene.lines, index)
  touched(scene)
  emit("lines", voice.key, sceneId)
  return true
end

function Store.moveLine(sceneId, lineId, toIndex)
  local voice = Store.voice()
  local scene = findScene(voice, sceneId)
  if not scene or not isNumber(toIndex) then return false end
  local line, index = findLine(scene, lineId)
  if not line then return false end
  toIndex = clampNumber(math.floor(toIndex), 1, #scene.lines)
  table.remove(scene.lines, index)
  table.insert(scene.lines, toIndex, line)
  touched(scene)
  emit("lines", voice.key, sceneId)
  return true
end

-- Moments --------------------------------------------------------------

local function findMoment(voice, id)
  for i, moment in ipairs(voice.moments) do
    if moment.id == id then return moment, i end
  end
end

function Store.addMoment(momentType, sceneId, filters)
  local voice = Store.voice()
  local moment = {
    id = newId(), type = momentType, sceneId = sceneId, chance = 30, cooldown = 60,
    enabled = true, icOnly = true, pinned = false, filters = copyTable(filters or {}),
  }
  voice.moments[#voice.moments + 1] = moment
  emit("moment", voice.key, moment.id)
  return moment
end

function Store.updateMoment(id, fields)
  local voice = Store.voice()
  local moment = findMoment(voice, id)
  if not moment then return false end
  fields = fields or {}
  if isNumber(fields.sceneId) then moment.sceneId = fields.sceneId end
  if fields.sceneId == false then moment.sceneId = nil end
  if isNumber(fields.chance) then moment.chance = clampNumber(fields.chance, 0, 100) end
  if isNumber(fields.cooldown) then moment.cooldown = clampNumber(fields.cooldown, 0, MAX_COOLDOWN) end
  if type(fields.enabled) == "boolean" then moment.enabled = fields.enabled end
  if type(fields.icOnly) == "boolean" then moment.icOnly = fields.icOnly end
  if type(fields.pinned) == "boolean" then moment.pinned = fields.pinned end
  -- Priority: "urgent", "normal" or "ambient"; false clears it back to following the family (Auto).
  if fields.priority == false then moment.priority = nil
  elseif fields.priority == "urgent" or fields.priority == "normal" or fields.priority == "ambient" then
    moment.priority = fields.priority
  end
  if type(fields.filters) == "table" then moment.filters = copyTable(fields.filters) end
  local scene = moment.sceneId and findScene(voice, moment.sceneId)
  if scene then touched(scene) end   -- an edited moment makes its premade scene the player's own
  emit("moment", voice.key, id)
  return true
end

function Store.deleteMoment(id)
  local voice = Store.voice()
  local moment, index = findMoment(voice, id)
  if not moment then return false end
  table.remove(voice.moments, index)
  emit("moment", voice.key, id)
  return true
end

function Store.momentsFor(sceneId)
  local list = {}
  for _, moment in ipairs(Store.voice().moments) do
    if moment.sceneId == sceneId then list[#list + 1] = moment end
  end
  return list
end

-- Import ---------------------------------------------------------------

function Store.isReservedName(name)
  return startsWithReserved(trim(name))
end

-- Lowercased scene name -> position, and per base name the next number to try, so a pack of
-- thousands of same-named scenes is placed in linear time.
local function nameIndex(voice)
  local index = {}
  for i, scene in ipairs(voice.scenes) do
    local lower = scene.name:lower()
    if not index[lower] then index[lower] = i end
  end
  return { at = index, taken = {}, nextNumber = {} }
end

local function freeSceneName(names, name)
  local lower = name:lower()
  local function used(candidate) return names.at[candidate] or names.taken[candidate] end
  -- name with " n" added, cut so the whole stays within the saved limit.
  local function numbered(n)
    local suffix = " " .. n
    return trim(ns.Schema.cut(name, ns.Schema.MAX_NAME - #suffix)) .. suffix
  end
  if used(lower) then
    local n = names.nextNumber[lower] or 2
    while used(numbered(n):lower()) do n = n + 1 end
    names.nextNumber[lower] = n + 1
    name = numbered(n)
  end
  names.taken[name:lower()] = true
  return name
end

-- A new voice holding a voice pack's own settings.
local function voiceFromPack(data)
  local name = trim(data.name)
  if name == "" and data.scenes[1] then name = data.scenes[1].name end
  if name == "" then name = L("VOICE_NEW_NAME") end
  local voice = createVoice(uniqueVoiceName(name))
  voice.fallbackTarget = data.fallbackTarget or voice.fallbackTarget
  voice.neutralHonorific = data.neutralHonorific or voice.neutralHonorific
  voice.dialect = data.dialect or voice.dialect
  voice.dialectCustom = data.dialectCustom or voice.dialectCustom
  voice.dialectCustomName = data.dialectCustomName or voice.dialectCustomName
  voice.dialectAccept = data.dialectAccept == true
  voice.dialectLive = data.dialectLive == true
  voice.dialectWords = copyTable(data.dialectWords or {})
  voice.dialectSounds = copyTable(data.dialectSounds or {})
  voice.dialectStrength = data.dialectStrength or voice.dialectStrength
  voice.dialectChannels = data.dialectChannels and copyTable(data.dialectChannels) or voice.dialectChannels
  voice.speechDrunk, voice.speechHurt = data.speechDrunk == true, data.speechHurt == true
  voice.manner = data.manner or voice.manner
  voice.mannerLevel = data.mannerLevel or voice.mannerLevel
  voice.keepWords = copyTable(data.keepWords or {})
  voice.tongueOn = data.tongueOn == true
  voice.tongueName = data.tongueName or ""
  voice.tongueWords = copyTable(data.tongueWords or {})
  voice.tongueRules = copyTable(data.tongueRules or {})
  voice.personality = data.personality or "none"
  voice.personalityFromProfile = data.personalityFromProfile == true
  return voice
end

local function sceneFromPack(packed)
  local scene = {
    id = newId(), name = packed.name, channel = packed.channel, emote = packed.emote,
    cooldown = packed.cooldown, enabled = packed.enabled, tags = copyTable(packed.tags),
    script = packed.script and copyTable(packed.script) or nil, lines = {},
    icon = packed.icon, currently = packed.currently, echoGesture = packed.echoGesture ~= false,
  }
  for i, line in ipairs(packed.lines) do
    scene.lines[i] = { id = newId(), text = line.text, emote = line.emote, enabled = line.enabled,
                       fragments = line.fragments and copyTable(line.fragments) or nil,
                       conditions = line.conditions and copyTable(line.conditions) or nil }
  end
  return scene
end

-- Adds the pack's scenes to the voice. Returns the pack's lowercased scene name -> new scene id,
-- and, under "replace", each overwritten scene's old id -> its replacement's id.
local function addPackScenes(voice, data, mode)
  local names = nameIndex(voice)
  local byName, replaced = {}, {}
  for _, packed in ipairs(data.scenes) do
    local scene = sceneFromPack(packed)
    local at = mode == "replace" and names.at[packed.name:lower()]
    if at then
      local old = voice.scenes[at]
      replaced[old.id] = scene.id
      -- An older pack carries no icon or Currently text: the scene keeps its own.
      if scene.icon == nil then scene.icon = old.icon end
      if scene.currently == nil then scene.currently = old.currently end
      voice.scenes[at] = scene
    else
      if mode == "merge" then scene.name = freeSceneName(names, scene.name) end
      voice.scenes[#voice.scenes + 1] = scene
    end
    byName[packed.name:lower()] = scene.id
  end
  return byName, replaced
end

-- Points everything that used a replaced scene at its replacement: its moments (dropped instead
-- where the pack brings moments of its own for that scene), wheel slots, favorite keys and use counts.
local function followReplacements(voice, data, byName, replaced)
  local supplied, oldFor = {}, {}   -- old scene ids whose moments the pack brings its own of; new id -> old id
  for oldId, newSceneId in pairs(replaced) do oldFor[newSceneId] = oldId end
  for _, packed in ipairs(data.moments) do
    local id = packed.scene and byName[packed.scene:lower()]
    if id and oldFor[id] then supplied[oldFor[id]] = true end
  end
  if not next(replaced) then return end
  local kept = {}
  for _, moment in ipairs(voice.moments) do
    if not (moment.sceneId and supplied[moment.sceneId]) then
      if moment.sceneId and replaced[moment.sceneId] then moment.sceneId = replaced[moment.sceneId] end
      kept[#kept + 1] = moment
    end
  end
  voice.moments = kept
  forEachSceneSlot(voice.wheel.pages, function(_, _, slot)
    if replaced[slot.id] then slot.id = replaced[slot.id] end
  end)
  for n, id in ipairs(voice.sceneKeys or {}) do
    if id and replaced[id] then voice.sceneKeys[n] = replaced[id] end
  end
  for _, scene in ipairs(voice.scenes) do
    if scene.replies then
      for _, rule in ipairs(scene.replies) do
        if rule.sceneId and replaced[rule.sceneId] then rule.sceneId = replaced[rule.sceneId] end
      end
    end
  end
  local used = voice.usage and voice.usage.scenes
  if used then
    for oldId, newSceneId in pairs(replaced) do
      if used[oldId] then used[newSceneId], used[oldId] = used[oldId], nil end
    end
  end
end

local function addPackMoments(voice, data, byName)
  for _, packed in ipairs(data.moments) do
    local moment = {
      id = newId(), type = packed.type, sceneId = packed.scene and byName[packed.scene:lower()] or nil,
      chance = packed.chance, cooldown = packed.cooldown, enabled = packed.enabled,
      icOnly = packed.icOnly, pinned = packed.pinned, priority = packed.priority, filters = copyTable(packed.filters),
    }
    voice.moments[#voice.moments + 1] = moment
  end
end

-- A voice pack's wheel, its scene slots pointed at the scenes just added.
local function wheelFromPack(packedWheel, byName)
  local pages = {}
  for p, packedPage in ipairs(packedWheel.pages) do
    pages[p] = emptyPage()
    for s = 1, WHEEL_SLOTS do
      local slot = packedPage[s]
      if slot and slot.kind == "emote" then pages[p][s] = { kind = "emote", token = slot.token }
      elseif slot and slot.kind == "scene" and byName[slot.scene:lower()] then
        pages[p][s] = { kind = "scene", id = byName[slot.scene:lower()] }
      end
      if pages[p][s] and slot.icon ~= nil then pages[p][s].icon = slot.icon end
    end
  end
  local pageNames = {}
  for p = 1, #pages do
    local name = packedWheel.names and packedWheel.names[p]
    pageNames[p] = type(name) == "string" and name or false
  end
  return { pages = pages, names = pageNames }
end

-- Adds a checked pack (see Pack.plan) to a voice with fresh ids throughout. mode is "newVoice"
-- (a new voice, not switched to), "merge" (a clashing name becomes "Name 2") or "replace" (a clashing
-- scene is overwritten and the wheel and moments that used it follow the replacement).
function Store.importPack(data, mode, includeReplies)
  local voice
  if mode == "newVoice" then
    voice = voiceFromPack(data)
  elseif mode == "merge" or mode == "replace" then
    voice = Store.voice()
  else
    return nil
  end
  local byName, replaced = addPackScenes(voice, data, mode)
  if includeReplies and data.kind == "voice" then
    for _, packed in ipairs(data.scenes) do
      if packed.replies then
        local scene = findScene(voice, byName[packed.name:lower()])
        if scene then
          local replies = {}
          for _, rule in ipairs(packed.replies) do
            local targetId = rule.scene and byName[rule.scene:lower()]
            if targetId then
              replies[#replies + 1] = { match = rule.match, sceneId = targetId, afterScene = rule.afterScene }
            end
          end
          scene.replies = #replies > 0 and replies or nil
        end
      end
    end
  end
  followReplacements(voice, data, byName, replaced)
  addPackMoments(voice, data, byName)
  if mode == "newVoice" and data.wheel and #data.wheel.pages > 0 then
    voice.wheel = wheelFromPack(data.wheel, byName)
  end
  emit("voice", voice.key)
  return voice
end

-- Wheel ----------------------------------------------------------------

function Store.setSlot(page, index, slot)
  local voice = Store.voice()
  local target = voice.wheel.pages[page]
  if not target or type(index) ~= "number" or index < 1 or index > WHEEL_SLOTS or index ~= math.floor(index) then
    return false
  end
  if slot == false or slot == nil then
    target[index] = false
  elseif type(slot) == "table" and slot.kind == "scene" and findScene(voice, slot.id) then
    target[index] = { kind = "scene", id = slot.id }
  elseif type(slot) == "table" and slot.kind == "emote" and type(slot.token) == "string" and slot.token ~= "" then
    target[index] = { kind = "emote", token = slot.token }
  else
    return false
  end
  if target[index] and ns.Schema.isIcon(slot.icon) then target[index].icon = slot.icon end
  emit("wheel", voice.key)
  return true
end

-- A slot's own icon (false or nil: none, so a scene's own icon shows). Not on an empty slot.
function Store.setSlotIcon(page, index, icon)
  local voice = Store.voice()
  local target = voice.wheel.pages[page]
  local slot = target and target[index]
  if type(slot) ~= "table" then return false end
  if icon == false or icon == nil then slot.icon = nil
  elseif ns.Schema.isIcon(icon) then slot.icon = icon
  else return false end
  emit("wheel", voice.key)
  return true
end

-- A page's name ("" or false: none), shown in the wheel's ring of pages.
function Store.pageName(page)
  local names = Store.voice().wheel.names
  return names and type(names[page]) == "string" and names[page] or nil
end

function Store.setPageName(page, name)
  local voice = Store.voice()
  if not voice.wheel.pages[page] then return false end
  voice.wheel.names = voice.wheel.names or {}
  local clean = type(name) == "string" and ns.Schema.cut(trim(name), ns.Schema.MAX_PAGE_NAME) or ""
  for p = 1, #voice.wheel.pages do
    if voice.wheel.names[p] == nil then voice.wheel.names[p] = false end
  end
  voice.wheel.names[page] = clean ~= "" and clean or false
  emit("wheel", voice.key)
  return true
end

-- Favorite scenes: ten places, each a scene id or false. Key n plays place n.
function Store.sceneKeys()
  local voice = Store.voice()
  if not voice.sceneKeys then voice.sceneKeys = {} end
  for n = 1, ns.Schema.SCENE_KEYS do
    if voice.sceneKeys[n] == nil then voice.sceneKeys[n] = false end
  end
  return voice.sceneKeys
end

function Store.setSceneKey(n, sceneId)
  local keys = Store.sceneKeys()
  if not isNumber(n) or n < 1 or n > ns.Schema.SCENE_KEYS or n ~= math.floor(n) then return false end
  local voice = Store.voice()
  if sceneId == false or sceneId == nil then keys[n] = false
  elseif findScene(voice, sceneId) then keys[n] = sceneId
  else return false end
  emit("favourites", voice.key)
  return true
end

-- How often each scene and emote was used with this voice (the Activity view's "Most used").
function Store.usage()
  local voice = Store.voice()
  if not voice.usage then voice.usage = { scenes = {}, emotes = {} } end
  return voice.usage
end

-- kind: "scene" (key: its id) or "emote" (key: its token). Announces nothing: counted often.
function Store.countUse(kind, key)
  local usage = Store.usage()
  if kind == "scene" and isNumber(key) and findScene(Store.voice(), key) then
    usage.scenes[key] = (usage.scenes[key] or 0) + 1
  elseif kind == "emote" and type(key) == "string" and key:match("^[%w_]+$") then
    usage.emotes[key] = (usage.emotes[key] or 0) + 1
  else
    return false
  end
  return true
end

-- The scenes and emotes used most on this voice, most first: { kind, id or token, count }, at
-- most limit of them (8 when none is given). Ties go by name, so the order stays put.
function Store.mostUsed(limit)
  limit = isNumber(limit) and limit or WHEEL_SLOTS
  local usage, voice, list = Store.usage(), Store.voice(), {}
  for id, count in pairs(usage.scenes) do
    local scene = findScene(voice, id)
    if scene and isNumber(count) and count > 0 then
      list[#list + 1] = { kind = "scene", id = id, count = count, name = scene.name:lower() }
    end
  end
  for token, count in pairs(usage.emotes) do
    if isNumber(count) and count > 0 then
      list[#list + 1] = { kind = "emote", token = token, count = count, name = token:lower() }
    end
  end
  table.sort(list, function(a, b)
    if a.count ~= b.count then return a.count > b.count end
    if a.name ~= b.name then return a.name < b.name end
    return a.kind < b.kind
  end)
  for i = #list, limit + 1, -1 do list[i] = nil end
  for _, item in ipairs(list) do item.name = nil end
  return list
end

-- A new wheel page holding the scenes and emotes used most. Returns its number, or nil when the
-- wheel has no room for another page or nothing has been used yet.
function Store.fillPageWithMostUsed()
  local list = Store.mostUsed(WHEEL_SLOTS)
  if #list == 0 then return nil end
  local page = Store.addPage()
  if not page then return nil end
  for i, item in ipairs(list) do Store.setSlot(page, i, item) end
  return page
end

function Store.clearUsage()
  local voice = Store.voice()
  voice.usage = { scenes = {}, emotes = {} }
  emit("usage", voice.key)
end

function Store.addPage()
  local voice = Store.voice()
  local pages = voice.wheel.pages
  if #pages >= WHEEL_PAGES then return nil end
  pages[#pages + 1] = emptyPage()
  voice.wheel.names = voice.wheel.names or {}
  voice.wheel.names[#pages] = false
  emit("wheel", voice.key)
  return #pages
end

function Store.removePage(page)
  local voice = Store.voice()
  local pages = voice.wheel.pages
  if #pages <= 1 or not pages[page] then return false end
  table.remove(pages, page)
  local names = voice.wheel.names
  if names then
    for p = page, #pages do names[p] = names[p + 1] == nil and false or names[p + 1] end
    names[#pages + 1] = nil
  end
  emit("wheel", voice.key)
  return true
end

ns.Store = Store
