// Personens fakta med kilde — de rene dele af web's PersonFakta-komponent (web/src/components/PersonFakta.tsx),
// flyttet til core (mobil-paritet, batch 7), så web og mobil bruger samme faktanavne, samme notetekst og samme
// gruppering af »Kun i …«. Selve visningen (byggUdgaveFakta) bor i editionFacts.ts.
import type { KunIUdgave, RedaktionensOplysning, UdgaveFaktaLinje, UdgaveFaktaVisning, UdgaveNote } from './editionFacts';
import { faktaVaerdierEns } from './factEquality';
import { REDAKTION_UNDTAGET, REDAKTIONENS, type RedaktionensKilde } from './redaktionensOplysning';

const NAVN: Record<string, string> = {
  navn: 'Navn', slægtsnavn_personligt: 'Slægtsnavn, kun personen', tilnavn: 'Tilnavn', fødsel: 'Født', dåb: 'Døbt', titel: 'Titel', dekoration: 'Dekoration',
  adling: 'Adlet', floruit: 'Nævnt', klosterindgang: 'Klosterindgang', overhoved: 'Overhoved', død: 'Død',
  dødsårsag: 'Dødsårsag', begravelse: 'Begravet',
};
/**
 * Faktarækkens navn. Navne-faktummet hedder »Fornavne« for født i slægten (slægtsnavnet kommer fra linjen) og for en
 * ingift, hvis linje har udskilte fornavne (#537: fødenavnet står i sin egen række). Ellers rummer det også pigenavnet
 * (»Anna Hansen«) og hedder »Navn« — også når det er ukendt (projektejeren 30/11). #543 (projektejeren 2/12): viser
 * linjen et renset navn, der rummer slægtsnavnet (`medSlaegtsnavn`, fra `valgtNavn`), hedder den »Navn«.
 */
export const faktaTypeNavn = (t: string, opts?: { foedtISlaegten?: boolean; fornavne?: boolean; medSlaegtsnavn?: boolean }): string =>
  t === 'navn' && opts?.medSlaegtsnavn !== true && (opts?.foedtISlaegten === true || opts?.fornavne === true)
    ? 'Fornavne' : NAVN[t] ?? t.charAt(0).toUpperCase() + t.slice(1);

/** Linjens viste tekst: de udskilte fornavne (#537), ellers redaktørens rensede navn (#543), ellers værdien. */
export const faktaLinjeVaerdi = (l: Pick<UdgaveFaktaLinje, 'vaerdi' | 'fornavne' | 'valgtNavn'>): string =>
  l.fornavne ?? l.valgtNavn?.vaerdi ?? l.vaerdi;

/**
 * Notens tekst. Under en delt navne-linje (#537, `linje.fornavne`) får en anden udgaves værdi, der er lig fornavnene,
 * »(uden fødenavn)« — ellers ligner »Fornavne: Anna« + »… skriver: Anna« en uenighed mellem ens tekster (projektejeren
 * 30/11). Kun tekst: noten er stadig en uenighed om hele navnet.
 */
export function udgaveNoteTekst(note: UdgaveNote, linje?: Pick<UdgaveFaktaLinje, 'faktatype' | 'fornavne'>): string {
  if (note.art === 'enig') return `✓ også i ${note.udgave.label}`;
  // #731: stedregistrets navn, ikke bogens ordlyd — derfor »angiver«
  if (note.art === 'sted') {
    return `${note.udgave.label} ${note.sammeDato ? 'har samme dato, men angiver stedet' : 'angiver stedet'}: ${note.steder.join('; ')}`;
  }
  const fornavne = linje?.fornavne;
  const vaerdier = fornavne == null ? note.vaerdier
    : note.vaerdier.map((v) => (faktaVaerdierEns(linje!.faktatype, v, fornavne) ? `${v} (uden fødenavn)` : v));
  return `${note.udgave.label} skriver: ${vaerdierMedSted(vaerdier, note.steder).join('; ')}`;
}

/** #731: »V · X« pr. værdi; steder[i] hører til vaerdier[i], null/udeladt = uden sted. Stedet limes først på ved visningen. */
export const vaerdierMedSted = (vaerdier: string[], steder?: (string | null)[]): string[] =>
  vaerdier.map((v, i) => (steder?.[i] ? `${v} · ${steder[i]}` : v));

/**
 * Bogens egen tekst ved siden af fornavne, der er taget fra redaktørens rensede navn (#537/#521: »Fornavne: Anna« +
 * »DAA 2018-20 skriver: Anna komtesse Hansen«), så bogens ord aldrig forsvinder. #543: også under redaktørens rensede
 * navn for født i slægten (`valgtNavn`; bogens tekst er linjens `vaerdi`). null uden nogen af delene eller tom tekst.
 */
