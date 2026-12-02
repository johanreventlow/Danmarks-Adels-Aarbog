#!/usr/bin/env node
// Bygger MapLibre-glyphs (.pbf, 256 tegn pr. fil) af en TTF med npm-pakken `fontnik`.
// Brug: node web/scripts/byg-kortglyphs.cjs <ttf> <fontstack-navn> <ud-mappe>
// fx:   node web/scripts/byg-kortglyphs.cjs EBGaramond-Regular.ttf eb_garamond_regular web/public/kortfiler/glyphs-v1
// fontnik er bevidst IKKE en projektafhængighed: se docs/kort-glyphs.md for hvordan den hentes.
'use strict';
const fs = require('node:fs');
const path = require('node:path');

const [ttf, fontstack, ud] = process.argv.slice(2);
if (!ttf || !fontstack || !ud) {
  console.error('Brug: node byg-kortglyphs.cjs <ttf> <fontstack-navn> <ud-mappe>');
  process.exit(2);
}

let fontnik;
try {
  fontnik = require('fontnik');
} catch {
  console.error('fontnik mangler. Kør: npm i --no-save fontnik@0.7.7 (uden for eller i en scratch-mappe).');
  process.exit(2);
}

const load = (buf) => new Promise((res, rej) => fontnik.load(buf, (e, d) => (e ? rej(e) : res(d))));
const range = (opts) => new Promise((res, rej) => fontnik.range(opts, (e, d) => (e ? rej(e) : res(d))));
// Altid med, uanset dækning: MapLibre beder om 0-255 (latin) og 8192-8447 (typografiske tegn/ellipse).
const ALTID = [0, 8192];

async function main() {
  const font = fs.readFileSync(ttf);
  const info = await load(font);
  const dakket = new Set(ALTID);
  // fontnik.load giver en liste af skriftsnit (her ét): { family_name, style_name, points }.
  // MapLibre glyph-ranges dækker kun BMP (0-65535).
  for (const cp of info[0].points.filter((p) => p <= 65535)) dakket.add(Math.floor(cp / 256) * 256);
  const mappe = path.join(ud, fontstack);
  fs.mkdirSync(mappe, { recursive: true });
  let skrevet = 0;
  for (const start of [...dakket].sort((a, b) => a - b)) {
    const end = start + 255;
    const pbf = await range({ font, start, end });
    if (!ALTID.includes(start) && (!pbf || pbf.length === 0)) continue;
    fs.writeFileSync(path.join(mappe, `${start}-${end}.pbf`), pbf);
    skrevet += 1;
  }
  console.log(`${fontstack}: ${skrevet} ranges skrevet til ${mappe}`);
}

main().catch((e) => {
  console.error(e);
  process.exit(1);
});
