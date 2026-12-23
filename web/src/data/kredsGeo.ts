// Livsrejsens steder for én person (#622 trin 4): kun hendes egne posters stedfakta og hendes ægteskabers vielser. Reglerne for punkterne er dem,
// hele slægtens kort bruger (buildGeo), og svaret har samme form som AppModel.loadGeo. Godser er ikke med; de indgår ikke i livsrejsen.
import { buildGeo, EMPTY_GEO, erLivsrejseFaktum, familieIderForPerson, getAll, type Geo, type RawFact, type RawPlace } from '@daa/core';
import type { BygModelSvar } from './bygModel';
import type { Sb } from './forside/kilder';
import { hentGeoTider } from './geoDatoer';
import { personMemberIds } from './personMembers';

export async function hentKredsGeo(sb: Sb, { model, collapsed }: BygModelSvar, fokusId: string): Promise<{ geo: Geo; fejl: boolean }> {
  const stedfakta = (art: 'person' | 'family', ider: string[]) => (ider.length
    ? getAll<RawFact>(() => sb.from('fact').select('id,subjekt_type,subjekt_id,faktatype,sted_id')
      .eq('subjekt_type', art).in('subjekt_id', ider).not('sted_id', 'is', null).order('id'))
    : Promise.resolve([]));
  const hentSteder = (ider: (number | string)[]) => (ider.length
    ? getAll<RawPlace>(() => sb.from('place').select('id,navn,lat,lon,parent_id,type,koord_sikkerhed,wikidata_qid,koord_kilde').in('id', ider).order('id'))
    : Promise.resolve([]));
  try {
    const vielser = familieIderForPerson(model.indexes, fokusId).aegteskaber.map((a) => a.familyId);
    const facts = (await Promise.all([stedfakta('person', personMemberIds(fokusId, model.byId[fokusId])), stedfakta('family', vielser)])).flat()
      .filter((f) => (f.subjekt_type === 'family' ? f.faktatype?.toLowerCase() === 'vielse' : erLivsrejseFaktum(f.faktatype)));
    const steder = hentSteder([...new Set(facts.map((f) => f.sted_id!))]);
    const [places, overordnede, tider] = await Promise.all([
      steder,
      // Et sted uden punkt låner det overordnedes, kun ét led op.
      steder.then((s) => {
        const kendte = new Set(s.map((p) => String(p.id)));
        return hentSteder([...new Set(s.filter((p) => p.parent_id != null && !kendte.has(String(p.parent_id))).map((p) => p.parent_id!))]);
      }),
      hentGeoTider(sb, facts, collapsed),
    ]);
    const { persons, unions } = collapsed.db;
    const geo = buildGeo({ facts, estates: [], places: [...places, ...overordnede], persons, unions, ...tider, aeldreFamilier: collapsed.aeldreFamilier }, collapsed.canonicalIdById);
    return { geo, fejl: false };
  } catch (e) {
    console.warn('[kreds] stederne kunne ikke hentes:', e);
    return { geo: EMPTY_GEO, fejl: true };
  }
}
