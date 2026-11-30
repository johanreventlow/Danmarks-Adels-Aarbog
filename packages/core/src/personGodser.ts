// Personens »Besiddelser« i den valgte udgave (web + mobil). Udgave-reglen er godserIUdgave. Web viser ét navn pr. gods;
// mobilen viser også perioden, så samme gods i flere rækker (to ejerperioder, eller én række pr. udgave efter
// samme_som-foldningen) samles til én tag med alle perioder i stedet for at stå to gange eller miste en periode.
import { godserIUdgave } from './godserIUdgave';
import type { UdgaveFaktaInput } from './editionFacts';

// Samme struktur som mobilens EstateRef (strukturelt kompatibel; core kender ikke mobil).
export type GodsRef = { id: string; navn: string; period: string; personId: string };
export type GodsVisning = { id: string; navn: string; perioder: string };

export function godserTilVisning(
  estates: readonly GodsRef[],
  faktaInput: UdgaveFaktaInput | null,
  udgaver: readonly { sourceId: string }[],
  valgtUdgave: string | null,
): GodsVisning[] {
  const ud = new Map<string, { navn: string; perioder: string[] }>();
  for (const e of godserIUdgave(estates, faktaInput, udgaver, valgtUdgave)) {
    const g = ud.get(e.id) ?? { navn: e.navn, perioder: [] };
    if (e.period && !g.perioder.includes(e.period)) g.perioder.push(e.period);
    ud.set(e.id, g);
  }
  return [...ud].map(([id, g]) => ({ id, navn: g.navn, perioder: g.perioder.join(', ') }));
}
