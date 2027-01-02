// Dansk tekst for redaktionens ændringer (#552, etape 1): ét sted, der laver »Død rettet« (udført) og »rette død til
// »1761«« (hvad der ville ske, i øvetilstand eller som forslag) ud fra en Change.
// - Udtømmende: Record<Change['art'], …> betyder, at en ny `art` giver en TypeScript-fejl, til den har fået tekst.
// - Id'er, RPC-navne og JSON står aldrig i teksten; de hører til under »Teknisk« i kvitteringen.
// - Værdien tages kun med for oplysningsfelter på højst 80 tegn. Biografi- og historietekst gengives aldrig.
import { feltEtiket } from './redaktionFelter';
import type { Change, RpcCall } from './redaktionWrite';

/** RPC-navn og argumenter som læsbar tekst; vises kun foldet sammen under »Teknisk«. */
export function tekniskKald(call: RpcCall | undefined): string {
  return call ? `rpc ${call.fn}\n${JSON.stringify(call.args, null, 2)}` : '';
}

export type AendringTekst = { udfoert: string; villeGoere: string };

const MAKS_VAERDI = 80;

function stortStart(s: string): string {
  return s.charAt(0).toLocaleUpperCase('da-DK') + s.slice(1);
}
function lilleStart(s: string): string {
  return s.charAt(0).toLocaleLowerCase('da-DK') + s.slice(1);
}

type Art = Change['art'];
// `result` er RPC'ens svar (kun efter en gemt skrivning); de fleste arter bruger det ikke.
type Lav = (c: Change, result?: unknown) => AendringTekst;

const fast = (udfoert: string, villeGoere: string): Lav => () => ({ udfoert, villeGoere });

// Publicering: RPC'en melder, hvor mange personer der faktisk blev afstaget (inkl. familiemedlemmer, der følger med; privatlivsregler kan holde nogle skjult),
// og det er det tal, kvitteringen skal bruge, ikke antallet af valgte. Mangler tallet, står en neutral tekst uden tal.
function personerAfstaaet(result: unknown): number | null {
  const n = (result as { personer_afstaget?: unknown } | null | undefined)?.personer_afstaget;
  return typeof n === 'number' && Number.isInteger(n) && n >= 0 ? n : null;
}
const publicering = (neutral: string, villeGoere: string): Lav => (_c, result) => {
  const n = personerAfstaaet(result);
  return { udfoert: n == null ? neutral : `${n} ${n === 1 ? 'person' : 'personer'} publiceret`, villeGoere };
};

// Oplysningsfelterne: feltets etiket, og værdien når den er kort nok til at stå i en sætning.
function feltEtiketLille(c: Change): string {
  return c.felt ? lilleStart(feltEtiket(c.felt)) : 'oplysningen';
}
function feltEtiketStor(c: Change): string {
  return stortStart(c.felt ? feltEtiket(c.felt) : 'oplysningen');
}
function vaerdiEfter(c: Change, led: string): string {
  const v = typeof c.vaerdi === 'string' ? c.vaerdi.trim() : '';
  if (v === '' || v.length > MAKS_VAERDI) return '';
  return `${led ? ` ${led}` : ''} »${v}«`;
}
const felt = (udfoert: (stor: string, lille: string) => string, villeGoere: (lille: string, v: (led: string) => string) => string): Lav =>
  (c) => ({
    udfoert: udfoert(feltEtiketStor(c), feltEtiketLille(c)),
    villeGoere: villeGoere(feltEtiketLille(c), (led) => vaerdiEfter(c, led)),
  });

function boolPayload(c: Change, noegle: string): boolean | null {
  const v = c.payload?.[noegle];
  return typeof v === 'boolean' ? v : null;
}

