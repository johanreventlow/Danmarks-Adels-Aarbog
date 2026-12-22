import { byggEjerraekke, distanceKm, kortStedEgenskaber, kortStedRaekker, samlKortSteder, periodeTekst, periodeStatus, stedEtiket, type EjerRaekke, type GeoKind, type GeoPoint, type KortRaekke, type KortSamling, type KortStedEgenskaber, type KortStedSamlet, type Model, type ModelPerson, type Periode, type Union } from '@daa/core';
import { ejerRelationer, ejerTekst } from './besiddelser';
import type { Aux } from './types';

type LatLon = { lat: number; lon: number };
type Omtrentlig = 'alle' | 'nogle' | 'ingen';

export type KortSted = { noegle: string; lat: number; lon: number; navn: string; slags: 'gods' | 'sted';
  antal: number; personer: number; godser: number; daempet: boolean; omtrentlig: Omtrentlig;
  egenskaber: KortStedEgenskaber; skyggeM?: number | null };
export type Kompas = 'N' | 'NØ' | 'Ø' | 'SØ' | 'S' | 'SV' | 'V' | 'NV';
export type NaerSted = { sted: KortSted; km: number; retning: Kompas | null };
type PeriodeEtiket = 'uden årstal' | 'periode omtrentlig' | null;
export type KortEjer = EjerRaekke & { periodeRaw: string; etiket: PeriodeEtiket };
export type StedGruppe = { art: 'gods'; estateId: string; navn: string; omtrentligTekst: string | null;
  ejere: { raekker: KortEjer[] }; ejerTekst: string } | { art: 'sted'; placeId: string; navn: string; omtrentligTekst: string | null };
export type BegivenhedLinje = { personId: string; navn: string; begivenheder: { kind: GeoKind; aar: number | null;
  sted: Pick<GeoPoint, 'placeId' | 'navn' | 'detalje'>; etiket: PeriodeEtiket; partnere?: { id: string; navn: string }[] }[] };
/** Vielsesrækker bygges af kernens kortStedRaekker (samme som webs boks), ikke af mobilens egen gruppering. */
export type VielseRaekke = Extract<KortRaekke, { art: 'vielse' }> & { etiket: PeriodeEtiket };
export type StedIndhold = { overskrift: string; ogsaa: string[]; slags: 'gods' | 'sted'; antalPersoner: number;
  grupper: StedGruppe[]; begivenheder: BegivenhedLinje[]; vielser: VielseRaekke[]; omtrentlig: Omtrentlig };

export function stedsnoegle(p: LatLon): string {
  const koordinat = (n: number) => n.toFixed(5).replace(/^-0\.00000$/, '0.00000');
  return `${koordinat(p.lat)},${koordinat(p.lon)}`;
}

type SynligtPunkt = { punkt: GeoPoint; personer: ModelPerson[]; union?: Union };

function synligtPunkt(punkt: GeoPoint, model: Model): SynligtPunkt | null {
  if (punkt.kind === 'estate') return { punkt, personer: [] };
  const union = punkt.kind === 'vielse' && punkt.unionId ? model.indexes.unionById[punkt.unionId] : undefined;
  const ids = punkt.kind === 'vielse' ? [union?.p1, union?.p2] : [punkt.personId];
  const personer = [...new Set(ids)].flatMap((id) => id && model.byId[id] ? [model.byId[id]] : []);
  return personer.length ? { punkt, personer, union } : null;
}

