// Samling af kortpunkter pr. sted (kort spor 4, del 1): tal = personer + godser, lag, periode og
// dubletfletning. Ren logik over GeoPoint[] — web og mobil bruger samme funktion.
import { periodeStatus } from './geoSelectors';
import type { GeoKind, GeoPoint, Periode } from './types';

export type KortLag = 'foedsel' | 'vielse' | 'doed' | 'begravelse' | 'gods';
export const KORT_LAG: readonly KortLag[] = ['foedsel', 'vielse', 'doed', 'begravelse', 'gods'];

export function lagFor(kind: GeoKind): KortLag {
  switch (kind) {
    case 'fødsel':
    case 'dåb':
      return 'foedsel';
    case 'vielse':
      return 'vielse';
    case 'død':
      return 'doed';
    case 'begravelse':
    case 'bisættelse':
      return 'begravelse';
    case 'estate':
      return 'gods';
  }
}

// Samme nøgle som mobile/src/data/kort.ts: koordinater rundet til 5 decimaler. Negativ nul (-0.00000)
// normaliseres, så to punkter ved nul-meridianen/ækvator får samme nøgle.
export function stedsnoegle(p: { lat: number; lon: number }): string {
  const fmt = (v: number) => {
    const s = v.toFixed(5);
    return s === '-0.00000' ? '0.00000' : s;
  };
  return `${fmt(p.lat)},${fmt(p.lon)}`;
}

export type KortStedSamlet = {
  noegle: string;
  lat: number;
  lon: number;
  navn: string;
  ogsaa: string[];
  lag: KortLag[];
  antal: number;
  omtrentlig: 'alle' | 'nogle' | 'ingen';
  skyggeM?: number | null; // største skyggeradius (meter) blandt stedets punkter; null = ingen skygge (#627)
  punkter: GeoPoint[];
  begivenheder?: GeoPoint[]; // Synlige originaler til begivenhedstekst før kortets dubletfletning.
};
export type KortSamling = {
  steder: KortStedSamlet[];
  graa: KortStedSamlet[];
  /** Antal punkter pr. lag efter periode, men uafhængigt af `lag`-valget (så et slukket lag stadig viser sit tal). */
  lagtal: Record<KortLag, number>;
  /**
   * Forskellige personer/godser med udaterede punkter i de valgte lag (kun med periode, ellers 0), på steder uden
   * punkter i perioden. Beregnes uanset `visUdenAar`, så tallet kan stå ved siden af valget.
   */
  udenAar: number;
};

function deltager(p: GeoPoint): string {
  if (p.estateId) return 'g:' + p.estateId;
  if (p.kind === 'vielse') return 'u:' + (p.partnere && p.partnere.length > 0 ? p.partnere.join(',') : p.unionId);
  return 'p:' + p.personId;
}

// Interne bogføring: hvilke oprindelige punkter hvert flettet punkt dækker (til navne før fletning).
function flet(points: GeoPoint[]): {
  flettet: GeoPoint[]; kilder: Map<GeoPoint, GeoPoint[]>; orden: Map<GeoPoint, number>;
} {
  const efterNoegle = new Map<string, GeoPoint>();
  const kilder = new Map<GeoPoint, GeoPoint[]>();
  const orden = new Map<GeoPoint, number>(); // oprindelig placering i input (første forekomst)
  const flettet: GeoPoint[] = [];
  for (const [i, p] of points.entries()) {
    if (!orden.has(p)) orden.set(p, i);
    const nk = `${lagFor(p.kind)}|${deltager(p)}|${stedsnoegle(p)}`;
    const første = efterNoegle.get(nk);
    if (!første) {
      const ny: GeoPoint = { ...p, aar: [...p.aar] };
      efterNoegle.set(nk, ny);
      kilder.set(ny, [p]);
      flettet.push(ny);
      continue;
    }
    første.aar = første.aar.concat(p.aar);
    første.aarUfuldstaendig = første.aarUfuldstaendig || p.aarUfuldstaendig;
    første.omtrentlig = første.omtrentlig || p.omtrentlig;
    if (p.skyggeM != null) første.skyggeM = Math.max(første.skyggeM ?? 0, p.skyggeM);
    første.year = første.year ?? p.year;
    kilder.get(første)!.push(p);
  }
  return { flettet, kilder, orden };
}

