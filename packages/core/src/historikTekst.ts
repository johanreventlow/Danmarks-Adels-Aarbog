// Historikken som almindeligt dansk — ren logik uden DOM/RN, delt af web og mobil. Én linje (`red_historik`s
// `linjer`) bliver én sætning; et sæt bliver en overskrift, resten af linjerne og antallet af skjulte linjer.
// Ingen værdi afkortes eller gættes. `null` i foer/efter kan betyde »skjult« (ikke »tom«), så der skrives aldrig
// »fjernet« eller »tom« på det grundlag; undtagen punktets bredde og længde, som databasen aldrig skjuler. Drifttesten holder HISTORIK_FELTNAVN i trit med `private.historik_linjer_for`.
import { faktaTypeNavn } from './faktaVisning';
import type { HistorikLinje, HistorikSaet, Tekstpublicering } from './fortrydelse';

/** Danske navne på kolonner og felter, som historikken kan nævne (nøgle = `felt`). */
export const HISTORIK_FELTNAVN: Readonly<Record<string, string>> = {
  levende: 'levende',
  privat: 'privat',
  staged: 'kladde',
  koen: 'køn',
  linje: 'linje',
  nr: 'nummer',
  slaegtled_lokal: 'slægtled (lokalt)',
  slaegtled_gennem: 'slægtled (gennem)',
  slaegt_id: 'slægt',
  lineage_id: 'linje',
  faktatype: 'type',
  status: 'status',
  rolle: 'rolle',
  konfidens: 'sikkerhed',
  erhvervelsesmaade: 'erhvervelsesmåde',
  type: 'type',
  ordinal: 'rækkefølge',
  navn: 'navn',
  lat: 'bredde',
  lon: 'længde',
  koord_sikkerhed: 'sikkerhed på placeringen',
  wikidata_qid: 'Wikidata-id',
  parent_id: 'overordnet sted',
  navneform: 'navneform',
  slags: 'slags',
  sted_id: 'sted',
  godssted_id: 'godssted',
  titel: 'titel',
  dato: 'dato',
  periode: 'periode',
  tekst: 'tekst',
};

const SLAGS_NAVN: Readonly<Record<string, string>> = {
  person: 'personen',
  relation: 'forbindelse',
  familie: 'familieforbindelse',
  sted: 'sted',
  gods: 'gods',
  organisation: 'organisation',
  billede: 'billede',
  kilde: 'kilde',
  vaaben: 'våben',
  linje: 'linje',
  slaegt: 'slægt',
  tekst: 'tekst',
};

/** Roller og erhvervelsesmåder, der er gemt som koder. Forbindelsen ses fra begge ender, og linjen
 *  siger ikke hvilken, så ordet må ikke angive en retning (»tilhørsforhold«, ikke »hører under«). Alt andet (bogens embeder) vises, som det står. */
const KODE_ORD: ReadonlyMap<string, string> = new Map([
  ['samme_som', 'samme person'],
  ['ikke_samme_som', 'ikke samme person'],
  ['hører_under', 'tilhørsforhold'],
  ['sammenlagt_i', 'sammenlagt'],
  ['gren_af', 'gren'],
  ['henviser_til', 'henvisning'],
  ['fejlpost_af', 'fejlpost'],
  ['emne_for', 'emne'],
  ['skabt_af', 'ophav'],
  ['vaaben', 'våben'],
  ['vaaben_personligt', 'våben, kun personen'],
  ['adopteret_barn', 'adopteret barn'],
  ['knyttet_til_ejendom', 'knyttet til ejendom'],
]);
const KODE_FELTER: ReadonlySet<string> = new Set(['rolle', 'erhvervelsesmaade']);
const ord = (kode: string | null): string | null => (kode === null ? null : KODE_ORD.get(kode) ?? kode);

const vaerdi = (v: string): string => (v === 'true' ? 'ja' : v === 'false' ? 'nej' : v);