function opsummer(punkter: SynligtPunkt[]) {
  const godser = new Map<string, string>();
  const steder = new Map<string, { navn: string; antal: number }>();
  const personer = new Set<string>();
  let omtrentlige = 0;
  for (const { punkt, personer: deltagere } of punkter) {
    if (punkt.kind === 'estate' && punkt.estateId !== null) {
      godser.set(punkt.estateId, punkt.navn);
    } else {
      const sted = steder.get(punkt.placeId);
      if (sted) sted.antal++;
      else steder.set(punkt.placeId, { navn: punkt.navn, antal: 1 });
    }
    for (const person of deltagere) personer.add(person.id);
    if (punkt.omtrentlig) omtrentlige++;
  }
  const godsnavne = [...godser.values()];
  const stednavne = [...steder.values()].sort((a, b) => b.antal - a.antal).map((sted) => sted.navn);
  const navn = (godsnavne.length === 1 ? godsnavne[0] : stednavne[0] ?? godsnavne[0]) ?? punkter[0].punkt.navn;
  const omtrentlig: Omtrentlig = omtrentlige === 0 ? 'ingen' : omtrentlige === punkter.length ? 'alle' : 'nogle';
  const slags: KortSted['slags'] = punkter.some(({ punkt }) => punkt.kind === 'estate') ? 'gods' : 'sted';
  return { navn, godser, personer, stednavne, godsnavne, omtrentlig, slags };
}

// Mobilens steder fra kernens samling: tallene (personer + godser) kommer fra kernen, så web og mobil er enige.
export function kortSteder(samling: KortSamling, visTal: boolean): KortSted[] {
  const bygSted = (s: KortSamling['steder'][number], graa: boolean): KortSted => {
    const personer = new Set<string>();
    const godser = new Set<string>();
    for (const p of s.punkter) {
      if (p.personId) personer.add(p.personId);
      for (const id of p.partnere ?? []) personer.add(id);
      if (p.estateId) godser.add(p.estateId);
    }
    return {
      noegle: s.noegle, lat: s.lat, lon: s.lon, navn: s.navn, slags: s.lag.includes('gods') ? 'gods' : 'sted',
      antal: s.antal, personer: personer.size, godser: godser.size, daempet: graa, omtrentlig: s.omtrentlig,
      egenskaber: kortStedEgenskaber(s, graa, visTal), skyggeM: graa ? null : s.skyggeM ?? null,
    };
  };
  return [...samling.steder.map((s) => bygSted(s, false)), ...samling.graa.map((s) => bygSted(s, true))];
}

export function erSynligtPunkt(punkt: GeoPoint, model: Model): boolean {
  return synligtPunkt(punkt, model) !== null;
}

const RETNINGER: Kompas[] = ['N', 'NØ', 'Ø', 'SØ', 'S', 'SV', 'V', 'NV'];
const rad = Math.PI / 180;

export function kompas(fra: LatLon, til: LatLon): Kompas {
  const latFra = fra.lat * rad;
  const latTil = til.lat * rad;
  const deltaLon = (til.lon - fra.lon) * rad;
  const y = Math.sin(deltaLon) * Math.cos(latTil);
  const x = Math.cos(latFra) * Math.sin(latTil) - Math.sin(latFra) * Math.cos(latTil) * Math.cos(deltaLon);
  const grader = Math.atan2(y, x) / rad;
  return RETNINGER[(Math.round(grader / 45) + 8) % 8];
}

const grovPlacering = (noejagtighedM: number | null): boolean => noejagtighedM !== null && noejagtighedM > 1000;

export function afstandTekst(km: number, noejagtighedM: number | null): string {
  if (grovPlacering(noejagtighedM)) return `ca. ${Math.round(km)} km`;
  if (km < 1) return `${Math.round(km * 100) * 10} m`;
  return `${km.toFixed(1).replace('.', ',')} km`;
}

export function iNaerheden(
  steder: KortSted[], her: LatLon & { noejagtighedM: number | null }, opts?: { radiusKm?: number; max?: number },
): NaerSted[] {
  const { radiusKm = 50, max = 20 } = opts ?? {};
  return steder.map((sted) => ({ sted, km: distanceKm(her, sted) }))
    .filter(({ km }) => km <= radiusKm)
    .sort((a, b) => a.km - b.km)
    .slice(0, max)
    .map(({ sted, km }) => ({ sted, km, retning: grovPlacering(her.noejagtighedM) ? null : kompas(her, sted) }));
}

