// @vitest-environment jsdom
import { act, renderHook, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { buildBookmarkList, createRemoteBookmarkRepository, useBookmarks } from '../bookmarks';
import type { Model, ModelPerson } from '../types';

// In-memory fake af supabase.from('bookmark')-kæden. Delt mutabel tilstand pr. test.
let rows: { user_id: string; person_id: string }[] = [];
let failNextWrite = false;
let failNextList = false;
const IDENTITY_CANON: Record<string, string> = {};

vi.mock('../../supabase', () => ({
  supabase: {
    from: (table: string) => {
      if (table !== 'bookmark') throw new Error('uventet tabel: ' + table);
      return {
        select: () => ({
          order: () => {
            if (failNextList) { failNextList = false; return Promise.resolve({ data: null, error: { message: 'netværk' } }); }
            return Promise.resolve({ data: rows.map((r) => ({ person_id: r.person_id })), error: null });
          },
        }),
        upsert: (row: { person_id: string }) => {
          if (failNextWrite) { failNextWrite = false; return Promise.resolve({ error: { message: 'boom' } }); }
          if (!rows.some((r) => r.person_id === row.person_id)) rows.unshift({ user_id: 'u1', person_id: row.person_id });
          return Promise.resolve({ error: null });
        },
        delete: () => ({
          eq: (_col: string, id: string) => {
            if (failNextWrite) { failNextWrite = false; return Promise.resolve({ error: { message: 'boom' } }); }
            rows = rows.filter((r) => r.person_id !== id);
            return Promise.resolve({ error: null });
          },
        }),
      };
    },
  },
}));

function person(id: string, name: string, born: number | null = null): ModelPerson {
  return { id, name, born, died: null, years: born ? `* ${born}` : '', title: '', bio: '', privat: false, parentId: null, spouse: '' };
}

function makeModel(persons: ModelPerson[], lineageByPerson: Record<string, string[]> = {}, lineageNavn: Record<string, string> = {}): Model {
  const byId = Object.fromEntries(persons.map((p) => [p.id, p]));
  return {
    persons, byId,
    indexes: { spousesBy: {}, medforaeldreBy: {}, childIdx: {}, parentsByChild: {}, childrenByUnion: {}, unionById: {}, konfByEdge: {} },
    lineage: { byPerson: lineageByPerson, list: [], navn: lineageNavn },
  };
}

beforeEach(() => { rows = []; failNextWrite = false; failNextList = false; });

describe('useBookmarks — udlogget', () => {
  it('tom liste, canSave=false, toggle er no-op', () => {
    const { result } = renderHook(() => useBookmarks(null, IDENTITY_CANON));
    expect(result.current.ids.size).toBe(0);
    expect(result.current.canSave).toBe(false);
    expect(result.current.ready).toBe(true);
    act(() => result.current.toggle('1'));
    expect(result.current.ids.size).toBe(0);
  });
});

describe('useBookmarks — logget ind', () => {
  const userId = 'u1';

  it('henter list() ved mount', async () => {
    rows = [{ user_id: 'u1', person_id: '42' }];
    const { result } = renderHook(() => useBookmarks(userId, IDENTITY_CANON));
    expect(result.current.ready).toBe(false);
    await waitFor(() => expect(result.current.ids.has('42')).toBe(true));
    expect(result.current.ready).toBe(true);
    expect(result.current.canSave).toBe(true);
  });

  it('toggle gemmer optimistisk + persisterer (person_id som streng)', async () => {
    const { result } = renderHook(() => useBookmarks(userId, IDENTITY_CANON));
    await waitFor(() => expect(result.current.canSave).toBe(true));
    act(() => result.current.toggle('99999999999999'));
    expect(result.current.ids.has('99999999999999')).toBe(true);
    await waitFor(() => expect(rows.some((r) => r.person_id === '99999999999999')).toBe(true));
  });

  it('rollback ved skrivefejl', async () => {
    const { result } = renderHook(() => useBookmarks(userId, IDENTITY_CANON));
    await waitFor(() => expect(result.current.canSave).toBe(true));
    failNextWrite = true;
    act(() => result.current.toggle('1'));
    expect(result.current.ids.has('1')).toBe(true); // optimistisk
    await waitFor(() => expect(result.current.ids.has('1')).toBe(false)); // rullet tilbage
  });

  it('kanoniciserer via canon', async () => {
    rows = [{ user_id: 'u1', person_id: 'alias1' }];
    const canonicalIds = { alias1: 'canon1' };
    const { result } = renderHook(() => useBookmarks(userId, canonicalIds));
    await waitFor(() => expect(result.current.ids.has('canon1')).toBe(true));
  });

  it('review 22 M1: gentaget tryk på samme id mens skrivning er in-flight ignoreres', async () => {
    const { result } = renderHook(() => useBookmarks(userId, IDENTITY_CANON));
    await waitFor(() => expect(result.current.canSave).toBe(true));
    act(() => { result.current.toggle('7'); result.current.toggle('7'); });
    expect(result.current.ids.has('7')).toBe(true);
    await waitFor(() => expect(rows.filter((r) => r.person_id === '7')).toHaveLength(1));
  });

  it('review 22 N1: samme userId (primitiv) på tværs af re-renders udløser ikke ny fetch', async () => {
    const { result, rerender } = renderHook(() => useBookmarks(userId, IDENTITY_CANON));
    await waitFor(() => expect(result.current.canSave).toBe(true));
    const idsBefore = result.current.ids;
    rerender();
    rerender();
    // Samme userId + samme canon-reference → effekten refirer ikke → samme ids-reference.
    expect(result.current.ids).toBe(idsBefore);
  });

  it('skjuler gammel brugers ids og er ikke ready under et brugerskift', async () => {
    rows = [{ user_id: 'u1', person_id: '42' }];
    const { result, rerender } = renderHook(
      ({ uid }: { uid: string }) => useBookmarks(uid, IDENTITY_CANON),
      { initialProps: { uid: 'u1' } },
    );
    await waitFor(() => expect(result.current.ready).toBe(true));
    expect(result.current.ids.has('42')).toBe(true);

    rows = [{ user_id: 'u2', person_id: '84' }];
    rerender({ uid: 'u2' });
    expect(result.current.ready).toBe(false);
    expect(result.current.ids.size).toBe(0);
    await waitFor(() => expect(result.current.ready).toBe(true));
    expect(result.current.ids.has('84')).toBe(true);
    expect(result.current.ids.has('42')).toBe(false);
  });

  it('rehydrerer og bumper version når kanoniseringsmappet skifter', async () => {
    rows = [{ user_id: 'u1', person_id: 'alias1' }];
    const rawMap: Record<string, string> = {};
    const canonicalMap = { alias1: 'canon1' };
    const { result, rerender } = renderHook(
      ({ map }: { map: Record<string, string> }) => useBookmarks(userId, map),
      { initialProps: { map: rawMap } },
    );
    await waitFor(() => expect(result.current.ready).toBe(true));
    const firstVersion = result.current.hydrationVersion;
    expect(result.current.ids.has('alias1')).toBe(true);

    rerender({ map: canonicalMap });
    expect(result.current.ready).toBe(false);
    expect(result.current.ids.size).toBe(0);
    await waitFor(() => expect(result.current.ready).toBe(true));
    expect(result.current.hydrationVersion).toBeGreaterThan(firstVersion);
    expect(result.current.ids.has('canon1')).toBe(true);
  });
});

describe('useBookmarks — hentefejl (review 37 W12)', () => {
  it('list() afviser ved fejl i stedet for at returnere en tom liste', async () => {
    failNextList = true;
    await expect(createRemoteBookmarkRepository().list()).rejects.toThrow('netværk');
  });

  it('en fejlet hentning er en fejltilstand, ikke »ingen bogmærker«, og feedet blokeres ikke', async () => {
    rows = [{ user_id: 'u1', person_id: '42' }];
    failNextList = true;
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
    const { result } = renderHook(() => useBookmarks('u1', IDENTITY_CANON));
    await waitFor(() => expect(result.current.fejl).toBe(true));
    // ready=true: feedet venter ikke for evigt på et bogmærke-snapshot (det får bare ingen bogmærker).
    expect(result.current.ready).toBe(true);
    expect(result.current.ids.size).toBe(0);
    expect(warn).toHaveBeenCalled();

    act(() => result.current.genindlaes());
    await waitFor(() => expect(result.current.ids.has('42')).toBe(true));
    expect(result.current.fejl).toBe(false);
    warn.mockRestore();
  });

  it('logout efter en fejl rydder fejltilstanden', async () => {
    failNextList = true;
    const warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
    const { result, rerender } = renderHook(
      ({ uid }: { uid: string | null }) => useBookmarks(uid, IDENTITY_CANON),
      { initialProps: { uid: 'u1' as string | null } },
    );
    await waitFor(() => expect(result.current.fejl).toBe(true));
    rerender({ uid: null });
    expect(result.current.fejl).toBe(false);
    warn.mockRestore();
  });
});

// #622 trin 4: på en personside lander den fulde model (og dens id-kort) i baggrunden. Siden må ikke kunne se det.
describe('useBookmarks — id-kortet lander efter listen', () => {
  const kort = { kopi: 'kanon' };
  const start = async (gemt: string[]) => {
    rows = gemt.map((person_id) => ({ user_id: 'u1', person_id }));
    const r = renderHook(({ map, uid }: { map: Record<string, string>; uid: string }) => useBookmarks(uid, map), { initialProps: { map: IDENTITY_CANON, uid: 'u1' } });
    await waitFor(() => expect(r.result.current.ready).toBe(true));
    return r;
  };

  it('has() svarer det samme, mens listen hentes igen', async () => {
    const { result, rerender } = await start(['kopi']);
    expect(result.current.has('kopi')).toBe(true);
    rerender({ map: kort, uid: 'u1' });
    expect(result.current.ready).toBe(false);
    expect(result.current.has('kopi')).toBe(true);
    expect(result.current.has('kanon')).toBe(true);
    await waitFor(() => expect(result.current.ready).toBe(true));
    expect(result.current.has('kopi')).toBe(true);
  });

  it('en anden bruger arver ikke den forriges bogmærker i has()', async () => {
    const { result, rerender } = await start(['kopi']);
    rows = [];
    rerender({ map: IDENTITY_CANON, uid: 'u2' });
    expect(result.current.has('kopi')).toBe(false);
  });

  it('et tryk, mens listen hentes igen, fjerner bogmærket i stedet for at gemme det en gang til', async () => {
    const { result, rerender } = await start(['kopi']);
    rerender({ map: kort, uid: 'u1' });
    act(() => result.current.toggle('kanon'));
    expect(result.current.has('kanon')).toBe(false);
    await waitFor(() => expect(rows).toEqual([]));
    await waitFor(() => expect(result.current.ready).toBe(true));
    expect(result.current.has('kanon')).toBe(false);
  });

  it('det id, der er gemt, fjernes, også når det er en kopi', async () => {
    const { result, rerender } = await start(['kopi']);
    rerender({ map: kort, uid: 'u1' });
    await waitFor(() => expect(result.current.ready).toBe(true));
    act(() => result.current.toggle('kanon'));
    await waitFor(() => expect(rows).toEqual([]));
  });
});

describe('buildBookmarkList', () => {
  const reventlow = person('1', 'Anders Reventlow', 1700);
  const ahlefeldt = person('2', 'Bertha Ahlefeldt', 1650);
  const noLineage = person('3', 'Carl Ukendt', 1720);

  const model = makeModel([reventlow, ahlefeldt, noLineage], {
    '1': ['I'],
    '2': ['II', 'I'], // multi-lineage — første kode 'II' afgør gruppe
  }, { I: 'Den holstenske linje', II: 'Den anden linje' });

  it("sort='navn' → én flad gruppe, sorteret A-Å (compareDanish)", () => {
    const groups = buildBookmarkList(['1', '2', '3'], model, 'navn');
    expect(groups).toHaveLength(1);
    expect(groups[0].linje).toBeNull();
    expect(groups[0].people.map((p) => p.id)).toEqual(['1', '2', '3']); // "Anders.." < "Bertha.." < "Carl.." (compareDanish på fulde navn)
  });

  it("sort='linje' → grupperer på FØRSTE linje-kode, multi-lineage-person i én deterministisk gruppe", () => {
    const groups = buildBookmarkList(['1', '2', '3'], model, 'linje');
    const byLinje = Object.fromEntries(groups.map((g) => [g.linje, g.people.map((p) => p.id)]));
    expect(byLinje['I']).toEqual(['1']);
    expect(byLinje['II']).toEqual(['2']);
    expect(byLinje['Uden linje']).toEqual(['3']);
  });

  it('tekniske linjenøgler (legacy-source:) bliver aldrig en gruppe eller en overskrift', () => {
    const m = makeModel([reventlow, ahlefeldt], {
      '1': ['legacy-source:3:II', 'I'],
      '2': ['legacy-source:3:IV'],
    }, { I: 'Den holstenske linje' });
    const groups = buildBookmarkList(['1', '2'], m, 'linje');
    expect(groups.map((g) => [g.linje, g.navn, g.people.map((p) => p.id)])).toEqual([
      ['I', 'Den holstenske linje', ['1']],
      ['Uden linje', 'Uden linje', ['2']],
    ]);
  });

  it('grupperer på kanonisk linje: samme linje i to udgaver er én gruppe (slutreview I-1)', () => {
    const m = makeModel([reventlow, ahlefeldt], { '1': ['K:2018'], '2': ['legacy-source:3:1939', 'K:1939'] },
      { 'K:2018': 'Den holstenske linje', 'K:1939': 'Den holstenske linje', K: 'Den holstenske linje' });
    m.lineage!.kanonisk = { 'K:2018': 'K', 'K:1939': 'K' };
    expect(buildBookmarkList(['1', '2'], m, 'linje').map((g) => [g.linje, g.navn, g.people.map((p) => p.id)])).toEqual([
      ['K', 'Den holstenske linje', ['1', '2']],
    ]);
  });

  it('person uden linje-kode havner i "Uden linje"-gruppe sidst', () => {
    const groups = buildBookmarkList(['3', '1'], model, 'linje');
    expect(groups[groups.length - 1].linje).toBe('Uden linje');
  });

  it('ukendt/forældet id filtreres bort', () => {
    const groups = buildBookmarkList(['1', '999'], model, 'navn');
    expect(groups[0].people.map((p) => p.id)).toEqual(['1']);
  });

  it('Æ/Ø/Å sortering via compareDanish', () => {
    const aase = person('4', 'Åse Reventlow');
    const oster = person('5', 'Østerbo Reventlow');
    const m2 = makeModel([aase, oster]);
    const groups = buildBookmarkList(['4', '5'], m2, 'navn');
    expect(groups[0].people.map((p) => p.id)).toEqual(['5', '4']); // Ø før Å
  });
});
