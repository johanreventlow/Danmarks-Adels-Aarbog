// Startfilens del af forsidens fil: den begynder på hentningen. Ligger for sig, så udpakningen (klient.ts) ikke fylder i startfilen.
import { parseFolgesvendPath } from '../nav';

export const STANDARD_URL = '/api/forside-data';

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

export function tagForhaandsHentning(): Promise<Response> | null {
  const p = forhaandsHentning;
  forhaandsHentning = null;
  return p;
}
