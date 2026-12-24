// #444 §3: opstartens tolerante kald får ét genforsøg, før de falder tilbage til tomt.
// Falske timere (i stedet for en ventetids-parameter på loadModel): produktionskoden får ingen test-kun-indgang,
// og testene kan samtidig måle, at ventetiden er 500 ms, og at der ingen er, når alt går godt.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

const stat = vi.hoisted(() => ({
  hentet: {} as Record<string, number>,
  fejl: {} as Record<string, { gange: number; code: string }>,
}));

const TABELLER: Record<string, unknown[]> = {
  person: [{ id: 1, visning_navn: 'Eksempel Person', visning_fuldt_navn: 'Eksempel Person', visning_foedt: null, visning_doed: null, visning_titel: null, koen: 'mand', privat: false }],
  lineage: [{ id: 1, source_id: 1, kode: 'I', navn: 'Opdigtet Linje', canonical_label: null, slaegt_id: 1, slaegtsnavn: 'Eksempel', parent_lineage_id: null }],
  lineage_scheme: [{ id: 5, slaegt_id: 1, source_id: 1, kind: 'stamtavle' }],
  lineage_scheme_entry: [{ id: 6, scheme_id: 5, code: 'I', label: 'I' }],
  lineage_scheme_entry_lineage: [{ entry_id: 6, lineage_id: 1, relation_kind: 'canonical' }],
  source: [{ id: 1, slags: 'DAA-udgave', titel: 'Opdigtet Aarbog', udgave: '1900', aar: 1900, ekstern: false }],
  estate: [{ id: 3, navn: 'Opdigtet Gods', slags: 'gods', sted_id: 7, godssted_id: null }],
  place: [{ id: 7, navn: 'Opdigtet Sogn', lat: 55, lon: 11, parent_id: null, type: 'sogn', koord_sikkerhed: null }],
  postmarkering: [{ subjekt_id: 1, objekt_id: 2, rolle: 'fejlpost_af' }],
};
const KOORD = {
  person_id: 1, source_id: 1, legacy_line_code: 'I', printed_number: 15, printed_number_label: '15',
  generation_local: 3, generation_global: 7, kuld_label: null, provenance_kind: 'placement', printed_page: null,
};

// »relation« bruges til flere ting; postmarkeringerne tælles for sig (kendes på rolle-filteret).
function kaede(tabel: string, faste?: unknown[]) {
  let navn = tabel;
  const svar = () => {
    stat.hentet[navn] = (stat.hentet[navn] ?? 0) + 1;
    const f = stat.fejl[navn];
    if (f && f.gange > 0) {
      f.gange--;
      return { data: null, error: { code: f.code, message: 'opdigtet fejl' } };
    }
    return { data: faste ?? TABELLER[navn] ?? [], error: null };
  };
  const q: Record<string, unknown> = {};
  for (const m of ['select', 'eq', 'or', 'order', 'not', 'is']) q[m] = () => q;
  q.in = (_k: string, v: unknown[]) => { if (navn === 'relation' && v.includes('henviser_til')) navn = 'postmarkering'; return q; };
  q.range = async (a: number, b: number) => {
    const s = svar();
    return s.error ? s : { data: (s.data as unknown[]).slice(a, b + 1), error: null };
  };
  q.then = (res: (v: unknown) => unknown, rej?: (e: unknown) => unknown) => Promise.resolve(svar()).then(res, rej);
  return q;
}

vi.mock('../../supabase', () => ({
  supabase: {
    from: (t: string) => kaede(t),
    rpc: (fn: string) => kaede('rpc', fn === 'public_person_source_coordinates_samlet' ? [KOORD] : []),
  },
}));

// Tabelvejen (slaegtTabeller.ts) og de små tabeller. De to samlede kald og deres eget genforsøg prøves i slaegtSamlet.test.ts.
vi.mock('../slaegtSamlet', () => ({ hentSlaegtSamlet: async () => null }));
await import('../slaegtTabeller'); // hentes først ved brug; her på forhånd, så de falske timere ikke venter på filen
const { loadModel } = await import('../model');
type Model = Awaited<ReturnType<typeof loadModel>>;

async function indlaes(): Promise<Model> {
  const p = loadModel();
  await vi.advanceTimersByTimeAsync(500);
  return p;
}

// Pr. kald: hvad der ses på modellen, når data er med, og console.warn-teksten fra det endelige fald.
const KALD: { tabel: string; fald: string; harData: (m: Model) => boolean | Promise<boolean> }[] = [
  { tabel: 'lineage', fald: 'lineage utilgængelig', harData: (m) => JSON.stringify(m.lineage).includes('Opdigtet Linje') },
  { tabel: 'lineage_scheme', fald: 'lineage schemes utilgængelige', harData: (m) => m.lineage!.byPerson['1'][0].endsWith(':scheme:6') },
  { tabel: 'lineage_scheme_entry', fald: 'lineage scheme entries utilgængelige', harData: (m) => m.lineage!.byPerson['1'][0].endsWith(':scheme:6') },
  { tabel: 'lineage_scheme_entry_lineage', fald: 'lineage scheme mapping utilgængelig', harData: (m) => m.lineage!.byPerson['1'][0].endsWith(':scheme:6') },
  { tabel: 'source', fald: 'source utilgængelig', harData: (m) => JSON.stringify(m.sourcesBy).includes('Opdigtet Aarbog') },
  { tabel: 'estate', fald: 'estate utilgængelig', harData: async (m) => Boolean((await m.loadGeo!()).geo.byEstate['3']) },
  { tabel: 'postmarkering', fald: 'postmarkeringer utilgængelige', harData: (m) => (m.postMarkeringer?.length ?? 0) > 0 },
];