export function stederIUdsnit(steder: KortSted[], bbox: [number, number, number, number], max = 20):
  { steder: KortSted[]; flere: boolean } {
  const [vest, syd, oest, nord] = bbox;
  // Sammenlign østpå fra vestkanten, også over datolinjen og i en forskudt verdenskopi.
  const rundt = (grader: number) => ((grader % 360) + 360) % 360;
  const bredde = oest >= vest ? oest - vest : rundt(oest - vest);
  const iUdsnit = steder.filter(({ lat, lon }) => lat >= syd && lat <= nord && rundt(lon - vest) <= bredde);
  iUdsnit.sort((a, b) => b.antal - a.antal);
  return { steder: iUdsnit.slice(0, max), flere: iUdsnit.length > max };
}

function omtrentligTekst(punkt: GeoPoint): string | null {
  if (!punkt.omtrentlig) return null;
  return punkt.laantFra ? `Omtrentlig placering — ved ${punkt.laantFra}` : 'Omtrentlig placering';
}

function periodeEtiket(punkt: Pick<GeoPoint, 'aar' | 'aarUfuldstaendig'>, periode?: Periode | null): PeriodeEtiket {
  if (!periode) return null;
  const status = periodeStatus(punkt, periode);
  if (status === 'uden-aar') return 'uden årstal';
  if (status === 'inde' && periodeStatus({
    aar: punkt.aar.filter((s) => !s.omtrentlig), aarUfuldstaendig: false,
  }, periode) !== 'inde') return 'periode omtrentlig';
  return null;
}

function stedGrupper(punkter: SynligtPunkt[], model: Model, aux: Aux, periode?: Periode | null): StedGruppe[] {
  const godser = new Map<string, Extract<StedGruppe, { art: 'gods' }>>();
  const steder = new Map<string, Extract<StedGruppe, { art: 'sted' }>>();
  for (const { punkt } of punkter) {
    const tekst = omtrentligTekst(punkt);
    if (punkt.kind === 'estate' && punkt.estateId !== null) {
      const estateId = aux.estateById[punkt.estateId]?.id ?? punkt.estateId;
      const eksisterende = godser.get(estateId);
      if (eksisterende) {
        eksisterende.omtrentligTekst ??= tekst;
        continue;
      }
      // Ejere på et sammenlagt gods (#471) tæller på det overlevende — som godsets årsspænd i @daa/core — med og uden
      // periode, så ejerlisten ikke skifter, når en periode vælges.
      const ejere = [...(aux.ownersByEstate[estateId] ?? [])];
      for (const [oprindeligtId, raekker] of Object.entries(aux.ownersByEstate)) {
        if (oprindeligtId !== estateId && aux.estateById[oprindeligtId]?.id === estateId) ejere.push(...raekker);
      }
      const relationer = ejerRelationer(ejere);
      const spaend = new Map(punkt.aar.map((s) => [s.relationId, s]));
      const raekke = byggEjerraekke(relationer, model);
      // Behold ejerrækkens valg og rækkefølge, men vis bogens oprindelige periodetekst.
      const perioder = new Map<string, (typeof ejere)[number]>();
      for (const ejer of ejere) {
        const noegle = JSON.stringify([ejer.personId, periodeTekst(ejer.periodeRaw)]);
        if (!perioder.has(noegle)) perioder.set(noegle, ejer);
      }
      const viste = raekke.raekker.map((ejer) => {
        const relation = perioder.get(JSON.stringify([ejer.personId, ejer.periode]));
        return { ...ejer, periodeRaw: relation?.periodeRaw ?? ejer.periode, relationId: relation?.relationId };
      });
      // Hver række får sin egen periodes etiket. Ligger rækkens egen periode uden for, men gør en af ejerens rækker,
      // som ejerrækken ikke viser (fx en udateret ejertid = ejerens levetid), godset synligt, forklarer dens etiket
      // det i stedet (#658).
      const visteRelationer = new Set(viste.map(({ relationId }) => relationId));
      const skjulteSpaend = new Map<string, typeof punkt.aar>();
      for (const { personId, relationId } of ejere) {
        const s = relationId == null || visteRelationer.has(relationId) ? undefined : spaend.get(relationId);
        if (s) skjulteSpaend.set(personId, [...(skjulteSpaend.get(personId) ?? []), s]);
      }
      const raekker = viste.map(({ relationId, ...ejer }) => {
        const egen = relationId == null ? undefined : spaend.get(relationId);
        const skjulte = skjulteSpaend.get(ejer.personId) ?? [];
        const egenInde = !!periode && !!egen && periodeStatus({ aar: [egen], aarUfuldstaendig: false }, periode) === 'inde';
        const skjultInde = !!periode && periodeStatus({ aar: skjulte, aarUfuldstaendig: false }, periode) === 'inde';
        const grundlag = !egenInde && skjultInde ? skjulte : egen ? [egen] : [];
        return { ...ejer, etiket: periodeEtiket({ aar: grundlag, aarUfuldstaendig: false }, periode) };
      });
      const antal = new Set(raekker.map(({ personId }) => personId)).size;
      godser.set(estateId, {
        art: 'gods', estateId, navn: punkt.navn, omtrentligTekst: tekst, ejere: { raekker }, ejerTekst: ejerTekst(antal),
      });
    } else {
      const eksisterende = steder.get(punkt.placeId);
      if (eksisterende) eksisterende.omtrentligTekst ??= tekst;
      else steder.set(punkt.placeId, { art: 'sted', placeId: punkt.placeId, navn: punkt.navn, omtrentligTekst: tekst });
    }
  }
  return [...godser.values(), ...steder.values()];
}

