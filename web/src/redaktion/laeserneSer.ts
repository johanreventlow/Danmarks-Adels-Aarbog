// Hvad læserne ser af redaktionens oplysninger (#552). Læserne har ingen samlet visning: de ser én udgave ad gangen, og
// leveår, navn og titel øverst følger personens rækker og ikke den valgte udgave. Alt regnes på det grundlag, gæster har:
// redaktøren får også fakta fra rækker, gæster ikke kan se.
import { byggRedaktionsLinjer, byggUdgaveFakta, byggUdgaveVaelger, erBesiddelse, faktaLinjeVaerdi, faktaVaerdierEns, godserTilVisning, INTERNE_ID_NOEGLER, kildeopslagIder, periodeTekst, LAESER_TEKST, laeserVirkning, leveaarForGruppe, medNyPaastand, ogsaaPaaSiden, redaktionensPaaSiden, sesPaaSiden,
  udgaverKunMedStedfakta, udgaverMedFakta, visningForFoedtISlaegten, visningsFaktum, type LaeserVirkning, type LivsRaekke, type NyPaastand, type RedaktionsLinje, type Rettemaal, type Udgave, type UdgaveFaktaInput, type UdgaveFaktaVisning } from '@daa/core';
import type { PersonDetailData } from '../data/public';
import type { PersonRelation } from '../data/redaktionRead';
import type { PersonStatus } from './samletData';

type Raekke = UdgaveFaktaInput['rows'][number];
type BioVersioner = PersonDetailData['bioVersions'];

/** Udgaverne i læserens vælger, og den, siden åbner på (null = ingen kendt udgave: alt vises som én). */
export function laeserensUdgaver(input: UdgaveFaktaInput | null, bioVersions: BioVersioner, udgaver: Udgave[]): { chips: { sourceId: string; label: string }[]; standard: string | null } {
  const v = byggUdgaveVaelger(bioVersions, udgaver, input ? udgaverMedFakta(input) : [], input ? udgaverKunMedStedfakta(input) : []);
  const kendt = (id: string | undefined) => udgaver.some((u) => u.sourceId === id);
  const standard = v.chips[v.standard]?.sourceId;
  return { chips: v.chips.filter((c) => kendt(c.sourceId)).map(({ sourceId, label }) => ({ sourceId, label })), standard: kendt(standard) ? standard : null };
}

/** Rækkerne, gæster kan se. Som databasens person_offentlig: er én af personens rækker levende, uoplyst eller privat, er de
 *  alle skjult; »ikke publiceret« skjuler kun sin egen række. Databasens eget svar (`skjult`) gælder altid. */
export function synligeRaekker(status: PersonStatus[]): string[] {
  if (status.some((s) => s.levende !== false || s.privat)) return [];
  return status.filter((s) => !s.upubliceret && !s.skjult).map((s) => s.id);
}

export type LaeserGrundlag = {
  input: UdgaveFaktaInput; egne: ReadonlySet<string>;
  raekker: LivsRaekke[]; // den nyeste synlige først
  udgaver: Udgave[]; // dem, læserne kan vælge
  standard: string | null; // den, siden åbner på
};

/** Personen, som gæster får den; null = de kan ikke se personen. Også grundlaget for, hvad et nyt svar vil betyde for læserne. */
export function laeserGrundlag(a: { input: UdgaveFaktaInput; bioVersions: BioVersioner; raekker: LivsRaekke[]; status: PersonStatus[];
  udgaver: Udgave[]; egne: ReadonlySet<string> }): LaeserGrundlag | null {
  const synlige = new Set(synligeRaekker(a.status));
  const raekker = a.raekker.filter((r) => synlige.has(r.id));
  if (!raekker.length) return null;
  const input = { ...a.input, rows: a.input.rows.filter((r) => synlige.has(String(r.person_id))) };
  const { chips, standard } = laeserensUdgaver(input, a.bioVersions.filter((v) => !v.kunRedaktion), a.udgaver);
  return { input, egne: a.egne, raekker, standard, udgaver: a.udgaver.filter((u) => chips.some((c) => c.sourceId === u.sourceId)) };
}