let warn: ReturnType<typeof vi.spyOn>;
const advarsler = (): string[] => warn.mock.calls.map((c: unknown[]) => String(c[0]));

beforeEach(() => {
  stat.hentet = {};
  stat.fejl = {};
  vi.useFakeTimers();
  warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
});
afterEach(() => { vi.useRealTimers(); warn.mockRestore(); });

describe('loadModel: ét genforsøg for de tolerante opstartskald (#444 §3)', () => {
  it.each(KALD)('$tabel: én forbigående fejl → data er med', async ({ tabel, fald, harData }) => {
    stat.fejl[tabel] = { gange: 1, code: '57014' };
    const model = await indlaes();
    expect(await harData(model)).toBe(true);
    expect(stat.hentet[tabel]).toBe(2);
    expect(advarsler().some((t) => t.includes(fald))).toBe(false);
  });

  it.each(KALD)('$tabel: to fejl → modellen indlæses uden data, præcis to forsøg', async ({ tabel, fald, harData }) => {
    stat.fejl[tabel] = { gange: 2, code: '57014' };
    const model = await indlaes();
    expect(await harData(model)).toBe(false);
    expect(stat.hentet[tabel]).toBe(2);
    expect(advarsler().filter((t) => t.includes(fald))).toHaveLength(1);
  });

  it.each(['42P01', '42703', 'PGRST205', 'PGRST204', '42501'])('%s kan ikke gå over → ét forsøg, ingen ventetid', async (code) => {
    for (const { tabel } of KALD) stat.fejl[tabel] = { gange: 2, code };
    const model = await loadModel(); // falske timere: en ventetid ville få testen til at hænge
    for (const { tabel, fald } of KALD) {
      expect(stat.hentet[tabel], tabel).toBe(1);
      expect(advarsler().filter((t) => t.includes(fald)), tabel).toHaveLength(1);
    }
    expect(model.persons).toHaveLength(1);
  });

  it('venter 500 ms før genforsøget, og kaldene venter parallelt', async () => {
    for (const { tabel } of KALD) stat.fejl[tabel] = { gange: 1, code: '57014' };
    const p = loadModel();
    await vi.advanceTimersByTimeAsync(499);
    for (const { tabel } of KALD) expect(stat.hentet[tabel], tabel).toBe(1);
    await vi.advanceTimersByTimeAsync(1);
    for (const { tabel } of KALD) expect(stat.hentet[tabel], tabel).toBe(2);
    await p;
  });

  it('alt lykkes → ét kald pr. tabel, ingen ventetid og ingen advarsler', async () => {
    await loadModel();
    for (const { tabel } of KALD) expect(stat.hentet[tabel], tabel).toBe(1);
    expect(stat.hentet).toMatchObject({ person: 1, family_member: 1, relation: 1 });
    expect(vi.getTimerCount()).toBe(0);
    expect(warn).not.toHaveBeenCalled();
  });
});

// #444 §3, del 2: modellen siger, om et af opstartens tolerante kald endte i sit tilbagefald, så siden kan sige det.
// Koordinaterne hentes med RPC (»rpc« i tællingen) og har deres eget genforsøg efter 300 ms.
describe('loadModel: ufuldstaendig, når et tolerant kald faldt tilbage til tomt (#444 §3)', () => {
  const ALLE = [{ tabel: 'rpc' }, ...KALD.map(({ tabel }) => ({ tabel }))];

  it.each(ALLE)('$tabel: to forbigående fejl → sat', async ({ tabel }) => {
    stat.fejl[tabel] = { gange: 2, code: '57014' };
    expect((await indlaes()).ufuldstaendig).toBe(true);
    expect(stat.hentet[tabel]).toBe(2);
  });

  it.each(ALLE)('$tabel: varig fejl (42P01) → ikke sat, beskeden må ikke stå permanent', async ({ tabel }) => {
    stat.fejl[tabel] = { gange: 2, code: '42P01' };
    const model = await indlaes();
    expect(stat.fejl[tabel].gange).toBeLessThan(2); // fejlen blev faktisk ramt
    expect(model.ufuldstaendig).toBeFalsy();
  });

  it.each(ALLE)('$tabel: én fejl og derefter succes → ikke sat', async ({ tabel }) => {
    stat.fejl[tabel] = { gange: 1, code: '57014' };
    const model = await indlaes();
    expect(stat.hentet[tabel]).toBe(2);
    expect(model.ufuldstaendig).toBeFalsy();
  });

  it('alt lykkes → ikke sat', async () => {
    expect((await loadModel()).ufuldstaendig).toBeFalsy();
  });
});
