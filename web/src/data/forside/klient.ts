// Browseren henter forsidens færdigpakkede fil (spec 2026-11-24-forside-data-cache-design.md). `null` betyder »brug den
// direkte hentning«: for langsom (kold cache efter deploy), fejl, ikke-JSON (fx index.html, hvis /api/ blev omskrevet),
// forkert version, manglende dele eller ældre end 48 timer (fx efter en pause i free tier).
import { FORSIDE_DATA_VERSION, type ForsideData } from './format';
import { parseFolgesvendPath } from '../nav';

export const MAKS_ALDER_MS = 48 * 3600_000;
const STANDARD_URL = '/api/forside-data';
const DELE = ['bios', 'haendelser', 'livsdato', 'historier', 'naevnt'] as const;

function erDel(v: unknown): boolean {
  return typeof v === 'object' && v !== null && typeof (v as Record<string, unknown>).komplet === 'boolean'
    && 'data' in (v as Record<string, unknown>);
}

function erForsideData(v: unknown, nu: number): v is ForsideData {
  if (typeof v !== 'object' || v === null) return false;
  const fd = v as Record<string, unknown>;
  if (fd.version !== FORSIDE_DATA_VERSION || typeof fd.genereret !== 'string' || !Array.isArray(fd.personIder)) return false;
  const tid = Date.parse(fd.genereret);
  if (!Number.isFinite(tid) || nu - tid > MAKS_ALDER_MS) return false;
  return DELE.every((d) => erDel(fd[d]));
}

// Fristen afgør kun, hvor længe forsiden venter, ikke hentningens levetid (#607 pkt 1). Vercel gemmer filen i sin
// cache først, når et kald er hentet færdigt; et afbrudt kald efterlader cachen tom. Efter en deploy tager det 11–16 s
// at bygge filen, så med afbrydelse ved fristen blev den aldrig gemt, og hver besøgende fik den direkte hentning
// (målt 18–28 s). Nu går forsiden videre ved fristen, mens hentningen kører færdig i baggrunden og fylder cachen til
// de næste besøgende. Kommer en gyldig fil efter fristen, gives den til `naarSent` (#607 pkt 1b): den første besøgende
// efter en deploy får den, når den er bygget (11–16 s), før den direkte hentning er færdig (18–28 s).
//
// Er filen forhåndshentet (forhaandsHentForsideData), bruges det svar én gang; senere kald henter igen.
export async function hentForsideData(opts: {
  url?: string; fristMs?: number; nu?: () => number; fetchFn?: typeof fetch;
  naarSent?: (fd: ForsideData) => void;
} = {}): Promise<ForsideData | null> {
  const { url = STANDARD_URL, fristMs = 2000, nu = Date.now, fetchFn = (u, i) => fetch(u, i), naarSent } = opts;
  const forhaand = tagForhaandsHentning();
  const hentning = (async (): Promise<ForsideData | null> => {
    const res = await (forhaand ?? fetchFn(url));
    if (!res.ok || !(res.headers.get('content-type') ?? '').includes('application/json')) return null;
    // Kroppen læses også, når fristen er overskredet: så kører kaldet helt færdigt.
    const v: unknown = await res.json();
    return erForsideData(v, nu()) ? v : null;
  })();
  let timer: ReturnType<typeof setTimeout> | undefined;
  const frist = new Promise<'frist'>((res) => { timer = setTimeout(() => res('frist'), fristMs); });
  try {
    const udfald = await Promise.race([hentning, frist]);
    if (udfald === 'frist') {
      // Et sent fejlsvar bliver ikke en ubehandlet afvisning: Promise.race har allerede en handler på hentningen.
      console.warn(`[forside-data] ikke klar inden for ${fristMs} ms — bruger direkte hentning; filen hentes færdig i baggrunden`);
      if (naarSent) hentning.then((fd) => { if (fd) naarSent(fd); }, () => {});
      return null;
    }
    return udfald;
  } catch (e) {
    console.warn('[forside-data] bruger direkte hentning:', e);
    return null;
  } finally {
    clearTimeout(timer);
  }
}

// #607 pkt 2: filen afhænger ikke af modellen, kun udpakningen gør. På sider med feedet (forsiden og slægtens side)
// startes hentningen derfor, før appen tegnes, i stedet for efter hele loadModel (~1,7 s). Andre sider henter den ikke,
// så en læser, der går direkte til en person, ikke betaler for filen.
let forhaandsHentning: Promise<Response> | null = null;

export function forhaandsHentForsideData(sti: string, soeg: string, opts: { url?: string; fetchFn?: typeof fetch } = {}): boolean {
  if (sti === '/redaktion' || sti.startsWith('/redaktion/')) return false;
  const { mode } = parseFolgesvendPath(sti, soeg);
  if (mode !== 'home' && mode !== 'about') return false;
  const { url = STANDARD_URL, fetchFn = (u: RequestInfo | URL, i?: RequestInit) => fetch(u, i) } = opts;
  const p = fetchFn(url);
  // Bruges forhåndshentningen aldrig (læseren går videre, før feedet tegnes), må en fejl ikke blive ubehandlet.
  p.catch(() => {});
  forhaandsHentning = p;
  return true;
}

function tagForhaandsHentning(): Promise<Response> | null {
  const p = forhaandsHentning;
  forhaandsHentning = null;
  return p;
}
