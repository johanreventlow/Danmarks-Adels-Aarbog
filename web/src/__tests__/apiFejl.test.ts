// web/api/fejl.ts (#820 R38-34): slået fra uden nøgle, kun Sentrys EU-region, og intet om læseren sendes videre.
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import handler, { sentryAdresse } from '../../api/fejl';

const DSN = 'https://abc123@o42.ingest.de.sentry.io/99';
const MELDING = { app: 'web', del: 'side', side: 'person', type: 'TypeError', spor: ['inderst.js:1:2', 'yderst.js:3:4'] };
const kald = (body: unknown, init: RequestInit = {}) => new Request('https://eksempel.dk/api/fejl', {
  method: 'POST', body: typeof body === 'string' ? body : JSON.stringify(body),
  headers: { 'content-type': 'application/json', 'x-forwarded-for': '203.0.113.7', 'user-agent': 'LæserBrowser'.replace('æ', 'ae'), referer: 'https://eksempel.dk/person/4711' }, ...init,
});
const hent = vi.fn();

beforeEach(() => { hent.mockReset().mockResolvedValue(new Response(null, { status: 200 })); vi.stubGlobal('fetch', hent); vi.stubEnv('SENTRY_DSN', DSN); vi.spyOn(console, 'error').mockImplementation(() => {}); });
afterEach(() => { vi.unstubAllGlobals(); vi.unstubAllEnvs(); vi.restoreAllMocks(); });

describe('api/fejl', () => {
  it.each([undefined, '', 'https://abc@o42.ingest.us.sentry.io/99', 'https://abc@o42.ingest.sentry.io/99', 'https://abc@ond.dk/.ingest.de.sentry.io/9'])(
    'er slået fra med DSN %s', async (dsn) => {
      vi.stubEnv('SENTRY_DSN', dsn);
      expect((await handler(kald(MELDING))).status).toBe(204);
      expect(hent).not.toHaveBeenCalled();
      expect(sentryAdresse(dsn)).toBeNull();
    });

  it('sender de kontrollerede felter og intet om læseren', async () => {
    expect((await handler(kald({ ...MELDING, navn: 'Hans Testesen' }))).status).toBe(204);
    const [url, init] = hent.mock.calls[0] as [string, RequestInit];
    expect(url).toBe('https://o42.ingest.de.sentry.io/api/99/envelope/?sentry_version=7&sentry_key=abc123');
    expect(init.headers).toBeUndefined();
    expect(init.body).not.toMatch(/Hans|203\.0|LaeserBrowser|4711|eksempel/);
    const [hoved, slags, h] = (init.body as string).split('\n').map((l) => JSON.parse(l));
    expect(hoved.event_id).toMatch(/^[0-9a-f]{32}$/);
    expect(slags).toEqual({ type: 'event' });
    expect(h.event_id).toBe(hoved.event_id);
    expect(h.exception.values[0]).toMatchObject({ type: 'TypeError', value: 'web, side, person' });
    expect(h.exception.values[0].stacktrace.frames.map((f: { filename: string }) => f.filename)).toEqual(['yderst.js', 'inderst.js']);
    expect(h.sdk.settings.infer_ip).toBe('never');
  });

  it.each<[string, () => Request, number]>([
    ['GET', () => new Request('https://eksempel.dk/api/fejl'), 405],
    ['forkert indhold', () => kald(MELDING, { headers: { 'content-type': 'text/plain' } }), 415],
    ['for stort', () => kald({ ...MELDING, fyld: 'x'.repeat(2000) }), 413],
    ['ikke JSON', () => kald('{'), 400],
    ['ukendt side', () => kald({ ...MELDING, side: 'Hans' }), 400],
  ])('afviser %s', async (_, req, status) => {
    expect((await handler(req())).status).toBe(status);
    expect(hent).not.toHaveBeenCalled();
  });

  it('svarer roligt, når Sentry fejler', async () => {
    hent.mockResolvedValueOnce(new Response(null, { status: 429 })).mockRejectedValueOnce(new Error('net'));
    expect((await handler(kald(MELDING))).status).toBe(204);
    expect((await handler(kald(MELDING))).status).toBe(204);
  });
});
