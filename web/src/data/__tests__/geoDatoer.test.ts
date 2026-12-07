import { afterEach, expect, it, vi } from 'vitest';
import type { supabase } from '../../supabase';
import { hentGeoDatoer, hentGeoEjerskaber } from '../geoDatoer';

const dato = {
  date_min: '1710-01-01', date_max: '1710-12-31',
  date_qualifier: null, date_certainty: null, date_raw: '1710',
};
const ejerperiode = {
  ejerperiode_start_min: '1710-01-01', ejerperiode_start_max: null,
  ejerperiode_end_min: null, ejerperiode_end_max: null, ejerperiode_type: null,
};

function klient(fejl?: 'conclusion' | 'assertion' | 'relation') {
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
        if (tabel === 'assertion') return { data: (kaldet.filtre.id as string[]).map((id) => ({ id, ...dato })) };
        return { data: [{ id: 1, subjekt_id: 2, objekt_id: 3, ...ejerperiode }] };
      },
    };
    return query;
  };
  return { sb: { from } as unknown as typeof supabase, kald };
}

afterEach(() => vi.restoreAllMocks());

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
  expect(assertions.map((k) => (k.filtre.id as number[]).length)).toEqual([200, 200, 50]);
  for (const k of assertions) expect(k.kolonner).toBe('id,date_min,date_max,date_qualifier,date_certainty,date_raw');
});

it('springer datoopslaget over uden fakta', async () => {
  const { sb, kald } = klient();
  expect(await hentGeoDatoer(sb, [])).toEqual({});
  expect(kald).toEqual([]);
});

it('henter besiddelser og omsætter relationens id’er', async () => {
  const { sb, kald } = klient();
  expect(await hentGeoEjerskaber(sb)).toEqual([{ relationId: '1', personId: '2', estateId: '3', ...ejerperiode }]);
  expect(kald).toEqual([{
    tabel: 'relation',
    kolonner: ['id', 'subjekt_id', 'objekt_id', ...Object.keys(ejerperiode)].join(','),
    filtre: { subjekt_type: 'person', objekt_type: 'estate', rolle: ['ejer', 'medejer', 'panthaver'] },
  }]);
});

it.each(['conclusion', 'assertion', 'relation'] as const)('tåler fejl i %s og logger en advarsel', async (tabel) => {
  const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
  const { sb } = klient(tabel);
  if (tabel === 'relation') expect(await hentGeoEjerskaber(sb)).toEqual([]);
  else expect(await hentGeoDatoer(sb, [1])).toEqual({});
  expect(warn).toHaveBeenCalledOnce();
});
