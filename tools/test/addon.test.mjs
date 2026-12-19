// Runs tools/test/addon.lua, the tests of the addon, on both client languages: node --test tools/test/addon.test.mjs
import test from 'node:test';
import { createVM } from '../lib/wow_vm.mjs';

for (const locale of ['enUS', 'ruRU']) {
  const vm = createVM(locale);
  vm.run('tools/test/addon.lua');
  for (const name of vm.call('ListTests', '').split('\n')) test(`${locale}: ${name}`, () => { vm.call('RunTest', name); });
}
