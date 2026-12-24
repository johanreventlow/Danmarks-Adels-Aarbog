// @vitest-environment jsdom
// Hvornår personsiden bruger kredsen (#622 trin 4): én test pr. linje i planens tabel, så langt den kan afgøres uden siden selv. Resten står i
// Folgesvend.kreds.test.tsx. Kun opdigtede data.
import { act, renderHook } from '@testing-library/react';
import { StrictMode } from 'react';
import { afterEach, beforeEach, describe, expect, test, vi } from 'vitest';
import { kredsSvar, personRaekke, raekker } from '../../test/kredsSvar';

const mocks = vi.hoisted(() => ({ rpc: vi.fn() }));
vi.mock('../../supabase', () => ({ supabase: { rpc: mocks.rpc, auth: { onAuthStateChange: () => ({ data: { subscription: { unsubscribe: () => {} } } }) } } }));
// Startfilens tidlige svar; standard: der er intet. Selve hentningen prøves i tidligKreds.test.ts.
const { tag, kasser } = vi.hoisted(() => ({ tag: vi.fn(), kasser: vi.fn() }));
vi.mock('../tidligKreds', () => ({ tag, kasser, harKreds: () => false, tagVersion: () => null }));

import { LEVETID_MS } from '../personDetaljeCache';
import { LANGSOMT_MS, useKreds } from '../useKreds';

// 1 og 2 er gift og har barnet 3; 11 er en post for 1; 9 er uden for familien.
const ALT = raekker({
  personer: ['1', '2', '3', '9', '11'].map((id) => personRaekke({ id })),
  familiemedlemmer: [['1', 'partner'], ['2', 'partner'], ['3', 'barn']].map(([person_id, rolle]) => ({ family_id: '50', person_id, rolle, ordinal: 1, konfidens: 'sikker' })),
  samme_som: [{ alias: '11', canonical: '1' }],
});
const svarFor = (id: string) => ({ data: kredsSvar(ALT, id), error: null });
type Valg = Parameters<typeof useKreds>[0];
const GAEST: Valg = { id: '1', klar: true, redaktoer: false, bruger: null, harModel: false };
const brug = (valg: Partial<Valg> = {}) => {
  const r = renderHook((v: Valg) => useKreds(v), { initialProps: { ...GAEST, ...valg } });
  return { ...r, nu: () => r.result.current, skift: (v: Partial<Valg>) => { r.rerender({ ...GAEST, ...v }); } };
};
const land = () => act(async () => { await Promise.resolve(); });
function udskudt() {
  let loes!: (v: unknown) => void;
  return { p: new Promise((r) => { loes = r; }), loes: (v: unknown) => act(async () => { loes(v); }) };
}
const kald = () => mocks.rpc.mock.calls.map(([, a]) => (a as { p_person_id: string }).p_person_id);

let warn: ReturnType<typeof vi.spyOn>;
beforeEach(() => {
  vi.clearAllMocks();
  mocks.rpc.mockImplementation(async (_fn: string, a: { p_person_id: string }) => svarFor(a.p_person_id));
  tag.mockReturnValue(null);
  warn = vi.spyOn(console, 'warn').mockImplementation(() => {});
});

describe('hvem får kredsen', () => {
  test('gæst eller medlem: kredsen', async () => {
    const { nu } = brug();
    expect(nu().tilstand).toBe('henter');
    await land();
    expect(nu().tilstand).toBe('kreds');
    expect(nu().kreds!.fokusId).toBe('1');
    expect(Object.keys(nu().kreds!.byId).sort()).toEqual(['1', '2', '3']);
    expect(warn).not.toHaveBeenCalled();
  });

  test('en gemt session: intet kald, før rollen er kendt; så ét', async () => {
    const { nu, skift } = brug({ klar: false });
    await land();
    expect(nu().tilstand).toBe('venter');
    expect(kald()).toEqual([]);
    skift({ klar: true });
    await land();
    expect(nu().tilstand).toBe('kreds');
    expect(kald()).toEqual(['1']);
  });

  test('redaktør: fuld model, og kredsen spørges aldrig', async () => {
    const { nu, skift } = brug({ klar: false });
    skift({ klar: true, redaktoer: true });
    await land();
    skift({ id: '3', redaktoer: true });
    await land();
    expect(nu().tilstand).toBe('fuld');
    expect(kald()).toEqual([]);
  });

  test('uden for personsiden: fuld model, intet kald', async () => {
    const { nu } = brug({ id: null });
    await land();
    expect(nu().tilstand).toBe('fuld');
    expect(kald()).toEqual([]);
  });
});