/** Linjernes værdier, som læserne ser dem. »Kun i …« har ingen nøgle hos læseren, men står i samme orden som redaktionens. */
function laesernesVaerdier(linjer: RedaktionsLinje[], v: UdgaveFaktaVisning, foedtISlaegten: boolean): Map<string, string> {
  const kunI = v.kunI.flatMap((k) => k.vaerdier);
  return new Map([
    ...v.linjer.map((l): [string, string] => [l.noegle, faktaLinjeVaerdi(foedtISlaegten ? { ...l, fornavne: undefined } : l)]),
    ...linjer.filter((l) => l.kunI).map((l, i): [string, string] => [l.noegle, kunI[i]]),
  ]);
}

const paaLinjen = (m: Rettemaal) => m.rolle === 'linje' || m.rolle === 'kun-i';
type Egen = { personId: string; factId: string; assertionId: string };
// Samme oplysning kan stå på flere rækker (én pr. udgave): alle tæller med.
const egneBag = (l: RedaktionsLinje): Egen[] => l.maal.filter((m) => m.egen && paaLinjen(m) && m.valgtAssertionId !== null)
  .map((m) => ({ personId: m.personId, factId: m.factId, assertionId: m.valgtAssertionId! }));

const UVIST = 'Det kan ikke ses her, hvad læserne ser';
// Kunne opslaget af de uregistrerede kilder ikke hentes, vides det ikke, om siden viser disse påstande som redaktionens.
const uvist = (g: LaeserGrundlag, rows: Raekke[]): boolean => g.input.kildeopslagFejlet === true && kildeopslagIder(rows).length > 0;

// Faktalisten i én udgave: står oplysningens faktum der, og med hvilken værdi (null = kun som note ved en anden udgaves linje)?
function iFaktalisten(egne: Egen[], g: LaeserGrundlag, udgave: string | null): { vaerdi: string | null } | null {
  // redaktionens oplysninger står i alle udgaver, under bogens ord eller som deres egen linje
  const redaktionens = redaktionensPaaSiden(g.input, udgave);
  const vist = egne.find((e) => redaktionens.has(e.factId));
  if (vist) return { vaerdi: redaktionens.get(vist.factId)! };
  // resten er navne og det, redaktionen har skrevet som en bogs egne ord
  const linjer = byggRedaktionsLinjer(g.input, udgave, g.egne);
  const rammer = (l: RedaktionsLinje, test: (m: Rettemaal, e: Egen) => boolean) =>
    l.visesForLaesere && l.maal.some((m) => egne.some((e) => e.factId === m.factId && test(m, e)));
  const linje = linjer.find((l) => rammer(l, paaLinjen));
  if (linje) return { vaerdi: laesernesVaerdier(linjer, byggUdgaveFakta(g.input, udgave), g.input.foedtISlaegten === true).get(linje.noegle) ?? null };
  return linjer.some((l) => rammer(l, (m, e) => m.vistAssertionId === e.assertionId)) ? { vaerdi: null } : null;
}

// Rækkens viste navn, titel, fødsel eller død. Databasen viser kun en afklaret konklusion.
function vistPaaRaekken(g: LaeserGrundlag, personId: string, faktatype: string): string | null {
  const id = visningsFaktum(g.input.rows, personId, faktatype);
  const dato = faktatype === 'fødsel' || faktatype === 'død';
  const valgt = g.input.rows.find((r) => String(r.fact_id) === id && r.chosen && r.conclusion_status === 'afklaret');
  return id !== undefined && (dato ? valgt?.date_raw : valgt?.vaerdi_tekst) ? id : null;
}

// Står en af oplysningerne i årene? Årene tages fra én række.
function iLeveaarene(egne: Egen[], faktatype: string, g: LaeserGrundlag): 'ja' | 'maaske' | null {
  const { aar, kildeId } = leveaarForGruppe(g.raekker);
  const her = egne.filter((e) => e.personId === kildeId);
  if (!aar || !her.length) return null;
  const kun = (felt: 'foedt' | 'doed' | 'floruit') => leveaarForGruppe(g.raekker.map((r) =>
    ({ id: r.id, foedt: null, doed: null, floruit: null, ...(r.id === kildeId ? { [felt]: r[felt] } : {}) }))).aar;
  if (faktatype === 'fødsel' || faktatype === 'død') {
    const vist = vistPaaRaekken(g, kildeId, faktatype);
    return her.some((e) => e.factId === vist) && kun(faktatype === 'død' ? 'doed' : 'foedt') !== '' ? 'ja' : null;
  }
  // »Nævnes …« er spændet over rækkens øvrige daterede oplysninger; om netop denne flytter det, kan ikke ses her
  const dateret = g.input.rows.some((r) => her.some((e) => e.assertionId === String(r.assertion_id)) && r.conclusion_status === 'afklaret' && (r.date_min || r.date_max));
  return dateret && kun('floruit') === aar ? 'maaske' : null;
}

