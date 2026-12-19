// Prints the recipe counts recorded in docs/DATA.md.
import { readRecipes } from './lib/recipes.mjs';

const { recipes, rejected, names } = readRecipes();
const per = {};
for (const r of recipes) { const n = names.professions.enUS[r.profession]; per[n] = (per[n] ?? 0) + 1; }
console.log(per);
console.log({ recipes: recipes.length, enchants: recipes.filter((r) => r.enchant).length, rejected });