export function fletDubletter(points: GeoPoint[]): GeoPoint[] {
  return flet(points).flettet;
}

function navneFor(originaler: GeoPoint[]): { navn: string; ogsaa: string[] } {
  const godser = new Set(originaler.filter((p) => p.estateId).map((p) => p.estateId));
  const distinkte: string[] = [];
  for (const p of originaler) if (!distinkte.includes(p.navn)) distinkte.push(p.navn);
  let navn: string | undefined;
  if (godser.size === 1) navn = originaler.find((p) => p.estateId)!.navn;
  else {
    const antal = new Map<string, number>();
    for (const p of originaler) if (!p.estateId) antal.set(p.navn, (antal.get(p.navn) ?? 0) + 1);
    let bedst = 0;
    for (const [n, c] of antal) {
      if (c > bedst) {
        bedst = c;
        navn = n;
      }
    }
  }
  navn ??= distinkte[0] ?? '';
  // Godsnavne er ikke alternative stednavne (boksen lister godserne ved navn): kun stednavne fra ikke-godspunkter.
  const stednavne: string[] = [];
  for (const p of originaler) if (!p.estateId && !stednavne.includes(p.navn)) stednavne.push(p.navn);
  return { navn, ogsaa: stednavne.filter((n) => n !== navn) };
}

function byggSted(
  noegle: string, punkter: GeoPoint[], kilder: Map<GeoPoint, GeoPoint[]>, orden: Map<GeoPoint, number>,
  visBegivenhed?: (p: GeoPoint) => boolean,
): KortStedSamlet {
  // Strengt inputrækkefølge (ikke fletningens), så navnevalg ved lige mange er forudsigeligt.
  const originaler = punkter.flatMap((p) => kilder.get(p) ?? [p])
    .sort((a, b) => (orden.get(a) ?? 0) - (orden.get(b) ?? 0));
  const { navn, ogsaa } = navneFor(originaler);
  const begivenheder = visBegivenhed && originaler.some((p) => p.kind !== 'estate' && p.detalje?.trim())
    ? originaler.filter((p) => p.kind !== 'estate' && visBegivenhed(p))
    : undefined;
  const personer = new Set<string>();
  const godser = new Set<string>();
  for (const p of punkter) {
    if (p.personId) personer.add(p.personId);
    for (const id of p.partnere ?? []) personer.add(id);
    if (p.estateId) godser.add(p.estateId);
  }
  const lag = new Set(punkter.map((p) => lagFor(p.kind)));
  const usikre = punkter.filter((p) => p.omtrentlig).length;
  return {
    noegle,
    lat: punkter[0].lat,
    lon: punkter[0].lon,
    navn,
    ogsaa,
    lag: KORT_LAG.filter((l) => lag.has(l)),
    antal: personer.size + godser.size,
    omtrentlig: usikre === 0 ? 'ingen' : usikre === punkter.length ? 'alle' : 'nogle',
    skyggeM: punkter.reduce<number | null>((m, p) => (p.skyggeM != null ? Math.max(m ?? 0, p.skyggeM) : m), null),
    punkter,
    ...(begivenheder ? { begivenheder } : {}),
  };
}

