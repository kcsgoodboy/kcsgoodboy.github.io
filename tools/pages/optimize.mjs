// Run from the repository root after BabelQuarto has produced both languages.
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import sharp from 'sharp';

const input = '_site';
const cache = '.build-cache/images';
fs.mkdirSync(cache, {recursive: true});
let hits = 0, misses = 0;

// Include the implementation and encoder versions so option changes invalidate old results.
const version = createHash('sha256').update(fs.readFileSync(new URL(import.meta.url)))
  .update(JSON.stringify(sharp.versions)).digest('hex');
async function encode(data, kind, transform) {
  const key = createHash('sha256').update(version).update(kind).update(data).digest('hex');
  const file = path.join(cache, key);
  if (fs.existsSync(file)) {
    hits++;
    return fs.readFileSync(file);
  }
  misses++;
  const result = await transform(sharp(data, {animated: kind === 'full'}));
  const tmp = file + '.' + process.pid;
  fs.writeFileSync(tmp, result);
  fs.renameSync(tmp, file);
  return result;
}
const output = process.argv[2] || '_pages';
const origin = 'https://kcsgoodboy.github.io';
const files = fs.readdirSync(input, {recursive: true})
  .filter(p => fs.statSync(path.join(input, p)).isFile());
const sizes = new Map(files.map(p => [p, fs.statSync(path.join(input, p)).size]));
assert(!files.some(p => p.split('/').includes('_pages')),
  'Nested _pages output detected. Rebuild _site before publishing.');
for (const p of ['index.html', 'ko/index.html']) assert(sizes.has(p), p);
fs.mkdirSync(output); // Refuse to overwrite an existing directory.
let written = 0;
function write(p, data) {
  const dest = path.join(output, p);
  fs.mkdirSync(path.dirname(dest), {recursive: true});
  fs.writeFileSync(dest, data, {flag: 'wx'});
  written += Buffer.byteLength(data);
}
const read = p => fs.readFileSync(path.join(input, p));
const pages = files.filter(p => p.endsWith('.html'));
const targets = new Map();
const thumbs = new Map();
const assets = new Set();
const attr = /(\s(?:src|href|poster|content)=)(["'])([^"'<>]+)\2/gi;
function local(page, raw) {
  if (!/\.(png|jpe?g|gif|webp|mp4|pdf)(?:[?#]|$)/i.test(raw)) return;
  const url = new URL(raw, origin + '/' + page);
  if (url.origin !== origin) return;
  const p = decodeURIComponent(url.pathname.slice(1));
  // Nested project pages can inherit an incorrectly relative social image.
  if (!sizes.has(p) && p.endsWith('/contents/images/persona.png')) return 'contents/images/persona.png';
  return p;
}
// Only transform assets actually linked by rendered pages. Keep downloads intact.
for (const page of pages) {
  for (const [, , , raw] of read(page).toString().matchAll(attr)) {
    const p = local(page, raw);
    // Some notebook figures exist only in the checked-in per-language output.
    if (p && !sizes.has(p) && !targets.has(p) &&
        /^ko\/posts\/[^/]+\/post\.ko_files\/figure-html\/cell-\d+-output-\d+\.png$/.test(p)) {
      const figure = p.slice(3).replace('/figure-html/', '/figure-ipynb/');
      if (fs.existsSync(figure)) {
        write(p, fs.readFileSync(figure));
        targets.set(p, p);
      }
    }
    if (!p || !sizes.has(p) || !/^(ko\/)?(posts|projects|contents\/images)\//.test(p)) continue;
    assets.add(p);
    if (/^(ko\/)?(blog|index)\.html$/.test(page) && p.includes('posts/') && /\.(png|jpe?g)$/i.test(p))
      thumbs.set(p, null);
  }
}
let shared = 0, converted = 0;
for (const p of files) {
  if (p.endsWith('.html')) continue;
  let data = read(p);
  if (!assets.has(p)) {
    write(p, data);
    continue;
  }
  const base = p.replace(/^ko\//, '');
  if (base !== p && assets.has(base) && sizes.get(base) === data.length && data.equals(read(base))) {
    shared += data.length;
    continue;
  }
  let dest = p;
  if (base === 'contents/images/favicon.png') {
    data = await encode(data, 'icon', image => image.resize(128, 128).png().toBuffer());
  } else if (/\.(png|gif|jpe?g)$/i.test(p) && data.length > 256 * 1024) {
    const encoded = await encode(data, 'full', async image => {
      const meta = await image.metadata();
      const quality = meta.format === 'gif' ? 80 : 90;
      if (meta.format === 'jpeg') image.autoOrient();
      const buf = await image.webp({quality, effort: 4}).toBuffer();
      const result = await sharp(buf).metadata();
      // An empty cache entry records that the original must be retained.
      if (buf.length >= data.length || meta.pages !== result.pages || meta.loop !== result.loop ||
          JSON.stringify(meta.delay) !== JSON.stringify(result.delay)) return Buffer.alloc(0);
      return buf;
    });
    if (encoded.length) {
      data = encoded;
      dest = p + '.webp';
      converted++;
    }
  }
  targets.set(p, dest);
  write(dest, data);
}
for (const p of assets) {
  if (!targets.has(p)) targets.set(p, targets.get(p.slice(3)));
}
const small = new Map();
for (const p of thumbs.keys()) {
  const dest = targets.get(p);
  if (!small.has(dest)) {
    const buf = await encode(read(p), 'thumbnail', image =>
      image.resize({width: 720, withoutEnlargement: true}).webp({quality: 84}).toBuffer());
    if (buf.length < fs.statSync(path.join(output, dest)).size) {
      write(dest + '.thumb.webp', buf);
      small.set(dest, dest + '.thumb.webp');
    } else small.set(dest, dest);
  }
  thumbs.set(p, small.get(dest));
}
for (const page of pages) {
  // BabelQuarto sometimes adds a second language suffix in alternate URLs.
  const source = read(page).toString().replace(
    /(<link rel="alternate" hreflang="(en|ko)" href=")([^"]+)"\s*\/?>/g,
    (tag, prefix, lang, href) => {
      const other = (lang === 'ko' ? 'ko/' : '') + page.replace(/^ko\//, '');
      const url = new URL(href, origin);
      if (url.origin !== origin) return tag;
      if (!sizes.has(other)) return sizes.has(url.pathname.slice(1)) ? tag : '';
      return prefix + origin + '/' + other + '" />';
    });
  const html = source.replace(attr, (match, name, quote, raw) => {
    const p = local(page, raw);
    if (!targets.has(p)) return match;
    const thumbnail = /^(ko\/)?(blog|index)\.html$/.test(page) && name.trim() === 'src=';
    const dest = (thumbnail && thumbs.get(p)) || targets.get(p);
    assert(fs.existsSync(path.join(output, dest)), dest);
    if (dest === p) return match;
    const url = new URL(raw, origin + '/' + page);
    url.pathname = '/' + dest;
    const ref = raw.startsWith('https://') ? url.href : url.pathname + url.search + url.hash;
    return name + quote + ref + quote;
  });
  write(page, html);
}
console.log(`Image cache: ${hits} hits, ${misses} misses`);
const mib = bytes => (bytes / 1048576).toFixed(1);
const before = [...sizes.values()].reduce((a,b) => a+b,0);
console.log(`Pages: ${mib(before)} -> ${mib(written)} MiB, shared ${mib(shared)} MiB, ${converted} WebP conversions`);
assert(written <= 1_000_000_000, 'GitHub Pages exceeds 1 GB');
