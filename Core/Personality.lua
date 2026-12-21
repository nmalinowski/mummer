local _, ns = ...

-- Personality presets. A voice can take on one personality: a set of six scenes (greeting, arrival,
-- battle cry, victory, wounded, idle), each with its moment, named "<Personality>: <scene>" and marked
-- premade = "personality" until the player edits them. With "use my RP profile" on, the personality
-- comes from the personality traits of the followed Total RP 3, Kinship or MyRolePlay profile, and
-- the one the player picked is the fallback when the profile's traits don't lean far enough towards
-- any personality. Lua 5.1 only.
local Personality = {}

-- The eleven trait pairs Total RP 3 numbers 1 to 11, which MyRolePlay and Kinship share. Custom
-- traits with the same names (either way round) count as the pair.
local PAIRS = {
  { "Chaotic", "Lawful" }, { "Chaste", "Lustful" }, { "Forgiving", "Vindictive" },
  { "Altruistic", "Selfish" }, { "Truthful", "Deceitful" }, { "Gentle", "Brutal" },
  { "Superstitious", "Rational" }, { "Renegade", "Paragon" }, { "Cautious", "Impulsive" },
  { "Ascetic", "Bon vivant" }, { "Valorous", "Spineless" },
}

-- How far a personality's traits must lean, from -1 to 1, for the profile to pick it.
local THRESHOLD = 0.25
-- A new moment's chance and cooldown (Store.addMoment): a moment still at them was not changed.
local DEFAULT_CHANCE, DEFAULT_COOLDOWN = 30, 60

local function localised()
  local data = ns.Data and ns.Data.Personalities
  local locale = type(GetLocale) == "function" and GetLocale() or "enUS"
  return data and (data[locale] or data.enUS) or { order = {}, scenes = {}, sets = {} }
end

local function squash(name) return type(name) == "string" and name:lower():gsub("[%s%-_]", "") or "" end

local PAIR_BY_NAME = {}
for id, pair in ipairs(PAIRS) do PAIR_BY_NAME[squash(pair[1]) .. "|" .. squash(pair[2])] = id end

local function clamp01(v)
  if type(v) ~= "number" or v ~= v then return nil end
  if v < 0 then return 0 elseif v > 1 then return 1 end
  return v
end

-- A trait as { id, value }, where value (0 to 1) is how far it leans to the pair's left trait; nil for
-- a trait that is none of the eleven pairs.
local function resolve(trait)
  if type(trait) ~= "table" then return nil end
  local value = clamp01(trait.value)
  if not value then return nil end
  local id = tonumber(trait.id)
  if id and PAIRS[id] then return id, value end
  local left, right = squash(trait.left), squash(trait.right)
  id = PAIR_BY_NAME[left .. "|" .. right]
  if id then return id, value end
  id = PAIR_BY_NAME[right .. "|" .. left]
  if id then return id, 1 - value end
  return nil
end