/** Det, linjen handler om: faktatypen (småt), eller slagsets ord. */
function emne(l: HistorikLinje): string | null {
  if (l.slags === 'oplysning') return l.om ? faktaTypeNavn(l.om).toLowerCase() : 'en oplysning';
  return SLAGS_NAVN[l.slags] ?? null;
}

/** `foer → efter`, eller den halve form, når kun den ene side kendes (den anden kan være skjult). */
function ændring(l: HistorikLinje, bool: boolean): string {
  const f = l.foer === null ? null : bool ? vaerdi(l.foer) : l.foer;
  const e = l.efter === null ? null : bool ? vaerdi(l.efter) : l.efter;
  // Ens tekst er ikke »uændret«: kilden, en skjult tekst eller posten bag navnet kan være skiftet; linjen siger ikke hvilken.
  if (f !== null && e !== null) return f === e ? `${f} (vises ens før og efter)` : `${f} → ${e}`;
  if (f !== null) return `var ${f}`;
  if (e !== null) return `nu ${e}`;
  return '';
}

/** Felter, der er rækkens eget navn: ved oprettelse og sletning er værdien nok. */
const EGET_NAVN: ReadonlySet<string> = new Set(['navn', 'titel', 'navneform']);

const verbum = (l: HistorikLinje): string => (l.op === 'INSERT' ? 'Tilføjede' : l.op === 'DELETE' ? 'Slettede' : 'Rettede');
const erForbindelse = (l: HistorikLinje): boolean => l.slags === 'relation' || l.slags === 'familie';
/** Forbindelsens modpart og rolle, så vidt de er kendt. */
const hvem = (modpart: string | null, rolle: string | null): string => [modpart, ord(rolle)].filter((x) => x !== null).join(', ');

const PUNKT = { sat: 'Satte punktet på kortet', flyttet: 'Flyttede punktet på kortet', fjernet: 'Fjernede punktet på kortet' } as const;
const PUNKT_TEKSTER: ReadonlySet<string> = new Set(Object.values(PUNKT));

export function historikLinje(l: HistorikLinje, somEmbede = false): string {
  // Et embede er en forbindelse i databasen; kun sættets handling siger, hvad det er.
  const noun = somEmbede && l.slags === 'relation' ? 'embede' : emne(l);
  if (noun === null) return 'Ændring';
  if (l.slags === 'sted' && (l.felt === 'lat' || l.felt === 'lon') && l.op === 'UPDATE') {
    return l.foer === null && l.efter !== null ? PUNKT.sat : l.foer !== null && l.efter === null ? PUNKT.fjernet : PUNKT.flyttet;
  }
  if (l.slags === 'person' && l.felt === 'staged' && l.op === 'UPDATE' && l.foer === 'true' && l.efter === 'false') return 'Publicerede personen';
  if (l.felt === 'tekst') return tekstLinje(l, noun);
  // Selve rækken (værdien, forbindelsen): felt er målets eget navn. Alt andet er en kolonne på den.
  if (l.om !== null && l.felt === l.om) {
    if (l.slags === 'oplysning') return oplysningRaekke(l, noun);
    if (erForbindelse(l)) return forbindelseRaekke(l, noun);
  }
  return kolonne(l, noun);
}

/** Intet at vise ud over, at der er en tekst: »ændret« passer kun ved UPDATE. */
function tekstLinje(l: HistorikLinje, noun: string): string {
  if (l.slags === 'tekst') return l.op === 'INSERT' ? 'Tekst tilføjet' : l.op === 'DELETE' ? 'Tekst slettet' : 'Tekst ændret';
  const navne = erForbindelse(l) ? hvem(l.modpart, l.om) : '';
  if (l.op === 'UPDATE') return `${verbum(l)} ${noun}${navne ? ` (${navne})` : ''}: tekst ændret`;
  return `${verbum(l)} ${noun}${navne ? `: ${navne}` : ''}`;
}

