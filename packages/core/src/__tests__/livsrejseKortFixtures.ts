// Kanttilfælde for kortet »Livsrejse« på personsiden (minikort + fuldskærm). Formen er hentet fra virkelige, afdøde poster
// i prod (læse-opslag 20/12): antal steder, afstande, hule/lånte punkter, flere vielser, navnelængde. Navne, år OG steder
// er opdigtede eller udskiftede, så intet tilfælde peger på en virkelig person — repoet er offentligt. Koordinaterne er
// offentlige stednavnes.
import type { GeoKind, GeoPoint } from '../types';

let naeste = 0;
const pkt = (
  kind: GeoKind,
  navn: string,
  lat: number,
  lon: number,
  over: Partial<GeoPoint> = {},
): GeoPoint => ({
  placeId: `sted-${++naeste}`,
  navn,
  factId: `f-${naeste}`,
  detalje: null,
  lat,
  lon,
  kind,
  personId: kind === 'vielse' ? null : 'k-person',
  estateId: null,
  unionId: kind === 'vielse' ? `f-u${naeste}` : null,
  year: null,
  aar: [],
  aarUfuldstaendig: false,
  stedType: null,
  omtrentlig: false,
  laantFra: null,
  skyggeM: null,
  ...over,
});

export type LivsrejseKanttilfaelde = {
  /** Hvad tilfældet prøver. */
  beskrivelse: string;
  /** Opdigtet visningsnavn (længden svarer til tvillingens). */
  personNavn: string;
  points: GeoPoint[];
  /** Antal segl kortet tegner (ét pr. koordinat, samlKortSteder). */
  forventetSteder: number;
  /** Kortet spænder over mere end én landsdel (fitBounds styrer zoom, ikke loftet). */
  bredtUdsnit: boolean;
};

const EGESKOV = [55.1767, 10.49] as const;
const KOEBENHAVN = [55.676111111, 12.568888888] as const;
const AUGSBURG = [48.3705, 10.8978] as const;

