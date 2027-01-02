// Spiller Supabase oven på den lokale prøvebase: PostgREST til data, en opdigtet redaktør til login og tegnede skjolde og portrætter til billeder.
// node server.mjs <port> <postgrest-port> <hemmelighed>. Lytter kun på denne maskine.
import { createHmac } from 'node:crypto';
import { createServer, request } from 'node:http';

const [port, pgrst, hemmelighed] = process.argv.slice(2);
const UID = '00000000-0000-4000-8000-000000000001';
const EPOST = 'redaktoer@proeve.invalid';
const KODE = 'proeve';

const b64 = (o) => Buffer.from(JSON.stringify(o)).toString('base64url');
function session() {
  const udloeb = Math.floor(Date.now() / 1000) + 12 * 3600;
  const krop = `${b64({ alg: 'HS256', typ: 'JWT' })}.${b64({ sub: UID, role: 'authenticated', aud: 'authenticated', exp: udloeb })}`;
  const token = `${krop}.${createHmac('sha256', hemmelighed).update(krop).digest('base64url')}`;
  return { access_token: token, token_type: 'bearer', expires_in: 12 * 3600, expires_at: udloeb, refresh_token: 'proeve', user: bruger };
}
const bruger = { id: UID, email: EPOST, aud: 'authenticated', role: 'authenticated', app_metadata: {}, user_metadata: {}, created_at: '2020-01-01T00:00:00Z' };

const FARVER = ['#881a33', '#8a6414', '#3f6b4f', '#2f5d84', '#22211e', '#6b3f6b'];
const MOTIVER = ['M0 9h20v5H0z', 'M8 0h4v24H8z', 'M0 17L10 7l10 10v-5L10 2 0 12z', 'M0 0h10v12H0zM10 12h10v12H10z', 'M10 6a5 5 0 1 0 .01 0z', 'M0 0l20 24h-5L0 6z'];
function tegning(sti) {
  const [, slags, nr] = sti.match(/(vaaben|portraet)-(\d+)\.svg$/) ?? [];
  if (!slags) return null; // »mangler-…«: filen er væk, som det kan ske i virkeligheden
  const n = Number(nr) % 6;
  if (slags === 'vaaben') return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 20 24" width="400" height="480"><clipPath id="c"><path d="M1 1h18v12c0 6-5 9-9 10C6 22 1 19 1 13z"/></clipPath><g clip-path="url(#c)"><path fill="${FARVER[n]}" d="M0 0h20v24H0z"/><path fill="#fff" d="${MOTIVER[n]}"/></g></svg>`;
  // Portrætter i tre formater: højt, bredt og kvadratisk.
  const [b, h] = [[300, 400], [480, 320], [360, 360]][Number(nr) % 3];
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${b} ${h}" width="${b}" height="${h}"><path fill="#b9a88c" d="M0 0h${b}v${h}H0z"/><g fill="${FARVER[n]}"><circle cx="${b / 2}" cy="${h * 0.38}" r="${h * 0.17}"/><ellipse cx="${b / 2}" cy="${h}" rx="${h * 0.34}" ry="${h * 0.4}"/></g></svg>`;
}

const CORS = { 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*', 'access-control-expose-headers': '*' };

createServer(async (req, res) => {
  const svar = (kode, body, type = 'application/json') => { res.writeHead(kode, { ...CORS, 'content-type': type }); res.end(body === undefined ? undefined : type === 'application/json' ? JSON.stringify(body) : body); };
  // Et »*« dækker ikke Authorization, så de ønskede headere sendes tilbage, som de blev spurgt om.
  if (req.method === 'OPTIONS') { res.writeHead(204, { ...CORS, 'access-control-allow-headers': req.headers['access-control-request-headers'] ?? '*' }); return res.end(); }
  const url = new URL(req.url, 'http://x');
  if (url.pathname.startsWith('/rest/v1/')) {
    const headers = { ...req.headers, host: `127.0.0.1:${pgrst}` };
    // Gæstens nøgle er ikke en rigtig nøgle; uden den er man gæst.
    if (!headers.authorization?.includes('.')) delete headers.authorization;
    const videre = request({ host: '127.0.0.1', port: pgrst, method: req.method, path: req.url.slice('/rest/v1'.length), headers }, (ind) => {
      const ud = Object.fromEntries(Object.entries(ind.headers).filter(([k]) => !k.startsWith('access-control-')));
      res.writeHead(ind.statusCode, { ...ud, ...CORS });
      ind.pipe(res);
    });
    videre.on('error', (e) => svar(502, { message: String(e) }));
    return req.pipe(videre);
  }
  let tekst = '';
  for await (const del of req) tekst += del;
  if (url.pathname === '/auth/v1/token') {
    const { email, password } = JSON.parse(tekst || '{}');
    const ok = url.searchParams.get('grant_type') === 'refresh_token' || (email === EPOST && password === KODE);
    return ok ? svar(200, session()) : svar(400, { code: 'invalid_credentials', message: 'Invalid login credentials' });
  }
  if (url.pathname === '/auth/v1/user') return svar(200, bruger);
  if (url.pathname === '/auth/v1/logout') return svar(204);
  if (url.pathname === '/storage/v1/object/sign/media' && req.method === 'POST') {
    return svar(200, JSON.parse(tekst).paths.map((p) => ({ error: null, path: p, signedURL: `/object/sign/media/${p}?token=proeve` })));
  }
  const billede = url.pathname.startsWith('/storage/v1/object/') && req.method === 'GET' && tegning(url.pathname);
  return billede ? svar(200, billede, 'image/svg+xml') : svar(404, { message: 'findes ikke i prøvebasen' });
}).listen(Number(port), '127.0.0.1');
