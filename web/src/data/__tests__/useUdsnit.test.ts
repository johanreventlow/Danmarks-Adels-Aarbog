// @vitest-environment jsdom
// Hvornår et udsnit hentes, genbruges og glemmes (#622 punkt 1b, trin 2). Kun opdigtede data.
import { act, renderHook } from '@testing-library/react';
import { beforeEach, expect, test, vi } from 'vitest';

const { hent } = vi.hoisted(() => ({ hent: vi.fn() }));
vi.mock('../udsnit', () => ({ hentUdsnit: hent }));
vi.mock('../useKreds', () => ({ LANGSOMT_MS: 10_000 }));
import { useUdsnit } from '../useUdsnit';

type Valg = Parameters<typeof useUdsnit>[0];
const svar = (id: string, mere = {}) => ({ udsnit: { navn: id, loadGeo: () => {}, ...mere } });
const brug = (valg: Partial<Valg> = {}) => {
  const start: Valg = { slaegtId: '1', venter: false, harModel: false, synlige: '1,2', ...valg };
  const r = renderHook((v: Valg) => useUdsnit(v), { initialProps: start });
  return { nu: () => r.result.current, navn: () => (r.result.current.udsnit as unknown as { navn: string } | null)?.navn ?? null, skift: (v: Partial<Valg>) => r.rerender({ ...start, ...v }) };
};
const rigtigTid = setTimeout; // koden hentes for sig, så et svar lander først efter et par omgange, også med falske ure
const lidt = () => new Promise((r) => { rigtigTid(r, 5); });
const land = () => act(lidt);
const udskudt = () => { let ja!: (v: unknown) => void, nej!: (e: unknown) => void; const p = new Promise((a, b) => { ja = a; nej = b; }); return { p, loes: (v: unknown) => act(async () => { ja(v); await lidt(); }), afvis: () => act(async () => { nej(new Error('x')); await lidt(); }) }; };
const kald = () => hent.mock.calls.map(([n]) => (n as { slaegtId: string }).slaegtId);
beforeEach(() => { hent.mockReset().mockImplementation(async ({ slaegtId }: { slaegtId: string }) => svar(slaegtId)); vi.spyOn(console, 'warn').mockImplementation(() => {}); });

