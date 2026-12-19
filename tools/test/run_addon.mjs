// Runs tools/test/addon.lua, the tests of the addon, on one client language.
// Each language is its own *.test.mjs file, so node runs them at the same time.
import test from 'node:test';
import { createVM } from '../lib/wow_vm.mjs';

export function runAddonTests(locale) {
  const vm = createVM(locale);
  vm.run('tools/test/addon.lua');
  for (const name of vm.call('ListTests', '').split('\n')) test(`${locale}: ${name}`, () => { vm.call('RunTest', name); });
}
