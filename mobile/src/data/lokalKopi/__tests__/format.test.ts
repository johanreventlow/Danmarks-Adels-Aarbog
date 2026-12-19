import type { LoadResult } from '../../load';
import {
  KOPI_FORMAT_VERSION,
  KOPI_MAKS_ALDER_MS,
  byggKopi,
  gyldigKopi,
  maaErstatte,
  type LokalKopi,
} from '../format';

const NU = 1_800_000_000_000;

const person = (id: string, name: string) => ({ id, name, born: 1700, died: 1760, years: '1700–1760', title: '', bio: '', privat: false });

function res(over: Partial<LoadResult> = {}): LoadResult {
  const base = {
    db: {
      persons: [person('p1', 'Alfa Testsen'), person('p2', 'Beta Testsen')],
      unions: [{ id: 'f1', p1: 'p1', p2: 'p2', p2_name: 'Beta Testsen', year: 1720 }],
      parentChild: [],
    },
    aux: {
      sourcesBy: {}, estatesBy: {}, officesBy: {}, mediaBy: {}, mediaById: {}, mediaByObjekt: {},
      ownersByEstate: {}, estateList: [], estateById: { g1: { id: 'g1' } }, kildeListe: [], orgListe: [],
      medieListe: [], medieKoeTaellere: {}, godsListe: [], vaabenListe: [{ id: 'v1', blasonering: '', note: '' }],
      vaaben: [], vaabenKoblinger: [], vaabenLinjer: [], slaegtIdBySlug: {},
    },
    rootId: 'p1', focusId: 'p1', relAId: 'p1', relBId: 'p2',
    canonicalIdById: { p1: 'p1', p2: 'p2' },
    mergedFrom: {},
    udgaveLag: {},
    geo: { shouldNotBeCopied: true },
    loadGeo: async () => ({}),
    loadBios: async () => ({ bioBy: {}, komplet: true }),
    genCoordsByPerson: {},
    parentsUnknownByPerson: {},
    livsdatoBy: {},
    haendelserBy: { p1: [{ id: 'h1' }] },
    storieBy: { p1: [{ id: 's1' }] },
    feedPins: [],
    sessionsloes: true,
    raaPersonFlag: [
      { id: 'p1', levende: false, privat: false },
      { id: 'p2', levende: false, privat: false },
    ],
    degraderet: { haendelser: false, historier: false, livsdatoer: false, pins: false },
  };
  return { ...base, ...over } as unknown as LoadResult;
}

const bios = { bioBy: { p1: 'bio' }, komplet: true };

