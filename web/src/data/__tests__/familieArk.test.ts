// #556: samling af familiearket, vielsesår og tvillinger (samme par i flere udgaver). Eksempeldata er opdigtede.
import { describe, expect, it, vi } from 'vitest';
import { supabase } from '../../supabase';
import { aarAf, byggFamilieArk, fetchFamilieArk, tvillinger, vielsesDato } from '../familieArk';

vi.mock('../../supabase', () => ({ supabase: { from: vi.fn(), rpc: vi.fn() } }));

const raa = (): Parameters<typeof byggFamilieArk>[0] => ({
  families: [{ id: 1, type: 'vielse' }, { id: 2, type: 'vielse' }, { id: 3, type: null }],
  members: [
    { family_id: 1, person_id: 10, rolle: 'partner', ordinal: 1, konfidens: null },
    { family_id: 1, person_id: 11, rolle: 'partner', ordinal: 1, konfidens: null },
    { family_id: 1, person_id: 31, rolle: 'barn', ordinal: null, konfidens: 'sandsynlig' },
    { family_id: 1, person_id: 30, rolle: 'barn', ordinal: 20, konfidens: null },
    { family_id: 1, person_id: 32, rolle: 'barn', ordinal: 10, konfidens: null },
    { family_id: 2, person_id: 20, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 2, person_id: 21, rolle: 'partner', ordinal: null, konfidens: null },
    { family_id: 3, person_id: 40, rolle: 'partner', ordinal: null, konfidens: null },
  ],
  facts: [
    { id: 100, subjekt_id: 1, faktatype: 'skilsmisse', place: null },
    { id: 101, subjekt_id: 1, faktatype: 'vielse', sted_id: 7, place: { navn: 'Prøvested Kirke' } },
  ],
  assertions: [
    { id: 500, target_id: 101, date_raw: '3.5.1801', date_min: '1801-05-03', date_max: '1801-05-03' },
    { id: 501, target_id: 101, date_raw: '1802', uforanderlig: false },
    { id: 502, target_id: 100, date_raw: '1810' },
  ],
  conclusions: [{ target_id: 101, valgt_assertion_id: 501 }],
  citations: [{ assertion_id: 500, source_id: 3 }, { assertion_id: 501, source_id: 1 }],
  externalIds: [{ person_id: 10, source_id: 3 }, { person_id: 11, source_id: 3 }, { person_id: 30, source_id: 1 }, { person_id: 20, source_id: 1 }],
});

describe('fetchFamilieArk', () => {
  // Uden sted_id i opslaget ville hver vielse stå som »Stedet mangler«, selv om byggeren er rigtig.
  it('henter faktummets sted_id', async () => {
    const valgt: Record<string, string> = {};
    vi.mocked(supabase.from).mockImplementation((tabel: string) => {
      const q: Record<string, unknown> = {
        then: (ok: (r: unknown) => unknown) => Promise.resolve({ data: [], error: null }).then(ok),
      };
      for (const m of ['eq', 'in', 'order', 'range']) q[m] = () => q;
      q.select = (kolonner: string) => { valgt[tabel] = kolonner; return q; };
      return q as never;
    });
    await fetchFamilieArk();
    expect(valgt.fact.split(',')).toContain('sted_id');
  });

  it('henter alle citationer, også over 1.000 (#860 R39-09)', async () => {
    const raekker: Record<string, unknown[]> = {
      family: [{ id: 1, type: 'vielse' }], fact: [{ id: 5, subjekt_id: 1, faktatype: 'vielse', sted_id: null, place: null }],
      assertion: [{ id: 7, target_id: 5, date_raw: '1700', date_min: null, date_max: null, uforanderlig: true }],
      citation: [...Array.from({ length: 1000 }, () => ({ assertion_id: 0, source_id: 1 })), { assertion_id: 7, source_id: 3 }],
    };
    vi.mocked(supabase.from).mockImplementation((tabel: string) => {
      let [fra, til] = [0, 999];
      const q: Record<string, unknown> = {
        range: (a: number, b: number) => { [fra, til] = [a, b]; return q; },
        then: (ok: (r: unknown) => unknown) => Promise.resolve({ data: (raekker[tabel] ?? []).slice(fra, til + 1), error: null }).then(ok),
      };
      for (const m of ['select', 'eq', 'in', 'order']) q[m] = () => q;
      return q as never;
    });
    expect((await fetchFamilieArk())[0].begivenheder[0].paastande[0].sourceIds).toEqual([3]);
  });
});

