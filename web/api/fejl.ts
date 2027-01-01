// Tager imod én fejlmelding fra web eller app og sender den til Sentry i EU, som skriver en mail (#820 R38-34, decisions
// 2027-01-01). Uden SENTRY_DSN er funktionen slået fra: den læser ikke kaldet og sender intet.
//
// Læserens IP-adresse, browser og adresse sendes ikke videre; kaldet til Sentry bygges forfra af de kontrollerede felter.
//
// Relativ sti til kernefilen: Edge kan ikke slå @daa/* op, og så fejler hele udgivelsen af hjemmesiden (edgeImporter.test.ts).
import { rensFejlmelding, type Fejlmelding } from '../../packages/core/src/fejlmelding';

export const config = { runtime: 'edge', regions: ['fra1'] };

const MAKS_TEGN = 2000;
const svar = (status: number) => new Response(null, { status, headers: { 'cache-control': 'no-store' } });

/** Kun en DSN i Sentrys EU-region bruges; en konto i USA ville sende data ud af EU. */
export function sentryAdresse(dsn: string | undefined): string | null {
  const m = /^https:\/\/(\w+)@([\w-]+\.ingest\.de\.sentry\.io)\/(\d+)$/.exec(dsn ?? '');
  return m && `https://${m[2]}/api/${m[3]}/envelope/?sentry_version=7&sentry_key=${m[1]}`;
}

export function sentryKuvert(m: Fejlmelding, id: string, nu: Date): string {
  const frames = m.spor.map((s) => {
    const [filename, lineno, colno] = s.split(':');
    return { filename, lineno: Number(lineno), colno: Number(colno), in_app: true };
  }).reverse(); // Sentry vil have det inderste kald sidst
  const haendelse = {
    event_id: id, timestamp: nu.toISOString(), platform: 'javascript', level: 'error',
    tags: { app: m.app, del: m.del, side: m.side },
    exception: { values: [{ type: m.type, value: `${m.app}, ${m.del}, ${m.side}`, ...(frames.length ? { stacktrace: { frames } } : {}) }] },
    sdk: { name: 'daa.fejl', version: '1', settings: { infer_ip: 'never' } },
  };
  return [{ event_id: id, sent_at: nu.toISOString() }, { type: 'event' }, haendelse].map((d) => JSON.stringify(d)).join('\n');
}

export default async function handler(req: Request): Promise<Response> {
  if (req.method !== 'POST') return svar(405);
  const dsn = process.env.SENTRY_DSN;
  const url = sentryAdresse(dsn);
  if (!url) {
    if (dsn) console.error('[fejl] SENTRY_DSN er ikke en adresse i Sentrys EU-region; intet sendes');
    return svar(204);
  }
  // Et andet websted kan ikke sende JSON hertil fra en læsers browser uden at spørge først, og det svares der nej til (405).
  if (!req.headers.get('content-type')?.startsWith('application/json')) return svar(415);
  if (Number(req.headers.get('content-length') ?? 0) > MAKS_TEGN) return svar(413);
  const tekst = await req.text();
  if (tekst.length > MAKS_TEGN) return svar(413);
  let melding: Fejlmelding | null = null;
  try { melding = rensFejlmelding(JSON.parse(tekst)); } catch { /* ikke JSON: afvises herunder */ }
  if (!melding) return svar(400);
  try {
    const r = await fetch(url, {
      method: 'POST', body: sentryKuvert(melding, crypto.randomUUID().replace(/-/g, ''), new Date()), signal: AbortSignal.timeout(3000),
    });
    if (!r.ok) console.error('[fejl] Sentry svarede', r.status);
  } catch {
    console.error('[fejl] Sentry kunne ikke nås');
  }
  return svar(204);
}
