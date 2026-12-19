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
      aux: { mediaById: { m1: { id: 'm1' } } },
      haendelserBy: { p1: [{ id: 'h1' }] },
      storieBy: { p2: [{ id: 's1' }] },
      bioBy: { p1: 'Tekst', p2: '' },
    },
  }) as unknown as LokalKopi;

const frisk = (over: Partial<FriskUdsnit> = {}): FriskUdsnit => ({
  canonicalIdById: { p1: 'p1', p2: 'p2' },
  personIds: new Set(['p1', 'p2']),
  ikkeOffentlige: new Set(),
  raaIds: new Set(['p1', 'p2']),
  raaIkkeOffentlige: new Set(),
  unionIds: new Set(['f1']),
  haendelseIds: new Set(['h1']),
  storyIds: new Set(['s1']),
  mediaIds: new Set(['m1']),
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
  it('alias forsvundet fra frisk rå data → forældet', () => {
    const k = kopi();
    k.data.canonicalIdById = { p1: 'p1', p2: 'p2', a7: 'p1' };
    expect(kopiStrukturForaeldet(k, frisk())).toBe(true);
  });
  it('alias er blevet privat/levende mens kanonisk er offentlig → forældet', () => {
    const k = kopi();
    k.data.canonicalIdById = { p1: 'p1', p2: 'p2', a7: 'p1' };
    const f = frisk({ raaIds: new Set(['p1', 'p2', 'a7']), raaIkkeOffentlige: new Set(['a7']) });
    expect(kopiStrukturForaeldet(k, f)).toBe(true);
  });
  it('normal sammenlægning (alias-rækken findes stadig og er offentlig) → ikke forældet', () => {
    const k = kopi();
    k.data.canonicalIdById = { p1: 'p1', p2: 'p2', a7: 'p1' };
    k.data.mergedFrom = { p1: [{ personId: 'a7', linje: null, nr: null, nr_label: null }] };
    const f = frisk({ raaIds: new Set(['p1', 'p2', 'a7']) });
    expect(kopiStrukturForaeldet(k, f)).toBe(false);
  });
  it('proveniens-id forsvundet → forældet', () => {
    const k = kopi();
    k.data.mergedFrom = { p1: [{ personId: 'a8', linje: null, nr: null, nr_label: null }] };
    expect(kopiStrukturForaeldet(k, frisk())).toBe(true);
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
  it('medie-id mangler i den friske mediesamling → forældet', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ mediaIds: new Set(['m2']) }))).toBe(true);
  });
  it('degraderede hændelser springes over uafhængigt af historier', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ haendelseIds: null, storyIds: new Set() }))).toBe(true);
    expect(kopiStrukturForaeldet(kopi(), frisk({ haendelseIds: null }))).toBe(false);
  });
  it('degraderede historier springes over uafhængigt af hændelser', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ storyIds: null, haendelseIds: new Set() }))).toBe(true);
    expect(kopiStrukturForaeldet(kopi(), frisk({ storyIds: null }))).toBe(false);
  });
  it('degraderede hændelser sletter ikke', () => {
    expect(kopiStrukturForaeldet(kopi(), frisk({ haendelseIds: null, storyIds: null }))).toBe(false);
  });
});

describe('kopiBiosForaeldet', () => {
  const delvis = (hentede: string[], bioBy: Record<string, string> = {}) => ({ bioBy, komplet: false, hentede });
  const komplet = (bioBy: Record<string, string>) => ({ bioBy, komplet: true, hentede: ['p1', 'p2'] });

  it('delvis: kun en person med tom kopi-bio blev hentet → ikke forældet', () => {
    expect(kopiBiosForaeldet(kopi(), delvis(['p2']), {})).toBe(false);
  });
  it('delvis: ikke-sammenlagt person hentet uden bio → forældet', () => {
    expect(kopiBiosForaeldet(kopi(), delvis(['p1']), {})).toBe(true);
  });
  it('delvis: personens rå id og alle aliaser skal være hentet uden bio', () => {
    const k = kopi();
    k.data.bioBy = { a7: 'Kopitekst' };
    const kanon = { p1: 'p1', a7: 'p1', a8: 'p1' };
    expect(kopiBiosForaeldet(k, delvis(['p1', 'a7']), kanon)).toBe(false);
    expect(kopiBiosForaeldet(k, delvis(['a7', 'a8']), kanon)).toBe(false);
    expect(kopiBiosForaeldet(k, delvis(['p1', 'a7', 'a8'], { p1: 'Frisk' }), kanon)).toBe(false);
    expect(kopiBiosForaeldet(k, delvis(['p1', 'a7', 'a8'], { p1: '  ' }), kanon)).toBe(true);
  });
  it('bio forsvundet → forældet', () => {
    expect(kopiBiosForaeldet(kopi(), komplet({ p1: '  ' }), {})).toBe(true);
    expect(kopiBiosForaeldet(kopi(), komplet({}), {})).toBe(true);
  });
  it('sammenlagt person: frisk bio under kanonisk id → ikke forældet', () => {
    const k = kopi();
    k.data.bioBy = { a7: 'Tekst' };
    expect(kopiBiosForaeldet(k, komplet({ p1: 'Ny' }), { a7: 'p1' })).toBe(false);
    expect(kopiBiosForaeldet(k, komplet({}), { a7: 'p1' })).toBe(true);
  });
  it('bio med anden tekst → ikke forældet; tom kopi-bio ignoreres', () => {
    expect(kopiBiosForaeldet(kopi(), komplet({ p1: 'Kladde' }), {})).toBe(false);
  });
});

describe('friskUdsnit', () => {
  it('kanoniserer flag og samler id-mængder; degraderet → null', () => {
    const res = {
      db: { persons: [{ id: 'p1' }], unions: [{ id: 'f1' }], parentChild: [] },
      canonicalIdById: { p1: 'p1', r2: 'p1', r5: 'p5' },
      raaPersonFlag: [
        { id: 'p1', levende: false, privat: null },
        { id: 'r2', levende: true, privat: false },
        { id: 'r3', levende: false, privat: true },
        { id: 'r4', levende: null, privat: null },
        { id: 'r5', levende: false, privat: null },
      ],
      degraderet: { haendelser: true, historier: false, livsdatoer: false, pins: false },
      haendelserBy: {},
      storieBy: { p1: [{ id: 's1' }] },
      aux: { mediaById: { m2: { id: 'm2' } } },
    } as unknown as LoadResult;
    const u = friskUdsnit(res);
    expect([...u.ikkeOffentlige].sort()).toEqual(['p1', 'r3', 'r4']);
    expect(u.ikkeOffentlige.has('p5')).toBe(false); // R4: privat null ≠ privat
    expect([...u.raaIkkeOffentlige].sort()).toEqual(['r2', 'r3', 'r4']);
    expect(u.raaIds.has('r5')).toBe(true);
    expect(u.personIds.has('p1')).toBe(true);
    expect(u.unionIds.has('f1')).toBe(true);
    expect(u.haendelseIds).toBeNull();
    expect([...(u.storyIds ?? [])]).toEqual(['s1']);
    expect(u.mediaIds).toEqual(new Set(['m2']));
  });
});
