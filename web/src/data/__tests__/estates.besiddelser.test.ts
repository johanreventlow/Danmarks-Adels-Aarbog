// #471 fase 2: besiddelser er ejet, medejet eller i pant. En forpagter eller lejer er ikke en besiddelse, hverken i
// godsopslagene eller på personsiden (opdigtede data).
import { beforeEach, describe, expect, it, vi } from 'vitest';

type Rel = { subjekt_id: number; objekt_type: string; objekt_id: number; subjekt_type?: string; rolle: string; periode_raw: string | null };
let rels: Rel[] = [];
const ESTATES = [{ id: 3, navn: 'Lillegård', slags: 'gård' }, { id: 4, navn: 'Storegård', slags: 'gård' }];

function table(name: string) {
  let roller: string[] | null = null;
  const q: Record<string, unknown> = {};
  q.select = () => q;
  q.eq = (k: string, v: unknown) => { if (k === 'rolle') roller = [String(v)]; return q; };
  q.in = (k: string, v: unknown[]) => { if (k === 'rolle') roller = v.map(String); return q; };
  q.is = () => q; q.order = () => q; q.limit = () => q;
  const rows = () => {
    if (name === 'estate') return ESTATES;
    if (name === 'relation') return rels.filter((r) => !roller || roller.includes(r.rolle));
    return [];
  };
  q.range = async () => ({ data: rows(), error: null });
  q.then = (res: (v: unknown) => unknown, rej: (e: unknown) => unknown) => Promise.resolve({ data: rows(), error: null }).then(res, rej);
  return q;
}
vi.mock('../../supabase', () => ({
  supabase: {
    auth: { onAuthStateChange: () => {} },
    from: (n: string) => table(n),
    rpc: async (n: string) => ({ data: n === 'narrative_record_contract_version' ? 2 : [], error: null }),
  },
}));
vi.mock('../media', () => ({ fetchPersonMedia: async () => [], fetchObjectMedia: async () => new Map() }));
const { fetchEstates, fetchEstateOwners, fetchPersonDetail } = await import('../public');

const rel = (o: Partial<Rel>): Rel => ({ subjekt_id: 1, objekt_type: 'estate', objekt_id: 3, subjekt_type: 'person', rolle: 'ejer', periode_raw: null, ...o });
beforeEach(() => { rels = []; });

describe('besiddelser i web-data (#471 fase 2)', () => {
  it('et gods med kun en lejer har ingen ejere', async () => {
    rels = [rel({ rolle: 'lejer' }), rel({ objekt_id: 4, subjekt_id: 2, rolle: 'medejer' })];
    const d = await fetchEstates();
    expect(d.estates.find((e) => e.id === '3')?.ownerCount).toBe(0);
    expect(d.estates.find((e) => e.id === '4')?.ownerCount).toBe(1);
  });
  it('ejerrækken tager ejer, medejer og panthaver, ikke forpagter eller lejer', async () => {
    rels = [rel({ subjekt_id: 1, rolle: 'ejer' }), rel({ subjekt_id: 2, rolle: 'medejer' }), rel({ subjekt_id: 3, rolle: 'panthaver' }),
      rel({ subjekt_id: 4, rolle: 'forpagter' }), rel({ subjekt_id: 5, rolle: 'lejer' })];
    const r = await fetchEstateOwners('3', null);
    expect(r.map((x) => x.personId).sort()).toEqual(['1', '2', '3']);
  });
  it('personsiden: en ejer og en forpagter giver kun ejerens gods, med perioden', async () => {
    rels = [rel({ rolle: 'ejer', objekt_id: 3, periode_raw: '1712–38' }), rel({ rolle: 'forpagter', objekt_id: 4, periode_raw: '1740' })];
    const d = await fetchPersonDetail('1');
    expect(d.estates).toEqual([{ id: '3', navn: expect.any(String), personId: '1', period: '1712–38' }]);
  });
  it('personsiden: perioden vises uden ydre parentes, som på mobilen, og »(1755–)« og »1755–« er samme periode', async () => {
    rels = [rel({ periode_raw: '(1744-†, lagt under Frisenvold)' }), rel({ periode_raw: '(1755–)' }), rel({ periode_raw: '1755–' })];
    const d = await fetchPersonDetail('1');
    expect(d.estates.map((e) => e.period)).toEqual(['1744-†, lagt under Frisenvold', '1755–']);
  });
  it('personsiden: en parentes inde i perioden bevares, som på godssiden (periodeTekst)', async () => {
    rels = [rel({ periode_raw: '1783-† (Strø S.)' })];
    const d = await fetchPersonDetail('1');
    expect(d.estates.map((e) => e.period)).toEqual(['1783-† (Strø S.)']);
  });
  it('personsiden: to perioder på samme gods bevares begge (samme periode to gange er én)', async () => {
    rels = [rel({ periode_raw: '1712–38' }), rel({ periode_raw: '1755–' }), rel({ periode_raw: '1755–' })];
    const d = await fetchPersonDetail('1');
    expect(d.estates.map((e) => e.period)).toEqual(['1712–38', '1755–']);
  });
});
