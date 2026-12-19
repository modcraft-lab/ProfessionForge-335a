// Read-only survey of the client tables behind the recipe database. Prints the baseline recorded in docs/DATA.md.
import { openLocale } from './lib/client.mjs';
import { Dbc } from './lib/dbc.mjs';

const PROFESSIONS = { 171: 'Alchemy', 164: 'Blacksmithing', 333: 'Enchanting', 202: 'Engineering', 773: 'Inscription', 755: 'Jewelcrafting',
  165: 'Leatherworking', 197: 'Tailoring', 186: 'Mining', 185: 'Cooking', 129: 'First Aid' };
const CREATE = new Set([24, 157]), ENCHANT = new Set([53, 54]);
const SPELL = { effect: 71, reagent: 52, reagentCount: 60, product: 107, nameEn: 136, nameRu: 144 };

const en = openLocale('enUS'), ru = openLocale('ruRU');
const table = (c, n) => new Dbc(c.read(`DBFilesClient\\${n}.dbc`));
const spell = table(en, 'Spell'), spellRu = table(ru, 'Spell'), ability = table(en, 'SkillLineAbility');
const row = spell.index(), rowRu = spellRu.index();

const total = { recipes: 0, create: 0, enchant: 0, noRussian: 0, noThresholds: 0 };
const per = {}, products = new Set(), reagents = new Set(), seen = new Set();
for (let i = 0; i < ability.rows; i++) {
  const prof = PROFESSIONS[ability.uint(i, 1)];
  const id = ability.uint(i, 2), s = row.get(id);
  if (!prof || s === undefined || seen.has(id)) continue;
  const used = [...Array(8).keys()].map((k) => spell.int(s, SPELL.reagent + k)).filter((x) => x > 0);
  const effects = [0, 1, 2].map((k) => spell.uint(s, SPELL.effect + k));
  const create = effects.some((e) => CREATE.has(e)), enchant = effects.some((e) => ENCHANT.has(e));
  if (!used.length || !(create || enchant)) continue;
  seen.add(id);
  total.recipes++; total[create ? 'create' : 'enchant']++;
  per[prof] = (per[prof] ?? 0) + 1;
  used.forEach((x) => reagents.add(x));
  effects.forEach((e, k) => { if (CREATE.has(e)) products.add(spell.uint(s, SPELL.product + k)); });
  if (!ability.uint(i, 10)) total.noThresholds++;
  const r = rowRu.get(id);
  if (r === undefined || !spellRu.string(r, SPELL.nameRu)) total.noRussian++;
}
en.close(); ru.close();
console.log(per);
console.log({ ...total, products: products.size, reagents: reagents.size });
