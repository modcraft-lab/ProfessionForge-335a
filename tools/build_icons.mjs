// Draws the icons of the reagent places and of the levelling route into Media/: node tools/build_icons.mjs
// Own art: filled shapes on a 20 x 20 field, smoothed, colored later by the addon.
import fs from 'node:fs';

const SIZE = 32, STEPS = 8;
const box = (x1, y1, x2, y2) => (x, y) => x >= x1 && x <= x2 && y >= y1 && y <= y2;
const disc = (cx, cy, r) => (x, y) => (x - cx) ** 2 + (y - cy) ** 2 <= r * r;
const any = (...shapes) => (x, y) => shapes.some((s) => s(x, y));
const minus = (shape, ...holes) => (x, y) => shape(x, y) && !holes.some((s) => s(x, y));
// The triangle a, b, c.
const triangle = (ax, ay, bx, by, cx, cy) => (x, y) => {
  const s = (px, py, qx, qy, rx, ry) => (px - rx) * (qy - ry) - (qx - rx) * (py - ry);
  const d1 = s(x, y, ax, ay, bx, by), d2 = s(x, y, bx, by, cx, cy), d3 = s(x, y, cx, cy, ax, ay);
  return !((d1 < 0 || d2 < 0 || d3 < 0) && (d1 > 0 || d2 > 0 || d3 > 0));
};
const turned = (shape) => (x, y) => shape((x - 10 + (y - 10)) * Math.SQRT1_2 + 10, (y - 10 - (x - 10)) * Math.SQRT1_2 + 10);

const ICONS = {
  Bags: any((x, y) => y >= 7.5 && y <= 19 && Math.abs(x - 10) <= 5.5 + (y - 7.5) * 0.28, minus(disc(10, 6.5, 5), disc(10, 6.5, 2.8), box(0, 7.5, 20, 20))),
  Bank: minus(any(box(1, 9, 19, 18), minus(any(disc(6, 8, 5), disc(14, 8, 5), box(6, 3, 14, 9)), box(0, 9, 20, 20))), box(1, 9.2, 8, 10.8), box(12, 9.2, 19, 10.8), box(9.2, 9.6, 10.8, 13)),
  Others: any(disc(10, 5.8, 4.4), minus(any(disc(10, 19, 8.5)), box(0, 19, 20, 20), disc(10, 5.8, 5.8))),
  // Two people silhouettes side-by-side: synced characters on another account.
  Account: any(
    minus(
      any(disc(14.0, 6.2, 3.2), minus(disc(14.0, 18.6, 6.2), box(0, 18.6, 20, 20), disc(14.0, 6.2, 4.3))),
      disc(6.8, 6.4, 4.7), disc(6.8, 19.0, 7.6)
    ),
    disc(6.8, 6.4, 3.6),
    minus(disc(6.8, 19.0, 6.6), box(0, 19.0, 20, 20), disc(6.8, 6.4, 4.7))
  ),
  Vendor: any(minus(disc(10, 10, 9.2), disc(10, 10, 7.4)), minus(disc(10, 10, 5.8), box(9.1, 6, 10.9, 14))),
  Craft: turned(any(box(3, 1.5, 17, 7.5), box(8.4, 7.5, 11.6, 20))),
  // A node of the levelling route for a rank: a square on its corner.
  Diamond: turned(box(3.2, 3.2, 16.8, 16.8)),
  // An open book: the recipe must be learned first.
  Learn: minus(any(box(1, 4, 9.2, 16.5), box(10.8, 4, 19, 16.5)),
    box(2.8, 7, 7.6, 8), box(2.8, 10, 7.6, 11), box(2.8, 13, 7.6, 14), box(12.4, 7, 17.2, 8), box(12.4, 10, 17.2, 11)),
  // Two arrows in a circle: keep some for later steps.
  Keep: any(minus(disc(10, 10, 8), disc(10, 10, 5.6), box(10, 0, 20, 7.5), box(0, 12.5, 10, 20)),
    triangle(9, 0.6, 9, 7.8, 14.5, 4.2), triangle(11, 12.2, 11, 19.4, 5.5, 15.8)),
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
