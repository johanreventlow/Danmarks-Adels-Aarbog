// Personens »Besiddelser« i den valgte udgave (web + mobil). Udgave-reglen er godserIUdgave. Web viser ét navn pr. gods;
// mobilen viser også perioden, så samme gods i flere rækker (to ejerperioder, eller én række pr. udgave efter
// samme_som-foldningen) samles til én tag med alle perioder i stedet for at stå to gange eller miste en periode.
import { godserIUdgave } from './godserIUdgave';
import type { UdgaveFaktaInput } from './editionFacts';
import { periodeNoegle, periodeTekst, samlePrStartaar } from './ejerraekke';

// Samme struktur som mobilens EstateRef (strukturelt kompatibel; core kender ikke mobil).
// relationIds (#552): relationerne bag, så »Ret« kan finde dem; udeladt, når kalderen ikke kender dem (mobilen).
export type GodsRef = { id: string; navn: string; period: string; personId: string; relationIds?: string[] };
export type GodsVisning = { id: string; navn: string; perioder: string; relationIds?: string[] };

export function godserTilVisning(
  estates: readonly GodsRef[],
  faktaInput: UdgaveFaktaInput | null,
  udgaver: readonly { sourceId: string }[],
  valgtUdgave: string | null,
): GodsVisning[] {
  const ud = new Map<string, { navn: string; perioder: string[]; relationIds: Set<string> }>();
  for (const e of godserIUdgave(estates, faktaInput, udgaver, valgtUdgave)) {
    const g = ud.get(e.id) ?? { navn: e.navn, perioder: [], relationIds: new Set<string>() };
    for (const id of e.relationIds ?? []) g.relationIds.add(id);
    // Samme periode i bogens korte og lange form (»1712–38«, »1712-1738«) er én periode; den første form vises.
    // Nøglen tager også bogens ydre parentes ud (»(1708-1750)« = »1708-1750«), som godssidens.
    const n = (x: string) => periodeNoegle(periodeTekst(x));
    if (e.period && !g.perioder.some((x) => n(x) === n(e.period))) g.perioder.push(e.period);
    ud.set(e.id, g);
  }
  // Samme ejerperiode fra to udgaver (»1708-†« og »1708«) → kun den mest fuldstændige, som på godssiden (skjulteSammePeriode).
  return [...ud].map(([id, g]) => ({
    id, navn: g.navn, perioder: samlePrStartaar(g.perioder).join(', '),
    ...(g.relationIds.size ? { relationIds: [...g.relationIds] } : {}),
  }));
}