export function samlKortSteder(
  points: GeoPoint[],
  opts?: { lag?: readonly KortLag[]; periode?: Periode | null; visUdenAar?: boolean; medBegivenheder?: boolean },
): KortSamling {
  const lagSet = new Set(opts?.lag ?? KORT_LAG);
  const periode = opts?.periode ?? null;
  const visUdenAar = opts?.visUdenAar ?? true;

  // Fletningen er pr. lag, så den kan ske over alle punkter; lagfilteret anvendes bagefter.
  const { flettet, kilder, orden } = flet(points);

  const lagtal: Record<KortLag, number> = { foedsel: 0, vielse: 0, doed: 0, begravelse: 0, gods: 0 };
  const vist: GeoPoint[] = [];
  const graaKandidater: GeoPoint[] = [];
  const udaterede: GeoPoint[] = [];
  for (const p of flettet) {
    const lag = lagFor(p.kind);
    const s = periode ? periodeStatus(p, periode) : 'inde';
    if (s === 'inde') lagtal[lag] += 1;
    if (!lagSet.has(lag)) continue;
    if (s === 'inde') vist.push(p);
    else if (s === 'uden-aar') {
      udaterede.push(p);
      if (visUdenAar) graaKandidater.push(p);
    }
  }

  const grupper = (ps: GeoPoint[]) => {
    const m = new Map<string, GeoPoint[]>();
    for (const p of ps) {
      const k = stedsnoegle(p);
      const g = m.get(k);
      if (g) g.push(p);
      else m.set(k, [p]);
    }
    return m;
  };
  const viste = grupper(vist);
  const graa = grupper(graaKandidater);
  const sorter = (a: KortStedSamlet, b: KortStedSamlet) => (a.noegle < b.noegle ? -1 : a.noegle > b.noegle ? 1 : 0);
  const steder = [...viste].map(([k, ps]) => byggSted(k, ps, kilder, orden,
    opts?.medBegivenheder ? (p) => !periode || periodeStatus(p, periode) === 'inde' : undefined)).sort(sorter);
  const graaSteder = [...graa]
    .filter(([k]) => !viste.has(k))
    .map(([k, ps]) => byggSted(k, ps, kilder, orden,
      opts?.medBegivenheder && periode ? (p) => periodeStatus(p, periode) === 'uden-aar' : undefined))
    .sort(sorter);
  // Samme steder som de grå, men uafhængigt af visUdenAar; tæller personer/godser (entitetsnøglen fra fletningen) én gang.
  // Samme optælling som stedets `antal` (personId + partnere + estateId), så en vielse tæller begge partnere.
  const udenAarIder = new Set<string>();
  for (const p of udaterede) {
    if (viste.has(stedsnoegle(p))) continue;
    if (p.personId) udenAarIder.add('p:' + p.personId);
    for (const id of p.partnere ?? []) udenAarIder.add('p:' + id);
    if (p.estateId) udenAarIder.add('g:' + p.estateId);
  }
  const udenAar = udenAarIder.size;
  return { steder, graa: graaSteder, lagtal, udenAar };
}

export type SeglArtNavn = KortLag | 'samlet';
export type KortStedEgenskaber = {
  noegle: string; navn: string; antal: number; art: SeglArtNavn;
  variant: 'fuld' | 'hul' | 'graa' | 'graa-hul'; graa: boolean; visTal: boolean;
} & Record<`l_${KortLag}`, boolean>;

/** Kortets feature-felter for et sted (seglets art og variant, lagflag, tal) — fælles for web og mobil. */
export function kortStedEgenskaber(s: KortStedSamlet, graa: boolean, visTal: boolean): KortStedEgenskaber {
  const hul = s.omtrentlig !== 'ingen';
  return {
    noegle: s.noegle,
    navn: s.navn,
    antal: s.antal,
    art: s.lag.length > 1 ? 'samlet' : s.lag[0],
    variant: graa ? (hul ? 'graa-hul' : 'graa') : hul ? 'hul' : 'fuld',
    graa,
    visTal,
    l_foedsel: s.lag.includes('foedsel'),
    l_vielse: s.lag.includes('vielse'),
    l_doed: s.lag.includes('doed'),
    l_begravelse: s.lag.includes('begravelse'),
    l_gods: s.lag.includes('gods'),
  };
}
