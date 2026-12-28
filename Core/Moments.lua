local _, ns = ...

-- The moment-type registry and the evaluator every detector calls. Lua 5.1 only.
-- The global window and each moment's cooldown are run-time only, keyed by moment id.
local Moments = {}

local SETTLE_SECONDS = 5
local FLOOR_SECONDS = 2   -- after any line, even an urgent one waits this long (no double-speak)

local defs, order = {}, {}      -- every defined type; the ones available on this client
local paused = false
local enteredAt                 -- GetTime() of the latest PLAYER_ENTERING_WORLD
local lastSpoke                 -- GetTime() when any moment last primed a line or had one said
local startedAt = {}            -- [momentId] = GetTime() when its cooldown began
local timersVoice               -- the key of the voice the timers were started under
local tokens = nil              -- the chatter budget now held; nil until the first look
local bucketAt                  -- GetTime() the budget was last topped up

-- Top the budget up for the time since the last look, at the rate in force now. The bucket is
-- lazy: nothing accrues while nobody evaluates a moment, which is exactly the quiet that refills it.
local function accrue(now)
  local cap = ns.Pacing.bucketCap()
  if tokens == nil then tokens, bucketAt = cap, now return end
  local elapsed = now - (bucketAt or now)
  if elapsed > 0 then
    tokens = math.min(cap, tokens + elapsed * ns.Pacing.earnRate())
  elseif tokens > cap then
    tokens = cap
  end
  bucketAt = now
end

local epoch = 0                 -- counts timer resets: a refund goes only to the budget it was spent from

local function resetTimers()
  epoch = epoch + 1
  lastSpoke = nil
  tokens, bucketAt = nil, nil   -- a fresh voice starts with a full budget
  wipe(startedAt)
end

-- Spend from the chatter budget outside the moment pipeline (conversational replies, say).
-- Returns true when the cost was covered and spent, false when the bucket is too empty.
function Moments.spendBudget(cost)
  if type(cost) ~= "number" or cost <= 0 then return true end
  local now = GetTime()
  accrue(now)
  if tokens < cost then return false end
  tokens = tokens - cost
  return true
end

-- Give back to the chatter budget what spendBudget took, when the line it paid for went unsaid.
function Moments.refundBudget(cost)
  if type(cost) ~= "number" or cost <= 0 or tokens == nil then return end
  tokens = math.min(ns.Pacing.bucketCap(), tokens + cost)
end

function Moments.setPaused(value)
  paused = value and true or false
  -- A line a moment chose is not sent once moments are paused; the player's own still waits.
  if paused then ns.Prime.clear(true) end
end
function Moments.paused() return paused end

function Moments.types()
  local list = {}
  for i, def in ipairs(order) do list[i] = def end
  return list
end

function Moments.def(momentType) return defs[momentType] end

-- How many of a moment's filters are set to something other than their default: the more, the more
-- specific the moment.
local function nonDefaultCount(def, filters)
  local count = 0
  for key, value in pairs(filters or {}) do
    local default
    for _, filter in ipairs(def and def.filters or {}) do
      if filter.key == key then default = filter.default end
    end
    if key == "where" and value == "any" then value = nil end
    if value ~= nil and value ~= "" and value ~= default then count = count + 1 end
  end
  return count
end

-- With debug messages on, what became of a moment: its type, its scene and the log's words.
local function trace(moment, entry)
  if not ns.Debug.on() then return end
  local scene = ns.Store.scene(moment.sceneId)
  ns.Debug.trace(ns.L("DEBUG_MOMENT", tostring(moment.type), scene and scene.name or ns.L("LOG_SCENE_UNKNOWN"),
    ns.Log.describe(entry, 1)))
end

local function log(moment, outcome, fields)
  local entry = fields or {}
  entry.outcome, entry.sceneId, entry.momentId, entry.type = outcome, moment.sceneId, moment.id, moment.type
  trace(moment, entry)
  ns.Log.add(entry)
end

local function dryRun(moment, scene, ctx, chance)
  if not scene then return { outcome = "noscene" } end
  if not scene.enabled then return { outcome = "disabled" } end
  local text, emote, channel, why = ns.Speaker.preview(scene, ctx)
  if not text and not emote then return { outcome = "nolines", channel = channel, reason = why } end
  return { outcome = "said", text = text, emote = emote, channel = channel, chance = chance }
end

