// #444 §3: opstartens tolerante kald får ét genforsøg, før de falder tilbage til tomt. Forbillede: web's
// modelGenforsoeg.test.ts. Falske timere: loadFromSupabase får ingen test-kun-indgang, og ventetiden kan måles.

// Seks forskellige opslag går mod »relation«, så de tælles hver for sig (kendes på filtrene).
const mockStat = {
  hentet: {} as Record<string, number>, fejl: {} as Record<string, { gange: number; code?: string }>,
  // Koordinaterne (samlet-RPC'en) tælles for sig, så tabeltællingen ovenfor ikke ændres.
  koord: { hentet: 0, gange: 0, code: undefined as string | undefined },
};

jest.mock('../../lib/supabase', () => {
  const TABELLER: Record<string, unknown[]> = {
    person: [{ id: 1, visning_navn: 'Eksempel Person', visning_foedt: '1600', visning_doed: null, koen: 'mand', privat: false }],
    personRelationer: [{ id: 2, subjekt_type: 'person', subjekt_id: 1, objekt_type: 'organisation', objekt_id: 9, rolle: 'medlem', periode_raw: null, kvalifikator: null }],
    organisation: [{ id: 9, navn: 'Opdigtet Selskab', slags: 'selskab' }],
    media: [{ id: 4, slags: 'foto', titel: 'Opdigtet Billede', storage_path: 'fuld.jpg', upload_status: 'klar', maa_publiceres: true }],
    mediaRelationer: [{ subjekt_type: 'media', subjekt_id: 4, objekt_type: 'coat_of_arms', objekt_id: 8, rolle: 'afbildet', periode_raw: null, kvalifikator: null }],
    media_variant: [{ media_id: 4, tier: 'thumb', storage_path: 'lille.jpg' }],
    lineage: [{ id: 1, source_id: 1, kode: 'I', navn: 'Opdigtet Linje', canonical_label: null, slaegt_id: 1, slaegtsnavn: 'Eksempel', parent_lineage_id: null }],
    lineage_scheme: [{ id: 5, slaegt_id: 1, source_id: 1, kind: 'stamtavle' }],
    lineage_scheme_entry: [{ id: 6, scheme_id: 5, code: 'I', label: 'I' }],
    lineage_scheme_entry_lineage: [{ entry_id: 6, lineage_id: 1, relation_kind: 'canonical' }],
    source: [{ id: 1, slags: 'DAA-udgave', titel: 'Opdigtet Aarbog', udgave: '1900', aar: 1900, ekstern: false }],
    coat_of_arms: [{ id: 8, blasonering: 'Opdigtet våben', note: null }],
    vaabenkoblinger: [{ subjekt_type: 'slaegt', subjekt_id: 1, objekt_type: 'coat_of_arms', objekt_id: 8, rolle: 'vaaben' }],
    slaegt: [{ id: 1, slug: 'eksempel' }],
    postmarkering: [{ subjekt_id: 1, objekt_id: 2, rolle: 'fejlpost_af' }],
  };
  const KOORD = {
    person_id: 1, source_id: 1, legacy_line_code: 'I', printed_number: 15, printed_number_label: '15',
    generation_local: 3, generation_global: 7, kuld_label: null, provenance_kind: 'placement', printed_page: null,
  };

  const lav = (tabel: string) => {
    const filtre: Record<string, unknown> = {};
    const navn = () => {
      if (tabel !== 'relation') return tabel;
      const rolle = filtre.rolle;
      const roller = Array.isArray(rolle) ? rolle : [rolle];
      if (roller.includes('fejlpost_af')) return 'postmarkering';
      if (roller.includes('sammenlagt_i')) return 'godsRelationer';
      if (rolle === 'samme_som') return 'sammeSom';
      if (rolle === 'vaaben') return 'vaabenkoblinger';
      if (filtre.subjekt_type === 'media') return 'mediaRelationer';
      return 'personRelationer';
    };
    const svar = () => {
      const n = navn();
      mockStat.hentet[n] = (mockStat.hentet[n] ?? 0) + 1;
      const f = mockStat.fejl[n];
      if (f && f.gange > 0) {
        f.gange--;
        return { data: null, error: { ...(f.code ? { code: f.code } : {}), message: 'opdigtet fejl' } };
      }
      return { data: TABELLER[n] ?? [], error: null };
    };
    const q: Record<string, unknown> = {};
    for (const m of ['select', 'or', 'order', 'not', 'is']) q[m] = () => q;
    q.eq = (k: string, v: unknown) => { filtre[k] = v; return q; };
    q.in = (k: string, v: unknown[]) => { filtre[k] = v; return q; };
    q.range = async (a: number, b: number) => {
      const s = svar();
      return s.error ? s : { data: (s.data as unknown[]).slice(a, b + 1), error: null };
    };
    q.then = (res: (v: unknown) => unknown, rej?: (e: unknown) => unknown) => Promise.resolve(svar()).then(res, rej);
    return q;
  };
  return {
    supabaseEnabled: true,
    supabase: {
      from: lav,
      auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe() {} } } }) },
      rpc: async (fn: string) => {
        if (fn === 'public_person_source_coordinates_samlet') {
          const k = mockStat.koord;
          k.hentet++;
          if (k.gange > 0) {
            k.gange--;
            return { data: null, error: { ...(k.code ? { code: k.code } : {}), message: 'opdigtet fejl' } };
          }
          return { data: [KOORD], error: null };
        }
        return { data: fn === 'public_haendelse_feed' ? { rows: [], narrativer: [], sources: [], naeste: null } : [], error: null };
      },
    },
    sessionsloesKlient: () => null,
  };
});