describe('svaret', () => {
  test('null: personen findes ikke, og den fulde model bruges ikke', async () => {
    const { nu } = brug({ id: '404' });
    await land();
    expect(nu().tilstand).toBe('findesIkke');
  });

  test.each([
    ['ukendt funktion', { data: null, error: { code: 'PGRST202', message: 'findes ikke' } }],
    ['ukendt version', { data: { ...kredsSvar(ALT, '1')!, version: 2 }, error: null }],
    ['over et loft', { data: null, error: { code: '22023', message: 'PERSON_KREDS_STOR' } }],
    ['anden fejl', { data: null, error: { message: 'net' } }],
    // 1 og 3 er forælder og barn og kan derfor ikke være samme person.
    ['afvist gruppe', { data: { ...kredsSvar(ALT, '1')!, samme_som: [{ alias: '3', canonical: '1' }] }, error: null }],
  ])('%s: fuld model, og ingen kreds vises', async (_navn, svar) => {
    mocks.rpc.mockResolvedValue(svar);
    const { nu } = brug();
    await land();
    expect(nu().tilstand).toBe('fuld');
    expect(nu().kreds).toBeNull();
    expect(kald()).toEqual(['1']);
  });

  test('langsom: siges efter LANGSOMT_MS; »Prøv igen« spørger om kredsen igen, og første svar vinder', async () => {
    vi.useFakeTimers();
    try {
      const foerste = udskudt(), andet = udskudt();
      mocks.rpc.mockReturnValueOnce(foerste.p).mockReturnValueOnce(andet.p);
      const { nu } = brug();
      act(() => { vi.advanceTimersByTime(LANGSOMT_MS - 1); });
      expect(nu().langsomt).toBe(false);
      act(() => { vi.advanceTimersByTime(1); });
      expect(nu().langsomt).toBe(true);
      act(() => nu().proevIgen());
      expect(kald()).toEqual(['1', '1']);
      expect(nu().langsomt).toBe(false);
      await foerste.loes(svarFor('1'));
      const vist = nu().kreds;
      expect(vist).not.toBeNull();
      await andet.loes({ data: null, error: { message: 'net' } });
      expect(nu().kreds).toBe(vist);
      act(() => { vi.advanceTimersByTime(3 * LANGSOMT_MS); });
      expect(nu().langsomt).toBe(false);
    } finally { vi.useRealTimers(); }
  });
});

describe('ventetiden på rollen', () => {
  beforeEach(() => { vi.useFakeTimers(); });
  afterEach(() => { vi.useRealTimers(); });
  const gaa = (ms: number) => act(async () => { await vi.advanceTimersByTimeAsync(ms); });

  test('uret løber også, før rollen er kendt, og begynder forfra ved ny person og ved glem()', async () => {
    const { nu, skift } = brug({ klar: false });
    await gaa(LANGSOMT_MS - 1);
    expect(nu().langsomt).toBe(false);
    skift({ klar: false, id: '9' });
    await gaa(LANGSOMT_MS - 1);
    expect(nu().langsomt).toBe(false);
    await gaa(1);
    expect(nu().langsomt).toBe(true);
    act(() => nu().glem());
    expect(nu().langsomt).toBe(false);
    await gaa(LANGSOMT_MS);
    expect(nu().langsomt).toBe(true);
    expect(kald()).toEqual([]);
  });

  test('rollen kommer: kredsens hentning får sin egen ventetid', async () => {
    const { nu, skift } = brug({ klar: false });
    await gaa(LANGSOMT_MS);
    mocks.rpc.mockReturnValueOnce(new Promise(() => {}));
    skift({ klar: true });
    expect(nu().langsomt).toBe(false);
    await gaa(LANGSOMT_MS - 1);
    expect(nu().langsomt).toBe(false);
    await gaa(1);
    expect(nu().langsomt).toBe(true);
  });

  test('en vist kreds, redaktøren og sider uden kreds har intet ur', async () => {
    const { nu, skift } = brug();
    await land();
    skift({ klar: false }); // eget logout er i gang; kredsen bliver stående
    await gaa(2 * LANGSOMT_MS);
    expect([nu().tilstand, nu().langsomt]).toEqual(['kreds', false]);
    skift({ klar: false, id: null });
    await gaa(2 * LANGSOMT_MS);
    expect(nu().langsomt).toBe(false);
    skift({ id: '9', redaktoer: true });
    await gaa(2 * LANGSOMT_MS);
    expect([nu().tilstand, nu().langsomt]).toEqual(['fuld', false]);
  });
});

