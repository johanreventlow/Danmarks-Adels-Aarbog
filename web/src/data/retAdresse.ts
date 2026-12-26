// Adressen, »Ret« på læsersiden peger på (#552, etape 2d). RetLag, som læsersiden henter, bruger filen,
// så den importerer intet fra redaktionen.
import { personPath, redaktionSamletPath } from './nav';

/** `fakta`: fakta-id'er fra læserens linje. `relation`: id'er på embeder og ejerforhold. */
export type RetMaal = { udgave: string | null; fakta?: string[]; relation?: string[] };

const HELT_TAL = /^\d+$/;
const HOEJST = 20;

const soegetekst = (dele: [string, string | null | undefined][]) => {
  const tekst = dele.flatMap(([navn, v]) => (v ? [`${navn}=${v}`] : [])).join('&');
  return tekst ? `?${tekst}` : '';
};

/** Højst 20 id'er i linjens rækkefølge, så `laesRetMaal` altid kan læse adressen. */
export function retAdresse(personId: string, m: RetMaal): string {
  let plads = HOEJST;
  const [fakta, relation] = [m.fakta, m.relation].map((ider) => {
    const med = (ider ?? []).filter((id) => HELT_TAL.test(id)).slice(0, plads);
    plads -= med.length;
    return med.join(',');
  });
  return redaktionSamletPath(personId) + soegetekst([['udgave', m.udgave], ['fakta', fakta], ['relation', relation]]);
}

/** null = adressen peger ikke på noget: ingen id'er, noget andet end hele tal, eller flere end 20. */
export function laesRetMaal(search: string): RetMaal | null {
  const q = new URLSearchParams(search);
  const fakta = q.get('fakta')?.split(',');
  const relation = q.get('relation')?.split(',');
  const ider = [...(fakta ?? []), ...(relation ?? [])];
  if (!ider.length || ider.length > HOEJST || !ider.every((id) => HELT_TAL.test(id))) return null;
  const udgave = q.get('udgave');
  return { udgave: udgave && HELT_TAL.test(udgave) ? udgave : null, ...(fakta && { fakta }), ...(relation && { relation }) };
}

/** Adressen uden id'erne; null = der er ingen at fjerne. */
export function udenRetIder(personId: string, search: string): string | null {
  const q = new URLSearchParams(search);
  if (!q.has('fakta') && !q.has('relation')) return null;
  return redaktionSamletPath(personId) + soegetekst([['udgave', q.get('udgave')]]);
}

/** Siden, man kom fra. */
export const tilbageSti = (personId: string, udgave: string | null): string =>
  personPath(personId) + soegetekst([['udgave', udgave]]);

export type RetVej = { vej: 'formular'; href: string } | { vej: 'gammel'; href: string } | { vej: 'ikke-endnu' };

/** Afsnit, arbejdsbordet ikke har en formular til. `id`: familiens for »familie«, ellers personens. */
export function retVejForAfsnit(a: 'familie' | 'biografi' | 'billeder' | 'livsrejse' | 'organisation' | 'anden-faktatype', id: string): RetVej {
  if (a === 'organisation') return { vej: 'ikke-endnu' };
  if (a === 'livsrejse') return { vej: 'gammel', href: '/redaktion/steder' };
  return { vej: 'gammel', href: `/redaktion/${a === 'familie' ? 'family' : 'person'}/${encodeURIComponent(id)}` };
}
