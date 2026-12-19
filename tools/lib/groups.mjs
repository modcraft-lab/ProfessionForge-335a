// Sorts recipes into groups: gear by material and slot, other items by their kind, enchants by the slot they go to.
const SLOTS = { 1: 'HEAD', 2: 'NECK', 3: 'SHOULDER', 4: 'BODY', 5: 'CHEST', 6: 'WAIST', 7: 'LEGS', 8: 'FEET', 9: 'WRIST', 10: 'HAND', 11: 'FINGER',
  12: 'TRINKET', 16: 'CLOAK', 23: 'HOLDABLE' };
const ROBE = 20, CHEST = 5;
const WEAPON = 2, ARMOR = 4, SHIELD = 6, OTHER = '0/8';
const ONE_HANDED = [0, 4, 7, 13, 15].reduce((mask, bit) => mask | (1 << bit), 0); // axe, mace, sword, fist weapon, dagger

// Returns { key, name(words) }. The key is stable between builds and gives the order of the groups.
export function groupOf(recipe, item) {
  if (recipe.enchant) {
    const { class: cls, subclasses, slots } = recipe.equip;
    const base = 900000;
    if (cls === WEAPON) {
      return subclasses & ONE_HANDED ? { key: base + 50, name: (w) => w.weapon } : { key: base + 51, name: (w) => w.slot['2HWEAPON'] };
    }
    if (!slots) return { key: base + 52, name: (w) => w.subclass[`${ARMOR}/${SHIELD}`] };
    const slot = 31 - Math.clz32(slots & -slots); // lowest bit
    return { key: base + slot, name: (w) => w.slot[SLOTS[slot]] };
  }
  if (!item) return { key: 999999, name: (w) => w.subclass[OTHER] };
  const key = item.class * 10000 + item.subclass * 100, kind = `${item.class}/${item.subclass}`;
  const slot = item.InventoryType === ROBE ? CHEST : item.InventoryType;
  if (item.class !== ARMOR || !SLOTS[slot]) return { key, name: (w) => w.subclass[kind] };
  return { key: key + slot, name: (w) => (item.subclass ? `${w.subclass[kind]}: ${w.slot[SLOTS[slot]].toLowerCase()}` : w.slot[SLOTS[slot]]) };
}
