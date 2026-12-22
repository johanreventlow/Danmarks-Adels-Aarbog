import { describe, expect, it, vi } from 'vitest';
import type { UdgaveFaktaInput } from '@daa/core';
import { LEVETID_MS, REDAKTOER_FRISK_MS, lavPersonDetaljeCache, type UdgaveKontekst } from '../personDetaljeCache';
import type { PersonDetailData } from '../public';

vi.mock('../public', () => ({ fetchPersonDetail: vi.fn(), hentPersonKilder: vi.fn() }));

const faktaInput: UdgaveFaktaInput = { rows: [], udgaver: [], udgaveForPersonRaekke: {}, fritekstKilde: {}, slukketEnighed: new Set() };
const detalje = (o: Partial<PersonDetailData> = {}): PersonDetailData => ({
  bio: 'Tekst', bioVersions: [], offices: [], estates: [], media: [], sources: [], facts: [], factsError: false, faktaInput, ...o,
});
const K: UdgaveKontekst = { udgaver: [{ sourceId: '1', label: 'DAA 2018-20', aar: 2018 }], udgaveForPersonRaekke: { '7': '1' } };
const KILDE = [{ label: 'DAA 2018-20, s. 12' }] as unknown as PersonDetailData['sources'];

function opsaet() {
  let tid = 1_000;
  const hent = vi.fn(async (_id: string, _m?: string[], _kilder?: boolean, _k?: unknown, _r?: boolean) => detalje());
  const hentKilder = vi.fn(async () => KILDE);
  const cache = lavPersonDetaljeCache({ hent: hent as never, hentKilder: hentKilder as never, nu: () => tid });
  return { cache, hent, hentKilder, frem: (ms: number) => { tid += ms; } };
}

describe('personDetaljeCache (#607 pkt 3c, 3d)', () => {
  it('3d: anden gang kommer detaljen fra cachen — også synkront til render — med udgave-konteksten sat ind', async () => {
    const { cache, hent } = opsaet();
    expect(cache.slaaOp('7', ['7', '9'], false, false, K)).toBeNull();
    await cache.hent('7', ['7', '9'], false, K, false);
    const d = cache.slaaOp('7', ['9', '7'], false, false, K);
    expect(d?.bio).toBe('Tekst');
    expect(d?.faktaInput?.udgaver).toBe(K.udgaver);
    expect(cache.slaaOp('7', ['7', '9'], false, false, K)).toBe(d); // samme objekt ved hver render
    await cache.hent('7', ['7', '9'], false, K, false);
    expect(hent).toHaveBeenCalledTimes(1);
  });

  it('3c: en forhåndshentning bruges, når medlemmerne passer, og ellers ikke', async () => {
    const { cache, hent } = opsaet();
    cache.forhaandsHent('7', ['7', '9'], false);
    await cache.hent('7', ['7', '9'], false, K, false);
    expect(hent).toHaveBeenCalledTimes(1);
    await cache.hent('7', ['7', '9', '12'], false, K, false); // modellen foldede en tredje række ind
    expect(hent).toHaveBeenCalledTimes(2);
    expect(hent.mock.calls[1][1]).toEqual(['7', '9', '12']);
  });

  it('kilderne hentes for sig, når modellen kræver dem, og forhåndshentningen er ikke spildt', async () => {
    const { cache, hent, hentKilder } = opsaet();
    cache.forhaandsHent('7', ['7'], false);
    const d = await cache.hent('7', ['7'], true, K, false);
    expect(d.sources).toBe(KILDE);
    expect(hent).toHaveBeenCalledTimes(1);
    expect(hent.mock.calls[0][2]).toBe(false);
    expect(hentKilder).toHaveBeenCalledTimes(1);
    expect(cache.slaaOp('7', ['7'], true, false, K)?.sources).toBe(KILDE);
  });

  it('uden forhåndshentning: ét kald med kilderne med, som før cachen', async () => {
    const { cache, hent, hentKilder } = opsaet();
    hent.mockResolvedValueOnce(detalje({ sources: KILDE }));
    const d = await cache.hent('7', ['7'], true, K, false);
    expect(d.sources).toBe(KILDE);
    expect(hent).toHaveBeenCalledTimes(1);
    expect(hent.mock.calls[0][2]).toBe(true);
    expect(hentKilder).not.toHaveBeenCalled();
    expect(cache.slaaOp('7', ['7'], true, false, K)?.sources).toBe(KILDE);
  });

  it('redaktør og gæst deles ikke om en detalje', async () => {
    const { cache, hent } = opsaet();
    await cache.hent('7', ['7'], false, K, false);
    expect(cache.slaaOp('7', ['7'], false, true, K)).toBeNull();
    await cache.hent('7', ['7'], false, K, true);
    expect(hent).toHaveBeenCalledTimes(2);
  });

  it('fejlede fakta gives videre, men gemmes ikke', async () => {
    const { cache, hent } = opsaet();
    hent.mockResolvedValueOnce(detalje({ factsError: true }));
    expect((await cache.hent('7', ['7'], false, K, false)).factsError).toBe(true);
    expect(cache.slaaOp('7', ['7'], false, false, K)).toBeNull();
    await cache.hent('7', ['7'], false, K, false);
    expect(hent).toHaveBeenCalledTimes(2);
  });

  it('en fejl gemmes ikke', async () => {
    const { cache, hent } = opsaet();
    hent.mockRejectedValueOnce(new Error('PUBLIC_BIO_SOURCE_V2_UNAVAILABLE'));
    await expect(cache.hent('7', ['7'], false, K, false)).rejects.toThrow();
    await cache.hent('7', ['7'], false, K, false);
    expect(hent).toHaveBeenCalledTimes(2);
  });

  it('en detalje over fem minutter gammel hentes igen (billedernes signerede adresser)', async () => {
    const { cache, hent, frem } = opsaet();
    await cache.hent('7', ['7'], false, K, false);
    frem(LEVETID_MS + 1);
    expect(cache.slaaOp('7', ['7'], false, false, K)).toBeNull();
    await cache.hent('7', ['7'], false, K, false);
    expect(hent).toHaveBeenCalledTimes(2);
  });

  it('ryd() glemmer alt, også et svar, der er på vej', async () => {
    const { cache, hent } = opsaet();
    let slip!: (d: PersonDetailData) => void;
    hent.mockImplementationOnce(() => new Promise((r) => { slip = r; }));
    const sent = cache.hent('7', ['7'], false, K, false);
    cache.ryd();
    slip(detalje({ bio: 'Fra før log ind' }));
    await sent;
    expect(cache.slaaOp('7', ['7'], false, false, K)).toBeNull();
  });

  it('redaktøren: en detalje over 10 s skal fornyes, og forny henter frisk og gemmer den nye', async () => {
    const { cache, hent, frem } = opsaet();
    await cache.hent('7', ['7'], false, K, true);
    expect(cache.skalFornyes('7', ['7'], true)).toBe(false); // lige hentet (fx forhåndshentningen)
    frem(REDAKTOER_FRISK_MS + 1);
    expect(cache.skalFornyes('7', ['7'], true)).toBe(true);
    hent.mockResolvedValueOnce(detalje({ bio: 'Rettet i en anden fane' }));
    expect((await cache.hent('7', ['7'], false, K, true, { forny: true })).bio).toBe('Rettet i en anden fane');
    expect(hent).toHaveBeenCalledTimes(2);
    expect(cache.slaaOp('7', ['7'], false, true, K)?.bio).toBe('Rettet i en anden fane');
    expect(cache.skalFornyes('7', ['7'], true)).toBe(false);
  });

  it('gæsten: en detalje skal aldrig fornyes inden for de fem minutter (gæster retter ikke)', async () => {
    const { cache, frem } = opsaet();
    await cache.hent('7', ['7'], false, K, false);
    frem(REDAKTOER_FRISK_MS + 1);
    expect(cache.skalFornyes('7', ['7'], false)).toBe(false);
  });
});

