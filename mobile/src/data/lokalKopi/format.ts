// Den lokale kopis format: hvad der må ligge på telefonen. byggKopi er privatlivskritisk og
// fail-closed: den afviser alt, der ikke stammer fra en sessionsløs indlæsning, og alt hvor
// en person ikke er entydigt afdød og offentlig (kontrolleret på de RÅ flag, aldrig på mappede personer).
// Aux, udgaveLag og geo bygges som eksplicitte objekt-literaler: et felt, der føjes til typerne senere,
// bliver en kompileringsfejl i stedet for lydløst at blive kopieret med.
import type { FeedPinInput } from '@daa/feed';
import type { Aux, Geo } from '../types';
import type { UdgaveLag } from '../udgaveLag';
import type { LoadResult } from '../load';
import { noegleReferencer } from './kortReferencer';

// 2: linjerækkerne fik `navn` (LinjeRaekke, 2026-12-23); en ældre kopi ville vise tomme linjenavne.
// 3: »Forældre ukendt« har kun en registreret bog som kilde (2026-12-25), som på web.
// 4: slægtslisten og linjernes slægt (2026-12-25); uden dem ville en ny slægts linjer stå under standardslægten.
export const KOPI_FORMAT_VERSION = 4;
export const KOPI_MAKS_ALDER_MS = 30 * 24 * 60 * 60 * 1000;
export const REDAKTOER_FORSOEG_INTERVAL_MS = 24 * 60 * 60 * 1000;

export type KopiData = Pick<
  LoadResult,
  | 'db' | 'aux' | 'udgaveLag' | 'canonicalIdById' | 'mergedFrom' | 'rootId'
  | 'focusId' | 'relAId' | 'relBId' | 'genCoordsByPerson' | 'parentsUnknownByPerson' | 'livsdatoBy'
  | 'haendelserBy' | 'storieBy' | 'feedPins'
> & { bioBy: Record<string, string>; geo: Geo | null };

export type LokalKopi = {
  version: number;
  skrevet: number;
  antalPersoner: number;
  fuldstaendig: boolean;
  data: KopiData;
};

function pick<V>(rec: Record<string, V> | undefined | null, behold: (id: string) => boolean): Record<string, V> {
  const ud: Record<string, V> = {};
  for (const [k, v] of Object.entries(rec ?? {})) if (behold(k)) ud[k] = v;
  return ud;
}

export function harUsikreRaaflag(res: LoadResult): boolean {
  if (!Array.isArray(res.raaPersonFlag)) return true;
  // Fail-closed: levende skal være præcis false (null afvises); privat afvises kun ved true
  // (som RLS' person_offentlig, der behandler NULL privat som ikke-privat — ruling R4).
  if (res.raaPersonFlag.some((p) => p?.levende !== false || p.privat === true)) return true;
  const flagIder = new Set(res.raaPersonFlag.map((p) => p.id));
  return res.db.persons.some((p) => !flagIder.has(p.id));
}

