// @vitest-environment jsdom
import { renderHook, act } from '@testing-library/react';
import type { MockInstance } from 'vitest';
import { navigate, usePath, useLocation } from '../router';

describe('router', () => {
  beforeEach(() => {
    window.history.replaceState(null, '', '/');
  });

  it('navigate() push opdaterer location.pathname og tilføjer en historik-post', () => {
    const before = window.history.length;
    navigate('/person/1');
    expect(window.location.pathname).toBe('/person/1');
    expect(window.history.length).toBe(before + 1);
  });

  it('navigate() replace opdaterer location.pathname UDEN at tilføje en historik-post', () => {
    navigate('/person/1');
    const before = window.history.length;
    navigate('/person/2', { replace: true });
    expect(window.location.pathname).toBe('/person/2');
    expect(window.history.length).toBe(before);
  });

  it('usePath() afspejler den aktuelle path ved mount', () => {
    navigate('/estate/9', { replace: true });
    const { result } = renderHook(() => usePath());
    expect(result.current).toBe('/estate/9');
  });

  it('usePath() opdaterer når navigate() kaldes (push og replace)', () => {
    const { result } = renderHook(() => usePath());
    act(() => navigate('/person/42'));
    expect(result.current).toBe('/person/42');
    act(() => navigate('/person/43', { replace: true }));
    expect(result.current).toBe('/person/43');
  });

  it('usePath() opdaterer ved en popstate-hændelse (browserens back/forward)', () => {
    navigate('/a');
    navigate('/b');
    const { result } = renderHook(() => usePath());
    expect(result.current).toBe('/b');
    act(() => {
      // Simulerer at browseren allerede har rullet URL'en tilbage og fyret popstate —
      // vi tester her KUN vores egen lytter-logik, ikke jsdoms interne back()-timing.
      window.history.replaceState(null, '', '/a');
      window.dispatchEvent(new PopStateEvent('popstate'));
    });
    expect(result.current).toBe('/a');
  });

  it('rydder sin popstate-lytter ved unmount (ingen fejl/advarsel ved efterfølgende navigation)', () => {
    const errSpy = vi.spyOn(console, 'error').mockImplementation(() => {});
    const { unmount } = renderHook(() => usePath());
    unmount();
    expect(() => {
      navigate('/efter-unmount');
      window.dispatchEvent(new PopStateEvent('popstate'));
    }).not.toThrow();
    expect(errSpy).not.toHaveBeenCalled();
    errSpy.mockRestore();
  });

  it('useLocation() opdaterer, når kun query ændres, og bevarer referencen ellers', () => {
    window.history.replaceState(null, '', '/soeg?q=a');
    const { result } = renderHook(() => useLocation());
    expect(result.current).toEqual({ path: '/soeg', search: '?q=a' });
    act(() => navigate('/soeg?q=ab', { replace: true }));
    expect(result.current.search).toBe('?q=ab');
    const foer = result.current;
    act(() => navigate('/soeg?q=ab', { replace: true }));
    expect(result.current).toBe(foer);
  });
});

