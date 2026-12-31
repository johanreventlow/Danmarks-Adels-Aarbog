// Personens kreds (#622 trin 4): databasen svarer med de rækker, loadModel henter i dag. tests/sql/test-person-kreds-622.sh prøver databasen
// mod tests/fixtures/person-kreds-622.json; her prøves den anden halvdel: at loadModel faktisk beder om netop de kolonner og filtre, filen er
// lavet med. En attrap-klient optager hvert kald og svarer med filens egne rækker, så kæden fakta → konklusioner → påstande løber hele vejen.
// Ændres et kald, skal public_person_kreds (schema.sql), SQL-testen og facitfilen følge med.
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { afterEach, expect, test, vi } from 'vitest';

type Raekke = Record<string, unknown>;
type Evidens = { fakta: Raekke[]; konklusioner: Raekke[]; paastande: Raekke[] };
type Filtre = Record<string, unknown>;
type Kald = { tabel: string; kolonner: string[]; filtre: Filtre };
type Opslag = Kald & { raekker: Raekke[] };

const { fuld } = JSON.parse(readFileSync(resolve(__dirname, '../../../../tests/fixtures/person-kreds-622.json'), 'utf8')) as {
  fuld: Record<string, Raekke[]> & Record<'skilsmisser' | 'foedenavne' | 'adelsnavne' | 'foraeldre_ukendt', Evidens> & { foraeldre_ukendt: { henvisninger: Raekke[] } };
};
const ider = (raekker: Raekke[], felt = 'id') => raekker.map((r) => String(r[felt])).sort();
const noegler = (raekker: Raekke[]) => [...new Set(raekker.flatMap((r) => Object.keys(r)))].sort();

// Feltet i kredsen → det kald, dets rækker stammer fra.
const OPSLAG: Record<string, Opslag> = {};
const opslag = (felt: string, tabel: string, filtre: Filtre, raekker: Raekke[]) => {
  OPSLAG[felt] = { tabel, filtre, raekker, kolonner: noegler(raekker) };
};
opslag('personer', 'person', {}, fuld.personer);
opslag('familiemedlemmer', 'family_member', {}, fuld.familiemedlemmer);
opslag('ugifte_familier', 'family', { type: 'ugift union' }, (fuld.ugifte_familier as unknown as number[]).map((id) => ({ id })));
opslag('linjer', 'lineage', {}, fuld.linjer);
opslag('skemaer', 'lineage_scheme', {}, fuld.skemaer);
opslag('skemaindgange', 'lineage_scheme_entry', {}, fuld.skemaindgange);
opslag('skemalinjer', 'lineage_scheme_entry_lineage', {}, fuld.skemalinjer);
opslag('kilder', 'source', {}, fuld.kilder);
opslag('postmarkeringer', 'relation', { subjekt_type: 'person', objekt_type: 'person', rolle: ['fejlpost_af', 'henviser_til'] }, fuld.postmarkeringer);
for (const [navn, subjekt_type, faktatype] of [['skilsmisser', 'family', 'skilsmisse'], ['foedenavne', 'person', 'fødenavn'], ['adelsnavne', 'lineage', 'adelsnavn'],
  ['foraeldre_ukendt', 'person', 'forældre_ukendt']] as const) {
  const e = fuld[navn];
  opslag(`${navn}.fakta`, 'fact', { subjekt_type, faktatype }, e.fakta);
  opslag(`${navn}.konklusioner`, 'conclusion', { target_type: 'fact', status: 'afklaret', target_id: ider(e.fakta) }, e.konklusioner);
  opslag(`${navn}.paastande`, 'assertion', { id: ider(e.konklusioner, 'valgt_assertion_id') }, e.paastande);
}
opslag('foraeldre_ukendt.henvisninger', 'citation', { assertion_id: ider(fuld.foraeldre_ukendt.konklusioner, 'valgt_assertion_id') }, fuld.foraeldre_ukendt.henvisninger);
// samme_som står i filen som færdige kanter (alias → canonical); rækkerne bag dem skrives ud her.
const kanter = fuld.samme_som.map((k, i) => ({ id: 1000 + i, subjekt_id: k.alias, objekt_id: k.canonical }));
opslag('samme_som.relationer', 'relation', { rolle: 'samme_som', subjekt_type: 'person', objekt_type: 'person' }, kanter);
opslag('samme_som.konklusioner', 'conclusion', { target_type: 'relation', status: 'afklaret', target_id: ider(kanter) }, kanter.map((k) => ({ target_id: k.id })));

