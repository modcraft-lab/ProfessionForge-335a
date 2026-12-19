// Loads the addon into a Lua VM with a small imitation of the 3.3.5a client (tools/test/client.lua).
// fengari is Lua 5.3; tools/check.mjs is what guarantees the Lua 5.1 syntax.
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const { lua, lauxlib, lualib, to_luastring } = createRequire(import.meta.url)('../vendor/fengari/node_modules/fengari');
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');

export function createVM(locale) {
  const L = lauxlib.luaL_newstate();
  lualib.luaL_openlibs(L);
  const check = (status) => { if (status) throw new Error(lua.lua_tojsstring(L, -1)); };
  // Runs a file as the client does: the chunk receives the addon name and the shared table.
  const run = (file) => {
    check(lauxlib.luaL_loadbuffer(L, fs.readFileSync(path.join(root, file)), null, to_luastring(`@${file}`)));
    lua.lua_pushstring(L, to_luastring('ProfessionForge'));
    lua.lua_getglobal(L, to_luastring('PF_UNDER_TEST'));
    check(lua.lua_pcall(L, 2, 0, 0));
  };
  const call = (name, arg) => {
    lua.lua_getglobal(L, to_luastring(name));
    lua.lua_pushstring(L, to_luastring(arg));
    check(lua.lua_pcall(L, 1, 1, 0));
    const result = lua.lua_tojsstring(L, -1);
    lua.lua_pop(L, 1);
    return result;
  };
  run('tools/test/client.lua');
  call('SetClientLocale', locale);
  for (const line of fs.readFileSync(path.join(root, 'ProfessionForge/ProfessionForge.toc'), 'utf8').split(/\r?\n/)) {
    if (line.trim() && !line.startsWith('#')) run(`ProfessionForge/${line.trim().replace(/\\/g, '/')}`);
  }
  return { run, call };
}
