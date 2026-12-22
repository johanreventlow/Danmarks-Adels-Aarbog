// #687: personsidens faktumlinje får stedet fra fact.sted_id → place (+ fact_steddetalje). Tolerant: enhver fejl
// giver {} og dermed linjer uden sted, aldrig en afvist person. Opdigtede data.
import { beforeEach, describe, expect, it, vi } from 'vitest';

const fakt = { data: [] as unknown[], error: null as unknown };
const detalje = { data: [] as unknown[], error: null as unknown };
const place = { data: [] as unknown[], error: null as unknown, kald: [] as unknown[][], kast: false };
const factKald: { select?: string; filtre: unknown[][] } = { filtre: [] };
let udenNot = false;
let kastVedFact = false;

function table(name: string) {
  const res = () => (name === 'fact' ? fakt : name === 'fact_steddetalje' ? detalje : name === 'place' ? place : { data: [], error: null });
  const q: Record<string, unknown> = {};
  const chain = () => q;
  for (const m of ['is', 'order', 'range', 'limit']) q[m] = chain;
  q.select = (s: string) => { if (name === 'fact') factKald.select = s; return q; };
  q.eq = (...a: unknown[]) => { if (name === 'fact') factKald.filtre.push(['eq', ...a]); return q; };
  q.in = (...a: unknown[]) => { if (name === 'fact') factKald.filtre.push(['in', ...a]); if (name === 'place') place.kald.push(a); return q; };
  if (!(name === 'fact' && udenNot)) q.not = (...a: unknown[]) => { if (name === 'fact') factKald.filtre.push(['not', ...a]); return q; };
  q.then = (ok: (v: unknown) => unknown, ko: (e: unknown) => unknown) => {
    if (name === 'place' && place.kast) return Promise.reject(new Error('net')).then(ok, ko);
    if (name === 'fact' && kastVedFact) return Promise.reject(new Error('boom')).then(ok, ko);
    return Promise.resolve(res()).then(ok, ko);
  };
  return q;
}
vi.mock('../../supabase', () => ({
  supabase: {
    from: (n: string) => table(n),
    rpc: (n: string) => {
      if (n === 'narrative_record_contract_version') return Promise.resolve({ data: 2, error: null });
      if (n === 'public_person_facts') return Promise.resolve({ data: [FAKTUM], error: null });
      return Promise.resolve({ data: [], error: null });
    },
  },
}));
vi.mock('../media', () => ({ fetchPersonMedia: async () => [], fetchObjectMedia: async () => [] }));
const { fetchPersonDetail } = await import('../public');

const FAKTUM = { person_id: 1, fact_id: 7, faktatype: 'begravelse', conclusion_status: 'afklaret', assertion_id: 70, chosen: true, vaerdi_tekst: null, date_raw: '29. juni 1700', date_min: null, date_max: null, date_qualifier: null, date_certainty: null, source_id: null, source_label: null, side: null, record_ref: null, record_label: null, citation_label: null };

beforeEach(() => {
  fakt.data = [{ id: 7, sted_id: 3, place: { navn: 'Testrup Kirke', type: 'bygning' } }, { id: 8, sted_id: 4, place: null }];
  fakt.error = null;
  detalje.data = [{ fact_id: 7, detalje: 'koret' }]; detalje.error = null;
  place.data = []; place.error = null; place.kald = []; place.kast = false;
  factKald.select = undefined; factKald.filtre = [];
  udenNot = false; kastVedFact = false;
  vi.spyOn(console, 'warn').mockImplementation(() => undefined);
});

describe('fetchPersonDetail: stedForFakta (#687)', () => {
  it('henter steder og detaljer med den aftalte select-streng og sætter stedForFakta', async () => {
    const d = await fetchPersonDetail('1', ['1', '2']);
    expect(factKald.select).toBe('id,sted_id,faktatype,place:sted_id(navn,type,parent_id)');
    expect(factKald.filtre).toEqual([['eq', 'subjekt_type', 'person'], ['in', 'subjekt_id', [1, 2]], ['not', 'sted_id', 'is', null]]);
    expect(d.faktaInput?.stedForFakta).toEqual({ '7': { stedId: 3, navn: 'Testrup Kirke', detalje: 'koret' } });
    expect(d.stederUkendt).toBe(false);
  });
  it('fejl i fact-opslaget → {} og personen afvises ikke', async () => {
    fakt.error = { message: 'timeout', code: '57014' };
    const d = await fetchPersonDetail('1');
    expect(d.faktaInput?.stedForFakta).toEqual({});
    expect(d.factsError).toBe(false);
    expect(d.stederUkendt).toBe(true); // {} betyder her ikke »ingen steder«
  });
  it('en asynkron fejl → {}', async () => {
    kastVedFact = true;
    expect((await fetchPersonDetail('1')).faktaInput?.stedForFakta).toEqual({});
  });
  it('en synkron fejl (mock uden .not) → {}, ikke et afvist Promise.all', async () => {
    udenNot = true;
    expect((await fetchPersonDetail('1')).faktaInput?.stedForFakta).toEqual({});
  });
  it('#731: to steder af samme type giver forfaedre fra place-opslaget', async () => {
    fakt.data = [
      { id: 7, sted_id: 3, faktatype: 'død', place: { navn: 'Testrup', type: 'by', parent_id: 20 } },
      { id: 8, sted_id: 4, faktatype: 'død', place: { navn: 'Nedby', type: 'by', parent_id: 21 } },
    ];
    detalje.data = [];
    place.data = [{ id: 20, parent_id: 30 }, { id: 21, parent_id: 30 }, { id: 30, parent_id: null }];
    const k = (await fetchPersonDetail('1')).faktaInput?.stedForFakta;
    expect(k?.['7']?.forfaedre).toEqual([20, 30]);
    expect(k?.['8']?.forfaedre).toEqual([21, 30]);
    expect(place.kald[0]).toEqual(['id', [20, 21]]);
  });
  it.each(['fejl', 'kast'] as const)('#731: place-opslaget fejler (%s) → stederne med kaedeUkendt, ikke {}', async (art) => {
    fakt.data = [
      { id: 7, sted_id: 3, faktatype: 'død', place: { navn: 'Testrup', type: 'by', parent_id: 20 } },
      { id: 8, sted_id: 4, faktatype: 'død', place: { navn: 'Nedby', type: 'by', parent_id: 21 } },
    ];
    detalje.data = [];
    if (art === 'fejl') place.error = { message: 'timeout' }; else place.kast = true;
    const d = await fetchPersonDetail('1');
    expect(d.faktaInput?.stedForFakta).toEqual({
      '7': { stedId: 3, navn: 'Testrup', detalje: null, faktatype: 'død', parentId: 20, kaedeUkendt: true },
      '8': { stedId: 4, navn: 'Nedby', detalje: null, faktatype: 'død', parentId: 21, kaedeUkendt: true },
    });
    expect(d.factsError).toBe(false);
  });
  it('fejl i detaljeopslaget giver steder uden detalje', async () => {
    detalje.error = { message: 'boom' };
    expect((await fetchPersonDetail('1')).faktaInput?.stedForFakta).toEqual({ '7': { stedId: 3, navn: 'Testrup Kirke', detalje: null } });
  });
});
