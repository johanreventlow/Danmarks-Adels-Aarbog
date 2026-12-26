// @vitest-environment jsdom
// Slægtslisten: ét kald, fejl som tilstand, og forfra ved login og logout. Opdigtede slægter.
import { act, renderHook, waitFor } from '@testing-library/react';
import { beforeEach, describe, expect, it, vi } from 'vitest';

type Lytter = (event: string, session: { user: { id: string } } | null) => void;
const mock = vi.hoisted(() => ({ svar: (): Promise<unknown> => Promise.resolve({ data: [], error: null }), kald: 0, auth: null as unknown }));
vi.mock('../../supabase', () => {
  const q: Record<string, unknown> = {};
  for (const m of ['select', 'order', 'range']) q[m] = () => q;
  q.then = (ja: (v: unknown) => unknown, nej: (e: unknown) => unknown) => { mock.kald++; return mock.svar().then(ja, nej); };
  return { supabase: { from: () => q, auth: { onAuthStateChange: (l: unknown) => { mock.auth = l; return { data: { subscription: { unsubscribe() {} } } }; } } } };
});

const R = { id: 1, slug: 'reventlow', navn: 'Reventlow', sorteringsnavn: null, status: 'active' };
const ASK = { id: 2, slug: 'ask', navn: 'Ask', sorteringsnavn: null, status: 'historical' };
const BIRK = { id: 3, slug: 'birk', navn: 'Birk', sorteringsnavn: null, status: 'inactive' };
const ANDEN = { id: 4, slug: 'elm', navn: 'Elm', sorteringsnavn: null, status: 'afventer' };
const giver = (...data: object[]) => () => Promise.resolve({ data, error: null });
const auth: Lytter = (e, s) => act(() => (mock.auth as Lytter)(e, s));

let useSlaegtsliste: typeof import('../useSlaegter').useSlaegtsliste;
let offentligeSlaegter: typeof import('../slaegtLager').offentligeSlaegter;
beforeEach(async () => {
  vi.resetModules();
  vi.spyOn(console, 'warn').mockImplementation(() => {});
  mock.kald = 0;
  mock.svar = giver(R, ASK, BIRK, ANDEN);
  ({ useSlaegtsliste } = await import('../useSlaegter'));
  ({ offentligeSlaegter } = await import('../slaegtLager'));
});
const vis = (aktiv = true, redaktoer = false) => renderHook((p: { aktiv: boolean; redaktoer: boolean }) => useSlaegtsliste(p.aktiv, p.redaktoer), { initialProps: { aktiv, redaktoer } });
const slugs = (r: { current: { slaegter: readonly { slug: string }[] } }) => r.current.slaegter.map((s) => s.slug);

describe('slægtslisten', () => {
  it('læseren ser de udgivne; redaktøren også dem, der ikke er udgivet, mærket; en ukendt status ses af ingen', async () => {
    const { result, rerender } = vis();
    expect(slugs(result)).toEqual(['reventlow']);
    await waitFor(() => expect(result.current.klar).toBe(true));
    expect(slugs(result)).toEqual(['ask', 'reventlow']);
    rerender({ aktiv: true, redaktoer: true });
    expect(result.current.slaegter.map((s) => [s.slug, !!s.ikkeUdgivet])).toEqual([['ask', false], ['birk', true], ['reventlow', false]]);
    expect(mock.kald).toBe(1);
    expect(offentligeSlaegter().map((s) => s.slug)).toEqual(['ask', 'reventlow']); // målingen kender aldrig redaktørens liste
  });

  it('intet kald, før siden har brug for den', async () => {
    const { result, rerender } = vis(false);
    await act(async () => {});
    expect(mock.kald).toBe(0);
    rerender({ aktiv: true, redaktoer: false });
    await waitFor(() => expect(result.current.klar).toBe(true));
  });

  it.each([['tom', giver()], ['uden standardslægten', giver(ASK)], ['afvist', () => Promise.resolve({ data: null, error: { code: '42501', message: 'nej' } })]])(
    '%s: en fejl med Reventlow alene, og »Prøv igen« henter på ny', async (_navn, svar) => {
      mock.svar = svar;
      const { result } = vis();
      await waitFor(() => expect(result.current.fejl).toBe(true));
      expect(result.current.klar).toBe(false);
      expect(slugs(result)).toEqual(['reventlow']);
      mock.svar = giver(R, ASK);
      act(() => result.current.proevIgen());
      await waitFor(() => expect(slugs(result)).toEqual(['ask', 'reventlow']));
      expect(result.current.fejl).toBe(false);
    });

  it('login og logout: glemt straks og hentet forfra; et fornyet login gør intet', async () => {
    const { result } = vis();
    auth('INITIAL_SESSION', null);
    await waitFor(() => expect(result.current.klar).toBe(true));
    const foer = mock.kald;
    mock.svar = giver(R);
    auth('SIGNED_IN', { user: { id: 'x' } });
    expect(result.current.klar).toBe(false);
    await waitFor(() => expect(result.current.klar).toBe(true));
    expect(slugs(result)).toEqual(['reventlow']);
    expect(mock.kald).toBe(foer + 1);
    auth('TOKEN_REFRESHED', { user: { id: 'x' } });
    expect(result.current.klar).toBe(true);
    auth('SIGNED_OUT', null);
    expect(result.current.klar).toBe(false);
    await waitFor(() => expect(mock.kald).toBe(foer + 2));
  });

  it('et svar, der var på vej, da brugeren skiftede, bruges ikke', async () => {
    let gammelt!: (v: unknown) => void;
    mock.svar = () => new Promise((r) => { gammelt = r; });
    const { result } = vis();
    await waitFor(() => expect(mock.kald).toBe(1));
    mock.svar = giver(R);
    auth('SIGNED_IN', { user: { id: 'y' } });
    await waitFor(() => expect(result.current.klar).toBe(true));
    await act(async () => { gammelt({ data: [R, ASK], error: null }); });
    expect(slugs(result)).toEqual(['reventlow']);
  });
});
