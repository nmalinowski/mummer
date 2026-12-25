local _, ns = ...

-- What a play (Core/Stage.lua) learns from the game rather than from other players' Mummer: the
-- words of an actor who cannot send addon messages, and changes to the group. Lua 5.1 only.
local Core = ns.StageCore

local REOFFER_GAP = 10   -- seconds between offers sent again to new members

local function L(key, ...) return ns.L(key, ...) end

-- An actor who never said they have the play (a trial account cannot send addon messages) is
-- followed by their own words: whatever they say, yell or emote on their line counts as the line.
-- A private rehearsal is heard in the group's own chat as well.
local PUBLIC = { CHAT_MSG_SAY = true, CHAT_MSG_YELL = true, CHAT_MSG_EMOTE = true }
local GROUP = { "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
  "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }

local function words(text)
  local out, count = {}, 0
  for word in tostring(text or ""):lower():gmatch("[%a\128-\255']+") do
    if not out[word] then out[word] = true; count = count + 1 end
  end
  return out, count
end

-- Whether what they said is their line: at least half its words, so an accent may change a few
-- but a word about something else does not count. An emote must be an emote.
local function isTheLine(row, event, text)
  if (row.c == "EMOTE") ~= (event == "CHAT_MSG_EMOTE") and PUBLIC[event] then return false end
  local want, count = words(row.t)
  if count == 0 then return true end
  local got = words(text)
  local found = 0
  for word in pairs(want) do if got[word] then found = found + 1 end end
  return found * 2 >= count
end

local function heard(event, text, sender)
  local session = Core.session()
  if not session or session.state ~= "playing" or session.rehearsal or not session.play then return end
  if not PUBLIC[event] and not session.private then return end
  local full = ns.Comm.fullName(sender)
  if not full or full == Core.me() then return end
  local i = session.at
  if Core.ownerOf(i) ~= full or session.ready[full] then return end
  local line = ns.Client.readString(text)
  if not line or not isTheLine(session.play.rows[i], event, line) then return end
  Core.setAt(i + 1, session.isDirector)
end

for event in pairs(PUBLIC) do
  ns.Client.listen(event, function(text, sender) heard(event, text, sender) end)
end
for _, event in ipairs(GROUP) do
  ns.Client.listen(event, function(text, sender) heard(event, text, sender) end)
end

-- The director's side: actors who left are uncast, and members who joined since the last offer
-- are offered the play (once: a player without Mummer, or who said Not now, is not asked again).
local function directorSaw(session, roster, present)
  local changed, me = false, Core.me()
  for index, name in pairs(session.cast) do
    if name ~= me and not present[name] then session.cast[index] = nil; changed = true end
  end
  for name in pairs(session.company) do
    if not present[name] then session.company[name] = nil; changed = true end
  end
  for name in pairs(session.offeredTo) do
    if not present[name] then session.offeredTo[name] = nil end
  end
  for name in pairs(session.sentTo) do
    if not present[name] then session.sentTo[name] = nil end
  end
  for name in pairs(session.ready) do
    if not present[name] then session.ready[name] = nil; changed = true end
  end
  if changed then Core.broadcastState(); Core.emit("company"); Core.cue() end
  local last = Core.lastReoffer()
  if session.state == "ended" or (last and GetTime() - last < REOFFER_GAP) then return end
  for _, member in ipairs(roster) do
    local name = member.name
    if name ~= me and not session.company[name] and not session.offeredTo[name] then Core.offerNew(roster) return end
  end
end

local RETRY = 2          -- seconds before the group is read again while a name is unknown
local retrying = false

local function rosterChanged()
  local session = Core.session()
  if not session or session.rehearsal then return end
  -- A member still loading in reads as "Unknown": nobody is taken for gone until the names are back.
  local roster, unsure = ns.Comm.roster()
  if unsure then
    if not retrying then
      retrying = true
      ns.Client.after(RETRY, function() retrying = false; rosterChanged() end)
    end
    return
  end
  local present = {}
  for _, member in ipairs(roster) do present[member.name] = true end
  if session.isDirector then directorSaw(session, roster, present)
  elseif session.state ~= "ended" and not present[session.director] then
    -- Only this client hears of it: the director is gone, so nobody else is told.
    Core.dropHeld()
    session.state = "ended"
    Core.bump()
    Core.say(L("STAGE_DIRECTOR_LEFT", ns.Comm.shortName(session.director)))
    Core.emit("ended")
  end
end

ns.Client.listen("GROUP_ROSTER_UPDATE", function() rosterChanged() end)
