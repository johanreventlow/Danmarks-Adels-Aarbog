import { describe, expect, it, vi, beforeEach } from 'vitest';
import type { RawPlace } from '@daa/core';
import { hentFaktaDetaljer, hentKortredaktoerListe, hentNavneformer, hentStedRegister, hentStedTyper, kortStatus, laanendeBoern, type KortGods, type KortSted } from '../kortredaktoer';
import { buildRpcCall, planCall, submitChange, type Change } from '../redaktionWrite';
import { supabase } from '../../supabase';

vi.mock('../../supabase', () => ({
  supabase: { from: vi.fn(), rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } },
}));
vi.mock('../mediaUpload', () => ({ performUpload: vi.fn() }));

beforeEach(() => vi.clearAllMocks());

const sted = (id: number, navn: string, over: Partial<RawPlace> = {}): [string, RawPlace] =>
  [String(id), { id, navn, lat: null, lon: null, parent_id: null, type: 'by', ...over }];

describe('kortStatus', () => {
  it('eget punkt', () => {
    const m = new Map([sted(1, 'Testsogn', { lat: 55, lon: 10 })]);
    expect(kortStatus('1', m)).toEqual({ status: 'eget', laantFra: null });
  });
  it('lånt fra forælderens eget punkt', () => {
    const m = new Map([sted(1, 'Testsogn', { lat: 55, lon: 10 }), sted(2, 'Testgård', { parent_id: 1 })]);
    expect(kortStatus('2', m)).toEqual({ status: 'laant', laantFra: 'Testsogn' });
  });
  it('mangler når forælder heller ikke har punkt', () => {
    const m = new Map([sted(1, 'Testsogn'), sted(2, 'Testgård', { parent_id: 1 })]);
    expect(kortStatus('2', m)).toEqual({ status: 'mangler', laantFra: null });
  });
});

const ks = (id: string, parent: string | null, lat: number | null): KortSted => ({
  id, navn: id, type: 'by', parent_id: parent, lat, lon: lat, koord_kilde: null, koord_sikkerhed: null,
  wikidata_qid: null, fakta: 0, godser: 0, godssted_for: [], laast_7b: false,
});
const kg = (id: string, stedId: string | null): KortGods => ({ id, navn: id, slags: null, sted_id: stedId, ejerforhold: 0, laast_7b: false });

describe('laanendeBoern', () => {
  it('tæller børn uden eget punkt og godser på stedet', () => {
    const liste = { steder: [ks('1', null, 1), ks('2', '1', null), ks('3', '1', 5), ks('4', '9', null)], godser: [kg('10', '1'), kg('11', '2'), kg('12', null)] };
    expect(laanendeBoern('1', liste)).toBe(2);
  });
});

describe('hentKortredaktoerListe', () => {
  it('mapper id til strenge', async () => {
    (supabase.rpc as ReturnType<typeof vi.fn>).mockResolvedValue({
      data: {
        steder: [{ id: 5, navn: 'Testsogn', type: 'sogn', parent_id: 2, lat: 55.5, lon: 10.5, koord_kilde: 'redaktoer', koord_sikkerhed: 'sikker', wikidata_qid: 'Q1', fakta: 3, godser: 1, laast_7b: false }],
        godser: [{ id: 7, navn: 'Testgård', slags: 'gård', sted_id: 5, ejerforhold: 2, laast_7b: true }],
      }, error: null,
    });
    const r = await hentKortredaktoerListe();
    expect(supabase.rpc).toHaveBeenCalledWith('red_kortredaktoer_liste');
    expect(r.steder[0]).toMatchObject({ id: '5', parent_id: '2', lat: 55.5 });
    expect(r.godser[0]).toMatchObject({ id: '7', sted_id: '5', laast_7b: true });
  });
  it('kaster læsbar fejl', async () => {
    (supabase.rpc as ReturnType<typeof vi.fn>).mockResolvedValue({ data: null, error: { message: 'Kun redaktion' } });
    await expect(hentKortredaktoerListe()).rejects.toThrow(/Kun redaktion/);
  });
});

const ch = (c: Partial<Change> & Pick<Change, 'art'>): Change => ({ subjektType: 'place', subjektId: '', ...c }) as Change;