describe('skift af person', () => {
  test('hurtigt videre: det sene svar for den forrige vises aldrig', async () => {
    const a = udskudt(), b = udskudt();
    mocks.rpc.mockReturnValueOnce(a.p).mockReturnValueOnce(b.p);
    const { nu, skift } = brug();
    skift({ id: '9' });
    await a.loes(svarFor('1'));
    expect(nu().tilstand).toBe('henter');
    await b.loes(svarFor('9'));
    expect(nu().kreds!.fokusId).toBe('9');
  });

  test('uden for den viste kreds: »henter«, aldrig »findes ikke« på den forrige persons svar', async () => {
    const { nu, skift } = brug();
    await land();
    skift({ id: '9' });
    expect(nu().tilstand).toBe('henter');
    await land();
    expect(nu().tilstand).toBe('kreds');
  });

  test('tilbage: den gemte kreds vises i samme render, uden kald', async () => {
    const { nu, skift } = brug();
    await land();
    const foerste = nu().kreds;
    skift({ id: '9' });
    await land();
    skift({ id: '1' });
    expect(nu().kreds).toBe(foerste);
    await land();
    expect(kald()).toEqual(['1', '9']);
  });

  test('en gemt kreds er højst 5 minutter gammel', async () => {
    vi.useFakeTimers({ toFake: ['Date'] });
    try {
      const { skift } = brug();
      await land();
      skift({ id: '9' });
      await land();
      vi.setSystemTime(Date.now() + 5 * 60_000 + 1);
      skift({ id: '1' });
      await land();
      expect(kald()).toEqual(['1', '9', '1']);
    } finally { vi.useRealTimers(); }
  });

  test('højst 30 kredse er gemt: den ældste glemmes', async () => {
    const mange = raekker({ personer: Array.from({ length: 31 }, (_, i) => personRaekke({ id: String(100 + i) })) });
    mocks.rpc.mockImplementation(async (_fn: string, a: { p_person_id: string }) => ({ data: kredsSvar(mange, a.p_person_id), error: null }));
    const { skift } = brug({ id: '100' });
    await land();
    for (let i = 1; i < 31; i++) { skift({ id: String(100 + i) }); await land(); }
    skift({ id: '101' });
    await land();
    expect(kald()).toHaveLength(31);
    skift({ id: '100' });
    await land();
    expect(kald()).toHaveLength(32);
  });

  test('et delt link til en kopi: ét kald, også når adressen rettes, og senere for begge poster', async () => {
    const { nu, skift } = brug({ id: '11' });
    await land();
    expect(nu().kreds!.fokusId).toBe('1');
    const vist = nu().kreds;
    skift({ id: '1' });
    expect(nu().kreds).toBe(vist);
    skift({ id: null });
    skift({ id: '11' });
    expect(nu().kreds).toBe(vist);
    await land();
    expect(kald()).toEqual(['11']);
  });
});