import { loadFromSupabase, type LoadResult } from '../load';

async function indlaes(): Promise<LoadResult> {
  const p = loadFromSupabase();
  await jest.advanceTimersByTimeAsync(500);
  return p;
}

const linje = (r: LoadResult) => r.udgaveLag.lineage.byPerson['1']?.[0] ?? '';

// Pr. kald: hvad der ses på resultatet, når data er med, og console.warn-teksten fra det endelige fald (null = tavst).
const KALD: { navn: string; fald: string | null; harData: (r: LoadResult) => boolean }[] = [
  { navn: 'personRelationer', fald: 'person-relationer utilgængelige', harData: (r) => (r.aux.officesBy['1']?.length ?? 0) === 1 },
  { navn: 'media_variant', fald: null, harData: (r) => JSON.stringify(r.aux).includes('lille.jpg') },
  { navn: 'lineage', fald: 'lineage utilgængelig', harData: (r) => JSON.stringify(r.udgaveLag.lineage).includes('Opdigtet Linje') },
  { navn: 'lineage_scheme', fald: 'lineage_scheme utilgængelig', harData: (r) => linje(r).endsWith(':scheme:6') },
  { navn: 'lineage_scheme_entry', fald: 'lineage_scheme_entry utilgængelig', harData: (r) => linje(r).endsWith(':scheme:6') },
  { navn: 'lineage_scheme_entry_lineage', fald: 'lineage_scheme_entry_lineage utilgængelig', harData: (r) => linje(r).endsWith(':scheme:6') },
  { navn: 'coat_of_arms', fald: null, harData: (r) => r.aux.vaaben.length === 1 },
  // null-faldet skjuler alle våben; en tom liste ville have vist dem uden koblinger.
  { navn: 'vaabenkoblinger', fald: 'våbenkoblinger utilgængelige', harData: (r) => r.aux.vaaben.length === 1 && r.aux.vaabenKoblinger.length === 1 },
  { navn: 'slaegt', fald: 'slægter utilgængelige', harData: (r) => r.aux.slaegtIdBySlug.eksempel === '1' },
  { navn: 'postmarkering', fald: 'postmarkeringer utilgængelige', harData: (r) => (r.udgaveLag.postMarkeringer?.length ?? 0) > 0 },
];

let warn: jest.SpyInstance;
const advarsler = (): string[] => warn.mock.calls.map((c: unknown[]) => String(c[0]));
const faldAdvarsler = (fald: string) => advarsler().filter((t) => t.startsWith(`[loadFromSupabase] ${fald}`));

beforeEach(() => {
  mockStat.hentet = {};
  mockStat.fejl = {};
  mockStat.koord = { hentet: 0, gange: 0, code: undefined };
  jest.useFakeTimers();
  warn = jest.spyOn(console, 'warn').mockImplementation(() => {});
});
afterEach(() => { jest.useRealTimers(); warn.mockRestore(); });

async function alleKaldTalt(): Promise<Record<string, number>> {
  await loadFromSupabase();
  const tal = { ...mockStat.hentet };
  mockStat.hentet = {};
  return tal;
}