-- Where the quiet-instances setting holds automatic lines back, in whereNow's words: "raid"
-- means raid instances, "raidpvp" raids and battlegrounds too, "all" any instance at all.
local QUIET_PLACES = { raid = { raid = true }, raidpvp = { raid = true, pvp = true } }
local function quietHere()
  if not ns.Store.ready() then return false end
  local quiet = ns.Store.settings().quietInstances
  if quiet == "all" then return Moments.whereNow() ~= "world" end
  local places = QUIET_PLACES[quiet]
  return places ~= nil and places[Moments.whereNow()] == true
end

-- Why the moment may not speak now, before its chance is rolled: a result to return, or nil when
-- nothing holds it back. Each is logged (the settling window only traced).
local function heldBack(moment, scene, cooldown, priority, now)
  if ns.Store.settings().muted then
    log(moment, "muted")
    return { outcome = "muted" }
  end
  if quietHere() then
    log(moment, "quiet")
    return { outcome = "quiet" }
  end
  if enteredAt and now - enteredAt < SETTLE_SECONDS and moment.type ~= "self.login" then
    trace(moment, { outcome = "settling", sceneId = moment.sceneId })
    return { outcome = "settling" }
  end
  if moment.icOnly and not ns.Persona.isIC() then
    log(moment, "ooc")
    return { outcome = "ooc" }
  end
  if paused and moment.icOnly then
    log(moment, "paused")
    return { outcome = "paused" }
  end
  if not scene then
    log(moment, "noscene")
    return { outcome = "noscene" }
  end
  local began = startedAt[moment.id]
  if cooldown and cooldown > 0 and began and now - began < cooldown then
    local wait = cooldown - (now - began)
    log(moment, "cooldown", { wait = wait })
    return { outcome = "cooldown", wait = wait }
  end
  local gap = ns.Pacing.minGap(priority, moment.pinned)
  if lastSpoke and now - lastSpoke < gap then
    local wait = gap - (now - lastSpoke)
    log(moment, "global", { wait = wait })
    return { outcome = "global", wait = wait }
  end
  -- A scripted scene holds the floor until its last step, and a line the player played that waits
  -- for its key press keeps its place: no moment talks over the one or takes the place of the
  -- other. A play the player is in (Core/Stage.lua) holds the floor while it runs. The wait is the least it will be: the floor after that.
  if ns.Speaker.scriptPlaying() or ns.Prime.heldByPlayer() or (ns.Stage and ns.Stage.performing()) then
    log(moment, "global", { wait = FLOOR_SECONDS })
    return { outcome = "global", wait = FLOOR_SECONDS }
  end
  return nil
end

-- Reply rules have no saved moment id or individual timer. Their caller supplies the liveness
-- check and tracks the sender cooldown when a held reply finishes.
function Moments.evaluate(moment, ctx, opts)
  opts = opts or {}
  local def = defs[moment.type]
  local chance, cooldown = ns.Pacing.timing(moment, def)
  local scene = ns.Store.scene(moment.sceneId)
  if opts.dryRun then return dryRun(moment, scene, ctx, chance) end

  local now = GetTime()
  local priority = ns.Pacing.priorityOf(moment, def)
  local held = heldBack(moment, scene, cooldown, priority, now)
  if held then return held end
  -- The chatter budget, checked before the moment's own roll: an empty bucket holds this moment
  -- back without spending its roll, and the next moment (an urgent one, say) still gets its turn.
  -- Failing it starts no cooldown and spends nothing.
  local cost = ns.Pacing.cost(priority, ctx)
  if cost > 0 then
    accrue(now)
    if tokens < cost then
      local rate = ns.Pacing.earnRate()
      local wait = rate > 0 and math.ceil((cost - tokens) / rate) or nil
      log(moment, "chatter", { wait = wait })
      return { outcome = "chatter", wait = wait, priority = priority }
    end
  end
  local roll = ns.random(100)
  if roll > chance then
    log(moment, "chance", { roll = roll, chance = chance })
    return { outcome = "chance", roll = roll, chance = chance }
  end

  -- A primed line starts the cooldown and the global window at once, so a storm of events cannot
  -- queue lines; if it then goes unsaid (it expires, chat closes first, the game blocks it, or a
  -- script is stopped before its first step), both go back to what they were and its cost is
  -- given back. Only the cost: whatever was spent or earned in between stays as it is. Once it is
  -- said (a held line on its key press, a script at its end), the global window counts from then,
  -- and the line moves the mood: one nobody heard does not.
  local stamp, previousSpoke, previousStart, spent, spentEpoch
  local sceneId = moment.sceneId
  local outcome, text, emote, channel = ns.Speaker.play(scene, ctx, {
    icOnly = moment.icOnly,
    fromMoment = true,
    -- Checked again before a held line or a script's later step is said: the moment is still in
    -- the active voice, switched on and pointed at this scene.
    live = opts.live or function()
      for _, candidate in ipairs(ns.Store.voice().moments) do
        if candidate == moment then return candidate.enabled and candidate.sceneId == sceneId end
      end
      return false
    end,
    onResult = function(result, sentText)
      if result == "said" then
        local at = GetTime()
        if not lastSpoke or lastSpoke < at then lastSpoke = at end
        if ns.Mood then ns.Mood.onMoment(moment.type) end
        if ns.Pacing and ns.Pacing.noteFired then ns.Pacing.noteFired(moment.type) end
      elseif stamp then
        if lastSpoke == stamp then lastSpoke = previousSpoke end
        if moment.id and startedAt[moment.id] == stamp then startedAt[moment.id] = previousStart end
        if spent and spentEpoch == epoch and tokens ~= nil then
          Moments.refundBudget(spent)
        end
      end
      log(moment, result, { text = sentText })
      if opts.onResult then opts.onResult(result) end
    end,
  })
  if outcome == "said" and ns.Mood then ns.Mood.onMoment(moment.type) end
  if outcome == "said" or outcome == "primed" then
    if ns.Pacing and ns.Pacing.noteFired then ns.Pacing.noteFired(moment.type) end
    previousSpoke, previousStart = lastSpoke, startedAt[moment.id]
    timersVoice = ns.Store.voice().key
    lastSpoke = GetTime()
    if moment.id then startedAt[moment.id] = lastSpoke end
    if outcome == "primed" then stamp = lastSpoke end
    if cost > 0 then
      accrue(lastSpoke)
      tokens = tokens - cost
      spent, spentEpoch = cost, epoch
    end
  end
  local wait
  if outcome == "cooldown" then wait = ns.Speaker.cooldownLeft(scene) end
  log(moment, outcome, { text = text, wait = wait })
  return { outcome = outcome, text = text, emote = emote, channel = channel, roll = roll, chance = chance, wait = wait }
