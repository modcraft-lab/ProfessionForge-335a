// Turns a world position into a zone and map coordinates, using the client's terrain and zone maps.
import { openLocale, openWorld } from './client.mjs';
import { Dbc } from './dbc.mjs';

const TILE = 1600 / 3, CHUNK = TILE / 16;
const CAPITAL = 0x100; // AreaTable flag
const INDOORS = 25;    // yards between a spawn and the ground

export function openPlaces() {
  const client = openLocale('enUS'), world = openWorld();
  const dbc = (name) => new Dbc(client.read(`DBFilesClient\\${name}.dbc`));
  const maps = dbc('Map'), mapRow = maps.index(), areas = dbc('AreaTable'), areaRow = areas.index();
  const zoneMaps = dbc('WorldMapArea'), frames = new Map(), mapFiles = new Map();
  const floors = dbc('DungeonMap'), floorRow = floors.index();
  const f32 = (table, row, field) => table.buf.readFloatLE(20 + row * table.rowSize + field * 4);
  for (let i = 0; i < zoneMaps.rows; i++) {
    const area = zoneMaps.uint(i, 2);
    if (!area) continue;
    const mapFile = zoneMaps.string(i, 3);
    if (mapFile && !mapFiles.has(mapFile)) mapFiles.set(mapFile, area);
    const frame = { map: zoneMaps.uint(i, 1), left: f32(zoneMaps, i, 4), right: f32(zoneMaps, i, 5), top: f32(zoneMaps, i, 6), bottom: f32(zoneMaps, i, 7) };
    // A zone with floors (Dalaran) has no bounds of its own, only a link to its main floor.
    const k = frame.left === frame.right ? floorRow.get(zoneMaps.uint(i, 9)) : undefined;
    if (k !== undefined) Object.assign(frame, { right: f32(floors, k, 3), left: f32(floors, k, 4), bottom: f32(floors, k, 5), top: f32(floors, k, 6) });
    frames.set(area, frame);
  }

  const tiles = new Map();
  const cities = [...frames.keys()].filter((id) => areaRow.has(id) && areas.uint(areaRow.get(id), 4) & CAPITAL);

  // The 16x16 chunks of one terrain tile: area ID and ground height in the middle.
  function tile(map, x, y) {
    const name = maps.string(mapRow.get(map), 1), key = `World\\Maps\\${name}\\${name}_${x}_${y}.adt`;
    if (!tiles.has(key)) {
      const data = world.read(key), chunks = data && [];
      // The first chunk of the file (MHDR) points to the list of terrain chunks (MCIN).
      const index = data && 20 + data.readUInt32LE(20 + 4);
      for (let i = 0; data && i < 256; i++) {
        const chunk = data.readUInt32LE(index + 8 + i * 16), header = chunk + 8;
        const heights = chunk + data.readUInt32LE(header + 20) + 8;
        // Heights are 9 outer and 8 inner points in turn; number 72 is the middle one.
        chunks.push({ area: data.readUInt32LE(header + 52), ground: data.readFloatLE(header + 112) + data.readFloatLE(heights + 72 * 4) });
      }
      tiles.set(key, chunks);
    }
    return tiles.get(key);
  }

  function chunkAt(map, x, y) {
    const col = (32 * TILE - y) / CHUNK, row = (32 * TILE - x) / CHUNK;
    const chunks = tile(map, Math.floor(col / 16), Math.floor(row / 16));
    return chunks ? chunks[(Math.floor(row) % 16) * 16 + (Math.floor(col) % 16)] : null;
  }

  const within = (frame, map, x, y) => frame && frame.map === map && y <= frame.left && y >= frame.right && x <= frame.top && x >= frame.bottom;
  const at = (frame, v, a, b) => Math.round(((frame[a] - v) / (frame[a] - frame[b])) * 1000) / 10;

  return {
    areas, areaRow, maps, mapRow, frames, mapFiles,
    // 0: continents, 1: dungeon, 2: raid, 3: battleground, 4: arena.
    mapType: (map) => maps.uint(mapRow.get(map), 2),
    // Indoor cities are not marked in the terrain: there a spawn is far below or above the ground.
    zoneAt(map, x, y, z) {
      const chunk = chunkAt(map, x, y);
      let area = chunk ? chunk.area : 0;
      if (chunk && Math.abs(z - chunk.ground) > INDOORS) area = cities.find((id) => within(frames.get(id), map, x, y)) ?? area;
      while (area && areaRow.has(area) && !within(frames.get(area), map, x, y)) area = areas.uint(areaRow.get(area), 2);
      const frame = frames.get(area);
      return frame ? { zone: area, x: at(frame, y, 'left', 'right'), y: at(frame, x, 'top', 'bottom') } : null;
    },
    close() { client.close(); world.close(); },
  };
}