describe('den fulde model', () => {
  test('er landet først: intet kald', async () => {
    const { nu } = brug({ harModel: true });
    await land();
    expect(nu().tilstand).toBe('fuld');
    expect(kald()).toEqual([]);
  });

  test('lander, mens kredsen er på vej: kredsens svar kasseres', async () => {
    const a = udskudt();
    mocks.rpc.mockReturnValueOnce(a.p);
    const { nu, skift } = brug();
    skift({ harModel: true });
    expect(nu().tilstand).toBe('fuld');
    await a.loes(svarFor('1'));
    expect(nu().tilstand).toBe('fuld');
  });

  test('lander, mens en kreds vises: kredsen bliver, til læseren går videre; så den fulde model, også tilbage', async () => {
    const { nu, skift } = brug();
    await land();
    skift({ harModel: true });
    expect(nu().tilstand).toBe('kreds');
    skift({ harModel: true, id: '3' });
    expect(nu().tilstand).toBe('fuld');
    skift({ harModel: true, id: '1' });
    expect(nu().tilstand).toBe('fuld');
    expect(kald()).toEqual(['1']);
  });
});

describe('glem', () => {
  test('den viste, de gemte og det, der er på vej, glemmes; siden spørger igen', async () => {
    const { nu, skift } = brug();
    await land();
    skift({ id: '9' });
    await land();
    const nyt = udskudt();
    mocks.rpc.mockReturnValueOnce(nyt.p);
    act(() => nu().glem());
    expect(nu().tilstand).toBe('henter');
    expect(nu().kreds).toBeNull();
    await nyt.loes(svarFor('9'));
    expect(nu().tilstand).toBe('kreds');
    skift({ id: '1' });
    await land();
    expect(kald()).toEqual(['1', '9', '9', '1']); // heller ikke den gemte for 1
  });

  test('et svar fra før glem() vises ikke og gemmes ikke, selv om det lander sidst', async () => {
    const gammelt = udskudt(), nyt = udskudt();
    mocks.rpc.mockReturnValueOnce(gammelt.p).mockReturnValueOnce(nyt.p);
    const { nu } = brug();
    act(() => nu().glem());
    expect(kald()).toEqual(['1', '1']);
    await gammelt.loes(svarFor('1'));
    expect(nu().tilstand).toBe('henter');
    await nyt.loes({ data: null, error: null });
    expect(nu().tilstand).toBe('findesIkke');
  });

  test('spærret (login i gang): den viste kreds bliver stående, men intet nyt hentes, og et svar på vej kasseres', async () => {
    const { nu, skift } = brug();
    await land();
    skift({ klar: false });
    expect(nu().tilstand).toBe('kreds');
    skift({ klar: false, id: '9' });
    expect(nu().tilstand).toBe('venter');
    await land();
    expect(kald()).toEqual(['1']);
    const b = udskudt();
    mocks.rpc.mockReturnValueOnce(b.p);
    skift({ id: '9' });
    skift({ klar: false, id: '9' });
    await b.loes(svarFor('9'));
    expect(nu().tilstand).toBe('venter');
  });
});

describe('kortets steder', () => {
  test('gemmes på netop den kreds, de blev hentet for, også når læseren er gået videre', async () => {
    const { nu, skift } = brug();
    await land();
    const { loadGeo } = nu().kreds!;
    skift({ id: '9' });
    await land();
    const geo = { ...nu().kreds!.geo!, points: [{ id: 'p' }] } as never;
    act(() => nu().saetGeo(loadGeo, geo));
    expect(nu().kreds!.geo).not.toBe(geo);
    skift({ id: '1' });
    expect(nu().kreds!.geo).toBe(geo);
    act(() => nu().saetGeo(loadGeo, { ...(geo as object) } as never));
    expect(nu().kreds!.geo).not.toBe(geo);
  });
});

