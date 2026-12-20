local _, ns = ...

-- Mood: a decaying emotional state for the session, moved by the things Mummer itself says and
-- settles back toward calm over time. Lines can gate on it (moodMin/moodMax conditions) and speak
-- it ({mood}), so the same scene lands differently after a duel than after a death. Run-time only:
-- a fresh login starts calm. Lua 5.1 only.
local Mood = {}

local LIMIT = 100                     -- the mood runs from -LIMIT (gloomy) to LIMIT (elated)
local DECAY_PER_SECOND = LIMIT / 600   -- the extremes settle over about ten minutes

local value, updatedAt = 0, nil

local function clamp(mood)
  if mood < -LIMIT then return -LIMIT end
  if mood > LIMIT then return LIMIT end
  return mood
end

function Mood.value()
  local now = GetTime()
  if updatedAt then
    local elapsed = now - updatedAt
    if elapsed > 0 then
      local step = elapsed * DECAY_PER_SECOND
      if value > step then value = value - step
      elseif value < -step then value = value + step
      else value = 0 end
    end
  end
  updatedAt = now
  return value
end

function Mood.adjust(delta)
  if type(delta) ~= "number" or delta ~= delta then return end
  value = clamp(Mood.value() + delta)
end

function Mood.word()
  local mood = Mood.value()
  local key = mood >= 50 and "elated" or mood >= 20 and "cheerful" or mood > -20 and "calm"
    or mood >= -50 and "low" or "gloomy"
  return ns.L("MOOD_" .. key)
end

-- How lines just said move the mood, by moment type. Milestones swing hardest; ambient beats barely.
local SHIFTS = {
  ["combat.kill"] = 6, ["combat.killCount"] = 10, ["combat.enter"] = 3, ["combat.leave"] = -2,
  ["combat.death"] = -30, ["combat.lowHealth"] = -8, ["social.duelWon"] = 18, ["social.duelLost"] = -15,
  ["self.levelUp"] = 20, ["self.resurrect"] = 10, ["self.drunk"] = 6, ["self.login"] = 5,
  ["progress.loot"] = 3, ["progress.skill"] = 4, ["travel.campfire"] = 4, ["social.gesture"] = 2,
  ["social.firstMeet"] = 3, ["social.meetAgain"] = 2,
}

function Mood.onMoment(momentType)
  local delta = SHIFTS[momentType]
  if delta then Mood.adjust(delta) end
end

ns.Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin)
  if isInitialLogin then value, updatedAt = 0, GetTime() end
end)

ns.Mood = Mood
