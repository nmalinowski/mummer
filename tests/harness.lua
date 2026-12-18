-- Test harness: test(), eq(), truthy(), fresh(), fire(), advance(), tick(), sent(), printed(), and the frame
-- helpers of tests/frames.lua: click(), typeInto(), press(), key(), drag(), wheel(), focused(), rect(),
-- visible(), within(), overlap(), descendants(), textOf(), findText(), mouseTo().
local out = print
loadstring = loadstring or load   -- Fengari is Lua 5.3
unpack = unpack or table.unpack
local tests, failures = {}, 0

local MOCKS = assert(loadstring(READ_FILE("tests/mocks.lua"), "@tests/mocks.lua"))
MOCK = MOCKS()

local FRAMES = assert(loadstring(READ_FILE("tests/frames.lua"), "@tests/frames.lua"))()
MOCK.frameModel = FRAMES
for name, fn in pairs(FRAMES.helpers) do _G[name] = fn end

function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

function eq(actual, expected, msg)
  if actual ~= expected then
    error((msg and (msg .. ": ") or "") .. "expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

function truthy(v, msg)
  if not v then error(msg or "expected a truthy value", 2) end
end

-- The premade scenes are left out unless asked for (fresh(true)): they would crowd every other test's
-- voice with scenes named Combat, Greeting and so on.
function fresh(withPremades)
  MOCK.install()
  local ns = {}
  local toc = READ_FILE("Mummer.toc")
  if not toc then error("Mummer.toc is missing", 2) end
  for line in toc:gmatch("[^\r\n]+") do
    line = line:match("^%s*(.-)%s*$")
    if line ~= "" and line:sub(1, 1) ~= "#" and line:match("%.lua$")
        and (withPremades or line ~= "Core/Premades.lua") then
      local src = READ_FILE(line)
      if not src then error("TOC lists " .. line .. " but it is missing on disk", 2) end
      local chunk, err = loadstring(src, "@" .. line)
      if not chunk then error(err, 2) end
      chunk("Mummer", ns)
    end
  end
  return ns
end

-- Outdoors every triggered line waits for a key press. speakAtOnce(ns) makes that namespace's chat
-- ask for none, as inside an instance, so a test can see a moment's line sent at once without
-- entering one; outdoors(ns) puts the real rule back. A test-only stub: the addon has no such switch.
-- Keyed by namespace, and emptied before each test (see __finish): Fengari ignores __mode, so a weak
-- table here would keep every test's whole addon alive until the file ends, and a long test file
-- then runs Node out of memory.
local realNeedsHardware = {}
function speakAtOnce(ns)
  if not realNeedsHardware[ns] then realNeedsHardware[ns] = ns.Client.chatNeedsHardware end
  ns.Client.chatNeedsHardware = function() return false end
end
function outdoors(ns)
  if realNeedsHardware[ns] then ns.Client.chatNeedsHardware = realNeedsHardware[ns] end
  realNeedsHardware[ns] = nil
end

function fire(event, ...) return MOCK.fire(event, ...) end
-- Let seconds pass: the clock moves, the timers due run in order, then OnUpdate(seconds) runs once
-- on every visible frame that has one. tick is the same call under the name a UI test reads better with.
function advance(seconds) return MOCK.advance(seconds) end
tick = advance
function sent() return MOCK.take("sent") end
function printed() return MOCK.take("printed") end

function __finish()
  for _, t in ipairs(tests) do
    MOCK.reset()
    realNeedsHardware = {}
    local ok, err = pcall(t.fn)
    if not ok then failures = failures + 1; out("FAIL " .. t.name .. ": " .. tostring(err)) end
  end
  if failures == 0 then out("ALL PASSED") else out(failures .. " FAILED") end
  return failures == 0
end