// Navnet øverst er den nyeste rækkes; titlen er den første rækkes, der har en (den nyeste, derefter efter id, som collapseSameAs).
function oeverst(egne: Egen[], faktatype: string, g: LaeserGrundlag): string | null {
  if (faktatype !== 'navn' && faktatype !== 'titel') return null;
  const [nyeste, ...andre] = g.raekker.map((r) => r.id);
  const ider = faktatype === 'navn' ? [nyeste] : [nyeste, ...andre.sort()];
  const brugt = ider.map((id) => vistPaaRaekken(g, id, faktatype)).find((id) => id !== null);
  if (!egne.some((e) => e.factId === brugt)) return null;
  return faktatype === 'navn' ? 'i navnet øverst' : 'ved navnet øverst';
}

/** Hvad siden kan sige om læserne og linjen. `raaMaerke` = »Vises ikke for læserne«. `udgave`: den ene udgave, redaktøren ser på;
 *  undefined = den, læsernes side åbner på. */
export function laeserTekster(l: RedaktionsLinje, g: LaeserGrundlag | null, foedtISlaegten: boolean, udgave?: string): { raaMaerke: boolean; tekster: string[] } {
  // Som visningForFoedtISlaegten: for en person født i slægten viser ingen udgave fødenavnet.
  const udenRaekke = foedtISlaegten && l.faktatype === 'fødenavn';
  const egne = egneBag(l);
  if (!egne.length) return { raaMaerke: udenRaekke, tekster: [] };
  if (!g) return { raaMaerke: true, tekster: [] };
  if (!udenRaekke && uvist(g, g.input.rows.filter((r) => egne.some((e) => e.assertionId === String(r.assertion_id))))) return { raaMaerke: false, tekster: [UVIST] };
  const kanVaelges = udgave === undefined || g.udgaver.some((u) => u.sourceId === udgave);
  const vist = udenRaekke || !kanVaelges ? null : iFaktalisten(egne, g, udgave ?? g.standard);
  if (vist) {
    // Ser redaktøren på en anden udgave end den, siden åbner på, ser læserne kun værdien, når de vælger den.
    const valgt = udgave !== undefined && udgave !== g.standard ? g.udgaver.find((u) => u.sourceId === udgave)?.label : undefined;
    return { raaMaerke: false, tekster: vist.vaerdi && vist.vaerdi !== l.vaerdi ? [`Læserne ser på siden${valgt ? `, når de vælger ${valgt}` : ''}: ${vist.vaerdi}`] : [] };
  }

  const aar = iLeveaarene(egne, l.faktatype, g);
  const top = aar === 'ja' ? 'i leveårene' : oeverst(egne, l.faktatype, g);
  const i = udenRaekke ? [] : g.udgaver.filter((u) => iFaktalisten(egne, g, u.sourceId)).map((u) => u.label);
  const vaelger = i.length ? `når de vælger ${i.join(' eller ')}` : null;
  const tekst = top ? `Læserne ser den ${top}${vaelger ? ` og på siden, ${vaelger}` : ''}`
    : aar === 'maaske' ? (vaelger ? `Læserne ser den på siden, ${vaelger}, og måske i leveårene` : LAESER_TEKST['leveaar-maaske'])
      : vaelger ? `Læserne ser den kun, ${vaelger}` : null;
  return { raaMaerke: tekst === null, tekster: tekst ? [tekst] : [] };
}

const NY_ID = 'ny'; // medNyPaastand's id til den nye påstand

