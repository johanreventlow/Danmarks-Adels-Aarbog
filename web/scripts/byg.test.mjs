// Vagt om det byggede (#622 trin 4). Kør efter `npm run build -w web`: node --test web/scripts/byg.test.mjs
import assert from 'node:assert/strict';
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { gzipSync } from 'node:zlib';

const dist = fileURLToPath(new URL('../dist/', import.meta.url));
const html = readFileSync(`${dist}index.html`, 'utf8');
const laes = (fil) => readFileSync(`${dist}assets/${fil}`, 'utf8');
const gz = (fil) => gzipSync(readFileSync(`${dist}assets/${fil}`)).length;
const kB = (n) => `${(n / 1000).toFixed(1)} kB`;
const attr = (tag, navn) => new RegExp(`\\s${navn}="([^"]*)"`).exec(tag)?.[1];
const uHtml = (s) => s.replaceAll('&quot;', '"').replaceAll('&#34;', '"').replaceAll('&#39;', "'").replaceAll('&lt;', '<').replaceAll('&gt;', '>').replaceAll('&amp;', '&');
const links = (rel) => (html.match(/<link\b[^>]*>/g) ?? []).filter((t) => attr(t, 'rel') === rel);
const fil = (sti) => sti.replace(/^\/assets\//, '');

// Almindelige imports (`from"./x.js"` og `import"./x.js"`), ikke import().
const imports = (f) => [...laes(f).matchAll(/(?:\bfrom|\bimport)\s*["']\.\/([^"']+\.js)["']/g)].map((m) => m[1]);
const medImports = (f, set = new Set()) => {
  if (!set.has(f)) { set.add(f); for (const i of imports(f)) medImports(i, set); }
  return set;
};

const scripts = html.match(/<script\b[^>]*>[\s\S]*?<\/script>/g) ?? [];
const start = fil(attr(scripts[0] ?? '', 'src') ?? '');
const dynamiske = [...laes(start).matchAll(/\bimport\(\s*["']\.\/([^"']+\.js)["']\s*\)/g)].map((m) => m[1]);
const app = medImports(dynamiske[0]);

test('startfilen: højst 5 kB, ingen almindelige imports og ét import() (appen)', (t) => {
  t.diagnostic(`startfil ${start}: ${kB(gz(start))}`);
  assert.ok(gz(start) <= 5000, kB(gz(start)));
  assert.deepEqual(imports(start), []);
  assert.equal(laes(start).match(/\bimport\(/g)?.length, 1);
  assert.equal(dynamiske.length, 1);
});

test('appen med alle almindelige imports: højst 175 kB i højst 3 filer', (t) => {
  const sum = [...app].reduce((n, f) => n + gz(f), 0);
  t.diagnostic(`appen: ${kB(sum)} i ${app.size} filer (${[...app].map((f) => `${f} ${kB(gz(f))}`).join(', ')})`);
  assert.ok(sum <= 175_000, kB(sum));
  assert.ok(app.size <= 3, `${app.size} filer`);
});

test('index.html: stilark, forhåndshentning af appen, preconnect og intet kørbart script i siden', () => {
  assert.ok(links('stylesheet').length > 0, 'intet stilark');
  const forud = links('modulepreload').map((l) => fil(attr(l, 'href')));
  for (const f of app) if (f !== start) assert.ok(forud.includes(f), `${f} forhåndshentes ikke`);
  // start.ts venter på netop dette link, før den sender slægtens første kald (tidligeKald.ts).
  assert.ok(links('modulepreload').some((l) => attr(l, 'href')?.includes('/app-')), 'appens fil hedder ikke længere app-…');
  const [preconnect] = links('preconnect');
  assert.ok(preconnect, 'intet preconnect (mangler VITE_SUPABASE_URL ved bygget?)');
  assert.match(new URL(attr(preconnect, 'href')).protocol, /^https?:$/);
  assert.equal(scripts.length, 1);
  for (const s of scripts) assert.ok(attr(s, 'src') && /<script[^>]*><\/script>/.test(s), s);
});

test('sidefilerne i index.html findes, og personsiden er blandt dem', (t) => {
  const meta = (html.match(/<meta\b[^>]*>/g) ?? []).find((m) => attr(m, 'name') === 'daa-sidefiler');
  assert.ok(meta, 'ingen data om sidefiler');
  const sider = JSON.parse(uHtml(attr(meta, 'content')));
  assert.ok(sider.person?.length > 0, 'personsiden mangler');
  for (const filer of Object.values(sider)) for (const f of filer) assert.ok(existsSync(`${dist}assets/${fil(f)}`), f);
  const person = sider.person.map(fil);
  t.diagnostic(`personsiden: ${person.length} filer, ${kB(person.reduce((n, f) => n + gz(f), 0))} (${person.map((f) => `${f} ${kB(gz(f))}`).join(', ')})`);
});

test('»Ret« (#552) er sin egen fil, som hverken index.html eller en gæsts personside henter', () => {
  const lag = readdirSync(`${dist}assets`).filter((f) => /^RetLag-.*\.js$/.test(f));
  assert.equal(lag.length, 1, `RetLag-filer: ${lag.join(', ') || 'ingen'}`);
  const sider = JSON.parse(uHtml(attr((html.match(/<meta\b[^>]*>/g) ?? []).find((m) => attr(m, 'name') === 'daa-sidefiler'), 'content')));
  const hentes = new Set(app);
  for (const f of sider.person.map(fil)) if (f.endsWith('.js')) medImports(f, hentes);
  assert.ok(!html.includes(lag[0]), 'index.html peger på RetLag');
  assert.ok(!hentes.has(lag[0]), 'RetLag hentes med personsiden');
});
