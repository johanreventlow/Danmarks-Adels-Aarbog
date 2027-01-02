// Kortets punkter for hele slægten, bag AppModel.loadGeo. En fil for sig, som hentes ved første kort-brug, så den ikke fylder i startpakken.
import { buildGeo, estateKanonisk, getAll, godserPaaKortet, type Geo } from '@daa/core';
import type { BygModelSvar } from './bygModel';
import type { Sb } from './forside/kilder';
import { hentGeoEjerskaber, hentGeoTider } from './geoDatoer';
import type { RawEstate, RawFact, RawPlace } from './types';

export async function hentSlaegtGeo(sb: Sb, estates: RawEstate[], collapsed: BygModelSvar['collapsed'], { udsnit = false } = {}): Promise<{ geo: Geo; fejl: boolean }> {
  let fejl = false;
  // Geo-lag: godser m. sted (allerede hentet ovenfor), ALLE steder, geo-bærende fakta. Alt tolerant
  // (tomt = ingen kortpunkter). Kort spor 2: også steder uden koordinat hentes (med parent_id, type og
  // koord_sikkerhed), så et sted kan låne sit overordnede steds punkt (effektivKoordinat i @daa/core);
  // .order('id') giver stabil paginering, når place har over 1000 rækker. Samme kald som mobilen.
  const [places, facts, godsRelationer, ejerskaber] = await Promise.all([
    getAll<RawPlace>(() => sb.from('place').select('id,navn,lat,lon,parent_id,type,koord_sikkerhed,wikidata_qid,koord_kilde').order('id')).catch((e) => { console.warn('[loadModel] place utilgængelig — intet geo:', e); fejl = true; return [] as RawPlace[]; }),
    getAll<RawFact>(() => sb.from('fact').select('id,subjekt_type,subjekt_id,faktatype,sted_id').not('sted_id', 'is', null).order('id')).catch((e) => { console.warn('[loadModel] fact utilgængelig — intet geo:', e); fejl = true; return [] as RawFact[]; }),
    // Sammenlagte godser (#471) får ingen nål; samme filtrerede opslag som fetchEstates. Fejler det, får ingen godser
    // en nål (personernes steder vises stadig), så kortet aldrig viser dublet-skallerne (afgørelse 29/11).
    getAll<{ subjekt_id: number; objekt_id: number; rolle: string | null }>(() => sb.from('relation').select('subjekt_id,objekt_id,rolle')
      .eq('subjekt_type', 'estate').eq('objekt_type', 'estate').eq('rolle', 'sammenlagt_i').order('id'))
      .catch((e) => { console.warn('[loadModel] gods→gods-relationer utilgængelige — ingen godsnåle:', e); fejl = true; return null; }),
    hentGeoEjerskaber(sb),
  ]);
  const { persons, unions } = collapsed.db;
  const { datoer, detaljer } = await hentGeoTider(sb, facts, collapsed);
  const sammenlagt = new Map((godsRelationer ?? []).map((r) => [String(r.subjekt_id), String(r.objekt_id)]));
  // Geo-lag bygget på den COLLAPSED + (RLS-)privat-filtrerede db.persons — samme mønster som mobile.
  const geo = buildGeo(
    // Ingen nål for »ikke et gods« eller en sammenlagt række (#471; godserPaaKortet i @daa/core, som mobilen).
    {
      facts, estates: godsRelationer ? godserPaaKortet(estates, godsRelationer) : [], places, persons, unions,
      datoer, detaljer, ejerskaber, estateIdKanonisk: (id) => estateKanonisk(id, sammenlagt),
      ejereKanMangle: udsnit,
      aeldreFamilier: collapsed.aeldreFamilier, // kortet viser kun nyeste udgaves vielsessted (#731)
    },
    collapsed.canonicalIdById,
  );
  return { geo, fejl };
}