function begivenhedLinjer(punkter: SynligtPunkt[], periode?: Periode | null): BegivenhedLinje[] {
  const linjer = new Map<ModelPerson, BegivenhedLinje>();
  const visteBegivenheder = new Map<string, BegivenhedLinje['begivenheder'][number]>();
  const etiketRang = (etiket: PeriodeEtiket) => etiket === null ? 0 : etiket === 'periode omtrentlig' ? 1 : 2;
  const sorteringsaar = (aar: number | null, person: ModelPerson) => aar ?? person.born ?? Infinity;
  for (const { punkt, personer, union } of punkter) {
    // Uden begge partner-id'er kan kun gentagelser af samme union genkendes.
    const partnersaet = union?.p1 && union.p2 ? [union.p1, union.p2].sort() : union?.id;
    const detalje = punkt.detalje?.trim() || null;
    const sted = { placeId: punkt.placeId, navn: punkt.navn, detalje };
    const vistSted = detalje ? stedEtiket(sted) : null;
    for (const person of personer) {
      const noegle = JSON.stringify([person.id, punkt.kind, punkt.year, partnersaet, vistSted]);
      const etiket = periodeEtiket(punkt, periode);
      const vist = visteBegivenheder.get(noegle);
      if (vist) {
        if (etiketRang(etiket) < etiketRang(vist.etiket)) vist.etiket = etiket;
        continue;
      }
      const begivenhed: BegivenhedLinje['begivenheder'][number] = { kind: punkt.kind, aar: punkt.year, sted, etiket };
      visteBegivenheder.set(noegle, begivenhed);
      if (punkt.kind === 'vielse') {
        begivenhed.partnere = personer.filter((p) => p.id !== person.id).map((p) => ({ id: p.id, navn: p.name }));
      }
      let linje = linjer.get(person);
      if (!linje) {
        linje = { personId: person.id, navn: person.name, begivenheder: [] };
        linjer.set(person, linje);
      }
      linje.begivenheder.push(begivenhed);
    }
  }
  for (const [person, linje] of linjer) {
    linje.begivenheder.sort((a, b) => sorteringsaar(a.aar, person) - sorteringsaar(b.aar, person));
  }
  return [...linjer].sort(([a, linjeA], [b, linjeB]) =>
    sorteringsaar(linjeA.begivenheder[0].aar, a) - sorteringsaar(linjeB.begivenheder[0].aar, b),
  ).map(([, linje]) => linje);
}

