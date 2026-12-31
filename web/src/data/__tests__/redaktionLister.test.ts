// #552 etape 3: rækkerne i redaktionens lister. Navne og numre er opdigtede.
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { supabase } from '../../supabase';
import { bogPladser, familieRaekker, filtrer, hentKolonner, hentRaekker, personRaekker, postRaekker, soegRaekker } from '../redaktionLister';
import { mapRedPerson } from '../redaktionRead';

vi.mock('../../supabase', () => ({ supabase: { from: vi.fn(), rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

let tabeller: Record<string, Record<string, unknown>[]>;
beforeEach(() => {
  vi.mocked(supabase.from).mockImplementation((tabel: string) => {
    let rows = tabeller[tabel] ?? [];
    const q = {
      select: () => q, order: () => q,
      eq: (f: string, v: unknown) => { rows = rows.filter((r) => String(r[f]) === String(v)); return q; },
      in: (f: string, v: unknown[]) => { rows = rows.filter((r) => v.includes(r[f] as never)); return q; },
      range: async (fra: number, til: number) => ({ data: rows.slice(fra, til + 1), error: null }),
    };
    return q as never;
  });
});
const raa = (ret = {}) => ({ id: -1, visning_navn: 'Anna Eksempel', visning_efternavn: null, visning_foedt: '1701', visning_doed: '1760', levende: false, privat: false, staged: false, ...ret });
const gods = (id: number, navn: string, slags: string | null, sted: string | null = null, godssted: string | null = null) =>
  ({ id, navn, slags, sted: sted && { navn: sted }, godssted: godssted && { navn: godssted } });
const rel = (id: number, subjekt_type: string, subjekt_id: number, rolle: string, objekt_type: string, objekt_id: number) => ({ id, subjekt_type, subjekt_id, rolle, objekt_type, objekt_id });

describe('personer', () => {
  it('staged_giver_ikke_publiceret', () => {
    expect(personRaekker([mapRedPerson(raa({ staged: true, privat: true }))])[0].maerker).toEqual(['ikke-publiceret', 'privat']);
    expect(personRaekker([mapRedPerson(raa())])[0].maerker).toEqual([]);
  });
  it('slægtsnavn og fødenavn står i listen og kan søges; et navn gentages ikke', () => {
    const r = personRaekker([mapRedPerson(raa({ visning_navn: 'Anna', visning_fuldt_navn: 'Anna Eksempel' })), mapRedPerson(raa({ id: -2, visning_fuldt_navn: null })), mapRedPerson(raa({ id: -3 }))],
      undefined, undefined, (id) => ({ '-1': 'Prøve', '-2': 'eksempel' })[id]);
    expect(r.map((x) => [x.navn, x.noegle.startsWith('f. Prøve · ')])).toEqual([['Anna Eksempel', true], ['Anna Eksempel', false], ['Anna Eksempel', false]]);
    expect(soegRaekker(r, 'anna prøve', 'person').map((x) => x.id)).toEqual(['-1']);
  });
  it('udgave, linje og nummer; uden nummer står linjen', () => {
    const plads = bogPladser([{ id: 3, titel: 'Eksempelbog', udgave: '1901' } as never], { '-1': [{ sourceId: '3', linje: 'V', nr: 12, nrLabel: null }] }, { '-2': ['Nordre gren'] });
    expect([plads('-1'), plads('-2'), plads('-3')]).toEqual(['1901 · V · nr. 12', 'Nordre gren', '']);
  });
});

it('to_udgaver_to_raekker: samme par i to udgaver er to rækker, som udgaven skiller ad', () => {
  const ark = (familyId: string, sourceIds: number[]) => ({ familyId, type: 'vielse', partnere: [], boern: [], begivenheder: [], sourceIds });
  const r = familieRaekker([ark('5', [1]), ark('6', [2])] as never, () => 'Opdigtet', [{ id: 1, udgave: '1901' }, { id: 2, udgave: '1950' }] as never);
  expect(r.map((x) => [x.id, x.sted])).toEqual([['5', '1901 · 0 børn'], ['6', '1950 · 0 børn']]);
});

describe('godser', () => {
  it('gods_uden_sted, godssted_taeller_som_sted, ikke_gods_uden_maerke, sammenlagt_gods_ikke_med', async () => {
    tabeller = { estate: [gods(-1, 'A', 'gård'), gods(-2, 'B', 'gård', null, 'Prøveborg'), gods(-3, 'C', 'ikke_gods'), gods(-4, 'D', 'gård'), gods(-5, 'E', null, 'Prøvesogn')],
      relation: [rel(1, 'estate', -4, 'sammenlagt_i', 'estate', -1)] };
    const { raekker } = await hentRaekker('estate');
    expect(raekker.map((r) => [r.id, r.sted, r.maerker])).toEqual([['-1', '', ['uden-sted']], ['-2', 'Prøveborg', []], ['-3', '', []], ['-5', 'Prøvesogn', []]]);
    expect(filtrer(raekker, 'estate', { q: '', filter: 'uden-sted', sortering: null }).map((r) => r.id)).toEqual(['-1']);
  });
  it('majorat og forskellige ejere; andre roller tæller ikke', async () => {
    tabeller = { estate: [gods(-9, 'Eksempelborg', 'grevskab')], relation: [
      rel(1, 'person', -1, 'ejer', 'estate', -2), rel(2, 'person', -1, 'panthaver', 'estate', -2), rel(3, 'person', -2, 'medejer', 'estate', -2),
      rel(4, 'person', -3, 'afbildet', 'estate', -2), rel(5, 'estate', -2, 'hører_under', 'estate', -9), rel(6, 'person', -1, 'ejer', 'estate', -3)] };
    expect(Object.fromEntries(await hentKolonner('estate'))).toEqual({ '-2': 'under Eksempelborg · 2 ejere', '-3': '1 ejer' });
  });
});

it('org_taeller_personer_en_gang', async () => {
  tabeller = { relation: [rel(1, 'person', -1, 'medlem', 'organisation', -7), rel(2, 'person', -1, 'formand', 'organisation', -7), rel(3, 'person', -2, 'medlem', 'organisation', -7)] };
  expect((await hentKolonner('org')).get('-7')).toBe('2 personer');
});

it('kilde_viser_udgave_og_aar', async () => {
  tabeller = { source: [{ id: -1, titel: 'Eksempelbog', slags: 'DAA-udgave', udgave: 'Bind 2', aar: 1901 }, { id: -2, titel: 'Opdigtet brev', slags: 'brev', udgave: null, aar: null }] };
  const { raekker } = await hentRaekker('source');
  expect(raekker.map((r) => r.noegle)).toEqual(['Bind 2 · 1901', 'brev']);
  expect(soegRaekker(raekker, 'eksempelbog 1901', 'source').map((r) => r.id)).toEqual(['-1']);
});

it('et tal i et godsnavn er en del af navnet, ikke et årstal', () => {
  const r = postRaekker('estate', [{ id: '-1', label: 'Matrikel 1701', sub: 'gods', badge: '' }]);
  expect(soegRaekker(r, 'matrikel 1701', 'estate')).toHaveLength(1);
});
