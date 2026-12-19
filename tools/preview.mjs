// Draws the addon's windows outside the game as an HTML page, to check alignment by eye.
//   node tools/preview.mjs <scene> <file.html> [enUS]     scenes are in tools/test/scene.lua
// Positions are exact, text sizes are estimates, icons are grey squares.
import fs from 'node:fs';
import { createVM } from './lib/wow_vm.mjs';

const [scene, file, locale = 'ruRU'] = process.argv.slice(2);
const vm = createVM(locale);
vm.run('tools/test/scene.lua');
const css = (c) => { const [r, g, b, a] = c.split(',').map(Number); return `rgba(${r * 255},${g * 255},${b * 255},${a})`; };
const escape = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;');
const html = vm.call('Scene', scene).split('\n').map((line) => {
  const [kind, l, b, r, t, alpha, color, back, border, texture, justify, justifyV, font, wrap, text] = line.split('\t');
  let style = `left:${l}px;top:${768 - t}px;width:${r - l}px;height:${t - b}px;opacity:${alpha};`;
  if (back) style += `background:${css(back)};box-shadow:inset 0 0 0 1px ${css(border)};border-radius:4px;`;
  if (kind === 'StatusBar') style += `background:${css(color)};`;
  if (kind === 'Texture') style += texture.includes('WHITE8X8') ? `background:${color ? css(color) : 'transparent'};`
    : /Star$/.test(texture) ? `background:${css(color)};clip-path:polygon(50% 0,62% 36%,100% 38%,70% 60%,80% 100%,50% 76%,20% 100%,30% 60%,0 38%,38% 36%);` : 'background:#667;';
  if (kind === 'EditBox') style += 'display:flex;align-items:center;color:#fff;justify-content:' + (justify === 'CENTER' ? 'center;' : 'flex-start;');
  if (kind === 'FontString') {
    const wide = { CENTER: 'center', RIGHT: 'flex-end' }[justify] ?? 'flex-start', high = justifyV === 'BOTTOM' ? 'flex-end' : justifyV ? 'flex-start' : 'center';
    style += `display:flex;justify-content:${wide};align-items:${high};text-align:${justify.toLowerCase()};color:${color ? css(color) : '#fff'};white-space:${wrap ? 'pre-wrap' : 'pre'};font-size:${/Large/.test(font) ? 15 : 11.5}px;`;
  }
  const body = escape(text ?? '').replace(/\\n/g, '\n').replace(/\|c..(......)(.*?)\|r/g, '<span style="color:#$1">$2</span>');
  return `<div style="${style}"><span>${body}</span></div>`;
}).join('\n');
fs.writeFileSync(file, `<!DOCTYPE html><meta charset="utf-8"><style>body{margin:0;background:#533;font:11.5px Arial Narrow,Arial;width:1365px;height:768px;position:relative;overflow:hidden}div{position:absolute;overflow:hidden;box-sizing:border-box;line-height:13px}</style>${html}`);
