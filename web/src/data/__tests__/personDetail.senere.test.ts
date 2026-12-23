// #622 trin 4, opgave 11a: biografien venter ikke på embedernes og godsernes navne eller på kilderne. De kommer i navneSenere og kilderSenere,
// som aldrig afvises. Uden `delt` venter fetchPersonDetail på det hele og kaster ved fejl, som før (præsenslisten; public.fejl.test.ts).
import { beforeEach, describe, expect, it, vi } from 'vitest';

type Svar = { data: unknown; error: unknown };
const ok = (data: unknown): Svar => ({ data, error: null });
const FEJL: Svar = { data: null, error: { message: 'opdigtet fejl' } };
const venter = new Map<string, Promise<Svar>>(); // tabel → svaret, der holdes tilbage
const kald: string[] = [];
let raekker: Record<string, unknown[]> = {};

vi.mock('../../supabase', () => {
  const table = (navn: string) => {
    const svar = () => { kald.push(navn); return venter.get(navn) ?? Promise.resolve(ok(raekker[navn] ?? [])); };
    const q: Record<string, unknown> = {};
    // fact læses to gange: faktaenes steder (.not) og kilderne; kun det sidste er »fact« her.
    let steder = false;
    for (const m of ['select', 'eq', 'is', 'in', 'order', 'limit']) q[m] = () => q;
    q.not = () => { steder = true; return q; };
    q.range = () => svar();
    q.then = (a: (v: Svar) => unknown, b: (e: unknown) => unknown) => (steder ? Promise.resolve(ok([])) : svar()).then(a, b);
    return q;
  };
  return { supabase: {
    from: table,
    rpc: async (n: string) => ok(n === 'narrative_record_contract_version' ? 2 : n === 'public_person_bio_source_versions_v2' ? raekker.bio : []),
  } };
});
vi.mock('../media', () => ({ fetchPersonMedia: async () => [], fetchObjectMedia: async () => new Map() }));
const { fetchPersonDetail } = await import('../public');

const rel = (o: Record<string, unknown>) => ({ subjekt_id: 1, objekt_type: 'organisation', objekt_id: 5, rolle: 'kammerherre', periode_raw: '1774', period_type: null, ...o });
function hold(tabel: string) {
  let slip!: (s: Svar) => void;
  venter.set(tabel, new Promise((r) => { slip = r; }));
  return slip;
}
const delt = (kilder = false) => fetchPersonDetail('1', ['1'], kilder, undefined, false, true);

beforeEach(() => {
  venter.clear();
  kald.length = 0;
  vi.spyOn(console, 'warn').mockImplementation(() => undefined);
  raekker = {
    bio: [{ person_id: 1, source_id: 1, source_year: 1901, record_order: 1, source_record_ref: 'p-1', source_label: 'Prøve 1901', record_label: 'I-1', citation_label: 'Prøve 1901, s. 4',
      narrative_text: 'Opdigtet levned.', provenance_kind: 'source_record' }],
    relation: [rel({}), rel({ objekt_id: 6, rolle: 'kammerjunker', periode_raw: '1766' }), rel({ objekt_type: 'estate', objekt_id: 3, rolle: 'ejer', periode_raw: '1755–' }),
      rel({ objekt_type: 'estate', objekt_id: 4, rolle: 'forpagter' })],
    organisation: [{ id: 5, navn: 'Prøvehoffet' }, { id: 6, navn: 'Prøvehoffet' }],
    estate: [{ id: 3, navn: 'Prøvegård', slags: 'gård' }],
    fact: [{ id: 11, subjekt_id: 1 }], assertion: [{ id: 21, target_id: 11 }],
    citation: [{ assertion_id: 21, side: 's. 4', side_trykt: null, source: { titel: 'Prøvebog', udgave: 'Prøve 1901' } }],
  };
});

describe('fetchPersonDetail, delt', () => {
  it.each(['organisation', 'estate'])('teksten vises, mens navneopslaget (%s) venter; rollerne og perioderne er der allerede', async (tabel) => {
    const slip = hold(tabel);
    const d = await delt();
    expect(d.bio).toBe('Opdigtet levned.');
    expect([d.offices, d.estates]).toEqual([null, null]); // hverken tomme eller »#5«
    expect(d.forventet).toEqual({
      offices: [{ rolle: 'kammerjunker', period: '1766' }, { rolle: 'kammerherre', period: '1774' }], // samme orden som det færdige svar
      estates: [{ id: '3', personId: '1', period: '1755–' }], // forpagteren er ikke en besiddelse
    });
    slip(ok(raekker[tabel]));
    const senere = await d.navneSenere;
    const hel = await fetchPersonDetail('1');
    expect(senere).toEqual({ offices: hel.offices, estates: hel.estates, navneFejl: false });
    expect(hel.offices.map((o) => o.label)).toEqual(['kammerjunker · Prøvehoffet', 'kammerherre · Prøvehoffet']);
    expect(hel.estates).toEqual([{ id: '3', navn: 'Prøvegård', personId: '1', period: '1755–' }]);
  });

  it.each(['fact', 'assertion', 'citation'])('teksten vises, mens kilderne (%s) venter', async (tabel) => {
    const slip = hold(tabel);
    const d = await delt(true);
    expect([d.bio, d.sources]).toEqual(['Opdigtet levned.', null]);
    slip(ok(raekker[tabel]));
    const senere = await d.kilderSenere;
    expect(senere?.kilderFejl).toBe(false);
    expect(senere?.sources).toEqual((await fetchPersonDetail('1', ['1'], true)).sources);
    expect(senere?.sources).toHaveLength(1);
  });

  it('fejl i navneopslaget er ikke »ingen embeder« og rører ikke teksten eller kilderne', async () => {
    const slip = hold('organisation');
    const d = await delt(true);
    slip(FEJL);
    expect(await d.navneSenere).toEqual({ offices: null, estates: null, navneFejl: true });
    expect(d.bio).toBe('Opdigtet levned.');
    expect(d.sources ?? (await d.kilderSenere)?.sources).toHaveLength(1);
  });

  it('fejl i kilderne er ikke »ingen kilde«', async () => {
    const slip = hold('assertion');
    const d = await delt(true);
    slip(FEJL);
    expect(await d.kilderSenere).toEqual({ sources: null, kilderFejl: true });
  });

  it('en person uden embeder og besiddelser får hele svaret straks, uden navneopslag', async () => {
    raekker.relation = [rel({ objekt_type: 'estate', objekt_id: 4, rolle: 'forpagter' })];
    hold('estate');
    const d = await delt();
    expect([d.offices, d.estates, d.sources]).toEqual([[], [], []]);
    expect([d.navneSenere, d.kilderSenere, d.forventet]).toEqual([undefined, undefined, undefined]);
    expect(kald).not.toContain('estate');
  });

  it('en fejl i selve relationerne er stadig en fejl for hele siden (uden dem ved vi ikke, om der er embeder)', async () => {
    venter.set('relation', Promise.resolve(FEJL));
    await expect(delt(true)).rejects.toMatchObject({ message: 'opdigtet fejl' });
  });
});
