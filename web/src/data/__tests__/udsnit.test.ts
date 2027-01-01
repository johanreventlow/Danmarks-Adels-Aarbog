// Slægtens udsnit i klienten (#622 punkt 1b, trin 2): hvad svaret bliver til, og hvornår hele registret bruges i stedet. At udsnittet viser det samme
// som hele registret, prøves i udsnit622.test.ts på databasens egne svar. Kun opdigtede data.
import { beforeEach, describe, expect, test, vi } from 'vitest';

const mocks = vi.hoisted(() => ({ rpc: vi.fn(), tabelFejl: null as string | null, tabeller: [] as string[] }));
vi.mock('../../supabase', () => ({ supabase: {
  rpc: mocks.rpc,
  from: (t: string) => {
    mocks.tabeller.push(t);
    const svar = () => Promise.resolve(mocks.tabelFejl === t ? { data: null, error: { code: '57014', message: 'opdigtet' } } : { data: [], error: null });
    const q: Record<string, unknown> = { range: svar, then: (ja: never, nej: never) => svar().then(ja, nej) };
    for (const m of ['select', 'order', 'eq', 'in', 'not', 'is', 'limit']) q[m] = () => q;
    return q;
  },
} }));

import { buildBrowse } from '../browse';
import { hentUdsnit, slaegtsModel } from '../udsnit';
import type { UdsnitModel } from '../udsnitModel';

const person = (id: number, navn: string) => ({
  id, visning_navn: navn, visning_fuldt_navn: navn, visning_foedt: '1700', visning_doed: '1760', visning_floruit: null, visning_titel: null, koen: null, privat: false, levende: false,
});
const tom = { fakta: [], konklusioner: [], paastande: [] };
// 1 og 11 er samme person; 11 står på kanten, 1 i kernen. 2 står kun på kanten.
const SVAR = {
  version: 1, slaegter: [7], kant: [2, 11], personer: [person(1, 'Ask'), person(2, 'Birk'), person(11, 'Ask')], familiemedlemmer: [], koordinater: [], slaegter_uden_linje: [{ person_id: 1, slaegt_id: 7 }],
  ugifte_familier: [], samme_som: [{ alias: 11, canonical: 1 }], postmarkeringer: [], skilsmisser: tom, foedenavne: tom, adelsnavne: tom, foraeldre_ukendt: { ...tom, henvisninger: [] },
};
const travl = { data: null, error: { code: '57014', message: 'opdigtet' } };
beforeEach(() => {
  vi.useFakeTimers();
  mocks.rpc.mockReset().mockResolvedValue({ data: SVAR, error: null });
  mocks.tabelFejl = null; mocks.tabeller = [];
  vi.spyOn(console, 'warn').mockImplementation(() => {});
});
const hent = async (n: Parameters<typeof hentUdsnit>[0] = { slaegtId: '7' }) => {
  const p = hentUdsnit(n).then((v) => ({ v }), (e: unknown) => ({ e }));
  await vi.advanceTimersByTimeAsync(2000);
  return p;
};
const udsnit = async () => ((await hent()) as { v: { udsnit: UdsnitModel } }).v.udsnit;

describe('hentUdsnit', () => {
  test('spørger med GET på slægten eller personen; godserne hentes ikke, før kortet skal bruge dem', async () => {
    await hent(); await hent({ personId: '12' });
    expect(mocks.rpc.mock.calls).toEqual([['public_slaegt_udsnit', { p_slaegt_id: '7' }, { get: true }], ['public_slaegt_udsnit', { p_person_id: '12' }, { get: true }]]);
    expect(mocks.tabeller).not.toContain('estate');
  });
  test('en person med én post i kernen er hentet helt; kun den, der helt står på kanten, er ikke', async () => {
    const u = await udsnit();
    expect(u.personerIUdsnit.map((p) => p.id).sort()).toEqual(['1', '2']);
    expect([...u.ikkeHeltHentet]).toEqual(['2']);
    expect(u.slaegtIder).toEqual(['7']);
    expect(slaegtsModel(u, '7').persons.map((p) => p.id)).toEqual(['1']);
  });
  test('null: slægten findes ikke for læseren', async () => {
    mocks.rpc.mockResolvedValue({ data: null, error: null });
    expect(await hent()).toEqual({ v: { findesIkke: true } });
  });
  test.each([
    ['databasen kender ikke funktionen', { data: null, error: { code: 'PGRST202', message: 'x' } }], ['over loftet', { data: null, error: { code: '22023', message: 'UDSNIT_STOR' } }],
    ['en form, koden ikke kender', { data: { version: 1 }, error: null }], ['en nyere version', { data: { ...SVAR, version: 2 }, error: null }],
  ])('%s: hele registret, uden et nyt forsøg', async (_n, svar) => {
    mocks.rpc.mockResolvedValue(svar);
    expect(await hent()).toEqual({ v: { brugFuld: true } });
    expect(mocks.rpc).toHaveBeenCalledTimes(1);
  });
  test('travl database: ét nyt forsøg, og lykkes det ikke, en fejl og ikke et større kald', async () => {
    mocks.rpc.mockResolvedValueOnce(travl);
    expect(await hent()).toHaveProperty('v.udsnit');
    mocks.rpc.mockReset().mockResolvedValue(travl);
    expect(await hent()).toMatchObject({ e: { code: '57014' } });
    expect(mocks.rpc).toHaveBeenCalledTimes(2);
  });
  test('fejler en af de små tabeller, er udsnittet ufuldstændigt', async () => {
    expect((await udsnit()).ufuldstaendig).toBeUndefined();
    mocks.tabelFejl = 'source';
    expect((await udsnit()).ufuldstaendig).toBe(true);
  });
  test('typetjekket afviser et udsnit, hvor hele registret kræves', async () => {
    const u = await udsnit();
    // @ts-expect-error: et udsnit har ikke `persons`
    expect(() => buildBrowse(u.persons, '', 'navn', null, { linjeByPerson: {}, activeLinje: null })).toThrow();
  });
});