// Vielsesrækkerne kommer fra kernens kortStedRaekker på det samlede sted (samme periode, »uden årstal« og nøgler som web).
function vielseRaekker(
  samletSted: KortStedSamlet | undefined, model: Model, periode?: Periode | null, fokusPersonId?: string,
): VielseRaekke[] {
  if (!samletSted) return [];
  const etiketRang = (etiket: PeriodeEtiket) => etiket === null ? 0 : etiket === 'periode omtrentlig' ? 1 : 2;
  const raekker = kortStedRaekker(samletSted, { fokusPersonId, navn: (id) => model.byId[id]?.name ?? 'Ukendt person' });
  return raekker.flatMap((r) => {
    if (r.art !== 'vielse') return [];
    // Periodeforbeholdet beregnes af de originaler, der indgår i kernerækken: den mindst usikre vinder.
    const etiket = r.punkter.map((p) => periodeEtiket(p, periode))
      .reduce<PeriodeEtiket>((bedst, e) => (etiketRang(e) < etiketRang(bedst) ? e : bedst), r.punkter.length ? 'uden årstal' : null);
    return [{ ...r, etiket }];
  });
}

export function stedetsIndhold(noegle: string, points: GeoPoint[], model: Model, aux: Aux, periode?: Periode | null): StedIndhold | null {
  const stedets = points.filter((p) => stedsnoegle(p) === noegle);
  const samling = samlKortSteder(stedets, { periode: periode ?? null, visUdenAar: true });
  const samletSted = [...samling.steder, ...samling.graa].find((s) => s.noegle === noegle);
  return stedetsIndholdFraPunkter(stedets, model, aux, periode, undefined, samletSted);
}

/** Personens begivenheder på det trykkede sted i livsrejsen, til alerten: ALLE stedets punkter (også med andre placeId'er
 *  under samme koordinat), og kun når mindst én har en detalje. Ellers null (ingen alert). */
export function livsrejseBegivenheder(punkt: GeoPoint, journey: GeoPoint[], personId: string, model: Model, aux: Aux) {
  const indhold = stedetsIndhold(stedsnoegle(punkt), journey, model, aux);
  const linje = indhold?.begivenheder.find((b) => b.personId === personId);
  return linje?.begivenheder.some((b) => b.sted.detalje?.trim()) ? linje.begivenheder : null;
}

// Hvilke vielser, der må stå i personlinjerne, afgøres af det samlede steds originaler (periodefilter og »uden årstal«) som på web.
function vielserEfterOriginaler(punkter: SynligtPunkt[], samletSted?: KortStedSamlet): SynligtPunkt[] {
  if (!samletSted) return punkter;
  const originaler = new Set(samletSted.originaler);
  return punkter.filter(({ punkt }) => punkt.kind !== 'vielse' || originaler.has(punkt));
}

// `navn` (stedets navn fra kortets sted) er overskriften, når den er givet, så arket og tegnet er enige.
// `samletSted` er kernens samlede sted (samlKortSteder med kortets periode og »uden årstal«); vielsesrækkerne bygges af det.
export function stedetsIndholdFraPunkter(
  points: GeoPoint[], model: Model, aux: Aux, periode?: Periode | null, navn?: string,
  samletSted?: KortStedSamlet, fokusPersonId?: string,
): StedIndhold | null {
  const punkter = points.flatMap((p) => synligtPunkt(p, model) ?? []);
  if (punkter.length === 0) return null;
  const opsummeret = opsummer(punkter);
  const { slags, personer, stednavne, godsnavne, omtrentlig } = opsummeret;
  const overskrift = navn ?? opsummeret.navn;
  const ogsaa = [...new Set([...godsnavne, ...stednavne])].filter((n) => n !== overskrift);
  return { overskrift, ogsaa, slags, antalPersoner: personer.size, omtrentlig,
    grupper: stedGrupper(punkter, model, aux, periode), begivenheder: begivenhedLinjer(vielserEfterOriginaler(punkter, samletSted), periode), vielser: vielseRaekker(samletSted, model, periode, fokusPersonId) };
}
