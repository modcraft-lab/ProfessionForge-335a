// Downloads the pinned external files listed in tools/sources.json into tools/sources/ (not in git) and checks their SHA-256.
// --pin recalculates the hashes after the commit or a version in sources.json was changed on purpose.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';

const dir = path.dirname(fileURLToPath(import.meta.url));
const manifestPath = path.join(dir, 'sources.json');
const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
const pin = process.argv.includes('--pin');
const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');

let bad = 0;
for (const [name, group] of Object.entries(manifest)) {
  for (const [file, expected] of Object.entries(group.files)) {
    const target = path.join(dir, 'sources', name, file);
    let data = fs.existsSync(target) ? fs.readFileSync(target) : null;
    if (!data || (!pin && sha(data) !== expected)) {
      const res = await fetch(`${group.url}/${file}`);
      if (!res.ok) { console.log(`FAIL ${name}/${file}: HTTP ${res.status}`); bad++; continue; }
      data = Buffer.from(await res.arrayBuffer());
    }
    if (pin) group.files[file] = sha(data);
    else if (sha(data) !== expected) { console.log(`FAIL ${name}/${file}: SHA-256 differs from sources.json`); bad++; continue; }
    fs.mkdirSync(path.dirname(target), { recursive: true });
    fs.writeFileSync(target, data);
    console.log(`ok   ${name}/${file}`);
  }
}
if (pin) fs.writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + '\n');
process.exitCode = bad ? 1 : 0;