-- The MSP "PS" field as MyRolePlay and Kinship write it: one [trait ...] tag a trait, with value
-- (0 to 1, the left trait's weight) and either id (1 to 11) or left-name and right-name.
function Personality.parseMSP(text)
  local traits = {}
  if type(text) ~= "string" then return traits end
  text = text:sub(1, 4000)
  for tag in text:gmatch("%[trait [^%]]-%]") do
    local attrs = {}
    for key, value in tag:gmatch('([%w_%-]+)="([^"]*)"') do attrs[key] = value end
    traits[#traits + 1] = {
      id = tonumber(attrs.id), left = attrs["left-name"], right = attrs["right-name"],
      value = tonumber(attrs.value),
    }
  end
  return traits
end

-- The keys of the personalities, in the order they are offered.
function Personality.list()
  local out = {}
  for _, key in ipairs(localised().order) do out[#out + 1] = key end
  return out
end

function Personality.known(key) return type(key) == "string" and localised().sets[key] ~= nil end
function Personality.label(key) local set = localised().sets[key]; return set and set.label end
function Personality.blurb(key) local set = localised().sets[key]; return set and set.blurb end

-- The personality a list of traits leans to most, or nil when none leans far enough.
function Personality.match(traits)
  if type(traits) ~= "table" then return nil end
  local leans, any = {}, false
  for _, trait in ipairs(traits) do
    local id, value = resolve(trait)
    if id then leans[id] = (value - 0.5) * 2; any = true end
  end
  if not any then return nil end
  local data, best, bestScore = localised(), nil, THRESHOLD
  for _, key in ipairs(data.order) do
    local weights, sum, total = data.sets[key].weights or {}, 0, 0
    for id, weight in pairs(weights) do
      total = total + math.abs(weight)
      sum = sum + weight * (leans[id] or 0)
    end
    local score = total > 0 and sum / total or 0
    if score >= bestScore and (best == nil or score > bestScore) then best, bestScore = key, score end
  end
  return best
end

-- The personality the active voice speaks with now, and where it came from ("profile" or "chosen").
function Personality.effective(voice)
  voice = voice or ns.Store.voice()
  if voice.personalityFromProfile and ns.Persona.myTraits then
    local key = Personality.match(ns.Persona.myTraits())
    if key then return key, "profile" end
  end
  if Personality.known(voice.personality) then return voice.personality, "chosen" end
  return nil
end

local function sceneName(set, def) return set.label .. ": " .. def.name end

local function sameFilters(a, b)
  a, b = a or {}, b or {}
  for k, v in pairs(a) do if b[k] ~= v then return false end end
  for k, v in pairs(b) do if a[k] ~= v then return false end end
  return true
end

-- The personality whose untouched scenes a voice holds, or nil. A voice keeps the personality it
-- installed (voice.personalityInstalled), since the player may edit, rename or delete every one of its
-- scenes; this reads it from the scenes only for data saved before that was kept (Schema).
function Personality.installedIn(voice)
  local data = localised()
  for _, scene in ipairs(voice.scenes) do
    if scene.premade == "personality" then
      for _, key in ipairs(data.order) do
        local label = data.sets[key].label
        if scene.name:sub(1, #label + 2) == label .. ": " then return key end
      end
    end
  end
  return nil
end

local function defFor(scene)
  local data = localised()
  for _, key in ipairs(data.order) do
    for _, def in ipairs(data.scenes) do
      if sceneName(data.sets[key], def) == scene.name then return def end
    end
  end
end

-- A moment just as the set installed it: same type and filters, default chance and cooldown, on.
local function untouched(moment, def)
  return def ~= nil and moment.type == def.moment.type and not moment.pinned and moment.enabled
    and moment.chance == DEFAULT_CHANCE and moment.cooldown == DEFAULT_COOLDOWN
    and sameFilters(moment.filters, def.moment.filters)
end

-- Remove the untouched personality scenes and their moments. A scene whose moments the player changed
-- is kept and handed over to the player.
local function remove()
  local doomed = {}
  for _, scene in ipairs(ns.Store.voice().scenes) do
    if scene.premade == "personality" then
      local def, moments, plain = defFor(scene), ns.Store.momentsFor(scene.id), true
      for _, moment in ipairs(moments) do
        if not untouched(moment, def) then plain = false end
      end
      if plain then doomed[#doomed + 1] = { scene = scene, moments = moments } else scene.premade = nil end
    end
  end
  for _, entry in ipairs(doomed) do
    for _, moment in ipairs(entry.moments) do ns.Store.deleteMoment(moment.id) end
    ns.Store.deleteScene(entry.scene.id)
  end
end

local function install(key)
  local data = localised()
  local set = data.sets[key]
  for _, def in ipairs(data.scenes) do
    local lines = set[def.kind]
    local scene = lines and ns.Store.addScene(sceneName(set, def))
    if scene then
      ns.Store.updateScene(scene.id, { channel = def.channel, tags = def.tags })
      for _, text in ipairs(lines) do ns.Store.addLine(scene.id, text) end
      ns.Store.addMoment(def.moment.type, scene.id, def.moment.filters)
      scene.premade = "personality"
    end
  end
end

local applying = false

local function sync()
  local want, from = Personality.effective()
  local voice = ns.Store.voice()
  if want ~= voice.personalityInstalled then
    remove()
    voice.personalityInstalled = nil
    if want then
      install(want)
      voice.personalityInstalled = want
    end
  end
  return want, from
end
local guardedSync = ns.Guard.wrap(sync, "Personality.apply")

-- Bring the active voice's personality scenes in line with its personality. Returns the personality
-- now in use (or nil) and where it came from. Building the scenes emits store changes, which would
-- call this again, so it does not run inside itself.
function Personality.apply()
  if not ns.Store.ready() or applying then return nil end
  applying = true
  local key, source = guardedSync()
  applying = false
  return key, source
end

-- Choose the active voice's personality (a key, or nil for none) and apply it.
function Personality.choose(key)
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { personality = key or "none" })
  return Personality.apply()
end

-- Whether the active voice takes its personality from the RP profile's traits.
function Personality.useProfile(on)
  local voice = ns.Store.voice()
  ns.Store.updateVoice(voice.key, { personalityFromProfile = on == true })
  return Personality.apply()
end

ns.Bus.on("store.changed", function(what)
  if what == "active" or what == "voice" then Personality.apply() end
end)
-- The roleplay addons set up at login and the profile can change at any loading screen; a short
-- wait lets them load first.
ns.Bus.on("persona.profileChanged", function() Personality.apply() end)
ns.Client.listen("PLAYER_ENTERING_WORLD", function()
  ns.Client.after(2, function() Personality.apply() end)
end)

ns.Personality = Personality