describe('klik videre: rammen fra den viste kreds', () => {
  test('navn og årstal straks, men ingen familie: kredsen kender kun sin egen persons', async () => {
    const { nu, skift } = brug();
    await land();
    const viste = nu().kreds!;
    expect(viste.indexes.parentsByChild['3']).toEqual(['1', '2']);
    const b = udskudt();
    mocks.rpc.mockReturnValueOnce(b.p);
    skift({ id: '3' });
    expect([nu().tilstand, nu().kreds, nu().ramme!.fokusId]).toEqual(['henter', null, '3']);
    expect(nu().ramme!.byId).toEqual({ 3: viste.byId['3'] });
    expect([nu().ramme!.indexes.parentsByChild, nu().ramme!.indexes.spousesBy, nu().ramme!.indexes.childIdx]).toEqual([{}, {}, {}]);
    await b.loes(svarFor('3'));
    expect([nu().tilstand, nu().ramme]).toEqual(['kreds', null]);
  });

  test('et link til en kopi af en i kredsen: rammen har personens rigtige id', async () => {
    const { nu, skift } = brug({ id: '3' });
    await land();
    mocks.rpc.mockReturnValueOnce(new Promise(() => {}));
    skift({ id: '11' });
    expect(nu().ramme!.fokusId).toBe('1');
  });

  test('en person uden for kredsen, eller et første besøg: ingen ramme', async () => {
    const { nu, skift } = brug();
    expect(nu().ramme).toBeNull();
    await land();
    mocks.rpc.mockReturnValue(new Promise(() => {}));
    skift({ id: '9' });
    expect([nu().tilstand, nu().ramme]).toEqual(['henter', null]);
    skift({ id: '2' }); // hurtigt videre: den sidst viste kreds gælder stadig
    expect(nu().ramme!.fokusId).toBe('2');
  });

  test('rammen glemmes ved et sessionsskift, og når personsiden forlades', async () => {
    const { nu, skift } = brug();
    await land();
    mocks.rpc.mockReturnValue(new Promise(() => {}));
    skift({ id: '3' });
    expect(nu().ramme).not.toBeNull();
    act(() => { nu().glem(); });
    expect(nu().ramme).toBeNull();
  });

  test('efter en anden side: ingen ramme', async () => {
    const { nu, skift } = brug();
    await land();
    mocks.rpc.mockReturnValue(new Promise(() => {}));
    skift({ id: null });
    skift({ id: '3' });
    expect([nu().tilstand, nu().ramme]).toEqual(['henter', null]);
  });

  test('mens et login er i gang, vises ingen ramme', async () => {
    const { nu, skift } = brug();
    await land();
    skift({ id: '3', klar: false });
    expect([nu().tilstand, nu().ramme]).toEqual(['venter', null]);
  });
});

