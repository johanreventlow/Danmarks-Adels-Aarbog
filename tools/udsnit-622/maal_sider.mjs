// Måler, hvad en gæst oplever på slægtens side og stamtræet (#622 punkt 1b, trin 2, opgave 1). Kun læsning; udskriften har ingen navne.
//   node tools/udsnit-622/maal_sider.mjs [--antal 3] [--pause 2] [--kun ahlefeldt/stamtrae] [--url https://…] [--fil maal.jsonl]
//   --fil: hver åbning lægges til som én linje, så flere korte kørsler kan lægges sammen.
// Hver åbning er en ny browser uden gemte filer. Kør i bidder, og ikke mens en anden ændrer i prod.
import { appendFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { parseArgs } from 'node:util';

const { chromium } = createRequire(new URL('../../web/package.json', import.meta.url))('@playwright/test');
const { values: v } = parseArgs({ options: {
  antal: { type: 'string', default: '3' }, pause: { type: 'string', default: '2' }, kun: { type: 'string' }, fil: { type: 'string' }, url: { type: 'string', default: 'https://danmarks-adels-aarbog.vercel.app' },
} });
const SIDER = ['reventlow', 'ahlefeldt', 'reventlow/stamtrae', 'ahlefeldt/stamtrae'].filter((s) => !v.kun || s === v.kun);
if (!SIDER.length || !(Number(v.antal) > 0) || !(Number(v.pause) >= 0)) { console.error('Ukendt side, antal eller pause'); process.exit(2); }
// Klar: slægtens side siger antallet af personer; stamtræet har tegnet mindst én person.
const KLAR = { side: 'text=/^[\\d.]+ personer/', stamtrae: '[data-fokuskort]' };
const median = (a) => [...a].sort((x, y) => x - y)[Math.floor(a.length / 2)];
const hoejst = (a) => Math.max(...a);

const browser = await chromium.launch();
let fejlede = false;
for (const side of SIDER) {
  const maal = [];
  for (let i = 0; i < Number(v.antal); i++) {
    const kontekst = await browser.newContext();
    const page = await kontekst.newPage();
    const m = { klar: null, kald: 0, kB: 0, travl: 0, andre: 0 };
    const venter = [];
    page.on('response', (r) => {
      if (!/\/rest\/v1\//.test(r.url())) return;
      m.kald++;
      if (r.status() >= 400) venter.push(r.json().then((b) => { if (b?.code === '57014') m.travl++; else m.andre++; }, () => { m.andre++; }));
    });
    page.on('requestfinished', (r) => {
      if (/\/rest\/v1\//.test(r.url())) venter.push(r.sizes().then((s) => { m.kB += s.responseBodySize / 1000; }, () => {}));
    });
    const t0 = Date.now();
    await page.goto(`${v.url}/slaegt/${side}`, { waitUntil: 'commit', timeout: 20_000 })
      .then(() => page.waitForSelector(KLAR[side.endsWith('stamtrae') ? 'stamtrae' : 'side'], { timeout: 20_000 })).then(() => { m.klar = Date.now() - t0; }, () => {});
    await page.waitForLoadState('networkidle', { timeout: 10_000 }).catch(() => {});
    await Promise.all(venter);
    await kontekst.close();
    maal.push(m);
    if (v.fil) appendFileSync(v.fil, `${JSON.stringify({ side, ...m })}\n`);
    await new Promise((r) => setTimeout(r, Number(v.pause) * 1000));
  }
  const klar = maal.flatMap((m) => m.klar ?? []), sum = (k) => maal.reduce((n, m) => n + m[k], 0);
  console.log([side, `${maal.length} åbninger`, klar.length ? `klar ${median(klar)} ms (højst ${hoejst(klar)})` : 'aldrig klar', `ikke klar ${maal.length - klar.length}`,
    `kald ${median(maal.map((m) => m.kald))}`, `${Math.round(median(maal.map((m) => m.kB)))} kB`, `57014: ${sum('travl')}`, `andre fejl: ${sum('andre')}`].join(' · '));
  if (klar.length < maal.length || sum('travl') || sum('andre')) fejlede = true;
}
await browser.close();
process.exitCode = fejlede ? 1 : 0;