export function byggKopi(
  res: LoadResult,
  bios: { bioBy: Record<string, string>; komplet: boolean },
  geo: Geo | null,
  nu: number,
): LokalKopi | null {
  if (res.sessionsloes !== true || harUsikreRaaflag(res)) return null;

  const persons = res.db.persons;
  const ider = new Set(persons.map((p) => p.id));
  // Et id (kanonisk eller rå medlems-id) hører til kopien, hvis det selv eller dets kanoniske id er en kopi-person.
  const iKopi = (id: string) => ider.has(id) || ider.has(res.canonicalIdById[id] ?? id);

  // Unioner: en ægtefælle uden for kopien fjernes (id og navn); står kun ægtefællen i kopien, bytter vi,
  // så den bevarede person er p1; ingen af dem i kopien → unionen droppes.
  const unions = res.db.unions
    .filter((u) => iKopi(u.p1) || (u.p2 != null && iKopi(u.p2)))
    .map((u) => {
      if (iKopi(u.p1) && (u.p2 == null || iKopi(u.p2))) return u;
      if (iKopi(u.p1)) return { ...u, p2: null, p2_name: null };
      return { ...u, p1: u.p2 as string, p2: null, p2_name: null };
    });
  const unionIder = new Set(unions.map((u) => u.id));
  const parentChild = res.db.parentChild.filter(
    (e) => iKopi(e.child) && iKopi(e.parent) && unionIder.has(e.union),
  );

  const haendelserBy = pick(res.haendelserBy, iKopi);
  const haendelseIder = new Set<string>();
  for (const l of Object.values(haendelserBy)) for (const h of l) haendelseIder.add(h.id);
  const storieBy = pick(res.storieBy, iKopi);
  const storieIder = new Set<string>();
  for (const l of Object.values(storieBy)) for (const s of l) storieIder.add(s.id);

  const findes = (r: { slags: string; id: string }): boolean => {
    switch (r.slags) {
      case 'person': return iKopi(r.id);
      case 'union': return unionIder.has(r.id);
      case 'haendelse': return haendelseIder.has(r.id);
      case 'historie': return storieIder.has(r.id);
      case 'gods': return r.id in (res.aux.estateById ?? {});
      case 'vaaben': return (res.aux.vaabenListe ?? []).some((v) => v.id === r.id);
      default: return false;
    }
  };
  const feedPins: FeedPinInput[] = res.feedPins.filter((p) => {
    const refs = noegleReferencer(p.kortNoegle);
    return refs != null && refs.every(findes);
  });

  // Aux. Felter uden person-id'er (kilde-/organisations-/medie-rækker pr. id, godsdetaljer, våben,
  // linjenavne) kopieres uændret og hviler på RLS + den sessionsløse indlæsning alene.
  const ownersByEstate: Aux['ownersByEstate'] = {};
  for (const [g, rows] of Object.entries(res.aux.ownersByEstate ?? {})) {
    ownersByEstate[g] = rows.filter((o) => iKopi(o.personId));
  }
  const estateList = (res.aux.estateList ?? []).map((e) => {
    const ejerIds = e.ejerIds.filter(iKopi);
    return { ...e, ejerIds, ownerCount: new Set(ejerIds).size };
  });
  const ownerCountById = new Map(estateList.map((e) => [e.id, e.ownerCount]));
  const aux: Aux = {
    sourcesBy: pick(res.aux.sourcesBy, iKopi),
    estatesBy: pick(res.aux.estatesBy, iKopi),
    officesBy: pick(res.aux.officesBy, iKopi),
    mediaBy: pick(res.aux.mediaBy, iKopi),
    mediaById: res.aux.mediaById,
    mediaByObjekt: pick(res.aux.mediaByObjekt, (k) => !k.startsWith('person:') || iKopi(k.slice('person:'.length))),
    ownersByEstate,
    estateList,
    estateById: res.aux.estateById,
    kildeListe: res.aux.kildeListe,
    orgListe: res.aux.orgListe,
    medieListe: res.aux.medieListe,
    medieKoeTaellere: res.aux.medieKoeTaellere,
    godsListe: (res.aux.godsListe ?? []).map((g) => ({ ...g, ownerCount: ownerCountById.get(g.id) ?? g.ownerCount })),
    vaabenListe: res.aux.vaabenListe,
    vaaben: res.aux.vaaben,
    vaabenKoblinger: res.aux.vaabenKoblinger,
    vaabenLinjer: res.aux.vaabenLinjer,
    slaegtIdBySlug: res.aux.slaegtIdBySlug,
    slaegter: res.aux.slaegter,
  };

  // Udgave-laget. Rå nøgler (udgaveForPersonRaekke, koordinatForPersonRaekke, foedenavne, postMarkeringer) løses via
  // canonicalIdById. udgaver, adelsnavne, slaegtsnavn, navneformer og lineage.kanonisk bærer ingen personer (RLS + sessionsløs).
  const ul = res.udgaveLag;
  const lineageList = ul.lineage.list.map((l) =>
    l.headId == null || iKopi(l.headId) ? l : { ...l, headId: null, navn: null },
  );
  const nulledeLinjer = new Set(
    ul.lineage.list.filter((l, i) => lineageList[i] !== l).map((l) => l.linje),
  );
  const udgaveLag: UdgaveLag = {
    lineage: {
      byPerson: pick(ul.lineage.byPerson, iKopi),
      list: lineageList,
      navn: pick(ul.lineage.navn, (k) => !nulledeLinjer.has(ul.lineage.kanonisk?.[k] ?? k)),
      kanonisk: ul.lineage.kanonisk,
      raekker: ul.lineage.raekker,
      ...(ul.lineage.udenLinje ? { udenLinje: pick(ul.lineage.udenLinje, iKopi) } : {}), // en kopi fra før feltet er stadig gyldig
    },
    sourcesBy: Object.fromEntries(
      Object.entries(pick(ul.sourcesBy, iKopi)).map(([k, rows]) => [k, rows.filter((r) => r.personId == null || iKopi(r.personId))]),
    ),
    linjeRaekkerBy: pick(ul.linjeRaekkerBy, iKopi),
    udgaver: ul.udgaver,
    udgaveForPersonRaekke: pick(ul.udgaveForPersonRaekke, iKopi),
    bogNrBy: pick(ul.bogNrBy, iKopi),
    adelsnavne: ul.adelsnavne,
    slaegtsnavn: ul.slaegtsnavn,
    slaegtsnavne: ul.slaegtsnavne,
    ...(ul.navneformer ? { navneformer: ul.navneformer } : {}), // en kopi fra før feltet er stadig gyldig
    presensSlaegter: ul.presensSlaegter,
    // Skilsmisser er nøglet på family-id uden »f«; kun familier, hvis union bæres.
    skilsmisser: ul.skilsmisser == null ? ul.skilsmisser : pick(ul.skilsmisser, (k) => unionIder.has(`f${k}`)),
    foedenavne: ul.foedenavne == null ? ul.foedenavne : pick(ul.foedenavne, iKopi),
    postMarkeringer: ul.postMarkeringer?.filter((m) => iKopi(m.fra) && iKopi(m.til)),
    koordinatForPersonRaekke: ul.koordinatForPersonRaekke == null ? ul.koordinatForPersonRaekke : pick(ul.koordinatForPersonRaekke, iKopi),
  };

  // Geo: punkter med en person eller union uden for kopien udgår. byEstate bærer ingen personer.
  const geoUd: Geo | null =
    geo == null
      ? null
      : {
          points: geo.points.filter((p) => (p.personId == null || iKopi(p.personId)) && (p.unionId == null || unionIder.has(p.unionId))),
          byPerson: Object.fromEntries(
            Object.entries(pick(geo.byPerson, iKopi)).map(([k, pts]) => [
              k,
              pts.filter((p) => (p.personId == null || iKopi(p.personId)) && (p.unionId == null || unionIder.has(p.unionId))),
            ]),
          ),
          byEstate: geo.byEstate,
        };

  return {
    version: KOPI_FORMAT_VERSION,
    skrevet: nu,
    antalPersoner: persons.length,
    fuldstaendig: bios.komplet && !res.ufuldstaendig && !Object.values(res.degraderet).some(Boolean),
    data: {
      db: { persons, unions, parentChild },
      aux,
      udgaveLag,
      canonicalIdById: pick(res.canonicalIdById, iKopi),
      mergedFrom: pick(res.mergedFrom, iKopi),
      rootId: res.rootId,
      focusId: res.focusId,
      relAId: res.relAId,
      relBId: res.relBId,
      genCoordsByPerson: pick(res.genCoordsByPerson, iKopi),
      parentsUnknownByPerson: pick(res.parentsUnknownByPerson, iKopi),
      livsdatoBy: pick(res.livsdatoBy, iKopi),
      haendelserBy,
      storieBy,
      feedPins,
      bioBy: pick(bios.bioBy, iKopi),
      geo: geoUd,
    },
  };
}

