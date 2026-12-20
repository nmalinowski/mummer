"use strict";
const fs = require("fs");
const path = require("path");
const os = require("os");
const { execFile } = require("child_process");
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require("fengari");

const root = path.resolve(__dirname, "..");
process.chdir(root);

function runFile(file) {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  lua.lua_pushcfunction(L, (L) => {
    const p = lua.lua_tojsstring(L, 1);
    let text;
    try { text = fs.readFileSync(path.resolve(root, p), "utf8"); } catch (e) { lua.lua_pushnil(L); return 1; }
    lua.lua_pushstring(L, to_luastring(text));
    return 1;
  });
  lua.lua_setglobal(L, to_luastring("READ_FILE"));
  lua.lua_pushcfunction(L, (L) => {
    const p = lua.lua_tojsstring(L, 1);
    let names = [];
    try { names = fs.readdirSync(path.resolve(root, p)); } catch (e) { /* empty */ }
    lua.lua_createtable(L, names.length, 0);
    names.forEach((n, i) => { lua.lua_pushstring(L, to_luastring(n)); lua.lua_rawseti(L, -2, i + 1); });
    return 1;
  });
  lua.lua_setglobal(L, to_luastring("LIST_DIR"));
  // READ_BINARY(path): the file's bytes as a Lua string, untouched (READ_FILE decodes UTF-8).
  lua.lua_pushcfunction(L, (L) => {
    const p = lua.lua_tojsstring(L, 1);
    let bytes;
    try { bytes = fs.readFileSync(path.resolve(root, p)); } catch (e) { lua.lua_pushnil(L); return 1; }
    lua.lua_pushlstring(L, Uint8Array.from(bytes), bytes.length);
    return 1;
  });
  lua.lua_setglobal(L, to_luastring("READ_BINARY"));

  const load = (name, src) => {
    const buf = to_luastring(src);
    if (lauxlib.luaL_loadbuffer(L, buf, buf.length, to_luastring("@" + name)) !== 0 ||
        lua.lua_pcall(L, 0, 0, 0) !== 0) {
      console.log(to_jsstring(lua.lua_tostring(L, -1)));
      return false;
    }
    return true;
  };
  if (!load("tests/harness.lua", fs.readFileSync(path.join(__dirname, "harness.lua"), "utf8"))) return false;
  if (!load(file, fs.readFileSync(path.resolve(root, file), "utf8"))) return false;
  lua.lua_getglobal(L, to_luastring("__finish"));
  if (lua.lua_pcall(L, 0, 1, 0) !== 0) { console.log(to_jsstring(lua.lua_tostring(L, -1))); return false; }
  return lua.lua_toboolean(L, -1);
}

const arg = process.argv[2];
const files = arg
  ? [arg.replace(/\\/g, "/")]
  : fs.readdirSync(__dirname).filter((f) => f.endsWith("_test.lua")).sort().map((f) => "tests/" + f);

// One file: run it here. Every file: run them side by side, one child process each (each file
// already has its own Lua state), as many at once as there are CPUs (MUMMER_TEST_JOBS overrides;
// 1 runs them one after another in this process). Output comes in file order, whole per file.
const jobs = Math.max(1, Number(process.env.MUMMER_TEST_JOBS) || Math.min(os.cpus().length, 8));

if (files.length === 1 || jobs === 1) {
  let ok = true;
  for (const f of files) {
    if (files.length > 1) console.log("== " + f);
    if (!runFile(f)) ok = false;
  }
  process.exit(ok ? 0 : 1);
} else {
  const results = new Array(files.length);
  let next = 0, running = 0, done = 0, printed = 0;
  const flush = () => {
    while (printed < files.length && results[printed]) {
      const r = results[printed];
      process.stdout.write("== " + files[printed] + "\n" + r.out);
      printed++;
    }
  };
  const start = () => {
    while (running < jobs && next < files.length) {
      const i = next++;
      running++;
      const child = execFile(process.execPath, [__filename, files[i]],
        { cwd: root, maxBuffer: 64 * 1024 * 1024 }, (err, stdout, stderr) => {
          results[i] = { ok: !err, out: stdout + (stderr || "") + (err && !stdout.includes("FAILED") ? "process failed: " + err.message + "\n" : "") };
          running--; done++;
          flush();
          if (done === files.length) process.exit(results.every((r) => r.ok) ? 0 : 1);
          start();
        });
      child.stdin && child.stdin.end();
    }
  };
  start();
}
