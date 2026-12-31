// Databasens afvisninger af en skrivning → dansk tekst. Delt af web og mobil (#860 R39-21), så en ny kode kun skal oversættes ét sted.
// Appernes egne filer tager det, der hører til én skærm (steder, biografier, tabt forbindelse), og spørger derefter her.
import { godsFejlTekst } from './ejerforhold';
import { sammeSomFejlTekst } from './sammeSomRetning';
import { sletKraeverSletHelt, sletKraeverSletHeltTekst, sletSpaerringFejlTekst, sletSpaerringFraFejl } from './sletVej';

// red_ret_ocr_paastand's fejlkoder (decisions 2026-11-20). Rækkefølgen betyder intet: ingen kode er præfiks af en anden.
const PAASTAND_FEJL: [string, string][] = [
  ['PAASTAND_ROLLE_FORBUDT', 'Kræver redaktør-rettigheder.'],
  ['PAASTAND_DRIFT', 'Påstanden er ændret siden indlæsning. Genindlæs personen, før du retter.'],
  ['PAASTAND_IKKE_KILDEPAASTAND', 'Kun en importeret kildepåstand kan rettes som læsefejl — redigér din egen oplysning i stedet.'],
  ['PAASTAND_KILDE_DELT', 'Påstanden har flere kilder og kan ikke rettes som én kildes læsefejl.'],
  ['PAASTAND_FAKTATYPE_UGYLDIG', 'Denne slags oplysning kan ikke rettes som læsefejl.'],
  ['PAASTAND_BRUG_KVALITETSARK', 'Personen har et importanker — ret feltet i kvalitetsarket.'],
  ['PAASTAND_VAERDI_UGYLDIG', 'Den nye værdi er ugyldig.'],
  ['PAASTAND_VAERDI_UAENDRET', 'Værdien er uændret — intet at rette.'],
  ['PAASTAND_BINDING_BRYDES', 'Rettelsen ville bryde en bekræftet binding til bogen.'],
];

