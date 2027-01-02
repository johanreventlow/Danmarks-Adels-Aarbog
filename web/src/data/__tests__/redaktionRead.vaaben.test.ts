import { supabase } from '../../supabase';
import { fetchVaabenEjere, mapMediaAnvendelse } from '../redaktionRead';

vi.mock('../../supabase', () => ({ supabase: { from: vi.fn(), rpc: vi.fn(), auth: { onAuthStateChange: vi.fn() } } }));

it('henter alle slægter med mærke på de skjulte, linjer med kode i kodeorden og kun våbenkoblinger til ejere', async () => {
  const fixtures = {
    slaegt: [
      { id: 1, navn: 'Birkeløv', sorteringsnavn: 'Birkeløv', status: 'historical' },
      { id: 2, navn: 'Månegran', sorteringsnavn: 'Månegran', status: 'active' },
      { id: 3, navn: 'Dugelm', sorteringsnavn: 'Dugelm', status: 'inactive' },
    ],
    lineage: [
      { id: 4, navn: 'Nordre gren', kode: 'V', slaegt_id: 2 },
      { id: 5, navn: 'Søndre gren', kode: 'II', slaegt_id: null },
      { id: 6, navn: 'Månegran', kode: null, slaegt_id: 2 },  // slægtsrod uden kode: aldrig et valg
      { id: 7, navn: 'Dugelm', kode: 'S8', slaegt_id: 3 },    // linjen er kun slægten selv
      { id: 8, navn: 'Birkeløv', kode: 'S9', slaegt_id: 1 },  // det samme, men den har allerede et våben
    ],
    relation: [
      { id: 1, subjekt_type: 'lineage', subjekt_id: 4, rolle: 'vaaben', objekt_type: 'coat_of_arms', objekt_id: 9 },
      { id: 2, subjekt_type: 'slaegt', subjekt_id: 2, rolle: 'andet', objekt_type: 'coat_of_arms', objekt_id: 9 },
      { id: 3, subjekt_type: 'person', subjekt_id: 7, rolle: 'vaaben', objekt_type: 'coat_of_arms', objekt_id: 9 },
      { id: 6, subjekt_type: 'person', subjekt_id: 7, rolle: 'vaaben_personligt', objekt_type: 'coat_of_arms', objekt_id: 10 },
      { id: 4, subjekt_type: 'slaegt', subjekt_id: 2, rolle: 'vaaben', objekt_type: 'estate', objekt_id: 9 },
      { id: 5, subjekt_type: 'lineage', subjekt_id: 8, rolle: 'vaaben', objekt_type: 'coat_of_arms', objekt_id: 10 },
    ],
  };
  vi.mocked(supabase.from).mockImplementation((tabel) => {
    let rows: Record<string, unknown>[] = fixtures[tabel as keyof typeof fixtures];
    const orders: string[] = [];
    const query = {
      select: () => query,
      eq: (felt: string, value: string) => { rows = rows.filter((r) => r[felt] === value); return query; },
      in: (felt: string, values: string[]) => { rows = rows.filter((r) => values.includes(String(r[felt]))); return query; },
      not: (felt: string, op: string, value: null) => { expect([op, value]).toEqual(['is', null]); rows = rows.filter((r) => r[felt] != null); return query; },
      order: (felt: string) => {
        orders.push(felt);
        return query;
      },
      range: async () => ({
        data: rows.slice().sort((a, b) => orders.reduce((cmp, felt) => cmp || String(a[felt]).localeCompare(String(b[felt])), 0)),
        error: null,
      }),
    };
    return query as unknown as ReturnType<typeof supabase.from>;
  });

  vi.mocked(supabase.rpc).mockResolvedValue({ data: { baerere: [{ relation_id: 6, person_id: 7, vaaben_id: 10, nedarves: false, navn: 'Opdigtet Prøvesen', slaegter: [2] }], arvinger: [[8, 9]] }, error: null } as never);

  expect(await fetchVaabenEjere()).toEqual({
    slaegter: [{ id: '1', navn: 'Birkeløv' }, { id: '3', navn: 'Dugelm', ikkeUdgivet: true }, { id: '2', navn: 'Månegran' }],
    linjer: [
      { id: '5', navn: 'Søndre gren', kode: 'II', slaegtId: null },
      { id: '8', navn: 'Birkeløv', kode: 'S9', slaegtId: '1' },
      { id: '4', navn: 'Nordre gren', kode: 'V', slaegtId: '2' },
    ],
    koblinger: [{ ejerType: 'lineage', ejerId: '4', vaabenId: '9' }, { ejerType: 'lineage', ejerId: '8', vaabenId: '10' },
      { ejerType: 'person', ejerId: '7', vaabenId: '9', baerer: { relationId: '3', navn: 'Opdigtet Prøvesen', nedarves: true, slaegtIder: ['2'] } }, // erstattet, men ikke fjernet
      { ejerType: 'person', ejerId: '7', vaabenId: '10', baerer: { relationId: '6', navn: 'Opdigtet Prøvesen', nedarves: false, slaegtIder: ['2'] } }],
  });
});

it('læser kun et sandt mærkevalg fra objektrelationens kvalifikator', () => {
  const { afbildet } = mapMediaAnvendelse({
    personRelationer: [{ id: '1', subjekt_id: '2', kvalifikator: { primaer: true } }],
    objektRelationer: [
      { id: '2', objekt_type: 'coat_of_arms', objekt_id: '9', kvalifikator: { maerke: true } },
      { id: '3', objekt_type: 'coat_of_arms', objekt_id: '10' },
    ],
    mentions: [], narrativer: [], navneBySubjekt: new Map(),
  });

  expect(afbildet.map((a) => [a.type, a.maerke])).toEqual([
    ['person', false], ['coat_of_arms', true], ['coat_of_arms', false],
  ]);
});
