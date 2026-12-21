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

local function heard(event, sender)
  local session = Core.session()
  if not session or session.state ~= "playing" or session.rehearsal or not session.play then return end
  if not PUBLIC[event] and not session.private then return end
  local full = ns.Comm.fullName(sender)
  if not full or full == Core.me() then return end
  local i = session.at
  if Core.ownerOf(i) ~= full or session.ready[full] then return end
  Core.setAt(i + 1, session.isDirector)
end

for event in pairs(PUBLIC) do
  ns.Client.listen(event, function(_, sender) heard(event, sender) end)
end
for _, event in ipairs(GROUP) do
  ns.Client.listen(event, function(_, sender) heard(event, sender) end)
end

-- The director's side: actors who left are uncast, and new members are offered the play.
local function directorSaw(session)
  local changed = false
  for index, name in pairs(session.cast) do
    if name ~= Core.me() and not ns.Comm.inGroup(name) then session.cast[index] = nil; changed = true end
  end
  for name in pairs(session.company) do
    if not ns.Comm.inGroup(name) then session.company[name], session.ready[name] = nil, nil; changed = true end
  end
  if changed then Core.broadcastState(); Core.emit("company"); Core.cue() end
  local last = Core.lastReoffer()
  if session.state == "ended" or (last and GetTime() - last < REOFFER_GAP) then return end
  for _, member in ipairs(ns.Comm.roster()) do
    if member.name ~= Core.me() and not session.company[member.name] then ns.Stage.reoffer() return end
  end
end

ns.Client.listen("GROUP_ROSTER_UPDATE", function()
  local session = Core.session()
  if not session or session.rehearsal then return end
  if session.isDirector then directorSaw(session)
  elseif session.state ~= "ended" and not ns.Comm.inGroup(session.director) then
    -- Only this client hears of it: the director is gone, so nobody else is told.
    Core.dropHeld()
    session.state = "ended"
    Core.bump()
    Core.say(L("STAGE_DIRECTOR_LEFT", ns.Comm.shortName(session.director)))
    Core.emit("ended")
  end
end)
