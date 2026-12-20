import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

// #462: Vercels cache-nøgle omfatter query-strengen, så /api/forside-data?x=<tilfældig> ramte Edge-funktionen og
// udløste et nyt, dyrt byg hver gang. Kald med query omdirigeres derfor FØR env-opslag, klient og byg.
const createClient = vi.fn(() => ({ marker: 'sb' }));
const forsideDataSvar = vi.fn(async () => ({
  status: 200,
  body: '{"ok":true}',
  headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'public, s-maxage=60' },
}));
vi.mock('@supabase/supabase-js', () => ({ createClient: (...a: unknown[]) => (createClient as any)(...a) }));
vi.mock('../byg', () => ({ forsideDataSvar: (...a: unknown[]) => (forsideDataSvar as any)(...a) }));

import handler from '../../../../api/forside-data';

const BASE = 'https://example.test/api/forside-data';

describe('api/forside-data: query-streng', () => {
  beforeEach(() => {
    createClient.mockClear();
    forsideDataSvar.mockClear();
    vi.stubEnv('VITE_SUPABASE_URL', 'https://sb.invalid');
    vi.stubEnv('VITE_SUPABASE_ANON_KEY', 'anon-dummy');
  });
  afterEach(() => vi.unstubAllEnvs());

  it.each(['?x=123', '?a=1&b=2', '?x=https://evil.example/', '?x=%0d%0aSet-Cookie:a=b'])(
    'omdirigerer %s med 308 til samme sti uden query, uden env/klient/byg',
    async (q) => {
      const r = await handler(new Request(BASE + q));
      expect(r.status).toBe(308);
      expect(r.headers.get('location')).toBe('/api/forside-data');
      expect(r.headers.get('cache-control')).toMatch(/max-age=\d+/);
      expect(createClient).not.toHaveBeenCalled();
      expect(forsideDataSvar).not.toHaveBeenCalled();
    },
  );

  it('omdirigerer også uden env (før env-opslag)', async () => {
    vi.unstubAllEnvs();
    vi.stubEnv('VITE_SUPABASE_URL', '');
    const r = await handler(new Request(BASE + '?x=1'));
    expect(r.status).toBe(308);
  });

  it('kald uden query giver uændret svar fra forsideDataSvar', async () => {
    const r = await handler(new Request(BASE));
    expect(r.status).toBe(200);
    expect(await r.text()).toBe('{"ok":true}');
    expect(r.headers.get('cache-control')).toBe('public, s-maxage=60');
    expect(r.headers.get('content-type')).toBe('application/json; charset=utf-8');
    expect(createClient).toHaveBeenCalledTimes(1);
    expect(forsideDataSvar).toHaveBeenCalledTimes(1);
  });

  it('bart ? uden indhold giver tom search og behandles som kald uden query (ingen løkke)', async () => {
    const r = await handler(new Request(BASE + '?'));
    expect(r.status).toBe(200);
    expect(forsideDataSvar).toHaveBeenCalledTimes(1);
  });

  it('manglende env uden query giver 500 som før', async () => {
    vi.stubEnv('VITE_SUPABASE_URL', '');
    const r = await handler(new Request(BASE));
    expect(r.status).toBe(500);
    expect(r.headers.get('cache-control')).toBe('no-store');
    expect(createClient).not.toHaveBeenCalled();
    expect(forsideDataSvar).not.toHaveBeenCalled();
  });
});