test('alt lykkes → ét kald pr. opslag, ingen ventetid og ingen advarsler', async () => {
  const r = await loadFromSupabase();
  for (const { navn, harData } of KALD) {
    expect([navn, mockStat.hentet[navn]]).toEqual([navn, 1]);
    expect([navn, harData(r)]).toEqual([navn, true]);
  }
  expect(mockStat.hentet).toMatchObject({ person: 1, family_member: 1, source: 1, sammeSom: 1, godsRelationer: 1 });
  expect(jest.getTimerCount()).toBe(0);
  expect(warn).not.toHaveBeenCalled();
});

describe.each([['57014', '57014'], ['uden kode', undefined]])('forbigående fejl (%s)', (_, code) => {
  it.each(KALD)('$navn: én fejl → data er med, og kun det kald gentages', async ({ navn, fald, harData }) => {
    const uden = await alleKaldTalt();
    mockStat.fejl[navn] = { gange: 1, code };
    const r = await indlaes();
    expect(harData(r)).toBe(true);
    expect(mockStat.hentet).toEqual({ ...uden, [navn]: 2 });
    if (fald) expect(faldAdvarsler(fald)).toHaveLength(0);
  });
});

it.each(KALD)('$navn: to fejl → samme tilbagefald som før, præcis to forsøg', async ({ navn, fald, harData }) => {
  const uden = await alleKaldTalt();
  mockStat.fejl[navn] = { gange: 2, code: '57014' };
  const r = await indlaes();
  expect(r.db.persons).toHaveLength(1);
  expect(harData(r)).toBe(false);
  expect(mockStat.hentet).toEqual({ ...uden, [navn]: 2 });
  // harData skelner ikke null fra [] her: null-faldet skjuler selve våbnene.
  if (navn === 'vaabenkoblinger') expect(r.aux.vaaben).toEqual([]);
  if (fald) expect(faldAdvarsler(fald)).toHaveLength(1);
});

it.each(['42P01', '42703', 'PGRST205', 'PGRST204', '42501'])('%s kan ikke gå over → ét forsøg, ingen ventetid', async (code) => {
  for (const { navn } of KALD) mockStat.fejl[navn] = { gange: 2, code };
  const r = await loadFromSupabase(); // falske timere: en ventetid ville få testen til at hænge
  for (const { navn, fald } of KALD) {
    expect([navn, mockStat.hentet[navn]]).toEqual([navn, 1]);
    if (fald) expect(faldAdvarsler(fald)).toHaveLength(1);
  }
  expect(r.db.persons).toHaveLength(1);
});

it('venter 500 ms før genforsøget, og kaldene venter parallelt', async () => {
  for (const { navn } of KALD) mockStat.fejl[navn] = { gange: 1, code: '57014' };
  const p = loadFromSupabase();
  await jest.advanceTimersByTimeAsync(499);
  for (const { navn } of KALD) expect([navn, mockStat.hentet[navn]]).toEqual([navn, 1]);
  await jest.advanceTimersByTimeAsync(1);
  for (const { navn } of KALD) expect([navn, mockStat.hentet[navn]]).toEqual([navn, 2]);
  await p;
});

// #444 §3: LoadResult.ufuldstaendig fortæller appen, at et tolerant kald endte i tilbagefaldet af en fejl, der kan gå over.
const FLAG_KALD = ['koordinater', ...KALD.map((k) => k.navn)];
function fejl(navn: string, gange: number, code: string) {
  if (navn === 'koordinater') mockStat.koord = { hentet: 0, gange, code };
  else mockStat.fejl[navn] = { gange, code };
}
const forsoeg = (navn: string) => (navn === 'koordinater' ? mockStat.koord.hentet : mockStat.hentet[navn]);

describe('ufuldstændig indlæsning', () => {
  it('alt lykkes → ikke sat', async () => {
    expect((await indlaes()).ufuldstaendig).toBe(false);
  });

  it.each(FLAG_KALD)('%s: to forbigående fejl → sat', async (navn) => {
    fejl(navn, 2, '57014');
    const r = await indlaes();
    expect(forsoeg(navn)).toBe(2);
    expect(r.ufuldstaendig).toBe(true);
  });

  it.each(FLAG_KALD)('%s: varig fejl (42P01) → ikke sat', async (navn) => {
    fejl(navn, 2, '42P01');
    expect((await indlaes()).ufuldstaendig).toBe(false);
  });

  it.each(FLAG_KALD)('%s: én fejl og derefter succes → ikke sat', async (navn) => {
    fejl(navn, 1, '57014');
    const r = await indlaes();
    expect(forsoeg(navn)).toBe(2);
    expect(r.ufuldstaendig).toBe(false);
  });
});
