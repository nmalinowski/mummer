-- Test harness, run before every test file: test(), guardedTest(), eq(), truthy(), fresh(),
-- speakAtOnce(), outdoors(), fire(), advance(), tick(), sent(), printed(), the mocked client as MOCK
-- (tests/mocks.lua), and the frame helpers of tests/frames.lua: click(), typeInto(), typeKeys(),
-- paste(), press(), pressKey(), key(), drag(), wheel(), mouseTo(), focused(), rect(), drawnRect(),
-- visible(), within(), drawnWithin(), overlap(), descendants(), textOf(), findText().
local realPrint = print   -- the mocks replace print with a recorder
loadstring = loadstring or load   -- Fengari is Lua 5.3
unpack = unpack or table.unpack
local tests, failures = {}, 0

local MOCKS = assert(loadstring(READ_FILE("tests/mocks.lua"), "@tests/mocks.lua"))
MOCK = MOCKS()

local FRAMES = assert(loadstring(READ_FILE("tests/frames.lua"), "@tests/frames.lua"))()
MOCK.frameModel = FRAMES
for name, fn in pairs(FRAMES.helpers) do _G[name] = fn end

function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

-- test() for a file whose every test also fails on an error the addon's guard caught and printed
-- ("Mummer: error in ..."), which would otherwise only show in chat: local test = guardedTest.
function guardedTest(name, fn)
  test(name, function()
    fn()
    for _, text in ipairs(printed()) do
      if text:find("error in", 1, true) then error(text) end
    end
  end)
end

function eq(actual, expected, msg)
  if actual ~= expected then
    error((msg and (msg .. ": ") or "") .. "expected " .. tostring(expected) .. ", got " .. tostring(actual), 2)
  end
end

function truthy(v, msg)
  if not v then error(msg or "expected a truthy value", 2) end
end

-- Each addon file is compiled once per test file and run again for every fresh(): each run of a
-- compiled chunk makes new locals and closures, so every namespace is still its own, and the suite
-- does not spend most of its time compiling.
local compiled, tocFiles = {}, nil

local function addonFiles()
  if tocFiles then return tocFiles end
  local toc = READ_FILE("Mummer.toc")
  if not toc then error("Mummer.toc is missing", 3) end
  tocFiles = {}
  for line in toc:gmatch("[^\r\n]+") do
    line = line:match("^%s*(.-)%s*$")
    if line ~= "" and line:sub(1, 1) ~= "#" and line:match("%.lua$") then tocFiles[#tocFiles + 1] = line end
  end
  return tocFiles
end

local function chunkFor(path)
  local chunk = compiled[path]
  if chunk then return chunk end
  local src = READ_FILE(path)
  if not src then error("TOC lists " .. path .. " but it is missing on disk", 3) end
  local err
  chunk, err = loadstring(src, "@" .. path)
  if not chunk then error(err, 3) end
  compiled[path] = chunk
  return chunk
end

-- The premade scenes are left out unless asked for (fresh(true)): they would crowd every other test's
-- voice with scenes named Combat, Greeting and so on.
function fresh(withPremades)
  MOCK.install()
  local ns = {}
  for _, path in ipairs(addonFiles()) do
    if withPremades or path ~= "Core/Premades.lua" then chunkFor(path)("Mummer", ns) end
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
  for _, case in ipairs(tests) do
    MOCK.reset()
    realNeedsHardware = {}
    local ok, err = pcall(case.fn)
    if not ok then failures = failures + 1; realPrint("FAIL " .. case.name .. ": " .. tostring(err)) end
  end
  if failures == 0 then realPrint("ALL PASSED") else realPrint(failures .. " FAILED") end
  return failures == 0
end