describe('billeder, der kommer efter teksten (R38-23)', () => {
  const B = [{ id: '1', url: 'signed:1' }] as unknown as NonNullable<PersonDetailData['media']>;
  const medSenere = () => {
    let loes!: (v: { media: NonNullable<PersonDetailData['media']>; mediaFejl: boolean }) => void;
    const mediaSenere = new Promise<{ media: NonNullable<PersonDetailData['media']>; mediaFejl: boolean }>((r) => { loes = r; });
    return { d: detalje({ media: null, mediaSenere }), loes: async (v: Parameters<typeof loes>[0]) => { loes(v); await mediaSenere; } };
  };

  it('sættes ind i den gemte detalje', async () => {
    const { cache, hent } = opsaet();
    const { d, loes } = medSenere();
    hent.mockResolvedValueOnce(d);
    await cache.hent('7', ['7'], false, K, false);
    expect(cache.slaaOp('7', ['7'], false, false, K)?.media).toBeNull();
    await loes({ media: B, mediaFejl: false });
    expect(cache.slaaOp('7', ['7'], false, false, K)?.media).toBe(B);
    expect(cache.slaaOp('7', ['7'], false, false, K)?.mediaSenere).toBeUndefined();
  });
  it('fejler de, glemmes detaljen, så næste besøg prøver igen', async () => {
    const { cache, hent } = opsaet();
    const { d, loes } = medSenere();
    hent.mockResolvedValueOnce(d);
    await cache.hent('7', ['7'], false, K, false);
    await loes({ media: [], mediaFejl: true });
    expect(cache.slaaOp('7', ['7'], false, false, K)).toBeNull();
  });
  it('lander de efter log ud, gemmes de ikke', async () => {
    const { cache, hent } = opsaet();
    const { d, loes } = medSenere();
    hent.mockResolvedValueOnce(d);
    await cache.hent('7', ['7'], false, K, false);
    cache.ryd();
    await loes({ media: B, mediaFejl: false });
    expect(cache.slaaOp('7', ['7'], false, false, K)).toBeNull();
  });
  it.each([{ stederUkendt: true }, { mediaFejl: true }])('et ufuldstændigt svar gemmes ikke: %o', async (o) => {
    const { cache, hent } = opsaet();
    hent.mockResolvedValueOnce(detalje(o));
    await cache.hent('7', ['7'], false, K, false);
    expect(cache.slaaOp('7', ['7'], false, false, K)).toBeNull();
  });
});