function oplysningRaekke(l: HistorikLinje, noun: string): string {
  if (l.op !== 'UPDATE') {
    const v = l.op === 'INSERT' ? l.efter : l.foer;
    return v !== null ? `${verbum(l)} ${noun}: ${v}` : `${verbum(l)} ${noun}`;
  }
  const d = ændring(l, false);
  if (l.foer !== null && l.efter !== null) return `Rettede ${noun}: ${d}`;
  return d ? `Rettede ${noun} (${d})` : `Rettede ${noun}`;
}

/** Ved en flytning er modparten selv værdien; så nævnes den ikke også i parentesen. */
function forbindelseRaekke(l: HistorikLinje, noun: string): string {
  const navne = hvem(l.modpart, l.om);
  if (l.op !== 'UPDATE') {
    const v = l.op === 'INSERT' ? l.efter : l.foer;
    const tillæg = v !== null && v !== l.modpart ? ` (${v})` : '';
    return `${verbum(l)} ${noun}: ${navne}${tillæg}`;
  }
  const d = ændring(l, false);
  if (!d) return `Rettede ${noun} (${navne})`;
  const gentaget = l.modpart === l.foer || l.modpart === l.efter;
  return `Rettede ${noun} (${gentaget ? ord(l.om) : navne}): ${d}`;
}

/** En kolonne på et mål: en forbindelse nævnes med sin modpart og rolle, når de er kendt. */
function kolonne(raa: HistorikLinje, noun: string): string {
  const l = KODE_FELTER.has(raa.felt) ? { ...raa, foer: ord(raa.foer), efter: ord(raa.efter) } : raa;
  const feltNavn = HISTORIK_FELTNAVN[l.felt];
  if (feltNavn === undefined) return `Ændring af ${noun}`;
  const navne = erForbindelse(l) ? hvem(l.modpart, l.om) : '';
  const maal = navne ? `${noun} (${navne})` : noun;
  const egetNavn = l.op !== 'UPDATE' && EGET_NAVN.has(l.felt) && l.slags !== 'oplysning' && !erForbindelse(l);
  const hvad = l.slags === 'person' ? feltNavn : egetNavn ? maal : `${maal}, ${feltNavn}`;
  // Ved oprettelse og sletning er der kun én side; »nu«/»var« hører til en rettelse.
  const enkelt = l.op === 'INSERT' ? l.efter : l.foer;
  const d = l.op === 'UPDATE' ? ændring(l, true) : enkelt === null ? '' : vaerdi(enkelt);
  return d ? `${verbum(l)} ${hvad}: ${d}` : `${verbum(l)} ${hvad}`;
}

/** Sætningen for hver værdi i CHECK'en `narrative_publication_event_event_type_check` (drifttest). */
export const HISTORIK_TEKSTHAENDELSER: Readonly<Record<string, string>> = {
  published: 'Tekst publiceret',
  published_revision: 'Tekst publiceret',
  withdrawn: 'Tekst taget ned',
  legacy_withdrawn: 'Tekst taget ned',
  reversal: 'Publicering af tekst fortrudt',
  baseline: 'Ændring af tekst',
  draft_created: 'Ændring af tekst',
  draft_updated: 'Ændring af tekst',
  draft_discarded: 'Ændring af tekst',
  revalidated: 'Ændring af tekst',
  legacy_migrated: 'Ændring af tekst',
};

/** Sætningen for et sæt uden linjer, fx når kun en tabel uden for historikkens feltliste er ændret. Drifttesten kræver én
 *  pr. handling; udgivelserne tæller personer (`publiceretSaetning`). Kan en handling både sætte og fjerne, står der »Ændrede«. */
