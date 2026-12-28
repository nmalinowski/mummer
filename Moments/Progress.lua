local _, ns = ...

-- Progress moments: quests, achievements and loot. Lua 5.1 only.
-- Chat text can be unreadable by addons (restricted values); an unreadable message is ignored.
local Client, Moments = ns.Client, ns.Moments

-- A string the addon may read, or nil (Client.readString: a hidden value reads as nil).
local readString = Client.readString

local function containsName(name, wanted)
  if type(wanted) ~= "string" or wanted == "" then return true end
  return name ~= nil and name:lower():find(wanted:lower(), 1, true) ~= nil
end

-- Quests ----------------------------------------------------------------------------------------------

local titles = {}   -- [questId] = title seen when the quest was accepted, for the turn-in after it leaves the log

-- The quest's title by id, then by log position; nil when the client will not say.
local function questTitle(id, index)
  local ok, title = pcall(function()
    if type(id) == "number" and Client.has("C_QuestLog.GetTitleForQuestID") then
      local found = readString(C_QuestLog.GetTitleForQuestID(id))
      if found and found ~= "" then return found end
    end
    if type(index) == "number" and index > 0 and GetQuestLogTitle then
      local found = readString((GetQuestLogTitle(index)))
      if found and found ~= "" then return found end
    end
    return type(id) == "number" and titles[id] or nil
  end)
  return ok and title or nil
end

-- Retail's world quests and bonus objectives (task quests) come and go as the player rides through
-- their area; they are not the quests a character takes on, so they are not quest moments.
local function questIsTask(id)
  if type(id) ~= "number" then return false end
  for _, name in ipairs({ "IsWorldQuest", "IsQuestTask" }) do
    if Client.has("C_QuestLog." .. name) then
      local ok, yes = pcall(C_QuestLog[name], id)
      if ok and Client.readable(yes) then return true end
    end
  end
  return false
end

-- The title the turn-in window showed (QUEST_COMPLETE, GetTitleText), for a turn-in nothing else
-- names: by the window's quest id where the client says it (GetQuestID), else for the next turn-in.
local completing   -- { id = questId or nil, title = title }

local function readCompleting()
  completing = nil
  local ok, title = pcall(function() return GetTitleText and readString((GetTitleText())) or nil end)
  if not ok or not title or title == "" then return end
  local okId, id = pcall(function() return GetQuestID and Client.readNumber((GetQuestID())) or nil end)
  completing = { id = okId and id or nil, title = title }
end

local function completedTitle(id)
  local entry = completing
  completing = nil
  if not entry then return nil end
  if entry.id ~= nil and entry.id ~= id then return nil end
  return entry.title
end

local function questMoment(momentType, event, accepting)
  Moments.define({
    type = momentType, group = "progress", family = "routine", label = "MOMENT_" .. momentType,
    sentence = function(filters)
      local name = Moments.filterText(filters, "name")
      return ns.L("MOMENT_SENTENCE_" .. momentType .. (name and "Named" or ""), name)
    end,
    filters = { { key = "name", kind = "text", default = "", label = "FILTER_name" } },
    available = function() return Client.supports(event) end,
    start = function(fire)
      if not accepting then Client.listen("QUEST_COMPLETE", readCompleting) end
      Client.listen(event, function(first, second)
        -- Retail sends the quest id; the other clients send the log position, then the id.
        local id, index = first, nil
        if accepting and type(second) == "number" then id, index = second, first end
        if questIsTask(id) then
          if not accepting then completing = nil end
          return
        end
        local title = questTitle(id, index)
        if not accepting then
          local windowTitle = completedTitle(id)   -- read even when unused: reading it clears it
          title = title or windowTitle
        end
        if accepting and title and type(id) == "number" then titles[id] = title end
        fire({ questName = title }, function(filters) return containsName(title, filters and filters.name) end)
      end)
    end,
  })
end
questMoment("progress.questAccept", "QUEST_ACCEPTED", true)
questMoment("progress.questDone", "QUEST_TURNED_IN", false)

-- progress.skill --------------------------------------------------------------------------------------

