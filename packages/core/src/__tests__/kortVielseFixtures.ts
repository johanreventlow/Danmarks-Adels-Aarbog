// Delt fixture for vielsesrækkerne (runde 2, G1): samme punkter køres gennem kernens kortStedRaekker (web) og mobilens ark,
// som bygger på den samme kernefunktion, og begge skal give de samme nøgler, årsspænd og præciseringer.
// Alle navne, år og id'er er opdigtede (repoet er offentligt).
import type { GeoPoint, Periode } from '../types';

export const VIELSE_NAVNE: Record<string, string> = { p1: 'Anna Test', p2: 'Bent Test' };

let taeller = 0;
const aar = (fra: number | null, til: number | null = fra) => [{ fra, til, omtrentlig: false, relationId: null }];
function vielse(over: Partial<GeoPoint>): GeoPoint {
  taeller += 1;
  return {
    placeId: 'vl' + taeller, navn: 'Testby', lat: 55.1, lon: 11.2, kind: 'vielse', personId: null, estateId: null,
    unionId: 'f1', year: null, aar: [], aarUfuldstaendig: false, stedType: null, omtrentlig: false, laantFra: null,
    partnere: ['p1', 'p2'], ...over,
  };
}

export type ForventetVielseRaekke = {
  noegle: string; partnere: string[]; fra: number | null; til: number | null; steder: string[];
  /** Det synlige årstal/spænd på begge flader (tom = intet årstal). */
  aarTekst: string;
  /** Navnene på rækkens links, i rækkefølge (tom = ingen links, fx skjult ægtefælle). */
  links: string[];
};
export type VielseTilfaelde = {
  navn: string;
  punkter: GeoPoint[];
  periode?: Periode | null;
  visUdenAar?: boolean;
  /** Boksen/arket for en bestemt person (livsrejsen eller en persons eget kort). */
  fokusPersonId?: string;
  /** Det rene grå sted (kun udaterede punkter) i stedet for det almindelige. */
  graa?: boolean;
  forventet: ForventetVielseRaekke[];
};

export const VIELSE_TILFAELDE: VielseTilfaelde[] = [
  {
    // (a) Samme par, to unionId: ét år 1783 og ét med fra 1790 og ingen til = én række med spændet 1783–1790.
    navn: 'samme par, to unionId, 1783 og fra 1790',
    punkter: [
      vielse({ unionId: 'f1', year: 1783, aar: aar(1783) }),
      vielse({ unionId: 'f2', year: 1790, aar: aar(1790, null) }),
    ],
    forventet: [{ noegle: 'u:p1,p2', partnere: ['p1', 'p2'], fra: 1783, til: 1790, steder: [], aarTekst: '1783–1790', links: ['Anna Test', 'Bent Test'] }],
  },
  {
    // (b1) Samme par, én dateret 1783 og én udateret med præcisering; periode 1780–1795, »vis uden årstal« slået til:
    // det almindelige sted viser kun den daterede (den udaterede hører til det grå lag).
    navn: 'dateret og udateret på samme sted, periode og vis uden årstal',
    punkter: [
      vielse({ unionId: 'f1', year: 1783, aar: aar(1783) }),
      vielse({ unionId: 'f2', aar: [], detalje: 'i kapellet' }),
    ],
    periode: { fra: 1780, til: 1795 },
    visUdenAar: true,
    forventet: [{ noegle: 'u:p1,p2', partnere: ['p1', 'p2'], fra: 1783, til: 1783, steder: [], aarTekst: '1783', links: ['Anna Test', 'Bent Test'] }],
  },
  {
    // (b2) Et rent gråt sted: kun den udaterede vielse, med sin præcisering.
    navn: 'rent gråt sted',
    punkter: [
      vielse({ unionId: 'f1', year: 1783, aar: aar(1783), lat: 56.5, lon: 10.5 }),
      vielse({ unionId: 'f2', aar: [], detalje: 'i kapellet' }),
    ],
    periode: { fra: 1780, til: 1795 },
    visUdenAar: true,
    graa: true,
    forventet: [{ noegle: 'u:p1,p2', partnere: ['p1', 'p2'], fra: null, til: null, steder: ['Testby (i kapellet)'], aarTekst: '', links: ['Anna Test', 'Bent Test'] }],
  },
  {
    // (d) Samme par, én vielse med kun slutår (til 1770) og én med kun startår (fra 1790) = spændet 1770–1790.
    navn: 'kun til 1770 og kun fra 1790',
    punkter: [
      vielse({ unionId: 'f1', aar: aar(null, 1770) }),
      vielse({ unionId: 'f2', aar: aar(1790, null) }),
    ],
    forventet: [{ noegle: 'u:p1,p2', partnere: ['p1', 'p2'], fra: 1770, til: 1790, steder: [], aarTekst: '1770–1790', links: ['Anna Test', 'Bent Test'] }],
  },
  {
    // (c) Samme synlige person, samme skjulte ægtefælle, to unionId, samme år og præcisering = to rækker.
    navn: 'samme skjulte ægtefælle, to unionId',
    punkter: [
      vielse({ unionId: 'f1', partnere: ['p1'], year: 1783, aar: aar(1783), detalje: 'i kapellet' }),
      vielse({ unionId: 'f2', partnere: ['p1'], year: 1783, aar: aar(1783), detalje: 'i kapellet' }),
    ],
    fokusPersonId: 'p1',
    forventet: [
      { noegle: 'uid:f1', partnere: [], fra: 1783, til: 1783, steder: ['Testby (i kapellet)'], aarTekst: '1783', links: [] },
      { noegle: 'uid:f2', partnere: [], fra: 1783, til: 1783, steder: ['Testby (i kapellet)'], aarTekst: '1783', links: [] },
    ],
  },
];
