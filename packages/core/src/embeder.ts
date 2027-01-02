// Embeder og godser som linjer (#552). Samlingen af embeder er flyttet fra webbens personside, så læsersiden og
// redaktionens side bygger på samme regel; redaktionen får rækkerne med relationens id med. godsLinjer bruges kun af
// redaktionen.
import { embedeEtiket } from './embedeEtiket';
import { embedeNoegleTaeller } from './embedeOrden';
import { erBesiddelse } from './estates';

export type EmbedeRaekke = { relationId: string | null; personId: string; rolle: string | null; organisation: string | null;
  organisationId: string; periode: string | null; periodType: string | null };
export type GodsRaekke = { relationId: string; personId: string; estateId: string; navn: string; rolle: string | null; periode: string | null; ikkeGods: boolean };

// Embede-etiket: »rolle · organisation«, men organisationen udelades når den (uden forskel på store/små
// bogstaver) blot gentager rollen.
export function embedeLabel(rolle: string | null, organisation: string | null | undefined): string {
  const r = rolle ?? '';
  const o = organisation && r && organisation.toLocaleLowerCase('da') === r.toLocaleLowerCase('da') ? '' : organisation;
  return [r, o].filter(Boolean).join(' · ');
}

// Dedup ved union over foldede medlemmer: samme etiket og periode fra to medlems-poster → én linje.
// Kronologisk (#444): med to medlemsposter (1939 og 2018-20) kom rækkerne i blandet orden, så kammerherre 1774 stod
// før kammerjunker 1766. Nøglen er periodens startår og -dag; »s.å. …« og tom periode arver fra embedet lige før i
// samme post (rækkerne skal komme i relationernes id-orden = bogens orden). Linjens første række bestemmer år og rolle.
// Ukendt år til sidst; sorteringen er stabil. Samme sorteringsregel som mobilen.
export function samlEmbeder(raekker: EmbedeRaekke[]): { label: string; periode: string; rolle: string | null; raekker: EmbedeRaekke[] }[] {
  const UDEN_AAR = Number.MAX_SAFE_INTEGER;
  const embedeNoegle = embedeNoegleTaeller();
  const linjer = new Map<string, { orden: number; label: string; periode: string; rolle: string | null; raekker: EmbedeRaekke[] }>();
  for (const raekke of raekker) {
    // Nøglen tælles for hver række, også dem der lægges sammen: et senere »s.å.« i samme post arver fra dem.
    const orden = embedeNoegle(raekke.personId, raekke.periode) ?? UDEN_AAR;
    const label = embedeEtiket(embedeLabel(raekke.rolle, raekke.organisation), raekke.periodType) || `#${raekke.organisationId}`;
    const periode = raekke.periode ?? '';
    const noegle = `${label}|${periode}`;
    const linje = linjer.get(noegle);
    if (linje) linje.raekker.push(raekke);
    else linjer.set(noegle, { orden, label, periode, rolle: raekke.rolle, raekker: [raekke] });
  }
  return [...linjer.values()].sort((a, b) => a.orden - b.orden).map(({ orden: _orden, ...linje }) => linje);
}

// Ét gods pr. linje med alle personens forhold til det, begge i bogens rækkefølge. Intet lægges sammen eller udelades:
// redaktionen skal kunne rette hver relation. visesForLaesere følger personsidens regel (kun besiddelser af et gods).
export function godsLinjer(raekker: GodsRaekke[]): { estateId: string; navn: string; forhold: (GodsRaekke & { visesForLaesere: boolean })[] }[] {
  const linjer = new Map<string, { estateId: string; navn: string; forhold: (GodsRaekke & { visesForLaesere: boolean })[] }>();
  for (const raekke of raekker) {
    let linje = linjer.get(raekke.estateId);
    if (!linje) linjer.set(raekke.estateId, (linje = { estateId: raekke.estateId, navn: raekke.navn, forhold: [] }));
    linje.forhold.push({ ...raekke, visesForLaesere: erBesiddelse(raekke.rolle) && !raekke.ikkeGods });
  }
  return [...linjer.values()];
}
