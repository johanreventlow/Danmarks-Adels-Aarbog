import { friskUdsnit, kopiBiosForaeldet, kopiStrukturForaeldet, type FriskUdsnit } from '../foraeldet';
import type { LokalKopi } from '../format';
import type { LoadResult } from '../../load';

const kopi = (): LokalKopi =>
  ({
    version: 1,
    skrevet: 0,
    antalPersoner: 2,
    fuldstaendig: true,
    data: {
      db: {
        persons: [{ id: 'p1' }, { id: 'p2' }],
        unions: [{ id: 'f1', p1: 'p1', p2: 'p2' }],
        parentChild: [],
      },
      canonicalIdById: { p1: 'p1', p2: 'p2' },
      haendelserBy: { p1: [{ id: 'h1' }] },
      storieBy: { p2: [{ id: 's1' }] },
      bioBy: { p1: 'Tekst', p2: '' },
    },
  }) as unknown as LokalKopi;

const frisk = (over: Partial<FriskUdsnit> = {}): FriskUdsnit => ({
  canonicalIdById: { p1: 'p1', p2: 'p2' },
  personIds: new Set(['p1', 'p2']),
  ikkeOffentlige: new Set(),
  unionIds: new Set(['f1']),
  haendelseIds: new Set(['h1']),
  storyIds: new Set(['s1']),
  ...over,
});

describe('kopiStrukturForaeldet', () => {
  it('samme data → ikke forældet', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk())).toBe(false);
  });
  it('person mangler → forældet', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ personIds: new Set(['p1']) }))).toBe(true);
  });
  it('sammenlagt alias → ikke forældet', () => {
    const f = frisk({ canonicalIdById: { p1: 'p1', p2: 'p9' }, personIds: new Set(['p1', 'p9']) });
    expect(kopiStrukturForaeldet(kopi(), f)).toBe(false);
  });
  it('frisk har personen som levende → forældet', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ ikkeOffentlige: new Set(['p2']) }))).toBe(true);
  });
  it('ægteskab mangler → forældet', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ unionIds: new Set() }))).toBe(true);
  });
  it('hændelse mangler → forældet', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ haendelseIds: new Set() }))).toBe(true);
  });
  it('historie mangler → forældet', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ storyIds: new Set() }))).toBe(true);
  });
  it('degraderede hændelser sletter ikke', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ haendelseIds: null, storyIds: null }))).toBe(false);
  });
});

describe('kopiBiosForaeldet', () => {
  it('delvise bios → kopiBiosForaeldet false', () => {
    expect(kopiBiosForaeldet(kopi(), { bioBy: {}, komplet: false })).toBe(false);
  });
  it('bio forsvundet → forældet', () => {
    expect(kopiBiosForaeldet(kopi(), { bioBy: { p1: '  ' }, komplet: true })).toBe(true);
    expect(kopiBiosForaeldet(kopi(), { bioBy: {}, komplet: true })).toBe(true);
  });
  it('bio med anden tekst → ikke forældet; tom kopi-bio ignoreres', () => {
    expect(kopiBiosForaeldet(kopi(), { bioBy: { p1: 'Kladde' }, komplet: true })).toBe(false);
  });
});

describe('friskUdsnit', () => {
  it('kanoniserer flag og samler id-mængder; degraderet → null', () => {
    const res = {
      db: { persons: [{ id: 'p1' }], unions: [{ id: 'f1' }], parentChild: [] },
      canonicalIdById: { p1: 'p1', r2: 'p1' },
      raaPersonFlag: [
        { id: 'p1', levende: false, privat: null },
        { id: 'r2', levende: true, privat: false },
        { id: 'r3', levende: false, privat: true },
        { id: 'r4', levende: null, privat: null },
      ],
      degraderet: { haendelser: true, historier: false, livsdatoer: false, pins: false },
      haendelserBy: {},
      storieBy: { p1: [{ id: 's1' }] },
    } as unknown as LoadResult;
    const u = friskUdsnit(res);
    expect([...u.ikkeOffentlige].sort()).toEqual(['p1', 'r3', 'r4']);
    expect(u.personIds.has('p1')).toBe(true);
    expect(u.unionIds.has('f1')).toBe(true);
    expect(u.haendelseIds).toBeNull();
    expect([...(u.storyIds ?? [])]).toEqual(['s1']);
  });
});