// Faktalisten, som læserne ser den. Huskes pr. input: et svar spørger mange gange til de samme, og den er dyr at bygge.
const lister = new WeakMap<UdgaveFaktaInput, Map<string | null, UdgaveFaktaVisning>>();
function listen(input: UdgaveFaktaInput, udgave: string | null): UdgaveFaktaVisning {
  let paaInput = lister.get(input);
  if (!paaInput) lister.set(input, paaInput = new Map());
  let v = paaInput.get(udgave);
  if (!v) {
    v = byggUdgaveFakta(input, udgave);
    paaInput.set(udgave, v = input.foedtISlaegten === true ? visningForFoedtISlaegten(v) : v);
  }
  return v;
}
// Uden id'er og kilder; et andet udsagn, der gentager linjens værdi eller redaktionens, er heller ikke noget nyt for læserne.
// At linjen er redaktionens (`erRedaktionens`), tæller; hvilke kilder den har, gør ikke.
const udenKilder = (v: UdgaveFaktaVisning) =>
  JSON.stringify({ ...v, linjer: v.linjer.map((l) => ({ ...l, andre: l.andre.filter((a) => a.value !== l.vaerdi && !l.redaktionens?.some((x) => x.vaerdi === a.value)) })) },
    (k: string, x: unknown) => (k === 'erRedaktionens' ? true : INTERNE_ID_NOEGLER.has(k) || k === 'kilder' || k === 'source' ? undefined : x));

// Alt, læserne ser i listen, også kilderne; kun id'erne er udeladt.
const medKilder = (v: UdgaveFaktaVisning) => JSON.stringify(v, (k: string, x: unknown) => (INTERNE_ID_NOEGLER.has(k) ? undefined : x));

// Værdierne i listen, også dem, der kun står som et andet udsagn, i en note eller som redaktionens oplysning.
const vaerdierI = (v: UdgaveFaktaVisning): [faktatype: string, vaerdi: string][] => [
  ...v.linjer.flatMap((l) => [l.vaerdi, l.valgtNavn?.vaerdi, ...(l.redaktionens ?? []).map((x) => x.vaerdi), ...l.andre.map((x) => x.value), ...l.noter.flatMap((n) => (n.art === 'skriver' ? n.vaerdier : []))]
    .flatMap((x): [string, string][] => (x ? [[l.faktatype, x]] : []))),
  ...v.kunI.flatMap((k) => [...k.vaerdier, ...(k.redaktionens ?? []).map((x) => x.vaerdi)].map((x): [string, string] => [k.faktatype, x])),
];
// Står påstandens værdi i listen? Skrivemåden er den, siden viser, når påstanden står alene; »greve« og »Greve« er ens, som i listen.
function staarIListen(r: Raekke, input: UdgaveFaktaInput, udgave: string | null): boolean {
  const alene = listen({ ...input, udgaveForPersonRaekke: {}, fritekstKilde: {}, rows: [{ ...r, chosen: true, conclusion_status: 'afklaret', source_id: null, source_label: null }] }, null);
  const her = vaerdierI(listen(input, udgave));
  return vaerdierI(alene).some(([t, v]) => her.some(([t2, v2]) => t === t2 && (v === v2 || faktaVaerdierEns(t, v, v2))));
}

const SAMME = 'Læserne ser den samme oplysning som før.';
const ALLEREDE = 'Læserne ser den allerede på siden';
// Ny kilde, men samme tekst og dato som den valgte påstand?
function sammeSomValgt(ny: NyPaastand, valgt: Raekke): boolean {
  if ((ny.vaerdiTekst ?? '').trim() !== (valgt.vaerdi_tekst ?? valgt.date_raw ?? '').trim()) return false;
  return !ny.dato || ny.dato.raw.trim() === (valgt.date_raw ?? '').trim(); // uden dato arves den gamle (#564)
}

// Står den nye i årene ved navnet, når den er gemt? laeserVirkning siger kun, om årene ændrer sig.
function nyILeveaarene(nyRaekke: Raekke, efter: UdgaveFaktaInput, g: LaeserGrundlag): 'ja' | 'maaske' | null {
  const { faktatype } = nyRaekke;
  const personId = String(nyRaekke.person_id);
  const factId = String(nyRaekke.fact_id);
  const felt = faktatype === 'fødsel' ? 'foedt' : faktatype === 'død' ? 'doed' : null;
  const g2 = { ...g, input: efter };
  if (felt && vistPaaRaekken(g2, personId, faktatype) === factId) g2.raekker = g.raekker.map((r) => (r.id === personId ? { ...r, [felt]: nyRaekke.date_raw } : r));
  return iLeveaarene([{ personId, factId, assertionId: NY_ID }], faktatype, g2);
}

const MISTET = { foedsel: 'fødselsår', doed: 'dødsår' } as const;

