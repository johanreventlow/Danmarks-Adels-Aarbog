import type { LoadedBios, LoadResult } from '../../load';

const mockLaes = jest.fn();
const mockSkriv = jest.fn();
const mockSlet = jest.fn();
const mockLaesForsoeg = jest.fn();
const mockNoterForsoeg = jest.fn();
jest.mock('../lager', () => ({
  laesKopi: (...a: unknown[]) => mockLaes(...a),
  skrivKopi: (...a: unknown[]) => mockSkriv(...a),
  sletKopi: (...a: unknown[]) => mockSlet(...a),
  laesRedaktoerForsoeg: (...a: unknown[]) => mockLaesForsoeg(...a),
  noterRedaktoerForsoeg: (...a: unknown[]) => mockNoterForsoeg(...a),
}));
const mockLoadFromSupabase = jest.fn();
jest.mock('../../load', () => ({ loadFromSupabase: (...a: unknown[]) => mockLoadFromSupabase(...a) }));
const mockGaest = { auth: { storageKey: 'daa-gaest' } };
jest.mock('../../../lib/supabase', () => ({ sessionsloesKlient: () => mockGaest }));

import { haandterFriskResultat, lavRedaktoerKopi, nySeq } from '../skriver';
import { byggKopi } from '../format';
import { REDAKTOER_FORSOEG_INTERVAL_MS } from '../format';

const NU = 1_800_000_000_000;
const nu = () => NU;
const person = (id: string, name: string) => ({ id, name, born: 1700, died: 1760, years: '1700–1760', title: '', bio: '', privat: false });

function res(over: Partial<LoadResult> = {}, komplet = true): LoadResult {
  const base = {
    db: { persons: [person('p1', 'Alfa Testsen'), person('p2', 'Beta Testsen')], unions: [], parentChild: [] },
    aux: {
      sourcesBy: {}, estatesBy: {}, officesBy: {}, mediaBy: {}, mediaById: {}, mediaByObjekt: {},
      ownersByEstate: {}, estateList: [], estateById: {}, kildeListe: [], orgListe: [],
      medieListe: [], medieKoeTaellere: {}, godsListe: [], vaabenListe: [],
      vaaben: [], vaabenKoblinger: [], vaabenLinjer: [], slaegtIdBySlug: {},
    },
    rootId: 'p1', focusId: 'p1', relAId: 'p1', relBId: 'p2',
    canonicalIdById: { p1: 'p1', p2: 'p2' },
    mergedFrom: {},
    udgaveLag: { lineage: { byPerson: {}, list: [], navn: {} }, sourcesBy: {}, linjeRaekkerBy: {}, udgaver: [], udgaveForPersonRaekke: {}, bogNrBy: {} },
    geo: { points: [], byPerson: {}, byEstate: {} },
    loadGeo: jest.fn(async () => ({ points: [], byPerson: {}, byEstate: {} })),
    loadBios: jest.fn(async () => ({ bioBy: { p1: 'bio' }, komplet, hentede: komplet ? ['p1', 'p2'] : ['p1'] })),
    genCoordsByPerson: {}, parentsUnknownByPerson: {}, livsdatoBy: {}, haendelserBy: {}, storieBy: {}, feedPins: [],
    sessionsloes: true,
    raaPersonFlag: [{ id: 'p1', levende: false, privat: false }, { id: 'p2', levende: false, privat: false }],
    degraderet: { haendelser: false, historier: false, livsdatoer: false, pins: false },
  };
  return { ...base, ...over } as unknown as LoadResult;
}
const opts = (seq: number, medGeo = false) => ({ seq, medGeo: () => medGeo });
const flush = () => new Promise((r) => setTimeout(r, 0));

const nySekv = () => nySeq();

beforeEach(() => {
  for (const m of [mockLaes, mockSkriv, mockSlet, mockLaesForsoeg, mockNoterForsoeg, mockLoadFromSupabase]) m.mockReset();
  mockLaes.mockResolvedValue(null);
  mockSkriv.mockResolvedValue(undefined);
  mockSlet.mockResolvedValue(undefined);
  mockNoterForsoeg.mockResolvedValue(true);
  jest.spyOn(console, 'warn').mockImplementation(() => undefined);
});
afterEach(() => jest.restoreAllMocks());