const erObj = (v: unknown): v is Record<string, unknown> => v != null && typeof v === 'object' && !Array.isArray(v);

export function gyldigKopi(raa: unknown, nu: number): LokalKopi | null {
  if (!erObj(raa)) return null;
  const k = raa;
  if (k.version !== KOPI_FORMAT_VERSION) return null;
  if (typeof k.skrevet !== 'number' || !Number.isFinite(k.skrevet)) return null;
  if (k.skrevet > nu || nu - k.skrevet > KOPI_MAKS_ALDER_MS) return null;
  if (typeof k.fuldstaendig !== 'boolean' || typeof k.antalPersoner !== 'number') return null;
  const data = k.data;
  if (!erObj(data)) return null;
  const db = data.db;
  if (!erObj(db) || !Array.isArray(db.persons) || !Array.isArray(db.unions) || !Array.isArray(db.parentChild)) return null;
  if (!Array.isArray(data.feedPins) || !erObj(data.aux)) return null;
  // Felter, som modellen bygges af ved start: en kopi uden dem kan ikke vises (og må ikke blive liggende).
  for (const felt of ['canonicalIdById', 'mergedFrom', 'parentsUnknownByPerson', 'haendelserBy', 'storieBy', 'livsdatoBy', 'bioBy', 'genCoordsByPerson', 'udgaveLag']) {
    if (!erObj(data[felt])) return null;
  }
  if (data.geo !== null && !erObj(data.geo)) return null;
  return raa as unknown as LokalKopi;
}

// En fuldstændig kopi erstattes kun af en fuldstændig.
export function maaErstatte(eksisterende: LokalKopi | null, ny: LokalKopi): boolean {
  if (eksisterende == null) return true;
  return !(eksisterende.fuldstaendig && !ny.fuldstaendig);
}