/** Hvad et nyt svar vil betyde for læserne, før det gemmes. `kanSes` falsk = gæster kan ikke se personen eller netop den række. */
export type SvarTekst = { kanSes: boolean; tekst: string; mistet: string[] };

// Hvorfor gæster ikke ser personens række; null = de kan se den. Er personen levende, uoplyst eller privat, er alt skjult (`g` er
// null), så er kun én række skjult, er den ikke publiceret.
function skjultForGaester(personId: string, g: LaeserGrundlag | null, udgave: string | null): string | null {
  return skjultRaekke(personId, g?.raekker.map((r) => r.id) ?? [], udgave, 'den');
}
const skjultRaekke = (personId: string, synlige: string[], udgave: string | null, hvad: 'den' | 'det'): string | null =>
  (!synlige.length ? 'Gæster ser ikke siden' : synlige.includes(personId) ? null
    : `Gæster ser ${hvad} ikke, for personens post${udgave ? ` i ${udgave}` : ''} er ikke publiceret`);

/** Hvad et embede på rækken betyder for læserne; `synlige` er synligeRaekker. De ser hvert embede på de rækker, de kan se.
 *  `ogsaaI`: synlige udgaver, der bliver stående med embedet, som det var. */
export function embedeTekst(personId: string, synlige: string[], udgave: string | null, vist: string, ogsaaI: string[] = []): string {
  return skjultRaekke(personId, synlige, udgave, 'det')
    ?? `Læserne ser: ${vist}${ogsaaI.length ? `. De ser stadig også embedet, som det står i ${ogsaaI.join(' og ')}` : ''}`;
}

/** Hvad et rettet ejerforhold betyder for læserne. På personens side ser de kun godset og perioden, og kun for ejer, medejer og
 *  panthaver i den valgte udgave. `relationer`: alle personens, som de står nu. */
export function ejerforholdTekst(r: PersonRelation, ny: { rolle: string; periode: string }, navn: string, relationer: PersonRelation[],
  synlige: string[], g: LaeserGrundlag | null, udgaveNavn: (personId: string) => string | null): string {
  const besiddelse = erBesiddelse(ny.rolle);
  const skjult = skjultRaekke(r.personId, synlige, udgaveNavn(r.personId), 'det');
  if (besiddelse && skjult) return skjult;
  if (!g) return besiddelse ? UVIST : 'Vises ikke for læserne';
  const ref = (x: PersonRelation) => ({ id: x.objektId, navn, personId: x.personId, period: periodeTekst(x.periode) });
  const rettet = ref({ ...r, periode: ny.periode });
  const andre = relationer.filter((x) => x.art === 'gods' && x.objektId === r.objektId && x.relationId !== r.relationId
    && !x.ikkeGods && erBesiddelse(x.rolle) && synlige.includes(x.personId));
  // Perioderne står i rækkernes egen orden, som på læserens side.
  const alle = [...andre, { ...r, periode: ny.periode }].sort((a, b) => a.relationId - b.relationId).map(ref);
  const iUdgave = (estates: ReturnType<typeof ref>[], udgave: string | null) => godserTilVisning(estates, g.input, g.input.udgaver, udgave)[0];
  const udgaver = [g.standard, ...g.udgaver.map((u) => u.sourceId)];
  if (!besiddelse) return `Vises ikke for læserne${udgaver.some((u) => iUdgave(andre.map(ref), u)) ? '. De ser stadig godset på grund af et andet ejerforhold' : ''}`;
  if (iUdgave([rettet], g.standard)) return `Læserne ser: ${[navn, iUdgave(alle, g.standard).perioder].filter(Boolean).join(', ')}`;
  const i = g.udgaver.filter((u) => iUdgave([rettet], u.sourceId)).map((u) => u.label);
  return i.length ? `Læserne ser det på personens side, når de vælger ${i.join(' eller ')}` : 'Læserne ser det ikke på personens side';
}

/** Den påstand, en læsefejl retter, og om det er dens tekst eller dato. */
export type RettetPaastand = Egen & { faktatype: string; form: 'tekst' | 'dato' };

/** Hvad formularen siger om læserne, når bogens afskrift rettes; null = de ser ikke netop den påstand (eller det, der rettes af den).
 *  Prøves ved at bytte det rettede ud med en opdigtet værdi: ser læserne den, ser de også rettelsen. */