describe('kortplacering som Change', () => {
  it('placerSted bevarer 0 og negative tal', () => {
    expect(buildRpcCall(ch({ art: 'placerSted', placeId: '4', lat: 0, lon: -0.5, sikkerhed: 'sikker', fjernQid: false })))
      .toEqual({ fn: 'red_placer_sted', args: { p_place_id: 4, p_lat: 0, p_lon: -0.5, p_sikkerhed: 'sikker', p_fjern_qid: false } });
  });
  it('placerSted fjern giver null-koordinater', () => {
    expect(buildRpcCall(ch({ art: 'placerSted', placeId: '4', lat: null, lon: null, sikkerhed: null, fjernQid: true })))
      .toEqual({ fn: 'red_placer_sted', args: { p_place_id: 4, p_lat: null, p_lon: null, p_sikkerhed: null, p_fjern_qid: true } });
  });
  it('placerGods', () => {
    expect(buildRpcCall(ch({ art: 'placerGods', estateId: '9', lat: 55.1, lon: 10.2, sikkerhed: 'omtrentlig' })))
      .toEqual({ fn: 'red_placer_gods', args: { p_estate_id: 9, p_lat: 55.1, p_lon: 10.2, p_sikkerhed: 'omtrentlig' } });
  });
  it('ugyldigt kald kaster i stedet for at blive et forslag', () => {
    expect(() => planCall(ch({ art: 'placerSted', placeId: 'x', lat: 1, lon: 1, sikkerhed: 'sikker', fjernQid: false }), 'redaktion')).toThrow();
    expect(() => planCall(ch({ art: 'placerSted', placeId: '4', lat: 1, lon: null, sikkerhed: 'sikker', fjernQid: false }), 'redaktion')).toThrow();
  });
  it('en ikke-redaktør kan ikke sende det som forslag', async () => {
    await expect(submitChange(ch({ art: 'placerSted', placeId: '4', lat: 1, lon: 1, sikkerhed: 'sikker', fjernQid: false }), { dryRun: true, role: 'medlem' }))
      .rejects.toThrow(/Kortplacering kræver redaktør-rettigheder/);
    await expect(submitChange(ch({ art: 'placerGods', estateId: '4', lat: 1, lon: 1, sikkerhed: 'sikker' }), { dryRun: true }))
      .rejects.toThrow(/Kortplacering kræver redaktør-rettigheder/);
  });
});

describe('hentStedRegister', () => {
  it('henter begge sider i id-rækkefølge og mapper id’er til strenge', async () => {
    const raekke = { navn: 'Testby', type: 'by', parent_id: null, lat: null, lon: null, wikidata_qid: null };
    const range = vi.fn()
      .mockResolvedValueOnce({ data: Array.from({ length: 1000 }, (_, i) => ({ ...raekke, id: i + 1 })), error: null })
      .mockResolvedValueOnce({ data: [1001, 1002, 1003].map((id) => ({ ...raekke, id, parent_id: 1 })), error: null });
    const order = vi.fn().mockReturnValue({ range });
    const select = vi.fn().mockReturnValue({ order });
    vi.mocked(supabase.from).mockReturnValue({ select } as never);

    const register = await hentStedRegister();

    expect(supabase.from).toHaveBeenCalledWith('place');
    expect(select).toHaveBeenCalledWith('id,navn,type,parent_id,lat,lon,wikidata_qid');
    expect(order).toHaveBeenCalledWith('id');
    expect(range.mock.calls).toEqual([[0, 999], [1000, 1999]]);
    expect(register).toHaveLength(1003);
    expect(register[0]).toEqual({ ...raekke, id: '1' });
    expect(register[1002]).toEqual({ ...raekke, id: '1003', parent_id: '1' });
  });
});

describe('hentNavneformer', () => {
  it('læser navneformer med numerisk sted-id og returnerer streng-id', async () => {
    const form = { id: 8, navneform: 'Testrup Kirke', detalje: 'kor', oprindelse: 'import', opslag: false, antal_fakta: 2, detalje_redaktion: true };
    vi.mocked(supabase.rpc).mockResolvedValue({ data: [form], error: null } as never);
    await expect(hentNavneformer('5')).resolves.toEqual([{ ...form, id: '8' }]);
    expect(supabase.rpc).toHaveBeenCalledWith('red_sted_navneformer', { p_place_id: 5 });
  });
});

describe('hentStedTyper', () => {
  it('læser stedtyper i etiket-rækkefølge', async () => {
    const data = [{ code: 'by', label: 'By' }];
    const order = vi.fn().mockResolvedValue({ data, error: null });
    const eq = vi.fn().mockReturnValue({ order });
    const select = vi.fn().mockReturnValue({ eq });
    vi.mocked(supabase.from).mockReturnValue({ select } as never);

    await expect(hentStedTyper()).resolves.toEqual(data);
    expect(supabase.from).toHaveBeenCalledWith('vocab');
    expect(select).toHaveBeenCalledWith('code,label');
    expect(eq).toHaveBeenCalledWith('scheme', 'place_type');
    expect(order).toHaveBeenCalledWith('label');
  });
});

describe('hentFaktaDetaljer', () => {
  it('medtager kun de fakta, der har en detalje', async () => {
    const vaelgId = vi.fn().mockResolvedValue({ data: [{ fact_id: 11, detalje: 'kor' }], error: null });
    const select = vi.fn().mockReturnValue({ in: vaelgId });
    vi.mocked(supabase.from).mockReturnValue({ select } as never);

    await expect(hentFaktaDetaljer(['11', '12'])).resolves.toEqual(new Map([['11', 'kor']]));
    expect(supabase.from).toHaveBeenCalledWith('fact_steddetalje');
    expect(select).toHaveBeenCalledWith('fact_id,detalje');
    expect(vaelgId).toHaveBeenCalledWith('fact_id', ['11', '12']);
  });

  it('returnerer et tomt opslag uden forespørgsel ved tomt udvalg', async () => {
    await expect(hentFaktaDetaljer([])).resolves.toEqual(new Map());
    expect(supabase.from).not.toHaveBeenCalled();
  });
});