describe('det tidlige svar fra startfilen (#622 trin 4, opgave 11)', () => {
  let tidlig: ReturnType<typeof udskudt>;
  beforeEach(() => { tidlig = udskudt(); tag.mockImplementation((id: string, bruger: string | null) => (id === '1' && bruger === null ? tidlig.p : null)); kasser.mockImplementation(() => { tag.mockReset().mockReturnValue(null); }); });
  const omdoebt = () => ({ data: kredsSvar(raekker({ personer: [personRaekke({ id: '1', visning_navn: 'Tidlig' })] }), '1'), error: null });

  test('en gæst får det, og databasen spørges ikke', async () => {
    const { nu } = brug({ bruger: null });
    await land();
    expect([nu().tilstand, kald()]).toEqual(['henter', []]);
    await tidlig.loes(omdoebt());
    expect(nu().kreds!.byId['1'].name).toBe('Tidlig');
    expect(kald()).toEqual([]);
  });

  test('intet tidligt svar: der spørges selv', async () => {
    const { nu } = brug({ bruger: null });
    await tidlig.loes(null);
    await land();
    expect([nu().tilstand, kald()]).toEqual(['kreds', ['1']]);
  });

  test('en bruger: det kasseres, og der spørges med brugerens eget login', async () => {
    const { nu } = brug({ bruger: 'u1' });
    await tidlig.loes(omdoebt());
    await land();
    expect(nu().kreds!.byId['1'].name).not.toBe('Tidlig');
    expect(kald()).toEqual(['1']);
    expect(tag.mock.calls).toEqual([['1', 'u1']]);
  });

  test('rollen er ikke kendt: det tages ikke endnu, og siden viser intet af det', async () => {
    const { nu, skift } = brug({ bruger: 'u1', klar: false });
    await tidlig.loes(omdoebt());
    expect([nu().tilstand, tag.mock.calls]).toEqual(['venter', []]);
    expect(kasser).not.toHaveBeenCalled();
    skift({ bruger: null });
    await land();
    expect(nu().kreds!.byId['1'].name).toBe('Tidlig');
  });

  test('medlemmets eget svar ligger klar, før rollen er kendt: det bruges, så snart hun er det, uden kald', async () => {
    tag.mockImplementation((id: string, bruger: string | null) => (id === '1' && bruger === 'u1' ? tidlig.p : null));
    await tidlig.loes(omdoebt());
    const { nu, skift } = brug({ klar: false });
    await land();
    expect([nu().tilstand, tag.mock.calls]).toEqual(['venter', []]);
    skift({ bruger: 'u1' });
    await land();
    expect([nu().kreds!.byId['1'].name, kald()]).toEqual(['Tidlig', []]);
  });

  test.each<[string, Partial<Valg>]>([['redaktøren', { redaktoer: true, bruger: 'u2' }], ['en side uden person', { id: null }]])('%s: et tidligt svar tages ikke og kasseres', async (_navn, valg) => {
    brug(valg);
    await land();
    expect([tag.mock.calls, kald()]).toEqual([[], []]);
    expect(kasser).toHaveBeenCalled();
  });

  test('glem(), mens det er på vej: det kasseres, når det lander', async () => {
    const { nu } = brug({ bruger: null });
    await land();
    act(() => nu().glem());
    expect(kasser).toHaveBeenCalled();
    await tidlig.loes(omdoebt());
    await land();
    expect(nu().kreds!.byId['1'].name).not.toBe('Tidlig');
    expect(kald()).toEqual(['1']);
  });

  test('»Prøv igen« spørger databasen, og det tidlige svar bruges ikke anden gang', async () => {
    const { nu, skift } = brug({ bruger: null });
    await land();
    await act(async () => { nu().proevIgen(); });
    await land();
    expect([nu().tilstand, kald()]).toEqual(['kreds', ['1']]);
    skift({ bruger: null, id: '9' });
    await land();
    expect(kald()).toEqual(['1', '9']);
  });

  test('tilbage til samme person, efter den gemte kreds er for gammel: der spørges på ny, ikke det brugte svar', async () => {
    const { nu, skift } = brug({ bruger: null });
    await tidlig.loes(omdoebt());
    skift({ bruger: null, id: null });
    const om = Date.now() + LEVETID_MS + 1;
    const ur = vi.spyOn(Date, 'now').mockReturnValue(om);
    skift({ bruger: null });
    await land();
    ur.mockRestore();
    expect(nu().kreds!.byId['1'].name).not.toBe('Tidlig');
    expect(kald()).toEqual(['1']);
  });

  test('StrictMode (som i appen under udvikling): effekten kører to gange, men det tidlige svar bruges', async () => {
    tag.mockReturnValueOnce(tidlig.p).mockReturnValue(null);
    const r = renderHook((v: Valg) => useKreds(v), { initialProps: { ...GAEST, bruger: null }, wrapper: StrictMode });
    await tidlig.loes(omdoebt());
    expect(r.result.current.kreds!.byId['1'].name).toBe('Tidlig');
    expect(kald()).toEqual([]);
  });

  test('et tidligt svar tolkes som ethvert andet: ukendt person og ukendt version', async () => {
    const { nu } = brug({ bruger: null });
    await tidlig.loes({ data: null, error: null });
    expect(nu().tilstand).toBe('findesIkke');

    tidlig = udskudt();
    const b = brug({ bruger: null });
    await tidlig.loes({ data: { version: 99 }, error: null });
    expect([b.nu().tilstand, kald()]).toEqual(['fuld', []]);
  });
});