export function laesefejlTekst(p: RettetPaastand, g: LaeserGrundlag | null, udgaveNavn: (personId: string) => string | null): { kanSes: boolean; tekst: string | null } {
  const skjult = skjultForGaester(p.personId, g, udgaveNavn(p.personId));
  if (!g || skjult) return { kanSes: false, tekst: skjult };
  const OPDIGTET = 'Ωopdigtet';
  const byttet = { ...g.input, rows: g.input.rows.map((r) => (String(r.assertion_id) !== p.assertionId ? r
    : p.form === 'dato' ? { ...r, date_raw: r.date_raw && OPDIGTET } : { ...r, vaerdi_tekst: r.vaerdi_tekst && OPDIGTET })) };
  const ses = (udgave: string | null) => !(g.input.foedtISlaegten === true && p.faktatype === 'fødenavn')
    && JSON.stringify(byggUdgaveFakta(byttet, udgave)).includes(OPDIGTET);
  // Navn, titel og leveår øverst følger den valgte påstand; bogens kan være en anden.
  const valgt = g.input.rows.some((r) => String(r.assertion_id) === p.assertionId && r.chosen);
  const oeverstPaaSiden = valgt && (p.form === 'dato' ? iLeveaarene([p], p.faktatype, g) === 'ja' : oeverst([p], p.faktatype, g) !== null);
  if (oeverstPaaSiden || ses(g.standard)) return { kanSes: true, tekst: 'Læserne ser rettelsen' };
  const andre = g.udgaver.filter((u) => u.sourceId !== g.standard && ses(u.sourceId)).map((u) => u.label);
  return { kanSes: true, tekst: andre.length ? `Læserne ser rettelsen, når de vælger ${andre.join(' eller ')}` : null };
}

