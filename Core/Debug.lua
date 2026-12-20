local _, ns = ...

-- Breadcrumbs, the actions the game blocked, and the debug traces. Lua 5.1 only.
-- Before a call the game may refuse an addon (an event registered, a key binding set, a chat line
-- sent), Debug.run names it. When the game then blocks this addon (ADDON_ACTION_BLOCKED or
-- ADDON_ACTION_FORBIDDEN), what was being done is kept in the saved data with the client's build,
-- and a feature the game forbade is left off on that build from then on (Debug.isBlocked).
local Debug = {}

local ADDON = "Mummer"
local NOTICE_INTERVAL = 30   -- seconds between two chat notices of a blocked action
local REPEAT_INTERVAL = 1    -- an identical trace line within this many seconds is not printed again
local LATE = 1               -- a block reported this soon after a call still counts as during it
local TRACE_COLOR = "|cff88ccff"
local REGISTER_EVENT = "RegisterEvent "   -- the breadcrumb of an event registration, before the event's name

-- Breadcrumbs that name a feature to leave off on a build where the game forbade it. A chat line
-- or an emote is not one: those are refused only now and then (outdoors without a key press).
local FEATURES = {
  SetPropagateKeyboardInput = true, SetOverrideBindingClick = true, SetBinding = true, SaveBindings = true,
}

local current             -- the call under way
local last, lastAt        -- the latest call and when it ended
local waiting = {}        -- records made before the saved data was loaded
local lastNotice
local lastLine, lastLineAt
local blocks = 0          -- how many times the game has blocked this addon since loading

local function now() return GetTime and GetTime() or 0 end