describe('byggFamilieArk', () => {
  it('giver begivenheden faktummets sted_id; uden sted null', () => {
    const b = byggFamilieArk(raa()).find((a) => a.familyId === '1')!.begivenheder;
    expect(b.map((x) => [x.faktatype, x.stedId, x.sted])).toEqual([['vielse', 7, 'Prøvested Kirke'], ['skilsmisse', null, null]]);
  });

  const ark = byggFamilieArk(raa());
  const f1 = ark.find((a) => a.familyId === '1')!;
  it('deler parter og børn; børn efter rækkefølgenummer, uden nummer sidst', () => {
    expect(f1.partnere.map((p) => p.personId)).toEqual(['10', '11']);
    expect(f1.boern.map((b) => b.personId)).toEqual(['32', '30', '31']);
    expect(f1.boern[2]).toMatchObject({ rolle: 'barn', konfidens: 'sandsynlig' });
  });
  it('vielse før skilsmisse, med sted, alle påstande og den valgte markeret', () => {
    expect(f1.begivenheder.map((b) => b.faktatype)).toEqual(['vielse', 'skilsmisse']);
    expect(f1.begivenheder[0]).toMatchObject({ sted: 'Prøvested Kirke' });
    expect(f1.begivenheder[0].paastande).toEqual([
      { assertionId: '500', dateRaw: '3.5.1801', dateMin: '1801-05-03', dateMax: '1801-05-03', valgt: false, sourceIds: [3], sideTrykt: null, uforanderlig: true },
      { assertionId: '501', dateRaw: '1802', dateMin: null, dateMax: null, valgt: true, sourceIds: [1], sideTrykt: null, uforanderlig: false },
    ]);
    expect(vielsesDato(f1)).toBe('1802');
  });
  it('tilbagetrukket konklusion: ingen påstand er valgt, begivenheden er markeret, og der er intet vielsesår (#587)', () => {
    const r = raa();
    r.conclusions = [{ target_id: 101, valgt_assertion_id: 501, status: 'tilbagetrukket' }];
    const f = byggFamilieArk(r).find((a) => a.familyId === '1')!;
    expect(f.begivenheder[0]).toMatchObject({ faktatype: 'vielse', tilbagetrukket: true });
    expect(f.begivenheder[0].paastande.map((p) => p.valgt)).toEqual([false, false]);
    expect(f.begivenheder[1]).toMatchObject({ faktatype: 'skilsmisse', tilbagetrukket: false });
    expect(vielsesDato(f)).toBeNull();
  });
  it('omstridt konklusion gælder stadig, som på læsersiden', () => {
    const r = raa();
    r.conclusions = [{ target_id: 101, valgt_assertion_id: 501, status: 'omstridt' }];
    const f = byggFamilieArk(r).find((a) => a.familyId === '1')!;
    expect(f.begivenheder[0].tilbagetrukket).toBe(false);
    expect(vielsesDato(f)).toBe('1802');
  });
  it('udgaver samles fra parter og børn', () => {
    expect(f1.sourceIds).toEqual([1, 3]);
    expect(ark.find((a) => a.familyId === '3')!.sourceIds).toEqual([]);
  });
});

describe('aarAf', () => {
  it('finder første årstal', () => {
    expect(aarAf('3.5.1801')).toBe(1801);
    expect(aarAf('ca. 1700-1705')).toBe(1700);
    expect(aarAf(null)).toBeNull();
  });
});

describe('tvillinger', () => {
  it('samme par efter samme_som-foldning er tvillinger; en enlig part har ingen', () => {
    const ark = byggFamilieArk(raa());
    // 20 er alias for 10, 21 for 11 → familie 2 er samme par som familie 1.
    const t = tvillinger(ark, [{ aId: '20', bId: '10' }, { aId: '21', bId: '11' }]);
    expect(t.get('1')).toEqual(['2']);
    expect(t.get('2')).toEqual(['1']);
    expect(t.has('3')).toBe(false);
    expect(tvillinger(ark, []).size).toBe(0);
  });
});
