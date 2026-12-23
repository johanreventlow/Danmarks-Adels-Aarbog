// Leveårene ved navnet for en gruppe rækker (én pr. trykt udgave): reglen, læserne ser gennem collapseSameAs, og
// forudsigelsen af, hvad en rettelse gør ved dem.
import { aarSpaend, fmtVisningsAar, kortLivsdatoEllerAar } from './fields';
import { livsdatoFelter } from './livsdatoFelter';

type Datoer = {
  born: number | null;
  died: number | null;
  foedtTekst?: string | null;
  doedTekst?: string | null;
  floruit?: string | null;
};

// Leveårene ved navnet er ÉN udgaves udsagn (projektejeren 2026-11-24): den første post i coalesce-rækkefølgen
// (kanonisk først), der siger noget om datoerne — fødsel, død eller floruit. Felterne flettes ikke enkeltvis; ellers
// fik Siwert (id 97) »* 1500« fra én 1939-dublet og »† 1575« fra en anden, mens 2018-20 kun skriver »† efter 1575«.
// Forudsætter, at den kanoniske post er den nyeste udgave (samme_som peger fra 1939 mod 2018-20; målt i prod 24/11:
// ingen par peger mod en ældre udgave). Ældre udgavers datoer står fortsat på personsiden (»Kun i DAA 1939«).
const harDatoUdsagn = (p: Datoer): boolean =>
  p.born != null || p.died != null || Boolean(p.foedtTekst) || Boolean(p.doedTekst) || Boolean(p.floruit);

// Posten, årene tages fra. `ordnede` står i coalesce-rækkefølge, den kanoniske først; siger ingen noget, vælges den.
export const vaelgDatoKilde = <T extends Datoer>(ordnede: T[]): T => ordnede.find(harDatoUdsagn) ?? ordnede[0];

// Årstal med bogens forbehold (kortLivsdato). Mangler bogens tekst (ældre fixtures), bruges tallet; en side uden
// årstal beholder bogens tekst (»† lille«, »† ung«).
const vistFoedt = (p: Datoer): string | null => kortLivsdatoEllerAar(p.foedtTekst, p.born);
const vistDoed = (p: Datoer): string | null => kortLivsdatoEllerAar(p.doedTekst, p.died);

// Visningsår for den valgte post, via samme formatter som loaderen.
export const visningsAarFor = (p: Datoer): string => fmtVisningsAar(vistFoedt(p), vistDoed(p), p.floruit ?? null);

export type LivsRaekke = { id: string; foedt: string | null; doed: string | null; floruit: string | null }; // visning_*

// Den kanoniske først, derefter de øvrige sorteret på id som tekst (samme orden som collapseSameAs).
function gruppensKilde(raekker: LivsRaekke[]) {
  const [kanonisk, ...oevrige] = raekker;
  oevrige.sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  return vaelgDatoKilde(
    [kanonisk, ...oevrige].map((r) => ({ id: r.id, floruit: r.floruit, ...livsdatoFelter(r.foedt, r.doed) })),
  );
}

export function leveaarForGruppe(raekker: LivsRaekke[]): { aar: string; kildeId: string } {
  const kilde = gruppensKilde(raekker);
  return { aar: visningsAarFor(kilde), kildeId: kilde.id };
}

export type NyDato =
  | { id: string; felt: 'foedsel' | 'doed'; vaerdi: string }
  | { id: string; felt: 'anden-dato'; slags: 'ret' | 'opret'; min: string | null; max: string | null }; // fx begravelse, dåb
export type Mistet = 'foedsel' | 'doed' | 'floruit';

const harLivsdato = (r: LivsRaekke): boolean => Boolean(r.foedt?.trim() || r.doed?.trim());

// Som databasens regen_person_floruit: årsspændet over det gamle floruit og den nye datos grænser.
function udvidetFloruit(gammel: string | null, min: string | null, max: string | null): string | null {
  const nye = [min, max].filter((d): d is string => d != null).map((d) => parseInt(d, 10));
  if (nye.length === 0) return gammel;
  const aar = [...(aarSpaend(gammel) ?? []), ...nye];
  const lo = Math.min(...aar);
  const hi = Math.max(...aar);
  return lo === hi ? String(lo) : `${lo}–${hi}`;
}

// Rækken efter ændringen. Floruit er tom, så snart rækken har fødsel eller død.
function medNyDato(r: LivsRaekke, ny: NyDato): LivsRaekke {
  if (ny.felt === 'anden-dato') {
    return harLivsdato(r) ? r : { ...r, floruit: udvidetFloruit(r.floruit, ny.min, ny.max) };
  }
  const rettet = ny.felt === 'foedsel' ? { ...r, foedt: ny.vaerdi } : { ...r, doed: ny.vaerdi };
  return harLivsdato(rettet) ? { ...rettet, floruit: null } : rettet;
}

// Hvilke slags oplysninger leveårene viser. Floruit vises kun, når hverken fødsel eller død gør.
function vist(p: Datoer): Mistet[] {
  const liv: Mistet[] = [];
  if (vistFoedt(p)) liv.push('foedsel');
  if (vistDoed(p)) liv.push('doed');
  return liv.length === 0 && p.floruit ? ['floruit'] : liv;
}

export function leveaarVirkning(
  raekker: LivsRaekke[],
  ny: NyDato,
): { foer: string; efter: string | null; aendret: boolean | 'maaske'; mistet: Mistet[] } {
  const foer = gruppensKilde(raekker);
  const foerAar = visningsAarFor(foer);

  // Rettes en dato bag et floruit, kendes rækkens øvrige datoer ikke her: det nye spænd må måles bagefter. På en
  // række, årene ikke tages fra, kan det ikke flytte noget.
  const raekke = raekker.find((r) => r.id === ny.id);
  if (ny.felt === 'anden-dato' && ny.slags === 'ret' && raekke && raekke.floruit && !harLivsdato(raekke)) {
    return foer.id === ny.id
      ? { foer: foerAar, efter: null, aendret: 'maaske', mistet: [] }
      : { foer: foerAar, efter: foerAar, aendret: false, mistet: [] };
  }

  const efter = gruppensKilde(raekker.map((r) => (r.id === ny.id ? medNyDato(r, ny) : r)));
  const efterAar = visningsAarFor(efter);
  const tilbage = vist(efter);
  return { foer: foerAar, efter: efterAar, aendret: foerAar !== efterAar, mistet: vist(foer).filter((m) => !tilbage.includes(m)) };
}
