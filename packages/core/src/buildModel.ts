// Port af buildModel() fra design/design/Reventlow-folgesvend-v2.dc.html (linje 765-796).
// Udleder den flade visningsmodel: parentId + spouse pr. person, plus side-indekserne
// (childIdx, parentsByChild, childrenByUnion, spousesBy, unionById).
//
// VIGTIGT (advisor 2026-06-23): loadFromSupabase giver kun {persons, unions, parentChild}
// hvor persons IKKE har parentId/spouse. buildModel er et separat 2. stadie der afleder dem.
// I React var indekserne implicitte instans-felter; her returneres de eksplicit så Zustand-
// storen kan gemme dem (uden dem: træ uden forældre, tomme børn-grupper).
import { sikreGraenser } from './aarSpaend';
import { KONFIDENS_RANK } from './types';
import type { Db, Model, ModelIndexes, ModelPerson } from './types';

export function buildModel(db: Db): Model {
  const persons = db.persons ?? [];
  const unions = db.unions ?? [];

  // Sanity-guard mod kendte udtræks-fejl (era-tie-break / kryds-gren-børn, CLAUDE.md §5):
  // fjern umulige forælder→barn-kanter (barn ældre end forælder, eller født >1 år efter
  // forælderens død — 1 års margin tillader posthume fødsler). Stopgap i app-laget indtil
  // data rettes mod den korrekte GEDCOM-base. Rører ikke basen.
  // Kun sikre årstal kan bevise umulighed (#820, R38-10): »† ca. 1575« må ikke fjerne et barn født 1581. sikreGraenser
  // læser bogens forbehold; en ukendt grænse beviser intet. Ældre modeller uden spænd og tekst bruger rååret som punkt.
  const bornOf: Record<string, [number | null, number | null]> = {};
  const diedOf: Record<string, [number | null, number | null]> = {};
  persons.forEach((p) => {
    bornOf[p.id] = sikreGraenser(p.foedtTekst, p.foedtSpaend ?? (p.born != null ? [p.born, p.born] : null), 'foedt');
    diedOf[p.id] = sikreGraenser(p.doedTekst, p.doedSpaend ?? (p.died != null ? [p.died, p.died] : null), 'doed');
  });
  const parentChild = (db.parentChild ?? []).filter((pc) => {
    const [barnTidligst, barnSenest] = bornOf[pc.child] ?? [null, null];
    const foraelderTidligst = bornOf[pc.parent]?.[0] ?? null;
    const doedSenest = diedOf[pc.parent]?.[1] ?? null;
    if (barnSenest != null && foraelderTidligst != null && barnSenest < foraelderTidligst) return false; // født før forælderen
    if (barnTidligst != null && doedSenest != null && barnTidligst > doedSenest + 1) return false; // født for længe efter forælderens død
    return true;
  });

  // O(1)-opslag i stedet for lineær scan pr. union (review 12: O(P·U)-hotspot ved 50k+ personer).
  const nameById = new Map(persons.map((p) => [p.id, p.name]));
  const nameOf = (id: string): string => nameById.get(id) ?? '';

  // Ægtefæller pr. person — begge retninger, deduplikeret.
  const sp: Record<string, string> = {};
  const spousesBy: ModelIndexes['spousesBy'] = {};
  const addSpouse = (pid: string | null, oid: string | null, oname: string) => {
    if (!pid || !oname) return;
    const arr = (spousesBy[pid] = spousesBy[pid] || []);
    if (!arr.some((x) => x.id === (oid || null) && x.name === oname)) {
      arr.push({ id: oid || null, name: oname });
    }
    if (!(pid in sp)) sp[pid] = oname;
  };
  unions.forEach((u) => {
    if (u.ugift) return;
    const n2 = u.p2_name || (u.p2 ? nameOf(u.p2) : '');
    const n1 = u.p1 ? nameOf(u.p1) : '';
    addSpouse(u.p1, u.p2 || null, n2);
    addSpouse(u.p2, u.p1 || null, n1);
  });

  const medforaeldreBy: Record<string, string[]> = {};
  const addMedforaelder = (pid: string, oid: string) => {
    const arr = (medforaeldreBy[pid] = medforaeldreBy[pid] || []);
    if (!arr.includes(oid)) arr.push(oid);
  };
  unions.forEach((u) => {
    if (!u.ugift || !u.p2 || spousesBy[u.p1]?.some((s) => s.id === u.p2)) return;
    addMedforaelder(u.p1, u.p2);
    addMedforaelder(u.p2, u.p1);
  });

  // Forældre pr. barn — KUN fra primær fødselsfamilie (første union), så et barn der
  // fejlagtigt optræder som 'barn' i flere familier ikke får flettet flere forældre sammen.
  const firstParent: Record<string, string> = {};
  const childIdx: Record<string, Set<string>> = {};
  const parentsByChild: Record<string, string[]> = {};
  const firstUnionKey: Record<string, string> = {};

  // Udgave-uenige kanter (collapseSameAs: udgaverne nævner hver sin anden forælder ved siden af en fælles). Barnets
  // familier med en sådan kant tæller alle som fødselsfamilie, så begge udgavers forælder står i parentsByChild
  // (personsiden viser dem begge, og slægtskabsfinderen går gennem dem som omstridte) — ikke kun den, der tilfældigvis
  // blev indlæst først.
  const udgaveUenigByEdge: NonNullable<ModelIndexes['udgaveUenigByEdge']> = {};
  const uenigeFamilier: Record<string, Set<string>> = {};
  parentChild.forEach((pc) => {
    if (!pc.udgaveUenig) return;
    const key = pc.union || '__none';
    (uenigeFamilier[pc.child] = uenigeFamilier[pc.child] || new Set<string>()).add(key);
    const e = (udgaveUenigByEdge[`${pc.child}|${pc.parent}`] ??= { unions: [], sourceIds: [] });
    if (!e.unions.includes(key)) e.unions.push(key);
    for (const sid of pc.udgaveUenig.sourceIds) if (!e.sourceIds.includes(sid)) e.sourceIds.push(sid);
  });

  parentChild.forEach((pc) => {
    (childIdx[pc.parent] = childIdx[pc.parent] || new Set<string>()).add(pc.child);
  });
  parentChild.forEach((pc) => {
    const key = pc.union || '__none';
    if (!(pc.child in firstUnionKey)) firstUnionKey[pc.child] = key;
    if (key !== firstUnionKey[pc.child] && !uenigeFamilier[pc.child]?.has(key)) return;
    if (!(pc.child in firstParent)) firstParent[pc.child] = pc.parent;
    const arr = (parentsByChild[pc.child] = parentsByChild[pc.child] || []);
    if (!arr.includes(pc.parent)) arr.push(pc.parent); // dedup (flere påstande pr. link)
  });

  // Børn grupperet pr. ægteskab (union) — så børn fra flere ægteskaber vises hver for sig.
  // Dedup: evidens-modellen tillader flere parentChild-rækker for samme link (flere påstande),
  // så samme barn kan optræde to gange. Uden dedup giver childrenOf duplikat-ids → dublerede
  // React-keys i træ-varianterne + desync i moveSnapSib (indexOf rammer forkert).
  const childrenByUnion: Record<string, Record<string, string[]>> = {};
  parentChild.forEach((pc) => {
    const k = pc.union || '__none';
    childrenByUnion[pc.parent] = childrenByUnion[pc.parent] || {};
    const arr = (childrenByUnion[pc.parent][k] = childrenByUnion[pc.parent][k] || []);
    if (!arr.includes(pc.child)) arr.push(pc.child);
  });

  const unionById: Record<string, import('./types').Union> = {};
  unions.forEach((u) => {
    unionById[u.id] = u;
  });

  // Konfidens pr. forælder→barn-kant (nøgle `${child}|${parent}`). Beholder den STÆRKESTE
  // hvis samme kant optræder flere gange (flere påstande): én sikker påstand bør ikke
  // overskrives af en formodet for samme link.
  const konfByEdge: ModelIndexes['konfByEdge'] = {};
  parentChild.forEach((pc) => {
    const k = pc.konfidens ?? null;
    if (k == null) return;
    const key = `${pc.child}|${pc.parent}`;
    const prev = konfByEdge[key];
    if (prev == null || KONFIDENS_RANK[k] > KONFIDENS_RANK[prev]) konfByEdge[key] = k;
  });

  const modelPersons: ModelPerson[] = persons.map((p) => ({
    ...p,
    parentId: firstParent[p.id] || null,
    spouse: sp[p.id] || '',
  }));

  const byId: Record<string, ModelPerson> = {};
  modelPersons.forEach((p) => {
    byId[p.id] = p;
  });

  const indexes: ModelIndexes = {
    spousesBy,
    ...(Object.keys(medforaeldreBy).length ? { medforaeldreBy } : {}),
    childIdx,
    parentsByChild,
    childrenByUnion,
    unionById,
    konfByEdge,
    foersteFamilieByChild: firstUnionKey,
    ...(Object.keys(udgaveUenigByEdge).length ? { udgaveUenigByEdge } : {}),
  };

  return { persons: modelPersons, byId, indexes };
}
