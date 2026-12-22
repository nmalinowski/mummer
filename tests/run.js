"use strict";
// Test runner: runs each tests/*_test.lua in its own Fengari Lua state, after tests/harness.lua.
//   node tests/run.js                        every test file, side by side
//   node tests/run.js tests/wheel_test.lua   one file
// Each file prints ALL PASSED or its failures; the exit code is 0 only when every file passed.
const fs = require("fs");
const path = require("path");
const os = require("os");
const { execFile } = require("child_process");
const { lua, lauxlib, lualib, to_luastring, to_jsstring } = require("fengari");

const root = path.resolve(__dirname, "..");
process.chdir(root);

function defineGlobalFunction(L, name, fn) {
  lua.lua_pushcfunction(L, fn);
  lua.lua_setglobal(L, to_luastring(name));
}

// The file access the tests get, with paths relative to the repository root. A missing file reads
// as nil, a missing directory as an empty list.
function defineFileAccess(L) {
  // READ_FILE(path): the file's text, decoded as UTF-8.
  defineGlobalFunction(L, "READ_FILE", (L) => {
    const relPath = lua.lua_tojsstring(L, 1);
    let text;
    try { text = fs.readFileSync(path.resolve(root, relPath), "utf8"); } catch (e) { lua.lua_pushnil(L); return 1; }
    lua.lua_pushstring(L, to_luastring(text));
    return 1;
  });
  // LIST_DIR(path): the names in a directory, as a Lua list.
  defineGlobalFunction(L, "LIST_DIR", (L) => {
    const relPath = lua.lua_tojsstring(L, 1);
    let names = [];
    try { names = fs.readdirSync(path.resolve(root, relPath)); } catch (e) { /* empty */ }
    lua.lua_createtable(L, names.length, 0);
    names.forEach((name, i) => { lua.lua_pushstring(L, to_luastring(name)); lua.lua_rawseti(L, -2, i + 1); });
    return 1;
  });
  // READ_BINARY(path): the file's bytes as a Lua string, untouched.
  defineGlobalFunction(L, "READ_BINARY", (L) => {
    const relPath = lua.lua_tojsstring(L, 1);
    let bytes;
    try { bytes = fs.readFileSync(path.resolve(root, relPath)); } catch (e) { lua.lua_pushnil(L); return 1; }
    lua.lua_pushlstring(L, Uint8Array.from(bytes), bytes.length);
    return 1;
  });
}

// Compiles and runs a chunk of Lua; on an error prints it and returns false.
function runChunk(L, chunkName, source) {
  const buf = to_luastring(source);
  if (lauxlib.luaL_loadbuffer(L, buf, buf.length, to_luastring("@" + chunkName)) !== 0 ||
      lua.lua_pcall(L, 0, 0, 0) !== 0) {
    console.log(to_jsstring(lua.lua_tostring(L, -1)));
    return false;
  }
  return true;
}

// Runs one test file in a fresh Lua state: the harness, the file's test() calls, then __finish,
// which runs the tests and prints the result. Returns whether every test passed.
function runFile(file) {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  // Fengari uses wall time for os.clock(), so parallel suites can exhaust each other's CPU budgets.
  lua.lua_getglobal(L, to_luastring("os"));
  lua.lua_pushcfunction(L, (L) => {
    const { user, system } = process.threadCpuUsage ? process.threadCpuUsage() : process.cpuUsage();
    lua.lua_pushnumber(L, (user + system) / 1e6);
    return 1;
  });
  lua.lua_setfield(L, -2, to_luastring("clock"));
  lua.lua_pop(L, 1);
  defineFileAccess(L);
  if (!runChunk(L, "tests/harness.lua", fs.readFileSync(path.join(__dirname, "harness.lua"), "utf8"))) return false;
  if (!runChunk(L, file, fs.readFileSync(path.resolve(root, file), "utf8"))) return false;
  lua.lua_getglobal(L, to_luastring("__finish"));
  if (lua.lua_pcall(L, 0, 1, 0) !== 0) { console.log(to_jsstring(lua.lua_tostring(L, -1))); return false; }
  return lua.lua_toboolean(L, -1);
}

function runHere(files) {
  let ok = true;
  for (const file of files) {
    if (files.length > 1) console.log("== " + file);
    if (!runFile(file)) ok = false;
  }
  process.exit(ok ? 0 : 1);
}

// Runs every file in a child process of its own, up to `jobs` at once, and prints each file's whole
// output in file order as soon as it and every file before it are done.
function runSideBySide(files, jobs) {
  const results = new Array(files.length);
  let nextToStart = 0, running = 0, finished = 0, printed = 0;
  const printFinishedInOrder = () => {
    while (printed < files.length && results[printed]) {
      process.stdout.write("== " + files[printed] + "\n" + results[printed].out);
      printed++;
    }
  };
  const startMore = () => {
    while (running < jobs && nextToStart < files.length) {
      const i = nextToStart++;
      running++;
      const child = execFile(process.execPath, [__filename, files[i]],
        { cwd: root, maxBuffer: 64 * 1024 * 1024 }, (err, stdout, stderr) => {
          // A child that failed without printing a test failure crashed: say so.
          const crash = err && !stdout.includes("FAILED") ? "process failed: " + err.message + "\n" : "";
          results[i] = { ok: !err, out: stdout + (stderr || "") + crash };
          running--; finished++;
          printFinishedInOrder();
          if (finished === files.length) process.exit(results.every((r) => r.ok) ? 0 : 1);
          startMore();
        });
      child.stdin && child.stdin.end();
    }
  };
  startMore();
}

const arg = process.argv[2];
const files = arg
  ? [arg.replace(/\\/g, "/")]
  : fs.readdirSync(__dirname).filter((f) => f.endsWith("_test.lua")).sort().map((f) => "tests/" + f);

// As many files at once as there are CPUs, at most 8; MUMMER_TEST_JOBS overrides, and 1 runs them
// one after another in this process. Each file already has its own Lua state either way.
const jobs = Math.max(1, Number(process.env.MUMMER_TEST_JOBS) || Math.min(os.cpus().length, 8));

if (files.length === 1 || jobs === 1) runHere(files);
else runSideBySide(files, jobs);