local function isRegistration(name) return name:sub(1, #REGISTER_EVENT) == REGISTER_EVENT end

-- The client's version, build and interface ("12.0.7", "65000", 120007); "?" where unknown.
function Debug.buildInfo()
  if type(GetBuildInfo) ~= "function" then return "?", "?", nil end
  local ok, version, build, _, interface = pcall(GetBuildInfo)
  if not ok then return "?", "?", nil end
  return tostring(version or "?"), tostring(build or "?"), tonumber(interface)
end

-- The key a build's blocked features are kept under: "12.0.7.65000".
function Debug.build()
  local version, build = Debug.buildInfo()
  return version .. "." .. build
end

-- Whether debug messages are on (saved).
function Debug.on()
  return ns.Store ~= nil and ns.Store.ready() and ns.Store.settings().debug == true
end

-- A debug line in chat while debug messages are on; the same line again within a second is dropped.
function Debug.trace(text)
  if not Debug.on() then return end
  text = tostring(text)
  local at = now()
  if text == lastLine and lastLineAt and at - lastLineAt < REPEAT_INTERVAL then return end
  lastLine, lastLineAt = text, at
  print(TRACE_COLOR .. ns.L("DEBUG_PREFIX") .. "|r " .. text)
end

-- Name the call about to be made ("RegisterEvent PLAYER_DEAD", "SetBinding").
function Debug.mark(name)
  current = name
  last, lastAt = name, now()
  -- Every event registration is one; tracing them all would fill the chat at login.
  if not isRegistration(name) then Debug.trace(ns.L("DEBUG_MARK", name)) end
end

function Debug.clear()
  current = nil
  lastAt = now()
end

-- The call under way, or one that ended a moment ago; nil for none.
function Debug.during()
  if current then return current end
  if last and lastAt and now() - lastAt <= LATE then return last end
  return nil
end

local function finish(ok, ...)
  Debug.clear()
  if not ok then error((...), 0) end
  return ...
end

-- Call fn(...) under the breadcrumb name and return what it returns; an error goes on as it was.
function Debug.run(name, fn, ...)
  Debug.mark(name)
  return finish(pcall(fn, ...))
end

-- Whether the game forbade name ("SetBinding", "RegisterEvent X") on this build earlier. Known only
-- once the saved data is loaded.
function Debug.isBlocked(name)
  if not (ns.Store and ns.Store.ready()) then return false end
  local list = ns.Store.blockedFor(Debug.build())
  return list ~= nil and list[name] == true
end

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

-- Whether a record names something to leave off on this build: an event registration or a
-- feature, forbidden, or blocked while not in combat (a block in combat is the lockdown's, not the
-- build's), and only one the game stopped while it was being called. A block in the moment after
-- a call ended is still recorded with its name, but may be something else, so it leaves nothing off.
local function lasting(record, inProgress)
  if not inProgress then return false end
  local name = record.during
  if not name then return false end
  if not (FEATURES[name] or isRegistration(name)) then return false end
  return record.event == "ADDON_ACTION_FORBIDDEN" or not record.combat
end

-- The record is kept at once; the chat notice waits for the next frame (C_Timer), because the
-- handler of a block runs inside the tainted call the game stopped, and writing to the chat frame
-- from there spreads the taint to it.
local function keep(record)
  ns.Store.addDiagnostic(record)
  if record.lasting then ns.Store.setBlocked(record.build, record.during) end
  local at = now()
  if Debug.on() or not lastNotice or at - lastNotice >= NOTICE_INTERVAL then
    lastNotice = at
    local text = ns.L("DEBUG_BLOCKED_NOTICE", record.func or "?", record.during or ns.L("DEBUG_NOTHING_MARKED"))
    ns.Client.after(0, function() print(text) end)
  end
end

-- How many times the game has blocked this addon since it loaded. A caller compares it before and
-- after a call to learn whether the game stopped that call (the game raises no error for it).
function Debug.blocks() return blocks end

local function blocked(event, addon, func)
  if type(addon) ~= "string" or addon ~= ADDON then return end
  blocks = blocks + 1
  local record = {
    event = event, func = type(func) == "string" and func or nil, during = Debug.during(),
    at = time and time() or nil, date = date and date("%Y-%m-%d %H:%M:%S") or nil,
    build = Debug.build(), flavor = ns.Client and ns.Client.flavor or nil, combat = inCombat() or nil,
  }
  record.lasting = lasting(record, current ~= nil) or nil
  if ns.Store and ns.Store.ready() then keep(record) else waiting[#waiting + 1] = record end
end

local frame = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do pcall(frame.RegisterEvent, frame, event) end
frame:SetScript("OnEvent", ns.Guard.wrap(function(_, event, addon, func) blocked(event, addon, func) end, "Debug"))

-- What was blocked before the saved data was there is kept once it is.
ns.Bus.on("store.loaded", function()
  local list = waiting
  waiting = {}
  for _, record in ipairs(list) do keep(record) end
end)

-- Why a moment type is unavailable, by Client.refusal()'s why.
local WHY_KEYS = { closed = "DEBUG_WHY_CLOSED", blocked = "DEBUG_WHY_BLOCKED", rejected = "DEBUG_WHY_REJECTED" }

-- The report: the client, the moments it cannot have and why, what was blocked and what is left off.
function Debug.report()
  local L = ns.L
  local out = {}
  local function say(text) out[#out + 1] = text end
  local version, build, interface = Debug.buildInfo()
  say(L("DEBUG_REPORT_HEADING", ns.Client.addonVersion()))
  say(L("DEBUG_REPORT_CLIENT", ns.Client.flavor, version, build, tostring(interface or "?")))
  say(L(Debug.on() and "DEBUG_REPORT_ON" or "DEBUG_REPORT_OFF"))
  local missing = ns.Moments.unavailable()
  if #missing == 0 then say(L("DEBUG_REPORT_ALL_MOMENTS")) end
  for _, item in ipairs(missing) do
    local refusal = item.why
    local text
    if refusal and WHY_KEYS[refusal.why] then text = L(WHY_KEYS[refusal.why], refusal.event)
    else text = L("DEBUG_WHY_UNKNOWN") end
    say(L("DEBUG_REPORT_MOMENT", L(item.def.label), item.def.type, text))
  end
  local records = ns.Store.diagnostics()
  if #records == 0 then say(L("DEBUG_REPORT_NO_RECORDS")) else say(L("DEBUG_REPORT_RECORDS", #records)) end
  for _, record in ipairs(records) do
    local how = record.event == "ADDON_ACTION_FORBIDDEN" and L("DEBUG_FORBIDDEN") or L("DEBUG_BLOCKED")
    say(L("DEBUG_REPORT_RECORD", record.date or "?", how, record.func or "?",
      record.during or L("DEBUG_NOTHING_MARKED"), record.build or "?"))
  end
  local list = {}
  for name in pairs(ns.Store.blockedFor(Debug.build()) or {}) do list[#list + 1] = name end
  table.sort(list)
  if #list == 0 then say(L("DEBUG_REPORT_NONE_OFF")) else say(L("DEBUG_REPORT_OFF_HERE", table.concat(list, ", "))) end
  for _, text in ipairs(out) do print(text) end
  return out
end

ns.Debug = Debug