// Navigationsvagten (#552). jsdoms history er asynkron: hvert hop ventes ud, før næste skridt og før testen slutter.
describe('router med navigationsvagt', () => {
  type Router = typeof import('../router');
  let go: MockInstance<History['go']>;
  let router: Router;
  let gamleLyttere: EventListener[] = [];

  // En frisk sideindlæsning på url: ny modulinstans, og historikkens aktuelle indgang uden indeks.
  async function indlaes(url: string, state: unknown = null): Promise<Router> {
    vi.resetModules();
    window.history.replaceState(state, '', url);
    const tilfoej = vi.spyOn(window, 'addEventListener');
    router = await import('../router');
    gamleLyttere.push(...tilfoej.mock.calls.filter(([t]) => t === 'popstate').map(([, l]) => l as EventListener));
    tilfoej.mockRestore();
    return router;
  }
  const sti = () => window.location.pathname;
  const indeks = () => (window.history.state as { navIndeks?: number } | null)?.navIndeks;
  const paa = (forventet: string) => vi.waitFor(() => expect(sti()).toBe(forventet));
  const iRo = (ms = 40) => new Promise((r) => setTimeout(r, ms));
  // En vagt, der altid holder og husker, hvad den fik.
  function holdendeVagt() {
    const fortsaet: (() => void)[] = [];
    router.saetNavigationsvagt((f) => { fortsaet.push(f); return true; });
    return fortsaet;
  }

  beforeEach(() => { go = vi.spyOn(window.history, 'go'); });
  afterEach(async () => {
    router?.saetNavigationsvagt(null);
    await iRo();
    // history.go(0) genindlæser siden i en rigtig browser; det må aldrig ske.
    expect(go.mock.calls.filter(([n]) => !n)).toEqual([]);
    go.mockRestore();
    // resetModules lader den gamle instans' lytter sidde på window, hvor den stadig kunne skrive i historikken.
    gamleLyttere.forEach((l) => window.removeEventListener('popstate', l));
    gamleLyttere = [];
  });

  it('indlæsning stempler indgangen uden at ændre adresse, øvrig state eller antal indgange', async () => {
    const laengde = window.history.length;
    await indlaes('/person/-1?fokus=-2#top', { prevFocusId: '-3' });
    expect(window.history.state).toEqual({ prevFocusId: '-3', navIndeks: 0 });
    expect(window.location.href).toContain('/person/-1?fokus=-2#top');
    expect(window.history.length).toBe(laengde);
  });

  it('genindlæsning midt i historikken beholder indekset', async () => {
    await indlaes('/a', { navIndeks: 4 });
    expect(indeks()).toBe(4);
    router.navigate('/b');
    expect(indeks()).toBe(5);
  });

  it('indlæsning uden window kaster ikke', async () => {
    vi.stubGlobal('window', undefined);
    try {
      vi.resetModules();
      await expect(import('../router')).resolves.toBeTruthy();
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it('uden vagt er navigate, replace, state og popstate som før', async () => {
    const { navigate, usePath } = await indlaes('/a');
    const { result } = renderHook(() => usePath());
    act(() => navigate('/b', { state: { prevFocusId: '-7' } }));
    expect(result.current).toBe('/b');
    expect(window.history.state).toEqual({ prevFocusId: '-7', navIndeks: 1 });
    act(() => navigate('/b?x=1', { replace: true, state: window.history.state }));
    expect(window.history.state).toEqual({ prevFocusId: '-7', navIndeks: 1 });
    act(() => navigate('/c', { replace: true }));
    expect(window.history.state).toEqual({ navIndeks: 1 });
    await act(async () => { window.history.back(); await paa('/a'); });
    expect(result.current).toBe('/a');
    await act(async () => { window.history.forward(); await paa('/c'); });
    expect(result.current).toBe('/c');
    expect(go).not.toHaveBeenCalled();
  });

  it('holdt navigate ændrer hverken adresse eller usePath', async () => {
    const { navigate, usePath } = await indlaes('/a');
    const { result } = renderHook(() => usePath());
    const holdt = holdendeVagt();
    act(() => navigate('/b'));
    act(() => navigate('/c', { replace: true }));
    expect(holdt).toHaveLength(2);
    expect(sti()).toBe('/a');
    expect(result.current).toBe('/a');
  });

  it('fortsaet gennemfører præcis én gang', async () => {
    const { navigate, usePath } = await indlaes('/a');
    const { result } = renderHook(() => usePath());
    const holdt = holdendeVagt();
    navigate('/b');
    act(() => { holdt[0](); });
    expect(result.current).toBe('/b');
    expect(indeks()).toBe(1);
    act(() => { holdt[0](); });
    expect(indeks()).toBe(1);
  });

  it('en vagt, der ikke holder, men gemmer fortsaet, kan ikke navigere senere', async () => {
    const { navigate, saetNavigationsvagt } = await indlaes('/a');
    let gemt = () => {};
    saetNavigationsvagt((f) => { gemt = f; return false; });
    navigate('/b');
    expect(indeks()).toBe(1);
    gemt();
    expect(indeks()).toBe(1);
  });

  it('tilbage med aktiv vagt gendanner adressen, og lyttere får ikke den nye sti', async () => {
    const { navigate, useLocation } = await indlaes('/a');
    navigate('/b');
    const set: string[] = [];
    renderHook(() => { const l = useLocation(); set.push(l.path); });
    const holdt = holdendeVagt();
    await act(async () => { window.history.back(); await vi.waitFor(() => expect(holdt).toHaveLength(1)); await paa('/b'); await iRo(); });
    expect(sti()).toBe('/b');
    expect(indeks()).toBe(1);
    expect(new Set(set)).toEqual(new Set(['/b']));
    expect(holdt).toHaveLength(1); // gendannelsens eget popstate spørger ikke
    // »Forlad«: hoppet gennemføres forbi vagten, og kun én gang.
    await act(async () => { holdt[0](); holdt[0](); await paa('/a'); await iRo(); });
    expect(set[set.length - 1]).toBe('/a');
    expect(holdt).toHaveLength(1);
    // Vagten gælder igen bagefter.
    await act(async () => { window.history.forward(); await vi.waitFor(() => expect(holdt).toHaveLength(2)); await paa('/a'); await iRo(); });
    expect(indeks()).toBe(0);
  });

  it('første sideindlæsning → navigate → ugemt → tilbage spørger', async () => {
    const { navigate } = await indlaes('/a'); // indgangen har intet indeks, før modulet stempler den
    navigate('/b');
    const holdt = holdendeVagt();
    window.history.back();
    await vi.waitFor(() => expect(holdt).toHaveLength(1));
    await paa('/b');
  });

  it('et hop på flere trin gendannes og gennemføres med hele afstanden', async () => {
    const { navigate } = await indlaes('/a');
    navigate('/b'); navigate('/c');
    const holdt = holdendeVagt();
    window.history.go(-2);
    await vi.waitFor(() => expect(holdt).toHaveLength(1));
    await paa('/c');
    await iRo();
    holdt[0]();
    await paa('/a');
  });

  it('to gange tilbage med »Bliv« hver gang ender på samme adresse', async () => {
    const { navigate } = await indlaes('/a');
    navigate('/b'); navigate('/c');
    const holdt = holdendeVagt();
    for (const nr of [1, 2]) {
      window.history.back();
      await vi.waitFor(() => expect(holdt).toHaveLength(nr));
      await paa('/c');
      await iRo();
      expect(sti()).toBe('/c');
    }
  });

  it('to hurtige tilbage-tryk, før adressen er gendannet, ender også på samme adresse', async () => {
    const { navigate, usePath } = await indlaes('/a');
    navigate('/b'); navigate('/c');
    const { result } = renderHook(() => usePath());
    const holdt = holdendeVagt();
    await act(async () => { window.history.back(); window.history.back(); await iRo(900); });
    await paa('/c');
    expect(holdt.length).toBeGreaterThan(0);
    expect(indeks()).toBe(2);
    expect(result.current).toBe('/c');
    // Routeren sidder ikke fast: næste navigation virker.
    act(() => { navigate('/d'); holdt[holdt.length - 1](); });
    expect(result.current).toBe('/d');
    expect(indeks()).toBe(3);
  });

  // Svaret kommer i en microtask: efter at vagten har holdt, men før history.go er landet.
  it('»Forlad«, før adressen er gendannet, venter og rammer det rigtige mål', async () => {
    const { navigate, saetNavigationsvagt } = await indlaes('/a');
    navigate('/b');
    saetNavigationsvagt(() => {
      queueMicrotask(() => { saetNavigationsvagt(null); navigate('/c'); });
      return true;
    });
    window.history.back();
    await paa('/c');
    await iRo();
    expect(sti()).toBe('/c');
    expect(indeks()).toBe(2); // lagt oven på /b, ikke oven på /a
    window.history.back();
    await paa('/b');
  });

  it('fortsaet til et tilbage-tryk, før adressen er gendannet, ender på målet', async () => {
    const { navigate, saetNavigationsvagt, usePath } = await indlaes('/a');
    navigate('/b');
    const { result } = renderHook(() => usePath());
    saetNavigationsvagt((f) => { queueMicrotask(f); return true; });
    await act(async () => { window.history.back(); await vi.waitFor(() => expect(go.mock.calls).toEqual([[1], [-1]])); await iRo(); });
    expect(result.current).toBe('/a');
    expect(indeks()).toBe(0);
  });

  it('lander gendannelsen ikke, prøves der igen', async () => {
    const { navigate } = await indlaes('/a');
    navigate('/b');
    const holdt = holdendeVagt();
    go.mockImplementationOnce(() => {}); // hoppet går tabt, fx fordi et nyt tilbage-tryk kom imellem
    window.history.back();
    await vi.waitFor(() => expect(holdt).toHaveLength(1));
    expect(sti()).toBe('/a');
    await vi.waitFor(() => expect(sti()).toBe('/b'), { timeout: 4000 });
    expect(indeks()).toBe(1);
  }, 10000);

  it('et langsomt hop gentages ikke, så det ikke rammer et trin for langt', async () => {
    const { navigate } = await indlaes('/a');
    navigate('/b'); navigate('/c');
    window.history.back();
    await paa('/b');
    const holdt = holdendeVagt();
    go.mockImplementation((n) => { setTimeout(() => History.prototype.go.call(window.history, n), 500); });
    window.history.back();
    await vi.waitFor(() => expect(holdt).toHaveLength(1));
    await vi.waitFor(() => expect(sti()).toBe('/b'), { timeout: 4000 });
    await iRo(700);
    expect(sti()).toBe('/b');
    expect(go).toHaveBeenCalledTimes(1);
  }, 10000);

  it('kan adressen slet ikke gendannes, vises den side, browseren står på, og routeren virker videre', async () => {
    const { navigate, usePath } = await indlaes('/a');
    navigate('/b');
    const { result } = renderHook(() => usePath());
    const holdt = holdendeVagt();
    go.mockImplementation(() => {});
    window.history.back();
    await vi.waitFor(() => expect(holdt).toHaveLength(1));
    expect(result.current).toBe('/b');
    await act(async () => { await vi.waitFor(() => expect(go).toHaveBeenCalledTimes(3), { timeout: 6000 }); await iRo(1300); });
    expect(result.current).toBe('/a');
    router.saetNavigationsvagt(null);
    act(() => navigate('/c'));
    expect(result.current).toBe('/c');
    expect(indeks()).toBe(1);
  }, 12000);

  it('indgang uden navIndeks giver almindelig tilbage', async () => {
    const { navigate, usePath } = await indlaes('/a');
    window.history.replaceState(null, '', '/gammel'); // fra før denne udgave
    navigate('/b');
    const { result } = renderHook(() => usePath());
    const holdt = holdendeVagt();
    await act(async () => { window.history.back(); await paa('/gammel'); await iRo(); });
    expect(holdt).toHaveLength(0);
    expect(result.current).toBe('/gammel');
    expect(go).not.toHaveBeenCalled();
    act(() => { navigate('/c'); holdt[0](); });
    expect(result.current).toBe('/c');
  });

  it('hash-link med ugemt tekst genindlæser ikke siden, og tælles som sin egen indgang', async () => {
    const { navigate } = await indlaes('/a');
    navigate('/b');
    const holdt = holdendeVagt();
    window.location.hash = '#afsnit';
    await iRo();
    expect(holdt).toHaveLength(0);
    expect(go).not.toHaveBeenCalled();
    expect(window.location.hash).toBe('#afsnit');
    // Et hop forbi hash-indgangen regnes rigtigt.
    window.history.go(-2);
    await vi.waitFor(() => expect(holdt).toHaveLength(1));
    await paa('/b');
    await iRo();
    expect(window.location.hash).toBe('#afsnit');
  });

  it('et popstate med samme indeks gennemføres uden vagt', async () => {
    const { usePath } = await indlaes('/a');
    const { result } = renderHook(() => usePath());
    const holdt = holdendeVagt();
    act(() => {
      window.history.replaceState({ navIndeks: 0 }, '', '/andet');
      window.dispatchEvent(new PopStateEvent('popstate', { state: { navIndeks: 0 } }));
    });
    expect(holdt).toHaveLength(0);
    expect(result.current).toBe('/andet');
  });
});
