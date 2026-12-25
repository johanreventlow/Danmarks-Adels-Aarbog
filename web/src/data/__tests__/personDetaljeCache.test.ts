import { describe, expect, it, vi } from 'vitest';
import type { UdgaveFaktaInput } from '@daa/core';
import { beholdViste, LEVETID_MS, REDAKTOER_FRISK_MS, lavPersonDetaljeCache, type UdgaveKontekst } from '../personDetaljeCache';
import type { BilledSvar, KildeSvar, NavneSvar, PersonDetailData, SideDetalje } from '../public';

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

  it.each(['mens den er på vej', 'når den er landet'])('forhåndshentet med kilderne: ingen dobbelt hentning af dem %s', async (hvornaar) => {
    const { cache, hent, hentKilder } = opsaet();
    hent.mockResolvedValueOnce(detalje({ sources: KILDE }));
    cache.forhaandsHent('7', ['7'], false, true);
    if (hvornaar === 'når den er landet') await new Promise((r) => setTimeout(r, 0));
    const d = await cache.hent('7', ['7'], true, K, false);
    expect(d.sources).toBe(KILDE);
    expect([hent.mock.calls.length, hent.mock.calls[0][2], hentKilder.mock.calls.length]).toEqual([1, true, 0]);
  });

  it('forhåndshentet med kilderne, som kommer senere eller fejler: det siges, og næste besøg henter kun dem', async () => {
    const { cache, hent, hentKilder } = opsaet();
    vi.spyOn(console, 'warn').mockImplementation(() => {});
    let loes!: (v: KildeSvar) => void;
    hent.mockResolvedValueOnce({ ...detalje(), sources: null, kilderSenere: new Promise<KildeSvar>((r) => { loes = r; }) } as never);
    cache.forhaandsHent('7', ['7'], false, true);
    const d: SideDetalje = await cache.hent('7', ['7'], true, K, false);
    expect(d.sources).toBeNull();
    loes({ sources: null, kilderFejl: true });
    expect(await d.kilderSenere).toEqual({ sources: null, kilderFejl: true });
    expect(hentKilder).not.toHaveBeenCalled();
    await new Promise((r) => setTimeout(r, 0));
    const igen: SideDetalje = await cache.hent('7', ['7'], true, K, false);
    expect(igen.sources ?? (await igen.kilderSenere)?.sources).toBe(KILDE);
    expect([hent, hentKilder].map((f) => f.mock.calls.length)).toEqual([1, 1]);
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

describe('embeder, besiddelser og kilder, der kommer efter teksten (#622 trin 4)', () => {
  const O = [{ label: 'Kammerherre', period: '1774', rolle: 'kammerherre' }];
  const NAVNE: NavneSvar = { offices: O, estates: [], navneFejl: false };
  const FORVENTET = { offices: [{ period: '1774', rolle: 'kammerherre' }], estates: [] };
  const lover = <T,>() => { let loes!: (v: T) => void; const p = new Promise<T>((r) => { loes = r; }); return { p, loes }; };
  const roe = () => new Promise((r) => setTimeout(r, 0));
  function delt() {
    const navne = lover<NavneSvar>(); const kilder = lover<KildeSvar>(); const billeder = lover<BilledSvar>();
    const d: SideDetalje = { ...detalje(), offices: null, estates: null, forventet: FORVENTET, navneSenere: navne.p, sources: null, kilderSenere: kilder.p, media: null, mediaSenere: billeder.p };
    return { d, navne, kilder, billeder };
  }

  it.each([['navne', 'kilder', 'billeder'], ['billeder', 'kilder', 'navne'], ['kilder', 'navne', 'billeder']] as const)('hele svaret gemmes, uanset ordenen: %s, %s, %s', async (...orden) => {
    const { cache, hent } = opsaet();
    const x = delt();
    hent.mockResolvedValueOnce(x.d as never);
    const foerst = await cache.hent('7', ['7'], true, K, false);
    expect([foerst.bio, foerst.offices, foerst.sources]).toEqual(['Tekst', null, null]);
    const land = { navne: () => x.navne.loes(NAVNE), kilder: () => x.kilder.loes({ sources: KILDE, kilderFejl: false }), billeder: () => x.billeder.loes({ media: [], mediaFejl: false }) };
    for (const del of orden) { land[del](); await roe(); }
    const d = cache.slaaOp('7', ['7'], true, false, K);
    expect(d).toMatchObject({ bio: 'Tekst', offices: O, estates: [], sources: KILDE, media: [] });
    expect([d?.navneSenere, d?.kilderSenere, d?.mediaSenere]).toEqual([undefined, undefined, undefined]);
    await cache.hent('7', ['7'], true, K, false);
    expect(hent).toHaveBeenCalledTimes(1);
  });

  it('tilbage til personen, før det senere er landet: teksten og det, der er på vej, ikke forfra', async () => {
    const { cache, hent } = opsaet();
    const x = delt();
    hent.mockResolvedValueOnce(x.d as never);
    await cache.hent('7', ['7'], true, K, false);
    const d = cache.slaaOp('7', ['7'], true, false, K);
    expect([d?.bio, d?.sources]).toEqual(['Tekst', null]);
    x.kilder.loes({ sources: KILDE, kilderFejl: false });
    expect((await d?.kilderSenere)?.sources).toBe(KILDE);
  });

  it('fejler navnene, glemmes detaljen; fejler kun kilderne, hentes kun de igen. En fejl gemmes aldrig som »ingen«', async () => {
    const { cache, hent, hentKilder } = opsaet();
    const x = delt();
    hent.mockResolvedValueOnce(x.d as never);
    await cache.hent('7', ['7'], true, K, false);
    x.navne.loes(NAVNE); x.billeder.loes({ media: [], mediaFejl: false }); x.kilder.loes({ sources: null, kilderFejl: true });
    await roe();
    expect(cache.slaaOp('7', ['7'], true, false, K)).toBeNull();
    const igen = await cache.hent('7', ['7'], true, K, false);
    expect(igen.offices).toBe(O);
    expect(igen.kilderFejl).toBeFalsy(); // de hentes igen: den gamle fejl må ikke stå imens
    expect(igen.sources ?? (await igen.kilderSenere)?.sources).toBe(KILDE);
    expect([hent, hentKilder].map((f) => f.mock.calls.length)).toEqual([1, 1]);

    const y = delt();
    hent.mockResolvedValueOnce(y.d as never);
    await cache.hent('8', ['8'], true, K, false);
    y.navne.loes({ offices: null, estates: null, navneFejl: true });
    await roe();
    expect(cache.slaaOp('8', ['8'], true, false, K)).toBeNull();
    await cache.hent('8', ['8'], true, K, false);
    expect(hent).toHaveBeenCalledTimes(3);
  });

  it.each(['forhåndshentet detalje', 'fornyelse'])('teksten venter heller ikke på kilder, der hentes for sig (%s)', async (vej) => {
    const { cache, hent, hentKilder, frem } = opsaet();
    const k = lover<typeof KILDE>();
    if (vej === 'fornyelse') { await cache.hent('7', ['7'], false, K, true); frem(REDAKTOER_FRISK_MS + 1); }
    else cache.forhaandsHent('7', ['7'], true);
    hentKilder.mockReturnValueOnce(k.p);
    const d = await cache.hent('7', ['7'], true, K, true, { forny: vej === 'fornyelse' });
    expect([d.bio, d.sources]).toEqual(['Tekst', null]);
    k.loes(KILDE);
    expect(await d.kilderSenere).toEqual({ sources: KILDE, kilderFejl: false });
    expect(cache.slaaOp('7', ['7'], true, true, K)?.sources).toBe(KILDE);
    expect(hent).toHaveBeenCalledTimes(vej === 'fornyelse' ? 2 : 1);

    cache.ryd();
    hentKilder.mockRejectedValueOnce(new Error('opdigtet'));
    vi.spyOn(console, 'warn').mockImplementationOnce(() => {});
    cache.forhaandsHent('7', ['7'], true);
    const e = await cache.hent('7', ['7'], true, K, true);
    expect([e.bio, e.sources, await e.kilderSenere]).toEqual(['Tekst', null, { sources: null, kilderFejl: true }]);
  });

  it('lander de efter log ud, gemmes de ikke', async () => {
    const { cache, hent } = opsaet();
    const x = delt();
    hent.mockResolvedValueOnce(x.d as never);
    await cache.hent('7', ['7'], true, K, false);
    cache.ryd();
    x.navne.loes(NAVNE); x.kilder.loes({ sources: KILDE, kilderFejl: false });
    await roe();
    expect(cache.slaaOp('7', ['7'], true, false, K)).toBeNull();
    // Heller ikke kilderne alene: den næste læsers hentning tager sine egne med.
    expect((await cache.hent('7', ['7'], true, K, false)).sources).toEqual([]);
    expect(hent.mock.calls[1][2]).toBe(true);
  });
});

describe('beholdViste: en ny hentning af samme person fjerner ikke det viste, mens dens egne dele er på vej eller fejlede', () => {
  const VIST = detalje({ offices: [{ label: 'A', period: '', rolle: null }], sources: KILDE, media: [{ id: '1' }] as never });
  it('dele på vej og fejlede dele beholdes; landede dele vinder, også tomme', () => {
    const paaVej: SideDetalje = { ...detalje({ bio: 'Ny' }), offices: null, estates: null, sources: null, media: null, navneFejl: true };
    expect(beholdViste(paaVej, VIST)).toMatchObject({ bio: 'Ny', offices: VIST.offices, estates: [], sources: KILDE, media: VIST.media, navneFejl: false });
    expect(beholdViste({ ...detalje(), media: [], mediaFejl: true }, VIST)).toMatchObject({ media: VIST.media, mediaFejl: false });
    expect(beholdViste(detalje(), VIST)).toMatchObject({ offices: [], sources: [], media: [] });
    expect(beholdViste(paaVej, null)).toBe(paaVej);
  });
  it('fejler kildeopslaget (#552), beholdes de viste fakta med redaktionens mærker', () => {
    const fakta = (titel: string, fejlet?: true) => ({ faktaInput: { rows: [{ vaerdi_tekst: titel }], ...(fejlet ? { kildeopslagFejlet: fejlet } : {}) }, facts: [{ factId: titel }] }) as never;
    const god = detalje(fakta('vist')), fejlet = detalje(fakta('ny', true));
    expect(beholdViste(fejlet, god)).toMatchObject({ faktaInput: god.faktaInput, facts: god.facts });
    expect(beholdViste(fejlet, god).faktaInput).toBe(god.faktaInput);
    expect(beholdViste(detalje(fakta('ny')), god)).toMatchObject(fakta('ny'));
    // intet godt at beholde: det nye svar vises
    expect(beholdViste(fejlet, detalje(fakta('gammel', true))).faktaInput).toBe(fejlet.faktaInput);
    expect(beholdViste(fejlet, detalje({ faktaInput: null })).faktaInput).toBe(fejlet.faktaInput);
  });
});