export const bogensNavnTekst = (l: { bogensNavn?: UdgaveFaktaLinje['bogensNavn']; valgtNavn?: UdgaveFaktaLinje['valgtNavn']; vaerdi?: string }): string | null =>
  l.bogensNavn ? `${l.bogensNavn.udgave.label} skriver: ${l.bogensNavn.vaerdi}`
    : l.valgtNavn && l.vaerdi ? `${l.valgtNavn.udgave.label} skriver: ${l.vaerdi}` : null;

// #552 (spec 2026-12-23 §6.1): redaktionens oplysning på læserens side. Registrerede kilder vises under teksten, hver på sin linje.
/** Under bogens ord og under »Kun i …«. `ved` = den af udgavens værdier, oplysningen hører til. */
export const redaktionensTekst = (o: RedaktionensOplysning): string =>
  `${REDAKTIONENS}${o.ved === undefined ? '' : ` til »${o.ved}«`}: ${o.vaerdi}`;
/** Når linjens egen værdi er redaktionens: mærket foran den første af dens kilder, eller alene. */
export const redaktionensMaerke = (kilder: RedaktionensKilde[]): RedaktionensKilde[] =>
  (kilder.length ? kilder.map((k, i) => (i === 0 ? { ...k, tekst: `${REDAKTIONENS}. ${k.tekst}` } : k)) : [{ tekst: REDAKTIONENS, vurdering: false }]);

/** Kan læserne se personen, efter dens egne mærker? Er det ukendt, om den lever (NULL), kan de ikke. */
export const laesereKanSe = (p: { levende: boolean | null; privat: boolean | null; staged: boolean | null } | null | undefined): boolean =>
  p?.levende === false && !p.privat && !p.staged;

/** Under kildefeltet til en persons oplysning: hvad siden viser af det, redaktøren angiver. Navne og en bogs
 *  egne ord får intet mærke, og er personen skjult for læserne, ses intet; så nævnes kun noten. Stamtræet viser dog altid den bog, »forældre ukendt« er bundet til. `bogens-ord` også, når en udgave er valgt, men ikke hvis ord det er.
 *  `etiketAdvarer`: »skriv intet fortroligt« står allerede i feltets etiket. */
export function kildefeltTekst({ faktatype, kilde, skjult, etiketAdvarer }: {
  faktatype: string; kilde: 'ingen' | 'anden' | 'vurdering' | 'bogens-ord'; skjult?: boolean; etiketAdvarer?: boolean;
}): string {
  const noten = `Noten vises ikke på siden${etiketAdvarer ? '' : ' — skriv intet fortroligt'}.`;
  if (skjult || REDAKTION_UNDTAGET.has(faktatype) || (kilde === 'bogens-ord' && faktatype !== 'forældre_ukendt')) return noten;
  return kilde === 'ingen' ? `Læserne ser oplysningen. ${noten}` : 'Læserne ser kilden, når oplysningen står som redaktionens';
}

/**
 * Født i slægten (projektejeren 30/11, #537 variant A): slægtsnavnet kommer fra linjen, aldrig fra et fødenavn. Derfor
 * ingen Fødenavn-række (heller ikke under »Kun i …«) og ingen deling af navnet — #521 gav fejlagtigt 11 rækker født i
 * slægten et fødenavn (fx navnet, en mand blev adlet med). Ren visning; returnerer en ny visning.
 */
export function visningForFoedtISlaegten(v: UdgaveFaktaVisning): UdgaveFaktaVisning {
  return {
    linjer: v.linjer.filter((l) => l.faktatype !== 'fødenavn')
      .map(({ fornavne: _f, bogensNavn: _b, ...l }) => l),
    kunI: v.kunI.filter((k) => k.faktatype !== 'fødenavn'),
  };
}

// »Kun i …« grupperet pr. udgave i core's rækkefølge (nyeste udgave først).
export function grupperKunI(rows: readonly KunIUdgave[]): { udgave: KunIUdgave['udgave']; raekker: KunIUdgave[] }[] {
  const kunI: { udgave: KunIUdgave['udgave']; raekker: KunIUdgave[] }[] = [];
  for (const k of rows) {
    const g = kunI.find((x) => x.udgave.sourceId === k.udgave.sourceId);
    if (g) g.raekker.push(k);
    else kunI.push({ udgave: k.udgave, raekker: [k] });
  }
  return kunI;
}
