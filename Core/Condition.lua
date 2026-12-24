local _, ns = ...

-- How the character is right now, as far as speech goes: how drunk (the game says so in a system
-- message at each stage: tipsy, drunk, smashed, then sober again) and how badly hurt. A voice that
-- asks for it has its lines slurred or broken up by these (Dialect.affect). Lua 5.1 only.
local Condition = {}

-- In WoW's GlobalStrings, DRUNK_MESSAGE_SELF1 is sobering up and SELF2..4 are tipsy, drunk, smashed.
local STAGES = { [1] = false, [2] = "tipsy", [3] = "drunk", [4] = "smashed" }
-- The game says nothing when a drink wears off at a logout, so a stage heard of no more in this long
-- is taken to have passed: a line is never slurred for a drink long gone.
local STAGE_SECONDS = 20 * 60
-- Below a third of their health a character is hurt, below a sixth badly hurt (in percent).
local HURT, BADLY = 100 / 3, 100 / 6

local stage, stageAt
local exact, matchers   -- built at the first system message, once the client's strings are there

local function buildMatchers()
  if exact then return true end
  if not (ns.Moments and ns.Moments.matcherFor) then return false end
  exact, matchers = {}, {}
  for i = 1, 4 do
    local raw = rawget(_G, "DRUNK_MESSAGE_SELF" .. i)
    if type(raw) == "string" and raw ~= "" then
      if raw:find("%", 1, true) then
        local match = ns.Moments.matcherFor(raw)
        if match then matchers[#matchers + 1] = { stage = STAGES[i], match = match } end
      else
        exact[raw] = STAGES[i]
      end
    end
  end
  return true
end

-- A system message: a drunk stage reached, or sober again.
function Condition.heard(text)
  local message = ns.Client.readString(text)
  if type(message) ~= "string" then return end
  if not buildMatchers() then return end
  local hit = exact[message]
  if hit ~= nil then
    if hit then stage, stageAt = hit, GetTime() else stage, stageAt = nil, nil end
    return
  end
  for _, entry in ipairs(matchers) do
    if entry.match(message) then
      if entry.stage then stage, stageAt = entry.stage, GetTime() else stage, stageAt = nil, nil end
      return
    end
  end
end

-- "tipsy", "drunk" or "smashed", or nil when sober.
function Condition.drunk()
  if stage and GetTime() - (stageAt or 0) > STAGE_SECONDS then stage, stageAt = nil, nil end
  return stage
end

-- "badly" or "hurt", or nil. Where the client hides health (in combat on Retail), the game's own
-- low-health warning says the character is hurt. A dead character says nothing of wounds.
function Condition.wound()
  local Client = ns.Client
  -- A ghost has 1 health and is no more hurt than the dead.
  if Client.has("UnitIsDeadOrGhost") and Client.readBool(UnitIsDeadOrGhost("player")) == true then return nil end
  if Client.has("UnitIsGhost") and Client.readBool(UnitIsGhost("player")) == true then return nil end
  if not Client.healthHidden() then
    local max = Client.readNumber(UnitHealthMax("player"))
    local health = Client.readNumber(UnitHealth("player"))
    if max and health and max > 0 then
      if health <= 0 then return nil end
      local share = health / max * 100
      if share < BADLY then return "badly" end
      if share < HURT then return "hurt" end
      return nil
    end
  end
  if Client.lowHealthWarning() and not Client.fullscreenPanel() then return "hurt" end
  return nil
end

-- A voice's line as its body would say it: slurred when the voice slurs and the character is drunk,
-- broken up when the voice falters and the character is hurt.
function Condition.affect(text, voice, whole)
  if type(voice) ~= "table" or not ns.Dialect then return text end
  local drunk = voice.speechDrunk == true and Condition.drunk() or nil
  local wound = voice.speechHurt == true and Condition.wound() or nil
  if not drunk and not wound then return text end
  return ns.Dialect.affect(text, drunk, wound, voice.keepWords, whole)
end

ns.Client.listen("CHAT_MSG_SYSTEM", function(text) Condition.heard(text) end)

ns.Condition = Condition
