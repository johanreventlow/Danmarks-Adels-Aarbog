// Den lokale kopis format: hvad der må ligge på telefonen. byggKopi er privatlivskritisk og
// fail-closed: den afviser alt, der ikke stammer fra en sessionsløs indlæsning, og alt hvor
// en person ikke er entydigt afdød og offentlig (kontrolleret på de RÅ flag, aldrig på mappede personer).
import type { FeedPinInput } from '@daa/feed';
import type { Geo } from '../types';
import type { LoadResult } from '../load';
import { noegleReferencer } from './kortReferencer';

export const KOPI_FORMAT_VERSION = 1;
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

function pick<V>(rec: Record<string, V>, behold: (id: string) => boolean): Record<string, V> {
  const ud: Record<string, V> = {};
  for (const [k, v] of Object.entries(rec ?? {})) if (behold(k)) ud[k] = v;
  return ud;
}

export function byggKopi(
  res: LoadResult,
  bios: { bioBy: Record<string, string>; komplet: boolean },
  geo: Geo | null,
  nu: number,
): LokalKopi | null {
  if (!res.sessionsloes) return null;
  // Fail-closed på de rå flag: kun levende === false og privat === false slipper igennem.
  if (!Array.isArray(res.raaPersonFlag)) return null;
  if (res.raaPersonFlag.some((p) => p.levende !== false || p.privat !== false)) return null;

  const persons = res.db.persons;
  const ider = new Set(persons.map((p) => p.id));
  const iKopi = (id: string) => ider.has(id);
  const kanonIKopi = (id: string) => ider.has(res.canonicalIdById[id] ?? id);

  // Unioner: en forælder uden for kopien betyder, at unionen ikke bæres; en ægtefælle uden for
  // kopien fjernes (id og navn), så unionen kun står med personer i kopien.
  const unions = res.db.unions
    .filter((u) => iKopi(u.p1) || (u.p2 != null && iKopi(u.p2)))
    .map((u) => {
      if (iKopi(u.p1) && (u.p2 == null || iKopi(u.p2))) return u;
      if (iKopi(u.p1)) return { ...u, p2: null, p2_name: null };
      // p1 uden for kopien, p2 i kopien: byt, så den bevarede person står som p1
      return { ...u, p1: u.p2 as string, p2: null, p2_name: null };
    });
  const unionIder = new Set(unions.map((u) => u.id));
  const parentChild = res.db.parentChild.filter(
    (e) => iKopi(e.child) && iKopi(e.parent) && unionIder.has(e.union),
  );

  const haendelseIder = new Set<string>();
  const haendelserBy = pick(res.haendelserBy, iKopi);
  for (const l of Object.values(haendelserBy)) for (const h of l) haendelseIder.add(h.id);
  const storieIder = new Set<string>();
  const storieBy = pick(res.storieBy, iKopi);
  for (const l of Object.values(storieBy)) for (const s of l) storieIder.add(s.id);

  const findes = (r: { slags: string; id: string }): boolean => {
    switch (r.slags) {
      case 'person': return iKopi(r.id) || kanonIKopi(r.id);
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

  const aux = {
    ...res.aux,
    sourcesBy: pick(res.aux.sourcesBy, iKopi),
    estatesBy: pick(res.aux.estatesBy, iKopi),
    officesBy: pick(res.aux.officesBy, iKopi),
    mediaBy: pick(res.aux.mediaBy, iKopi),
  };

  const bioBy = pick(bios.bioBy, iKopi);

  return {
    version: KOPI_FORMAT_VERSION,
    skrevet: nu,
    antalPersoner: persons.length,
    fuldstaendig: bios.komplet && !Object.values(res.degraderet).some(Boolean),
    data: {
      db: { persons, unions, parentChild },
      aux,
      udgaveLag: res.udgaveLag,
      canonicalIdById: pick(res.canonicalIdById, (id) => iKopi(id) || kanonIKopi(id)),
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
      bioBy,
      geo,
    },
  };
}

export function gyldigKopi(raa: unknown, nu: number): LokalKopi | null {
  if (raa == null || typeof raa !== 'object') return null;
  const k = raa as Partial<LokalKopi>;
  if (k.version !== KOPI_FORMAT_VERSION) return null;
  if (typeof k.skrevet !== 'number' || nu - k.skrevet > KOPI_MAKS_ALDER_MS) return null;
  if (typeof k.fuldstaendig !== 'boolean' || typeof k.antalPersoner !== 'number') return null;
  const data = k.data;
  if (data == null || typeof data !== 'object') return null;
  if (!Array.isArray(data.db?.persons)) return null;
  return k as LokalKopi;
}

// En fuldstændig kopi erstattes kun af en fuldstændig.
export function maaErstatte(eksisterende: LokalKopi | null, ny: LokalKopi): boolean {
  if (eksisterende == null) return true;
  return !(eksisterende.fuldstaendig && !ny.fuldstaendig);
}
