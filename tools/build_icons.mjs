// Draws the white icons of the reagent places into Media/: node tools/build_icons.mjs
// Own art: filled shapes on a 20 x 20 field, smoothed, colored later by the addon.
import fs from 'node:fs';

const SIZE = 32, STEPS = 8;
const box = (x1, y1, x2, y2) => (x, y) => x >= x1 && x <= x2 && y >= y1 && y <= y2;
const disc = (cx, cy, r) => (x, y) => (x - cx) ** 2 + (y - cy) ** 2 <= r * r;
const any = (...shapes) => (x, y) => shapes.some((s) => s(x, y));
const minus = (shape, ...holes) => (x, y) => shape(x, y) && !holes.some((s) => s(x, y));
const turned = (shape) => (x, y) => shape((x - 10 + (y - 10)) * Math.SQRT1_2 + 10, (y - 10 - (x - 10)) * Math.SQRT1_2 + 10);

const ICONS = {
  Bags: any((x, y) => y >= 7.5 && y <= 19 && Math.abs(x - 10) <= 5.5 + (y - 7.5) * 0.28, minus(disc(10, 6.5, 5), disc(10, 6.5, 2.8), box(0, 7.5, 20, 20))),
  Bank: minus(any(box(1, 9, 19, 18), minus(any(disc(6, 8, 5), disc(14, 8, 5), box(6, 3, 14, 9)), box(0, 9, 20, 20))), box(1, 9.2, 8, 10.8), box(12, 9.2, 19, 10.8), box(9.2, 9.6, 10.8, 13)),
  Others: any(disc(10, 5.8, 4.4), minus(any(disc(10, 19, 8.5)), box(0, 19, 20, 20), disc(10, 5.8, 5.8))),
  Vendor: any(minus(disc(10, 10, 9.2), disc(10, 10, 7.4)), minus(disc(10, 10, 5.8), box(9.1, 6, 10.9, 14))),
  Craft: turned(any(box(3, 1.5, 17, 7.5), box(8.4, 7.5, 11.6, 20))),
};

for (const [name, inside] of Object.entries(ICONS)) {
  const out = Buffer.alloc(18 + SIZE * SIZE * 4, 255);
  out.fill(0, 0, 18);
  out[2] = 2;
  out.writeUInt16LE(SIZE, 12);
  out.writeUInt16LE(SIZE, 14);
  out[16] = 32;
  out[17] = 8; // 8 alpha bits, the first row is the bottom one
  for (let row = 0; row < SIZE; row++) {
    for (let column = 0; column < SIZE; column++) {
      let hits = 0;
      for (let j = 0; j < STEPS; j++) {
        for (let i = 0; i < STEPS; i++) {
          if (inside((column + (i + 0.5) / STEPS) * 20 / SIZE, (SIZE - 1 - row + (j + 0.5) / STEPS) * 20 / SIZE)) hits++;
        }
      }
      out[18 + (row * SIZE + column) * 4 + 3] = Math.round(hits / STEPS ** 2 * 255);
    }
  }
  fs.writeFileSync(new URL(`../ProfessionForge/Media/${name}.tga`, import.meta.url), out);
}