end

-- Outcomes that stop before the chance roll for this moment alone; the next, less specific
-- moment still gets its turn. Anything else ends the event, including every outcome reached
-- at or after the roll (result.roll is set), such as the scene's own cooldown.
local MOMENT_ONLY = { ooc = true, paused = true, noscene = true, cooldown = true, chatter = true }

-- The more specific moment first, then the older one. One function for every fire, not a new one each time.
local function bySpecific(a, b)
  if a.specific ~= b.specific then return a.specific > b.specific end
  return a.moment.id < b.moment.id
end

-- Where a moment may speak, a filter every type has (filters.where): "any" (or none), "world"
-- (outside instances), "dungeon" (a party instance or a scenario), "raid" or "pvp" (a battleground
-- or an arena).
Moments.WHERE = { "any", "world", "dungeon", "raid", "pvp" }
local WHERE_OF = { none = "world", party = "dungeon", scenario = "dungeon", raid = "raid", pvp = "pvp", arena = "pvp" }

-- Where the player is now, as a "where" filter names it.
function Moments.whereNow()
  if not IsInInstance then return "world" end
  local inside, kind = IsInInstance()
  if not inside then return "world" end
  return WHERE_OF[kind] or "world"
end

local function whereOk(filters, here)
  local want = filters and filters.where
  if want == nil or want == "any" then return true end
  return want == here
end

