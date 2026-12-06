#!/usr/bin/env node
// Henter et kurateret udvalg af web-appens egne billeder (våben, godser, segl, medaljer og
// portrætter af AFDØDE personer) til laboratoriet. Bruger den OFFENTLIGE anon-nøgle — samme
// adgang som en anonym besøgende på websitet — så RLS afgør, hvad der kan hentes: billeder af
// ikke-offentlige personer kan ikke hentes herfra.
//
// Filerne lægges i public/samples/webapp/ (gitignoreret): rettighederne er for de fleste
// »ukendt« (bogens billeder), så de må ikke ende i det offentlige repo.
//
// Brug:
//   DAA_SUPABASE_URL=https://<ref>.supabase.co DAA_SUPABASE_ANON_KEY=<anon-nøgle> \
//     node scripts/hent-webapp-billeder.mjs [id ...]
// Uden id'er hentes standardudvalget nedenfor.

import { mkdir, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const STANDARD = [
  // [media-id, lab-kategori]
  [8, 'modern-arms'], // Den grevelige linje af 1673 (standardvåbnet)
  [7, 'modern-arms'], // Den lensgrevelige linje af 1767
  [186, 'historic-arms'],
  [191, 'historic-arms'],
  [192, 'historic-arms'], // stolegavl 1581 (udskåret)
  [193, 'historic-arms'], // glasmosaik 1699
  [201, 'historic-arms'],
  [64, 'painted-portrait'], // Balthasar Denner 1735
  [41, 'painted-portrait'], // Angelica Kauffman ca. 1786
  [81, 'painted-portrait'], // C. A. Jensen ca. 1823
  [15, 'engraving'], // Gerhard Ludvig Lahde (kobberstik)
  [10, 'photo-portrait'], // Philipp Kester 1905
  [48, 'photo-portrait'],
  [208, 'building'], // Brahetrolleborg
  [215, 'building'], // Pederstrup
  [214, 'building'], // Vallø
  [180, 'medal'],
  [174, 'seal'],
];

const url = process.env.DAA_SUPABASE_URL;
const key = process.env.DAA_SUPABASE_ANON_KEY;
if (!url || !key) {
  console.error('Sæt DAA_SUPABASE_URL og DAA_SUPABASE_ANON_KEY (den offentlige anon-nøgle).');
  process.exit(2);
}

const args = process.argv.slice(2).map(Number).filter(Number.isFinite);
const valgte = args.length ? args.map((id) => [id, 'webapp']) : STANDARD;
const ids = valgte.map(([id]) => id);
const kategori = new Map(valgte);

const outDir = join(dirname(fileURLToPath(import.meta.url)), '..', 'public', 'samples', 'webapp');
await mkdir(outDir, { recursive: true });

const headers = { apikey: key, Authorization: `Bearer ${key}` };
const sel = 'id,slags,titel,kunstner,datering,storage_path,bredde,hoejde,rettigheder_status';
const res = await fetch(`${url}/rest/v1/media?select=${sel}&id=in.(${ids.join(',')})`, { headers });
if (!res.ok) throw new Error(`media-opslag fejlede: ${res.status} ${await res.text()}`);
const rows = await res.json();
const fundne = new Set(rows.map((r) => r.id));
for (const id of ids) if (!fundne.has(id)) console.warn(`media ${id}: ikke synlig for anon — springes over`);

const sign = await fetch(`${url}/storage/v1/object/sign/media`, {
  method: 'POST',
  headers: { ...headers, 'Content-Type': 'application/json' },
  body: JSON.stringify({ expiresIn: 600, paths: rows.map((r) => r.storage_path) }),
});
if (!sign.ok) throw new Error(`signering fejlede: ${sign.status} ${await sign.text()}`);
const signed = await sign.json();

const manifest = [];
for (const row of rows) {
  const s = signed.find((x) => x.path === row.storage_path);
  if (!s?.signedURL) {
    console.warn(`media ${row.id}: ingen signeret URL (${s?.error ?? 'ukendt fejl'})`);
    continue;
  }
  const img = await fetch(`${url}/storage/v1${s.signedURL}`);
  if (!img.ok) {
    console.warn(`media ${row.id}: download fejlede ${img.status}`);
    continue;
  }
  const ext = row.storage_path.split('.').pop().toLowerCase();
  const file = `media-${row.id}.${ext}`;
  await writeFile(join(outDir, file), Buffer.from(await img.arrayBuffer()));
  manifest.push({
    id: `webapp-${row.id}`,
    title: row.titel,
    category: kategori.get(row.id) ?? 'webapp',
    file: `webapp/${file}`,
    license: row.rettigheder_status,
    author: row.kunstner ?? '',
    sourceUrl: `media:${row.id}`,
    note: [row.slags, row.datering].filter(Boolean).join(' · '),
  });
  console.log(`media ${row.id} → ${file} (${row.bredde}×${row.hoejde})`);
}
manifest.sort((a, b) => ids.indexOf(Number(a.sourceUrl.slice(6))) - ids.indexOf(Number(b.sourceUrl.slice(6))));
await writeFile(join(outDir, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');
console.log(`${manifest.length} billeder gemt i ${outDir}`);
