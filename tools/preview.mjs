// Draws the addon's windows outside the game as an HTML page, to check alignment by eye.
//   node tools/preview.mjs <scene> <file.html> [enUS]     scenes are in tools/test/scene.lua
// Positions are exact, text sizes are estimates, icons of the game are grey squares.
import fs from 'node:fs';
import zlib from 'node:zlib';
import { createVM } from './lib/wow_vm.mjs';

const [scene, file, locale = 'ruRU'] = process.argv.slice(2);
const vm = createVM(locale);
vm.run('tools/test/scene.lua');
const css = (c) => { const [r, g, b, a] = c.split(',').map(Number); return `rgba(${r * 255},${g * 255},${b * 255},${a})`; };

// The alpha channel of an own TGA as a PNG mask for CSS.
const masks = {};
function mask(name) {
  if (masks[name]) return masks[name];
  const tga = fs.readFileSync(new URL(`../ProfessionForge/Media/${name}.tga`, import.meta.url)), size = tga.readUInt16LE(12);
  const raw = Buffer.alloc(size * (1 + size * 4));
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) raw[y * (1 + size * 4) + 1 + x * 4 + 3] = tga[18 + ((tga[17] & 32 ? y : size - 1 - y) * size + x) * 4 + 3];
  const chunk = (type, data) => {
    const body = Buffer.concat([Buffer.from(type), data]), out = Buffer.alloc(body.length + 8);
    out.writeUInt32BE(data.length, 0);
    body.copy(out, 4);
    out.writeUInt32BE(zlib.crc32(body), body.length + 4);
    return out;
  };
  const head = Buffer.alloc(13);
  head.writeUInt32BE(size, 0);
  head.writeUInt32BE(size, 4);
  head.set([8, 6, 0, 0, 0], 8);
  const png = Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk('IHDR', head), chunk('IDAT', zlib.deflateSync(raw)), chunk('IEND', Buffer.alloc(0))]);
  return (masks[name] = `url(data:image/png;base64,${png.toString('base64')})`);
}
const escape = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
const html = vm.call('Scene', scene).split('\n').map((line) => {
  const [kind, l, b, r, t, alpha, color, back, border, texture, justify, justifyV, font, wrap, text] = line.split('\t');
  let style = `left:${l}px;top:${768 - t}px;width:${r - l}px;height:${t - b}px;opacity:${alpha};`;
  if (back) style += `background:${css(back)};box-shadow:inset 0 0 0 1px ${css(border)};border-radius:4px;`;
  if (kind === 'StatusBar') style += `background:${css(color)};`;
  if (kind === 'Texture') style += texture.includes('WHITE8X8') ? `background:${color ? css(color) : 'transparent'};`
    : texture.includes('TempPortraitAlphaMask') ? `background:${color ? css(color) : '#fff'};border-radius:50%;`
    : texture.includes('ReadyCheck-Ready') ? 'background:#55e065;border-radius:50%;'
    : /Media/.test(texture) ? `background:${css(color)};-webkit-mask:${mask(texture.split('\\').pop())} 0 0/100% 100%;` : 'background:#667;';
  if (kind === 'EditBox') style += 'display:flex;align-items:center;color:#fff;justify-content:' + (justify === 'CENTER' ? 'center;' : 'flex-start;');
  if (kind === 'FontString') {
    const wide = { CENTER: 'center', RIGHT: 'flex-end' }[justify] ?? 'flex-start', high = justifyV === 'BOTTOM' ? 'flex-end' : justifyV ? 'flex-start' : 'center';
    style += `display:flex;justify-content:${wide};align-items:${high};text-align:${justify.toLowerCase()};color:${color ? css(color) : '#fff'};white-space:${wrap ? 'pre-wrap' : 'pre'};font-size:${/Large/.test(font) ? 15 : 11.5}px;`;
  }
  const body = escape(text ?? '').replace(/\\n/g, '\n').replace(/\|c..(......)(.*?)\|r/g, '<span style="color:#$1">$2</span>');
  return `<div style="${style}"><span>${body}</span></div>`;
}).join('\n');
fs.writeFileSync(file, `<!DOCTYPE html><meta charset="utf-8"><style>body{margin:0;background:#533;font:11.5px Arial Narrow,Arial;width:1365px;height:768px;position:relative;overflow:hidden}div{position:absolute;overflow:hidden;box-sizing:border-box;line-height:13px}</style>${html}`);
