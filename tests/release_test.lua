-- The release: the TOC, packaging, the locale and the workflows. Pure file reads (one load of the
-- addon for the version), kept fast.
-- Line ends read as \n whatever the checkout wrote (a Windows checkout may have \r\n).
local function read(path)
  local text = READ_FILE(path)
  if not text then error(path .. " is missing", 2) end
  return (text:gsub("\r\n", "\n"))
end

local function isDir(name) return not name:find("%.") end

-- Every .lua file under dir, as "dir/sub/file.lua".
local function luaFiles(dir, out)
  out = out or {}
  for _, name in ipairs(LIST_DIR(dir)) do
    local path = dir .. "/" .. name
    if name:match("%.lua$") then out[#out + 1] = path
    elseif isDir(name) then luaFiles(path, out) end
  end
  return out
end

local function tocFiles()
  local files, set = {}, {}
  for line in read("Mummer.toc"):gmatch("[^\r\n]+") do
    line = line:match("^%s*(.-)%s*$")
    if line ~= "" and line:sub(1, 1) ~= "#" then files[#files + 1] = line; set[line] = #files end
  end
  return files, set
end

local CODE_DIRS = { "Core", "Moments", "Integrations", "Data", "UI", "Locale" }

local function codeFiles()
  local out = {}
  for _, dir in ipairs(CODE_DIRS) do luaFiles(dir, out) end
  return out
end

----------------------------------------------------------------------------------------------------
-- The TOC
----------------------------------------------------------------------------------------------------

test("every file the TOC lists exists and every addon .lua file is in the TOC", function()
  local files, set = tocFiles()
  truthy(#files > 40)
  for _, f in ipairs(files) do truthy(READ_FILE(f), "the TOC lists " .. f .. " but it is missing") end
  for _, f in ipairs(codeFiles()) do truthy(set[f], f .. " is not in the TOC") end
  eq(set["Locale/locales.lua"], set["Locale/enUS.lua"] + 1, "the translations load right after enUS.lua")
  truthy(set["Core/Init.lua"] < set["UI/Theme.lua"], "the UI loads after Core/Init.lua")
end)

test("the TOC carries the packaging fields", function()
  local toc = "\n" .. read("Mummer.toc")
  local function field(name) return toc:match("\n## " .. name:gsub("%-", "%%-") .. ":%s*([^\r\n]+)") end
  eq(field("Interface"), "120107, 11509, 50504, 38002, 20506, 16001, 16002")
  eq(field("Title"), "Mummer")
  eq(field("Version"), "@project-version@")
  eq(field("Author"), "Nathan Malinowski")
  eq(field("X-License"), "MIT")
  eq(field("X-Website"), "https://github.com/nmalinowski/mummer")
  eq(field("Category-enUS"), "Roleplay")
  truthy(field("Notes"))
  eq(field("X-Curse-Project-ID"), "1857565")
  eq(field("X-Wago-ID"), "rNkezzKa")
end)

test("the packager keeps the repository's own files out of the zip", function()
  local pkg = read(".pkgmeta")
  truthy(pkg:find("package-as: Mummer", 1, true))
  -- The nested form, so CurseForge shows the notes as markdown rather than plain text.
  truthy(pkg:find("manual%-changelog:%s+filename: CHANGELOG%.md"), ".pkgmeta names the changelog")
  truthy(pkg:find("\n%s+markup%-type: markdown"), "the changelog is sent as markdown")
  for _, name in ipairs({ "docs", "tests", "tools", "assets", "node_modules", "package.json", ".github",
                          ".superpowers", "CONTRIBUTING.md" }) do
    truthy(pkg:find("\n%s*%-%s*" .. name:gsub("%p", "%%%0") .. "%s*\n"), ".pkgmeta ignores " .. name)
  end
  read("CHANGELOG.md")
end)

----------------------------------------------------------------------------------------------------
-- Strings
----------------------------------------------------------------------------------------------------

-- Keys looked up by a name built at run time: only the prefix is in the code.
local DYNAMIC = { "MOMENT_", "MOMENT_SENTENCE_", "CHOICE_", "VAR_", "VARGROUP_", "LOG_", "GROUP_", "FAMILY_",
                  "THEME_", "BINDING_", "QUALITY_", "PRESENCE_" }

local function enUSKeys()
  local keys = {}
  for line in read("Locale/enUS.lua"):gmatch("[^\r\n]+") do
    local key = line:match("^L%.([%w_]+)%s*=") or line:match('^L%["([^"]+)"%]%s*=')
    if key then keys[key] = true end
  end
  return keys
end

-- The first argument of an argument list "(a, b)" or an index "[a]", brackets stripped.
local function firstArg(list)
  local inner, depth, quote = list:sub(2, -2), 0, nil
  for i = 1, #inner do
    local c = inner:sub(i, i)
    if quote then
      if c == quote and inner:sub(i - 1, i - 1) ~= "\\" then quote = nil end
    elseif c == '"' or c == "'" then quote = c
    elseif c == "(" or c == "[" or c == "{" then depth = depth + 1
    elseif c == ")" or c == "]" or c == "}" then depth = depth - 1
    elseif c == "," and depth == 0 then return inner:sub(1, i - 1) end
  end
  return inner
end

local function quotedIn(text, into, f)
  for key in text:gmatch('"([%w_%.]+)"') do into[key] = into[key] or f end
end

-- The string keys sources ({ { file, text } }, comments already stripped) use: L.X, L("X", L["X"],
-- a quoted key inside what is looked up (L[a and "X" or "Y"]), and a quoted key that reaches L through
-- a name: the constructor of a table looked up (L[T[k]]) or walked (for _, k in ipairs(T) do L[k]),
-- a field read (L[def.label]: every label = "X"), or a parameter (countText(n, "X") with L[oneKey]).
-- Any other quoted string, however much it looks like a key, is not a use.
local function keysUsed(sources)
  local used, fields, direct = {}, {}, {}
  local function constructor(text, name, f)
    for body in text:gmatch("%f[%w_]" .. name .. "%s*=%s*(%b{})") do quotedIn(body, used, f) end
  end
  for _, s in ipairs(sources) do
    local f, text = s[1], s[2]
    for key in text:gmatch("%f[%w_]L%.([%u_%d]+)") do direct[key] = direct[key] or f end
    local looked = {}
    local at = 1
    while true do   -- every L( and L[, nested ones too
      local _, last = text:find("%f[%w_]L%s*[%(%[]", at)
      if not last then break end
      local list = text:match("^%b()", last) or text:match("^%b[]", last)
      if list then
        local arg = firstArg(list)
        looked[#looked + 1] = arg
        local key = arg:match('^%s*"([%w_%.]+)"%s*$')
        if key then direct[key] = direct[key] or f end
      end
      at = last + 1
    end
    for _, arg in ipairs(looked) do
      quotedIn(arg, used, f)
      for name in arg:gmatch("%f[%w_]([%a_][%w_]*)%s*%[") do constructor(text, name, f) end
      for field in arg:gmatch("[%.:]([%a_][%w_]*)%s*$") do fields[field] = true end
      local bare = arg:match("^%s*([%a_][%w_]*)%s*$")
      if bare then
        for list in text:gmatch("for%s+[%w_]+%s*,%s*" .. bare .. "%s+in%s+i?pairs%(%s*([%a_][%w_]*)%s*%)") do
          constructor(text, list, f)
        end
        for fn, params in text:gmatch("function%s+([%w_%.:]+)%s*(%b())") do
          if ("," .. params:sub(2, -2):gsub("%s", "") .. ","):find("," .. bare .. ",", 1, true) then
            local short = fn:match("([%w_]+)$")
            for args in text:gmatch("%f[%w_]" .. short .. "%s*(%b())") do
              if args ~= params then quotedIn(args, used, f) end
            end
          end
        end
      end
    end
  end
  for _, s in ipairs(sources) do
    for field in pairs(fields) do
      for key in s[2]:gmatch("%f[%w_]" .. field .. '%s*=%s*"([%w_%.]+)"') do used[key] = used[key] or s[1] end
    end
  end
  for key, f in pairs(direct) do used[key] = used[key] or f end
  return used, direct
end

test("a key counts as used only when it reaches L", function()
  local used = keysUsed({ { "a.lua", table.concat({
    'local stray = "STRAY_KEY"',
    'print(L.DOT, L("CALL", "NOT_FMT"), L["INDEX"], ns.L(on and "YES" or "NO"))',
    'local LIST = { "WALKED" }',
    'for _, key in ipairs(LIST) do print(L[key]) end',
    'local MAP = { a = "MAPPED" }',
    'print(L[MAP[x]])',
    'local function count(n, oneKey) return L[oneKey] end',
    'print(count(2, "COUNTED"))',
    'local def = { label = "LABELLED", other = "OTHER" }',
    'print(L[def.label])',
  }, "\n") } })
  for _, key in ipairs({ "DOT", "CALL", "INDEX", "YES", "NO", "WALKED", "MAPPED", "COUNTED", "LABELLED" }) do
    truthy(used[key], key)
  end
  for _, key in ipairs({ "STRAY_KEY", "NOT_FMT", "OTHER" }) do eq(used[key], nil, key) end
end)

test("every string key the code uses is in enUS, and enUS has none that nothing uses", function()
  local keys = enUSKeys()
  local sources = {}
  for _, f in ipairs(codeFiles()) do
    if f ~= "Locale/enUS.lua" then sources[#sources + 1] = { f, read(f) } end
  end
  sources[#sources + 1] = { "Locale/enUS.lua", (read("Locale/enUS.lua"):gsub("\nL[%.%[][^\n]*", "\n")) }
  local quoted = {}
  for _, s in ipairs(sources) do
    s[2] = s[2]:gsub("%-%-[^\n]*", "")   -- comments name keys as examples
    quotedIn(s[2], quoted, s[1])
  end
  local used, direct = keysUsed(sources)
  -- Code that builds a key from a quoted prefix ("PACING_NAME_" .. name) names that prefix too.
  local prefixes = {}
  for _, p in ipairs(DYNAMIC) do prefixes[#prefixes + 1] = p end
  for key in pairs(quoted) do if key:sub(-1) == "_" then prefixes[#prefixes + 1] = key end end
  for key, f in pairs(direct) do
    -- "L.LOG_" .. outcome and the like: a dynamic prefix, not a key.
    if key:sub(-1) ~= "_" then truthy(keys[key], f .. " uses L." .. key .. ", which enUS lacks") end
  end
  local unused = {}
  for key in pairs(keys) do
    local dynamic = false
    for _, prefix in ipairs(prefixes) do if key:sub(1, #prefix) == prefix then dynamic = true end end
    if not dynamic and not used[key] then unused[#unused + 1] = key end
  end
  table.sort(unused)
  eq(#unused, 0, "enUS keys nothing uses: " .. table.concat(unused, ", "))
end)

test("every glyph the UI draws comes from L, not a literal in the code", function()
  for _, path in ipairs(luaFiles("UI")) do
    local n = 0
    for line in (read(path) .. "\n"):gmatch("(.-)\n") do
      n = n + 1
      truthy(not line:find('glyph%s*=%s*"'), path .. ":" .. n .. " gives a glyph as a literal, not from L")
    end
  end
end)

test("every key binding has its name string", function()
  local en = read("Locale/enUS.lua")
  local n = 0
  for name in read("Bindings.xml"):gmatch('<Binding%s+name="([%w_]+)"') do
    n = n + 1
    truthy(en:find("\nBINDING_NAME_" .. name .. "%s*="), "BINDING_NAME_" .. name)
  end
  truthy(n >= 3)
  for header in read("Bindings.xml"):gmatch('header="([%w_]+)"') do
    truthy(en:find("\nBINDING_HEADER_" .. header .. "%s*="), "BINDING_HEADER_" .. header)
  end
end)

test("each CurseForge locale has a block the packager fills, which does nothing unpackaged", function()
  local text = read("Locale/locales.lua")
  for _, locale in ipairs({ "deDE", "frFR", "esES", "esMX", "itIT", "ptBR", "ruRU", "koKR", "zhCN", "zhTW" }) do
    local block = 'if GetLocale() == "' .. locale .. '" then\n--@localization(locale="' .. locale
      .. '", format="lua_additive_table", table-name="L", handle-unlocalized="ignore")@\nend'
    truthy(text:find(block, 1, true), locale)
  end
  MOCK.locale = "deDE"
  local ns = fresh()
  MOCK.locale = nil
  eq(ns.L.BINDING_WHEEL, "Hold for the wheel")
  eq(BINDING_NAME_MUMMER_WHEEL, ns.L.BINDING_WHEEL)
end)

----------------------------------------------------------------------------------------------------
-- Docs and version
----------------------------------------------------------------------------------------------------

test("the README names every slash command and the license", function()
  local readme = read("README.md")
  local n = 0
  for name in read("Core/Slash.lua"):gmatch("\nfunction commands%.(%w+)%(") do
    n = n + 1
    truthy(readme:find("/mum " .. name, 1, true), "README mentions /mum " .. name)
  end
  truthy(n >= 10)
  truthy(readme:find("MIT", 1, true)); truthy(readme:find("CONTRIBUTING.md", 1, true))
  read("CONTRIBUTING.md")
end)

test("package.json's version is the CHANGELOG's newest section", function()
  local version = read("package.json"):match('"version"%s*:%s*"([^"]+)"')
  truthy(version and version:find("^%d+%.%d+%.%d+$"), "a plain x.y.z version")
  -- A feature branch may lead with ## Unreleased. The newest numbered section is the release.
  local changelog = read("CHANGELOG.md")
  local head = changelog:match("\n## (%d+%.%d+%.%d+)")
  eq(head, version)
end)

test("the release workflow runs the tests then the packager on a v tag", function()
  local wf = read(".github/workflows/release.yml")
  truthy(wf:find("tags:%s*%-%s*[\"']?v%*"), "on a v* tag")
  truthy(wf:find("npm test", 1, true))
  truthy(wf:find("BigWigsMods/packager@v2", 1, true))
  truthy(wf:find("secrets.CF_API_KEY", 1, true)); truthy(wf:find("secrets.GITHUB_TOKEN", 1, true) or wf:find("GITHUB_OAUTH", 1, true))
  truthy(wf:find("timeout%-minutes:%s*20"), "the test step has a 20 minute limit")
  truthy(read(".github/workflows/tests.yml"):find("timeout%-minutes:%s*20"))
end)

test("unpackaged the version reads dev; packaged, the version the packager wrote", function()
  local ns = fresh()
  eq(ns.Client.addonVersion(), "dev")
  local real = C_AddOns.GetAddOnMetadata
  C_AddOns.GetAddOnMetadata = function(addon, field)
    if addon == "Mummer" and field == "Version" then return "1.0.0" end
    return real(addon, field)
  end
  eq(ns.Client.addonVersion(), "1.0.0")
  C_AddOns.GetAddOnMetadata = function() return nil end
  eq(ns.Client.addonVersion(), "dev")
end)

test("the phrase export gives every English phrase as an L row that loads back", function()
  local script = assert(loadstring(read("tools/export_phrases.lua"), "@tools/export_phrases.lua"))
  EXPORT_SOURCE = read("Locale/enUS.lua")
  local ok, text = pcall(script)
  EXPORT_SOURCE = nil
  truthy(ok, text)
  local back = {}
  assert(loadstring("local L = ...\n" .. text))(back)
  local ns = fresh()
  local count = 0
  for key, value in pairs(back) do
    count = count + 1
    eq(value, rawget(ns.L, key), key)
  end
  local want = 0
  for key, value in pairs(ns.L) do
    if type(key) == "string" and type(value) == "string" then want = want + 1 end
  end
  eq(count, want, "one row per phrase")
  truthy(text:find('^L%["'), "rows start with L[\"KEY\"]")
end)

test("the release uploads the phrases to CurseForge before packaging, never blocking it", function()
  local wf = read(".github/workflows/release.yml")
  local upload = wf:find("tools/export_phrases.js", 1, true)
  truthy(upload and upload < wf:find("BigWigsMods/packager@v2", 1, true), "upload runs before the packager")
  truthy(wf:find("localization/import", 1, true))
  local step = wf:match("Upload the English phrases.-\n      %- name:")
  truthy(step, "the upload step is followed by another step")
  truthy(step:find("continue-on-error: true", 1, true), "a failed upload never stops the release")
  truthy(step:find("env.CF_API_KEY", 1, true), "skipped without the key")
end)

test("a translation whose format codes don't fit is shown in English, never as an error", function()
  local ns = fresh()
  local english = ns.L("NO_SCENE", "Nope")
  ns.L.NO_SCENE = "Keine Szene: %d"   -- as a translation in Locale/locales.lua replaces the phrase
  eq(rawget(ns.L, "NO_SCENE"), "Keine Szene: %d")
  eq(ns.L("NO_SCENE", "Nope"), english)
  ns.L.NO_SCENE = "Keine Szene: %s"
  eq(ns.L("NO_SCENE", "Nope"), "Keine Szene: Nope", "a translation that fits is used")
  eq(ns.L("NO_SUCH_KEY_AT_ALL"), "NO_SUCH_KEY_AT_ALL")
end)

test("a release tag needs its own CHANGELOG section, checked before anything is built", function()
  local wf = read(".github/workflows/release.yml")
  local check = wf:find("Check the changelog has this version", 1, true)
  truthy(check, "the release checks the changelog")
  truthy(check < wf:find("npm test", 1, true), "before the tests and the packager")
  truthy(wf:find("CHANGELOG.md", check, true))
  truthy(wf:find("concurrency:%s*\n%s*group: release%-"), "one release run per tag at a time")
  truthy(wf:find("cancel%-in%-progress: false"), "a running release is never canceled halfway")
  truthy(wf:find("grep -m1 '^## ' CHANGELOG.md", check, true), "the newest section must be the tag's version")
end)

test("no dependency installed for the tests runs code of its own, and the tests only read", function()
  local release, tests = read(".github/workflows/release.yml"), read(".github/workflows/tests.yml")
  truthy(release:find("npm install --no-save --ignore-scripts fengari@0.1.5", 1, true))
  truthy(tests:find("npm install --no-save --ignore-scripts fengari@0.1.5", 1, true))
  truthy(tests:find("\npermissions:%s*\n%s*contents: read"), "tests.yml asks only to read")
end)