describe('byggKopi', () => {
  it('bygger en gyldig kopi uden closures og fail-closed-felter', () => {
    const k = byggKopi(res(), bios, null, NU)!;
    expect(k).not.toBeNull();
    expect(k.version).toBe(KOPI_FORMAT_VERSION);
    expect(k.skrevet).toBe(NU);
    expect(k.antalPersoner).toBe(2);
    expect(k.fuldstaendig).toBe(true);
    const s = JSON.stringify(k);
    expect(s).not.toContain('raaPersonFlag');
    expect(s).not.toContain('degraderet');
    expect(s).not.toContain('shouldNotBeCopied');
    expect(k.data.geo).toBeNull();
  });

  it('nægter uden sessionsloes', () => {
    expect(byggKopi(res({ sessionsloes: false }), bios, null, NU)).toBeNull();
  });

  it.each([
    ['levende', { id: 'p2', levende: true, privat: false }],
    ['null-levende', { id: 'p2', levende: null, privat: false }],
    ['privat', { id: 'p2', levende: false, privat: true }],
    ['null-privat', { id: 'p2', levende: false, privat: null }],
  ])('nægter ved %s', (_n, flag) => {
    const r = res({ raaPersonFlag: [{ id: 'p1', levende: false, privat: false }, flag] });
    expect(byggKopi(r, bios, null, NU)).toBeNull();
  });

  it('pins til ukendte præfikser eller personer uden for kopien udelades', () => {
    const r = res({
      feedPins: [
        { kortNoegle: 'portrait:p1', handling: 'pin' },
        { kortNoegle: 'portrait:p9', handling: 'pin' },
        { kortNoegle: 'ukendt:p1', handling: 'pin' },
        { kortNoegle: 'slaegt:p1:p9', handling: 'skjul' },
        { kortNoegle: 'slaegt:p1:p2', handling: 'pin' },
        { kortNoegle: 'samle:personer', handling: 'skjul' },
        { kortNoegle: 'arkiv:h1', handling: 'pin' },
        { kortNoegle: 'arkiv:h9', handling: 'pin' },
        { kortNoegle: 'story:s1', handling: 'pin' },
        { kortNoegle: 'story:s9', handling: 'pin' },
        { kortNoegle: 'gods:g1', handling: 'pin' },
        { kortNoegle: 'gods:g9', handling: 'pin' },
        { kortNoegle: 'vaaben:v1', handling: 'pin' },
        { kortNoegle: 'vaaben:v9', handling: 'pin' },
        { kortNoegle: 'forbundet:f1', handling: 'pin' },
        { kortNoegle: 'forbundet:f9', handling: 'pin' },
      ],
    });
    const k = byggKopi(r, bios, null, NU)!;
    expect(k.data.feedPins.map((p) => p.kortNoegle)).toEqual([
      'portrait:p1', 'slaegt:p1:p2', 'samle:personer', 'arkiv:h1', 'story:s1', 'gods:g1', 'vaaben:v1', 'forbundet:f1',
    ]);
  });

  it('serialiseret kopi rummer hverken id eller navn (også p2_name) på en udelukket person', () => {
    const r = res({
      db: {
        persons: [person('p1', 'Alfa Testsen')],
        unions: [
          { id: 'f1', p1: 'p1', p2: 'x9', p2_name: 'Xenia Udeladt', year: 1720 },
          { id: 'f2', p1: 'x9', p2: null, p2_name: 'Xenia Udeladt', year: 1721 },
        ],
        parentChild: [{ child: 'x9', parent: 'p1', union: 'f1' }],
      },
      canonicalIdById: { p1: 'p1', x9: 'x9' },
      haendelserBy: { p1: [{ id: 'h1' }], x9: [{ id: 'h2' }] },
      storieBy: { x9: [{ id: 's2' }] },
      livsdatoBy: { x9: {} },
      feedPins: [{ kortNoegle: 'portrait:x9', handling: 'pin' }],
      raaPersonFlag: [{ id: 'p1', levende: false, privat: false }],
    } as unknown as Partial<LoadResult>);
    const k = byggKopi(r, { bioBy: { p1: 'b', x9: 'Xenia Udeladt bio' }, komplet: true }, null, NU)!;
    expect(k).not.toBeNull();
    const s = JSON.stringify(k);
    expect(s).not.toContain('x9');
    expect(s).not.toContain('Xenia');
  });

  it('delvise bios → fuldstaendig false', () => {
    expect(byggKopi(res(), { bioBy: {}, komplet: false }, null, NU)!.fuldstaendig).toBe(false);
  });

  it('degraderet hændelser → fuldstaendig false', () => {
    const r = res({ degraderet: { haendelser: true, historier: false, livsdatoer: false, pins: false } });
    expect(byggKopi(r, bios, null, NU)!.fuldstaendig).toBe(false);
  });
});

describe('maaErstatte', () => {
  const k = (fuldstaendig: boolean) => ({ fuldstaendig }) as LokalKopi;
  it('matrix', () => {
    expect(maaErstatte(null, k(false))).toBe(true);
    expect(maaErstatte(null, k(true))).toBe(true);
    expect(maaErstatte(k(false), k(false))).toBe(true);
    expect(maaErstatte(k(false), k(true))).toBe(true);
    expect(maaErstatte(k(true), k(true))).toBe(true);
    expect(maaErstatte(k(true), k(false))).toBe(false);
  });
});

describe('gyldigKopi', () => {
  const ok = () => byggKopi(res(), bios, null, NU)!;
  it('accepterer en rundtur', () => {
    expect(gyldigKopi(JSON.parse(JSON.stringify(ok())), NU + 1000)).not.toBeNull();
  });
  it('null ved forkert version', () => {
    expect(gyldigKopi({ ...ok(), version: 999 }, NU)).toBeNull();
  });
  it('null ved for gammel', () => {
    expect(gyldigKopi(ok(), NU + KOPI_MAKS_ALDER_MS + 1)).toBeNull();
  });
  it('null ved manglende data.db.persons', () => {
    const kk = ok() as unknown as { data: { db: object } };
    kk.data.db = {};
    expect(gyldigKopi(kk, NU)).toBeNull();
  });
  it.each([[null], ['x'], [42], [undefined]])('null ved ikke-objekt %p', (v) => {
    expect(gyldigKopi(v, NU)).toBeNull();
  });
});
