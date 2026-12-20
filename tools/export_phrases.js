"use strict";
// Writes the English phrases of Locale/enUS.lua to a file in CurseForge's "TableAdditions" format
// (tools/export_phrases.lua does the work, run here with fengari). Usage:
//   node tools/export_phrases.js <output file>
const fs = require("fs");
const path = require("path");
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require("fengari");

const root = path.resolve(__dirname, "..");
const outputPath = process.argv[2];
if (!outputPath) { console.error("usage: node tools/export_phrases.js <output file>"); process.exit(2); }

const L = lauxlib.luaL_newstate();
lualib.luaL_openlibs(L);
lua.lua_pushstring(L, to_luastring(fs.readFileSync(path.join(root, "Locale/enUS.lua"), "utf8")));
lua.lua_setglobal(L, to_luastring("EXPORT_SOURCE"));
const script = fs.readFileSync(path.join(__dirname, "export_phrases.lua"), "utf8");
if (lauxlib.luaL_loadbuffer(L, to_luastring(script), null, to_luastring("=export_phrases.lua")) !== lua.LUA_OK
    || lua.lua_pcall(L, 0, 1, 0) !== lua.LUA_OK) {
  console.error(to_jsstring(lua.lua_tostring(L, -1)));
  process.exit(1);
}
const text = to_jsstring(lua.lua_tostring(L, -1));
fs.writeFileSync(outputPath, text, "utf8");
console.log(`${text.split("\n").length - 1} phrases written to ${outputPath}`);