-- Training a skill: the client's own "Your skill in X has increased to Y." system message, read
-- with the client's own format string (ERR_SKILL_UP_SI), so it works in any game language; the
-- English wording is the last resort where the client has no such string. The skill keeps its case.
local function skillMatchers()
  local list = {}
  local own = Moments.matcherFor(_G.ERR_SKILL_UP_SI)
  if own then
    list[#list + 1] = function(message)
      local found = own(message)
      if found then return found[1], found[2] end
    end
  end
  list[#list + 1] = function(message)
    local name, rank = message:match("[Ss]kill in (.+) has increased to (%d+)")
    if not name then name, rank = message:match("(.+) has increased to (%d+)") end
    return name, rank
  end
  return list
end

-- A skill can go up every few swings or every herb, so a skill-up is paced like gathering, an ordinary
-- line, and not as a milestone, which would be free and speak on every point.
Moments.define({
  type = "progress.skill", group = "progress", family = "gather", label = "MOMENT_progress.skill",
  sentence = function(filters)
    local name = Moments.filterText(filters, "name")
    return ns.L("MOMENT_SENTENCE_progress.skill" .. (name and "Named" or ""), name)
  end,
  filters = { { key = "name", kind = "text", default = "", label = "FILTER_name" } },
  available = function() return Client.supports("CHAT_MSG_SKILL") end,
  start = function(fire)
    local matchers = skillMatchers()
    Client.listen("CHAT_MSG_SKILL", function(text)
      if not Moments.wanted("progress.skill") then return end
      local ok, name, rank = pcall(function()
        local message = readString(text)
        if not message or message == "" then return nil end
        for _, match in ipairs(matchers) do
          local found, number = match(message)
          if type(found) == "string" then return found, number end
        end
      end)
      if not ok or type(name) ~= "string" then return end
      name = name:match("^%s*(.-)%s*$")
      if name == "" then return end
      fire({ skillName = name, skillRank = tonumber(Client.readable(rank)) }, function(filters)
        return containsName(name, filters and filters.name)
      end)
    end)
  end,
})

-- progress.achievement --------------------------------------------------------------------------------

local ACHIEVEMENT_BURST_SECONDS = 10

Moments.define({
  type = "progress.achievement", group = "progress", family = "milestone", label = "MOMENT_progress.achievement",
  sentence = Moments.plain("MOMENT_SENTENCE_progress.achievement"),
  available = function() return Client.supports("ACHIEVEMENT_EARNED") end,
  start = function(fire)
    -- A guild achievement is the guild's, earned for every member online: not the player's own.
    local function guildAchievement(id)
      if type(id) ~= "number" or not Client.has("GetAchievementInfo") then return false end
      local ok, isGuild = pcall(function() return (select(12, GetAchievementInfo(id))) end)
      return ok and Client.readable(isGuild) == true
    end
    -- alreadyEarned: an account-wide achievement another character of the account already had.
    -- Achievements often come several at once (a dungeon run, a chain such as levels 10 and 20 on a
    -- boosted character): the first of a burst speaks for all of it.
    local lastAt
    Client.listen("ACHIEVEMENT_EARNED", function(achievementId, alreadyEarned)
      if Client.readable(alreadyEarned) == true then return end
      if guildAchievement(Client.readNumber(achievementId)) then return end
      local now = GetTime()
      if lastAt and now - lastAt < ACHIEVEMENT_BURST_SECONDS then return end
      lastAt = now
      fire({})
    end)
  end,
})

-- progress.loot ---------------------------------------------------------------------------------------

local QUALITY_BY_COLOUR = {
  ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3,
  ["a335ee"] = 4, ["ff8000"] = 5, ["e6cc80"] = 6, ["00ccff"] = 7,
}
local MINIMUM_QUALITY = { uncommon = 2, rare = 3, epic = 4, legendary = 5 }
local DEFAULT_MINIMUM = "rare"

-- The item's quality from its link's color code, else from the client's item data; nil when unknown.
function Moments.itemQuality(link)
  -- Newer clients write the quality into the color code itself: |cnIQ4:
  local direct = link:match("|cnIQ(%d+):")
  if direct then return tonumber(direct) end
  local colour = link:match("|c%x%x(%x%x%x%x%x%x)|Hitem:")
  local quality = colour and QUALITY_BY_COLOUR[colour:lower()]
  if quality then return quality end
  if Client.has("C_Item.GetItemQualityByID") then
    local ok, found = pcall(C_Item.GetItemQualityByID, link)
    found = ok and Client.readNumber(found)
    if found then return found end
  end
  if GetItemInfo then
    local ok, _, _, found = pcall(GetItemInfo, link)
    found = ok and Client.readNumber(found)
    if found then return found end
  end
end

-- The player's own loot messages, each with its item link first. The other players' messages differ.
-- The multiple-item strings come first: tried after the single ones, their "x3" would stay on the link.
local LOOT_STRINGS = { "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF" }

local lootMatchers
function Moments.ownLootLink(message)
  if not lootMatchers then
    lootMatchers = {}
    for _, name in ipairs(LOOT_STRINGS) do
      local match = Moments.matcherFor(_G[name])
      if match then lootMatchers[#lootMatchers + 1] = match end
    end
  end
  for _, match in ipairs(lootMatchers) do
    local found = match(message)
    if found and type(found[1]) == "string" then return found[1] end
  end
end

Moments.define({
  type = "progress.loot", group = "progress", family = "routine", label = "MOMENT_progress.loot",
  sentence = function(filters)
    local quality = Moments.filterChoice(filters, "quality") or DEFAULT_MINIMUM
    return ns.L("MOMENT_SENTENCE_progress.loot", ns.L("CHOICE_" .. quality):lower())
  end,
  filters = { { key = "quality", kind = "choice", default = DEFAULT_MINIMUM, choices = { "uncommon", "rare", "epic", "legendary" }, label = "FILTER_quality" } },
  available = function()
    return Client.supports("CHAT_MSG_LOOT") and Moments.matcherFor(_G.LOOT_ITEM_SELF) ~= nil
      and Moments.matcherFor(_G.LOOT_ITEM_PUSHED_SELF) ~= nil
  end,
  start = function(fire)
    Client.listen("CHAT_MSG_LOOT", function(text)
      if not Moments.wanted("progress.loot") then return end
      local message = readString(text)
      if not message then return end
      local link = Moments.ownLootLink(message)
      local quality = link and Moments.itemQuality(link)
      if not quality then return end
      fire({ quality = quality, itemLink = link }, function(filters)
        local wanted = filters and filters.quality
        return quality >= (MINIMUM_QUALITY[wanted] or MINIMUM_QUALITY[DEFAULT_MINIMUM])
      end)
    end)
  end,
})