const ens = (a: unknown, b: unknown) => { try { expect(a).toEqual(b); return true; } catch { return false; } };
const feltFor = (k: Kald) => Object.keys(OPSLAG).find((f) => OPSLAG[f].tabel === k.tabel && ens(k.filtre, OPSLAG[f].filtre));

const kald: Kald[] = [];
const rpc: string[] = [];

// Hver metode, der ikke er select, order eller range, optages som et filter, så et nyt filter af enhver slags bliver set.
function kaede(tabel: string) {
  const k: Kald = { tabel, kolonner: [], filtre: {} };
  const hent = () => { if (!kald.includes(k)) kald.push(k); const f = feltFor(k); return f ? OPSLAG[f].raekker : []; };
  const q: object = new Proxy({}, {
    get: (_, metode) => {
      if (metode === 'then') return (ok: (v: unknown) => unknown, nej?: (e: unknown) => unknown) => Promise.resolve({ data: hent(), error: null }).then(ok, nej);
      if (metode === 'range') return async (a: number, b: number) => ({ data: hent().slice(a, b + 1), error: null });
      return (...arg: unknown[]) => {
        if (metode === 'select') k.kolonner = (String(arg[0]).match(/[^,(]+(\([^)]*\))?/g) ?? []).map((x) => x.split(':')[0].trim()).sort(); // »source:source_id(…)« er kolonnen source
        else if (metode === 'eq') k.filtre[String(arg[0])] = arg[1];
        else if (metode === 'in') k.filtre[String(arg[0])] = (arg[1] as unknown[]).map(String).sort();
        else if (metode !== 'order') k.filtre[String(metode)] = arg;
        return q;
      };
    },
  });
  return q;
}

vi.mock('../../supabase', () => ({
  supabase: {
    from: (tabel: string) => kaede(tabel),
    // Koordinaternes kolonner bestemmer databasefunktionen, ikke klienten; dem sammenligner SQL-testen.
    rpc: (navn: string) => { rpc.push(navn); return Promise.resolve({ data: fuld.koordinater, error: null }); },
  },
}));

// Her prøves tabelvejen (slaegtTabeller.ts). De to samlede kald svarer med de samme felter; det prøver slaegtSamlet.test.ts og SQL-testen.
vi.mock('../slaegtSamlet', () => ({ hentSlaegtSamlet: async () => null }));
const { loadModel } = await import('../model');

afterEach(() => { vi.restoreAllMocks(); });

test('loadModel beder om præcis de kolonner og filtre, kredsens facitfil er lavet med', async () => {
  for (const [felt, o] of Object.entries(OPSLAG)) expect(o.raekker.length, `facitfilen har ingen rækker for ${felt}`).toBeGreaterThan(0);
  const advarsler = vi.spyOn(console, 'warn').mockImplementation(() => {});

  await loadModel();

  // Facitfilens særtilfælde giver disse to advarsler; alle andre betyder, at et kald faldt tilbage til tomt.
  const ventede = ['[samme_som] karantæne', '[lineage] uafklaret legacy-kildekoordinat'];
  expect(advarsler.mock.calls.map(([besked]) => String(besked)).filter((x) => !ventede.some((v) => x.startsWith(v)))).toEqual([]);
  expect(rpc).toEqual(['public_person_source_coordinates_samlet']);
  const bedtOm = Object.fromEntries(kald.flatMap((k) => { const f = feltFor(k); return f ? [[f, k.kolonner]] : []; }));
  expect(bedtOm).toEqual(Object.fromEntries(Object.entries(OPSLAG).map(([felt, o]) => [felt, o.kolonner])));
  // Et kald, kredsen ikke har: enten skal kredsen have det med, eller også skrives det her med en grund.
  const uden = kald.filter((k) => !feltFor(k)).map(({ tabel, filtre }) => ({ tabel, filtre })).sort((a, b) => a.tabel.localeCompare(b.tabel));
  expect(uden).toEqual([
    { tabel: 'estate', filtre: {} }, // godserne bruges af kortet og godslisten
    { tabel: 'fact', filtre: { subjekt_type: 'lineage', faktatype: 'navneform' } }, // skrivemåder bruges af søgningen og slægtens side
  ]);
});