const NARRATIV_RECORD: Record<string, [string, string]> = {
  create_draft: ['Kladden til biografien er oprettet', 'oprette en kladde til biografien'],
  save_draft: ['Kladden til biografien er gemt', 'gemme kladden til biografien'],
  discard_draft: ['Kladden til biografien er kasseret', 'kassere kladden til biografien'],
  publish: ['Biografien er publiceret', 'publicere biografien'],
  publish_revision: ['Den rettede biografi er publiceret', 'publicere den rettede biografi'],
  withdraw: ['Biografien er trukket tilbage', 'trække biografien tilbage'],
  withdraw_legacy: ['Den ældre biografi er taget ned', 'tage den ældre biografi ned'],
  revalidate: ['Biografien er kontrolleret igen', 'kontrollere biografien igen'],
};

const TEKSTER: Record<Art, Lav> = {
  // Oplysninger på personer og familier
  fakta: felt((s) => `${s} registreret`, (l, v) => `registrere ${l}${v('')}`),
  opretFakta: felt((s) => `${s} registreret`, (l, v) => `registrere ${l}${v('')}`),
  redigerOplysning: felt((s) => `${s} rettet`, (l, v) => `rette ${l}${v('til')}`),
  retLaesefejl: felt((s) => `Læsefejl i ${lilleStart(s)} rettet`, (l, v) => `rette læsefejlen i ${l}${v('til')}`),
  tilfoejOplysning: felt((_s, l) => `Ny oplysning om ${l} tilføjet`, (l, v) => `tilføje en oplysning om ${l}${v('')}`),
  sletOplysning: fast('Oplysning slettet', 'slette en oplysning'),
  setKonklusion: fast('Gældende oplysning ændret', 'vælge, hvilken oplysning der gælder'),
  // Fjernes en billedoplysning eller markeringen »forældre ukendt«? Det ses på, hvad ændringen rammer.
  tilbagetraekFakta: (c) => c.subjektType === 'media' || c.mediaId != null
    ? { udfoert: 'Billedoplysningen er fjernet', villeGoere: 'fjerne en billedoplysning' }
    : c.subjektType === 'person'
      ? { udfoert: 'Markeringen »forældre ukendt« er fjernet', villeGoere: 'fjerne markeringen »forældre ukendt«' }
      : { udfoert: 'Markering fjernet', villeGoere: 'fjerne markeringen' },
  markerForaeldreUkendt: fast('Forældre markeret som ukendte', 'markere forældrene som ukendte'),
  // Biografi og historier (teksten gengives aldrig)
  narrativ: fast('Teksten er opdateret', 'opdatere teksten'),
  // Kladde, kassering, publicering og tilbagetrækning er fire vidt forskellige ting: teksten følger payload.action.
  narrativRecord: (c) => {
    const handling = typeof c.payload?.action === 'string' ? c.payload.action : '';
    const t = NARRATIV_RECORD[handling];
    return t ? { udfoert: t[0], villeGoere: t[1] } : { udfoert: 'Biografien er opdateret', villeGoere: 'opdatere biografien' };
  },
  fortrydNarrativPublicering: fast('Publiceringen af biografien er fortrudt', 'fortryde publiceringen af biografien'),
  opretStory: fast('Historie oprettet', 'oprette en historie'),
  redigerStory: fast('Historie rettet', 'rette en historie'),
  setStoryStatus: fast('Historiens status ændret', 'ændre historiens status'),
  sletStory: fast('Historie slettet', 'slette en historie'),
  setStoryKilder: fast('Historiens kilder ændret', 'ændre historiens kilder'),
  // Personer
  opretPerson: fast('Person oprettet', 'oprette en person'),
  sletPerson: fast('Person slettet', 'slette personen'),
  sletPersonHelt: fast('Person slettet permanent', 'slette personen permanent'),
  rensNavnILog: fast('Tekst fjernet fra ændringsloggen', 'fjerne teksten fra ændringsloggen'),
  daekKildetekst: fast('Bogens tekst dækket', 'dække bogens tekst'),
  kvitterPersonPurgeFil: fast('Filsletning kvitteret', 'kvittere for sletning af en fil'),
  setPrivat: (c) => {
    const privat = boolPayload(c, 'privat');
    return {
      // Fjernes markeringen, er personen ikke nødvendigvis offentlig (levende personer er fortsat skjult).
      udfoert: privat === null ? 'Privatmarkeringen er ændret' : privat ? 'Personen er gjort privat' : 'Privatmarkeringen er fjernet',
      villeGoere: privat === null ? 'ændre privatmarkeringen' : privat ? 'gøre personen privat' : 'fjerne privatmarkeringen',
    };
  },
  setLevende: (c) => {
    const levende = boolPayload(c, 'levende');
    return {
      udfoert: levende === null ? 'Levende-markeringen er ændret' : levende ? 'Personen er markeret som levende' : 'Personen er markeret som afdød',
      villeGoere: levende === null ? 'ændre levende-markeringen' : levende ? 'markere personen som levende' : 'markere personen som afdød',
    };
  },
  // Forbindelser og familier
  relation: (c) => (c.payload?.objektType === 'coat_of_arms' ? { udfoert: 'Våben sat på personen', villeGoere: 'sætte våbnet på personen' }
    : { udfoert: 'Forbindelse rettet', villeGoere: 'rette en forbindelse' }),
  tilfoejRelation: fast('Forbindelse oprettet', 'oprette en forbindelse'),
  sletRelation: (c) => (c.relationsart === 'embede' ? { udfoert: 'Embede fjernet', villeGoere: 'fjerne et embede' }
    : c.relationsart === 'vaaben' ? { udfoert: 'Våben fjernet fra personen', villeGoere: 'fjerne våbnet fra personen' }
    : c.relationsart === 'ejerforhold' ? { udfoert: 'Ejerforhold fjernet', villeGoere: 'fjerne et ejerforhold' }
      : { udfoert: 'Forbindelse slettet', villeGoere: 'slette en forbindelse' }),
  opretUnion: fast('Familie oprettet', 'oprette en familie'),
  tilfoejBarn: fast('Barn tilføjet', 'tilføje et barn'),
  tilfoejPartner: fast('Ægtefælle tilføjet', 'tilføje en ægtefælle'),
  setFamilieKonfidens: fast('Sikkerheden på familieforbindelsen ændret', 'ændre sikkerheden på familieforbindelsen'),
  sletFamilieLink: fast('Familieforbindelse slettet', 'slette en familieforbindelse'),
  sletFamilie: fast('Forhold fjernet', 'fjerne et forhold'),
  setFamilieType: fast('Forholdets art ændret', 'ændre forholdets art'),
  flytBarn: fast('Barn flyttet til en anden familie', 'flytte et barn til en anden familie'),
  foraeldrePaastand: fast('Udsagn om forældre tilføjet', 'tilføje et udsagn om forældre'),
  vaelgForaeldre: fast('Forældrefamilie valgt', 'vælge forældrefamilie'),
  sammeSom: fast('Personerne er koblet som samme person', 'koble to personer som samme person'),
  fjernSammeSom: fast('Koblingen mellem to personer fjernet', 'fjerne koblingen mellem to personer'),
  ikkeSammeSom: fast('Personerne er markeret som forskellige', 'markere to personer som forskellige'),
  fjernIkkeSammeSom: fast('Markeringen som forskellige personer fjernet', 'fjerne markeringen som forskellige personer'),
  // Udgaver og publicering
  opretKilde: fast('Ny udgave oprettet', 'oprette en ny udgave'),
  publicerPersoner: publicering('Personer publiceret', 'publicere de valgte personer'),
  publicerUdgave: publicering('Udgaven publiceret', 'publicere hele udgaven'),
  // Godser, hverv og steder
  gods: fast('Godsoplysning rettet', 'rette en godsoplysning'),
  hverv: fast('Hverv rettet', 'rette et hverv'),
  opretVaaben: fast('Våben oprettet', 'oprette et våben'),
  opretEstate: fast('Gods oprettet', 'oprette et gods'),
  saetEstate: fast('Gods rettet', 'rette et gods'),
  sammenlaegEstate: fast('Godser lagt sammen', 'lægge to godser sammen'),
  hoererUnder: fast('Godsets tilhørsforhold rettet', 'rette, hvilket gods det hører under'),
  tilfoejEjerforhold: fast('Ejerforhold tilføjet', 'tilføje et ejerforhold'),
  retEjerforhold: fast('Ejerforhold rettet', 'rette et ejerforhold'),
  tilfoejEmbede: fast('Embede tilføjet', 'tilføje et embede'),
  tilfoejNavneform: fast('Skrivemåde af slægtsnavnet tilføjet', 'tilføje en skrivemåde af slægtsnavnet'),
  retEmbede: fast('Embede rettet', 'rette et embede'),
  placerSted: fast('Sted placeret på kortet', 'placere stedet på kortet'),
  placerGods: fast('Gods placeret på kortet', 'placere godset på kortet'),
  opretSted: fast('Sted oprettet', 'oprette et sted'),
  retSted: fast('Sted rettet', 'rette et sted'),
  sammenlaegSted: fast('Steder lagt sammen', 'lægge to steder sammen'),
  flytFaktaSted: fast('Oplysninger flyttet til et andet sted', 'flytte oplysninger til et andet sted'),
  retNavneformDetalje: fast('Stednavnets detalje rettet', 'rette stednavnets detalje'),
  sletSted: fast('Sted slettet', 'slette et ubrugt sted'),
  saetVaaben: fast('Våben ændret', 'ændre våbnet'),
  saetVaabenmaerke: fast('Våbenmærke ændret', 'ændre våbenmærket'),
  // Hændelser og feed
  haendelseStatus: fast('Hændelsens status ændret', 'ændre hændelsens status'),
  setFeedPin: (c) => c.handling === 'pin'
    ? { udfoert: 'Kortet er fastgjort i feedet', villeGoere: 'fastgøre kortet i feedet' }
    : c.handling === 'skjul'
      ? { udfoert: 'Kortet er skjult i feedet', villeGoere: 'skjule kortet i feedet' }
      : { udfoert: 'Feedet opdateret', villeGoere: 'fastgøre eller skjule et kort i feedet' },
  fjernFeedPin: fast('Markeringen i feedet fjernet', 'fjerne markeringen i feedet'),
  // Medier
  uploadMedia: fast('Billede lagt op', 'lægge et billede op'),
  opdaterMedia: fast('Billedets oplysninger rettet', 'rette billedets oplysninger'),
  genopretMedia: fast('Billede genoprettet', 'genoprette et billede'),
  mediaRettigheder: fast('Billedets rettigheder ændret', 'ændre billedets rettigheder'),
  mediaFakta: fast('Billedoplysning ændret', 'ændre en billedoplysning'),
  tilknytMedia: fast('Billede tilknyttet', 'tilknytte et billede'),
  sletMediaRelationUdenEvidens: fast('Billedet frakoblet', 'frakoble billedet'),
  fjernMedia: fast('Billede fjernet', 'fjerne et billede'),
  erstatMediaFil: fast('Billedfil udskiftet', 'udskifte billedfilen'),
  udrensMedia: fast('Billede slettet permanent', 'slette et billede permanent'),
  saetPortraet: fast('Portræt ændret', 'ændre portrættet'),
  // Fortryd og forslag
  fortryd: fast('Ændring fortrudt', 'fortryde en ændring'),
  forslag: fast('Forslag sendt', 'sende et forslag'),
};

/** Alle ændringsarter med tekst (til tests og til at vise, at ingen mangler). */
export const ALLE_ARTER = Object.keys(TEKSTER) as Art[];

export function aendringTekst(c: Change, result?: unknown): AendringTekst {
  return TEKSTER[c.art](c, result);
}
