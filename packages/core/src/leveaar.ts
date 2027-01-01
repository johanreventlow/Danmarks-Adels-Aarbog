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
  udgaveAar?: number | null; // bogens årstal; null = ukendt
};

// Leveårene ved navnet er ÉN udgaves udsagn (projektejeren 2026-11-24): den første post i coalesce-rækkefølgen
// (kanonisk først), der siger noget om datoerne — fødsel, død eller floruit. Felterne flettes ikke enkeltvis; ellers
// fik Siwert (id 97) »* 1500« fra én 1939-dublet og »† 1575« fra en anden, mens 2018-20 kun skriver »† efter 1575«.
// Den kanoniske kan være personens egen post i en ældre bog (sammeSomRetning, R39-20). Har en nyere bog en fødsel eller
// død, tages årene derfra. Ældre udgavers datoer står fortsat på personsiden (»Kun i DAA 1939«).
const harFoedselEllerDoed = (p: Datoer): boolean =>
  p.born != null || p.died != null || Boolean(p.foedtTekst) || Boolean(p.doedTekst);
const harDatoUdsagn = (p: Datoer): boolean => harFoedselEllerDoed(p) || Boolean(p.floruit);

// Posten, årene tages fra. `ordnede` står i coalesce-rækkefølge, den kanoniske først; siger ingen noget, vælges den.
// En post uden kendt bogår kan hverken overhale eller overhales.
export const vaelgDatoKilde = <T extends Datoer>(ordnede: T[]): T =>
  ordnede.filter(harFoedselEllerDoed).reduce(
    (valgt, p) => (p.udgaveAar != null && valgt.udgaveAar != null && p.udgaveAar > valgt.udgaveAar ? p : valgt),
    ordnede.find(harDatoUdsagn) ?? ordnede[0],
  );

// Årstal med bogens forbehold (kortLivsdato). Mangler bogens tekst (ældre fixtures), bruges tallet; en side uden
// årstal beholder bogens tekst (»† lille«, »† ung«).
const vistFoedt = (p: Datoer): string | null => kortLivsdatoEllerAar(p.foedtTekst, p.born);
const vistDoed = (p: Datoer): string | null => kortLivsdatoEllerAar(p.doedTekst, p.died);

// Visningsår for den valgte post, via samme formatter som loaderen.
export const visningsAarFor = (p: Datoer): string => fmtVisningsAar(vistFoedt(p), vistDoed(p), p.floruit ?? null);

// visning_* og bogens årstal (Model.udgaveAarForPersonRaekke)
export type LivsRaekke = { id: string; foedt: string | null; doed: string | null; floruit: string | null; udgaveAar?: number | null };

// Hvad læserne ser for gruppen: årene, rækken de tages fra, og hvilke slags oplysninger de viser.
// To former, fordi læserne ser to: en person i én udgave får loaderens formatering med HELE datoen (web/src/data/model.ts
// og mobile/src/data/load.ts), mens collapseSameAs giver en sammenfoldet person den korte form (årstal med forbehold).
function gruppensUdsagn(raekker: LivsRaekke[]): { aar: string; kildeId: string; vist: Mistet[] } {
  const [kanonisk, ...oevrige] = raekker;
  if (oevrige.length === 0) {
    const { id, foedt, doed, floruit } = kanonisk;
    return {
      aar: fmtVisningsAar(foedt, doed, floruit),
      kildeId: id,
      vist: vist(fmtVisningsAar(foedt, null, null), fmtVisningsAar(null, doed, null), floruit),
    };
  }
  // Den kanoniske først, derefter de øvrige sorteret på id som tekst (samme orden som collapseSameAs).
  oevrige.sort((x, y) => (x.id < y.id ? -1 : x.id > y.id ? 1 : 0));
  const kilde = vaelgDatoKilde(
    [kanonisk, ...oevrige].map((r) => ({ id: r.id, floruit: r.floruit, udgaveAar: r.udgaveAar, ...livsdatoFelter(r.foedt, r.doed) })),
  );
  return { aar: visningsAarFor(kilde), kildeId: kilde.id, vist: vist(vistFoedt(kilde), vistDoed(kilde), kilde.floruit) };
}

// Floruit vises kun, når hverken fødsel eller død gør.
function vist(foedt: string | null, doed: string | null, floruit: string | null | undefined): Mistet[] {
  const liv: Mistet[] = [];
  if (foedt) liv.push('foedsel');
  if (doed) liv.push('doed');
  return liv.length === 0 && floruit ? ['floruit'] : liv;
}

export function leveaarForGruppe(raekker: LivsRaekke[]): { aar: string; kildeId: string } {
  const { aar, kildeId } = gruppensUdsagn(raekker);
  return { aar, kildeId };
}

/** Rækken, en ny fødsel eller død skal stå på for at kunne ses i leveårene: den kanoniske (først), eller den nyere bogs,
 *  når årene tages derfra. */
export function datoRaekke(raekker: LivsRaekke[]): string {
  const { kildeId } = gruppensUdsagn(raekker);
  const kilde = raekker.find((r) => r.id === kildeId)?.udgaveAar, kanonisk = raekker[0].udgaveAar;
  return kilde != null && kanonisk != null && kilde > kanonisk ? kildeId : raekker[0].id;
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

export function leveaarVirkning(
  raekker: LivsRaekke[],
  ny: NyDato,
): { foer: string; efter: string | null; aendret: boolean | 'maaske'; mistet: Mistet[] } {
  const foer = gruppensUdsagn(raekker);
  // Rettes en dato bag et floruit, kendes rækkens øvrige datoer ikke her: det nye spænd må måles bagefter. På en
  // række, årene ikke tages fra, kan det ikke flytte noget.
  const raekke = raekker.find((r) => r.id === ny.id);
  if (ny.felt === 'anden-dato' && ny.slags === 'ret' && raekke && raekke.floruit && !harLivsdato(raekke)) {
    return foer.kildeId === ny.id
      ? { foer: foer.aar, efter: null, aendret: 'maaske', mistet: [] }
      : { foer: foer.aar, efter: foer.aar, aendret: false, mistet: [] };
  }

  const efter = gruppensUdsagn(raekker.map((r) => (r.id === ny.id ? medNyDato(r, ny) : r)));
  return { foer: foer.aar, efter: efter.aar, aendret: foer.aar !== efter.aar, mistet: foer.vist.filter((m) => !efter.vist.includes(m)) };
}
