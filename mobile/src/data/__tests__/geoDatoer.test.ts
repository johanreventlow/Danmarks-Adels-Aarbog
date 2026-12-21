import type { supabase } from '../../lib/supabase';
import { hentGeoDatoer, hentGeoDetaljer, hentGeoEjerskaber } from '../geoDatoer';

const dato = {
  date_min: '1710-01-01', date_max: '1710-12-31',
  date_qualifier: null, date_certainty: null, date_raw: '1710',
};
const ejerperiode = {
  ejerperiode_start_min: '1710-01-01', ejerperiode_start_max: null,
  ejerperiode_end_min: null, ejerperiode_end_max: null, ejerperiode_type: null,
};

function klient(fejl?: 'conclusion' | 'assertion' | 'relation' | 'fact_steddetalje') {
  const kald: { tabel: string; kolonner: string; filtre: Record<string, unknown> }[] = [];
  const from = (tabel: string) => {
    const kaldet = { tabel, kolonner: '', filtre: {} as Record<string, unknown> };
    kald.push(kaldet);
    const filter = (navn: string, vaerdi: unknown) => { kaldet.filtre[navn] = vaerdi; return query; };
    const query = {
      select: (kolonner: string) => { kaldet.kolonner = kolonner; return query; },
      eq: filter,
      in: filter,
      order: () => query,
      range: async () => {
        if (tabel === fejl) return { data: null, error: { code: '57014' } };
        if (tabel === 'conclusion') return {
          data: (kaldet.filtre.target_id as string[]).map((id) => ({
            target_id: id, valgt_assertion_id: String(Number(id) + 500), status: 'omstridt',
          })),
        };
        if (tabel === 'fact_steddetalje') return {
          data: (kaldet.filtre.fact_id as string[]).map((id) => ({
            fact_id: Number(id), detalje: id === '2' ? '  ' : id === '3' ? null : 'koret',
          })),
        };
        if (tabel === 'assertion') return { data: (kaldet.filtre.id as string[]).map((id) => ({ id, ...dato })) };
        if (tabel === 'relation') return { data: [{ id: 1, subjekt_id: 2, objekt_id: 3, ...ejerperiode }] };
        return { data: [] };
      },
    };
    return query;
  };
  return { sb: { from } as unknown as NonNullable<typeof supabase>, kald };
}

afterEach(() => jest.restoreAllMocks());

it('henter 450 id’er i bidder og knytter valgte datoer til fakta', async () => {
  const { sb, kald } = klient();
  const ids = Array.from({ length: 450 }, (_, i) => i + 1);
  const resultat = await hentGeoDatoer(sb, [...ids, 1]);
  expect(Object.keys(resultat)).toHaveLength(450);
  expect(resultat['450']).toEqual({ ...dato, omstridt: true });
  const konkl = kald.filter((k) => k.tabel === 'conclusion');
  const tekstIds = ids.map(String);
  expect(konkl.map((k) => k.filtre.target_id)).toEqual([tekstIds.slice(0, 200), tekstIds.slice(200, 400), tekstIds.slice(400)]);
  for (const k of konkl) expect(k.filtre).toMatchObject({ target_type: 'fact', status: ['afklaret', 'omstridt'] });
  const assertions = kald.filter((k) => k.tabel === 'assertion');
  expect(assertions.map((k) => (k.filtre.id as string[]).length)).toEqual([200, 200, 50]);
  for (const k of assertions) expect(k.kolonner).toBe('id,date_min,date_max,date_qualifier,date_certainty,date_raw');
});

it('springer datoopslaget over uden fakta', async () => {
  const { sb, kald } = klient();
  expect(await hentGeoDatoer(sb, [])).toEqual({});
  expect(kald).toEqual([]);
});

it('henter person→gods-besiddelser med ejerperioder og navngiver dem', async () => {
  const { sb, kald } = klient();
  expect(await hentGeoEjerskaber(sb)).toEqual([{ relationId: '1', personId: '2', estateId: '3', ...ejerperiode }]);
  const [k] = kald;
  expect(k.tabel).toBe('relation');
  expect(k.kolonner).toBe('id,subjekt_id,objekt_id,ejerperiode_start_min,ejerperiode_start_max,ejerperiode_end_min,ejerperiode_end_max,ejerperiode_type');
  expect(k.filtre).toMatchObject({ subjekt_type: 'person', objekt_type: 'estate', rolle: expect.arrayContaining(['ejer']) });
});

it('tåler fejl i ejerskaberne og logger en advarsel', async () => {
  const warn = jest.spyOn(console, 'warn').mockImplementation(() => {});
  expect(await hentGeoEjerskaber(klient('relation').sb)).toEqual([]);
  expect(warn).toHaveBeenCalledWith(expect.stringContaining('Ejerskaber'), expect.anything());
});

it.each(['conclusion', 'assertion'] as const)('tåler fejl i %s og logger en advarsel', async (tabel) => {
  const warn = jest.spyOn(console, 'warn').mockImplementation(() => {});
  const { sb } = klient(tabel);
  expect(await hentGeoDatoer(sb, [1])).toEqual({});
  expect(warn).toHaveBeenCalledTimes(1);
});

it('henter stedsdetaljer samtidig i bidder à 200 og udelader tomme detaljer', async () => {
  const { sb, kald } = klient();
  const ids = Array.from({ length: 450 }, (_, i) => i + 1);
  const resultat = hentGeoDetaljer(sb, [...ids, '1']);
  const tekstIds = ids.map(String);
  expect(kald).toEqual([tekstIds.slice(0, 200), tekstIds.slice(200, 400), tekstIds.slice(400)].map((bid) => ({
    tabel: 'fact_steddetalje', kolonner: 'fact_id,detalje', filtre: { fact_id: bid },
  })));
  const detaljer = await resultat;
  expect(Object.keys(detaljer)).toHaveLength(448);
  expect(detaljer).toMatchObject({ '1': 'koret', '450': 'koret' });
  expect(detaljer['2']).toBeUndefined();
  expect(detaljer['3']).toBeUndefined();
});

it('springer detaljeopslaget over uden fakta', async () => {
  const { sb, kald } = klient();
  expect(await hentGeoDetaljer(sb, [])).toEqual({});
  expect(kald).toEqual([]);
});

it('tåler fejl i stedsdetaljerne og logger en advarsel', async () => {
  const warn = jest.spyOn(console, 'warn').mockImplementation(() => {});
  expect(await hentGeoDetaljer(klient('fact_steddetalje').sb, [1])).toEqual({});
  expect(warn).toHaveBeenCalledWith(expect.stringContaining('Stedsdetaljer'), expect.anything());
});