local function fireNow(momentType, ctx, match)
  local voice = ns.Store.voice()
  local def = defs[momentType]
  local candidates
  local here = Moments.whereNow()
  for _, moment in ipairs(voice.moments) do
    if moment.type == momentType and moment.enabled and whereOk(moment.filters, here)
        and (not match or match(moment.filters)) then
      candidates = candidates or {}
      candidates[#candidates + 1] = { moment = moment, specific = nonDefaultCount(def, moment.filters) }
    end
  end
  if not candidates then return nil end   -- nothing switched on for this type: no work at all
  if #candidates > 1 then table.sort(candidates, bySpecific) end
  for _, candidate in ipairs(candidates) do
    -- The match runs once more for the candidate about to be evaluated: a match that reads or
    -- writes the shared ctx (the aura {buff} names, say) then applies to this candidate alone,
    -- not to whichever candidate happened to be gathered last.
    if match then match(candidate.moment.filters) end
    local result = Moments.evaluate(candidate.moment, ctx)
    if result.roll ~= nil or not MOMENT_ONLY[result.outcome] then return result end
  end
end

-- One action can raise several moments in the same frame: an aimed /wave is a gesture, an emote
-- at you and perhaps a meeting, words with your name in them can be a meeting too, the first login
-- of a holiday is both, arriving in a dungeon is an instance, a zone and perhaps rest, and a rogue's
-- Stealth is a stealth, maybe a form, and a spell. The more specific moment speaks for that action,
-- as the more specific moment of one type does above. Rank 1 is the most specific of its set.
local RIVALS = {
  -- "I meet a roleplayer" takes the same signal as a meeting and is the more specific of the two.
  ["target.rpFirst"] = { set = "emote", rank = 1 },
  ["social.firstMeet"] = { set = "emote", rank = 2 }, ["social.meetAgain"] = { set = "emote", rank = 2 },
  ["social.gesture"] = { set = "emote", rank = 3 }, ["social.emoteAtMe"] = { set = "emote", rank = 4 },
  ["social.nameSpoken"] = { set = "emote", rank = 4 },
  ["world.holiday"] = { set = "login", rank = 1 }, ["self.login"] = { set = "login", rank = 2 },
  ["travel.instance"] = { set = "arrival", rank = 1 },
  ["travel.zone"] = { set = "arrival", rank = 2 }, ["travel.rest"] = { set = "arrival", rank = 2 },
  ["self.stealth"] = { set = "stealth", rank = 1 }, ["self.shapeshift"] = { set = "stealth", rank = 2 },
  ["spell.cast"] = { set = "stealth", rank = 3 },
}

local claimed = {}     -- [set] = { at = GetTime(), rank } of the latest moment that took an action
local pending = {}     -- fires of less specific moments held to the end of the frame
local flushing = false

-- Whether a more specific rival than momentType is switched on in the active voice: only then
-- need it wait to see whether that rival takes the action.
local function rivalled(momentType)
  local mine = RIVALS[momentType]
  for _, moment in ipairs(ns.Store.voice().moments) do
    local other = moment.enabled and RIVALS[moment.type]
    if other and other.set == mine.set and other.rank < mine.rank then return true end
  end
  return false
end

local function fireRanked(momentType, ctx, match, since)
  local mine = RIVALS[momentType]
  local claim = claimed[mine.set]
  if claim and claim.rank < mine.rank and claim.at >= since then return nil end   -- a more specific one took it
  local result = fireNow(momentType, ctx, match)
  if result then claimed[mine.set] = { at = since, rank = mine.rank } end
  return result
end

-- The held fires, the most specific first (in the order they came within a rank).
local function flush()
  flushing = false
  local list = pending
  pending = {}
  table.sort(list, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.seq < b.seq
  end)
  for _, item in ipairs(list) do fireRanked(item.type, item.ctx, item.match, item.at) end
end

-- A moment with no rival speaks at once. One with a more specific rival switched on waits to the
-- end of the frame (Client.after(0)), so a rival raised by the same action has its turn first.
-- A fire that comes late for its action (a zone moment's delay) gives the action's time as
-- ctx.arrivedAt, so a rival that took the action before the delay ran out still has it.
Moments.fire = ns.Guard.wrap(function(momentType, ctx, match)
  if not Moments.wanted(momentType) then return nil end
  local mine = RIVALS[momentType]
  if not mine then return fireNow(momentType, ctx, match) end
  local since = (ctx and type(ctx.arrivedAt) == "number") and ctx.arrivedAt or GetTime()
  if not rivalled(momentType) then return fireRanked(momentType, ctx, match, since) end
  pending[#pending + 1] = { type = momentType, ctx = ctx, match = match, rank = mine.rank, at = since, seq = #pending + 1 }
  if not flushing then
    flushing = true
    ns.Client.after(0, flush)   -- Client.after guards it
  end
end, "Moments.fire")

-- Whether the active voice has a moment of this type switched on. Detectors ask before work that
-- costs something on every event or poll (an aura scan, a target read, a profile lookup), so a type
-- nobody uses costs next to nothing. A plain look through the voice's moments, never cached, so it
-- can never be out of date.
function Moments.wanted(momentType)
  if not ns.Store.ready() or not ns.Store.char() then return false end
  local voice = ns.Store.voice()
  if not voice then return false end
  for _, moment in ipairs(voice.moments) do
    if moment.type == momentType and moment.enabled then return true end
  end
  return false
end

-- Helpers for the detectors' sentence builders. A filter that is not set reads as nil.
function Moments.plain(key) return function() return ns.L(key) end end

function Moments.filterText(filters, key)
  local value = filters and filters[key]
  if type(value) ~= "string" then return nil end
  value = value:match("^%s*(.-)%s*$")
  if value ~= "" then return value end
end

function Moments.filterChoice(filters, key)
  local value = Moments.filterText(filters, key)
  if value ~= "any" then return value end
end

function Moments.filterNumber(filters, key)
  local value = filters and tonumber(filters[key])
  if value then return math.floor(value) end
end

-- A matcher for a client format string ("%s has defeated %s in a duel."): returns a function that
-- gives the captured values by their position in the format, or nil when the message does not match.
function Moments.matcherFor(format)
  if type(format) ~= "string" or format == "" then return nil end
  local parts, positions, pos, count = { "^" }, {}, 1, 0
  local function literal(text) parts[#parts + 1] = (text:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
  while true do
    local at = format:find("%", pos, true)
    if not at then literal(format:sub(pos)) break end
    literal(format:sub(pos, at - 1))
    if format:sub(at + 1, at + 1) == "%" then
      literal("%")
      pos = at + 2
    else
      local _, stop, number, kind = format:find("^(%d*)%$?([sd])", at + 1)
      if not stop then literal("%") pos = at + 1
      else
        count = count + 1
        positions[count] = tonumber(number) or count
        parts[#parts + 1] = kind == "d" and "(%d+)" or "(.-)"
        pos = stop + 1
      end
    end
  end
  parts[#parts + 1] = "$"
  local pattern = table.concat(parts)
  local function packMatch(first, ...)
    if first == nil then return nil end
    local byPosition = {}
    if count == 0 then return byPosition end   -- no placeholders: a match returns the whole text
    byPosition[positions[1]] = first
    for i = 2, count do byPosition[positions[i]] = select(i - 1, ...) end
    return byPosition
  end
  return function(message)
    return packMatch(message:match(pattern))
  end
end

local missing = {}    -- the defined types this client cannot have: { def, why = Client.refusal() }
local waiting = {}    -- defs defined before the saved data was loaded

-- Ask whether the client has def, and start its detector if so.
local function activate(def)
  if defs[def.type] ~= def then return end   -- defined again since
  ns.Client.clearRefusal()
  local ok, available = pcall(def.available or function() return true end)
  if not (ok and available) then
    missing[#missing + 1] = { def = def, why = ns.Client.refusal() }
    return
  end
  order[#order + 1] = def
  if def.start then
    ns.Guard.wrap(def.start, "Moments:" .. def.type)(function(ctx, match) return Moments.fire(def.type, ctx, match) end)
  end
end

-- A def is asked about and started once the saved data is loaded: only then are the builds known on
-- which the game forbade one of its events (Client.closed), and nothing can fire before it.
function Moments.define(def)
  -- Every shipped def builds its own sentence; this guard is for a def that does not (a test's).
  local own = def.sentence or function() return ns.L(def.label) end
  -- The sentence names where the moment may speak, when that is not everywhere.
  def.sentence = function(filters)
    local text = own(filters)
    local where = filters and filters.where
    if where and where ~= "any" and rawget(ns.L, "MOMENT_WHERE_SUFFIX_" .. where:upper()) then
      text = text .. ns.L("MOMENT_WHERE_SUFFIX_" .. where:upper())
    end
    return text
  end
  if defs[def.type] then
    for i, old in ipairs(order) do
      if old == defs[def.type] then table.remove(order, i) break end
    end
    for i, old in ipairs(missing) do
      if old.def == defs[def.type] then table.remove(missing, i) break end
    end
  end
  defs[def.type] = def
  if ns.Store.ready() then activate(def) else waiting[#waiting + 1] = def end
end

ns.Bus.on("store.loaded", function()
  local list = waiting
  waiting = {}
  for _, def in ipairs(list) do activate(def) end
end)

-- The defined types this client cannot have, in the order defined: { def, why }, why being
-- { event, why = "closed" | "blocked" | "rejected" } when an event was the reason, else nil.
function Moments.unavailable()
  local list = {}
  for i, item in ipairs(missing) do list[i] = item end
  return list
end

-- A held line must not outlive the state that chose it (Core/Prime.lua says the same): a line a
-- moment primed outdoors or in housing is dropped when the player loads into a place that is quiet
-- now. One the player played from the wheel or /mum stays. (A prime only exists where chat needs a
-- hardware event, which is exactly where nowhere is quiet, so the loading screen is the one moment
-- the two meet.)
ns.Client.listen("PLAYER_ENTERING_WORLD", function()
  enteredAt = GetTime()
  if quietHere() and ns.Prime then ns.Prime.clear(true) end
end)

-- The timers belong to the active voice: they reset when another voice becomes active (a switch,
-- or the active one going away), not when a voice is renamed or a pack is imported into it.
ns.Bus.on("store.changed", function(what)
  if what ~= "active" and what ~= "voice" then return end
  local voice = ns.Store.voice()
  local key = voice and voice.key
  if key ~= timersVoice then
    timersVoice = key
    resetTimers()
  end
end)

ns.Moments = Moments
