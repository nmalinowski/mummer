-- Mocked WoW client API. Returns the MOCK table; MOCK.install() (re)creates the globals, and
-- MOCK.reset() also puts every test switch on MOCK back to its default before installing.
local MOCK = { flavor = "retail" }
local installed = {}
-- Events the mocked client refuses to register (RegisterEvent raises, as the real one does).
local REJECTED = { NOT_AN_EVENT = true }
-- Events a flavor does not have.
local NO_EVENT = { era = { ACHIEVEMENT_EARNED = true }, tbc = { ACHIEVEMENT_EARNED = true },
  -- The Forever client calls these AUCTION_HOUSE_OPENED; classic clients use AUCTION_HOUSE_SHOW.
  forever = { AUCTION_HOUSE_SHOW = true }, }

local PROJECT = { retail = 1, era = 2, tbc = 5, wrath = 11, mop = 19, forever = 18 }
-- APIs a flavor lacks, removed after install.
local MISSING = {
  retail  = { "GetSpellInfo", "IsHelpfulSpell", "IsHarmfulSpell", "UnitAura", "GetQuestLogTitle", "GetSpellBookItemName", "C_Weather",
              "GetPetHappiness" },
  era     = { "GetSpecialization", "C_Spell", "C_ChatInfo", "C_UnitAuras", "C_QuestLog", "C_SpellBook", "C_Weather", "C_PetJournal" },
  tbc     = { "GetSpecialization", "C_Spell", "C_ChatInfo", "C_UnitAuras", "C_QuestLog", "C_SpellBook", "C_Weather", "C_PetJournal" },
  wrath   = { "GetSpecialization", "C_Spell", "C_ChatInfo", "C_UnitAuras", "C_QuestLog", "C_SpellBook", "C_Weather", "C_PetJournal" },
  mop     = { "C_Spell", "C_ChatInfo", "C_UnitAuras", "C_SpellBook", "C_Weather", "GetPetHappiness" },
  forever = { "C_Spell", "CombatLogGetCurrentEventInfo", "UnitAura", "GetQuestLogTitle", "GetSpellBookItemName", "C_PetJournal" },
}

local function set(name, value) installed[#installed + 1] = name; _G[name] = value end

-- A hidden (secret) value, as Retail and the Forever client hand out: issecretvalue() is true for
-- it, and every comparison, arithmetic, concatenation, length, index, call or string method on it
-- raises. Lua 5.3 calls __eq only between two tables, so comparing it with a string is false rather
-- than an error; the code under test must not rely on that (Client.readable never compares).
-- MOCK.secretChecks counts issecretvalue calls that answered true, so a test can show the secret
-- path was taken.
local SECRETS = setmetatable({}, { __mode = "k" })
local function refuse() error("attempt to use a secret value", 2) end
local SECRET_MT = {
  __eq = refuse, __lt = refuse, __le = refuse, __add = refuse, __sub = refuse, __mul = refuse,
  __div = refuse, __mod = refuse, __pow = refuse, __unm = refuse, __concat = refuse, __len = refuse,
  __index = refuse, __newindex = refuse, __call = refuse, __tostring = refuse,
}
-- Native Lua 5.1 only honors __len on userdata, not tables.
local proxy = newproxy and newproxy(true)
if proxy then
  for key, fn in pairs(SECRET_MT) do getmetatable(proxy)[key] = fn end
end
function MOCK.secret()
  local value = proxy and newproxy(proxy) or setmetatable({}, SECRET_MT)
  SECRETS[value] = true
  return value
end
function MOCK.isSecret(v) return SECRETS[v] == true end

function MOCK.reset()
  MOCK.flavor = "retail"
  MOCK.noKeyboardApi, MOCK.propagateCalls, MOCK.propagateInCombat, MOCK.startInCombat = nil, nil, nil, nil
  MOCK.rejected, MOCK.missingApis, MOCK.globals, MOCK.noUnitEvents = nil, nil, nil, nil
  -- UI: font files that fail to load, the client's own font, the physical screen, a client with no SetColorTexture.
  MOCK.badFonts, MOCK.clientFont, MOCK.physicalWidth, MOCK.physicalHeight, MOCK.noColorTexture = nil, nil, nil, nil, nil
  -- UI: the client's locale (enUS), its STANDARD_TEXT_FONT (FRIZQT), and leave for CreateFrame to take a template.
  MOCK.locale, MOCK.standardFont, MOCK.allowTemplates = nil, nil, nil
  -- UI: a client whose frames have no EnableMouseMotion; where the mouse is, and whether its left button is held.
  MOCK.noMouseMotion, MOCK.cursorX, MOCK.cursorY, MOCK.mouseDown = nil, nil, nil, nil
  -- UI: EllesmereUI's skinning API, as { accent = {r,g,b}, panel = {r,g,b,a}, font = {path, flag},
  -- enabled = bool, style }: nil is no EllesmereUI.
  MOCK.ellesmere = nil
  MOCK.secretChecks = 0
  MOCK.gameMenu = nil
  -- Actions the game forbids this addon (see forbid below); the client's build (GetBuildInfo);
  -- every ADDON_ACTION_FORBIDDEN the mock raised, as { addon, func }.
  MOCK.forbidden, MOCK.buildInfo, MOCK.forbids = nil, nil, {}
  MOCK.addonResult, MOCK.addonPrefixes = nil, nil
  MOCK.install()
