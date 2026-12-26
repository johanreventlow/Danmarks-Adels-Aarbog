// Vagt om reglen i getAll.ts (#860 R39-08): hvert opslag, der hentes i sider, skal have en ENTYDIG rækkefølge.
// Ellers kan rækker mangle eller stå to gange, når en tabel passerer 1000 rækker, og intet melder fejl.
// Læser kildefilerne som tekst (ingen database, intet netværk).
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';
import { expect, it } from 'vitest';

const ROD = fileURLToPath(new URL('../../../../', import.meta.url));

// Tabeller uden `id` som nøgle, eller hvor en anden entydig nøgle bruges. En kolonne tæller med, når den er
// sorteret eller låst med .eq(). Alle andre tabeller skal sorteres på `id`.
const NOEGLER: Record<string, string[]> = {
  conclusion: ['target_type', 'target_id'],
  fact_steddetalje: ['fact_id'],
  family_member: ['family_id', 'person_id', 'rolle'],
  feed_pin: ['kort_noegle'],
  lineage_scheme_entry_lineage: ['entry_id', 'lineage_id', 'relation_kind'],
  person_external_id: ['person_id', 'source_id'],
  red_foraeldre_konflikt: ['fact_id'],
  red_konflikt: ['fact_id'],
  text_mention: ['kilde_type', 'kilde_id', 'maal_type', 'maal_id'],
  'specs.mentions.table': ['kilde_type', 'kilde_id', 'maal_type', 'maal_id'], // text_mention i redaktionRead
};

function filer(mappe: string): string[] {
  return readdirSync(mappe, { withFileTypes: true }).flatMap((e) => {
    if (e.isDirectory()) return e.name === '__tests__' || e.name === 'node_modules' ? [] : filer(path.join(mappe, e.name));
    return /\.tsx?$/.test(e.name) ? [path.join(mappe, e.name)] : [];
  });
}

/** Indekset lige efter den parentes, der lukker den på `start`. */
function efterParentes(s: string, start: number): number {
  let dybde = 0;
  for (let i = start; i < s.length; i++) {
    if (s[i] === '(') dybde++;
    else if (s[i] === ')' && --dybde === 0) return i + 1;
  }
  throw new Error('ubalancerede parenteser');
}

/** Springer et typeargument `<…>` over; `=>` lukker ikke. */
function efterType(s: string, start: number): number {
  if (s[start] !== '<') return start;
  let dybde = 0;
  for (let i = start; i < s.length; i++) {
    if (s[i] === '<') dybde++;
    else if (s[i] === '>' && s[i - 1] !== '=' && --dybde === 0) return i + 1;
  }
  throw new Error('ubalanceret typeargument');
}

type Opslag = { sted: string; tabel: string; mangler: string[] };

function findOpslag(tekst: string, fil: string): Opslag[] {
  const uden = tekst.replace(/\/\*[\s\S]*?\*\//g, (k) => k.replace(/[^\n]/g, ' ')).replace(/(^|\s)\/\/.*$/gm, '$1');
  const ud: Opslag[] = [];
  for (const m of uden.matchAll(/\bgetAll(?:MedGenforsoeg)?(?=[<(])/g)) {
    const start = efterType(uden, m.index! + m[0].length);
    if (uden[start] !== '(') continue; // `typeof getAll<T>` i en type
    const kald = uden.slice(start, efterParentes(uden, start));
    // Forespørgslen kommer som argument: getAllMedGenforsoeg (kaldene tjekkes) og fetchPublicCoordinates (en RPC).
    if (/^\((makeQuery|raekker)\)$/.test(kald)) continue;
    const tabel = /\.from\(\s*['"]?([\w.]+)['"]?\s*\)/.exec(kald)?.[1] ?? '(ukendt)';
    const orden = [...kald.matchAll(/\.order\(\s*['"](\w+)['"]/g)].map((x) => x[1]);
    const laast = [...kald.matchAll(/\.eq\(\s*['"](\w+)['"]/g)].map((x) => x[1]);
    const noegle = NOEGLER[tabel] ?? ['id'];
    const mangler = orden.includes('id') ? [] : noegle.filter((k) => !orden.includes(k) && !(orden.length && laast.includes(k)));
    ud.push({ sted: `${fil}:${uden.slice(0, m.index!).split('\n').length}`, tabel, mangler });
  }
  return ud;
}

const kilder = ['web/src', 'mobile/src', ...readdirSync(path.join(ROD, 'packages')).map((p) => `packages/${p}/src`)]
  .filter((m) => existsSync(path.join(ROD, m)))
  .flatMap((m) => filer(path.join(ROD, m)))
  .filter((f) => !f.endsWith(path.join('core', 'src', 'getAll.ts')))
  .map((f) => ({ fil: path.relative(ROD, f), tekst: readFileSync(f, 'utf-8') }));
const opslag = kilder.flatMap((k) => findOpslag(k.tekst, k.fil));

it('hvert getAll-opslag er sorteret på en entydig nøgle', () => {
  expect(opslag.filter((o) => o.mangler.length).map((o) => `${o.sted} ${o.tabel}: tilføj .order('${o.mangler.join("').order('")}')`)).toEqual([]);
});

// Former, vagten ikke kan se: egne sideopslag, et andet navn til getAll og sortering af en indlejret tabel.
it.each([
  ['.range(<tal>, …): brug getAll', /\.range\(\s*(?:\d|from\b)/],
  ['getAll under et andet navn', /\bgetAll\s+as\s/],
  ['.order på en indlejret tabel', /\.order\([^)]*(?:referencedTable|foreignTable)/],
])('ingen kildefil bruger %s', (_navn, moenster) => {
  expect(kilder.filter((k) => moenster.test(k.tekst)).map((k) => k.fil)).toEqual([]);
});

it('vagten ser opslagene i begge apps', () => {
  expect(opslag.filter((o) => o.sted.startsWith('web/')).length).toBeGreaterThan(80);
  expect(opslag.filter((o) => o.sted.startsWith('mobile/')).length).toBeGreaterThan(60);
  expect(opslag.filter((o) => o.tabel === '(ukendt)')).toEqual([]);
});

it.each([
  ["getAll<A>(() => sb.from('estate').select('id'))", ['id']],
  ["getAll(() => sb.from('estate').select('id').order('navn'))", ['id']],
  ["getAllMedGenforsoeg<A>('x', () => sb.from('relation').select('a').eq('id', 1))", ['id']],
  ["getAll(() => sb.from('family_member').select('a').eq('rolle', 'partner').order('family_id'))", ['person_id']],
  ["getAll(() => sb.from('family_member').select('a').eq('rolle', 'partner').order('family_id').order('person_id'))", []],
  ["getAll<{ f: () => void }>(() => sb.from('estate').select('id').order('navn').order('id') as never)", []],
])('%s → mangler %j', (kode, mangler) => {
  expect(findOpslag(kode, 'x.ts').map((o) => o.mangler)).toEqual([mangler]);
});
