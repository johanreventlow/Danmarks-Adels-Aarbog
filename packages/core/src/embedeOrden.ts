// Embedernes kronologi på personsiden (#444). Bogen skriver ofte et embedes periode relativt til embedet lige før:
// »s.å. (14. dec.)« (samme år), »s.m.«, »s.d.«, eller slet ingen periode. Sådan en periode har intet eget startår,
// og »s.å.-1847« har kun et slutår — sorteret på første årstal ville den stå ved 1847. Derfor arver den årstallet
// fra embedet lige før i bogens rækkefølge, inden for samme udgavepost; findes intet, er året ukendt (null).
import { parseYear } from './fields';

const RELATIV = /^\s*s\.\s?[åamd]\./i;

// Periodens eget startår, eller null når perioden er tom eller begynder relativt (»s.å.«, »s.m.«, »s.d.«).
export function egetStartAar(periode: string | null | undefined): number | null {
  if (periode == null || !periode.trim() || RELATIV.test(periode)) return null;
  return parseYear(periode);
}

// Sorteringsår for embeder, der gives én ad gangen i bogens rækkefølge (relation.id). `gruppe` er udgaveposten
// (relationens subjekt_id): et »s.å.« i 2018-20 må ikke arve fra et 1939-embede.
export function embedeAarTaeller(): (gruppe: string, periode: string | null | undefined) => number | null {
  const sidste = new Map<string, number>();
  return (gruppe, periode) => {
    const egen = egetStartAar(periode);
    if (egen != null) {
      sidste.set(gruppe, egen);
      return egen;
    }
    return sidste.get(gruppe) ?? null;
  };
}