describe('haandterFriskResultat', () => {
  it('sessionsløs + komplet → skrives fuldstændig', async () => {
    await haandterFriskResultat(res(), nu, opts(nySekv()));
    expect(mockSkriv).toHaveBeenCalledTimes(1);
    expect(mockSkriv.mock.calls[0][0].fuldstaendig).toBe(true);
    expect(mockSkriv.mock.calls[0][0].data.geo).toBeNull();
  });

  it('sessionsløs + delvis, ingen kopi → skrives ufuldstændig', async () => {
    await haandterFriskResultat(res({}, false), nu, opts(nySekv()));
    expect(mockSkriv).toHaveBeenCalledTimes(1);
    expect(mockSkriv.mock.calls[0][0].fuldstaendig).toBe(false);
  });

  it('delvis erstatter ikke fuldstændig', async () => {
    const r = res();
    const fuld = byggKopi(r, { bioBy: { p1: 'bio' }, komplet: true }, null, NU - 1000)!;
    mockLaes.mockResolvedValue(fuld);
    await haandterFriskResultat(res({}, false), nu, opts(nySekv()));
    expect(mockSkriv).not.toHaveBeenCalled();
    expect(mockSlet).not.toHaveBeenCalled();
  });

  it('forældet struktur slettes uden at vente på bios', async () => {
    const fuld = byggKopi(res(), { bioBy: {}, komplet: true }, null, NU - 1000)!;
    mockLaes.mockResolvedValue(fuld);
    let slip!: (v: LoadedBios) => void;
    const ventende = new Promise<LoadedBios>((r) => { slip = r; });
    // p2 er nu levende i friske data
    const r = res({
      sessionsloes: false,
      raaPersonFlag: [{ id: 'p1', levende: false, privat: false }, { id: 'p2', levende: true, privat: false }],
      loadBios: jest.fn(() => ventende),
    });
    const p = haandterFriskResultat(r, nu, opts(nySekv()));
    await flush();
    expect(mockSlet).toHaveBeenCalledTimes(1);
    expect(r.loadBios).toHaveBeenCalledTimes(1);
    expect(mockSkriv).not.toHaveBeenCalled();
    slip({ bioBy: {}, komplet: true, hentede: ['p1', 'p2'] });
    await p;
    expect(mockSkriv).not.toHaveBeenCalled();
  });

  it('forældede bios sletter kopien, og en ny skrives bagefter', async () => {
    const fuld = byggKopi(res(), { bioBy: { p1: 'gammel' }, komplet: true }, null, NU - 1000)!;
    mockLaes.mockResolvedValue(fuld);
    await haandterFriskResultat(res({
      loadBios: async () => ({ bioBy: {}, komplet: true, hentede: ['p1', 'p2'] }),
    }), nu, opts(nySekv()));
    expect(mockSlet).toHaveBeenCalledTimes(1);
    expect(mockSkriv).toHaveBeenCalledTimes(1);
  });

  it('delvis gæstehentning sletter en fuldstændig kopi med en tilbagetrukket bio', async () => {
    const fuld = byggKopi(res(), { bioBy: { p1: 'gammel' }, komplet: true }, null, NU - 1000)!;
    mockLaes.mockResolvedValue(fuld);
    await haandterFriskResultat(res({
      loadBios: async () => ({ bioBy: {}, komplet: false, hentede: ['p1'] }),
    }), nu, opts(nySekv()));
    expect(mockSlet).toHaveBeenCalledTimes(1);
    expect(mockSkriv).toHaveBeenCalledWith(expect.objectContaining({
      fuldstaendig: false, data: expect.objectContaining({ bioBy: {} }),
    }));
    expect(mockSlet.mock.invocationCallOrder[0]).toBeLessThan(mockSkriv.mock.invocationCallOrder[0]);
  });

  it('en person uden råflag → slet', async () => {
    const r = res({ raaPersonFlag: [{ id: 'p1', levende: false, privat: false }] }); // p2 mangler rå flag
    await haandterFriskResultat(r, nu, opts(nySekv()));
    expect(mockSkriv).not.toHaveBeenCalled();
    expect(mockSlet).toHaveBeenCalledTimes(1);
  });

  it('usikre råflag på en ekstra person kasserer kopien før en afvist bio-hentning', async () => {
    const fuld = byggKopi(res(), { bioBy: { p1: 'bio' }, komplet: true }, null, NU - 1000)!;
    mockLaes.mockResolvedValue(fuld);
    const r = res();
    r.raaPersonFlag.push({ id: 'p3', levende: null, privat: false });
    r.loadBios = jest.fn().mockRejectedValue(new Error('bio'));

    await haandterFriskResultat(r, nu, opts(nySekv()));
    expect(mockSlet).toHaveBeenCalledTimes(1);
    expect(r.loadBios).not.toHaveBeenCalled();
    expect(mockSkriv).not.toHaveBeenCalled();
  });

  it('ikke-sessionsløs resultat skriver aldrig, men må slette en forældet kopi', async () => {
    const fuld = byggKopi(res(), { bioBy: {}, komplet: true }, null, NU - 1000)!;
    mockLaes.mockResolvedValue(fuld);
    const r = res({
      sessionsloes: false,
      raaPersonFlag: [{ id: 'p1', levende: false, privat: false }, { id: 'p2', levende: true, privat: false }],
    } as never);
    await haandterFriskResultat(r, nu, opts(nySekv()));
    expect(mockSkriv).not.toHaveBeenCalled();
    expect(mockSlet).toHaveBeenCalledTimes(1);
    mockSlet.mockClear();
    await haandterFriskResultat(res({ sessionsloes: false } as never), nu, opts(nySekv()));
    expect(mockSkriv).not.toHaveBeenCalled();
  });

  it('geo hentes kun hvis en kortflade har bedt om det', async () => {
    const r1 = res();
    await haandterFriskResultat(r1, nu, opts(nySekv(), false));
    expect(r1.loadGeo).not.toHaveBeenCalled();
    const r2 = res();
    await haandterFriskResultat(r2, nu, opts(nySekv(), true));
    expect(r2.loadGeo).toHaveBeenCalledTimes(1);
    expect(mockSkriv.mock.calls[1][0].data.geo).not.toBeNull();
  });

  it('geo-fejl → kopi uden geo', async () => {
    const r = res({ loadGeo: jest.fn(async () => { throw new Error('x'); }) } as never);
    await haandterFriskResultat(r, nu, opts(nySekv(), true));
    expect(mockSkriv).toHaveBeenCalledTimes(1);
    expect(mockSkriv.mock.calls[0][0].data.geo).toBeNull();
  });

  it('geo-fristen giver en kopi uden geo', async () => {
    jest.useFakeTimers();
    try {
      const r = res({ loadGeo: jest.fn(() => new Promise<never>(() => {})) });
      const resultat = haandterFriskResultat(r, nu, opts(nySekv(), true));
      await jest.advanceTimersByTimeAsync(0);
      expect(r.loadGeo).toHaveBeenCalledTimes(1);
      expect(mockSkriv).not.toHaveBeenCalled();
      await jest.advanceTimersByTimeAsync(20_000);
      expect(mockSkriv).toHaveBeenCalledTimes(1);
      expect(mockSkriv.mock.calls[0][0].data.geo).toBeNull();
      await resultat;
    } finally {
      jest.useRealTimers();
    }
  });

  it('bio-fristen frigør kæden til næste strukturkassation', async () => {
    jest.useFakeTimers();
    try {
      const fuld = byggKopi(res(), { bioBy: { p1: 'bio' }, komplet: true }, null, NU - 1000)!;
      mockLaes.mockResolvedValue(fuld);
      const a = res({ loadBios: jest.fn(() => new Promise<never>(() => {})) });
      const b = res({ sessionsloes: false, raaPersonFlag: a.raaPersonFlag.slice(0, 1) });
      const foerste = haandterFriskResultat(a, nu, opts(nySekv()));
      const andet = haandterFriskResultat(b, nu, opts(nySekv()));
      await jest.advanceTimersByTimeAsync(0);
      expect(a.loadBios).toHaveBeenCalledTimes(1);
      expect(mockSlet).not.toHaveBeenCalled();
      await jest.advanceTimersByTimeAsync(30_000);
      expect(mockSlet).toHaveBeenCalledTimes(1);
      expect(mockSkriv).not.toHaveBeenCalled();
      await Promise.all([foerste, andet]);
    } finally {
      jest.useRealTimers();
    }
  });

  it('fejl sluges (bios afvises) og intet skrives', async () => {
    const r = res({ loadBios: jest.fn(async () => { throw new Error('bio'); }) } as never);
    await expect(haandterFriskResultat(r, nu, opts(nySekv()))).resolves.toBeUndefined();
    expect(mockSkriv).not.toHaveBeenCalled();
  });

  it('en ældre indlæsning, der håndteres efter en nyere, overskriver ikke', async () => {
    const aeldre = nySekv();
    const nyere = nySekv();
    await haandterFriskResultat(res(), nu, opts(nyere));
    expect(mockSkriv).toHaveBeenCalledTimes(1);
    await haandterFriskResultat(res(), nu, opts(aeldre));
    expect(mockSkriv).toHaveBeenCalledTimes(1);
    expect(mockSlet).not.toHaveBeenCalled();
  });

  it('ældre komplette bios kan kassere en kopi, selv efter nyere delvise bios', async () => {
    const fuld = byggKopi(res(), { bioBy: { p2: 'Gammel bio' }, komplet: true }, null, NU - 1000)!;
    mockLaes.mockResolvedValue(fuld);
    const aeldre = nySekv();
    const nyere = nySekv();
    await haandterFriskResultat(res({ sessionsloes: false }, false), nu, opts(nyere));
    expect(mockSlet).not.toHaveBeenCalled();
    expect(mockSkriv).not.toHaveBeenCalled();

    await haandterFriskResultat(res(), nu, opts(aeldre));
    expect(mockSlet).toHaveBeenCalledTimes(1);
    expect(mockSkriv).not.toHaveBeenCalled();
  });

  it('kald serialiseres: næste kalds læsning venter på forrige', async () => {
    let slip!: (v: LoadedBios) => void;
    const ventende = new Promise<LoadedBios>((r) => { slip = r; });
    const a = haandterFriskResultat(res({ loadBios: jest.fn(() => ventende) }), nu, opts(nySekv()));
    const b = haandterFriskResultat(res(), nu, opts(nySekv()));
    await flush();
    expect(mockLaes).toHaveBeenCalledTimes(1);
    slip({ bioBy: {}, komplet: true, hentede: ['p1', 'p2'] });
    await Promise.all([a, b]);
    expect(mockLaes).toHaveBeenCalledTimes(2);
    expect(mockSkriv).toHaveBeenCalledTimes(2);
  });
});

