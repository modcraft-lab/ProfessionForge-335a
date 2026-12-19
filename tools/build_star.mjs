// Writes Media/Star.tga: the favourites star of DungeonJourney (our own art) reduced to 64 x 64.
//   node tools/build_star.mjs <path to FavouriteStar.tga>
import fs from 'node:fs';

const source = fs.readFileSync(process.argv[2]);
const size = source.readUInt16LE(12), to = 64, step = size / to;
if (source[2] !== 2 || source[16] !== 32 || source.readUInt16LE(14) !== size || !Number.isInteger(step)) throw new Error('Expected a square uncompressed 32-bit TGA');
const out = Buffer.alloc(18 + to * to * 4);
source.copy(out, 0, 0, 18);
out[0] = 0;
out.writeUInt16LE(to, 12);
out.writeUInt16LE(to, 14);
const at = 18 + source[0];
for (let y = 0; y < to; y++) {
  for (let x = 0; x < to; x++) {
    const sum = [0, 0, 0, 0];
    for (let j = 0; j < step; j++) {
      for (let i = 0; i < step; i++) {
        const p = at + ((y * step + j) * size + x * step + i) * 4, alpha = source[p + 3];
        for (let c = 0; c < 3; c++) sum[c] += source[p + c] * alpha;
        sum[3] += alpha;
      }
    }
    const p = 18 + (y * to + x) * 4;
    for (let c = 0; c < 3; c++) out[p + c] = sum[3] ? Math.round(sum[c] / sum[3]) : 0;
    out[p + 3] = Math.round(sum[3] / (step * step));
  }
}
fs.writeFileSync(new URL('../ProfessionForge/Media/Star.tga', import.meta.url), out);