test('uden slægt hentes intet: venter, mens rollen er ukendt, ellers hele registret', async () => {
  const { nu, skift } = brug({ slaegtId: null, venter: true });
  expect(nu().tilstand).toBe('venter');
  skift({ slaegtId: null, venter: false });
  expect(nu().tilstand).toBe('fuld');
  expect(hent).not.toHaveBeenCalled();
});
test('samme slægt igen hentes ikke, og den gamle står aldrig under den nyes navn', async () => {
  const { nu, navn, skift } = brug();
  await land();
  expect([nu().tilstand, navn()]).toEqual(['udsnit', '1']);
  skift({ slaegtId: '2' });
  expect([nu().tilstand, navn()]).toEqual(['henter', null]);
  await land();
  skift({ slaegtId: '1' });
  expect([nu().tilstand, navn()]).toEqual(['udsnit', '1']);
  expect(kald()).toEqual(['1', '2']);
});
test('den femte slægt skubber den ældste ud, og en ændret slægtsliste kasserer dem alle', async () => {
  const { skift } = brug();
  await land();
  for (const slaegtId of ['2', '3', '4', '5', '2', '1']) { skift({ slaegtId }); await land(); }
  expect(kald()).toEqual(['1', '2', '3', '4', '5', '1']);
  skift({ slaegtId: '1', synlige: '1,2,3' }); await land();
  expect(kald()).toHaveLength(7);
});
test('to hurtige skift: kun den sidste slægts svar vises', async () => {
  const a = udskudt(), b = udskudt();
  hent.mockReturnValueOnce(a.p).mockReturnValueOnce(b.p);
  const { nu, navn, skift } = brug();
  await land(); // begge må ikke hentes i samme øjeblik: så svarer vitests attrap kun den ene
  skift({ slaegtId: '2' });
  await land();
  await a.loes(svar('1'));
  expect([nu().tilstand, navn()]).toEqual(['henter', null]);
  await b.loes(svar('2'));
  expect(navn()).toBe('2');
});
test('glem: svaret på vej kasseres, de gemte er væk, og der hentes igen', async () => {
  const a = udskudt();
  hent.mockReturnValueOnce(a.p);
  const { nu, navn } = brug();
  await land();
  act(() => nu().glem());
  await land();
  await a.loes(svar('den forrige læsers'));
  expect(navn()).toBe('1');
  expect(hent).toHaveBeenCalledTimes(2);
});
test('fejl: »Prøv igen« henter igen; slægten findes ikke; databasen kan ikke', async () => {
  hent.mockRejectedValueOnce(new Error('travl'));
  const { nu, skift } = brug();
  await land();
  expect(nu().tilstand).toBe('fejl');
  act(() => nu().proevIgen()); await land();
  expect(nu().tilstand).toBe('udsnit');
  hent.mockResolvedValueOnce({ findesIkke: true }); skift({ slaegtId: '2' }); await land();
  expect(nu().tilstand).toBe('findesIkke');
  hent.mockResolvedValueOnce({ brugFuld: true }); skift({ slaegtId: '3' }); await land();
  expect(nu().tilstand).toBe('fuld');
});
test('langsomt svar: »Prøv igen« starter et mere, og en fejl i det ene venter på det andet', async () => {
  vi.useFakeTimers();
  try {
    const a = udskudt(), b = udskudt();
    hent.mockReturnValueOnce(a.p).mockReturnValueOnce(b.p);
    const { nu, navn } = brug();
    await act(async () => { await vi.advanceTimersByTimeAsync(10_000); });
    expect(nu().langsomt).toBe(true);
    act(() => nu().proevIgen());
    await a.afvis();
    expect(nu().tilstand).toBe('henter');
    await b.loes(svar('1'));
    expect([navn(), nu().langsomt]).toEqual(['1', false]);
  } finally { vi.useRealTimers(); }
});
test('slægtslisten trækker ud: det siges, og beskeden går væk, når den lander', async () => {
  vi.useFakeTimers();
  try {
    const { nu, skift } = brug({ slaegtId: null, venter: true });
    await act(async () => { await vi.advanceTimersByTimeAsync(10_000); });
    expect(nu().langsomt).toBe(true);
    skift({ slaegtId: '1', venter: false });
    await act(async () => { await vi.advanceTimersByTimeAsync(0); });
    expect([nu().tilstand, nu().langsomt]).toEqual(['udsnit', false]);
  } finally { vi.useRealTimers(); }
});
test('ufuldstændigt: vises, gemmes ikke, og kun et helt svar afløser det', async () => {
  hent.mockResolvedValueOnce(svar('halv', { ufuldstaendig: true }));
  const { nu, navn, skift } = brug();
  await land();
  hent.mockResolvedValueOnce(svar('stadig halv', { ufuldstaendig: true }));
  act(() => nu().hentIgen()); await land(); await land();
  expect([navn(), nu().henterIgen]).toEqual(['halv', false]);
  act(() => nu().hentIgen()); await land(); await land();
  expect(navn()).toBe('1');
  skift({ slaegtId: '2' }); await land(); skift({ slaegtId: '1' });
  expect(navn()).toBe('1');
  expect(hent).toHaveBeenCalledTimes(4);
});
test('stederne lægges på det udsnit, de blev hentet for, også når læseren er gået videre', async () => {
  const { nu, skift } = brug();
  await land();
  const { loadGeo } = nu().udsnit!;
  skift({ slaegtId: '2' }); await land();
  act(() => nu().saetGeo(loadGeo, { points: ['x'] } as never));
  expect(nu().udsnit!.geo).toBeUndefined();
  skift({ slaegtId: '1' });
  expect(nu().udsnit!.geo).toEqual({ points: ['x'] });
});
test('et loginforsøg: det viste står, intet nyt hentes, og en anden slægt vises ikke', async () => {
  const { nu, navn, skift } = brug();
  await land();
  skift({ venter: true });
  expect([nu().tilstand, navn()]).toEqual(['udsnit', '1']);
  skift({ venter: true, slaegtId: '2' }); await land();
  expect([nu().tilstand, navn()]).toEqual(['venter', null]);
  skift({ slaegtId: '2' }); await land();
  expect([navn(), kald()]).toEqual(['2', ['1', '2']]);
});
test('hele registret lander: det viste udsnit står, til læseren går videre; er udsnittet på vej, bruges registret', async () => {
  const { nu, navn, skift } = brug();
  await land();
  skift({ harModel: true });
  expect([nu().tilstand, navn()]).toEqual(['udsnit', '1']);
  skift({ harModel: true, slaegtId: '2' }); await land();
  expect([nu().tilstand, navn()]).toEqual(['fuld', null]);
  skift({ harModel: true, slaegtId: '1' });
  expect([nu().tilstand, kald()]).toEqual(['fuld', ['1']]);
});
test('glem rydder også et udsnit, der står under et login', async () => {
  const { nu, navn, skift } = brug();
  await land();
  skift({ venter: true });
  act(() => nu().glem());
  expect([nu().tilstand, navn()]).toEqual(['venter', null]);
});
test('kodefilen kan ikke hentes: siden skal genindlæses; en fejl fra databasen kan prøves igen', async () => {
  hent.mockRejectedValueOnce(new Error('travl'));
  const a = brug(); await land();
  expect([a.nu().tilstand, a.nu().genindlaes]).toEqual(['fejl', false]);
  vi.resetModules();
  vi.doMock('../udsnit', () => { throw new Error('filen er væk'); });
  try {
    const { useUdsnit: frisk } = await import('../useUdsnit');
    const r = renderHook(() => frisk({ slaegtId: '1', venter: false, harModel: false, synlige: '1' }));
    await land(); await land();
    expect([r.result.current.tilstand, r.result.current.genindlaes]).toEqual(['fejl', true]);
  } finally { vi.doMock('../udsnit', () => ({ hentUdsnit: hent })); vi.resetModules(); }
});
test('et gemt udsnit findes ikke frem, mens der ventes på rollen', async () => {
  const { nu, skift } = brug();
  await land();
  skift({ slaegtId: null, venter: true }); skift({ venter: true });
  expect(nu().tilstand).toBe('venter');
});
test('»Prøv igen« svarer, efter at siden er gået over til hele registret: den skifter ikke tilbage', async () => {
  const sent = udskudt();
  hent.mockResolvedValueOnce(svar('halv', { ufuldstaendig: true })).mockReturnValueOnce(sent.p);
  const { nu, skift } = brug();
  await land();
  act(() => nu().hentIgen()); await land();
  skift({ slaegtId: null, harModel: true }); skift({ harModel: true });
  await sent.loes(svar('1'));
  expect(nu().tilstand).toBe('fuld');
});
