// Samling af kortpunkter pr. sted (kort spor 4, del 1): tal = personer + godser, lag, periode og
// dubletfletning. Ren logik over GeoPoint[] — web og mobil bruger samme funktion.
import { periodeStatus } from './geoSelectors';
import { stedEtiket } from './stedEtiket';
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
  /** Seglets tal = antal rækker i stedets boks (en vielse 1, en person med flere begivenheder 1, et gods 1). */
  antal: number;
  /** Rækkerne fordelt på art; summerer til `antal`. */
  antalPr: { personer: number; vielser: number; godser: number };
  omtrentlig: 'alle' | 'nogle' | 'ingen';
  skyggeM?: number | null; // største skyggeradius (meter) blandt stedets punkter; null = ingen skygge (#627)
  punkter: GeoPoint[];
  begivenheder?: GeoPoint[]; // Synlige originaler til begivenhedstekst før kortets dubletfletning.
  /** Stedets uflettede punkter, der har passeret periodefilteret (altid sat): grundlaget for boksens rækker. */
  originaler: GeoPoint[];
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
  visOriginal: (p: GeoPoint) => boolean,
  visBegivenhed?: (p: GeoPoint) => boolean,
): KortStedSamlet {
  // Strengt inputrækkefølge (ikke fletningens), så navnevalg ved lige mange er forudsigeligt.
  const originaler = punkter.flatMap((p) => kilder.get(p) ?? [p])
    .sort((a, b) => (orden.get(a) ?? 0) - (orden.get(b) ?? 0));
  const { navn, ogsaa } = navneFor(originaler);
  const begivenheder = visBegivenhed && originaler.some((p) => p.kind !== 'estate' && p.detalje?.trim())
    ? originaler.filter((p) => p.kind !== 'estate' && visBegivenhed(p))
    : undefined;
  const lag = new Set(punkter.map((p) => lagFor(p.kind)));
  const usikre = punkter.filter((p) => p.omtrentlig).length;
  const sted: KortStedSamlet = {
    noegle,
    lat: punkter[0].lat,
    lon: punkter[0].lon,
    navn,
    ogsaa,
    lag: KORT_LAG.filter((l) => lag.has(l)),
    antal: 0,
    antalPr: { personer: 0, vielser: 0, godser: 0 },
    omtrentlig: usikre === 0 ? 'ingen' : usikre === punkter.length ? 'alle' : 'nogle',
    skyggeM: punkter.reduce<number | null>((m, p) => (p.skyggeM != null ? Math.max(m ?? 0, p.skyggeM) : m), null),
    punkter,
    originaler: originaler.filter(visOriginal),
    ...(begivenheder ? { begivenheder } : {}),
  };
  // Samme rækker som boksen (uden fokus); navnene påvirker ikke optællingen.
  const antalPr = { personer: 0, vielser: 0, godser: 0 };
  for (const r of kortStedRaekker(sted, { navn: () => '' })) {
    if (r.art === 'person') antalPr.personer++;
    else if (r.art === 'vielse') antalPr.vielser++;
    else if (r.art === 'gods') antalPr.godser++;
  }
  sted.antalPr = antalPr;
  sted.antal = antalPr.personer + antalPr.vielser + antalPr.godser;
  return sted;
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
    (p) => !periode || periodeStatus(p, periode) === 'inde',
    opts?.medBegivenheder ? (p) => !periode || periodeStatus(p, periode) === 'inde' : undefined)).sort(sorter);
  const graaSteder = [...graa]
    .filter(([k]) => !viste.has(k))
    .map(([k, ps]) => byggSted(k, ps, kilder, orden,
      (p) => !periode || periodeStatus(p, periode) === 'uden-aar',
      opts?.medBegivenheder && periode ? (p) => periodeStatus(p, periode) === 'uden-aar' : undefined))
    .sort(sorter);
  // Samme steder som de grå, men uafhængigt af visUdenAar; tæller personer/godser (entitetsnøglen fra fletningen) én gang.
  // Personoptælling til filterpanelet (personId + partnere + estateId): en vielse tæller begge partnere. Bevidst
  // IKKE seglets `antal`, der tæller rækker i boksen (22/12).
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

