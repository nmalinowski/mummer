local TOKENS = {
  colors = { "bg", "page", "side", "title", "titleInk", "ink", "muted", "accent", "line", "stripe", "sel", "selInk",
             "chip", "chipInk", "btn", "btnInk", "btnPlain", "btnPlainInk", "danger", "ok", "shadow",
             "toggleOff", "segBg", "cardBg", "badgeBg" },
  fonts = { "head", "body", "small" },
  textures = { "bg", "page", "side", "title", "button", "edge" },
  metrics = { "pad", "gap", "row", "edge", "titleBar",
              "toggleW", "toggleH", "segH", "cardW", "cardH", "cardStage" },
}

local function loaded(db)
  local ns = fresh()
  ns.Store.load(db or {}, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  return ns, ns.Theme, ns.UI
end

local function changes(ns)
  local seen = {}
  ns.Bus.on("theme.changed", function(name) seen[#seen + 1] = name end)
  return seen
end

test("the three themes are listed in order with their labels", function()
  local _, Theme = loaded()
  local list = Theme.list()
  eq(#list, 3)
  eq(list[1].name, "storybook"); eq(list[1].label, "Storybook")
  eq(list[2].name, "modern"); eq(list[2].label, "Modern Dark")
  eq(list[3].name, "blizzard"); eq(list[3].label, "Blizzard")
end)

test("every theme defines every token", function()
  local _, Theme = loaded()
  for _, entry in ipairs(Theme.list()) do
    local def = Theme.get(entry.name)
    local function where(kind, key) return entry.name .. " " .. kind .. "." .. key end
    for _, key in ipairs(TOKENS.colors) do
      local c = def.colors[key]
      truthy(type(c) == "table", where("colors", key)); eq(#c, 4, where("colors", key))
      for i = 1, 4 do truthy(type(c[i]) == "number" and c[i] >= 0 and c[i] <= 1, where("colors", key) .. "[" .. i .. "]") end
    end
    for _, key in ipairs(TOKENS.fonts) do
      local f = def.fonts[key]
      truthy(type(f) == "table", where("fonts", key))
      truthy(type(f[1]) == "string" and f[1]:find("^Fonts\\"), where("fonts", key) .. " file")
      truthy(type(f[2]) == "number" and f[2] >= 8, where("fonts", key) .. " size")
      truthy(type(f[3]) == "string", where("fonts", key) .. " flags")
    end
    for _, key in ipairs(TOKENS.textures) do
      local t = def.textures[key]
      truthy(t == false or (type(t) == "string" and t ~= ""), where("textures", key))
    end
    for _, key in ipairs(TOKENS.metrics) do
      truthy(type(def.metrics[key]) == "number" and def.metrics[key] > 0, where("metrics", key))
    end
    for kind, keys in pairs(TOKENS) do
      local n = 0
      for _ in pairs(def[kind]) do n = n + 1 end
      eq(n, #keys, entry.name .. " has no " .. kind .. " token outside the contract")
    end
  end
end)

test("the themes carry the values they were designed with", function()
  local _, Theme = loaded()
  local s, m, b = Theme.get("storybook"), Theme.get("modern"), Theme.get("blizzard")
  eq(s.colors.title[1], 0.29); eq(s.colors.btn, s.colors.accent); eq(s.colors.btnInk, s.colors.selInk)
  eq(s.fonts.head[1], "Fonts\\MORPHEUS.TTF"); eq(s.fonts.head[2], 18); eq(s.fonts.small[2], 10); eq(s.metrics.edge, 3)
  eq(s.textures.bg, "Interface\\AddOns\\Mummer\\Media\\parchment"); eq(s.textures.page, s.textures.bg)
  eq(m.colors.accent[2], 0.82); eq(m.colors.title, m.colors.side); eq(m.fonts.body[1], "Fonts\\ARIALN.TTF"); eq(m.metrics.edge, 1)
  for _, key in ipairs(TOKENS.textures) do eq(m.textures[key], false, "modern " .. key) end
  eq(b.colors.titleInk[2], 0.82); eq(b.textures.bg, "Interface\\DialogFrame\\UI-DialogBox-Background")
  eq(b.fonts.head[2], 16); eq(b.metrics.edge, 2)
end)

test("a theme with a missing or bad token is not registered", function()
  local _, Theme = loaded()
  local def = Theme.copy("modern")
  def.colors.ink = nil
  eq(Theme.register("broken", def), false)
  def = Theme.copy("modern"); def.colors.ink = { 1, 2, 3, 4 }
  eq(Theme.register("broken", def), false)
  def = Theme.copy("modern"); def.fonts.head = { "Fonts\\ARIALN.TTF" }
  eq(Theme.register("broken", def), false)
  def = Theme.copy("modern"); def.metrics.pad = "wide"
  eq(Theme.register("broken", def), false)
  eq(Theme.register("auto", Theme.copy("modern")), false, "auto is not a theme's name")
  eq(Theme.register(5, Theme.copy("modern")), false)
  eq(Theme.register("broken", "x"), false)
  eq(#Theme.list(), 3); eq(Theme.use("broken"), false)
  def = Theme.copy("modern"); def.colors.accent[1] = 0.9
  eq(Theme.register("mine", def), true); eq(#Theme.list(), 4)
  eq(Theme.get("modern").colors.accent[1], 0.31, "a copy is the caller's own")
end)

test("auto is the default and resolves to storybook without EllesmereUI", function()
  local ns, Theme = loaded()
  eq(ns.Store.settings().theme, "auto"); eq(Theme.setting(), "auto"); eq(Theme.current(), "storybook")
  local r, g, b, a = Theme.color("title")
  eq(r, 0.29); eq(g, 0.13); eq(b, 0.08); eq(a, 1)
end)

test("auto resolves to ellesmere once that theme is registered", function()
  local _, Theme = loaded()
  eq(Theme.register("ellesmere", Theme.copy("modern")), true)
  eq(Theme.current(), "ellesmere")
  eq(Theme.use("storybook"), true); eq(Theme.current(), "storybook")
end)

test("the lookups work before the saved data has loaded", function()
  local ns = fresh()
  eq(ns.Theme.current(), "storybook"); eq(ns.Theme.setting(), "auto")
  eq(select("#", ns.Theme.color("ink")), 4)
  eq(ns.Theme.use("modern"), true); eq(ns.Theme.current(), "modern")
  ns.Store.load({ settings = { theme = "blizzard" } }, {}, "Aria-Realm")
  local seen = changes(ns)
  ns.Bus.emit("addon.loaded")
  eq(ns.Theme.current(), "blizzard", "the saved choice wins once it is there"); eq(#seen, 1); eq(seen[1], "blizzard")
end)

test("use stores the setting and emits once", function()
  local ns, Theme = loaded()
  local seen = changes(ns)
  eq(Theme.use("modern"), true)
  eq(ns.Store.settings().theme, "modern"); eq(Theme.current(), "modern"); eq(Theme.setting(), "modern")
  eq(#seen, 1); eq(seen[1], "modern")
  eq(Theme.use("auto"), true); eq(ns.Store.settings().theme, "auto"); eq(Theme.current(), "storybook")
  eq(#seen, 2); eq(seen[2], "storybook", "the event names the theme now drawn")
end)

test("use of an unknown theme is refused and changes nothing", function()
  local ns, Theme = loaded()
  Theme.use("modern")
  local seen = changes(ns)
  for _, bad in ipairs({ "nope", "ellesmere", "", 5, false }) do eq(Theme.use(bad), false, tostring(bad)) end
  eq(Theme.use(nil), false)
  eq(ns.Store.settings().theme, "modern"); eq(Theme.current(), "modern"); eq(#seen, 0)
end)

test("a saved theme that is not registered on this client draws as auto and stays saved", function()
  local ns, Theme = loaded({ settings = { theme = "ellesmere" } })
  eq(Theme.current(), "storybook"); eq(ns.Store.settings().theme, "ellesmere")
end)

test("token lookups follow the theme, and an unknown key gives a safe value", function()
  local _, Theme = loaded()
  Theme.use("modern")
  local file, size, flags = Theme.font("head")
  eq(file, "Fonts\\ARIALN.TTF"); eq(size, 16); eq(flags, "")
  eq(Theme.tex("bg"), false); eq(Theme.metric("edge"), 1); eq(Theme.metric("pad"), 12)
  eq(Theme.texTint("bg"), false, "no texture, nothing to tint")
  Theme.use("storybook")
  eq(select("#", Theme.tex("page")), 1, "the path and nothing else")
  eq(Theme.tex("page"), "Interface\\AddOns\\Mummer\\Media\\parchment"); eq(Theme.texTint("page"), true)
  Theme.use("blizzard")
  eq(select("#", Theme.tex("bg")), 1)
  eq(Theme.tex("bg"), "Interface\\DialogFrame\\UI-DialogBox-Background")
  eq(Theme.texTint("bg"), false, "the game's own art keeps its colors")
  eq(Theme.texTint("nope"), false); eq(select("#", Theme.tex("nope")), 1)
  local r, g, b, a = Theme.color("nope"); eq(r, 1); eq(g, 0); eq(b, 1); eq(a, 1)
  eq(Theme.tex("nope"), false); eq(Theme.metric("nope"), 0)
  eq((Theme.font("nope")), (Theme.font("body")))
end)

test("Schema repairs a bad settings.theme to auto and keeps the known ones", function()
  local ns = fresh()
  for _, name in ipairs({ "auto", "storybook", "modern", "blizzard", "ellesmere" }) do
    local db, _, notes = ns.Schema.repair({ settings = { theme = name } })
    eq(db.settings.theme, name); eq(#notes, 0)
  end
  for _, bad in ipairs({ "nope", "", 5, true, {} }) do
    local db, _, notes = ns.Schema.repair({ settings = { theme = bad } })
    eq(db.settings.theme, "auto", tostring(bad)); eq(#notes, 1)
  end
  eq(ns.Schema.repair(nil).settings.theme, "auto")
end)

test("Schema fills and clamps settings.window", function()
  local ns = fresh()
  local db, _, notes = ns.Schema.repair(nil)
  local w = db.settings.window
  eq(w.w, 820); eq(w.h, 520); eq(w.scale, 1); eq(w.x, nil); eq(w.y, nil); eq(#notes, 0)
  db = ns.Schema.repair({ settings = { window = { x = 10, y = -20, w = 100, h = 5000, scale = 9 } } })
  w = db.settings.window
  eq(w.x, 10); eq(w.y, -20); eq(w.w, 720); eq(w.h, 1000); eq(w.scale, 1.5)
  db = ns.Schema.repair({ settings = { window = { w = 5000, h = 1, scale = 0.1 } } })
  w = db.settings.window
  eq(w.w, 1400); eq(w.h, 460); eq(w.scale, 0.6)
  db = ns.Schema.repair({ settings = { window = { x = "left", y = 1 / 0, w = "wide", h = 0 / 0, scale = {} } } })
  w = db.settings.window
  eq(w.x, nil); eq(w.y, nil); eq(w.w, 820); eq(w.h, 520); eq(w.scale, 1)
  db = ns.Schema.repair({ settings = { window = { x = 5 } } })
  eq(db.settings.window.x, nil, "half a position is no position"); eq(db.settings.window.y, nil)
  for _, bad in ipairs({ 5, "x", true }) do
    db, _, notes = ns.Schema.repair({ settings = { window = bad } })
    eq(db.settings.window.w, 820); eq(#notes, 1)
  end
  db, _, notes = ns.Schema.repair({ settings = { window = { x = 1, y = 2, w = 900, h = 600, scale = 1.2, junk = 1 } } })
  eq(#notes, 0); eq(db.settings.window.w, 900); eq(db.settings.window.junk, nil)
end)

test("UI.restyle runs the function now and again on every theme change", function()
  local _, Theme, UI = loaded()
  local runs = {}
  UI.restyle(function() runs[#runs + 1] = Theme.current() end)
  eq(#runs, 1); eq(runs[1], "storybook")
  Theme.use("modern"); eq(#runs, 2); eq(runs[2], "modern")
  Theme.use("blizzard"); eq(#runs, 3)
end)

test("a restyle function that throws does not stop the others, now or later", function()
  local _, Theme, UI = loaded()
  local before, after = 0, 0
  UI.restyle(function() before = before + 1 end)
  eq(pcall(UI.restyle, function() error("bad paint") end), true)
  UI.restyle(function() after = after + 1 end)
  eq(before, 1); eq(after, 1); eq(#printed(), 1, "the error is reported, not thrown")
  Theme.use("modern")
  eq(before, 2); eq(after, 2)
end)

test("UI.repaint runs every restyle function again without a theme change", function()
  local ns, _, UI = loaded()
  local seen = changes(ns)
  local runs = 0
  UI.restyle(function() runs = runs + 1 end)
  UI.repaint(); eq(runs, 2); eq(#seen, 0, "no theme.changed is emitted")
  MOCK.physicalHeight = 1536
  local f = CreateFrame("Frame", nil, UIParent); f:SetSize(200, 100); f:SetPoint("BOTTOMLEFT", 50, 50)
  local border = UI.border(f, "line", "page")
  eq(select(4, rect(border.top)), 3)
  f:SetScale(0.7)   -- the edge no longer lies on whole pixels until someone repaints
  UI.repaint()
  local pixel = 768 / 1536
  local thick = select(4, rect(border.top))
  eq(math.abs(thick / pixel - math.floor(thick / pixel + 0.5)) < 0.0001, true, "whole pixels at the new scale")
end)

test("a textured background is tiled by wrap mode, and by the tile setters where they exist", function()
  local _, Theme, UI = loaded()
  local f = CreateFrame("Frame", nil, UIParent); f:SetSize(200, 100); f:SetPoint("CENTER")
  local bg = UI.border(f, nil, "page", "page").bg
  eq(bg:GetTexture(), "Interface\\AddOns\\Mummer\\Media\\parchment")
  eq(bg.wrapH, "REPEAT"); eq(bg.wrapV, "REPEAT"); eq(bg.horizTile, true); eq(bg.vertTile, true)
  Theme.use("modern")
  eq(bg.horizTile, false, "a flat fill does not tile"); eq(bg:GetTexture(), nil)
end)

test("UI.border draws a background and four edges inside the frame and recolors them with the theme", function()
  local _, Theme, UI = loaded()
  local f = CreateFrame("Frame", nil, UIParent); f:SetSize(200, 100); f:SetPoint("BOTTOMLEFT", 50, 50)
  local border = UI.border(f, "line", "page", "page")
  local function rectOf(t) return string.format("%g,%g,%g,%g", rect(t)) end
  eq(rectOf(border.bg), "50,50,200,100")
  eq(rectOf(border.top), "50,147,200,3"); eq(rectOf(border.bottom), "50,50,200,3")
  eq(rectOf(border.left), "50,53,3,94"); eq(rectOf(border.right), "247,53,3,94")
  eq(overlap(border.top, border.left), false); eq(overlap(border.bottom, border.right), false)
  eq(border.bg:GetTexture(), "Interface\\AddOns\\Mummer\\Media\\parchment")
  local r, g, b = border.bg:GetVertexColor(); eq(r, 0.95); eq(g, 0.91); eq(b, 0.81)
  eq(border.top.color[1], 0.72)
  eq(#descendants(f), 5)
  Theme.use("modern")
  eq(border.bg:GetTexture(), nil, "no texture file in the flat theme"); eq(border.bg.color[1], 0.06)
  eq(border.top.color[1], 0.20); eq(rectOf(border.top), "50,149,200,1"); eq(rectOf(border.left), "50,51,1,98")
  Theme.use("blizzard")
  local bg = UI.border(f, nil, "bg", "bg").bg
  eq(bg:GetTexture(), "Interface\\DialogFrame\\UI-DialogBox-Background")
  eq((bg:GetVertexColor()), 1, "untinted")
  local plain = UI.border(f, "line")
  eq(plain.bg, nil); truthy(plain.top)
  border:setColors("accent", "sel")
  eq(border.top.color[1], 1); eq(border.bg.color[1], 0.42)
end)

test("UI.px snaps to whole screen pixels", function()
  local _, _, UI = loaded()
  eq(UI.px(1), 1); eq(UI.px(2.4), 2); eq(UI.px(0), 0)
  MOCK.physicalHeight = 1536   -- two physical pixels to each UI unit
  eq(UI.px(1), 1); eq(UI.px(1.3), 1.5); eq(UI.px(0.1), 0.5, "never thinner than one pixel")
  eq(UI.px(-1.3), -1.5)
  local f = CreateFrame("Frame", nil, UIParent); f:SetScale(2)
  eq(UI.px(1.3, f), 1.25, "in the units of the frame it is for")
  MOCK.missingApis = { GetPhysicalScreenSize = true }
  local _, _, UI2 = loaded()
  eq(UI2.px(1.3), 1.3, "a client that cannot say is left alone")
end)

test("UI.font sets a theme font and falls back to the client's own when the file fails", function()
  local _, Theme, UI = loaded()
  local fs = UIParent:CreateFontString()
  UI.font(fs, "head")
  local file, size = fs:GetFont(); eq(file, "Fonts\\MORPHEUS.TTF"); eq(size, 18)
  MOCK.badFonts = { ["Fonts\\MORPHEUS.TTF"] = true }
  MOCK.clientFont = "Fonts\\2002.TTF"   -- GameFontNormal's file; the locale and STANDARD_TEXT_FONT still say Latin
  local _, _, UI2 = loaded()
  eq(STANDARD_TEXT_FONT, "Fonts\\FRIZQT__.TTF")
  fs = UIParent:CreateFontString()
  UI2.font(fs, "head")
  file, size = fs:GetFont(); eq(file, "Fonts\\2002.TTF"); eq(size, 18, "the theme's size is kept")
  fs:SetText("ok"); eq(#printed(), 0)
end)

test("UI.font uses the game's own font on a non-Latin client, keeping the theme's size and flags", function()
  for _, locale in ipairs({ "koKR", "zhCN", "zhTW", "ruRU" }) do
    MOCK.locale = locale   -- the standard font left at the Latin one: the locale alone decides
    local _, Theme, UI = loaded()
    for _, name in ipairs({ "storybook", "modern", "blizzard" }) do
      Theme.use(name)
      for _, key in ipairs({ "head", "body", "small" }) do
        local fs = UIParent:CreateFontString()
        UI.font(fs, key)
        local file, size, flags = fs:GetFont()
        local _, wantSize, wantFlags = Theme.font(key)
        eq(file, STANDARD_TEXT_FONT, locale .. " " .. name .. " " .. key)
        eq(size, wantSize); eq(flags, wantFlags)
      end
    end
  end
end)

test("UI.font uses the game's own font whenever the standard font is not the Latin one", function()
  MOCK.standardFont = "Fonts\\2002.TTF"
  local _, _, UI = loaded()
  eq(GetLocale(), "enUS")
  local fs = UIParent:CreateFontString()
  UI.font(fs, "head")
  local file, size = fs:GetFont(); eq(file, "Fonts\\2002.TTF"); eq(size, 18)
  MOCK.standardFont = "fonts/frizqt__.ttf"   -- the same file, written another way
  local _, _, UI2 = loaded()
  fs = UIParent:CreateFontString(); UI2.font(fs, "head")
  eq((fs:GetFont()), "Fonts\\MORPHEUS.TTF", "the Latin font: the theme's file stands")
  MOCK.locale, MOCK.clientFont, MOCK.missingApis = "koKR", "Fonts\\K_Damage.TTF", { STANDARD_TEXT_FONT = true }
  local _, _, UI3 = loaded()
  fs = UIParent:CreateFontString(); UI3.font(fs, "body")
  eq((fs:GetFont()), "Fonts\\K_Damage.TTF", "no STANDARD_TEXT_FONT: GameFontNormal's file")
  eq(#printed(), 0)
end)

test("UI.fill paints a flat color with or without SetColorTexture", function()
  local _, _, UI = loaded()
  local t = UIParent:CreateTexture()
  UI.fill(t, 0.1, 0.2, 0.3, 0.4); eq(t.color[2], 0.2)
  MOCK.noColorTexture = true
  local _, _, UI2 = loaded()
  t = UIParent:CreateTexture()
  UI2.fill(t, 0.1, 0.2, 0.3, 0.4)
  eq(t:GetTexture(), "Interface\\AddOns\\Mummer\\Media\\white"); eq(select(2, t:GetVertexColor()), 0.2)
end)

test("the theme files load on all six clients", function()
  for _, flavor in ipairs({ "retail", "era", "tbc", "wrath", "mop", "forever" }) do
    MOCK.flavor = flavor
    local ns = fresh()
    eq(#ns.Theme.list(), 3, flavor); eq(#printed(), 0, flavor)
  end
end)

local function isPowerOfTwo(n) return n >= 1 and n <= 1024 and math.floor(n) == n and 2 ^ math.floor(math.log(n) / math.log(2) + 0.5) == n end

test("each TGA in Media has a valid 18-byte header, power-of-two sizes and all its pixels", function()
  local want = { ["parchment.tga"] = 256, ["ring.tga"] = 256, ["glow.tga"] = 256, ["white.tga"] = 8, ["logo.tga"] = 256, ["icon.tga"] = 64 }
  local found = {}
  for _, name in ipairs(LIST_DIR("Media")) do
    eq(name:match("%.tga$") ~= nil, true, name .. " is a TGA")
    local bytes = READ_BINARY("Media/" .. name)
    truthy(bytes and #bytes > 18, name .. " is readable")
    eq(bytes:byte(1), 0, name .. " id length"); eq(bytes:byte(2), 0, name .. " color map")
    eq(bytes:byte(3), 2, name .. " is uncompressed true color")
    local w = bytes:byte(13) + bytes:byte(14) * 256
    local h = bytes:byte(15) + bytes:byte(16) * 256
    truthy(isPowerOfTwo(w), name .. " width " .. w); truthy(isPowerOfTwo(h), name .. " height " .. h)
    eq(bytes:byte(17), 32, name .. " bits per pixel"); eq(bytes:byte(18) % 16, 8, name .. " alpha bits")
    eq(#bytes, 18 + w * h * 4, name .. " length")
    eq(w, h, name .. " is square")
    found[name] = w
  end
  for name, size in pairs(want) do eq(found[name], size, name) end
end)

test("the TOC names the icon and the package leaves the sources out", function()
  local toc = READ_FILE("Mummer.toc")
  truthy(toc:find("## IconTexture: Interface\\AddOns\\Mummer\\Media\\icon", 1, true))
  truthy(toc:find("## Interface: 120107, 11509, 50504, 38002, 20506, 16001", 1, true))
  local pkg = READ_FILE(".pkgmeta")
  truthy(pkg:find("\n  %- assets")); truthy(pkg:find("\n  %- tools"))
end)
