// Måling af rigtige brugeres hastighed med Vercel Speed Insights (#622 punkt 5). Kun i produktionsbygget; slås til i
// Vercels projekt og gør ingenting, før det er sket.
//
// Hvem læseren ser på, må ikke forlade siden: adresser rummer person-id'er (/person/<id>, ?fokus=, ?a=&b=) og søgeord
// (?q=), som kan være en nulevendes navn. Derfor sendes kun sidetypen, og redaktionen måles slet ikke. Scriptet læser
// adressen fra beforeSend; ruten sættes ikke, fordi beforeSend ikke kan ændre den.
import { injectSpeedInsights } from '@vercel/speed-insights';
import { erUkendt, parseFolgesvendPath, pathForMode, STANDARD_SLAEGT } from './data/nav';
import { offentligeSlaegter } from './data/slaegtLager';

/**
 * Sidetypen som sti uden id'er og søgeord; null = mål ikke (redaktionen og ukendte adresser). Af slægterne nævnes kun
 * standardslægten ved navn; en slægt, der ikke er udgivet, måles slet ikke.
 */
export function sidetypeSti(sti: string, query = ''): string | null {
  if (sti.startsWith('/redaktion')) return null;
  const { mode, estateId, slaegt } = parseFolgesvendPath(sti, query, offentligeSlaegter());
  const slug = !slaegt || slaegt === STANDARD_SLAEGT ? STANDARD_SLAEGT : '[slaegt]';
  if (erUkendt(mode)) return null;
  if (mode === 'person') return '/person/[id]';
  if (estateId) return '/besiddelse/[id]';
  if (mode === 'kort') return `${pathForMode('estates', slug)}/kort`;
  return pathForMode(mode, slug);
}

type Haendelse = { type: 'vital'; url: string; route?: string };

// Målingen sender også navnet på det element, der flyttede sig eller blev klikket på (id og klasser), og det ser beforeSend
// ikke. Læsersidernes elementer rummer ingen id'er på personer, men redaktionens gør. Adressen er tit den, siden blev åbnet
// på, så den alene kan ikke afgøre det: har redaktionen været vist, sendes intet mere, før siden genindlæses.
let stoppet = false;
export function stopMaaling(): void { stoppet = true; }

export function udenPersondata(h: Haendelse): Haendelse | null {
  if (stoppet) return null;
  try {
    const u = new URL(h.url);
    const sti = sidetypeSti(u.pathname, u.search);
    return sti ? { ...h, url: `${u.origin}${sti}` } : null;
  } catch {
    return null;
  }
}

export function startMaaling(): void {
  if (!import.meta.env.PROD) return;
  injectSpeedInsights({ beforeSend: udenPersondata });
}