end

function MOCK.install()
  for _, name in ipairs(installed) do _G[name] = nil end
  installed = {}
  MummerDB, MummerCharDB = nil, nil

  local now = 1000
  local sentList, printedList, frames, timers = {}, {}, {}, {}
  MOCK.forbids = {}

  -- An action only the game's own UI may take. The real client does not raise an error: it stops
  -- the call, fires ADDON_ACTION_FORBIDDEN (addon, function) and tells the player. MOCK.forbidden
  -- = { [what] = true } names them (an event for RegisterEvent, else the function's name); on
  -- Retail and the Forever client the combat log is closed. forbid(what) is true when it was.
  local function forbid(what)
    local list = MOCK.forbidden
    if not list then
      list = (MOCK.flavor == "retail" or MOCK.flavor == "forever") and { COMBAT_LOG_EVENT_UNFILTERED = true } or {}
    end
    if not list[what] then return false end
    MOCK.forbids[#MOCK.forbids + 1] = { addon = "Mummer", func = what }
    MOCK.fire("ADDON_ACTION_FORBIDDEN", "Mummer", what .. "()")
    return true
  end
  MOCK.forbid = forbid
  local timerSeq = 0

  MOCK.now = function() return now end
  MOCK.frames = frames
  MOCK.sentList, MOCK.printedList = sentList, printedList

  -- WoW string/table aliases
  set("wipe", function(t) for k in pairs(t) do t[k] = nil end return t end)
  set("tinsert", table.insert); set("tremove", table.remove)
  set("strlower", string.lower); set("strupper", string.upper)
  set("strfind", string.find); set("strsub", string.sub); set("strlen", string.len)
  set("format", string.format); set("gsub", string.gsub)
  set("floor", math.floor); set("ceil", math.ceil); set("abs", math.abs)
  set("max", math.max); set("min", math.min); set("random", math.random)
  set("strtrim", function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end)
  set("strsplit", function(sep, s, n)
    local out, pos = {}, 1
    while true do
      if n and #out == n - 1 then break end
      local sepStart, sepEnd = s:find(sep, pos, true)
      if not sepStart then break end
      out[#out + 1] = s:sub(pos, sepStart - 1); pos = sepEnd + 1
    end
    out[#out + 1] = s:sub(pos)
    return unpack(out)
  end)

  -- clock
  set("GetTime", function() return now end)
  set("time", function() return 1700000000 + math.floor(now) end)

  -- world state
  local WORLD = {
    player = { name = "Tester", sex = 2, class = "WARRIOR", classLocal = "Warrior", race = "Human", raceLocal = "Human", level = 60, guid = "Player-1-0001", health = 27, healthMax = 100, guild = "The Order" },
    zone = "Elwynn Forest", subzone = "", realm = "TestRealm",
    spells = {},   -- [spellId] = { name, helpful, harmful }
    group = false, raid = false, instance = false, combat = false, mounted = false, resting = false,
  }
  MOCK.WORLD = WORLD
  WORLD.combat = MOCK.startInCombat == true

  -- recorders
  set("print", function(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    printedList[#printedList + 1] = table.concat(parts, " ")
  end)
  set("SendChatMessage", function(text, channel, language, target)
    if forbid("SendChatMessage") then return end
    sentList[#sentList + 1] = { kind = "chat", text = text, channel = channel, target = target, via = "global" }
  end)
  set("DoEmote", function(token, target)
    sentList[#sentList + 1] = { kind = "emote", token = token, target = target, via = "global" }
  end)
  set("C_ChatInfo", {
    SendChatMessage = function(text, channel, language, target)
      if forbid("SendChatMessage") then return end
      sentList[#sentList + 1] = { kind = "chat", text = text, channel = channel, target = target, via = "C_ChatInfo" }
    end,
    PerformEmote = function(token, target)
      sentList[#sentList + 1] = { kind = "emote", token = token, target = target, via = "C_ChatInfo" }
    end,
    -- Chat closed to addons (an encounter or a rated match on Retail 12): WORLD.chatLockdown.
    InChatMessagingLockdown = function() return WORLD.chatLockdown == true end,
    -- Addon messages: recorded in sent() as { kind = "addon", prefix, text, channel, target }.
    -- MOCK.addonResult (a function of the message, or a number) is what the game answers: 0 sent,
    -- 3 the allowance ran out, 11 lockdown, 12 the target is offline.
    SendAddonMessage = function(prefix, text, channel, target)
      local answer = MOCK.addonResult
      if type(answer) == "function" then answer = answer(prefix, text, channel, target) end
      answer = answer or 0
      if answer == 0 then
        sentList[#sentList + 1] = { kind = "addon", prefix = prefix, text = text, channel = channel, target = target, via = "C_ChatInfo" }
      end
      return answer
    end,
    RegisterAddonMessagePrefix = function(prefix)
      MOCK.addonPrefixes = MOCK.addonPrefixes or {}
      MOCK.addonPrefixes[prefix] = true
      return true
    end,
  })
  set("SlashCmdList", {})
  -- A click on a link in chat: the game's own handler (here it only records the link). Addons
  -- hook it with hooksecurefunc, which runs the hook after the original with the same arguments.
  MOCK.itemRefs = {}
  set("SetItemRef", function(link) MOCK.itemRefs[#MOCK.itemRefs + 1] = link end)
  -- hooksecurefunc([owner,] name, hook): owner defaults to the globals.
  set("hooksecurefunc", function(first, second, third)
    local owner, name, hook = _G, first, second
    if type(first) == "table" then owner, name, hook = first, second, third end
    local original = owner[name]
    if type(original) ~= "function" or type(hook) ~= "function" then error("hooksecurefunc: bad arguments", 2) end
    owner[name] = function(...)
      local results = { original(...) }
      hook(...)
      return unpack(results)
    end
  end)

  -- frames. The event half is here; geometry, visibility, text and the widget types come from
  -- tests/frames.lua (MOCK.frameModel, set by the harness).
  set("CreateFrame", function(frameType, name, parent, template)
    local f = { frameType = frameType, name = name, events = {}, scripts = {}, shown = true }
    function f:RegisterEvent(e)
      if REJECTED[e] or (MOCK.rejected and MOCK.rejected[e])
          or (NO_EVENT[MOCK.flavor] and NO_EVENT[MOCK.flavor][e])
          then error("Frame:RegisterEvent(): Unknown event: " .. tostring(e)) end
      if forbid(e) then return end
      self.events[e] = true
    end
    if not MOCK.noUnitEvents then
      function f:RegisterUnitEvent(e, ...)
        self:RegisterEvent(e)
        self.units = self.units or {}
        self.units[e] = { ... }
      end
    end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:UnregisterAllEvents() self.events = {} end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:GetScript(k) return self.scripts[k] end
    function f:HookScript(k, fn)
      local old = self.scripts[k]
      self.scripts[k] = old and function(...) old(...); fn(...) end or fn
    end
    if not MOCK.noKeyboardApi then
      function f:EnableKeyboard(on) self.keyboard = on end
      function f:SetPropagateKeyboardInput(on)
        if forbid("SetPropagateKeyboardInput") then return end
        self.propagate = on
        MOCK.propagateCalls = (MOCK.propagateCalls or 0) + 1
        if WORLD.combat then MOCK.propagateInCombat = true end
      end
    end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:IsShown() return self.shown end
    -- Frame attributes (a chat edit box keeps its chat type as the "chatType" attribute).
    function f:SetAttribute(k, v) self.attributes = self.attributes or {}; self.attributes[k] = v end
    function f:GetAttribute(k) return self.attributes and self.attributes[k] end
    if MOCK.frameModel then MOCK.frameModel.adopt(f, frameType, parent, template) end
    frames[#frames + 1] = f
    if name then set(name, f) end
    return f
  end)
  if MOCK.frameModel then MOCK.frameModel.install(set, MOCK) end

  set("WorldFrame", _G.CreateFrame("Frame"))

  -- EllesmereUI's third-party skinning API (SKINNING_API.md, apiVersion 4), when MOCK.ellesmere is
  -- set. As the real one: RegisterSkin queues (first registration of a name wins); each callback
  -- runs once, at PLAYER_LOGIN or at once when registered later, and only while the user has the
  -- skin for that addon on; it is handed a facade S whose getters read MOCK.ellesmere live.
  -- MOCK.ellesmereLooksChanged() calls what was given to S.OnLooksChanged.
  MOCK.ellesmereRegistered, MOCK.ellesmereLooksChanged = {}, function() end
  if MOCK.ellesmere then
    local cfg = MOCK.ellesmere
    local registry, fired, looks, loginDone = {}, {}, {}, false
    local function enabled() return cfg.enabled ~= false end
    local function noop() end
    local function facade()
      local S = {
        apiVersion = 4,
        IsEnabled = function() return enabled() end,
        GetStyle = function() return cfg.style or "eui" end,
        GetAccentColor = function()
          local c = cfg.accent or { 0.047, 0.824, 0.616 }
          return c[1], c[2], c[3]
        end,
        GetPanelColor = function()
          local c = cfg.panel
          if type(c) == "table" then return c[1], c[2], c[3], c[4] end
        end,
        GetFont = function()
          local f = cfg.font
          if type(f) == "table" then return f[1], f[2] end
        end,
        OnLooksChanged = function(fn) if type(fn) == "function" then looks[#looks + 1] = fn end end,
      }
      for _, name in ipairs({ "Shell", "Panel", "Inset", "FadeRegions", "FadeNineSlice", "Button", "WhiteButtonLabel",
          "StateButtonLabel", "EditBox", "Checkbox", "Dropdown", "ScrollBar", "Tab", "SetTabSelection", "CloseButton",
          "PageButton", "SquareIcon", "ItemButton", "SortHeaderBar", "Font", "White", "ApplyBarFill" }) do
        S[name] = noop
      end
      return S
    end
    local function dispatch(entry)
      if fired[entry.name] or not enabled() then return end
      fired[entry.name] = true
      entry.apply(facade())   -- the real one reports an error through the error handler: a test sees it
    end
    set("EllesmereUI", {
      RegisterSkin = function(name, applyFn)
        if type(name) ~= "string" or name == "" or type(applyFn) ~= "function" then return end
        for _, entry in ipairs(registry) do if entry.name == name then return end end
        local entry = { name = name, apply = applyFn }
        registry[#registry + 1] = entry
        MOCK.ellesmereRegistered[#MOCK.ellesmereRegistered + 1] = name
        if loginDone then dispatch(entry) end
        return true
      end,
    })
    local boot = _G.CreateFrame("Frame")
    boot:RegisterEvent("PLAYER_LOGIN")
    boot:SetScript("OnEvent", function()
      loginDone = true
      for _, entry in ipairs(registry) do dispatch(entry) end
    end)
    MOCK.ellesmereLooksChanged = function() for _, fn in ipairs(looks) do fn() end end
  end

  -- timers, driven by advance() (tick() is the same call)
  local function addTimer(delay, fn, iterations)
    timerSeq = timerSeq + 1
    local timer = { due = now + delay, delay = delay, fn = fn, left = iterations, seq = timerSeq }
    function timer:Cancel() self.cancelled = true end
    function timer:IsCancelled() return self.cancelled == true end
    timers[#timers + 1] = timer
    return timer
  end
  set("C_Timer", {
    After = function(delay, fn) addTimer(delay, fn, 1) end,
    NewTicker = function(delay, fn, iterations) return addTimer(delay, fn, iterations or math.huge) end,
  })

  -- The live timer due first by target (ties in the order they were made), or nil.
  local function nextDue(target)
    local first
    for _, timer in ipairs(timers) do
      if not timer.cancelled and timer.due <= target
          and (not first or timer.due < first.due or (timer.due == first.due and timer.seq < first.seq)) then
        first = timer
      end
    end
    return first
  end

  function MOCK.advance(seconds)
    local target = now + seconds
    while true do
      local timer = nextDue(target)
      if not timer then break end
      now = math.max(now, timer.due)
      timer.left = timer.left - 1
      if timer.left <= 0 then timer.cancelled = true else timer.due = timer.due + timer.delay end
      timer.fn(timer)
    end
    now = target
    for i = #timers, 1, -1 do if timers[i].cancelled then table.remove(timers, i) end end
    -- The time passed as one frame of the game: OnUpdate(seconds) on every visible frame with one.
    if MOCK.frameModel then MOCK.frameModel.update(seconds) end
  end

  function MOCK.fire(event, ...)
    for _, f in ipairs(frames) do
      local handler = f.scripts.OnEvent
      local units = f.units and f.units[event]
      local wanted = not units
      if units then
        local first = ...
        for _, u in ipairs(units) do if u == first then wanted = true end end
      end
      if f.events[event] and handler and wanted then handler(f, event, ...) end
    end
  end

  function MOCK.take(which)
    local list = which == "sent" and sentList or printedList
    local copy = {}
    for i = 1, #list do copy[i] = list[i]; list[i] = nil end
    return copy
  end

  -- world and unit API. A unit token ("player", "target") is a table on WORLD; no table, no unit.
  set("WORLD", WORLD)
  local function unit(u) return WORLD[u] end
  set("UnitExists", function(u) return unit(u) ~= nil end)
  set("UnitName", function(u) local info = unit(u); if info then return info.name, nil end end)
  set("UnitSex", function(u) local info = unit(u); return info and info.sex or 1 end)
  set("UnitClass", function(u) local info = unit(u); if info then return info.classLocal, info.class end end)
  set("UnitRace", function(u) local info = unit(u); if info then return info.raceLocal, info.race end end)
  set("UnitLevel", function(u) local info = unit(u); return info and info.level or 0 end)
  set("UnitGUID", function(u) local info = unit(u); return info and info.guid end)
  set("UnitIsPlayer", function(u) local info = unit(u); return info ~= nil and type(info.guid) == "string" and info.guid:find("^Player") ~= nil end)
  set("UnitIsDead", function(u) local info = unit(u); return info ~= nil and info.dead == true end)
  set("UnitAffectingCombat", function() return WORLD.combat end)
  set("UnitIsUnit", function(a, b) return unit(a) ~= nil and unit(a) == unit(b) end)
  set("UnitHealth", function(u) local info = unit(u); return info and info.health or 0 end)
  set("UnitHealthMax", function(u) local info = unit(u); return info and info.healthMax or 0 end)
  -- Bags: WORLD.bagFree[bag] free slots (16 when unset), all ordinary bags.
  set("C_Container", { GetContainerNumFreeSlots = function(bag)
    return (WORLD.bagFree and WORLD.bagFree[bag]) or 16, 0
  end })
  set("UnitPower", function(u) local info = unit(u); return info and info.mana or 0 end)
  set("UnitPowerMax", function(u) local info = unit(u); return info and info.manaMax or 0 end)
  set("GetMoney", function() return WORLD.money or 0 end)
  set("GetGuildInfo", function(u) local info = unit(u); if info and info.guild then return info.guild, "Member", 1 end end)
  set("GetGameTime", function() return WORLD.hour or 12, WORLD.minute or 0 end)
  set("GetRealZoneText", function() return WORLD.zone end)
  set("GetZoneText", function() return WORLD.zone end)
  set("GetSubZoneText", function() return WORLD.subzone end)
  set("GetRealmName", function() return WORLD.realm end)
  set("GetNormalizedRealmName", function() return (WORLD.realm:gsub("[%s%-%.]", "")) end)
  set("LE_PARTY_CATEGORY_HOME", 1); set("LE_PARTY_CATEGORY_INSTANCE", 2)
  set("IsInGroup", function(category)
    if category == 2 then return WORLD.instanceGroup == true end
    return WORLD.group
  end)
  set("InCombatLockdown", function() return WORLD.combat end)
  -- Override bindings: MOCK.overrides[key] = { owner, button, mouse, priority }. The game refuses
  -- them in combat lockdown; a call made then is recorded in MOCK.overrideInCombat and changes nothing.
  MOCK.overrides, MOCK.overrideInCombat = {}, nil
  set("SetOverrideBindingClick", function(owner, priority, key, button, mouse)
    if WORLD.combat then MOCK.overrideInCombat = true return end
    if forbid("SetOverrideBindingClick") then return end
    if type(owner) ~= "table" or type(key) ~= "string" or type(button) ~= "string" then error("SetOverrideBindingClick: bad arguments", 2) end
    MOCK.overrides[key] = { owner = owner, button = button, mouse = mouse, priority = priority and true or false }
  end)
  set("ClearOverrideBindings", function(owner)
    if WORLD.combat then MOCK.overrideInCombat = true return end
    for key, o in pairs(MOCK.overrides) do if o.owner == owner then MOCK.overrides[key] = nil end end
  end)
  -- What the mouse cursor holds: WORLD.cursor = { "spell", spellIndex, bookType, spellID } or
  -- { "item", itemID, itemLink }, as GetCursorInfo returns it; ClearCursor drops it.
  set("GetCursorInfo", function() if WORLD.cursor then return unpack(WORLD.cursor) end end)
  set("ClearCursor", function() WORLD.cursor = nil end)
  set("IsInRaid", function() return WORLD.raid end)
  set("IsInInstance", function() return WORLD.instance, WORLD.instance and (WORLD.instanceType or "party") or "none" end)
  -- name, kind, difficulty, difficulty name, max players, dynamic difficulty, dynamic, instance id
  set("GetInstanceInfo", function()
    if WORLD.instance then return WORLD.instanceName or "The Deadmines", WORLD.instanceType or "party", 1, "Normal", 5, 0, false, WORLD.instanceID or 36 end
    return "Eastern Kingdoms", "none", 0, "", 0, 0, false, 0
  end)
  set("IsMounted", function() return WORLD.mounted end)
  -- Movement and place state a test sets on WORLD: taxi, swimming, flying, vehicle, speed, bind.
  set("UnitOnTaxi", function() return WORLD.taxi == true end)
  set("IsSwimming", function() return WORLD.swimming == true end)
  set("IsFlying", function() return WORLD.flying == true end)
  set("UnitInVehicle", function() return WORLD.vehicle == true end)
  set("GetUnitSpeed", function() return WORLD.speed or 0, 7, 7, 4.7 end)
  set("GetBindLocation", function() return WORLD.bind or "Stormwind City" end)
  -- Range: a unit table's distance field is yards; no field means the client cannot say.
  set("UnitDistanceSquared", function(u) local info = unit(u); if info and info.distance then return info.distance * info.distance, true end return 0, false end)
  -- CheckInteractDistance answers for anyone: a unit's interactYards field is its distance for it.
  local INTERACT_YARDS = { [1] = 28, [2] = 11, [3] = 10, [4] = 28 }
  set("CheckInteractDistance", function(u, i)
    local info = unit(u)
    return info ~= nil and info.interactYards ~= nil and info.interactYards <= INTERACT_YARDS[i]
  end)
  set("IsResting", function() return WORLD.resting end)
  -- Self state a test sets on WORLD or WORLD.player: afk, ghost, stealthed, form, forms, pet, auras.
  set("UnitIsAFK", function(u) local info = unit(u); return info ~= nil and info.afk == true end)
  set("UnitIsGhost", function(u) local info = unit(u); return info ~= nil and info.ghost == true end)
  set("IsStealthed", function() return WORLD.stealthed == true end)
  set("GetShapeshiftForm", function() return WORLD.form or 0 end)
  -- WORLD.forms[i] = { name, spell }: retail answers the spell id, the other clients the name.
  set("GetShapeshiftFormInfo", function(i)
    local form = WORLD.forms and WORLD.forms[i]
    if not form then return nil end
    if MOCK.flavor == "retail" or MOCK.flavor == "forever" then return "icon", false, true, form.spell end
    return "icon", form.name, false, true
  end)
  -- WORLD.auras = { { name, icon }, ... }, helpful auras on the player.
  set("UnitAura", function(u, i)
    local aura = u == "player" and WORLD.auras and WORLD.auras[i]
    if aura then return aura.name, aura.icon end
  end)
  set("C_UnitAuras", {
    GetAuraDataByIndex = function(u, i) return u == "player" and WORLD.auras and WORLD.auras[i] or nil end,
  })
  -- The Forever client's weather (other flavors lack C_Weather, above): WORLD.weather = { type, intensity }.
  set("C_Weather", { GetCurrentWeather = function() return WORLD.weather or { type = 0, intensity = 0 } end })
  -- World and progress state a test sets on WORLD: hour, date, calendar, quests, questLog, itemQuality.
  set("C_DateAndTime", { GetCurrentCalendarTime = function() return WORLD.date or { month = 12, monthDay = 25, year = 2026 } end })
  -- Making events: each call is kept in WORLD.calendarCalls as { name, args... }; WORLD.openEvent
  -- is the event the calendar has open (GetEventInfo), WORLD.invites its invite list.
  local function call(name, ...)
    WORLD.calendarCalls = WORLD.calendarCalls or {}
    WORLD.calendarCalls[#WORLD.calendarCalls + 1] = { name, ... }
  end
  local function recorder(name) return function(...) call(name, ...) end end
  set("C_Calendar", {
    OpenCalendar = function() WORLD.calendarOpened = true end,
    SetAbsMonth = function(month, year) WORLD.calendarMonth = { month, year } end,
    GetNumDayEvents = function() return #(WORLD.calendar or {}) end,
    GetDayEvent = function(_, _, i) return WORLD.calendar and WORLD.calendar[i] end,
    GetMonthInfo = function() local d = WORLD.date or { month = 12, year = 2026 } return { month = d.month, year = d.year } end,
    GetMaxCreateDate = function() return WORLD.maxCreateDate end,
    CreatePlayerEvent = recorder("CreatePlayerEvent"),
    CreateGuildSignUpEvent = recorder("CreateGuildSignUpEvent"),
    EventSetTitle = function(title) call("EventSetTitle", title); WORLD.openEvent = { title = title } end,
    EventSetDescription = recorder("EventSetDescription"),
    EventSetType = recorder("EventSetType"),
    EventSetDate = recorder("EventSetDate"),
    EventSetTime = recorder("EventSetTime"),
    CanSendInvite = function() return WORLD.cannotInvite ~= true end,
    EventInvite = recorder("EventInvite"),
    AddEvent = recorder("AddEvent"),
    GetEventInfo = function() return WORLD.openEvent end,
    OpenEvent = recorder("OpenEvent"),
    CloseEvent = recorder("CloseEvent"),
    GetNumInvites = function() return #(WORLD.invites or {}) end,
    EventGetInvite = function(i) return WORLD.invites and WORLD.invites[i] end,
    EventSetModerator = recorder("EventSetModerator"),
  })
  -- Pets: a hunter pet's happiness on the Classic clients (WORLD.petHappiness), and the companion
  -- out where the pet journal says (WORLD.companion = { guid, name }).
  set("GetPetHappiness", function() return WORLD.petHappiness end)
  set("C_PetJournal", {
    GetSummonedPetGUID = function() return WORLD.companion and WORLD.companion.guid end,
    GetPetInfoByPetID = function() if WORLD.companion then return true, nil, WORLD.companion.name end end,
  })
  -- WORLD.quests[id] = title (retail and Mists read it by id); WORLD.questLog[index] = title (the others).
  set("C_QuestLog", { GetTitleForQuestID = function(id) return WORLD.quests and WORLD.quests[id] end })
  set("GetQuestLogTitle", function(i) return WORLD.questLog and WORLD.questLog[i] end)
  -- WORLD.itemQuality[link] = quality, for a link whose color code says nothing.
  -- WORLD.items[itemID] = name: an item the client knows by id.
  set("GetItemInfo", function(link)
    local quality = WORLD.itemQuality and WORLD.itemQuality[link]
    if quality then return "Item", link, quality end
    local name = WORLD.items and WORLD.items[link]
    if name then return name, "[" .. name .. "]", 1 end
  end)
  -- WORLD.equipped[slot] = item link: what GetInventoryItemLink returns for each slot.
  set("GetInventoryItemLink", function(unit, slot)
    if unit ~= "player" then return nil end
    return WORLD.equipped and WORLD.equipped[slot] or nil
  end)
  set("C_Item", { GetItemNameByID = function(id) return WORLD.items and WORLD.items[id] or nil end })
  -- WORLD.files[path in lower case] = file id: a game file the client has. A path it does not know
  -- gets nil (the game can also answer a negative id for one; a test may give one here).
  set("GetFileIDFromPath", function(path)
    if type(path) ~= "string" then return nil end
    return WORLD.files and WORLD.files[(path:gsub("/", "\\")):lower()] or nil
  end)
  -- WORLD.spellBook[slot] = name: the spellbook as GetSpellBookItemName (Classic) and
  -- C_SpellBook.GetSpellBookItemName (Retail 11+, which takes Enum.SpellBookSpellBank) read it.
  set("GetSpellBookItemName", function(slot) return WORLD.spellBook and WORLD.spellBook[slot] or nil end)
  set("C_SpellBook", { GetSpellBookItemName = function(slot, bank)
    if type(bank) ~= "number" then error("C_SpellBook.GetSpellBookItemName: bank must be a number", 2) end
    return WORLD.spellBook and WORLD.spellBook[slot] or nil
  end })
  set("LOOT_ITEM_SELF", "You receive loot: %s.")
  set("LOOT_ITEM_SELF_MULTIPLE", "You receive loot: %sx%d.")
  set("LOOT_ITEM_PUSHED_SELF", "You receive item: %s.")
  set("LOOT_ITEM_PUSHED_SELF_MULTIPLE", "You receive item: %sx%d.")
  set("ERR_QUEST_REWARD_ITEM_S", "Received item: %s.")
  set("ERR_QUEST_REWARD_ITEM_MULT_IS", "Received %d of item: %s.")
  -- Client global strings the system-message detectors read.
  set("DUEL_WINNER_KNOCKOUT", "%1$s has defeated %2$s in a duel.")
  set("ERR_FRIEND_ONLINE_SS", "|Hplayer:%s|h[%s]|h has come online.")
  set("FACTION_STANDING_CHANGED", "You are now %s with %s.")
  set("DRUNK_MESSAGE_SELF1", "You feel sober again.")
  set("DRUNK_MESSAGE_SELF2", "You feel tipsy.")
  set("DRUNK_MESSAGE_SELF3", "You feel drunk.")
  set("DRUNK_MESSAGE_SELF4", "You feel completely smashed.")
  set("GetLocale", function() return MOCK.locale or "enUS" end)
  set("GetSpecialization", function() return 1 end)
  local function spell(id) return WORLD.spells[id] end
  local function spellFlag(name, flag)
    for _, known in pairs(WORLD.spells) do if known.name == name then return known[flag] == true end end
    return false
  end
  set("UnitClassification", function(u) local info = unit(u); return info and info.classification or "normal" end)
  -- The creature type in the client's words ("Critter", "Beast"): a unit's creatureType, or nil.
  set("UnitCreatureType", function(u) local info = unit(u); return info and info.creatureType end)
  set("UnitCanAttack", function(_, u) local info = unit(u); return info ~= nil and info.hostile == true end)
  set("UnitIsFriend", function(_, u) local info = unit(u); return info ~= nil and info.hostile ~= true end)
  -- issecretvalue tells a MOCK.secret() value apart (see SECRET_MT above).
  set("issecretvalue", function(v)
    if MOCK.isSecret(v) then MOCK.secretChecks = (MOCK.secretChecks or 0) + 1 return true end
    return false
  end)
  set("LowHealthFrame", { IsShown = function() return WORLD.lowHealth == true end })
  -- Combat log: a test sets WORLD.cleu = { timestamp, subevent, hideCaster, srcGUID, srcName, ... }.
  set("CombatLogGetCurrentEventInfo", function() return unpack(WORLD.cleu or {}) end)
  -- Spell data: retail reads C_Spell, the other clients read the global functions.
  set("GetSpellInfo", function(id) local s = spell(id); if s then return s.name, nil, nil, 0, 0, 0, id end end)
  set("IsHelpfulSpell", function(name) return spellFlag(name, "helpful") end)
  set("IsHarmfulSpell", function(name) return spellFlag(name, "harmful") end)
  set("C_Spell", {
    GetSpellInfo = function(id) local s = spell(id); if s then return { name = s.name, spellID = id } end end,
    GetSpellName = function(id) local s = spell(id); return s and s.name end,
    IsSpellHelpful = function(id) local s = spell(id); return s ~= nil and s.helpful == true end,
    IsSpellHarmful = function(id) local s = spell(id); return s ~= nil and s.harmful == true end,
  })

  -- The TOC's own fields as the client reads them from Mummer.toc (other addons have none here).
  -- C_AddOns.GetAddOnMetadata on every client; the old global only where Retail and the Forever
  -- client have not removed it.
  local function metadata(addon, field)
    if addon ~= "Mummer" or type(field) ~= "string" then return nil end
    local toc = READ_FILE("Mummer.toc") or ""
    for line in toc:gmatch("[^\r\n]+") do
      local key, value = line:match("^##%s*([^:]-)%s*:%s*(.-)%s*$")
      if key == field then return value end
    end
    return nil
  end
  set("C_AddOns", { GetAddOnMetadata = metadata })
  if MOCK.flavor ~= "retail" and MOCK.flavor ~= "forever" then set("GetAddOnMetadata", metadata) end
  -- Key bindings: WORLD.bindings = { COMMAND = "KEY" }; GetBindingText gives the key as the game
  -- writes it (here the key itself).
  set("GetBindingKey", function(command) return (WORLD.bindings or {})[command] end)
  set("GetBindingText", function(key) return key end)
  -- The action a key does ("" for none), as GetBindingAction has it.
  set("GetBindingAction", function(key)
    for command, bound in pairs(WORLD.bindings or {}) do if bound == key then return command end end
    return ""
  end)
  -- SetBinding(key, command) binds the key (a key does one thing: what it did before is let go);
  -- SetBinding(key) unbinds it. The game refuses it in combat lockdown: a call made then is
  -- recorded in MOCK.bindingInCombat and changes nothing. Bindings changing fire UPDATE_BINDINGS.
  -- SaveBindings(set) is recorded in MOCK.savedBindings; GetCurrentBindingSet() is WORLD.bindingSet
  -- (2, the character's own, by default).
  MOCK.bindingInCombat, MOCK.savedBindings = nil, nil
  set("SetBinding", function(key, command)
    if WORLD.combat then MOCK.bindingInCombat = true return false end
    if forbid("SetBinding") then return false end
    if type(key) ~= "string" or key == "" then error("SetBinding: bad key", 2) end
    WORLD.bindings = WORLD.bindings or {}
    for c, bound in pairs(WORLD.bindings) do if bound == key then WORLD.bindings[c] = nil end end
    if command ~= nil and command ~= "" then WORLD.bindings[command] = key end
    MOCK.fire("UPDATE_BINDINGS")
    return true
  end)
  set("SaveBindings", function(which)
    if which ~= 1 and which ~= 2 then error("SaveBindings: bad binding set", 2) end
    if forbid("SaveBindings") then return end
    MOCK.savedBindings = which
    MOCK.fire("UPDATE_BINDINGS")
  end)
  set("GetCurrentBindingSet", function() return WORLD.bindingSet or 2 end)
  -- Modifier keys held: WORLD.shift, WORLD.ctrl, WORLD.alt, WORLD.meta (the Mac's Command key).
  set("IsShiftKeyDown", function() return WORLD.shift == true end)
  set("IsMetaKeyDown", function() return WORLD.meta == true end)
  -- Any other key held, by its binding name ("1", "Q"): WORLD.keys[name] = true.
  set("IsKeyDown", function(key) return type(WORLD.keys) == "table" and WORLD.keys[key] == true end)
  set("IsControlKeyDown", function() return WORLD.ctrl == true end)
  set("IsAltKeyDown", function() return WORLD.alt == true end)
  -- The client's version, build, build date and interface: MOCK.buildInfo = { version, build, date,
  -- interface } replaces the default, a Retail 12 client.
  set("GetBuildInfo", function()
    local build = MOCK.buildInfo or { "12.0.7", "65000", "Dec 1 2026", 120007 }
    return build[1], build[2], build[3], build[4]
  end)
  -- The game's date(): os.date.
  set("date", function(fmt, t) return os.date(fmt, t) end)

  -- The addon compartment (the Retail minimap's addon menu): RegisterAddon keeps each entry in
  -- .registered. Only Retail has it here.
  if MOCK.flavor == "retail" then
    local compartment = { registered = {} }
    function compartment:RegisterAddon(info)
      if type(info) ~= "table" or type(info.text) ~= "string" then error("RegisterAddon: expected an info table with text", 2) end
      self.registered[#self.registered + 1] = info
    end
    set("AddonCompartmentFrame", compartment)
  end

  -- flavor
  local projectId = PROJECT[MOCK.flavor] or error("unknown flavor " .. tostring(MOCK.flavor))
  set("WOW_PROJECT_ID", projectId)
  if MOCK.flavor == "forever" then set("WOW_PROJECT_CAMELOT", 18) end
  set("WOW_PROJECT_MAINLINE", 1); set("WOW_PROJECT_CLASSIC", 2)
  set("WOW_PROJECT_BURNING_CRUSADE_CLASSIC", 5); set("WOW_PROJECT_WRATH_CLASSIC", 11)
  set("WOW_PROJECT_CATACLYSM_CLASSIC", 14); set("WOW_PROJECT_MISTS_CLASSIC", 19)
  for _, name in ipairs(MISSING[MOCK.flavor] or {}) do _G[name] = nil end
  -- APIs a test says this client lacks, as { Name = true }.
  for name in pairs(MOCK.missingApis or {}) do _G[name] = nil end
  -- Globals a test replaces after install, as { NAME = value } (a client's own strings, say).
  for name, value in pairs(MOCK.globals or {}) do set(name, value) end
end

return MOCK
