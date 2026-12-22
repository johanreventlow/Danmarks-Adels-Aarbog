// Review 37 C3: sikkerhedsheaderne i web/vercel.json. CSP'en håndhæves (ikke kun Report-Only),
// og de direktiver, der bærer beskyttelsen, må ikke forsvinde stille ved en senere redigering.
import { describe, expect, it } from 'vitest';
import { readFileSync } from 'node:fs';

type Header = { key: string; value: string };
const cfg = JSON.parse(readFileSync(new URL('../../vercel.json', import.meta.url), 'utf8')) as {
  headers: { source: string; headers: Header[] }[];
};
const alle = cfg.headers.find((h) => h.source === '/(.*)')?.headers ?? [];
const csp = alle.filter((h) => h.key.toLowerCase().startsWith('content-security-policy'));

function direktiver(v: string): Map<string, string[]> {
  return new Map(
    v.split(';').map((d) => d.trim()).filter(Boolean).map((d) => {
      const [navn, ...kilder] = d.split(/\s+/);
      return [navn, kilder] as [string, string[]];
    }),
  );
}

// Virker kun for robotter, der henter siden. Robotter, der følger robots.txt (Disallow: /), ser den aldrig;
// den dækker dem, der ignorerer robots.txt, og er klar, hvis Disallow ophæves (review 37 C10).
describe('noindex for robotter, der henter siden trods robots.txt (#462 A2)', () => {
  it('alle svar har X-Robots-Tag: noindex, nofollow', () => {
    expect(alle.find((h) => h.key === 'X-Robots-Tag')?.value).toBe('noindex, nofollow');
  });

  it('index.html har meta robots noindex, nofollow', () => {
    const html = readFileSync(new URL('../../index.html', import.meta.url), 'utf8');
    expect(html).toMatch(/<meta name="robots" content="noindex, nofollow"\s*\/?>/);
  });
});

// Robotter og misbrug (#462 A2): et vindue fra et andet domæne må ikke beholde en reference til vores (window.opener).
describe('vercel.json: Cross-Origin-Opener-Policy (#462 A2)', () => {
  it('alle svar har Cross-Origin-Opener-Policy: same-origin', () => {
    expect(alle.find((h) => h.key === 'Cross-Origin-Opener-Policy')?.value).toBe('same-origin');
  });
});

// /kortfiler/ rummer kortets statiske filer (glyphs m.m.). Vercel serverer eksisterende filer før rewrites;
// udelukkelsen gør, at en manglende fil giver 404 i stedet for index.html (som MapLibre ikke kan læse).
describe('vercel.json: /kortfiler', () => {
  const rewrite = (cfg as unknown as { rewrites: { source: string }[] }).rewrites[0];
  const rammer = (sti: string) => new RegExp(`^${rewrite.source}$`).test(sti);

  it('rewrite til index.html rammer ikke /kortfiler/, men stadig app-ruter', () => {
    expect(rammer('/kortfiler/glyphs-v1/eb_garamond_regular/0-255.pbf')).toBe(false);
    expect(rammer('/person/42')).toBe(true);
  });

  it('header-blokken for /kortfiler/(.*) tillader CORS og cacher uforanderligt', () => {
    const blok = cfg.headers.find((h) => h.source === '/kortfiler/(.*)')?.headers ?? [];
    expect(blok.find((h) => h.key === 'Access-Control-Allow-Origin')?.value).toBe('*');
    expect(blok.find((h) => h.key === 'Cache-Control')?.value).toBe('public, max-age=31536000, immutable');
  });
});

// #622: målingen (web/src/maaling.ts) sender kun sidetypen; Referer må ikke røbe person-id'er og søgeord alligevel, og
// målescriptet må ikke få index.html som svar.
describe('vercel.json: måling uden persondata (#622)', () => {
  it('Referrer-Policy sender kun domænet, også til egne adresser', () => {
    expect(alle.find((h) => h.key === 'Referrer-Policy')?.value).toBe('strict-origin');
  });
  it('rewrite til index.html rammer ikke /_vercel/', () => {
    const { source } = (cfg as unknown as { rewrites: { source: string }[] }).rewrites[0];
    expect(new RegExp(`^${source}$`).test('/_vercel/speed-insights/script.js')).toBe(false);
  });
});

describe('vercel.json: CSP', () => {
  it('har præcis én CSP-header, og den håndhæves', () => {
    expect(csp.map((h) => h.key)).toEqual(['Content-Security-Policy']);
  });

  it('script-src er kun self (ingen unsafe-inline/unsafe-eval)', () => {
    const d = direktiver(csp[0].value);
    expect(d.get('default-src')).toEqual(["'self'"]);
    expect(d.get('script-src')).toEqual(["'self'"]);
  });

  it('bevarer ramme-, base- og objektværnet', () => {
    const d = direktiver(csp[0].value);
    expect(d.get('frame-ancestors')).toEqual(["'none'"]);
    expect(d.get('base-uri')).toEqual(["'self'"]);
    expect(d.get('object-src')).toEqual(["'none'"]);
    expect(d.get('form-action')).toEqual(["'self'"]);
  });

  it('tillader Supabase til data og billeder (ellers er siden tom)', () => {
    const d = direktiver(csp[0].value);
    expect(d.get('connect-src')).toEqual(expect.arrayContaining(['https://*.supabase.co']));
    expect(d.get('img-src')).toEqual(expect.arrayContaining(['https://*.supabase.co', 'blob:', 'data:']));
  });

  it('tillader Nominatim til kortredaktørens stedsøgning', () => {
    const d = direktiver(csp[0].value);
    expect(d.get('connect-src')).toContain('https://nominatim.openstreetmap.org');
    expect(d.get('img-src')).not.toContain('https://nominatim.openstreetmap.org');
  });

  it('tillader Protomaps-fliser og har droppet demotiles', () => {
    const d = direktiver(csp[0].value);
    expect(d.get('connect-src')).toEqual(expect.arrayContaining(['https://api.protomaps.com']));
    expect(d.get('img-src')).not.toContain('https://demotiles.maplibre.org');
    expect(d.get('connect-src')).not.toContain('https://demotiles.maplibre.org');
  });
});
