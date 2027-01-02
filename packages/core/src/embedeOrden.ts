// Embedernes kronologi på personsiden (#444). Bogen skriver ofte et embedes periode relativt til embedet lige før:
// »s.å. (14. dec.)« (samme år), »s.m.«, »s.d.«, eller slet ingen periode. Sådan en periode har intet eget startår,
// og »s.å.-1847« har kun et slutår — sorteret på første årstal ville den stå ved 1847. Derfor arver den årstallet
// fra embedet lige før i bogens rækkefølge, inden for samme udgavepost; findes intet, er året ukendt (null).
import { maanedNummer } from './factEquality';
import { parseYear } from './fields';

const RELATIV = /^\s*s\.\s?[åamd]\./i;

// Periodens eget startår, eller null når perioden er tom eller begynder relativt (»s.å.«, »s.m.«, »s.d.«).
export function egetStartAar(periode: string | null | undefined): number | null {
  if (periode == null || !periode.trim() || RELATIV.test(periode)) return null;
  return parseYear(periode);
}

// Startdagen som måned*100+dag, når den står lige ved startåret (»1779 (24. febr.)«, »7. april 1779«) eller ved »s.å.«;
// ellers null. En dato længere fremme hører måske til slutåret (»1753-58 (6. dec.)«) og bruges ikke.
function startDag(periode: string | null | undefined): number | null {
  const m = /^[\s(]*(?:\d{4}|s\.\s?å\.)\s*\((\d{1,2})\.\s*(\p{L}+)/iu.exec(periode ?? '') ?? /^[\s(]*(\d{1,2})\.\s*(\p{L}+)\.?\s+\d{4}/u.exec(periode ?? '');
  const maaned = m && maanedNummer(m[2]!);
  return m && maaned ? maaned * 100 + Number(m[1]) : null;
}

// Sorteringsnøgle (år*10000 + måned*100 + dag) for embeder, der gives ét ad gangen i relationernes id-orden. Det er bogens
// rækkefølge, undtagen for tillæggets forhold (#883), som skrives i en anden orden; derfor afgør dagen inden for samme år.
// Uden år eller dag arves den fra embedet lige før, så bogens orden holder. `gruppe` er udgaveposten (relationens
// subjekt_id): et »s.å.« i 2018-20 må ikke arve fra et 1939-embede.
export function embedeNoegleTaeller(): (gruppe: string, periode: string | null | undefined) => number | null {
  const sidste = new Map<string, number>();
  return (gruppe, periode) => {
    const foer = sidste.get(gruppe) ?? null;
    const egen = egetStartAar(periode);
    const aar = egen ?? (foer == null ? null : Math.floor(foer / 10000));
    if (aar == null) return null;
    const arvet = foer != null && Math.floor(foer / 10000) === aar ? foer % 10000 : 0;
    const noegle = aar * 10000 + (startDag(periode) ?? arvet);
    sidste.set(gruppe, noegle);
    return noegle;
  };
}
