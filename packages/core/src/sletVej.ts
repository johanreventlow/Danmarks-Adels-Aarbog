// Review 37 P11 (projektejeren 2026-11-22): én sletteknap, systemet vælger vejen. Databasen afgør i
// red_slet_person_preview, om personen kan slettes, så det kan fortrydes (kun en offentlig person: afdød for mere end
// ti år siden, ikke privat, ikke staged, ikke skjult af sin samme_som-gruppe). Ellers skal den slettes helt (GDPR), og red_slet_person afviser
// med SLET_KRAEVER_SLET_HELT: <årsag>. Teksterne her deles af web og mobil, så de to ikke kan glide fra hinanden.

export type SletAarsag = 'levende' | 'privat' | 'staged' | 'samme_som_skjult' | 'nyligt_doed' | 'findes_ikke' | 'ukendt';
export type SletVej = { kanFortrydes: boolean; aarsag: SletAarsag | null };

const KENDTE: readonly SletAarsag[] = ['levende', 'privat', 'staged', 'samme_som_skjult', 'nyligt_doed', 'findes_ikke', 'ukendt'];
const erAarsag = (v: unknown): v is SletAarsag => typeof v === 'string' && (KENDTE as readonly string[]).includes(v);

// Fail-closed: et svar uden kan_fortrydes (en database fra før P11, eller et forkert svar) giver ALDRIG den
// fortrydelige vej — den kunne gøre skjulte oplysninger offentlige. Så er vejen »Slet helt« med årsagen 'ukendt'.
export function sletVejFraPreview(raw: unknown): SletVej {
  const r = (raw && typeof raw === 'object' ? raw : {}) as { kan_fortrydes?: unknown; aarsag?: unknown };
  if (r.kan_fortrydes === true) return { kanFortrydes: true, aarsag: null };
  return { kanFortrydes: false, aarsag: erAarsag(r.aarsag) ? r.aarsag : 'ukendt' };
}

// Hvorfor personen skal slettes helt, og hvordan man ellers kunne få en sletning, der kan fortrydes.
export function sletAarsagTekst(aarsag: SletAarsag): { hvorfor: string; hvordan: string } {
  switch (aarsag) {
    case 'levende': return {
      hvorfor: 'Personen er markeret som nulevende (eller det er ikke registreret, at personen er død). En nulevendes oplysninger skal slettes helt, også fra historikken.',
      hvordan: 'Er personen død, skal markeringen rettes først — så kan sletningen fortrydes. Markeringen kan ikke rettes i redaktionen i dag; bed den, der vedligeholder databasen, om det.',
    };
    case 'privat': return {
      hvorfor: 'Personen er markeret som privat. Private oplysninger skal slettes helt, også fra historikken.',
      hvordan: 'Skal personen ikke længere være privat, så slå »Privat« fra på personsiden først (så bliver personen synlig for læserne) — så kan sletningen fortrydes.',
    };
    case 'staged': return {
      hvorfor: 'Personen er en uafklaret post fra en ny udgave (fx en mulig dublet), som endnu ikke er afstemt mod de andre udgaver og derfor er skjult for læserne. Den slettes helt, så intet af den bliver stående i historikken.',
      hvordan: 'Først når udgaven er afstemt og publiceret, er posten offentlig — så kan en sletning fortrydes.',
    };
    case 'samme_som_skjult': return {
      hvorfor: 'En anden udgaves registrering af samme person (»samme som«) er nulevende eller privat, så også denne post er skjult for læserne. Den skal derfor slettes helt, også fra historikken.',
      hvordan: 'Er »samme som«-koblingen forkert, så fjern den først — så kan sletningen fortrydes.',
    };
    case 'nyligt_doed': return {
      hvorfor: 'Personen er død inden for de seneste ti år eller kan være det og er derfor skjult for gæster. Skjulte oplysninger skal slettes helt, også fra historikken.',
      hvordan: 'Er personen død for mere end ti år siden, så ret eller tilføj dødsdatoen først — så kan sletningen fortrydes.',
    };
    case 'findes_ikke': return {
      hvorfor: 'Personen findes ikke længere — den er måske allerede slettet.',
      hvordan: 'Genindlæs siden.',
    };
    case 'ukendt': return {
      hvorfor: 'Systemet kunne ikke afgøre, om sletningen kan fortrydes. For en sikkerheds skyld tilbydes kun den fulde sletning.',
      hvordan: 'Hent forhåndsvisningen igen; viser den stadig ingen svar, så brug den fulde sletning.',
    };
  }
}