/** Begivenhedens verbum (småt), delt af web og mobil. Mobilens tekster er uændrede. */
export const BEGIVENHED_VERBUM: Record<GeoKind, string> = {
  estate: 'gods', fødsel: 'født', dåb: 'døbt', død: 'død',
  begravelse: 'begravet', bisættelse: 'bisat', vielse: 'viet',
};

export type KortPartner = { id: string; navn: string };
export type KortRaekke =
  | { art: 'person'; noegle: string; id: string; lag: KortLag[]; fra: number | null; til: number | null; steder: string[] }
  | {
    art: 'vielse'; noegle: string; partnere: KortPartner[]; fra: number | null; til: number | null; steder: string[];
    /** Rækken står i fokus: `partnere` er fokuspersonens synlige ægtefælle(r) (ofte ingen). */
    fokus: boolean;
    /** De originale punkter, der indgår i rækken (til fx mobilens periodeetiket). */
    punkter: GeoPoint[];
  }
  | { art: 'begivenhed'; noegle: string; kind: GeoKind; tekst: string; fra: number | null; til: number | null; steder: string[] }
  | { art: 'gods'; noegle: string; id: string; navn: string };

function aarSpaend(punkter: GeoPoint[]): { fra: number | null; til: number | null } {
  // Pr. spænd: nedre bidrag = fra ?? til, øvre bidrag = til ?? fra, så et spænd med kun ét endepunkt aldrig forsvinder.
  const nedre = punkter.flatMap((p) => p.aar.map((a) => a.fra ?? a.til)).filter((v): v is number => v != null);
  const oevre = punkter.flatMap((p) => p.aar.map((a) => a.til ?? a.fra)).filter((v): v is number => v != null);
  const lo = nedre.length ? Math.min(...nedre) : null;
  const hi = oevre.length ? Math.max(...oevre) : null;
  return { fra: lo, til: hi };
}

/** Samlet år-spænd (`p.aar`) for en gruppe punkter — samme regel på web og mobil (R13). */
export const kortAarSpaend = aarSpaend;

// Nøglen til en vielsesrække, eller null når vielsen vises som personrække (kun én synlig partner uden fokus).
// Med to synlige partnere er nøglen de sorterede partnere (samme par gift flere gange = én række); med færre er nøglen
// unionId, så to vielser med skjulte ægtefæller aldrig smelter sammen.
function vielseNoegle(p: GeoPoint, fokusPersonId?: string): string | null {
  if (p.kind !== 'vielse') return null;
  const synlige = [...new Set(p.partnere ?? [])].sort();
  if (synlige.length >= 2) return 'u:' + synlige.join(',');
  const fokuseret = fokusPersonId != null && synlige.includes(fokusPersonId);
  if (synlige.length === 1 && !fokuseret) return null;
  return 'uid:' + (p.unionId ?? p.factId ?? p.placeId);
}

type MedSortNavn = KortRaekke & { sortNavn: string };

// Præciseringen vises kun, når bogen har en (som mobilens ark); den følger den konkrete begivenhed.
const praeciseringer = (ps: GeoPoint[]) => [...new Set(ps.filter((p) => p.detalje?.trim()).map(stedEtiket))];

/**
 * Rækkerne i stedets boks: personer, vielser (ét ægtepar = én række), godser — og med `fokusPersonId` fokuspersonens
 * egne begivenheder som tekstrækker. Bygges af stedets uflettede originaler (`sted.originaler`), så fødsel og dåb
 * ikke smelter sammen. Ægtefæller tages kun fra punktets synlige `partnere`.
 */
/** Stedets tal som tekst, kun de ikke-tomme dele: »3 personer · 1 vielse · 2 godser« (ental: person, vielse, gods). */
export function kortStedTalTekst(antalPr: KortStedSamlet['antalPr']): string {
  return [
    antalPr.personer ? `${antalPr.personer} ${antalPr.personer === 1 ? 'person' : 'personer'}` : '',
    antalPr.vielser ? `${antalPr.vielser} ${antalPr.vielser === 1 ? 'vielse' : 'vielser'}` : '',
    antalPr.godser ? `${antalPr.godser} ${antalPr.godser === 1 ? 'gods' : 'godser'}` : '',
  ].filter(Boolean).join(' · ');
}