export const HISTORIK_HANDLINGER: Readonly<Record<string, string>> = {
  kort_placer_gods: 'Satte et gods på kortet',
  kort_placer_sted: 'Ændrede et steds placering på kortet',
  red_bekraeft_media_upload: 'Færdiggjorde upload af et billede',
  red_edit_oplysning: 'Rettede en oplysning',
  red_erstat_media_fil: 'Erstattede en billedfil',
  red_fjern_feed_pin: 'Fjernede en redaktionel markering i feedet',
  red_fjern_ikke_samme_som: 'Fjernede markeringen »ikke samme person«',
  red_fjern_media: 'Fjernede et billede',
  red_fjern_samme_som: 'Fjernede markeringen »samme person«',
  red_flyt_barn: 'Flyttede et barn til en anden familie',
  red_genopret_media: 'Genoprettede et billede',
  red_hoerer_under: 'Tilføjede, hvad et gods hører under',
  red_ikke_samme_som: 'Markerede to personer som ikke samme person',
  red_kopier_ejerforhold: 'Kopierede et ejerforhold',
  red_opdater_media: 'Rettede oplysninger om et billede',
  red_opret_estate: 'Oprettede et gods',
  red_opret_fakta: 'Tilføjede en oplysning',
  red_opret_kilde: 'Oprettede en kilde',
  red_opret_person: 'Oprettede en person',
  red_opret_story: 'Oprettede en historie',
  red_opret_union: 'Oprettede en familie',
  red_opret_vaaben: 'Oprettede et våben',
  red_rediger_story: 'Rettede en historie',
  red_relation: 'Tilføjede en forbindelse',
  red_ret_ejerforhold: 'Rettede et ejerforhold',
  red_ret_embede: 'Rettede et embede',
  red_ret_ocr_felt: 'Tog stilling til en mulig læsefejl fra bogen',
  red_ret_ocr_paastand: 'Rettede en læsefejl fra bogen',
  red_saet_estate: 'Rettede et gods',
  red_saet_portraet: 'Ændrede valget af portræt',
  red_saet_vaaben: 'Ændrede valget af våben',
  red_saet_vaabenmaerke: 'Ændrede valget af våbenmærke',
  red_samme_som: 'Markerede to personer som samme person',
  red_sammenlaeg_estate: 'Lagde to godser sammen',
  red_set_familie_konfidens: 'Ændrede sikkerheden på en familieforbindelse',
  red_set_familie_ordinal: 'Ændrede rækkefølgen i en familie',
  red_set_familie_type: 'Ændrede forholdets art',
  red_set_feed_pin: 'Ændrede en redaktionel markering i feedet',
  red_set_haendelse_status: 'Ændrede en hændelses status',
  red_set_koen: 'Rettede en persons køn',
  red_set_konklusion: 'Bekræftede eller ændrede en konklusion',
  red_set_levende: 'Ændrede, om en person er levende',
  red_set_media_rettigheder: 'Ændrede rettigheder eller synlighed for et billede',
  red_set_privat: 'Ændrede, om en person er privat',
  red_set_story_kilder: 'Ændrede kilderne til en historie',
  red_set_story_status: 'Ændrede en histories status',
  red_slet_familie: 'Fjernede et forhold',
  red_slet_familie_link: 'Slettede en familieforbindelse',
  red_slet_medierelation_uden_evidens: 'Fjernede et billedes tilknytning',
  red_slet_oplysning: 'Slettede en oplysning',
  red_slet_relation: 'Slettede en forbindelse',
  red_slet_sted: 'Slettede et sted',
  red_slet_story: 'Slettede en historie',
  red_tilbagetraek_fakta: 'Trak en oplysning tilbage',
  red_tilfoej_barn: 'Tilføjede et barn',
  red_tilfoej_ejerforhold: 'Tilføjede et ejerforhold',
  red_tilfoej_embede: 'Tilføjede et embede',
  red_tilfoej_foraeldre_paastand: 'Tilføjede en oplysning om forældre',
  red_tilfoej_navneform: 'Tilføjede en skrivemåde af et slægtsnavn',
  red_tilfoej_oplysning: 'Tilføjede en oplysning',
  red_tilfoej_partner: 'Tilføjede en partner',
  red_tilfoej_relation: 'Tilføjede en forbindelse',
  red_udrens_media: 'Slettede et billede endeligt',
  red_upload_media: 'Uploadede et billede',
  red_upsert_fakta: 'Ændrede en oplysning',
  red_upsert_narrativ: 'Ændrede en tekst eller dens sidetal',
  red_vaelg_foraeldre: 'Valgte, hvilke forældre der gælder',
  sted_flyt_fakta: 'Knyttede oplysninger til et sted eller stednavn',
  sted_navneform_detalje: 'Rettede detaljen til et stednavn',
  sted_opret: 'Oprettede et sted',
  sted_ret: 'Rettede et sted',
  sted_sammenlaeg: 'Lagde to steder sammen',
};

