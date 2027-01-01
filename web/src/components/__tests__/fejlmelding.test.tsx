// @vitest-environment jsdom
// #820 R38-34: fejlskærmene melder fejlen, og kun når en adresse er sat.
import { render } from '@testing-library/react';
import { afterEach, beforeEach, expect, it, vi } from 'vitest';

const hent = vi.fn(() => Promise.resolve(new Response(null)));
const Fejler = ({ fejl }: { fejl: Error }): never => { throw fejl; };
// Adressen læses, når modulet hentes, så hver test henter det forfra.
const hentGraenser = async () => ({
  ...await import('../ErrorBoundary'), ...await import('../PanelGraense'), ...await import('../KortGraense'),
});
const meldinger = () => hent.mock.calls.map((k) => { const m = JSON.parse((k as unknown as [string, { body: string }])[1].body); return `${m.del} ${m.side} ${m.type}`; });

beforeEach(() => { vi.resetModules(); hent.mockClear(); vi.stubGlobal('fetch', hent); vi.spyOn(console, 'error').mockImplementation(() => {}); window.history.replaceState(null, '', '/person/123'); });
afterEach(() => { vi.unstubAllGlobals(); vi.unstubAllEnvs(); vi.restoreAllMocks(); window.history.replaceState(null, '', '/'); });

it('uden adresse sendes intet', async () => {
  const { ErrorBoundary } = await hentGraenser();
  render(<ErrorBoundary><Fejler fejl={new Error('x')} /></ErrorBoundary>);
  expect(hent).not.toHaveBeenCalled();
});

it('siden, et panel og et kort melder hver sin slags; manglende WebGL og kortfil meldes ikke', async () => {
  vi.stubEnv('VITE_FEJLMELDING_URL', '/api/fejl');
  const { ErrorBoundary, PanelGraense, KortGraense, KortfilFejl } = await hentGraenser();
  render(<ErrorBoundary><Fejler fejl={new TypeError('Hans Testesen')} /></ErrorBoundary>);
  render(<PanelGraense navn="Familie"><Fejler fejl={new Error('x')} /></PanelGraense>);
  for (const fejl of [new RangeError('x'), new Error('WebGL mangler'), new KortfilFejl('x')]) {
    render(<KortGraense noegle={1}><Fejler fejl={fejl} /></KortGraense>);
  }
  expect(meldinger()).toEqual(['side person TypeError', 'panel person Error', 'kort person RangeError']);
  expect(JSON.stringify(hent.mock.calls)).not.toMatch(/Hans|123\b(?!:)|Familie/);
});