/** Regnes på gæsternes grundlag. Kaster aldrig ved en række eller et faktum, gæster (eller siden) ikke har. */
export function svarTekst(ny: NyPaastand, g: LaeserGrundlag | null, udgaveNavn: (personId: string) => string | null): SvarTekst {
  const skjult = skjultForGaester(ny.personId, g, udgaveNavn(ny.personId));
  if (!g || skjult) return { kanSes: false, tekst: skjult ?? '', mistet: [] };
  // Rækken er synlig, men faktummet kendes ikke (siden er forældet).
  if (ny.slags === 'ret' && !g.input.rows.some((r) => String(r.fact_id) === ny.factId)) {
    return { kanSes: false, tekst: 'Det kan ikke ses her, om gæster ser den', mistet: [] };
  }
  const nyesteId = g.raekker[0].id;
  const svar = laeserVirkning({ ny, input: g.input, valgt: g.standard, nyesteId,
    nyesteHarTitel: vistPaaRaekken(g, nyesteId, 'titel') !== null, raekker: g.raekker });
  // Som visningForFoedtISlaegten: fødenavnet vises aldrig for en person født i slægten.
  const udenRaekke = g.input.foedtISlaegten === true && ny.faktatype === 'fødenavn';
  const efter = medNyPaastand(g.input, ny);
  const nyRaekke = efter.rows.find((r) => String(r.assertion_id) === NY_ID)!;
  const valgt = ny.slags === 'ret' ? g.input.rows.find((r) => String(r.fact_id) === ny.factId && r.chosen) : undefined;
  const valgtEgen = valgt && { personId: ny.personId, factId: String(valgt.fact_id), assertionId: String(valgt.assertion_id) };
  const samme = valgt !== undefined && sammeSomValgt(ny, valgt);
  // Den gamles værdi byttes ud: at den nu står som et andet udsagn, er ikke, at den nye ses (medmindre de siger det samme).
  const kunNy = { ...efter, rows: efter.rows.map((r) => (r.assertion_id !== valgt?.assertion_id ? r
    : { ...r, vaerdi_tekst: r.vaerdi_tekst && 'Ωopdigtet tekst', date_raw: r.date_raw && 'Ωopdigtet dato' })) };
  const nySes = (u: string | null) => !udenRaekke && (sesPaaSiden(g.input, ny, u) || staarIListen(nyRaekke, samme ? efter : kunNy, u));
  const gammelSes = (u: string | null) => valgt !== undefined && !udenRaekke && staarIListen(valgt, g.input, u);
  const staarStadig = (u: string | null) => gammelSes(u) && staarIListen(valgt!, efter, u);
  const aarene = udenRaekke ? null : nyILeveaarene(nyRaekke, efter, g);
  let virkning: LaeserVirkning = udenRaekke ? 'ikke' : svar.virkning;
  if (nySes(g.standard) || (samme && staarStadig(g.standard))) virkning = ogsaaPaaSiden(virkning);
  // Værdien stod på siden i forvejen, fx fra en anden bog, og svaret viser den ikke et nyt sted.
  const stodDer = (u: string | null) => staarIListen(nyRaekke, g.input, u) && !sesPaaSiden(g.input, ny, u);
  const heltEns = (u: string | null) => medKilder(listen(g.input, u)) === medKilder(listen(efter, u));
  const allerede = svar.virkning === 'ikke' && stodDer(g.standard) && heltEns(g.standard);
  if (aarene === 'ja' && virkning === 'side') virkning = 'side-og-leveaar';
  if (virkning === 'ikke' && (aarene === 'ja' || (aarene === 'maaske' && samme))) virkning = aarene === 'ja' ? 'leveaar' : 'leveaar-maaske';
  // Ses den i en anden udgave end den, siden åbner på, er »ingen forskel« forkert (samme sætning som på linjen bagefter).
  const andre = virkning !== 'ikke' || udenRaekke ? []
    : g.udgaver.filter((u) => u.sourceId !== g.standard && nySes(u.sourceId)).map((u) => u.label);
  const alleUdgaver = [g.standard, ...g.udgaver.map((u) => u.sourceId)];
  // »Samme« kræver, at de så den før, og at listen er den samme i alle udgaver, de kan vælge: en ny kilde kan flytte den ud eller ind.
  const sammeLister = alleUdgaver.every((u) => udenKilder(listen(g.input, u)) === udenKilder(listen(efter, u)));
  const stodOeverst = valgtEgen !== undefined && oeverst([valgtEgen], ny.faktatype, g) !== null;
  const uaendret = samme && sammeLister && (alleUdgaver.some(gammelSes) || aarene === 'ja' || stodOeverst);
  // Hvor den tidligere forsvinder, uden at den nye kommer til at stå der i stedet.
  const vaek = (u: string | null) => gammelSes(u) && !staarStadig(u) && (!nySes(u) || stodDer(u));
  const vaekI = g.udgaver.filter((u) => u.sourceId !== g.standard && vaek(u.sourceId)).map((u) => u.label);
  const hvor = vaek(g.standard) ? ' på siden' : vaekI.length ? `, når de vælger ${vaekI.join(' eller ')}` : null;
  // Læserne ser ikke den nye, men siden er en anden: så er der en forskel (fx at redaktionens tidligere oplysning eller dens kilde er væk).
  const forskel = virkning === 'ikke' && !((samme || !stodOeverst) && alleUdgaver.every(heltEns));
  const grundtekst = andre.length ? `Læserne ser den kun, når de vælger ${andre.join(' eller ')}` : forskel ? 'Læserne ser den ikke'
    : virkning === 'side' && allerede ? ALLEREDE : LAESER_TEKST[virkning];
  const tekst = uaendret ? SAMME : hvor === null ? grundtekst
    : samme && virkning === 'ikke' && !andre.length ? `Læserne ser den ikke længere${hvor}`
      : `${grundtekst}. De ser ${samme ? 'den ikke længere' : 'ikke længere den tidligere'} blandt oplysningerne${hvor}`;
  // Årene kan også komme fra rækken selv: så er det ikke en ældre bogs år, der forsvinder.
  const egne = leveaarForGruppe(g.raekker).kildeId === ny.personId;
  return {
    kanSes: true,
    // Ukendte kilder til samme slags oplysning kan ændre, hvad der står som bogens og redaktionens: så loves intet.
    tekst: uvist(g, g.input.rows.filter((r) => r.faktatype === ny.faktatype)) ? UVIST : tekst,
    mistet: svar.mistet.map((m) => (m === 'floruit' ? 'Leveårene skifter til den nye dato.'
      : egne ? `Personens ${MISTET[m]} står ikke længere i leveårene.`
        : `Den ældre bogs ${MISTET[m]} står ikke længere i leveårene. De tages fra én udgave ad gangen.`)),
  };
}
