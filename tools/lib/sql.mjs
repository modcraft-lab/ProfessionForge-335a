// Reads rows of one table from a mysqldump file as objects keyed by column name.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const dir = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'sources', 'azerothcore');
const ESCAPES = { n: '\n', r: '\r', t: '\t', 0: '\0' };

function parseRow(line) {
  const out = [];
  let i = 1;
  while (i < line.length) {
    if (line[i] === "'") {
      let s = '';
      for (i++; ; i++) {
        if (line[i] === '\\') { i++; s += ESCAPES[line[i]] ?? line[i]; }
        else if (line[i] === "'" && line[i + 1] === "'") { i++; s += "'"; }
        else if (line[i] === "'") break;
        else if (line[i] === undefined) throw new Error(`Unclosed string: ${line.slice(0, 80)}`);
        else s += line[i];
      }
      out.push(s);
      i++;
    } else {
      const m = /^[^,)]+/.exec(line.slice(i, i + 64));
      out.push(m[0] === 'NULL' ? null : Number(m[0]));
      i += m[0].length;
    }
    if (line[i] === ')') return out;
    i++;
  }
  throw new Error(`Row without an end: ${line.slice(0, 80)}`);
}

export function readTable(name, wanted) {
  const file = path.join(dir, `${name}.sql`);
  if (!fs.existsSync(file)) throw new Error(`${name}.sql is missing: run node tools/fetch_sources.mjs`);
  const text = fs.readFileSync(file, 'utf8');
  const columns = [...text.slice(text.indexOf('CREATE TABLE'), text.indexOf('ENGINE=')).matchAll(/^ {2}`([^`]+)`/gm)].map((m) => m[1]);
  const pick = (wanted ?? columns).map((c) => {
    const i = columns.indexOf(c);
    if (i < 0) throw new Error(`${name} has no column ${c}`);
    return [c, i];
  });
  const rows = [];
  for (const line of text.split('\n')) {
    if (line[0] !== '(') continue;
    const row = parseRow(line);
    if (row.length !== columns.length) throw new Error(`${name}: ${row.length} values for ${columns.length} columns`);
    rows.push(Object.fromEntries(pick.map(([c, i]) => [c, row[i]])));
  }
  return rows;
}