export const LIVSREJSE_KANTTILFAELDE: Record<string, LivsrejseKanttilfaelde> = {
  etSted: {
    beskrivelse: 'Fem begivenheder på ét og samme punkt (Fyn) — grunden til opgaven: må ikke starte på byniveau',
    personNavn: 'Frederik Anton Holger Testesen',
    points: [
      pkt('fødsel', 'Egeskov', ...EGESKOV, { year: 1790 }),
      pkt('dåb', 'Egeskov', ...EGESKOV, { year: 1790 }),
      pkt('vielse', 'Egeskov', ...EGESKOV, { year: 1815 }),
      pkt('død', 'Egeskov', ...EGESKOV, { year: 1860 }),
      pkt('begravelse', 'Egeskov', ...EGESKOV, { year: 1860 }),
    ],
    forventetSteder: 1,
    bredtUdsnit: false,
  },
  etStedSydslesvig: {
    beskrivelse: 'Ét punkt syd for grænsen (Angel) og ingen titel — landsdelsudsnittet skal vise, at det er Sydslesvig',
    personNavn: 'Hans Testmann',
    points: [
      pkt('fødsel', 'Gelting', 54.75, 9.9, { year: 1830 }),
      pkt('vielse', 'Gelting', 54.75, 9.9, { year: 1858 }),
      pkt('død', 'Gelting', 54.75, 9.9, { year: 1895 }),
      pkt('begravelse', 'Gelting', 54.75, 9.9, { year: 1895 }),
    ],
    forventetSteder: 1,
    bredtUdsnit: false,
  },
  taetPaaHinanden: {
    beskrivelse: 'To steder ca. 120 m fra hinanden i samme by (by + kirke), kun årstal, ingen titel — seglene overlapper i minikortet',
    personNavn: 'Karen Sophie Prøvesen',
    points: [
      pkt('fødsel', 'Viborg', 56.451, 9.402, { year: 1760 }),
      pkt('dåb', 'Viborg Domkirke', 56.4519, 9.403, { year: 1760, stedType: 'kirke' }),
      pkt('død', 'Viborg', 56.451, 9.402, { year: 1761 }),
      pkt('begravelse', 'Viborg Domkirke', 56.4519, 9.403, { year: 1761, stedType: 'kirke' }),
    ],
    forventetSteder: 2,
    bredtUdsnit: false,
  },
  laantOgOmtrentlig: {
    beskrivelse: 'Fødselsår »ca.«, ingen titel; et lånt punkt (kirke → byen, skygge) og et omtrentligt (hult) punkt ca. 30 km væk',
    personNavn: 'Otto Prøvemand',
    points: [
      pkt('fødsel', 'Eutin', 54.14, 10.62, { year: 1700, omtrentlig: true }),
      pkt('død', 'Lübeck', 53.866, 10.685, { year: 1780 }),
      pkt('begravelse', 'Marienkirche, Lübeck', 53.866, 10.685, {
        year: 1780, stedType: 'kirke', omtrentlig: true, laantFra: 'Lübeck', skyggeM: 3000,
      }),
    ],
    // Lånt punkt har långiverens koordinat, så byen og kirken deler segl.
    forventetSteder: 2,
    bredtUdsnit: false,
  },
  toVielserSammeSted: {
    beskrivelse: 'To ægteskaber, begge viet samme sted; posten findes i to udgaver — vielserne stables på ét segl',
    personNavn: 'Christoffer Testrup',
    points: [
      pkt('fødsel', 'København', ...KOEBENHAVN, { year: 1650 }),
      pkt('vielse', 'København', ...KOEBENHAVN, { year: 1675 }),
      pkt('vielse', 'København', ...KOEBENHAVN, { year: 1690 }),
      pkt('død', 'Gammel Estrup', 56.43, 10.35, { year: 1715 }),
      pkt('begravelse', 'Haderslev Domkirke', 55.2497, 9.4887, { year: 1715, stedType: 'kirke' }),
    ],
    forventetSteder: 3,
    bredtUdsnit: true,
  },
  udgaverUenige: {
    beskrivelse: 'Nyeste udgave har kun dødsstedet; vielsesstederne kommer fra ældre udgaver og er indbyrdes uenige',
    personNavn: 'Bernhard Ulrich Teodor von Prøve‑Eksempelholm',
    points: [
      pkt('død', 'Plön', 54.16, 10.42, { year: 1890 }),
      pkt('vielse', 'Egeskov', ...EGESKOV, { year: 1850 }),
      pkt('vielse', 'Oldenburg in Holstein', 54.29, 10.88, { year: 1850 }),
      pkt('vielse', 'Holmens Kirke, København', 55.6763, 12.5821, { year: 1850, stedType: 'kirke' }),
    ],
    forventetSteder: 4,
    bredtUdsnit: true,
  },
  langtNavnLangtVaek: {
    beskrivelse: 'Meget langt navn (over 80 tegn, hårde bindestreger), ingen forældre; Fyn + et lånt, hult punkt i Bayern',
    personNavn: 'Henriette‑Charlotte Wilhelmine Augusta Friederike Amalie Sophie von Eksempelberg‑Prøvenstein‑Testrup',
    points: [
      pkt('vielse', 'Göggingen', ...AUGSBURG, { year: 1910, omtrentlig: true, laantFra: 'Augsburg', skyggeM: 8000 }),
      pkt('død', 'Faaborg', 55.095, 10.242, { year: 1970 }),
    ],
    forventetSteder: 2,
    bredtUdsnit: true,
  },
  mangeStederKlynge: {
    beskrivelse: 'Seks steder: tre ved Maribo inden for 3 km (klynge i fuldskærm), København, Odense og Bayern; to ægteskaber',
    personNavn: 'Georg Valdemar Kasper Ingolf Testesen',
    points: [
      pkt('fødsel', 'Maribo', 54.7766, 11.5007, { year: 1860 }),
      pkt('dåb', 'Maribo Domkirke', 54.7748, 11.4969, { year: 1860, stedType: 'kirke' }),
      pkt('vielse', 'Holmens Kirke, København', 55.6763, 12.5821, { year: 1888, stedType: 'kirke' }),
      pkt('vielse', 'Göggingen', ...AUGSBURG, { year: 1905, omtrentlig: true, laantFra: 'Augsburg', skyggeM: 8000 }),
      pkt('død', 'Odense', 55.3959, 10.3883, { year: 1925 }),
      pkt('begravelse', 'Hunseby', 54.785, 11.52, { year: 1925 }),
    ],
    forventetSteder: 6,
    bredtUdsnit: true,
  },
};