export function kortStedRaekker(
  sted: KortStedSamlet,
  opts: { fokusPersonId?: string; navn: (personId: string) => string },
): KortRaekke[] {
  const fokus = opts.fokusPersonId;
  const prPerson = new Map<string, GeoPoint[]>();
  const vielser = new Map<string, { punkter: GeoPoint[]; partnere: string[] }>();
  const godser = new Map<string, string>();
  const egne: GeoPoint[] = [];
  for (const p of sted.originaler) {
    if (p.estateId) {
      if (!godser.has(p.estateId)) godser.set(p.estateId, p.navn);
      continue;
    }
    const vk = vielseNoegle(p, fokus);
    if (vk) {
      const g = vielser.get(vk) ?? { punkter: [], partnere: [...new Set(p.partnere ?? [])] };
      g.punkter.push(p);
      vielser.set(vk, g);
      continue;
    }
    if (p.kind === 'vielse') {
      for (const id of p.partnere ?? []) prPerson.set(id, [...(prPerson.get(id) ?? []), p]);
    } else if (p.personId) {
      if (fokus != null && p.personId === fokus) egne.push(p);
      else prPerson.set(p.personId, [...(prPerson.get(p.personId) ?? []), p]);
    }
  }

  const raekker: MedSortNavn[] = [];
  for (const [id, punkter] of prPerson) {
    raekker.push({
      art: 'person', noegle: 'p:' + id, id, lag: [...new Set(punkter.map((p) => lagFor(p.kind)))],
      ...aarSpaend(punkter), steder: praeciseringer(punkter), sortNavn: opts.navn(id),
    });
  }
  for (const [noegle, g] of vielser) {
    const partnere = g.partnere
      .filter((id) => id !== fokus)
      .map((id) => ({ id, navn: opts.navn(id) }))
      .sort((a, b) => a.navn.localeCompare(b.navn, 'da'));
    raekker.push({
      art: 'vielse', noegle, partnere, fokus: fokus != null && g.partnere.includes(fokus), punkter: g.punkter,
      ...aarSpaend(g.punkter), steder: praeciseringer(g.punkter), sortNavn: partnere[0]?.navn ?? '',
    });
  }
  // Fokuspersonens egne begivenheder: én række pr. slags (samme begivenhed fra flere udgaver samles), med hele spændet.
  const prSlags = new Map<GeoKind, GeoPoint[]>();
  for (const p of egne) prSlags.set(p.kind, [...(prSlags.get(p.kind) ?? []), p]);
  for (const [kind, ps] of prSlags) {
    const verbum = BEGIVENHED_VERBUM[kind];
    const { fra, til } = aarSpaend(ps);
    const aarTekst = fra == null ? '' : til == null || til === fra ? ` ${fra}` : ` ${fra}–${til}`;
    const tekst = verbum.charAt(0).toUpperCase() + verbum.slice(1) + (kind === 'fødsel' || kind === 'død' ? aarTekst : '');
    raekker.push({ art: 'begivenhed', noegle: 'b:' + kind, kind, tekst, fra, til, steder: praeciseringer(ps), sortNavn: tekst });
  }

  const aar = (r: KortRaekke) => (r.art === 'gods' ? null : r.fra) ?? Infinity;
  const efter = (a: MedSortNavn, b: MedSortNavn) => aar(a) - aar(b) || a.sortNavn.localeCompare(b.sortNavn, 'da');
  const tilGods: MedSortNavn[] = [...godser].map(([id, navn]) => (
    { art: 'gods', noegle: 'g:' + id, id, navn, sortNavn: navn }));
  return [...raekker.sort(efter), ...tilGods.sort(efter)].map(({ sortNavn: _sortNavn, ...r }) => r as KortRaekke);
}