// SLET_KRAEVER_SLET_HELT: <årsag> fra red_slet_person (personens status ændrede sig mellem forhåndsvisning og klik).
export function sletKraeverSletHelt(message: string): SletAarsag | null {
  const m = /\bSLET_KRAEVER_SLET_HELT\b(?::\s*([a-z_]+))?/.exec(message);
  if (!m) return null;
  return erAarsag(m[1]) ? m[1] : 'ukendt';
}

export function sletKraeverSletHeltTekst(aarsag: SletAarsag): string {
  return `Personen kan ikke længere slettes, så det kan fortrydes — dens status er ændret, siden forhåndsvisningen blev hentet. ${sletAarsagTekst(aarsag).hvorfor} Brug »Slet helt« i stedet. Intet er slettet.`;
}

// #860 R39-56: hvad der spærrer for den fortrydelige sletning, selv om personen er offentlig. Databasen svarer med
// `spaerring` (private.person_slet_spaerring); den fulde sletning kan stadig bruges.
export type SletSpaerring = 'publicering' | 'kildeidentitet' | 'kandidat' | 'import' | 'ukendt';
const SPAERRINGER: readonly SletSpaerring[] = ['publicering', 'kildeidentitet', 'kandidat', 'import'];
const somSpaerring = (v: unknown): SletSpaerring => SPAERRINGER.find((k) => k === v) ?? 'ukendt';

// En database fra før R39-56 har kun sletning_blokeret, og den gælder da altid biografiens udgivelseshistorik.
export function sletSpaerringFraPreview(raw: unknown): SletSpaerring | null {
  const r = (raw && typeof raw === 'object' ? raw : {}) as { sletning_blokeret?: unknown; spaerring?: unknown };
  if (r.spaerring != null) return somSpaerring(r.spaerring);
  if (r.sletning_blokeret !== true) return null;
  return 'spaerring' in r ? 'ukendt' : 'publicering';
}

const SPAERRING_HVORFOR: Record<SletSpaerring, string> = {
  publicering: 'Personens biografi har en udgivelseshistorik, som skal bevares.',
  kildeidentitet: 'Personen er eller har været koblet til en post i en trykt årbog, og koblingen er en del af dokumentationen.',
  kandidat: 'Personen har været foreslået som match til en post i en trykt årbog, og forslaget er en del af dokumentationen.',
  import: 'Personen indgår i en import, og importens afgørelser om personen skal bevares.',
  ukendt: 'Andre oplysninger i databasen bygger på personen.',
};
export function sletSpaerringTekst(spaerring: SletSpaerring): string {
  return `Personen kan ikke slettes, så det kan fortrydes. ${SPAERRING_HVORFOR[spaerring]}`;
}

// Sletningens egne fejl (personen blev spærret mellem forhåndsvisning og klik). NULL = en anden fejl.
export function sletSpaerringFraFejl(message: string): SletSpaerring | null {
  const m = /\bPERSON_SLET_SPAERRET\b(?::\s*([a-z_]+))?/.exec(message);
  if (m) return somSpaerring(m[1]);
  if (/\bPERSON_HAR_NARRATIVE_PUBLICATION_HISTORY\b/.test(message)) return 'publicering';
  if (/\bPERSON_HAR_KILDEIDENTITET\b/.test(message)) return 'kildeidentitet';
  return null;
}
export function sletSpaerringFejlTekst(spaerring: SletSpaerring): string {
  return `${sletSpaerringTekst(spaerring)} Intet er slettet. Kun den fulde sletning (»Slet helt«) er mulig, og den kan ikke fortrydes.`;
}
