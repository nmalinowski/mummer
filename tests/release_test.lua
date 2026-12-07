-- Task 12: the release. Pure file reads (one load of the addon for the version), kept fast.
local function read(path)
  local text = READ_FILE(path)
  if not text then error(path .. " is missing", 2) end
  return text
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
  eq(field("Interface"), "120107, 11509, 50504, 38002, 20506, 16001")
  eq(field("Title"), "Mummer")
  eq(field("Version"), "@project-version@")
  eq(field("Author"), "Nathan Malinowski")
  eq(field("X-License"), "MIT")
  eq(field("X-Website"), "https://github.com/nmalinowski/mummer")
  eq(field("Category-enUS"), "Roleplay")
  truthy(field("Notes"))
  truthy(toc:find("\n# ## X-Curse-Project-ID:", 1, true), "a commented CurseForge id placeholder")
  truthy(toc:find("\n# ## X-Wago-ID:", 1, true), "a commented Wago id placeholder")
end)

test("the packager keeps the repository's own files out of the zip", function()
  local pkg = read(".pkgmeta")
  truthy(pkg:find("package-as: Mummer", 1, true))
  truthy(pkg:find("manual-changelog: CHANGELOG.md", 1, true))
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
                  "THEME_", "BINDING_" }

local function enUSKeys()
  local keys = {}
  for line in read("Locale/enUS.lua"):gmatch("[^\r\n]+") do
    local key = line:match("^L%.([%w_]+)%s*=") or line:match('^L%["([^"]+)"%]%s*=')
    if key then keys[key] = true end
  end
  return keys
end

test("every string key the code uses is in enUS, and enUS has none that nothing uses", function()
  local keys = enUSKeys()
  local used, quoted = {}, {}
  local sources = {}
  for _, f in ipairs(codeFiles()) do
    if f ~= "Locale/enUS.lua" then sources[#sources + 1] = { f, read(f) } end
  end
  sources[#sources + 1] = { "Locale/enUS.lua", (read("Locale/enUS.lua"):gsub("\nL[%.%[][^\n]*", "\n")) }
  for _, s in ipairs(sources) do
    local f, text = s[1], s[2]:gsub("%-%-[^\n]*", "")   -- comments name keys as examples
    for key in text:gmatch("L%.([%u_%d]+)") do used[key] = used[key] or f end
    for key in text:gmatch('L%("([%w_%.]+)"') do used[key] = used[key] or f end
    for key in text:gmatch('"([%w_%.]+)"') do quoted[key] = true end
  end
  -- Code that builds a key from a quoted prefix ("PACING_NAME_" .. name) names that prefix too.
  local prefixes = {}
  for _, p in ipairs(DYNAMIC) do prefixes[#prefixes + 1] = p end
  for key in pairs(quoted) do if key:sub(-1) == "_" then prefixes[#prefixes + 1] = key end end
  for key, f in pairs(used) do
    -- "L.LOG_" .. outcome and the like: a dynamic prefix, not a key.
    if key:sub(-1) ~= "_" then truthy(keys[key], f .. " uses L." .. key .. ", which enUS lacks") end
  end
  local unused = {}
  for key in pairs(keys) do
    local dynamic = false
    for _, prefix in ipairs(prefixes) do if key:sub(1, #prefix) == prefix then dynamic = true end end
    if not dynamic and not used[key] and not quoted[key] then unused[#unused + 1] = key end
  end
  table.sort(unused)
  eq(#unused, 0, "enUS keys nothing uses: " .. table.concat(unused, ", "))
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

test("the README names every slash command, the credit and the licence", function()
  local readme = read("README.md")
  local n = 0
  for name in read("Core/Slash.lua"):gmatch("\nfunction commands%.(%w+)%(") do
    n = n + 1
    truthy(readme:find("/mum " .. name, 1, true), "README mentions /mum " .. name)
  end
  truthy(n >= 10)
  truthy(readme:find("Inspired by SpeakEasy by Finlay McKinnon; Mummer is written from scratch.", 1, true))
  truthy(readme:find("MIT", 1, true)); truthy(readme:find("CONTRIBUTING.md", 1, true))
  local page = read("docs/curseforge-description.md")
  truthy(page:find("Mummer", 1, true)); truthy(page:find("/mum", 1, true)); truthy(page:find("SpeakEasy", 1, true))
  read("CONTRIBUTING.md")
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