const STILLE_TEKST = 'Ændring af tekst';

/** Den teksthændelse, sættet vises og fortrydes som: den fortrydelige, ellers den, der siger mest om, hvad der skete. */
export function vistTekstpublicering(s: Pick<HistorikSaet, 'tekstpublicering'>): Tekstpublicering | undefined {
  const alle = s.tekstpublicering;
  return alle.find((p) => p.kan_fortrydes)
    ?? alle.find((p) => (HISTORIK_TEKSTHAENDELSER[p.event_type] ?? STILLE_TEKST) !== STILLE_TEKST)
    ?? alle[0];
}

function saetSaetning(s: HistorikSaet): string {
  const tekst = vistTekstpublicering(s);
  if (tekst) return HISTORIK_TEKSTHAENDELSER[tekst.event_type] ?? STILLE_TEKST;
  if (s.reverterer_id !== null) return 'Fortrydelse af en tidligere ændring';
  if (s.handling === null) return 'Samlet ændring';
  if (s.handling === 'red_publicer_personer' || s.handling === 'red_publicer_udgave') return publiceretSaetning(s);
  return HISTORIK_HANDLINGER[s.handling] ?? 'Ændring';
}

/** Kildens egen historik har ingen linjer ved publicering; antallet læses af sættets person-poster. */
function publiceretSaetning(s: HistorikSaet): string {
  const n = s.poster.filter((p) => p.type === 'person').length;
  if (n === 0) return 'Publicerede personer';
  return `Publicerede ${n} ${n === 1 ? 'person' : 'personer'}`;
}

/** Et slettet sted (#746): stedet er overskriften. Rækkerne er stedet og dets navneformer; et skjult navn nævnes ikke. */
function sletStedTekst(s: HistorikSaet): { overskrift: string; linjer: string[]; flere: number } {
  const navn = s.linjer.find((l) => l.felt === 'navn')?.foer ?? null;
  const linjer = s.linjer.flatMap((l) => (l.felt === 'navneform' && l.foer !== null ? [`Slettede navneform: ${l.foer}`] : []));
  return { overskrift: navn === null ? 'Slettede et sted' : `Slettede sted: ${navn}`, linjer, flere: Math.max(0, s.antal_linjer - 1 - linjer.length) };
}

/** En rettelses linje uden ny værdi: konklusionen er flyttet, og den nævner rollen fra før. */
const kunValgt = (l: HistorikLinje): boolean => l.op === 'UPDATE' && l.felt === l.om && l.foer === l.efter;

export function historikTekst(s: HistorikSaet): { overskrift: string; linjer: string[]; flere: number } {
  if (s.handling === 'red_slet_sted') return sletStedTekst(s);
  const embede = s.handling === 'red_tilfoej_embede' || s.handling === 'red_ret_embede';
  // Linjen uden ny værdi udelades kun, når andre linjer siger, hvad der skete.
  const oplysende = embede ? s.linjer.filter((l) => !kunValgt(l)) : s.linjer;
  const tekster: string[] = [];
  for (const l of oplysende.length > 0 ? oplysende : s.linjer) {
    const t = historikLinje(l, embede);
    // Bredde og længde i samme sæt er ét punkt; et fjernet embedes skjulte linjer lyder ens.
    if ((embede || PUNKT_TEKSTER.has(t)) && tekster.includes(t)) continue;
    tekster.push(t);
  }
  const flere = Math.max(0, s.antal_linjer - s.linjer.length);
  if (tekster.length === 0) return { overskrift: saetSaetning(s), linjer: [], flere };
  return { overskrift: tekster[0], linjer: tekster.slice(1), flere };
}