/** Teksten til redaktøren, eller null, når beskeden er ukendt. Rækkefølgen betyder noget: koderne først, de brede mønstre til sidst. */
export function skriveFejlTekst(message: string): string | null {
  // #860 R39-56: personen blev spærret mellem forhåndsvisning og klik.
  const spaerring = sletSpaerringFraFejl(message);
  if (spaerring) return sletSpaerringFejlTekst(spaerring);
  // Review 37 R37C2-1: red_fortryd_change_set afviser et sæt, der selv er en fortrydelse (HistorikPanel skjuler knappen).
  if (message.includes('FORTRYD_AF_FORTRYDELSE')) return 'En fortrydelse kan ikke selv fortrydes. Gentag i stedet den oprindelige ændring.';
  // #783: en tekst i sættet er fjernet fra ændringsloggen før en fuld sletning.
  if (message.includes('FORTRYD_RENSET')) return 'Kan ikke fortrydes: en tekst i ændringen er fjernet fra loggen.';
  // #746: fortryd af fx en flytning til et sted, der siden er slettet; sletningen skal fortrydes først.
  if (message.includes('FORTRYD_DOED_LINK')) return 'Ændringen kan ikke fortrydes, fordi noget, den peger på, er slettet siden. Fortryd først sletningen.';
  // guard_relation_evidence_delete: fortryd af et tilføjet embede eller ejerforhold ville efterlade rettelsens påstand.
  if (/har evidens og kan ikke slettes direkte/.test(message)) return 'Den er rettet siden. Fortryd rettelsen først, eller fjern den i stedet for at fortryde.';
  if (/^Ukendt assertion\b/.test(message)) return 'Oplysningen findes ikke længere. Hent siden igen.';
  if (message.includes('LEVENDE_UGYLDIG')) return 'Vælg om personen er levende eller afdød.';
  if (message.includes('LEVENDE_UAENDRET')) return 'Personen har allerede den markering. Genindlæs siden for at se den aktuelle tilstand.';
  // Review 37 P11: den simple sletning afviser en person, der (nu) ikke er offentlig.
  const sletHelt = sletKraeverSletHelt(message);
  if (sletHelt) return sletKraeverSletHeltTekst(sletHelt);
  const paastand = PAASTAND_FEJL.find(([kode]) => message.includes(kode));
  if (paastand) return paastand[1];
  // Review 37 D5: fakta-, story- og OCR-RPC'erne afviser date_min > date_max (blok 2 og 3).
  if (message.includes('DATO_INTERVAL_OMVENDT')) return 'Datoerne er i forkert rækkefølge: den tidligste dato ligger efter den seneste.';
  // Review 37 D5b (blok 3): kun de kendte dato-kvalifikatorer (exact, before, after, between, about, floruit, …).
  if (message.includes('DATO_KVALIFIKATOR_UGYLDIG')) return 'Ukendt dato-kvalifikator — brug fx about, before, after, between eller floruit.';
  if (message.includes('VAABEN_EJER_UGYLDIG')) return 'Et våben kan kun høre til slægten eller en linje.';
  if (message.includes('VAABEN_UKENDT')) return 'Våbnet eller ejeren findes ikke.';
  if (message.includes('VAABENMAERKE_IKKE_KOBLET')) return 'Billedet er ikke tilknyttet våbnet — tilknyt det først.';
  // Review 37 S4 (blok 3): et billede afbilder kun en person, et gods, et våben, en linje, en familie eller et sted.
  if (message.includes('AFBILDET_RETNING_UGYLDIG')) return 'Et billede kan kun afbilde en person, et gods, et våben, en linje, en familie eller et sted.';
  // Review 37 S6 (ceremoni 1): red_suggest-lofterne.
  if (message.includes('FORSLAG_FOR_STORT')) return 'Forslaget er for stort — teksten må højst fylde 40.000 tegn (kilde og note 4.000).';
  // Billedtypen er en kontrolleret ordliste (vocab 'media_slags', spec 2026-11-25-media-slags-ordliste).
  if (message.includes('MEDIA_SLAGS_UKENDT')) return 'Ukendt billedtype — vælg portræt, våben, segl, medalje, gods eller dokument.';
  if (message.includes('FORSLAG_UKENDT_SUBJEKTTYPE')) return 'Forslaget gælder en ukendt slags ting og kan ikke gemmes.';
  // Godsfunktionerne (#471) kaster »KODE: forklaring på dansk« — vis forklaringen uden koden.
  const gods = godsFejlTekst(message);
  if (gods) return gods;
  const sammeSom = sammeSomFejlTekst(message);
  if (sammeSom) return sammeSom;
  if (message.includes('Navn er påkrævet')) return 'Personen skal have et navn.';
  if (/Ugyldigt køn/.test(message)) return 'Vælg køn blandt mand, kvinde eller ukendt.';
  if (/kun redaktion/i.test(message)) return 'Kræver redaktør-rettigheder.';
  if (/medie med samme indhold findes allerede/i.test(message)) return "Billedet findes allerede i biblioteket — brug 'Tilknyt eksisterende' i stedet.";
  if (/allerede tilknyttet dette subjekt/i.test(message)) return 'Mediet er allerede tilknyttet dette subjekt.';
  if (/kan kun erstatte filen på et klart medie/i.test(message)) return 'Filen kan kun erstattes på et klart medie.';
  if (/filen er identisk med den nuværende/i.test(message)) return 'Filen er identisk med den nuværende — ingen ændring.';
  if (/kan kun udrense et fjernet medie/i.test(message)) return 'Mediet skal først fjernes (papirkurven), før det kan udrenses.';
  if (/har tilknytninger og kan ikke udrenses/i.test(message)) return 'Mediet har tilknytninger — fjern dem, før det udrenses.';
  if (/nævnt i narrativer og kan ikke udrenses/i.test(message)) return 'Mediet er nævnt i narrativer — redigér omtalerne ud, før det udrenses.';
  if (/ikke tilknyttet personen/i.test(message)) return 'Mediet er ikke tilknyttet personen — tilknyt det først.';
  if (/har rettighedsdokumentation \(fakta\) og kan ikke udrenses/i.test(message)) return 'Mediet har rettighedsdokumentation — fjern den, før det udrenses.';
  if (/er subjekt for en story og kan ikke udrenses/i.test(message)) return 'Mediet bruges som subjekt for en story — flyt eller slet storyen, før det udrenses.';
  if (/har et tilknyttet narrativ og kan ikke udrenses/i.test(message)) return 'Mediet har et tilknyttet narrativ — slet narrativet, før det udrenses.';
  if (/har noter og kan ikke udrenses/i.test(message)) return 'Mediet har noter — fjern dem, før det udrenses.';
  if (/har forslag i kø og kan ikke udrenses/i.test(message)) return 'Mediet har forslag i kø — afvis eller godkend dem, før det udrenses.';
  if (/kunne ikke udrenses.*tilstanden ændrede sig undervejs/i.test(message)) return 'Mediet kunne ikke udrenses, fordi tilstanden ændrede sig undervejs — prøv igen.';
  if (/media\s+\S+\s+findes ikke/i.test(message)) return 'Mediet findes ikke længere — det er formentlig allerede slettet af en anden redaktør.';
  if (/storage-sti er påkrævet/i.test(message)) return 'Der mangler en storage-sti til filen.';
  if (/sha256 er påkrævet/i.test(message)) return 'Der mangler en sha256-værdi for filen.';
  if (/duplicate key|unique/i.test(message)) return 'Findes allerede.';
  if (/not configured|ikke konfigureret/i.test(message)) return 'Ingen forbindelse til basen.';
  if (/kan kun genoprette et fjernet medie/i.test(message)) return 'Mediet kan kun genoprettes, når det er fjernet.';
  if (/slags kan ikke ryddes/i.test(message)) return 'Slags kan ikke ryddes.';
  if (/afbildet skal gå person.*media|person kan ikke stå på objekt-siden|gdpr-gating/i.test(message)) {
    return 'En person skal stå på subjekt-siden ved billedtilknytning.';
  }
  // #397: Postgres' egne faste tekster (40P01, 55P03, 57014). Hele teksten til sidst i beskeden, evt. efter »…: «.
  // Der loves ikke, at intet er gemt: submitChange kan bestå af flere kald (upload, varianter, bekræftelse).
  if (/(^|: )(deadlock detected$|canceling statement due to lock timeout$|could not obtain lock on )/.test(message)) {
    return 'En anden ændring var i gang samtidig. Prøv igen om lidt. Var du ved at gemme, så genindlæs først og se, hvad der kom med.';
  }
  if (/(^|: )canceling statement due to statement timeout$/.test(message)) {
    return 'Databasen var for længe om at svare. Prøv igen om lidt. Var du ved at gemme, så genindlæs først og se, hvad der kom med.';
  }
  return null;
}
