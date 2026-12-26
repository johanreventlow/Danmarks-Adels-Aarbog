// 6e-2: linjens visningsnavn i »Kilde i Aarbogen«. Samme præfiksregel som SQL'ens private.linje_kode:
// et ledende romertal eller bogstav (»IV. «, »A. «) i etiketten er koden, ellers bruges skemaets kode.
export type LinjeSkemaIndgang = { code: string; label: string | null; lineageId?: string };

// Opslag (kilde-id, kode) → skemaindgang. Kun stamtavle-skemaer må ligge bag (bygges i appens model).
// undefined = kilden har slet ingen stamtavleindgange (skemaet mangler/kunne ikke hentes → kalderen falder
// tilbage til den gamle form); null = koden findes ikke i kildens udfyldte skema (legacy-kode).
export type SkemaOpslag = (sourceId: string, code: string) => LinjeSkemaIndgang | null | undefined;

const PRAEFIKS = /^([IVXLC]+|[A-Z])\.\s+/;

export function linjeKodeOgNavn(e: LinjeSkemaIndgang): { kode: string; navn: string } {
  const label = (e.label ?? '').trim();
  const m = PRAEFIKS.exec(label);
  const kode = m ? m[1] : e.code;
  const rest = (m ? label.slice(m[0].length) : label).trim().replace(/\.$/, '').trim();
  return { kode, navn: rest === '' ? kode : rest };
}

// Linjens navn til læseren: uden bogens romertal (decisions 2026-12-23; IV og V er byttet om mellem udgaverne). Tallet kommer
// kun med, når en anden linje i samme skema ellers ville hedde det samme (1939's »A.« og »I. Den holstenske Linje«), og når
// linjen intet navn har. Kildehenvisninger bruger fortsat linjeTitel.
export function linjeVisningsnavn(e: LinjeSkemaIndgang, skema: readonly LinjeSkemaIndgang[] = []): string {
  const { kode, navn } = linjeKodeOgNavn(e);
  if (navn === kode) return `Linje ${kode}`;
  const ens = skema.some((x) => x.code !== e.code && linjeKodeOgNavn(x).navn.toLowerCase() === navn.toLowerCase());
  return ens ? linjeTitel(e) : navn;
}

// Navn og romertal, som kildehenvisningerne skriver det: »V. Den grevelige linje af 1673«.
export function linjeTitel(e: LinjeSkemaIndgang): string {
  const { kode, navn } = linjeKodeOgNavn(e);
  return `${kode}. ${navn}`;
}