describe('lavRedaktoerKopi', () => {
  it('forsøg under 24 t siden → ingen hentning', async () => {
    mockLaesForsoeg.mockResolvedValue(NU - REDAKTOER_FORSOEG_INTERVAL_MS + 1000);
    await lavRedaktoerKopi(nu);
    expect(mockNoterForsoeg).not.toHaveBeenCalled();
    expect(mockLoadFromSupabase).not.toHaveBeenCalled();
  });

  it('over 24 t → én sessionsløs hentning, forsøget noteret før', async () => {
    mockLaesForsoeg.mockResolvedValue(NU - REDAKTOER_FORSOEG_INTERVAL_MS - 1);
    const orden: string[] = [];
    mockNoterForsoeg.mockImplementation(async () => { orden.push('noter'); return true; });
    mockLoadFromSupabase.mockImplementation(async () => { orden.push('hent'); return res(); });
    await lavRedaktoerKopi(nu);
    expect(orden).toEqual(['noter', 'hent']);
    expect(mockLoadFromSupabase).toHaveBeenCalledWith({ klient: mockGaest });
    expect(mockSkriv).toHaveBeenCalledTimes(1);
  });

  it('redaktør uden kopi: anden start samme døgn → ingen ny hentning', async () => {
    let gemt: number | null = null;
    mockLaesForsoeg.mockImplementation(async () => gemt);
    mockNoterForsoeg.mockImplementation(async (t: number) => { gemt = t; return true; });
    mockLoadFromSupabase.mockImplementation(async () => res());
    await lavRedaktoerKopi(nu);
    await lavRedaktoerKopi(() => NU + 3600_000);
    expect(mockLoadFromSupabase).toHaveBeenCalledTimes(1);
  });

  it('fejl i hentningen sluges', async () => {
    mockLaesForsoeg.mockResolvedValue(null);
    mockLoadFromSupabase.mockRejectedValue(new Error('net'));
    await expect(lavRedaktoerKopi(nu)).resolves.toBeUndefined();
    expect(mockSkriv).not.toHaveBeenCalled();
  });

  it('samtidige redaktørforsøg giver kun én hentning', async () => {
    let gemt: number | null = null;
    mockLaesForsoeg.mockImplementation(async () => gemt);
    mockNoterForsoeg.mockImplementation(async (t: number) => { gemt = t; return true; });
    mockLoadFromSupabase.mockResolvedValue(res());

    await Promise.all([lavRedaktoerKopi(nu), lavRedaktoerKopi(nu)]);
    expect(mockLoadFromSupabase).toHaveBeenCalledTimes(1);
  });

  it('en hængende redaktørhentning blokerer ikke et senere forsøg efter døgnfristen', async () => {
    let gemt: number | null = null;
    mockLaesForsoeg.mockImplementation(async () => gemt);
    mockNoterForsoeg.mockImplementation(async (t: number) => { gemt = t; return true; });
    mockLoadFromSupabase.mockImplementationOnce(() => new Promise<never>(() => {}));
    mockLoadFromSupabase.mockResolvedValue(res());

    void lavRedaktoerKopi(nu); // hænger for evigt
    await flush();
    await lavRedaktoerKopi(() => NU + REDAKTOER_FORSOEG_INTERVAL_MS + 1);
    expect(mockLoadFromSupabase).toHaveBeenCalledTimes(2);
  });

  it('fejlende notering af redaktørforsøg afbryder før hentning', async () => {
    mockLaesForsoeg.mockResolvedValue(null);
    mockNoterForsoeg.mockResolvedValue(false);
    mockLoadFromSupabase.mockResolvedValue(res());

    await lavRedaktoerKopi(nu);
    expect(mockLoadFromSupabase).not.toHaveBeenCalled();
  });
});

describe('nySeq', () => {
  it('er voksende', () => {
    const a = nySeq();
    expect(nySeq()).toBeGreaterThan(a);
  });
});
